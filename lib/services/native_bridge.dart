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

  /// Launches the Android system package installer for a downloaded APK.
  /// Returns 'OK' if installer launched, or 'NEED_PERMISSION' if user was sent to Unknown Sources settings.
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

  static Future<String> installApk(String filePath) async {
    final res = await _channel.invokeMethod<String>('installApk', {'path': filePath});
    return res ?? 'OK';
  }

  static Future<Map<String, dynamic>> startBackgroundApkDownload({
    required String url,
    required String fileName,
    required String version,
  }) async {
    final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'startBackgroundApkDownload',
      {'url': url, 'fileName': fileName, 'version': version},
    );
    return raw == null ? {} : Map<String, dynamic>.from(raw);
  }

  static Future<Map<String, dynamic>> getBackgroundApkDownloadStatus(int downloadId) async {
    final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'getBackgroundApkDownloadStatus',
      {'downloadId': downloadId},
    );
    return raw == null ? {'status': 'NOT_FOUND'} : Map<String, dynamic>.from(raw);
  }

  static Future<void> cancelBackgroundApkDownload(int downloadId) async {
    try {
      await _channel.invokeMethod('cancelBackgroundApkDownload', {'downloadId': downloadId});
    } catch (_) {}
  }
}
