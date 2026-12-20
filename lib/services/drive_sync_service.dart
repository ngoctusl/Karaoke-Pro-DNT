import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'auth_service.dart';
import 'database_service.dart';
import 'settings_service.dart';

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

  final ValueNotifier<DateTime?> lastSyncTime = ValueNotifier(null);
  final ValueNotifier<bool> isSyncing = ValueNotifier(false);

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final iso = prefs.getString(_prefLastSyncKey);
    if (iso != null && iso.isNotEmpty) {
      lastSyncTime.value = DateTime.tryParse(iso);
    }
  }

  Future<void> _recordSyncTime() async {
    final now = DateTime.now();
    lastSyncTime.value = now;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefLastSyncKey, now.toIso8601String());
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

  /// Uploads full SQLite JSON backup to Google Drive appDataFolder.
  /// Throws on error if [silent] is false.
  Future<bool> backupToDrive({bool silent = false}) async {
    if (isSyncing.value) return false;
    if (AuthService.instance.currentUser?.isGoogleAccount != true) {
      if (!silent) {
        throw Exception('Vui lòng đăng nhập bằng tài khoản Google để sao lưu lên Drive.');
      }
      return false;
    }

    final headers = await AuthService.instance.getGoogleAuthHeaders();
    if (headers == null) {
      if (!silent) {
        throw Exception('Không lấy được phiên xác thực Google Drive. Hãy đăng nhập lại.');
      }
      return false;
    }

    isSyncing.value = true;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final jsonBackup = await DatabaseService.instance.exportFullBackupJson();
      final existing = await findBackupOnDrive();

      if (existing != null && existing.fileId.isNotEmpty) {
        // Update existing file content via PATCH media upload
        final uri = Uri.parse(
          'https://www.googleapis.com/upload/drive/v3/files/${existing.fileId}?uploadType=media',
        );
        final req = await client.openUrl('PATCH', uri);
        headers.forEach((k, v) => req.headers.set(k, v));
        req.headers.set('Content-Type', 'application/json; charset=UTF-8');
        final bytes = utf8.encode(jsonBackup);
        req.add(bytes);
        final resp = await req.close();
        if (resp.statusCode != 200) {
          final errBody = await utf8.decodeStream(resp);
          throw Exception('Lỗi cập nhật Google Drive (${resp.statusCode}): $errBody');
        }
      } else {
        // Create new file in appDataFolder via multipart upload
        const boundary = 'karaoke_pro_dnt_boundary_2026';
        final metadata = jsonEncode({
          'name': _backupFileName,
          'parents': ['appDataFolder'],
        });
        final multipartBody = '--$boundary\r\n'
            'Content-Type: application/json; charset=UTF-8\r\n\r\n'
            '$metadata\r\n'
            '--$boundary\r\n'
            'Content-Type: application/json; charset=UTF-8\r\n\r\n'
            '$jsonBackup\r\n'
            '--$boundary--\r\n';

        final uri = Uri.parse(
          'https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart',
        );
        final req = await client.postUrl(uri);
        headers.forEach((k, v) => req.headers.set(k, v));
        req.headers.set('Content-Type', 'multipart/related; boundary=$boundary');
        req.add(utf8.encode(multipartBody));
        final resp = await req.close();
        if (resp.statusCode != 200) {
          final errBody = await utf8.decodeStream(resp);
          throw Exception('Lỗi tạo bản sao lưu trên Google Drive (${resp.statusCode}): $errBody');
        }
      }

      await _recordSyncTime();
      return true;
    } catch (e) {
      if (!silent) rethrow;
      return false;
    } finally {
      isSyncing.value = false;
      client.close(force: true);
    }
  }

  /// Silent background auto-backup helper invoked after checkout or catalog changes.
  void triggerAutoBackupIfEnabled() {
    if (!SettingsService.instance.current.autoBackupGoogleDrive) return;
    if (AuthService.instance.currentUser?.isGoogleAccount != true) return;
    Future<void>.microtask(() => backupToDrive(silent: true));
  }

  /// Downloads and restores the SQLite database from Google Drive appDataFolder.
  /// Returns summary map `{rooms, staff, items, invoices}` on success.
  Future<Map<String, int>> restoreFromDrive() async {
    if (AuthService.instance.currentUser?.isGoogleAccount != true) {
      throw Exception('Vui lòng đăng nhập bằng tài khoản Google để khôi phục.');
    }
    final headers = await AuthService.instance.getGoogleAuthHeaders();
    if (headers == null) {
      throw Exception('Không lấy được quyền truy cập Google Drive. Hãy đăng nhập lại.');
    }

    isSyncing.value = true;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final info = await findBackupOnDrive();
      if (info == null || info.fileId.isEmpty) {
        throw Exception('Chưa tìm thấy bản sao lưu nào trên Google Drive của tài khoản này.');
      }

      final uri = Uri.parse(
        'https://www.googleapis.com/drive/v3/files/${info.fileId}?alt=media',
      );
      final req = await client.getUrl(uri);
      headers.forEach((k, v) => req.headers.set(k, v));
      final resp = await req.close();
      if (resp.statusCode != 200) {
        throw Exception('Không tải được bản sao lưu từ Google Drive (mã ${resp.statusCode}).');
      }

      final jsonText = await utf8.decodeStream(resp);
      final stats = await DatabaseService.instance.importFullBackupJson(jsonText);
      await _recordSyncTime();
      return stats;
    } finally {
      isSyncing.value = false;
      client.close(force: true);
    }
  }
}
