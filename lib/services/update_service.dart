import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../app_version.dart';
import 'native_bridge.dart';

enum UpdateStatus {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  readyToInstall,
  error,
}

class AppUpdateDownloadState {
  final UpdateStatus status;
  final String? latestVersion;
  final String? releaseNotes;
  final String? apkFilePath;
  final String? downloadUrl;
  final int expectedSize;
  final String? expectedSha256;
  final int receivedBytes;
  final double progress; // 0.0 - 1.0
  final String? errorMessage;

  const AppUpdateDownloadState({
    this.status = UpdateStatus.idle,
    this.latestVersion,
    this.releaseNotes,
    this.apkFilePath,
    this.downloadUrl,
    this.expectedSize = 0,
    this.expectedSha256,
    this.receivedBytes = 0,
    this.progress = 0.0,
    this.errorMessage,
  });

  bool get hasUpdate =>
      status == UpdateStatus.available ||
      status == UpdateStatus.downloading ||
      status == UpdateStatus.readyToInstall;

  bool get isReady => status == UpdateStatus.readyToInstall && apkFilePath != null && apkFilePath!.isNotEmpty;
  bool get isDownloading => status == UpdateStatus.downloading;

  AppUpdateDownloadState copyWith({
    UpdateStatus? status,
    String? latestVersion,
    String? releaseNotes,
    String? apkFilePath,
    bool clearApkFilePath = false,
    String? downloadUrl,
    int? expectedSize,
    String? expectedSha256,
    int? receivedBytes,
    double? progress,
    String? errorMessage,
  }) {
    return AppUpdateDownloadState(
      status: status ?? this.status,
      latestVersion: latestVersion ?? this.latestVersion,
      releaseNotes: releaseNotes ?? this.releaseNotes,
      apkFilePath: clearApkFilePath ? null : (apkFilePath ?? this.apkFilePath),
      downloadUrl: downloadUrl ?? this.downloadUrl,
      expectedSize: expectedSize ?? this.expectedSize,
      expectedSha256: expectedSha256 ?? this.expectedSha256,
      receivedBytes: receivedBytes ?? this.receivedBytes,
      progress: progress ?? this.progress,
      errorMessage: errorMessage,
    );
  }
}

class _ReleaseMeta {
  final String tagName;
  final String cleanVersion;
  final String apkUrl;
  final int size;
  final String sha256;
  final String notes;

  const _ReleaseMeta({
    required this.tagName,
    required this.cleanVersion,
    required this.apkUrl,
    required this.size,
    required this.sha256,
    required this.notes,
  });
}

class _FatalDownloadException implements Exception {
  final String message;
  const _FatalDownloadException(this.message);
  @override
  String toString() => message;
}

class _DigestCollector implements Sink<Digest> {
  Digest? value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

class UpdateService {
  static final UpdateService instance = UpdateService._();
  UpdateService._();

  // SharedPreferences keys (shared with Kotlin KaraokeUpdateWorker via FlutterSharedPreferences)
  static const String prefAutoDownload = 'auto_download_update';
  static const String _prefEtag = 'upd_github_etag';
  static const String _prefCachedJson = 'upd_github_json';
  static const String _prefReadyVersion = 'upd_ready_version';
  static const String _prefReadyNotes = 'upd_ready_notes';
  static const String _prefReadyApkPath = 'upd_ready_apk_path';
  static const String _prefReadyUrl = 'upd_ready_url';
  static const String _prefReadySize = 'upd_ready_size';
  static const String _prefReadySha256 = 'upd_ready_sha256';

  static const int _minValidApkBytes = 5 * 1024 * 1024; // 5 MB minimum valid Flutter APK
  static const int _maxRetries = 3;

  /// Shared state notifier across the entire app (dialog, settings, header badge).
  final ValueNotifier<AppUpdateDownloadState> downloadState =
      ValueNotifier(const AppUpdateDownloadState());

  /// Alias for backward compatibility.
  ValueNotifier<AppUpdateDownloadState> get state => downloadState;

  /// Non-blocking update model: never locks the user out of the app.
  final ValueNotifier<bool> isLocked = ValueNotifier(false);

  /// Default-ON toggle shared with native WorkManager background worker.
  final ValueNotifier<bool> autoDownloadEnabled = ValueNotifier(true);

  Timer? _pollTimer;
  String? _lastNotifiedVersion;
  HttpClient? _activeDownloadClient;
  int _downloadGeneration = 0;
  bool _isChecking = false;

