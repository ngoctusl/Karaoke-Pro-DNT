import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../app_version.dart';
import 'native_bridge.dart';
import 'settings_service.dart';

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

  const UpdateState({
    this.status = UpdateStatus.idle,
    this.latestVersion,
    this.releaseNotes,
    this.apkFilePath,
    this.progress = 0,
    this.errorMessage,
  });

  bool get hasUpdate =>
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
  }) {
    return UpdateState(
      status: status ?? this.status,
      latestVersion: latestVersion ?? this.latestVersion,
      releaseNotes: releaseNotes ?? this.releaseNotes,
      apkFilePath: apkFilePath ?? this.apkFilePath,
      progress: progress ?? this.progress,
      errorMessage: errorMessage,
    );
  }
}

class UpdateService {
  static final UpdateService instance = UpdateService._();
  UpdateService._();

  final ValueNotifier<UpdateState> state = ValueNotifier(const UpdateState());
  Timer? _pollTimer;
  String? _pendingDownloadUrl;
  String? _lastNotifiedVersion;

  void startBackgroundPolling() {
    _pollTimer?.cancel();
    // Initial check shortly after launch
    Future<void>.delayed(const Duration(seconds: 4), () {
      checkForUpdates(silent: true);
    });
    // Poll every 15 minutes with ETag caching
    _pollTimer = Timer.periodic(const Duration(minutes: 15), (_) {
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

  Future<void> checkForUpdates({bool silent = false}) async {
    if (state.value.status == UpdateStatus.downloading) return;
    if (!silent) {
      state.value = state.value.copyWith(status: UpdateStatus.checking, errorMessage: null);
    }

    final settings = SettingsService.instance.current;
    final repo = settings.updateRepo.trim().isEmpty ? kDefaultGitHubRepo : settings.updateRepo.trim();
    final prefs = await SharedPreferences.getInstance();
    final etagKey = 'update_etag_$repo';
    final cachedEtag = silent ? prefs.getString(etagKey) : null;

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final uri = Uri.parse('https://api.github.com/repos/$repo/releases/latest');
      final req = await client.getUrl(uri);
      req.headers.set('Accept', 'application/vnd.github+json');
      req.headers.set('User-Agent', 'KaraokeProDNT/$kAppVersion');
      if (cachedEtag != null && cachedEtag.isNotEmpty) {
        req.headers.set('If-None-Match', cachedEtag);
      }

      final resp = await req.close();
      if (resp.statusCode == 304) {
        if (!silent && !state.value.hasUpdate) {
          state.value = const UpdateState(status: UpdateStatus.upToDate);
        }
        return;
      }

      if (resp.statusCode == 404) {
        if (!silent) {
          state.value = const UpdateState(
            status: UpdateStatus.upToDate,
            errorMessage: 'Chưa có bản phát hành nào trên máy chủ.',
          );
        }
        return;
      }

      if (resp.statusCode != 200) {
        if (!silent) {
          state.value = UpdateState(
            status: UpdateStatus.error,
            errorMessage: 'Không kiểm tra được bản cập nhật (mã ${resp.statusCode}).',
          );
        }
        return;
      }

      final newEtag = resp.headers.value('etag');
      if (newEtag != null && newEtag.isNotEmpty) {
        await prefs.setString(etagKey, newEtag);
      }

      final bodyText = await utf8.decodeStream(resp);
      final data = jsonDecode(bodyText) as Map<String, dynamic>;
      final tagName = (data['tag_name'] ?? '').toString();
      final notes = (data['body'] ?? '').toString().trim();
      final assets = (data['assets'] as List<dynamic>?) ?? const [];

      String? apkUrl;
      for (final a in assets) {
        final m = a as Map<String, dynamic>;
        final name = (m['name'] ?? '').toString().toLowerCase();
        if (name.endsWith('.apk')) {
          apkUrl = (m['browser_download_url'] ?? '').toString();
          break;
        }
      }

      if (tagName.isEmpty || !_isNewer(tagName) || apkUrl == null || apkUrl.isEmpty) {
        state.value = const UpdateState(status: UpdateStatus.upToDate);
        return;
      }

      _pendingDownloadUrl = apkUrl;
      final cleanVer = tagName.startsWith('v') ? tagName.substring(1) : tagName;

      // Check if already downloaded locally
      final existingFile = await _targetApkFile(cleanVer);
      if (await existingFile.exists() && await existingFile.length() > 100000) {
        state.value = UpdateState(
          status: UpdateStatus.readyToInstall,
          latestVersion: cleanVer,
          releaseNotes: notes,
          apkFilePath: existingFile.path,
          progress: 1.0,
        );
        return;
      }

      state.value = UpdateState(
        status: UpdateStatus.available,
        latestVersion: cleanVer,
        releaseNotes: notes,
      );

      if (settings.autoDownloadUpdate) {
        await downloadLatestApk();
      } else if (_lastNotifiedVersion != cleanVer) {
        _lastNotifiedVersion = cleanVer;
        await NativeBridge.showOvertimeNotification(
          id: 9001,
          title: 'Đã có bản cập nhật mới v$cleanVer',
          body: 'Mở Karaoke Pro - DNT và chạm vào phiên bản để tải và cài đặt.',
        );
      }
    } catch (_) {
      if (!silent) {
        state.value = const UpdateState(
          status: UpdateStatus.error,
          errorMessage: 'Không thể kết nối máy chủ cập nhật. Vui lòng kiểm tra mạng.',
        );
      }
    } finally {
      client.close(force: true);
    }
  }

  Future<File> _targetApkFile(String version) async {
    final dir = await getTemporaryDirectory();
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
    if (url == null || ver == null) return;

    state.value = state.value.copyWith(
      status: UpdateStatus.downloading,
      progress: 0.0,
      errorMessage: null,
    );

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set('User-Agent', 'KaraokeProDNT/$kAppVersion');
      final resp = await req.close();
      if (resp.statusCode != 200) {
        state.value = state.value.copyWith(
          status: UpdateStatus.error,
          errorMessage: 'Tải bản cập nhật thất bại (mã ${resp.statusCode}).',
        );
        return;
      }

      final file = await _targetApkFile(ver);
      final sink = file.openWrite();
      final totalBytes = resp.contentLength;
      int received = 0;

      await for (final chunk in resp) {
        sink.add(chunk);
        received += chunk.length;
        if (totalBytes > 0) {
          state.value = state.value.copyWith(
            status: UpdateStatus.downloading,
            progress: (received / totalBytes).clamp(0.0, 1.0),
          );
        }
      }
      await sink.flush();
      await sink.close();

      state.value = state.value.copyWith(
        status: UpdateStatus.readyToInstall,
        apkFilePath: file.path,
        progress: 1.0,
      );

      if (_lastNotifiedVersion != ver) {
        _lastNotifiedVersion = ver;
        await NativeBridge.showOvertimeNotification(
          id: 9002,
          title: 'Bản cập nhật v$ver đã sẵn sàng!',
          body: 'Chạm vào nút Cập nhật trong ứng dụng để cài đặt ngay mà không mất dữ liệu.',
        );
      }
    } catch (_) {
      state.value = state.value.copyWith(
        status: UpdateStatus.error,
        errorMessage: 'Lỗi tải bản cập nhật. Vui lòng thử lại sau.',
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
