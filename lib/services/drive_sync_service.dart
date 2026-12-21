import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'auth_service.dart';
import 'database_service.dart';
import 'settings_service.dart';
import 'vip_service.dart';

class CloudBackupInfo {
  final String fileId;
  final DateTime? modifiedTime;
  final int sizeBytes;

  const CloudBackupInfo({
    required this.fileId,
    this.modifiedTime,
    this.sizeBytes = 0,
  });
}

class DriveSyncService {
  static final DriveSyncService instance = DriveSyncService._();
  DriveSyncService._();

  static const String _backupFileName = 'karaoke_pro_dnt_backup.json';
  static const String _prefLastSyncKey = 'drive_last_sync_iso';
  static const String _prefPendingKey = 'drive_sync_pending';

  final ValueNotifier<DateTime?> lastSyncTime = ValueNotifier(null);
  final ValueNotifier<bool> isSyncing = ValueNotifier(false);
  final ValueNotifier<bool> hasPendingChanges = ValueNotifier(false);
  final ValueNotifier<bool> isStorageQuotaFull = ValueNotifier(false);
  final ValueNotifier<int> syncVersion = ValueNotifier(0);

  Timer? _debounceTimer;
  Timer? _pollTimer;
  bool _pendingWhileBusy = false;

  String _accountKey(String base) {
    final email = (AuthService.instance.currentUser?.email ?? '').trim().toLowerCase();
    if (email.isEmpty) return base;
    final safe = email.replaceAll('@', '_at_').replaceAll(RegExp(r'[^a-z0-9._-]'), '_');
    return '${base}_$safe';
  }