  /// Extracts only the latest version section and strips URLs, markdown links,
  /// checksums, and GitHub boilerplate so release notes stay crisp and readable.
  static String extractLatestReleaseNotes(String raw) {
    final normalized = raw.replaceAll('\r\n', '\n').trim();
    if (normalized.isEmpty) return '';
    final lines = normalized.split('\n');
    final out = <String>[];
    bool seenFirstHeading = false;

    for (final line in lines) {
      final trimmed = line.trim();
      final isVersionHeading = RegExp(r'^#{1,3}\s+').hasMatch(trimmed);
      if (isVersionHeading) {
        if (!seenFirstHeading) {
          seenFirstHeading = true;
          out.add(line);
          continue;
        } else {
          break;
        }
      }
      if (trimmed == '---' && out.isNotEmpty) {
        break;
      }
      final lower = trimmed.toLowerCase();
      if (lower.startsWith('full changelog') ||
          lower.startsWith('**full changelog') ||
          lower.startsWith('sha256') ||
          lower.startsWith('checksum') ||
          lower.contains('github.com/') && trimmed.startsWith('http')) {
        continue;
      }
      out.add(line);
    }

    var cleaned = out
        .join('\n')
        // Convert markdown links [text](url) -> text
        .replaceAllMapped(RegExp(r'\[([^\]]+)\]\((https?://[^)]+)\)'), (m) => m.group(1) ?? '')
        // Strip bare URLs
        .replaceAll(RegExp(r'https?://\S+'), '')
        // Strip markdown headings/bold/code
        .replaceAll(RegExp(r'^#{1,6}\s*', multiLine: true), '')
        .replaceAll('**', '')
        .replaceAll('`', '')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();

    return cleaned;
  }

  /// Persistent `filesDir/updates` directory (NEVER `cacheDir`).
  Future<Directory> _getUpdatesDir() async {
    String? basePath;
    if (Platform.isAndroid) {
      basePath = await NativeBridge.getFilesDirPath();
    }
    basePath ??= (await getApplicationSupportDirectory()).path;
    final dir = Directory('$basePath/updates');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> _targetApkFile(String version) async {
    final dir = await _getUpdatesDir();
    final safeVer = version.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    return File('${dir.path}/Karaoke-Pro-DNT-$safeVer.apk');
  }

  Future<void> _safeDeleteFile(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }

  Future<void> _cleanupOldApks({String? keepPath}) async {
    try {
      final dir = await _getUpdatesDir();
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        final p = entity.path;
        if (keepPath != null && p == keepPath) continue;
        if (p.endsWith('.apk') || p.endsWith('.apk.part')) {
          await _safeDeleteFile(entity);
        }
      }
    } catch (_) {}
  }

  /// Loads saved auto-download preference and verifies any already-downloaded APK on disk.
  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final autoDl = prefs.getBool(prefAutoDownload) ?? true;
    autoDownloadEnabled.value = autoDl;
    if (Platform.isAndroid) {
      await NativeBridge.setAutoUpdateWorkerEnabled(autoDl);
    }

    final savedVer = prefs.getString(_prefReadyVersion);
    if (savedVer == null || savedVer.isEmpty) return;

    if (!_isNewer(savedVer)) {
      // User already upgraded -> clean up old APKs and saved update metadata
      await _cleanupOldApks();
      await _clearSavedUpdate(prefs);
      return;
    }

    final savedNotes = extractLatestReleaseNotes(prefs.getString(_prefReadyNotes) ?? '');
    final savedApk = prefs.getString(_prefReadyApkPath);
    final savedUrl = prefs.getString(_prefReadyUrl);
    final savedSize = prefs.getInt(_prefReadySize) ?? 0;
    final savedSha = prefs.getString(_prefReadySha256) ?? '';

    if (savedApk != null && savedApk.isNotEmpty) {
      final f = File(savedApk);
      if (await _verifyLocalApkFull(f, expectedSize: savedSize, expectedSha256: savedSha)) {
        downloadState.value = AppUpdateDownloadState(
          status: UpdateStatus.readyToInstall,
          latestVersion: savedVer,
          releaseNotes: savedNotes,
          apkFilePath: savedApk,
          downloadUrl: savedUrl,
          expectedSize: savedSize,
          expectedSha256: savedSha,
          receivedBytes: savedSize,
          progress: 1.0,
        );
        return;
      } else {
        // Corrupt or missing APK -> purge cleanly
        await _safeDeleteFile(f);
        await prefs.remove(_prefReadyApkPath);
      }
    }

    downloadState.value = AppUpdateDownloadState(
      status: UpdateStatus.available,
      latestVersion: savedVer,
      releaseNotes: savedNotes,
      downloadUrl: savedUrl,
      expectedSize: savedSize,
      expectedSha256: savedSha,
    );
  }

  Future<void> setAutoDownloadEnabled(bool enabled) async {
    autoDownloadEnabled.value = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(prefAutoDownload, enabled);
    if (Platform.isAndroid) {
      await NativeBridge.setAutoUpdateWorkerEnabled(enabled);
    }
    if (enabled && downloadState.value.status == UpdateStatus.available) {
      unawaited(downloadLatestApk());
    }
  }

  Future<void> _saveReadyMeta({
    required String version,
    required String notes,
    required String downloadUrl,
    required int expectedSize,
    required String expectedSha256,
    String? apkPath,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefReadyVersion, version);
    await prefs.setString(_prefReadyNotes, notes);
    await prefs.setString(_prefReadyUrl, downloadUrl);
    await prefs.setInt(_prefReadySize, expectedSize);
    await prefs.setString(_prefReadySha256, expectedSha256);
    if (apkPath != null && apkPath.isNotEmpty) {
      await prefs.setString(_prefReadyApkPath, apkPath);
    }
  }

