import 'package:flutter/services.dart';

class PairedBluetoothDevice {
  final String name;
  final String address;
  final int majorClass;

  const PairedBluetoothDevice({
    required this.name,
    required this.address,
    this.majorClass = 0,
  });

  /// Android BluetoothClass.Device.Major.IMAGING (0x0600 = 1536)
  bool get isImagingDevice => majorClass == 1536;

  /// Android BluetoothClass.Device.Major.AUDIO_VIDEO (0x0400 = 1024)
  bool get isAudioDevice => majorClass == 1024;
}

class ApkIntegrityResult {
  final bool ok;
  final String reason;
  final String sha256;
  final int size;

  const ApkIntegrityResult({
    required this.ok,
    required this.reason,
    this.sha256 = '',
    this.size = 0,
  });
}

class NativeBridge {
  static const MethodChannel _channel = MethodChannel('vn.dnt.karaoke/native');

  static Future<void> openBluetoothSettings() async {
    try {
      await _channel.invokeMethod('openBluetoothSettings');
    } catch (_) {}
  }

  static Future<void> requestPermissions() async {
    try {
      await _channel.invokeMethod('requestPermissions');
    } catch (_) {}
  }

  static Future<List<PairedBluetoothDevice>> getPairedBluetoothDevices() async {
    final raw = await _channel.invokeMethod<List<dynamic>>('getPairedBluetoothDevices');
    if (raw == null) return [];
    return raw.map((item) {
      final map = Map<String, dynamic>.from(item as Map);
      return PairedBluetoothDevice(
        name: (map['name'] ?? 'Thiết bị Bluetooth').toString(),
        address: (map['address'] ?? '').toString(),
        majorClass: (map['majorClass'] as num?)?.toInt() ?? 0,
      );
    }).where((d) => d.address.isNotEmpty).toList();
  }

  static Future<void> printBluetoothBytes(String address, Uint8List bytes) async {
    await _channel.invokeMethod('printBluetoothBytes', {
      'address': address,
      'bytes': bytes,
    });
  }

  static Future<void> showOvertimeNotification({
    required int id,
    required String title,
    required String body,
  }) async {
    try {
      await _channel.invokeMethod('showOvertimeNotification', {
        'id': id,
        'title': title,
        'body': body,
      });
    } catch (_) {}
  }

  static Future<String> saveImageToGallery(String fileName, Uint8List bytes) async {
    final res = await _channel.invokeMethod<String>('saveImageToGallery', {
      'fileName': fileName,
      'bytes': bytes,
    });
    return res ?? fileName;
  }

  static Future<bool> authenticateDeviceLock({
    String title = 'Xác thực Chủ sở hữu',
    String description = 'Mở khóa màn hình để tiếp tục',
  }) async {
    final ok = await _channel.invokeMethod<bool>('authenticateDeviceLock', {
      'title': title,
      'description': description,
    });
    return ok == true;
  }

  static Future<bool> verifyAppSignature() async {
    try {
      final ok = await _channel.invokeMethod<bool>('verifyAppSignature');
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  static Future<List<String>> getInstalledPackages(List<String> packages) async {
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('getInstalledPackages', {
        'packages': packages,
      });
      if (raw == null) return [];
      return raw.map((e) => e.toString()).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<bool> launchAppPackages(List<String> packages) async {
    try {
      final ok = await _channel.invokeMethod<bool>('launchPackage', {'packages': packages});
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openExternalUrl(String url) async {
    await _channel.invokeMethod('openExternalUrl', {'url': url});
  }

  /// Launches Android's package installer via FileProvider.
  /// Returns 'OK' if launched, or 'NEED_PERMISSION' if sent to Unknown Sources settings.
  static Future<String> installApk(String filePath) async {
    final res = await _channel.invokeMethod<String>('installApk', {'path': filePath});
    return res ?? 'OK';
  }

  /// Returns Android app persistent `filesDir` absolute path (never `cacheDir`).
  static Future<String?> getFilesDirPath() async {
    try {
      return await _channel.invokeMethod<String>('getFilesDirPath');
    } catch (_) {
      return null;
    }
  }

  /// Native full APK integrity verification:
  /// - Exact file size (when expectedSize > 0) & >= 5 MB
  /// - Exact SHA-256 (when expectedSha256 is 64-char hex)
  /// - Valid ZipFile containing AndroidManifest.xml
  /// - Valid Android package via PackageManager.getPackageArchiveInfo(path, 0) != null
  static Future<ApkIntegrityResult> verifyApkIntegrity({
    required String path,
    int expectedSize = 0,
    String expectedSha256 = '',
  }) async {
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'verifyApkIntegrity',
        {
          'path': path,
          'expectedSize': expectedSize,
          'expectedSha256': expectedSha256,
        },
      );
      if (raw == null) {
        return const ApkIntegrityResult(ok: false, reason: 'Không nhận được kết quả kiểm tra APK.');
      }
      final map = Map<String, dynamic>.from(raw);
      return ApkIntegrityResult(
        ok: map['ok'] == true,
        reason: (map['reason'] ?? '').toString(),
        sha256: (map['sha256'] ?? '').toString(),
        size: (map['size'] as num?)?.toInt() ?? 0,
      );
    } catch (e) {
      return ApkIntegrityResult(ok: false, reason: 'Lỗi kiểm tra toàn vẹn APK: $e');
    }
  }

  static Future<void> showDownloadProgressNotification({
    required String version,
    required int progressPercent,
    bool indeterminate = false,
  }) async {
    try {
      await _channel.invokeMethod('showDownloadProgressNotification', {
        'version': version,
        'progress': progressPercent.clamp(0, 100),
        'indeterminate': indeterminate,
      });
    } catch (_) {}
  }

  static Future<void> cancelDownloadProgressNotification() async {
    try {
      await _channel.invokeMethod('cancelDownloadProgressNotification');
    } catch (_) {}
  }

  static Future<void> showUpdateReadyNotification({
    required String version,
    required String apkPath,
  }) async {
    try {
      await _channel.invokeMethod('showUpdateReadyNotification', {
        'version': version,
        'apkPath': apkPath,
      });
    } catch (_) {}
  }

  static Future<void> setAutoUpdateWorkerEnabled(bool enabled) async {
    try {
      await _channel.invokeMethod('setAutoUpdateWorkerEnabled', {'enabled': enabled});
    } catch (_) {}
  }
}