  Future<void> resetForAccountSwitch() async {
    stopBackgroundSync();
    isSyncing.value = false;
    _pendingWhileBusy = false;
    lastSyncTime.value = null;
    hasPendingChanges.value = false;
    isStorageQuotaFull.value = false;
  }

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final iso = prefs.getString(_accountKey(_prefLastSyncKey));
    lastSyncTime.value = (iso != null && iso.isNotEmpty) ? DateTime.tryParse(iso) : null;
    hasPendingChanges.value = prefs.getBool(_accountKey(_prefPendingKey)) ?? false;
    SettingsService.instance.onLocalSettingsChanged = triggerAutoBackupIfEnabled;
  }

  void startBackgroundSync() {
    _pollTimer?.cancel();
    // Immediate two-way sync on start
    syncWithDrive(silent: true);
    // Periodic multi-device sync every 60 seconds
    _pollTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      syncWithDrive(silent: true);
    });
  }

  void stopBackgroundSync() {
    _pollTimer?.cancel();
    _pollTimer = null;
    _debounceTimer?.cancel();
    _debounceTimer = null;
  }

  Future<void> _setPending(bool pending) async {
    hasPendingChanges.value = pending;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_accountKey(_prefPendingKey), pending);
  }

  Future<void> _recordSyncTime() async {
    final now = DateTime.now();
    lastSyncTime.value = now;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_accountKey(_prefLastSyncKey), now.toIso8601String());
  }

  /// Marks local data dirty (persists across offline/restarts) and schedules
  /// a debounced two-way sync with Google Drive.
  void triggerAutoBackupIfEnabled() {
    if (!VipService.instance.state.value.isVip) return;
    _setPending(true);
    if (AuthService.instance.currentUser?.isGoogleAccount != true) return;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(seconds: 2), () {
      syncWithDrive(silent: true);
    });
  }

  /// Finds the app-private backup file inside Google Drive's appDataFolder.
  Future<CloudBackupInfo?> findBackupOnDrive() async {
    final headers = await AuthService.instance.getGoogleAuthHeaders();
    if (headers == null) return null;

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      final query = Uri.encodeQueryComponent("name='$_backupFileName' and trashed=false");
      final uri = Uri.parse(
        'https://www.googleapis.com/drive/v3/files'
        '?spaces=appDataFolder&q=$query&fields=files(id,name,modifiedTime,size)&pageSize=1',
      );
      final req = await client.getUrl(uri);
      headers.forEach((k, v) => req.headers.set(k, v));
      final resp = await req.close();
      if (resp.statusCode != 200) return null;

      final body = await utf8.decodeStream(resp);
      final map = jsonDecode(body) as Map<String, dynamic>;
      final files = (map['files'] as List<dynamic>?) ?? const [];
      if (files.isEmpty) return null;

      final f = files.first as Map<String, dynamic>;
      return CloudBackupInfo(
        fileId: (f['id'] ?? '').toString(),
        modifiedTime: f['modifiedTime'] != null
            ? DateTime.tryParse(f['modifiedTime'].toString())?.toLocal()
            : null,
        sizeBytes: int.tryParse((f['size'] ?? '0').toString()) ?? 0,
      );
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<String> _downloadBackupJson(HttpClient client, Map<String, String> headers, String fileId) async {
    final uri = Uri.parse('https://www.googleapis.com/drive/v3/files/$fileId?alt=media');
    final req = await client.getUrl(uri);
    headers.forEach((k, v) => req.headers.set(k, v));
    final resp = await req.close();
    if (resp.statusCode != 200) {
      throw Exception('Không tải được bản sao lưu từ Google Drive (mã ${resp.statusCode}).');
    }
    final bytes = await consolidateHttpClientResponseBytes(resp);
    // Support both gzip-compressed payloads (v1.0.5+) and legacy plain JSON (v1.0.3–v1.0.4)
    if (bytes.length >= 2 && bytes[0] == 0x1f && bytes[1] == 0x8b) {
      final decoded = gzip.decode(bytes);
      return utf8.decode(decoded);
    }
    return utf8.decode(bytes);
  }

  bool _isQuotaExceededResponse(int statusCode, String body) {
    if (statusCode != 403) return false;
    final lower = body.toLowerCase();
    return lower.contains('storagequotaexceeded') ||
        lower.contains('storage quota') ||
        lower.contains('quota has been exceeded');
  }

  Future<void> _uploadBackupGzip({
    required HttpClient client,
    required Map<String, String> headers,
    required String compactJson,
    String? existingFileId,
  }) async {
    final gzBytes = gzip.encode(utf8.encode(compactJson));

    if (existingFileId != null && existingFileId.isNotEmpty) {
      final uri = Uri.parse(
        'https://www.googleapis.com/upload/drive/v3/files/$existingFileId?uploadType=media',
      );
      final req = await client.openUrl('PATCH', uri);
      headers.forEach((k, v) => req.headers.set(k, v));
      req.headers.set('Content-Type', 'application/gzip');
      req.add(gzBytes);
      final resp = await req.close();
      if (resp.statusCode != 200) {
        final errBody = await utf8.decodeStream(resp);
        if (_isQuotaExceededResponse(resp.statusCode, errBody)) {
          isStorageQuotaFull.value = true;
          throw Exception(
            'Google Drive đã đầy dung lượng. Dữ liệu vẫn được lưu an toàn trên máy — hãy dọn bớt Google Drive để tiếp tục đồng bộ.',
          );
        }
        throw Exception('Lỗi cập nhật Google Drive (${resp.statusCode}): $errBody');
      }
      isStorageQuotaFull.value = false;
      return;
    }

    // Create new file in appDataFolder via multipart binary upload
    const boundary = 'karaoke_pro_dnt_boundary_2026';
    final metadata = jsonEncode({
      'name': _backupFileName,
      'parents': ['appDataFolder'],
    });
    final prefix = utf8.encode(
      '--$boundary\r\n'
      'Content-Type: application/json; charset=UTF-8\r\n\r\n'
      '$metadata\r\n'
      '--$boundary\r\n'
      'Content-Type: application/gzip\r\n\r\n',
    );
    final suffix = utf8.encode('\r\n--$boundary--\r\n');

    final uri = Uri.parse(
      'https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart',
    );
    final req = await client.postUrl(uri);
    headers.forEach((k, v) => req.headers.set(k, v));
    req.headers.set('Content-Type', 'multipart/related; boundary=$boundary');
    req.add(prefix);
    req.add(gzBytes);
    req.add(suffix);
    final resp = await req.close();
    if (resp.statusCode != 200) {
      final errBody = await utf8.decodeStream(resp);
      if (_isQuotaExceededResponse(resp.statusCode, errBody)) {
        isStorageQuotaFull.value = true;
        throw Exception(
          'Google Drive đã đầy dung lượng. Dữ liệu vẫn được lưu an toàn trên máy — hãy dọn bớt Google Drive để tiếp tục đồng bộ.',
        );
      }
      throw Exception('Lỗi tạo bản sao lưu trên Google Drive (${resp.statusCode}): $errBody');
    }
    isStorageQuotaFull.value = false;
  }

  /// Safe two-way multi-device sync:
  /// 1. Pulls remote backup (if any) and merges it into local SQLite without losing records.
  /// 2. Compresses and uploads the merged state if local has pending changes,
  ///    if the remote file doesn't exist yet, or if a manual forcePush is requested.
  Future<Map<String, int>> syncWithDrive({bool silent = false, bool forcePush = false}) async {
    if (!VipService.instance.state.value.isVip) {
      if (!silent) {
        throw Exception('Tính năng đồng bộ Google Drive nhiều máy yêu cầu gói VIP.');
      }
      return const {'rooms': 0, 'staff': 0, 'items': 0, 'invoices': 0, 'merged_changes': 0};
    }
    if (isSyncing.value) {
      _pendingWhileBusy = true;
      return const {'rooms': 0, 'staff': 0, 'items': 0, 'invoices': 0, 'merged_changes': 0};
    }
    if (AuthService.instance.currentUser?.isGoogleAccount != true) {
      if (!silent) {
        throw Exception('Vui lòng đăng nhập bằng tài khoản Google để đồng bộ Drive.');
      }
      return const {'rooms': 0, 'staff': 0, 'items': 0, 'invoices': 0, 'merged_changes': 0};
    }

    final headers = await AuthService.instance.getGoogleAuthHeaders();
    if (headers == null) {
      if (!silent) {
        throw Exception('Chưa có kết nối Google Drive. Dữ liệu vẫn được lưu an toàn trên máy và sẽ tự đồng bộ khi có mạng.');
      }
      return const {'rooms': 0, 'staff': 0, 'items': 0, 'invoices': 0, 'merged_changes': 0};
    }

    isSyncing.value = true;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final existing = await findBackupOnDrive();
      final hadPendingLocal = hasPendingChanges.value;
      Map<String, int> stats = {'rooms': 0, 'staff': 0, 'items': 0, 'invoices': 0, 'merged_changes': 0};

      if (existing != null && existing.fileId.isNotEmpty) {
        final remoteJson = await _downloadBackupJson(client, headers, existing.fileId);
        stats = await DatabaseService.instance.mergeFullBackupJson(remoteJson);
        if ((stats['merged_changes'] ?? 0) > 0) {
          syncVersion.value++;
        }
      }

      // Check if we should push back up to Google Drive:
      // - No remote file yet
      // - Local had unsynced changes
      // - Manual backup button pressed (forcePush)
      final localHasMoreData = existing == null;
      if (forcePush || hadPendingLocal || localHasMoreData) {
        final compactJson = await DatabaseService.instance.exportFullBackupJson(compact: true);
        await _uploadBackupGzip(
          client: client,
          headers: headers,
          compactJson: compactJson,
          existingFileId: existing?.fileId,
        );
        await _setPending(false);
      }

      await _recordSyncTime();
      return stats;
    } catch (e) {
      if (!silent) rethrow;
      return const {'rooms': 0, 'staff': 0, 'items': 0, 'invoices': 0, 'merged_changes': 0};
    } finally {
      isSyncing.value = false;
      client.close(force: true);
      if (_pendingWhileBusy) {
        _pendingWhileBusy = false;
        Future<void>.microtask(() => syncWithDrive(silent: true));
      }
    }
  }

  /// Manual backup / two-way push button handler (safe merge + upload).
  Future<bool> backupToDrive({bool silent = false}) async {
    await syncWithDrive(silent: silent, forcePush: true);
    return !hasPendingChanges.value;
  }

  /// Manual restore / pull & merge from Google Drive.
  Future<Map<String, int>> restoreFromDrive() async {
    if (AuthService.instance.currentUser?.isGoogleAccount != true) {
      throw Exception('Vui lòng đăng nhập bằng tài khoản Google để khôi phục.');
    }
    final headers = await AuthService.instance.getGoogleAuthHeaders();
    if (headers == null) {
      throw Exception('Không lấy được quyền truy cập Google Drive. Hãy kiểm tra mạng hoặc đăng nhập lại.');
    }

    isSyncing.value = true;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final info = await findBackupOnDrive();
      if (info == null || info.fileId.isEmpty) {
        throw Exception('Chưa tìm thấy bản sao lưu nào trên Google Drive của tài khoản này.');
      }

      final jsonText = await _downloadBackupJson(client, headers, info.fileId);
      final stats = await DatabaseService.instance.mergeFullBackupJson(jsonText);
      await _recordSyncTime();
      syncVersion.value++;
      return stats;
    } finally {
      isSyncing.value = false;
      client.close(force: true);
    }
  }
}
