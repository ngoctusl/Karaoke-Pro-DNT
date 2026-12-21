import 'dart:async';
import 'dart:convert';
import 'dart:io';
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

class UpdateState {
  final UpdateStatus status;
  final String? latestVersion;
  final String? releaseNotes;
  final String? apkFilePath;
  final double progress; // 0.0 - 1.0
  final String? errorMessage;
  final bool isForcedLocked;

  const UpdateState({
    this.status = UpdateStatus.idle,
    this.latestVersion,
    this.releaseNotes,
    this.apkFilePath,
    this.progress = 0,
    this.errorMessage,
    this.isForcedLocked = false,
  });

  bool get hasUpdate =>
      isForcedLocked ||
      status == UpdateStatus.available ||
      status == UpdateStatus.downloading ||
      status == UpdateStatus.readyToInstall;

  UpdateState copyWith({
    UpdateStatus? status,
    String? latestVersion,
    String? releaseNotes,
    String? apkFilePath,
    bool clearApkFilePath = false,
    double? progress,
    String? errorMessage,
    bool? isForcedLocked,
  }) {
    return UpdateState(
      status: status ?? this.status,
      latestVersion: latestVersion ?? this.latestVersion,
      releaseNotes: releaseNotes ?? this.releaseNotes,
      apkFilePath: clearApkFilePath ? null : (apkFilePath ?? this.apkFilePath),
      progress: progress ?? this.progress,
      errorMessage: errorMessage,
      isForcedLocked: isForcedLocked ?? this.isForcedLocked,
    );
  }
}

class UpdateService {
  static final UpdateService instance = UpdateService._();
  UpdateService._() {
    state.addListener(() {
      final locked = state.value.isForcedLocked;
      if (isLocked.value != locked) {
        isLocked.value = locked;
      }
    });
  }

  static const String _prefForcedVer = 'forced_update_version';
  static const String _prefForcedNotes = 'forced_update_notes';
  static const String _prefForcedApk = 'forced_update_apk_path';
  static const String _prefForcedUrl = 'forced_update_url';
  static const String _prefForcedDownloadId = 'forced_update_download_id';
  static const int _minValidApkBytes = 1024 * 1024; // 1 MB minimum for valid Flutter APK

  final ValueNotifier<UpdateState> state = ValueNotifier(const UpdateState());
  final ValueNotifier<bool> isLocked = ValueNotifier(false);
  Timer? _pollTimer;
  Timer? _dmPollTimer;
  int? _activeDownloadId;
  bool _isPollingDm = false;
  String? _pendingDownloadUrl;
  String? _lastNotifiedVersion;
  String? _lastEtag;

  HttpClient? _activeDownloadClient;
  int _downloadGeneration = 0;