  Future<void> _clearSavedUpdate(SharedPreferences prefs) async {
    await prefs.remove(_prefReadyVersion);
    await prefs.remove(_prefReadyNotes);
    await prefs.remove(_prefReadyApkPath);
    await prefs.remove(_prefReadyUrl);
    await prefs.remove(_prefReadySize);
    await prefs.remove(_prefReadySha256);
  }

  void startBackgroundPolling() {
    _pollTimer?.cancel();
    checkForUpdates(silent: true);
    _pollTimer = Timer.periodic(const Duration(minutes: 15), (_) {
      checkForUpdates(silent: true);
    });
  }

  void stopBackgroundPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  /// Syncs state on app resume in case the native Background Worker already finished downloading.
  Future<void> syncBackgroundDownloadOnResume() async {
    if (downloadState.value.status == UpdateStatus.downloading) return;
    final prefs = await SharedPreferences.getInstance();
    final savedVer = prefs.getString(_prefReadyVersion);
    final savedApk = prefs.getString(_prefReadyApkPath);
    if (savedVer != null &&
        savedVer.isNotEmpty &&
        _isNewer(savedVer) &&
        savedApk != null &&
        savedApk.isNotEmpty &&
        downloadState.value.status != UpdateStatus.readyToInstall) {
      final savedSize = prefs.getInt(_prefReadySize) ?? 0;
      final savedSha = prefs.getString(_prefReadySha256) ?? '';
      if (await _verifyLocalApkFull(File(savedApk), expectedSize: savedSize, expectedSha256: savedSha)) {
        downloadState.value = AppUpdateDownloadState(
          status: UpdateStatus.readyToInstall,
          latestVersion: savedVer,
          releaseNotes: extractLatestReleaseNotes(prefs.getString(_prefReadyNotes) ?? ''),
          apkFilePath: savedApk,
          downloadUrl: prefs.getString(_prefReadyUrl),
          expectedSize: savedSize,
          expectedSha256: savedSha,
          receivedBytes: savedSize,
          progress: 1.0,
        );
      }
    }
  }

  void cancelDownload() {
    _downloadGeneration++;
    try {
      _activeDownloadClient?.close(force: true);
    } catch (_) {}
    _activeDownloadClient = null;
    NativeBridge.cancelDownloadProgressNotification();
    if (downloadState.value.status == UpdateStatus.downloading ||
        downloadState.value.status == UpdateStatus.checking) {
      downloadState.value = downloadState.value.copyWith(
        status: UpdateStatus.available,
        progress: 0.0,
        receivedBytes: 0,
        errorMessage: 'Đã hủy tải bản cập nhật.',
      );
    }
  }

  Future<void> redownloadLatestApk() async {
    _downloadGeneration++;
    try {
      _activeDownloadClient?.close(force: true);
    } catch (_) {}
    _activeDownloadClient = null;
    await NativeBridge.cancelDownloadProgressNotification();

    final existingPath = downloadState.value.apkFilePath;
    if (existingPath != null && existingPath.isNotEmpty) {
      await _safeDeleteFile(File(existingPath));
      await _safeDeleteFile(File('$existingPath.part'));
    }
    final ver = downloadState.value.latestVersion;
    if (ver != null && ver.isNotEmpty) {
      final target = await _targetApkFile(ver);
      await _safeDeleteFile(target);
      await _safeDeleteFile(File('${target.path}.part'));
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefReadyApkPath);
    await prefs.remove(_prefEtag);

    downloadState.value = downloadState.value.copyWith(
      status: UpdateStatus.checking,
      clearApkFilePath: true,
      progress: 0.0,
      receivedBytes: 0,
      errorMessage: null,
    );

    await checkForUpdates(silent: false, forceDownloadIfAvailable: true);
  }

  Future<void> openDownloadInBrowser() async {
    final fallbackUrl = 'https://github.com/$kDefaultGitHubRepo/releases/latest';
    final url = (downloadState.value.downloadUrl != null &&
            downloadState.value.downloadUrl!.startsWith('https://'))
        ? downloadState.value.downloadUrl!
        : fallbackUrl;
    try {
      await NativeBridge.openExternalUrl(url);
    } catch (_) {
      try {
        await NativeBridge.openExternalUrl(fallbackUrl);
      } catch (_) {}
    }
  }

