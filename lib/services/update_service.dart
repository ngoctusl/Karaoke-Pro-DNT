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
    double? progress,
    String? errorMessage,
    bool? isForcedLocked,
  }) {
    return UpdateState(
      status: status ?? this.status,
      latestVersion: latestVersion ?? this.latestVersion,
      releaseNotes: releaseNotes ?? this.releaseNotes,
      apkFilePath: apkFilePath ?? this.apkFilePath,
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

  final ValueNotifier<UpdateState> state = ValueNotifier(const UpdateState());
  final ValueNotifier<bool> isLocked = ValueNotifier(false);
  Timer? _pollTimer;
  String? _pendingDownloadUrl;
  String? _lastNotifiedVersion;
  String? _lastEtag;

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

    final savedNotes = prefs.getString(_prefForcedNotes) ?? '';
    final savedApk = prefs.getString(_prefForcedApk);
    _pendingDownloadUrl = prefs.getString(_prefForcedUrl);

    if (savedApk != null && savedApk.isNotEmpty) {
      final f = File(savedApk);
      if (await f.exists() && await f.length() > 100000) {
        state.value = UpdateState(
          status: UpdateStatus.readyToInstall,
          latestVersion: savedVer,
          releaseNotes: savedNotes,
          apkFilePath: savedApk,
          progress: 1.0,
          isForcedLocked: true,
        );
        return;
      }
    }

    // Update was detected previously, APK not yet downloaded (or deleted): stay locked!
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
    await prefs.remove(_prefForcedVer);
    await prefs.remove(_prefForcedNotes);
    await prefs.remove(_prefForcedApk);
    await prefs.remove(_prefForcedUrl);
  }

  void startBackgroundPolling() {
    _pollTimer?.cancel();
    // Immediate check on launch
    checkForUpdates(silent: true);
    // Poll every 5 minutes
    _pollTimer = Timer.periodic(const Duration(minutes: 10), (_) {
      checkForUpdates(silent: true);
    });
  }

  void stopBackgroundPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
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
      final req = await client.getUrl(latestUri);
      req.followRedirects = false;
      req.headers.set('User-Agent', 'Mozilla/5.0 (Android; KaraokeProDNT/$kAppVersion)');
      final resp = await req.close();
      final loc = resp.headers.value(HttpHeaders.locationHeader) ?? '';
      await resp.drain<void>();

      final tagMatch = RegExp(r'/releases/tag/([^/?#]+)').firstMatch(loc);
      if (tagMatch == null) return null;
      final tag = Uri.decodeComponent(tagMatch.group(1)!);

      // Fetch expanded_assets HTML fragment to find the exact .apk download URL
      final assetsUri = Uri.parse(
        'https://github.com/$kDefaultGitHubRepo/releases/expanded_assets/${Uri.encodeComponent(tag)}',
      );
      final aReq = await client.getUrl(assetsUri);
      aReq.headers.set('User-Agent', 'Mozilla/5.0 (Android; KaraokeProDNT/$kAppVersion)');
      final aResp = await aReq.close();
      if (aResp.statusCode != 200) {
        await aResp.drain<void>();
        return null;
      }
      final html = await utf8.decodeStream(aResp);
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

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      String tagName = '';
      String notes = '';
      String? apkUrl;

      final uri = Uri.parse('https://api.github.com/repos/$kDefaultGitHubRepo/releases/latest');
      final req = await client.getUrl(uri);
      req.headers.set('Accept', 'application/vnd.github+json');
      req.headers.set('User-Agent', 'KaraokeProDNT/$kAppVersion');
      if (_lastEtag != null && _lastEtag!.isNotEmpty && silent) {
        req.headers.set('If-None-Match', _lastEtag!);
      }

      final resp = await req.close();
      if (resp.statusCode == 304) {
        await resp.drain<void>();
        return;
      }
      if (resp.statusCode == 404) {
        await resp.drain<void>();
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
        final bodyText = await utf8.decodeStream(resp);
        final data = jsonDecode(bodyText) as Map<String, dynamic>;
        tagName = (data['tag_name'] ?? '').toString();
        notes = (data['body'] ?? '').toString().trim();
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
        await resp.drain<void>();
        // Fallback directly to github.com/releases/latest (no API 403/429 rate limit!)
        final fallback = await _fetchLatestReleaseViaWebFallback(client);
        if (fallback == null) {
          if (!silent || wasLocked) {
            state.value = state.value.copyWith(
              status: wasLocked ? UpdateStatus.available : UpdateStatus.error,
              errorMessage: 'Không kiểm tra được máy chủ (mã ${resp.statusCode}). Vui lòng kiểm tra mạng.',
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
      if (await existingFile.exists() && await existingFile.length() > 100000) {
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
        // Keep locked when offline! If APK is already downloaded, keep readyToInstall; else show offline message.
        final apk = state.value.apkFilePath;
        final hasLocalApk = apk != null && apk.isNotEmpty && await File(apk).exists();
        state.value = state.value.copyWith(
          status: hasLocalApk ? UpdateStatus.readyToInstall : UpdateStatus.error,
          errorMessage: hasLocalApk
              ? null
              : 'Mất kết nối mạng. Vui lòng bật Wi-Fi hoặc 4G/5G để tải bản buộc cập nhật.',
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
    if (url == null || ver == null) {
      await checkForUpdates(silent: false);
      return;
    }

    state.value = state.value.copyWith(
      status: UpdateStatus.downloading,
      progress: 0.0,
      errorMessage: null,
      isForcedLocked: true,
    );

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set('User-Agent', 'KaraokeProDNT/$kAppVersion');
      final resp = await req.close();
      if (resp.statusCode != 200) {
        state.value = state.value.copyWith(
          status: UpdateStatus.error,
          errorMessage: 'Tải bản cập nhật thất bại (mã ${resp.statusCode}). Vui lòng thử lại.',
          isForcedLocked: true,
        );
        return;
      }

      final file = await _targetApkFile(ver);
      final sink = file.openWrite();
      final totalBytes = resp.contentLength;
      int received = 0;

      int lastPct = -1;
      int lastEmitMs = 0;
      await for (final chunk in resp) {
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

      await _saveForcedLock(
        version: ver,
        notes: state.value.releaseNotes ?? '',
        downloadUrl: url,
        apkPath: file.path,
      );

      state.value = state.value.copyWith(
        status: UpdateStatus.readyToInstall,
        apkFilePath: file.path,
        progress: 1.0,
        errorMessage: null,
        isForcedLocked: true,
      );

      if (_lastNotifiedVersion != ver) {
        _lastNotifiedVersion = ver;
        await NativeBridge.showOvertimeNotification(
          id: 9002,
          title: 'Buộc cập nhật Karaoke Pro v$ver',
          body: 'Bản mới đã tải xong. Hãy cài đặt ngay để tiếp tục sử dụng ứng dụng.',
        );
      }
    } catch (_) {
      state.value = state.value.copyWith(
        status: UpdateStatus.error,
        errorMessage: 'Không thể tải bản cập nhật (mất kết nối mạng). Hãy bật mạng và bấm Thử lại.',
        isForcedLocked: true,
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<String> installReadyApk() async {
    final path = state.value.apkFilePath;
    if (path == null || path.isEmpty || !await File(path).exists()) {
      return 'MISSING';
    }
    return NativeBridge.installApk(path);
  }
}