  /// Extracts only the latest (topmost) version section from multi-version
  /// markdown release notes so the update UI never dumps old version history.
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
      out.add(line);
    }
    return out
        .join('\n')
        .replaceAll(RegExp(r'^#{1,6}\s*', multiLine: true), '')
        .replaceAll('**', '')
        .replaceAll('`', '')
        .trim();
  }

  /// Validates that [file] exists, is at least 1 MB, and begins with the ZIP/APK
  /// magic header (`PK\x03\x04`) so truncated or HTML error responses are rejected.
  Future<bool> _isValidApkFile(File file) async {
    try {
      if (!await file.exists()) return false;
      final len = await file.length();
      if (len < _minValidApkBytes) return false;
      final raf = await file.open();
      try {
        final header = await raf.read(4);
        if (header.length < 4) return false;
        return header[0] == 0x50 &&
            header[1] == 0x4B &&
            header[2] == 0x03 &&
            header[3] == 0x04;
      } finally {
        await raf.close();
      }
    } catch (_) {
      return false;
    }
  }

  Future<void> _safeDeleteFile(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }

  /// Loads any previously detected mandatory update from disk so the app stays
  /// locked even if the user disables internet or restarts the app without installing.
  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final savedVer = prefs.getString(_prefForcedVer);
    if (savedVer == null || savedVer.isEmpty) return;

    if (!_isNewer(savedVer)) {
      // User has already upgraded to >= savedVer: clear lock!
      await _clearForcedLock(prefs);
      return;
    }

    final savedNotes = extractLatestReleaseNotes(prefs.getString(_prefForcedNotes) ?? '');
    final savedApk = prefs.getString(_prefForcedApk);
    _pendingDownloadUrl = prefs.getString(_prefForcedUrl);
    final savedDlId = prefs.getInt(_prefForcedDownloadId);

    if (savedApk != null && savedApk.isNotEmpty) {
      final f = File(savedApk);
      if (await _isValidApkFile(f)) {
        state.value = UpdateState(
          status: UpdateStatus.readyToInstall,
          latestVersion: savedVer,
          releaseNotes: savedNotes,
          apkFilePath: savedApk,
          progress: 1.0,
          isForcedLocked: true,
        );
        return;
      } else {
        // Corrupt or incomplete APK from an earlier failed download — delete it!
        await _safeDeleteFile(f);
        await prefs.remove(_prefForcedApk);
      }
    }

    if (savedDlId != null && savedDlId > 0) {
      _activeDownloadId = savedDlId;
      state.value = UpdateState(
        status: UpdateStatus.downloading,
        latestVersion: savedVer,
        releaseNotes: savedNotes,
        progress: 0.0,
        isForcedLocked: true,
      );
      await _pollNativeDownloadOnce();
      if (_activeDownloadId != null && state.value.status == UpdateStatus.downloading) {
        _startNativeDownloadPolling();
      }
      return;
    }

    // Update was detected previously, APK not yet downloaded (or corrupt/deleted): stay locked!
    state.value = UpdateState(
      status: UpdateStatus.available,
      latestVersion: savedVer,
      releaseNotes: savedNotes,
      isForcedLocked: true,
    );
  }

  Future<void> _saveForcedLock({
    required String version,
    required String notes,
    required String downloadUrl,
    String? apkPath,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefForcedVer, version);
    await prefs.setString(_prefForcedNotes, notes);
    await prefs.setString(_prefForcedUrl, downloadUrl);
    if (apkPath != null && apkPath.isNotEmpty) {
      await prefs.setString(_prefForcedApk, apkPath);
    }
  }

  Future<void> _clearForcedLock(SharedPreferences prefs) async {
    final oldDlId = prefs.getInt(_prefForcedDownloadId);
    if (oldDlId != null && oldDlId > 0) {
      await NativeBridge.cancelBackgroundApkDownload(oldDlId);
    }
    _stopNativeDownloadPolling();
    _activeDownloadId = null;
    await prefs.remove(_prefForcedVer);
    await prefs.remove(_prefForcedNotes);
    await prefs.remove(_prefForcedApk);
    await prefs.remove(_prefForcedUrl);
    await prefs.remove(_prefForcedDownloadId);
  }

  /// Syncs immediately with Android DownloadManager when the app returns to foreground.
  Future<void> syncBackgroundDownloadOnResume() async {
    if (_activeDownloadId == null) {
      final prefs = await SharedPreferences.getInstance();
      final savedDlId = prefs.getInt(_prefForcedDownloadId);
      if (savedDlId != null && savedDlId > 0) {
        _activeDownloadId = savedDlId;
      }
    }
    if (_activeDownloadId != null && _activeDownloadId! > 0) {
      await _pollNativeDownloadOnce();
      if (_activeDownloadId != null && state.value.status == UpdateStatus.downloading) {
        _startNativeDownloadPolling();
      }
    }
  }

  void _stopNativeDownloadPolling() {
    _dmPollTimer?.cancel();
    _dmPollTimer = null;
  }

  void _startNativeDownloadPolling() {
    _dmPollTimer?.cancel();
    _dmPollTimer = Timer.periodic(const Duration(milliseconds: 650), (_) {
      _pollNativeDownloadOnce();
    });
  }

  Future<void> _finalizeReadyApk({
    required String version,
    required String url,
    required String apkPath,
  }) async {
    await _saveForcedLock(
      version: version,
      notes: state.value.releaseNotes ?? '',
      downloadUrl: url,
      apkPath: apkPath,
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefForcedDownloadId);
    _activeDownloadId = null;
    _stopNativeDownloadPolling();

    state.value = state.value.copyWith(
      status: UpdateStatus.readyToInstall,
      apkFilePath: apkPath,
      progress: 1.0,
      errorMessage: null,
      isForcedLocked: true,
    );

    if (_lastNotifiedVersion != version) {
      _lastNotifiedVersion = version;
      await NativeBridge.showOvertimeNotification(
        id: 9002,
        title: 'Cập nhật Karaoke Pro v$version',
        body: 'Bản mới đã tải xong. Hãy cài đặt ngay để tiếp tục sử dụng ứng dụng.',
      );
    }
  }

  Future<void> _pollNativeDownloadOnce() async {
    final dlId = _activeDownloadId;
    if (dlId == null || dlId <= 0 || _isPollingDm) return;
    _isPollingDm = true;
    try {
      final info = await NativeBridge.getBackgroundApkDownloadStatus(dlId);
      if (_activeDownloadId != dlId) return;

      final status = (info['status'] ?? 'NOT_FOUND').toString();
      final downloaded = (info['bytesDownloaded'] as num?)?.toInt() ?? 0;
      final total = (info['bytesTotal'] as num?)?.toInt() ?? 0;
      final localPath = (info['localPath'] ?? '').toString();

      if (status == 'PENDING' || status == 'RUNNING' || status == 'PAUSED') {
        final p = total > 0 ? (downloaded / total).clamp(0.0, 0.99) : state.value.progress;
        state.value = state.value.copyWith(
          status: UpdateStatus.downloading,
          progress: p,
          errorMessage: null,
          isForcedLocked: true,
        );
        return;
      }

      if (status == 'SUCCESSFUL') {
        final ver = state.value.latestVersion ?? '';
        final url = _pendingDownloadUrl ?? '';
        if (localPath.isNotEmpty && await _isValidApkFile(File(localPath))) {
          await _finalizeReadyApk(version: ver, url: url, apkPath: localPath);
        } else {
          if (localPath.isNotEmpty) {
            await _safeDeleteFile(File(localPath));
          }
          _stopNativeDownloadPolling();
          _activeDownloadId = null;
          final prefs = await SharedPreferences.getInstance();
          await prefs.remove(_prefForcedDownloadId);
          state.value = state.value.copyWith(
            status: UpdateStatus.error,
            progress: 0.0,
            errorMessage: 'Gói APK tải về bị lỗi định dạng. Vui lòng bấm Tải lại hoặc tải qua trình duyệt.',
            isForcedLocked: true,
          );
        }
        return;
      }

      // FAILED or NOT_FOUND
      _stopNativeDownloadPolling();
      _activeDownloadId = null;
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefForcedDownloadId);
      state.value = state.value.copyWith(
        status: UpdateStatus.error,
        progress: 0.0,
        errorMessage: 'Tải bản cập nhật nền bị gián đoạn. Vui lòng kiểm tra mạng rồi bấm Tải lại.',
        isForcedLocked: true,
      );
    } catch (_) {
      // Transient query issue: keep polling on next tick
    } finally {
      _isPollingDm = false;
    }
  }

  void startBackgroundPolling() {
    _pollTimer?.cancel();
    // Immediate check on launch
    checkForUpdates(silent: true);
    // Poll every 10 minutes
    _pollTimer = Timer.periodic(const Duration(minutes: 10), (_) {
      checkForUpdates(silent: true);
    });
  }

  void stopBackgroundPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
    _stopNativeDownloadPolling();
  }

  /// Immediately aborts any in-flight APK download so the user is never stuck.
  void cancelDownload() {
    _downloadGeneration++;
    _stopNativeDownloadPolling();
    final dlId = _activeDownloadId;
    _activeDownloadId = null;
    if (dlId != null && dlId > 0) {
      NativeBridge.cancelBackgroundApkDownload(dlId);
      SharedPreferences.getInstance().then((p) => p.remove(_prefForcedDownloadId));
    }
    try {
      _activeDownloadClient?.close(force: true);
    } catch (_) {}
    _activeDownloadClient = null;
    if (state.value.status == UpdateStatus.downloading ||
        state.value.status == UpdateStatus.checking) {
      state.value = state.value.copyWith(
        status: UpdateStatus.error,
        progress: 0.0,
        errorMessage: 'Đã hủy tải bản cập nhật. Bấm "Tải lại bản cập nhật" hoặc tải qua trình duyệt.',
        isForcedLocked: state.value.isForcedLocked,
      );
    }
  }

  /// Deletes any cached/corrupt APK, refreshes the latest release URL, and downloads cleanly.
  Future<void> redownloadLatestApk() async {
    _downloadGeneration++;
    _stopNativeDownloadPolling();
    final dlId = _activeDownloadId;
    _activeDownloadId = null;
    if (dlId != null && dlId > 0) {
      await NativeBridge.cancelBackgroundApkDownload(dlId);
    }
    try {
      _activeDownloadClient?.close(force: true);
    } catch (_) {}
    _activeDownloadClient = null;

    final existingPath = state.value.apkFilePath;
    if (existingPath != null && existingPath.isNotEmpty) {
      await _safeDeleteFile(File(existingPath));
      await _safeDeleteFile(File('$existingPath.part'));
    }
    final ver = state.value.latestVersion;
    if (ver != null && ver.isNotEmpty) {
      final target = await _targetApkFile(ver);
      await _safeDeleteFile(target);
      await _safeDeleteFile(File('${target.path}.part'));
    }

    final prefs = await SharedPreferences.getInstance();
    final savedDlId = prefs.getInt(_prefForcedDownloadId);
    if (savedDlId != null && savedDlId > 0) {
      await NativeBridge.cancelBackgroundApkDownload(savedDlId);
    }
    await prefs.remove(_prefForcedApk);
    await prefs.remove(_prefForcedDownloadId);
    _pendingDownloadUrl = null;
    _lastEtag = null;

    state.value = state.value.copyWith(
      status: UpdateStatus.checking,
      clearApkFilePath: true,
      progress: 0.0,
      errorMessage: null,
      isForcedLocked: state.value.isForcedLocked,
    );

    await checkForUpdates(silent: false);
  }

  /// Opens the direct APK URL (or GitHub Releases latest page) in the system browser
  /// as an always-available escape hatch if in-app download or install fails.
  Future<void> openDownloadInBrowser() async {
    final fallbackUrl = 'https://github.com/$kDefaultGitHubRepo/releases/latest';
    final url = (_pendingDownloadUrl != null && _pendingDownloadUrl!.startsWith('https://'))
        ? _pendingDownloadUrl!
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

  Future<Map<String, String>?> _fetchLatestReleaseViaWebFallback(HttpClient client) async {
    try {
      final latestUri = Uri.parse('https://github.com/$kDefaultGitHubRepo/releases/latest');
      final req = await client.getUrl(latestUri).timeout(const Duration(seconds: 12));
      req.followRedirects = false;
      req.headers.set('User-Agent', 'Mozilla/5.0 (Android; KaraokeProDNT/$kAppVersion)');
      final resp = await req.close().timeout(const Duration(seconds: 12));
      final loc = resp.headers.value(HttpHeaders.locationHeader) ?? '';
      await resp.drain<void>().timeout(const Duration(seconds: 8));

      final tagMatch = RegExp(r'/releases/tag/([^/?#]+)').firstMatch(loc);
      if (tagMatch == null) return null;
      final tag = Uri.decodeComponent(tagMatch.group(1)!);

      // Fetch expanded_assets HTML fragment to find the exact .apk download URL
      final assetsUri = Uri.parse(
        'https://github.com/$kDefaultGitHubRepo/releases/expanded_assets/${Uri.encodeComponent(tag)}',
      );
      final aReq = await client.getUrl(assetsUri).timeout(const Duration(seconds: 12));
      aReq.headers.set('User-Agent', 'Mozilla/5.0 (Android; KaraokeProDNT/$kAppVersion)');
      final aResp = await aReq.close().timeout(const Duration(seconds: 12));
      if (aResp.statusCode != 200) {
        await aResp.drain<void>().timeout(const Duration(seconds: 8));
        return null;
      }
      final html = await utf8.decodeStream(aResp).timeout(const Duration(seconds: 15));
      final apkMatch = RegExp(r'href="(/[^"]+/releases/download/[^"]+\.apk)"').firstMatch(html);
      if (apkMatch == null) return null;
      final apkUrl = 'https://github.com${apkMatch.group(1)!}';
      return {
        'tag': tag,
        'apkUrl': apkUrl,
        'notes': 'Bản cập nhật mới $tag đã sẵn sàng cài đặt.',
      };
    } catch (_) {
      return null;
    }
  }

  Future<void> checkForUpdates({bool silent = false}) async {
    if (state.value.status == UpdateStatus.downloading) return;
    final wasLocked = state.value.isForcedLocked;

    if (!silent) {
      state.value = state.value.copyWith(status: UpdateStatus.checking, errorMessage: null);
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      String tagName = '';
      String notes = '';
      String? apkUrl;

      final uri = Uri.parse('https://api.github.com/repos/$kDefaultGitHubRepo/releases/latest');
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 12));
      req.headers.set('Accept', 'application/vnd.github+json');
      req.headers.set('User-Agent', 'KaraokeProDNT/$kAppVersion');
      if (_lastEtag != null && _lastEtag!.isNotEmpty && silent) {
        req.headers.set('If-None-Match', _lastEtag!);
      }

      final resp = await req.close().timeout(const Duration(seconds: 12));
      if (resp.statusCode == 304) {
        await resp.drain<void>().timeout(const Duration(seconds: 8));
        return;
      }
      if (resp.statusCode == 404) {
        await resp.drain<void>().timeout(const Duration(seconds: 8));
        if (!silent && !wasLocked) {
          state.value = const UpdateState(
            status: UpdateStatus.upToDate,
            errorMessage: 'Bạn đang dùng phiên bản mới nhất.',
          );
        }
        return;
      }

      if (resp.statusCode == 200) {
        final etag = resp.headers.value('etag');
        if (etag != null && etag.isNotEmpty) _lastEtag = etag;
        final bodyText = await utf8.decodeStream(resp).timeout(const Duration(seconds: 15));
        final data = jsonDecode(bodyText) as Map<String, dynamic>;
        tagName = (data['tag_name'] ?? '').toString();
        notes = extractLatestReleaseNotes((data['body'] ?? '').toString());
        final assets = (data['assets'] as List<dynamic>?) ?? const [];
        for (final a in assets) {
          final m = a as Map<String, dynamic>;
          final name = (m['name'] ?? '').toString().toLowerCase();
          if (name.endsWith('.apk')) {
            apkUrl = (m['browser_download_url'] ?? '').toString();
            break;
          }
        }
      } else {
        await resp.drain<void>().timeout(const Duration(seconds: 8));
        // Fallback directly to github.com/releases/latest (no API 403/429 rate limit!)
        final fallback = await _fetchLatestReleaseViaWebFallback(client);
        if (fallback == null) {
          if (!silent || wasLocked) {
            state.value = state.value.copyWith(
              status: UpdateStatus.error,
              errorMessage: 'Không kiểm tra được máy chủ (mã ${resp.statusCode}). Vui lòng thử lại hoặc tải qua trình duyệt.',
              isForcedLocked: wasLocked,
            );
          }
          return;
        }
        tagName = fallback['tag'] ?? '';
        apkUrl = fallback['apkUrl'];
        notes = fallback['notes'] ?? '';
      }

      if (tagName.isEmpty || !_isNewer(tagName) || apkUrl == null || apkUrl.isEmpty) {
        if (!wasLocked) {
          state.value = const UpdateState(status: UpdateStatus.upToDate);
        } else {
          // Was locked, but no valid APK URL returned for latest release
          state.value = state.value.copyWith(
            status: UpdateStatus.error,
            errorMessage: 'Chưa tìm thấy tệp APK trên máy chủ. Hãy bấm Thử lại hoặc Tải qua trình duyệt.',
            isForcedLocked: true,
          );
        }
        return;
      }

      _pendingDownloadUrl = apkUrl;
      final cleanVer = tagName.startsWith('v') ? tagName.substring(1) : tagName;

      // Immediately persist mandatory lock so offline bypass is impossible!
      await _saveForcedLock(
        version: cleanVer,
        notes: notes,
        downloadUrl: apkUrl,
      );

      final existingFile = await _targetApkFile(cleanVer);
      if (await _isValidApkFile(existingFile)) {
        await _saveForcedLock(
          version: cleanVer,
          notes: notes,
          downloadUrl: apkUrl,
          apkPath: existingFile.path,
        );
        state.value = UpdateState(
          status: UpdateStatus.readyToInstall,
          latestVersion: cleanVer,
          releaseNotes: notes,
          apkFilePath: existingFile.path,
          progress: 1.0,
          isForcedLocked: true,
        );
        return;
      } else {
        await _safeDeleteFile(existingFile);
      }

      state.value = UpdateState(
        status: UpdateStatus.available,
        latestVersion: cleanVer,
        releaseNotes: notes,
        isForcedLocked: true,
      );

      // Always auto-download immediately!
      await downloadLatestApk();
    } catch (_) {
      if (wasLocked) {
        // Keep locked when offline! If valid APK is already downloaded, keep readyToInstall; else show offline message.
        final apk = state.value.apkFilePath;
        final hasLocalApk = apk != null && apk.isNotEmpty && await _isValidApkFile(File(apk));
        state.value = state.value.copyWith(
          status: hasLocalApk ? UpdateStatus.readyToInstall : UpdateStatus.error,
          clearApkFilePath: !hasLocalApk,
          errorMessage: hasLocalApk
              ? null
              : 'Mất kết nối mạng hoặc quá thời gian chờ. Vui lòng kiểm tra Wi-Fi/4G rồi bấm Tải lại.',
          isForcedLocked: true,
        );
      } else if (!silent) {
        state.value = const UpdateState(
          status: UpdateStatus.error,
          errorMessage: 'Không thể kết nối mạng để kiểm tra cập nhật.',
        );
      }
    } finally {
      client.close(force: true);
    }
  }

  Future<File> _targetApkFile(String version) async {
    final dir = await getApplicationSupportDirectory();
    final updatesDir = Directory('${dir.path}/updates');
    if (!await updatesDir.exists()) {
      await updatesDir.create(recursive: true);
    }
    final safeVer = version.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    return File('${updatesDir.path}/Karaoke-Pro-DNT-$safeVer.apk');
  }

  Future<void> downloadLatestApk() async {
    final url = _pendingDownloadUrl;
    final ver = state.value.latestVersion;
    if (url == null || url.isEmpty || ver == null || ver.isEmpty) {
      await checkForUpdates(silent: false);
      return;
    }

    // If Android DownloadManager is already downloading this version in background, keep tracking it!
    if (_activeDownloadId != null && _activeDownloadId! > 0) {
      await _pollNativeDownloadOnce();
      if (_activeDownloadId != null && state.value.status == UpdateStatus.downloading) {
        _startNativeDownloadPolling();
        return;
      }
      if (state.value.status == UpdateStatus.readyToInstall) {
        return;
      }
    }

    // Prefer Android system DownloadManager so download continues seamlessly when app is minimized/closed
    if (Platform.isAndroid) {
      try {
        final safeVer = ver.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
        final fileName = 'Karaoke-Pro-DNT-$safeVer.apk';
        state.value = state.value.copyWith(
          status: UpdateStatus.downloading,
          progress: 0.0,
          errorMessage: null,
          isForcedLocked: true,
        );
        final res = await NativeBridge.startBackgroundApkDownload(
          url: url,
          fileName: fileName,
          version: ver,
        );
        final dmStatus = (res['status'] ?? '').toString();
        final localPath = (res['localPath'] ?? '').toString();
        final dlId = (res['downloadId'] as num?)?.toInt() ?? -1;

        if (dmStatus == 'SUCCESSFUL' &&
            localPath.isNotEmpty &&
            await _isValidApkFile(File(localPath))) {
          await _finalizeReadyApk(version: ver, url: url, apkPath: localPath);
          return;
        }
        if (dlId > 0) {
          _activeDownloadId = dlId;
          final prefs = await SharedPreferences.getInstance();
          await prefs.setInt(_prefForcedDownloadId, dlId);
          _startNativeDownloadPolling();
          return;
        }
      } catch (_) {
        // Fallback to in-app Dart HttpClient below if DownloadManager is unavailable
      }
    }

    // Fallback: Cancel any previous hung Dart download before starting a fresh one
    _downloadGeneration++;
    final gen = _downloadGeneration;
    try {
      _activeDownloadClient?.close(force: true);
    } catch (_) {}

    state.value = state.value.copyWith(
      status: UpdateStatus.downloading,
      progress: 0.0,
      errorMessage: null,
      isForcedLocked: true,
    );

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    _activeDownloadClient = client;

    File? partFile;
    IOSink? sink;

    try {
      final req = await client.getUrl(Uri.parse(url)).timeout(const Duration(seconds: 20));
      req.headers.set('User-Agent', 'KaraokeProDNT/$kAppVersion');
      final resp = await req.close().timeout(const Duration(seconds: 20));

      if (gen != _downloadGeneration) return;

      if (resp.statusCode != 200) {
        await resp.drain<void>().timeout(const Duration(seconds: 5), onTimeout: () {});
        state.value = state.value.copyWith(
          status: UpdateStatus.error,
          progress: 0.0,
          errorMessage: 'Tải bản cập nhật thất bại (mã ${resp.statusCode}). Vui lòng bấm Tải lại hoặc tải qua trình duyệt.',
          isForcedLocked: true,
        );
        return;
      }

      final targetFile = await _targetApkFile(ver);
      partFile = File('${targetFile.path}.part');
      await _safeDeleteFile(partFile);

      sink = partFile.openWrite();
      final totalBytes = resp.contentLength;
      int received = 0;

      int lastPct = -1;
      int lastEmitMs = 0;

      // Per-chunk 25s idle timeout guarantees the stream can NEVER hang indefinitely.
      await for (final chunk in resp.timeout(const Duration(seconds: 25))) {
        if (gen != _downloadGeneration) {
          break;
        }
        sink.add(chunk);
        received += chunk.length;
        if (totalBytes > 0) {
          final p = (received / totalBytes).clamp(0.0, 1.0);
          final pct = (p * 100).round();
          final nowMs = DateTime.now().millisecondsSinceEpoch;
          if (pct != lastPct && (nowMs - lastEmitMs >= 120 || pct >= 100)) {
            lastPct = pct;
            lastEmitMs = nowMs;
            state.value = state.value.copyWith(
              status: UpdateStatus.downloading,
              progress: p,
              isForcedLocked: true,
            );
          }
        }
      }

      await sink.flush();
      await sink.close();
      sink = null;

      if (gen != _downloadGeneration) {
        await _safeDeleteFile(partFile);
        return;
      }

      // Verify full download length & valid APK/ZIP magic header before accepting!
      if (totalBytes > 0 && received < totalBytes) {
        await _safeDeleteFile(partFile);
        throw const FormatException('Tệp tải về bị đứt giữa chừng (chưa đủ dung lượng).');
      }
      if (!await _isValidApkFile(partFile)) {
        await _safeDeleteFile(partFile);
        throw const FormatException('Gói APK tải về bị lỗi định dạng.');
      }

      await _safeDeleteFile(targetFile);
      await partFile.rename(targetFile.path);
      partFile = null;

      await _saveForcedLock(
        version: ver,
        notes: state.value.releaseNotes ?? '',
        downloadUrl: url,
        apkPath: targetFile.path,
      );

      state.value = state.value.copyWith(
        status: UpdateStatus.readyToInstall,
        apkFilePath: targetFile.path,
        progress: 1.0,
        errorMessage: null,
        isForcedLocked: true,
      );

      if (_lastNotifiedVersion != ver) {
        _lastNotifiedVersion = ver;
        await NativeBridge.showOvertimeNotification(
          id: 9002,
          title: 'Cập nhật Karaoke Pro v$ver',
          body: 'Bản mới đã tải xong. Hãy cài đặt ngay để tiếp tục sử dụng ứng dụng.',
        );
      }
    } on TimeoutException {
      if (partFile != null) await _safeDeleteFile(partFile);
      if (gen != _downloadGeneration) return;
      state.value = state.value.copyWith(
        status: UpdateStatus.error,
        progress: 0.0,
        errorMessage: 'Kết nối tải quá chậm hoặc bị đứng giữa chừng. Vui lòng bấm Tải lại hoặc tải qua trình duyệt.',
        isForcedLocked: true,
      );
    } on FormatException catch (e) {
      if (partFile != null) await _safeDeleteFile(partFile);
      if (gen != _downloadGeneration) return;
      state.value = state.value.copyWith(
        status: UpdateStatus.error,
        progress: 0.0,
        errorMessage: '${e.message} Vui lòng bấm Tải lại hoặc tải qua trình duyệt.',
        isForcedLocked: true,
      );
    } catch (_) {
      if (partFile != null) await _safeDeleteFile(partFile);
      if (gen != _downloadGeneration) return;
      state.value = state.value.copyWith(
        status: UpdateStatus.error,
        progress: 0.0,
        errorMessage: 'Không thể tải bản cập nhật (lỗi mạng). Hãy bật Wi-Fi/4G rồi bấm Tải lại hoặc tải qua trình duyệt.',
        isForcedLocked: true,
      );
    } finally {
      if (sink != null) {
        try {
          await sink.close();
        } catch (_) {}
      }
      if (_activeDownloadClient == client) {
        _activeDownloadClient = null;
      }
      client.close(force: true);
    }
  }

  Future<String> installReadyApk() async {
    final path = state.value.apkFilePath;
    if (path == null || path.isEmpty) {
      return 'MISSING';
    }
    final file = File(path);
    if (!await _isValidApkFile(file)) {
      await _safeDeleteFile(file);
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefForcedApk);
      state.value = state.value.copyWith(
        status: UpdateStatus.error,
        clearApkFilePath: true,
        progress: 0.0,
        errorMessage: 'Gói APK đã tải bị lỗi hoặc hỏng. Đang xóa gói cũ để tải lại...',
        isForcedLocked: state.value.isForcedLocked,
      );
      return 'CORRUPT';
    }
    return NativeBridge.installApk(path);
  }
}