  List<int> _parseSemver(String raw) {
    var s = raw.trim();
    if (s.startsWith('v') || s.startsWith('V')) {
      s = s.substring(1);
    }
    final dashIdx = s.indexOf('-');
    if (dashIdx >= 0) s = s.substring(0, dashIdx);
    final plusIdx = s.indexOf('+');
    if (plusIdx >= 0) s = s.substring(0, plusIdx);
    final parts = s.split('.');
    return List<int>.generate(3, (i) {
      if (i >= parts.length) return 0;
      return int.tryParse(parts[i].replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    });
  }

  int _extractBuildNumber(String tag) {
    final dashMatch = RegExp(r'-(\d+)$').firstMatch(tag.trim());
    if (dashMatch != null) {
      return int.tryParse(dashMatch.group(1) ?? '') ?? 0;
    }
    return 0;
  }

  bool _isNewer(String remoteTag) {
    final local = _parseSemver(kAppVersion);
    final remote = _parseSemver(remoteTag);
    for (int i = 0; i < 3; i++) {
      if (remote[i] > local[i]) return true;
      if (remote[i] < local[i]) return false;
    }
    final remoteBuild = _extractBuildNumber(remoteTag);
    return remoteBuild > kAppBuildNumber;
  }

  String _extractSha256Hex(dynamic rawDigest) {
    final s = (rawDigest ?? '').toString().trim().toLowerCase();
    if (s.isEmpty) return '';
    final stripped = s.startsWith('sha256:') ? s.substring(7).trim() : s;
    return RegExp(r'^[0-9a-f]{64}$').hasMatch(stripped) ? stripped : '';
  }

  _ReleaseMeta? _parseReleaseJson(Map<String, dynamic> data) {
    final tagName = (data['tag_name'] ?? '').toString().trim();
    if (tagName.isEmpty) return null;
    final cleanVer = (tagName.startsWith('v') || tagName.startsWith('V'))
        ? tagName.substring(1).split('-').first
        : tagName.split('-').first;
    final notes = extractLatestReleaseNotes((data['body'] ?? '').toString());
    final assets = (data['assets'] as List<dynamic>?) ?? const [];

    Map<String, dynamic>? picked;
    for (final a in assets) {
      final m = Map<String, dynamic>.from(a as Map);
      final name = (m['name'] ?? '').toString().toLowerCase();
      if (!name.endsWith('.apk')) continue;
      if (name.contains('arm64') || name.contains('universal')) {
        picked = m;
        break;
      }
      picked ??= m;
    }
    if (picked == null) return null;

    final url = (picked['browser_download_url'] ?? '').toString().trim();
    if (url.isEmpty) return null;
    final size = (picked['size'] as num?)?.toInt() ?? 0;
    final sha256Hex = _extractSha256Hex(picked['digest']);

    return _ReleaseMeta(
      tagName: tagName,
      cleanVersion: cleanVer,
      apkUrl: url,
      size: size,
      sha256: sha256Hex,
      notes: notes,
    );
  }

  /// Rate-limit / 403 fallback:
  /// 1. GET https://github.com/<owner>/<repo>/releases/latest with followRedirects=false
  /// 2. Parse Location header -> /releases/tag/vX.Y.Z
  /// 3. Construct APK URL (or resolve via expanded_assets) and HEAD to get Content-Length.
  Future<_ReleaseMeta?> _fetchLatestReleaseViaWebFallback(HttpClient client) async {
    try {
      final latestUri = Uri.parse('https://github.com/$kDefaultGitHubRepo/releases/latest');
      final req = await client.getUrl(latestUri).timeout(const Duration(seconds: 12));
      req.followRedirects = false;
      req.headers.set('User-Agent', 'Mozilla/5.0 (Android; KaraokeProDNT/$kAppVersion)');
      final resp = await req.close().timeout(const Duration(seconds: 12));
      final loc = resp.headers.value(HttpHeaders.locationHeader) ?? '';
      await resp.drain<void>().timeout(const Duration(seconds: 8), onTimeout: () {});

      final tagMatch = RegExp(r'/releases/tag/([^/?#]+)').firstMatch(loc);
      if (tagMatch == null) return null;
      final tag = Uri.decodeComponent(tagMatch.group(1)!);
      final cleanVer = (tag.startsWith('v') || tag.startsWith('V'))
          ? tag.substring(1).split('-').first
          : tag.split('-').first;

      // Primary constructed universal APK URL
      String apkUrl =
          'https://github.com/$kDefaultGitHubRepo/releases/download/${Uri.encodeComponent(tag)}/Karaoke-Pro-DNT-v$cleanVer-universal.apk';
      int contentLength = await _headContentLength(client, apkUrl);

      // If constructed URL didn't match, resolve exact .apk href from expanded_assets HTML
      if (contentLength <= 0) {
        final assetsUri = Uri.parse(
          'https://github.com/$kDefaultGitHubRepo/releases/expanded_assets/${Uri.encodeComponent(tag)}',
        );
        final aReq = await client.getUrl(assetsUri).timeout(const Duration(seconds: 12));
        aReq.headers.set('User-Agent', 'Mozilla/5.0 (Android; KaraokeProDNT/$kAppVersion)');
        final aResp = await aReq.close().timeout(const Duration(seconds: 12));
        if (aResp.statusCode == 200) {
          final html = await utf8.decodeStream(aResp).timeout(const Duration(seconds: 15));
          final matches = RegExp(r'href="(/[^"]+/releases/download/[^"]+\.apk)"').allMatches(html);
          String? bestPath;
          for (final m in matches) {
            final p = m.group(1) ?? '';
            final low = p.toLowerCase();
            if (low.contains('arm64') || low.contains('universal')) {
              bestPath = p;
              break;
            }
            bestPath ??= p;
          }
          if (bestPath != null) {
            apkUrl = 'https://github.com$bestPath';
            contentLength = await _headContentLength(client, apkUrl);
          }
        } else {
          await aResp.drain<void>().timeout(const Duration(seconds: 5), onTimeout: () {});
        }
      }

      return _ReleaseMeta(
        tagName: tag,
        cleanVersion: cleanVer,
        apkUrl: apkUrl,
        size: contentLength > 0 ? contentLength : 0,
        sha256: '',
        notes: 'Bản cập nhật mới v$cleanVer đã sẵn sàng cài đặt.',
      );
    } catch (_) {
      return null;
    }
  }

  Future<int> _headContentLength(HttpClient client, String url) async {
    try {
      final req = await client.headUrl(Uri.parse(url)).timeout(const Duration(seconds: 12));
      req.headers.set('User-Agent', 'KaraokeProDNT/$kAppVersion');
      final resp = await req.close().timeout(const Duration(seconds: 12));
      final len = resp.contentLength;
      await resp.drain<void>().timeout(const Duration(seconds: 5), onTimeout: () {});
      if (resp.statusCode >= 200 && resp.statusCode < 300 && len > 0) {
        return len;
      }
      return 0;
    } catch (_) {
      return 0;
    }
  }

  /// Checks for updates using GitHub Releases API (with ETag + JSON cache) and 403 web fallback.
  /// Returns `true` if a newer version is available/downloading/ready.
  Future<bool> checkForUpdates({
    bool silent = false,
    bool forceDownloadIfAvailable = false,
  }) async {
    if (downloadState.value.status == UpdateStatus.downloading) {
      return true;
    }
    if (_isChecking) {
      return downloadState.value.hasUpdate;
    }
    _isChecking = true;

    if (!silent) {
      downloadState.value = downloadState.value.copyWith(
        status: UpdateStatus.checking,
        errorMessage: null,
      );
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedEtag = prefs.getString(_prefEtag);
      final savedJson = prefs.getString(_prefCachedJson);

      _ReleaseMeta? meta;

      final uri = Uri.parse('https://api.github.com/repos/$kDefaultGitHubRepo/releases/latest');
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 12));
      req.headers.set('Accept', 'application/vnd.github+json');
      req.headers.set('User-Agent', 'KaraokeProDNT/$kAppVersion');
      if (savedEtag != null && savedEtag.isNotEmpty) {
        req.headers.set('If-None-Match', savedEtag);
      }

      final resp = await req.close().timeout(const Duration(seconds: 12));

      if (resp.statusCode == 304) {
        await resp.drain<void>().timeout(const Duration(seconds: 8), onTimeout: () {});
        if (savedJson != null && savedJson.isNotEmpty) {
          meta = _parseReleaseJson(jsonDecode(savedJson) as Map<String, dynamic>);
        }
      } else if (resp.statusCode == 200) {
        final etag = resp.headers.value('etag');
        final bodyText = await utf8.decodeStream(resp).timeout(const Duration(seconds: 15));
        if (etag != null && etag.isNotEmpty) {
          await prefs.setString(_prefEtag, etag);
        }
        await prefs.setString(_prefCachedJson, bodyText);
        meta = _parseReleaseJson(jsonDecode(bodyText) as Map<String, dynamic>);
      } else if (resp.statusCode == 404) {
        await resp.drain<void>().timeout(const Duration(seconds: 8), onTimeout: () {});
        if (!silent) {
          downloadState.value = const AppUpdateDownloadState(
            status: UpdateStatus.upToDate,
            errorMessage: 'Bạn đang dùng phiên bản mới nhất (v$kAppVersion).',
          );
        }
        return false;
      } else {
        await resp.drain<void>().timeout(const Duration(seconds: 8), onTimeout: () {});
        // 403 / 429 Rate Limit fallback -> followRedirects=false + HEAD
        meta = await _fetchLatestReleaseViaWebFallback(client);
        if (meta == null) {
          if (!silent) {
            downloadState.value = downloadState.value.copyWith(
              status: UpdateStatus.error,
              errorMessage: 'Không kiểm tra được máy chủ (mã ${resp.statusCode}). Vui lòng thử lại sau.',
            );
          }
          return false;
        }
      }

      if (meta == null || !_isNewer(meta.tagName)) {
        await _clearSavedUpdate(prefs);
        await _cleanupOldApks();
        if (!silent || downloadState.value.hasUpdate) {
          downloadState.value = const AppUpdateDownloadState(
            status: UpdateStatus.upToDate,
            errorMessage: 'Bạn đang dùng phiên bản mới nhất (v$kAppVersion).',
          );
        }
        return false;
      }

      // Newer version detected! Save metadata & verify if already downloaded on disk.
      await _saveReadyMeta(
        version: meta.cleanVersion,
        notes: meta.notes,
        downloadUrl: meta.apkUrl,
        expectedSize: meta.size,
        expectedSha256: meta.sha256,
      );

      final targetFile = await _targetApkFile(meta.cleanVersion);
      if (await _verifyLocalApkFull(
        targetFile,
        expectedSize: meta.size,
        expectedSha256: meta.sha256,
      )) {
        await _saveReadyMeta(
          version: meta.cleanVersion,
          notes: meta.notes,
          downloadUrl: meta.apkUrl,
          expectedSize: meta.size,
          expectedSha256: meta.sha256,
          apkPath: targetFile.path,
        );
        await _cleanupOldApks(keepPath: targetFile.path);
        downloadState.value = AppUpdateDownloadState(
          status: UpdateStatus.readyToInstall,
          latestVersion: meta.cleanVersion,
          releaseNotes: meta.notes,
          apkFilePath: targetFile.path,
          downloadUrl: meta.apkUrl,
          expectedSize: meta.size,
          expectedSha256: meta.sha256,
          receivedBytes: meta.size,
          progress: 1.0,
        );
        return true;
      } else {
        await _safeDeleteFile(targetFile);
      }

      downloadState.value = AppUpdateDownloadState(
        status: UpdateStatus.available,
        latestVersion: meta.cleanVersion,
        releaseNotes: meta.notes,
        downloadUrl: meta.apkUrl,
        expectedSize: meta.size,
        expectedSha256: meta.sha256,
      );

      // Auto-download in background if enabled (or explicitly forced)
      if (autoDownloadEnabled.value || forceDownloadIfAvailable) {
        unawaited(downloadLatestApk());
      }
      return true;
    } catch (_) {
      if (!silent) {
        downloadState.value = downloadState.value.copyWith(
          status: UpdateStatus.error,
          errorMessage: 'Không thể kết nối mạng để kiểm tra cập nhật.',
        );
      }
      return downloadState.value.hasUpdate;
    } finally {
      _isChecking = false;
      client.close(force: true);
    }
  }

  /// Verifies APK file locally via native Android `verifyApkIntegrity`
  /// (exact size + >= 5 MB + SHA-256 + ZipFile/AndroidManifest.xml + PackageManager).
  Future<bool> _verifyLocalApkFull(
    File file, {
    int expectedSize = 0,
    String expectedSha256 = '',
  }) async {
    try {
      if (!await file.exists()) return false;
      final len = await file.length();
      if (len < _minValidApkBytes) return false;
      if (expectedSize > 0 && len != expectedSize) return false;

      if (Platform.isAndroid) {
        final res = await NativeBridge.verifyApkIntegrity(
          path: file.path,
          expectedSize: expectedSize,
          expectedSha256: expectedSha256,
        );
        return res.ok;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  bool _looksLikeHtmlOrJsonError(List<int> bytes) {
    if (bytes.length < 4) return false;
    final prefix = utf8.decode(bytes.take(16).toList(), allowMalformed: true).trimLeft().toLowerCase();
    return prefix.startsWith('<!doc') ||
        prefix.startsWith('<html') ||
        prefix.startsWith('<?xml') ||
        prefix.startsWith('{"');
  }

  bool _hasZipMagic(List<int> bytes) {
    return bytes.length >= 4 &&
        bytes[0] == 0x50 &&
        bytes[1] == 0x4B &&
        bytes[2] == 0x03 &&
        bytes[3] == 0x04;
  }

  /// Atomic Download + Range Resume + Fail-Fast In-Stream Verification + Streaming SHA-256 + 3x Retry.
  Future<void> downloadLatestApk() async {
    final st = downloadState.value;
    final url = st.downloadUrl;
    final ver = st.latestVersion;
    if (url == null || url.isEmpty || ver == null || ver.isEmpty) {
      await checkForUpdates(silent: false, forceDownloadIfAvailable: true);
      return;
    }
    if (st.status == UpdateStatus.downloading) return;

    _downloadGeneration++;
    final gen = _downloadGeneration;
    final expectedSize = st.expectedSize;
    final expectedSha = st.expectedSha256 ?? '';

    final targetFile = await _targetApkFile(ver);
    final partFile = File('${targetFile.path}.part');

    // If a verified APK is already sitting on disk, don't redownload!
    if (await _verifyLocalApkFull(
      targetFile,
      expectedSize: expectedSize,
      expectedSha256: expectedSha,
    )) {
      await _finalizeReady(targetFile: targetFile, version: ver, url: url, expectedSize: expectedSize, expectedSha: expectedSha);
      return;
    } else {
      await _safeDeleteFile(targetFile);
    }

    downloadState.value = st.copyWith(
      status: UpdateStatus.downloading,
      progress: 0.0,
      receivedBytes: 0,
      errorMessage: null,
    );
    await NativeBridge.showDownloadProgressNotification(
      version: ver,
      progressPercent: 0,
      indeterminate: expectedSize <= 0,
    );

    String lastError = 'Không thể tải bản cập nhật. Vui lòng kiểm tra mạng rồi thử lại.';

    for (int attempt = 1; attempt <= _maxRetries; attempt++) {
      if (gen != _downloadGeneration) return;

      final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
      _activeDownloadClient = client;
      IOSink? sink;

      try {
        int existingBytes = 0;
        if (await partFile.exists()) {
          existingBytes = await partFile.length();
          if (expectedSize > 0 && existingBytes >= expectedSize) {
            await _safeDeleteFile(partFile);
            existingBytes = 0;
          }
        }

        final req = await client.getUrl(Uri.parse(url)).timeout(const Duration(seconds: 20));
        req.headers.set('User-Agent', 'KaraokeProDNT/$kAppVersion');
        if (existingBytes > 0) {
          req.headers.set('Range', 'bytes=$existingBytes-');
        }

        final resp = await req.close().timeout(const Duration(seconds: 20));
        if (gen != _downloadGeneration) {
          await resp.drain<void>().timeout(const Duration(seconds: 3), onTimeout: () {});
          return;
        }

        // Handle HTTP 416 Range Not Satisfiable -> delete .part and restart cleanly from 0
        if (resp.statusCode == 416) {
          await resp.drain<void>().timeout(const Duration(seconds: 5), onTimeout: () {});
          await _safeDeleteFile(partFile);
          throw const _FatalDownloadException('Phạm vi tải nối không hợp lệ (HTTP 416), đang tải lại từ đầu.');
        }

        if (resp.statusCode != 200 && resp.statusCode != 206) {
          await resp.drain<void>().timeout(const Duration(seconds: 5), onTimeout: () {});
          await _safeDeleteFile(partFile);
          throw _FatalDownloadException('Máy chủ trả mã lỗi HTTP ${resp.statusCode}.');
        }

        // Fail-Fast #1 (Header at 0%): Reject HTML/text/JSON responses (captive portal / error page)
        final contentType = (resp.headers.contentType?.mimeType ?? '').toLowerCase();
        if (contentType.startsWith('text/') || contentType == 'application/json') {
          await resp.drain<void>().timeout(const Duration(seconds: 5), onTimeout: () {});
          await _safeDeleteFile(partFile);
          throw _FatalDownloadException('Phản hồi máy chủ không phải file APK ($contentType).');
        }

        final isPartial = resp.statusCode == 206 && existingBytes > 0;
        if (!isPartial && existingBytes > 0) {
          // Server ignored Range header and sent full 200 -> reset .part
          await _safeDeleteFile(partFile);
          existingBytes = 0;
        }

        final respLen = resp.contentLength;
        final totalBytes = respLen > 0 ? (existingBytes + respLen) : expectedSize;

        // Fail-Fast #2 (Header at 0%): Reject exact size mismatch immediately
        if (expectedSize > 0 && respLen > 0 && (existingBytes + respLen) != expectedSize) {
          await resp.drain<void>().timeout(const Duration(seconds: 5), onTimeout: () {});
          await _safeDeleteFile(partFile);
          throw const _FatalDownloadException('Dung lượng tệp từ máy chủ không khớp bản phát hành.');
        }

        // Prepare Streaming SHA-256 on RAM
        final digestCollector = _DigestCollector();
        final shaSink = sha256.startChunkedConversion(digestCollector);

        // If resuming a partial file, verify its magic bytes and feed existing bytes into SHA-256
        if (isPartial) {
          bool checkedExistingMagic = false;
          await for (final existingChunk in partFile.openRead()) {
            if (!checkedExistingMagic) {
              if (!_hasZipMagic(existingChunk) || _looksLikeHtmlOrJsonError(existingChunk)) {
                shaSink.close();
                await resp.drain<void>().timeout(const Duration(seconds: 3), onTimeout: () {});
                await _safeDeleteFile(partFile);
                throw const _FatalDownloadException('Tệp tải dở bị hỏng header, đang tải lại từ đầu.');
              }
              checkedExistingMagic = true;
            }
            shaSink.add(existingChunk);
          }
        }

        final activeSink = partFile.openWrite(mode: isPartial ? FileMode.append : FileMode.write);
        sink = activeSink;
        int received = existingBytes;
        bool checkedFirstChunk = isPartial;
        final firstChunkBuffer = <int>[];
        int lastPct = -1;
        int lastEmitMs = 0;

        await for (final chunk in resp.timeout(const Duration(seconds: 25))) {
          if (gen != _downloadGeneration) break;

          // Fail-Fast #3 (First chunk < 1s): Verify PK\x03\x04 ZIP/APK magic bytes & reject HTML/XML/JSON
          if (!checkedFirstChunk) {
            firstChunkBuffer.addAll(chunk);
            if (firstChunkBuffer.length >= 4) {
              if (_looksLikeHtmlOrJsonError(firstChunkBuffer) || !_hasZipMagic(firstChunkBuffer)) {
                throw const _FatalDownloadException('Dữ liệu tải về không phải gói APK hợp lệ (sai chữ ký PK).');
              }
              checkedFirstChunk = true;
            }
          }

          received += chunk.length;

          // Fail-Fast #4 (In-stream): Abort immediately if received exceeds expectedSize
          if (expectedSize > 0 && received > expectedSize) {
            throw const _FatalDownloadException('Dữ liệu tải về vượt quá dung lượng chuẩn.');
          }

          activeSink.add(chunk);
          shaSink.add(chunk);

          if (totalBytes > 0) {
            final p = (received / totalBytes).clamp(0.0, 0.99);
            final pct = (p * 100).round();
            final nowMs = DateTime.now().millisecondsSinceEpoch;
            if (pct != lastPct && (nowMs - lastEmitMs >= 180 || pct >= 99)) {
              lastPct = pct;
              lastEmitMs = nowMs;
              downloadState.value = downloadState.value.copyWith(
                status: UpdateStatus.downloading,
                receivedBytes: received,
                progress: p,
              );
              NativeBridge.showDownloadProgressNotification(
                version: ver,
                progressPercent: pct,
              );
            }
          }
        }

        await activeSink.flush();
        await activeSink.close();
        sink = null;
        shaSink.close();

        if (gen != _downloadGeneration) {
          return;
        }

        if (!checkedFirstChunk) {
          await _safeDeleteFile(partFile);
          throw const _FatalDownloadException('Tệp tải về rỗng hoặc bị ngắt quá sớm.');
        }

        if (expectedSize > 0 && received != expectedSize) {
          await _safeDeleteFile(partFile);
          throw const _FatalDownloadException('Tệp tải về bị thiếu dung lượng.');
        }

        // Verify streaming SHA-256 right away before invoking native ZipFile/PackageManager check
        final computedSha = digestCollector.value?.toString().toLowerCase() ?? '';
        if (expectedSha.isNotEmpty && computedSha != expectedSha.toLowerCase()) {
          await _safeDeleteFile(partFile);
          throw const _FatalDownloadException('Mã kiểm tra SHA-256 không khớp bản phát hành.');
        }

        // Final Native Android APK integrity verification BEFORE atomic rename .part -> .apk
        if (Platform.isAndroid) {
          final integrity = await NativeBridge.verifyApkIntegrity(
            path: partFile.path,
            expectedSize: expectedSize,
            expectedSha256: expectedSha,
          );
          if (!integrity.ok) {
            await _safeDeleteFile(partFile);
            throw _FatalDownloadException(
              integrity.reason.isNotEmpty ? integrity.reason : 'Gói APK không đạt kiểm tra toàn vẹn.',
            );
          }
        }

        // Atomic rename .apk.part -> .apk & cleanup old APKs
        await _safeDeleteFile(targetFile);
        await partFile.rename(targetFile.path);
        await _cleanupOldApks(keepPath: targetFile.path);

        await _finalizeReady(
          targetFile: targetFile,
          version: ver,
          url: url,
          expectedSize: expectedSize > 0 ? expectedSize : received,
          expectedSha: expectedSha.isNotEmpty ? expectedSha : computedSha,
        );
        return;
      } catch (e) {
        if (sink != null) {
          try {
            await sink.close();
          } catch (_) {}
          sink = null;
        }
        // Mandatory rule: ALWAYS purge corrupt .part before retrying on integrity/fatal errors
        if (e is _FatalDownloadException || e is FormatException) {
          await _safeDeleteFile(partFile);
          lastError = e.toString();
        } else if (e is TimeoutException) {
          lastError = 'Kết nối tải bị gián đoạn hoặc quá chậm.';
        } else {
          lastError = 'Lỗi kết nối mạng khi tải bản cập nhật.';
        }

        if (gen != _downloadGeneration) return;

        if (attempt < _maxRetries) {
          // Backoff 1.5s, 3.0s
          final delayMs = attempt == 1 ? 1500 : 3000;
          await Future<void>.delayed(Duration(milliseconds: delayMs));
        } else {
          // Exhausted all 3 retries: purge any broken .part file so next try is clean
          await _safeDeleteFile(partFile);
        }
      } finally {
        if (_activeDownloadClient == client) {
          _activeDownloadClient = null;
        }
        client.close(force: true);
      }
    }

    if (gen != _downloadGeneration) return;
    await NativeBridge.cancelDownloadProgressNotification();
    downloadState.value = downloadState.value.copyWith(
      status: UpdateStatus.error,
      progress: 0.0,
      receivedBytes: 0,
      errorMessage: '$lastError Vui lòng bấm Thử lại hoặc tải qua trình duyệt.',
    );
  }

  Future<void> _finalizeReady({
    required File targetFile,
    required String version,
    required String url,
    required int expectedSize,
    required String expectedSha,
  }) async {
    await NativeBridge.cancelDownloadProgressNotification();
    await _saveReadyMeta(
      version: version,
      notes: downloadState.value.releaseNotes ?? '',
      downloadUrl: url,
      expectedSize: expectedSize,
      expectedSha256: expectedSha,
      apkPath: targetFile.path,
    );

    downloadState.value = downloadState.value.copyWith(
      status: UpdateStatus.readyToInstall,
      apkFilePath: targetFile.path,
      expectedSize: expectedSize,
      expectedSha256: expectedSha,
      receivedBytes: expectedSize,
      progress: 1.0,
      errorMessage: null,
    );

    if (_lastNotifiedVersion != version) {
      _lastNotifiedVersion = version;
      await NativeBridge.showUpdateReadyNotification(
        version: version,
        apkPath: targetFile.path,
      );
    }
  }

  Future<String> installReadyApk() async {
    final st = downloadState.value;
    final path = st.apkFilePath;
    if (path == null || path.isEmpty) {
      return 'MISSING';
    }
    final file = File(path);
    final ok = await _verifyLocalApkFull(
      file,
      expectedSize: st.expectedSize,
      expectedSha256: st.expectedSha256 ?? '',
    );
    if (!ok) {
      await _safeDeleteFile(file);
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefReadyApkPath);
      downloadState.value = st.copyWith(
        status: UpdateStatus.error,
        clearApkFilePath: true,
        progress: 0.0,
        receivedBytes: 0,
        errorMessage: 'Gói APK đã tải bị lỗi hoặc thiếu. Đang xóa gói cũ để tải lại...',
      );
      return 'CORRUPT';
    }
    return NativeBridge.installApk(path);
  }
}
