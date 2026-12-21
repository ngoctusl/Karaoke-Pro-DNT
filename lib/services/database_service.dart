import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../models/models.dart';
import '../utils/formatters.dart';
import 'auth_service.dart';
import 'drive_sync_service.dart';
import 'vip_service.dart';
import 'settings_service.dart';

class DatabaseService {
  static final DatabaseService instance = DatabaseService._();
  DatabaseService._();

  Database? _db;
  String? _activeEmail;

  static const String _legacyOwnerEmail = 'ngoctuk50@gmail.com';

  String _normalizeEmail(String? email) {
    final e = (email ?? AuthService.instance.currentUser?.email ?? '').trim().toLowerCase();
    return e;
  }

  String _dbFileNameForEmail(String email) {
    if (email.isEmpty) return 'karaoke_pro_guest.db';
    final safe = email.replaceAll('@', '_at_').replaceAll(RegExp(r'[^a-z0-9._-]'), '_');
    return 'karaoke_pro_$safe.db';
  }

  Future<void> closeDatabase() async {
    if (_db != null) {
      await _db!.close();
      _db = null;
    }
    _activeEmail = null;
  }

  Future<void> switchAccount(String? email) async {
    final normalized = _normalizeEmail(email);
    if (_db != null && _activeEmail == normalized) return;
    await closeDatabase();
    _activeEmail = normalized;
    if (normalized.isNotEmpty) {
      await database;
    }
  }

  Future<Database> get database async {
    final currentEmail = _normalizeEmail(_activeEmail);
    if (_db != null && _activeEmail == currentEmail) return _db!;
    if (_db != null) {
      await _db!.close();
      _db = null;
    }
    _activeEmail = currentEmail;

    final dbPath = await getDatabasesPath();
    final fileName = _dbFileNameForEmail(currentEmail);
    final fullPath = p.join(dbPath, fileName);

    // One-time safe migration: keep existing legacy DB exclusively for owner account
    if (currentEmail == _legacyOwnerEmail && !await File(fullPath).exists()) {
      final legacyPath = p.join(dbPath, 'karaoke_pro_dnt.db');
      final legacyFile = File(legacyPath);
      if (await legacyFile.exists()) {
        await legacyFile.copy(fullPath);
      }
    }

    _db = await openDatabase(
      fullPath,
      version: 4,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
    await _ensureSyncMetadata(_db!);
    await _ensureV4Columns(_db!);
    return _db!;
  }

  final Random _rng = Random.secure();

  String _nowIso() => DateTime.now().toUtc().toIso8601String();

  String _newSyncUid(String prefix) {
    final ts = DateTime.now().toUtc().microsecondsSinceEpoch.toRadixString(36);
    final rand = _rng.nextInt(0xFFFFFF).toRadixString(36).padLeft(5, '0');
    return '${prefix}_${ts}_$rand';
  }

  Future<void> _addColumnIfMissing(Database db, String table, String column, String sqlType) async {
    final info = await db.rawQuery('PRAGMA table_info($table)');
    final exists = info.any((row) => (row['name'] ?? '').toString() == column);
    if (!exists) {
      await db.execute('ALTER TABLE $table ADD COLUMN $column $sqlType');
    }
  }

  Future<void> _ensureSyncMetadata(Database db) async {
    const tables = [
      ('rooms', 'rm'),
      ('staff', 'st'),
      ('menu_items', 'mi'),
      ('room_sessions', 'rs'),
      ('session_staff', 'ss'),
      ('session_items', 'si'),
    ];
    for (final t in tables) {
      await _addColumnIfMissing(db, t.$1, 'sync_uid', "TEXT NOT NULL DEFAULT ''");
      await _addColumnIfMissing(db, t.$1, 'updated_at', "TEXT NOT NULL DEFAULT ''");
      final rows = await db.query(t.$1, columns: ['id', 'sync_uid', 'updated_at']);
      final now = _nowIso();
      for (final r in rows) {
        final uid = (r['sync_uid'] ?? '').toString();
        final upd = (r['updated_at'] ?? '').toString();
        if (uid.isEmpty || upd.isEmpty) {
          await db.update(
            t.$1,
            {
              if (uid.isEmpty) 'sync_uid': _newSyncUid(t.$2),
              if (upd.isEmpty) 'updated_at': now,
            },
            where: 'id = ?',
            whereArgs: [r['id']],
          );
        }
      }
    }
  }

  Future<void> _ensureV4Columns(Database db) async {
    await _addColumnIfMissing(db, 'rooms', 'depreciation_rate', 'REAL NOT NULL DEFAULT 0');
    await _addColumnIfMissing(db, 'staff', 'hire_rate', 'REAL NOT NULL DEFAULT 0');
    await _addColumnIfMissing(db, 'menu_items', 'cost_price', 'REAL NOT NULL DEFAULT 0');
    await _addColumnIfMissing(db, 'room_sessions', 'depreciation_rate', 'REAL NOT NULL DEFAULT 0');
    await _addColumnIfMissing(db, 'room_sessions', 'unit', "TEXT NOT NULL DEFAULT 'giờ'");
    await _addColumnIfMissing(db, 'room_sessions', 'customer_name', "TEXT NOT NULL DEFAULT ''");
    await _addColumnIfMissing(db, 'room_sessions', 'customer_contact', "TEXT NOT NULL DEFAULT ''");
    await _addColumnIfMissing(db, 'session_staff', 'hire_rate', 'REAL NOT NULL DEFAULT 0');
    await _addColumnIfMissing(db, 'session_staff', 'unit', "TEXT NOT NULL DEFAULT 'giờ'");
    await _addColumnIfMissing(db, 'session_items', 'cost_price', 'REAL NOT NULL DEFAULT 0');
    await _addColumnIfMissing(db, 'invoices', 'room_cost', 'REAL NOT NULL DEFAULT 0');
    await _addColumnIfMissing(db, 'invoices', 'staff_cost', 'REAL NOT NULL DEFAULT 0');
    await _addColumnIfMissing(db, 'invoices', 'items_cost', 'REAL NOT NULL DEFAULT 0');
    await _addColumnIfMissing(db, 'invoices', 'total_cost', 'REAL NOT NULL DEFAULT 0');
    await _addColumnIfMissing(db, 'invoices', 'net_profit', 'REAL NOT NULL DEFAULT 0');
    await _addColumnIfMissing(db, 'invoices', 'customer_name', "TEXT NOT NULL DEFAULT ''");
    await _addColumnIfMissing(db, 'invoices', 'customer_contact', "TEXT NOT NULL DEFAULT ''");
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_invoices_created_at ON invoices(created_at)',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_sessions_status ON room_sessions(status)',
      );
    }
    if (oldVersion < 3) {
      await _ensureSyncMetadata(db);
    }
    if (oldVersion < 4) {
      await _ensureV4Columns(db);
    }
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE rooms (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        hourly_rate REAL NOT NULL,
        depreciation_rate REAL NOT NULL DEFAULT 0,
        unit TEXT NOT NULL DEFAULT 'giờ',
        note TEXT NOT NULL DEFAULT '',
        is_active INTEGER NOT NULL DEFAULT 1
      )
    ''');

    await db.execute('''
      CREATE TABLE staff (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        hourly_rate REAL NOT NULL,
        hire_rate REAL NOT NULL DEFAULT 0,
        unit TEXT NOT NULL DEFAULT 'giờ',
        phone TEXT NOT NULL DEFAULT '',
        note TEXT NOT NULL DEFAULT '',
        is_active INTEGER NOT NULL DEFAULT 1
      )
    ''');

    await db.execute('''
      CREATE TABLE menu_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        unit_price REAL NOT NULL,
        cost_price REAL NOT NULL DEFAULT 0,
        unit TEXT NOT NULL DEFAULT 'lon',
        stock_quantity INTEGER NOT NULL DEFAULT 0,
        note TEXT NOT NULL DEFAULT '',
        is_active INTEGER NOT NULL DEFAULT 1
      )
    ''');

    await db.execute('''
      CREATE TABLE room_sessions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        room_id INTEGER NOT NULL,
        room_name TEXT NOT NULL,
        hourly_rate REAL NOT NULL,
        depreciation_rate REAL NOT NULL DEFAULT 0,
        unit TEXT NOT NULL DEFAULT 'giờ',
        start_time TEXT NOT NULL,
        end_time TEXT,
        status TEXT NOT NULL DEFAULT 'active',
        customer_name TEXT NOT NULL DEFAULT '',
        customer_contact TEXT NOT NULL DEFAULT '',
        note TEXT NOT NULL DEFAULT ''
      )
    ''');

    await db.execute('''
      CREATE TABLE session_staff (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        session_id INTEGER NOT NULL,
        staff_id INTEGER NOT NULL,
        staff_name TEXT NOT NULL,
        hourly_rate REAL NOT NULL,
        hire_rate REAL NOT NULL DEFAULT 0,
        unit TEXT NOT NULL DEFAULT 'giờ',
        start_time TEXT NOT NULL,
        end_time TEXT,
        note TEXT NOT NULL DEFAULT ''
      )
    ''');

    await db.execute('''
      CREATE TABLE session_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        session_id INTEGER NOT NULL,
        item_id INTEGER NOT NULL,
        item_name TEXT NOT NULL,
        unit TEXT NOT NULL DEFAULT 'phần',
        unit_price REAL NOT NULL,
        cost_price REAL NOT NULL DEFAULT 0,
        quantity INTEGER NOT NULL,
        added_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE invoices (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        invoice_code TEXT NOT NULL,
        session_id INTEGER NOT NULL,
        room_id INTEGER NOT NULL,
        room_name TEXT NOT NULL,
        room_hourly_rate REAL NOT NULL,
        start_time TEXT NOT NULL,
        end_time TEXT NOT NULL,
        duration_minutes INTEGER NOT NULL,
        room_total REAL NOT NULL,
        staff_total REAL NOT NULL,
        items_total REAL NOT NULL,
        room_cost REAL NOT NULL DEFAULT 0,
        staff_cost REAL NOT NULL DEFAULT 0,
        items_cost REAL NOT NULL DEFAULT 0,
        total_cost REAL NOT NULL DEFAULT 0,
        net_profit REAL NOT NULL DEFAULT 0,
        discount REAL NOT NULL DEFAULT 0,
        surcharge REAL NOT NULL DEFAULT 0,
        grand_total REAL NOT NULL,
        staff_snapshot_json TEXT NOT NULL DEFAULT '[]',
        items_snapshot_json TEXT NOT NULL DEFAULT '[]',
        created_by_email TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL,
        customer_name TEXT NOT NULL DEFAULT '',
        customer_contact TEXT NOT NULL DEFAULT '',
        note TEXT NOT NULL DEFAULT ''
      )
    ''');

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_invoices_created_at ON invoices(created_at)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_sessions_status ON room_sessions(status)',
    );

    await _seedInitialData(db);
  }

  Future<void> _seedInitialData(Database db) async {
    final sampleRooms = [
      const KaraokeRoom(name: 'Phòng 1', hourlyRate: 200000, unit: 'giờ', note: 'Phòng mặc định'),
    ];
    for (final r in sampleRooms) {
      await db.insert('rooms', r.toMap());
    }

    final sampleStaff = [
      const StaffMember(name: 'Nhân viên 1', hourlyRate: 200000, unit: 'giờ', note: 'Phục vụ phòng'),
    ];
    for (final s in sampleStaff) {
      await db.insert('staff', s.toMap());
    }

    final sampleItems = [
      const MenuItemModel(name: 'Bia Tiger', unitPrice: 30000, unit: 'lon', stockQuantity: 120),
      const MenuItemModel(name: 'Bia Heineken', unitPrice: 35000, unit: 'lon', stockQuantity: 100),
      const MenuItemModel(name: 'Nước suối', unitPrice: 15000, unit: 'chai', stockQuantity: 80),
      const MenuItemModel(name: 'Đĩa trái cây lớn', unitPrice: 150000, unit: 'đĩa', stockQuantity: 20),
      const MenuItemModel(name: 'Khô bò xé', unitPrice: 90000, unit: 'đĩa', stockQuantity: 30),
      const MenuItemModel(name: 'Khăn lạnh', unitPrice: 5000, unit: 'cái', stockQuantity: 200),
    ];
    for (final item in sampleItems) {
      await db.insert('menu_items', item.toMap());
    }
  }

  // ==================== ROOMS CRUD ====================
  Future<List<KaraokeRoom>> getRooms({bool onlyActive = true}) async {
    final db = await database;
    final rows = await db.query(
      'rooms',
      where: onlyActive ? 'is_active = 1' : null,
      orderBy: 'id ASC',
    );
    return rows.map(KaraokeRoom.fromMap).toList();
  }

  Future<int> saveRoom(KaraokeRoom room) async {
    final db = await database;
    final map = room.toMap()..['updated_at'] = _nowIso();
    int id;
    if (room.id == null) {
      if (!VipService.instance.state.value.isVip) {
        final existingRooms = await db.query('rooms', columns: ['id'], where: 'is_active = 1');
        if (existingRooms.length >= kFreeMaxRooms) {
          throw Exception('Bản miễn phí chỉ cho phép tối đa $kFreeMaxRooms phòng. Vui lòng nâng cấp VIP.');
        }
      }
      map['sync_uid'] = _newSyncUid('rm');
      id = await db.insert('rooms', map);
    } else {
      await db.update('rooms', map, where: 'id = ?', whereArgs: [room.id]);
      id = room.id!;
    }
    DriveSyncService.instance.triggerAutoBackupIfEnabled();
    return id;
  }

  Future<void> deleteRoom(int id) async {
    final db = await database;
    await db.update('rooms', {'is_active': 0, 'updated_at': _nowIso()}, where: 'id = ?', whereArgs: [id]);
    DriveSyncService.instance.triggerAutoBackupIfEnabled();
  }

  // ==================== STAFF CRUD ====================
  Future<List<StaffMember>> getStaff({bool onlyActive = true}) async {
    final db = await database;
    final rows = await db.query(
      'staff',
      where: onlyActive ? 'is_active = 1' : null,
      orderBy: 'id ASC',
    );
    return rows.map(StaffMember.fromMap).toList();
  }

  Future<int> saveStaff(StaffMember staff) async {
    final db = await database;
    final map = staff.toMap()..['updated_at'] = _nowIso();
    int id;
    if (staff.id == null) {
      if (!VipService.instance.state.value.isVip) {
        final existingStaff = await db.query('staff', columns: ['id'], where: 'is_active = 1');
        if (existingStaff.length >= kFreeMaxStaff) {
          throw Exception('Bản miễn phí chỉ cho phép tối đa $kFreeMaxStaff nhân viên. Vui lòng nâng cấp VIP.');
        }
      }
      map['sync_uid'] = _newSyncUid('st');
      id = await db.insert('staff', map);
    } else {
      await db.update('staff', map, where: 'id = ?', whereArgs: [staff.id]);
      id = staff.id!;
    }
    DriveSyncService.instance.triggerAutoBackupIfEnabled();
    return id;
  }

  Future<void> deleteStaff(int id) async {
    final db = await database;
    await db.update('staff', {'is_active': 0, 'updated_at': _nowIso()}, where: 'id = ?', whereArgs: [id]);
    DriveSyncService.instance.triggerAutoBackupIfEnabled();
  }

  // ==================== MENU ITEMS CRUD ====================
  Future<List<MenuItemModel>> getMenuItems({bool onlyActive = true}) async {
    final db = await database;
    final rows = await db.query(
      'menu_items',
      where: onlyActive ? 'is_active = 1' : null,
      orderBy: 'id ASC',
    );
    return rows.map(MenuItemModel.fromMap).toList();
  }

  Future<int> saveMenuItem(MenuItemModel item) async {
    final db = await database;
    final map = item.toMap()..['updated_at'] = _nowIso();
    int id;
    if (item.id == null) {
      map['sync_uid'] = _newSyncUid('mi');
      id = await db.insert('menu_items', map);
    } else {
      await db.update('menu_items', map, where: 'id = ?', whereArgs: [item.id]);
      id = item.id!;
    }
    DriveSyncService.instance.triggerAutoBackupIfEnabled();
    return id;
  }

  Future<void> deleteMenuItem(int id) async {
    final db = await database;
    await db.update('menu_items', {'is_active': 0, 'updated_at': _nowIso()}, where: 'id = ?', whereArgs: [id]);
    DriveSyncService.instance.triggerAutoBackupIfEnabled();
  }

  // ==================== ACTIVE SESSIONS ====================
  Future<List<ActiveSessionDetail>> getActiveSessionDetails() async {
    final db = await database;
    final sessionRows = await db.query(
      'room_sessions',
      where: "status = 'active'",
      orderBy: 'start_time ASC',
    );
    final List<ActiveSessionDetail> result = [];
    for (final row in sessionRows) {
      final session = RoomSession.fromMap(row);
      final staffRows = await db.query(
        'session_staff',
        where: 'session_id = ?',
        whereArgs: [session.id],
        orderBy: 'start_time ASC',
      );
      final itemRows = await db.query(
        'session_items',
        where: 'session_id = ?',
        whereArgs: [session.id],
        orderBy: 'added_at ASC',
      );
      result.add(ActiveSessionDetail(
        session: session,
        staffEntries: staffRows.map(SessionStaffEntry.fromMap).toList(),
        itemEntries: itemRows.map(SessionItemEntry.fromMap).toList(),
      ));
    }
    return result;
  }

  Future<ActiveSessionDetail?> getSessionDetailById(int sessionId) async {
    final db = await database;
    final rows = await db.query('room_sessions', where: 'id = ?', whereArgs: [sessionId]);
    if (rows.isEmpty) return null;
    final session = RoomSession.fromMap(rows.first);
    final staffRows = await db.query(
      'session_staff',
      where: 'session_id = ?',
      whereArgs: [sessionId],
      orderBy: 'start_time ASC',
    );
    final itemRows = await db.query(
      'session_items',
      where: 'session_id = ?',
      whereArgs: [sessionId],
      orderBy: 'added_at ASC',
    );
    return ActiveSessionDetail(
      session: session,
      staffEntries: staffRows.map(SessionStaffEntry.fromMap).toList(),
      itemEntries: itemRows.map(SessionItemEntry.fromMap).toList(),
    );
  }

  Future<int> openRoomSession({
    required KaraokeRoom room,
    List<StaffMember> initialStaff = const [],
    Map<MenuItemModel, int> initialItems = const {},
    String customerName = '',
    String customerContact = '',
    String note = '',
    DateTime? startTime,
  }) async {
    final db = await database;
    final now = DateTime.now();
    final effStart = startTime ?? now;
    final newId = await db.transaction((txn) async {
      final existingActive = await txn.query(
        'room_sessions',
        columns: ['id'],
        where: 'room_id = ? AND status = ?',
        whereArgs: [room.id, 'active'],
        limit: 1,
      );
      if (existingActive.isNotEmpty) {
        return (existingActive.first['id'] as num).toInt();
      }
      final upd = _nowIso();
      final sessionId = await txn.insert('room_sessions', {
        'room_id': room.id,
        'room_name': room.name,
        'hourly_rate': room.hourlyRate,
        'depreciation_rate': room.depreciationRatePerHour,
        'unit': room.unit,
        'start_time': effStart.toIso8601String(),
        'end_time': null,
        'status': 'active',
        'customer_name': customerName,
        'customer_contact': customerContact,
        'note': note,
        'sync_uid': _newSyncUid('rs'),
        'updated_at': upd,
      });

      for (final s in initialStaff) {
        await txn.insert('session_staff', {
          'session_id': sessionId,
          'staff_id': s.id,
          'staff_name': s.name,
          'hourly_rate': s.hourlyRate,
          'hire_rate': s.hireRatePerHour,
          'unit': s.unit,
          'start_time': effStart.toIso8601String(),
          'end_time': null,
          'note': '',
          'sync_uid': _newSyncUid('ss'),
          'updated_at': upd,
        });
      }

      for (final entry in initialItems.entries) {
        if (entry.value <= 0) continue;
        final item = entry.key;
        await txn.insert('session_items', {
          'session_id': sessionId,
          'item_id': item.id,
          'item_name': item.name,
          'unit': item.unit,
          'unit_price': item.unitPrice,
          'cost_price': item.costPrice,
          'quantity': entry.value,
          'added_at': now.toIso8601String(),
          'sync_uid': _newSyncUid('si'),
          'updated_at': upd,
        });
        await txn.rawUpdate(
          'UPDATE menu_items SET stock_quantity = MAX(0, stock_quantity - ?), updated_at = ? WHERE id = ?',
          [entry.value, upd, item.id],
        );
      }

      return sessionId;
    });
    DriveSyncService.instance.triggerAutoBackupIfEnabled();
    return newId;
  }

  Future<void> updateSessionCustomerInfo({
    required int sessionId,
    required String customerName,
    required String customerContact,
    required String note,
  }) async {
    final db = await database;
    await db.update(
      'room_sessions',
      {
        'customer_name': customerName,
        'customer_contact': customerContact,
        'note': note,
        'updated_at': _nowIso(),
      },
      where: 'id = ?',
      whereArgs: [sessionId],
    );
    DriveSyncService.instance.triggerAutoBackupIfEnabled();
  }

  Future<void> addStaffToSession(
    int sessionId,
    StaffMember staff, {
    DateTime? startTime,
  }) async {
    final db = await database;
    final effStart = startTime ?? DateTime.now();
    await db.insert('session_staff', {
      'session_id': sessionId,
      'staff_id': staff.id,
      'staff_name': staff.name,
      'hourly_rate': staff.hourlyRate,
      'hire_rate': staff.hireRatePerHour,
      'unit': staff.unit,
      'start_time': effStart.toIso8601String(),
      'end_time': null,
      'note': '',
      'sync_uid': _newSyncUid('ss'),
      'updated_at': _nowIso(),
    });
    DriveSyncService.instance.triggerAutoBackupIfEnabled();
  }

  Future<void> endStaffShift(int sessionStaffEntryId) async {
    final db = await database;
    await db.update(
      'session_staff',
      {'end_time': DateTime.now().toIso8601String(), 'updated_at': _nowIso()},
      where: 'id = ?',
      whereArgs: [sessionStaffEntryId],
    );
    DriveSyncService.instance.triggerAutoBackupIfEnabled();
  }

  Future<void> updateSessionStartTime(int sessionId, DateTime newStartTime) async {
    final db = await database;
    await db.update(
      'room_sessions',
      {'start_time': newStartTime.toIso8601String(), 'updated_at': _nowIso()},
      where: 'id = ?',
      whereArgs: [sessionId],
    );
    DriveSyncService.instance.triggerAutoBackupIfEnabled();
  }

  Future<void> updateStaffShiftTimes(
    int sessionStaffEntryId, {
    DateTime? startTime,
    DateTime? endTime,
  }) async {
    final db = await database;
    final updates = <String, Object?>{'updated_at': _nowIso()};
    if (startTime != null) {
      updates['start_time'] = startTime.toIso8601String();
    }
    if (endTime != null) {
      updates['end_time'] = endTime.toIso8601String();
    }
    if (updates.length <= 1) return;
    await db.update(
      'session_staff',
      updates,
      where: 'id = ?',
      whereArgs: [sessionStaffEntryId],
    );
    DriveSyncService.instance.triggerAutoBackupIfEnabled();
  }

  Future<void> addOrIncrementSessionItem({
    required int sessionId,
    required MenuItemModel item,
    required int deltaQty,
  }) async {
    if (deltaQty == 0) return;
    final db = await database;
    await db.transaction((txn) async {
      final existing = await txn.query(
        'session_items',
        where: 'session_id = ? AND item_id = ?',
        whereArgs: [sessionId, item.id],
      );
      if (existing.isEmpty) {
        if (deltaQty > 0) {
          await txn.insert('session_items', {
            'session_id': sessionId,
            'item_id': item.id,
            'item_name': item.name,
            'unit': item.unit,
            'unit_price': item.unitPrice,
            'cost_price': item.costPrice,
            'quantity': deltaQty,
            'added_at': DateTime.now().toIso8601String(),
            'sync_uid': _newSyncUid('si'),
            'updated_at': _nowIso(),
          });
          await txn.rawUpdate(
            'UPDATE menu_items SET stock_quantity = MAX(0, stock_quantity - ?) WHERE id = ?',
            [deltaQty, item.id],
          );
        }
      } else {
        final row = existing.first;
        final currentQty = (row['quantity'] as num).toInt();
        final newQty = currentQty + deltaQty;
        if (newQty <= 0) {
          await txn.delete('session_items', where: 'id = ?', whereArgs: [row['id']]);
          await txn.rawUpdate(
            'UPDATE menu_items SET stock_quantity = stock_quantity + ? WHERE id = ?',
            [currentQty, item.id],
          );
        } else {
          await txn.update(
            'session_items',
            {'quantity': newQty, 'updated_at': _nowIso()},
            where: 'id = ?',
            whereArgs: [row['id']],
          );
          if (deltaQty > 0) {
            await txn.rawUpdate(
              'UPDATE menu_items SET stock_quantity = MAX(0, stock_quantity - ?) WHERE id = ?',
              [deltaQty, item.id],
            );
          } else {
            await txn.rawUpdate(
              'UPDATE menu_items SET stock_quantity = stock_quantity + ? WHERE id = ?',
              [-deltaQty, item.id],
            );
          }
        }
      }
    });
    DriveSyncService.instance.triggerAutoBackupIfEnabled();
  }

  Future<void> updateSessionItemQuantityByEntryId(int entryId, int deltaQty) async {
    if (deltaQty == 0) return;
    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query('session_items', where: 'id = ?', whereArgs: [entryId]);
      if (rows.isEmpty) return;
      final row = rows.first;
      final itemId = (row['item_id'] as num).toInt();
      final currentQty = (row['quantity'] as num).toInt();
      final newQty = currentQty + deltaQty;
      if (newQty <= 0) {
        await txn.delete('session_items', where: 'id = ?', whereArgs: [entryId]);
        await txn.rawUpdate(
          'UPDATE menu_items SET stock_quantity = stock_quantity + ? WHERE id = ?',
          [currentQty, itemId],
        );
      } else {
        await txn.update('session_items', {'quantity': newQty, 'updated_at': _nowIso()}, where: 'id = ?', whereArgs: [entryId]);
        if (deltaQty > 0) {
          await txn.rawUpdate(
            'UPDATE menu_items SET stock_quantity = MAX(0, stock_quantity - ?) WHERE id = ?',
            [deltaQty, itemId],
          );
        } else {
          await txn.rawUpdate(
            'UPDATE menu_items SET stock_quantity = stock_quantity + ? WHERE id = ?',
            [-deltaQty, itemId],
          );
        }
      }
    });
    DriveSyncService.instance.triggerAutoBackupIfEnabled();
  }

  Future<InvoiceRecord> checkoutSession({
    required ActiveSessionDetail detail,
    required String roundingMode,
    String? staffRoundingMode,
    required String createdByEmail,
    double discount = 0,
    double surcharge = 0,
    String customerName = '',
    String customerContact = '',
    String note = '',
    DateTime? startTimeOverride,
    DateTime? checkoutTime,
    int priceRoundingStep = 0,
  }) async {
    final db = await database;
    final now = checkoutTime ?? DateTime.now();
    final effStart = startTimeOverride ?? detail.session.startTime;
    final safeDiscount = discount < 0 ? 0.0 : discount;
    final safeSurcharge = surcharge < 0 ? 0.0 : surcharge;

    final rawRoomDiff = now.difference(effStart);
    final roomDuration = rawRoomDiff.isNegative ? Duration.zero : rawRoomDiff;
    final roomTotal = calculateHourlyCharge(
      roomDuration,
      detail.session.hourlyRate,
      roundingMode,
      unit: detail.session.unit,
      roundingStep: priceRoundingStep,
    );
    final roomCost = calculateHourlyCharge(
      roomDuration,
      detail.session.depreciationRatePerHour,
      roundingMode,
      unit: detail.session.unit,
      roundingStep: priceRoundingStep,
    );

    final List<InvoiceStaffSnapshot> staffSnapshots = [];
    double staffTotal = 0;
    double staffCost = 0;
    final effStaffRounding = staffRoundingMode ?? roundingMode;
    for (final s in detail.staffEntries) {
      final end = s.endTime ?? now;
      final dur = end.difference(s.startTime).isNegative ? Duration.zero : end.difference(s.startTime);
      final fee = calculateHourlyCharge(
        dur,
        s.hourlyRate,
        effStaffRounding,
        unit: s.unit,
        roundingStep: priceRoundingStep,
      );
      final cost = calculateHourlyCharge(
        dur,
        s.hireRatePerHour,
        effStaffRounding,
        unit: s.unit,
        roundingStep: priceRoundingStep,
      );
      staffTotal += fee;
      staffCost += cost;
      staffSnapshots.add(InvoiceStaffSnapshot(
        staffId: s.staffId,
        staffName: s.staffName,
        hourlyRate: s.hourlyRate,
        hireRatePerHour: s.hireRatePerHour,
        startTime: s.startTime,
        endTime: end,
        durationMinutes: billableDurationMinutes(dur),
        total: fee,
        costTotal: cost,
      ));
    }

    final List<InvoiceItemSnapshot> itemSnapshots = [];
    double itemsTotal = 0;
    double itemsCost = 0;
    for (final it in detail.itemEntries) {
      final t = it.lineTotal;
      final c = it.lineCost;
      itemsTotal += t;
      itemsCost += c;
      itemSnapshots.add(InvoiceItemSnapshot(
        itemId: it.itemId,
        itemName: it.itemName,
        unit: it.unit,
        unitPrice: it.unitPrice,
        costPrice: it.costPrice,
        quantity: it.quantity,
        total: t,
        costTotal: c,
      ));
    }

    final grandTotal = (roomTotal + staffTotal + itemsTotal - safeDiscount + safeSurcharge).clamp(0, double.infinity).toDouble();
    final totalCost = roomCost + staffCost + itemsCost;
    final netProfit = grandTotal - totalCost;
    final code = 'HD${DateFormat('yyMMddHHmmss').format(now)}';

    final invoice = InvoiceRecord(
      invoiceCode: code,
      sessionId: detail.session.id!,
      roomId: detail.session.roomId,
      roomName: detail.session.roomName,
      roomHourlyRate: detail.session.hourlyRate,
      startTime: effStart,
      endTime: now,
      durationMinutes: billableDurationMinutes(roomDuration),
      roomTotal: roomTotal,
      staffTotal: staffTotal,
      itemsTotal: itemsTotal,
      roomCost: roomCost,
      staffCost: staffCost,
      itemsCost: itemsCost,
      totalCost: totalCost,
      netProfit: netProfit,
      discount: safeDiscount,
      surcharge: safeSurcharge,
      grandTotal: grandTotal,
      staffItems: staffSnapshots,
      consumedItems: itemSnapshots,
      createdByEmail: createdByEmail,
      createdAt: now,
      customerName: customerName,
      customerContact: customerContact,
      note: note,
    );

    final insertedId = await db.transaction((txn) async {
      final activeCheck = await txn.query(
        'room_sessions',
        columns: ['status'],
        where: 'id = ?',
        whereArgs: [detail.session.id],
        limit: 1,
      );
      if (activeCheck.isEmpty || activeCheck.first['status'] != 'active') {
        throw StateError('Phiên phòng này đã được thanh toán.');
      }
      final upd = _nowIso();
      await txn.update(
        'session_staff',
        {'end_time': now.toIso8601String(), 'updated_at': upd},
        where: 'session_id = ? AND end_time IS NULL',
        whereArgs: [detail.session.id],
      );
      await txn.update(
        'room_sessions',
        {
          'start_time': effStart.toIso8601String(),
          'end_time': now.toIso8601String(),
          'status': 'completed',
          'customer_name': customerName,
          'customer_contact': customerContact,
          'note': note,
          'updated_at': upd,
        },
        where: 'id = ?',
        whereArgs: [detail.session.id],
      );
      return txn.insert('invoices', invoice.toMap());
    });

    DriveSyncService.instance.triggerAutoBackupIfEnabled();

    return InvoiceRecord(
      id: insertedId,
      invoiceCode: invoice.invoiceCode,
      sessionId: invoice.sessionId,
      roomId: invoice.roomId,
      roomName: invoice.roomName,
      roomHourlyRate: invoice.roomHourlyRate,
      startTime: invoice.startTime,
      endTime: invoice.endTime,
      durationMinutes: invoice.durationMinutes,
      roomTotal: invoice.roomTotal,
      staffTotal: invoice.staffTotal,
      itemsTotal: invoice.itemsTotal,
      roomCost: invoice.roomCost,
      staffCost: invoice.staffCost,
      itemsCost: invoice.itemsCost,
      totalCost: invoice.totalCost,
      netProfit: invoice.netProfit,
      discount: invoice.discount,
      surcharge: invoice.surcharge,
      grandTotal: invoice.grandTotal,
      staffItems: invoice.staffItems,
      consumedItems: invoice.consumedItems,
      createdByEmail: invoice.createdByEmail,
      createdAt: invoice.createdAt,
      customerName: invoice.customerName,
      customerContact: invoice.customerContact,
      note: invoice.note,
    );
  }

  // ==================== INVOICES & REPORTS ====================
  Future<int> getInvoiceCount() async {
    final db = await database;
    final res = await db.rawQuery('SELECT COUNT(*) as c FROM invoices');
    return Sqflite.firstIntValue(res) ?? 0;
  }

  Future<List<InvoiceRecord>> getInvoicesInRange(DateTime start, DateTime end) async {
    final db = await database;
    final rows = await db.query(
      'invoices',
      where: 'created_at >= ? AND created_at <= ?',
      whereArgs: [start.toIso8601String(), end.toIso8601String()],
      orderBy: 'created_at DESC',
    );
    return rows.map(InvoiceRecord.fromMap).toList();
  }

  // ==================== BACKUP / RESTORE & MULTI-DEVICE SYNC ====================
  Future<String> exportFullBackupJson({bool compact = true}) async {
    final db = await database;
    final rooms = await db.query('rooms');
    final staff = await db.query('staff');
    final menuItems = await db.query('menu_items');
    final sessions = await db.query('room_sessions');
    final sessionStaff = await db.query('session_staff');
    final sessionItems = await db.query('session_items');
    final invoices = await db.query('invoices');

    final roomUidById = <int, String>{
      for (final r in rooms) (r['id'] as num).toInt(): (r['sync_uid'] ?? '').toString(),
    };
    final staffUidById = <int, String>{
      for (final s in staff) (s['id'] as num).toInt(): (s['sync_uid'] ?? '').toString(),
    };
    final itemUidById = <int, String>{
      for (final m in menuItems) (m['id'] as num).toInt(): (m['sync_uid'] ?? '').toString(),
    };
    final sessionUidById = <int, String>{
      for (final s in sessions) (s['id'] as num).toInt(): (s['sync_uid'] ?? '').toString(),
    };

    final enrichedSessions = sessions.map((s) {
      final copy = Map<String, Object?>.from(s);
      copy['room_sync_uid'] = roomUidById[(s['room_id'] as num?)?.toInt() ?? -1] ?? '';
      return copy;
    }).toList();

    final enrichedSessionStaff = sessionStaff.map((s) {
      final copy = Map<String, Object?>.from(s);
      copy['session_sync_uid'] = sessionUidById[(s['session_id'] as num?)?.toInt() ?? -1] ?? '';
      copy['staff_sync_uid'] = staffUidById[(s['staff_id'] as num?)?.toInt() ?? -1] ?? '';
      return copy;
    }).toList();

    final enrichedSessionItems = sessionItems.map((s) {
      final copy = Map<String, Object?>.from(s);
      copy['session_sync_uid'] = sessionUidById[(s['session_id'] as num?)?.toInt() ?? -1] ?? '';
      copy['item_sync_uid'] = itemUidById[(s['item_id'] as num?)?.toInt() ?? -1] ?? '';
      return copy;
    }).toList();

    final payload = {
      'exported_at': _nowIso(),
      'app': 'Karaoke Pro - DNT',
      'schema_version': 4,
      'settings': SettingsService.instance.toSyncMap(),
      'settings_updated_at': SettingsService.instance.settingsUpdatedAt,
      'rooms': rooms,
      'staff': staff,
      'menu_items': menuItems,
      'room_sessions': enrichedSessions,
      'session_staff': enrichedSessionStaff,
      'session_items': enrichedSessionItems,
      'invoices': invoices,
    };
    return compact ? jsonEncode(payload) : const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// Safe two-way multi-device merge (Last-Write-Wins per item + union of invoices).
  /// Never blindly deletes local records created on this phone while offline.
  Future<Map<String, int>> mergeFullBackupJson(String jsonText) async {
    final decoded = jsonDecode(jsonText);
    if (decoded is! Map<String, dynamic>) {
      throw Exception('Định dạng dữ liệu sao lưu không hợp lệ.');
    }

    int mergedChanges = 0;

    // 1. Merge shop-wide settings if remote is newer
    final remoteSettings = decoded['settings'];
    final remoteSettingsUpdatedAt = (decoded['settings_updated_at'] ?? '').toString();
    if (remoteSettings is Map<String, dynamic> && remoteSettingsUpdatedAt.isNotEmpty) {
      final applied = await SettingsService.instance.applyFromSyncMap(
        remoteSettings,
        remoteSettingsUpdatedAt,
      );
      if (applied) mergedChanges++;
    }

    final remoteRooms = (decoded['rooms'] as List<dynamic>?) ?? const [];
    final remoteStaff = (decoded['staff'] as List<dynamic>?) ?? const [];
    final remoteItems = (decoded['menu_items'] as List<dynamic>?) ?? const [];
    final remoteSessions = (decoded['room_sessions'] as List<dynamic>?) ?? const [];
    final remoteSessionStaff = (decoded['session_staff'] as List<dynamic>?) ?? const [];
    final remoteSessionItems = (decoded['session_items'] as List<dynamic>?) ?? const [];
    final remoteInvoices = (decoded['invoices'] as List<dynamic>?) ?? const [];

    final db = await database;
    await db.transaction((txn) async {
      final now = _nowIso();

      // --- Rooms ---
      final localRooms = await txn.query('rooms');
      final roomByUid = <String, Map<String, Object?>>{};
      final roomByName = <String, Map<String, Object?>>{};
      for (final r in localRooms) {
        final uid = (r['sync_uid'] ?? '').toString();
        if (uid.isNotEmpty) roomByUid[uid] = r;
        roomByName[(r['name'] ?? '').toString()] = r;
      }
      final roomIdByUid = <String, int>{};
      final roomIdByName = <String, int>{};

      for (final raw in remoteRooms) {
        final m = Map<String, Object?>.from(raw as Map);
        m.remove('id');
        final uid = (m['sync_uid'] ?? '').toString();
        final name = (m['name'] ?? '').toString();
        final remoteUpd = (m['updated_at'] ?? '').toString();
        final existing = (uid.isNotEmpty ? roomByUid[uid] : null) ?? roomByName[name];
        if (existing == null) {
          m['sync_uid'] = uid.isNotEmpty ? uid : _newSyncUid('rm');
          m['updated_at'] = remoteUpd.isNotEmpty ? remoteUpd : now;
          final newId = await txn.insert('rooms', m);
          roomIdByUid[m['sync_uid'].toString()] = newId;
          roomIdByName[name] = newId;
          mergedChanges++;
        } else {
          final localId = (existing['id'] as num).toInt();
          final localUpd = (existing['updated_at'] ?? '').toString();
          if (remoteUpd.isNotEmpty && remoteUpd.compareTo(localUpd) > 0) {
            m['sync_uid'] = (existing['sync_uid'] ?? '').toString().isNotEmpty
                ? existing['sync_uid']
                : (uid.isNotEmpty ? uid : _newSyncUid('rm'));
            await txn.update('rooms', m, where: 'id = ?', whereArgs: [localId]);
            mergedChanges++;
          }
          final finalUid = (existing['sync_uid'] ?? uid).toString();
          if (finalUid.isNotEmpty) roomIdByUid[finalUid] = localId;
          roomIdByName[name] = localId;
        }
      }
      for (final r in await txn.query('rooms')) {
        final id = (r['id'] as num).toInt();
        final uid = (r['sync_uid'] ?? '').toString();
        if (uid.isNotEmpty) roomIdByUid[uid] = id;
        roomIdByName[(r['name'] ?? '').toString()] = id;
      }

      // --- Staff ---
      final localStaff = await txn.query('staff');
      final staffByUid = <String, Map<String, Object?>>{};
      final staffByName = <String, Map<String, Object?>>{};
      for (final s in localStaff) {
        final uid = (s['sync_uid'] ?? '').toString();
        if (uid.isNotEmpty) staffByUid[uid] = s;
        staffByName[(s['name'] ?? '').toString()] = s;
      }
      final staffIdByUid = <String, int>{};
      final staffIdByName = <String, int>{};

      for (final raw in remoteStaff) {
        final m = Map<String, Object?>.from(raw as Map);
        m.remove('id');
        final uid = (m['sync_uid'] ?? '').toString();
        final name = (m['name'] ?? '').toString();
        final remoteUpd = (m['updated_at'] ?? '').toString();
        final existing = (uid.isNotEmpty ? staffByUid[uid] : null) ?? staffByName[name];
        if (existing == null) {
          m['sync_uid'] = uid.isNotEmpty ? uid : _newSyncUid('st');
          m['updated_at'] = remoteUpd.isNotEmpty ? remoteUpd : now;
          final newId = await txn.insert('staff', m);
          staffIdByUid[m['sync_uid'].toString()] = newId;
          staffIdByName[name] = newId;
          mergedChanges++;
        } else {
          final localId = (existing['id'] as num).toInt();
          final localUpd = (existing['updated_at'] ?? '').toString();
          if (remoteUpd.isNotEmpty && remoteUpd.compareTo(localUpd) > 0) {
            m['sync_uid'] = (existing['sync_uid'] ?? '').toString().isNotEmpty
                ? existing['sync_uid']
                : (uid.isNotEmpty ? uid : _newSyncUid('st'));
            await txn.update('staff', m, where: 'id = ?', whereArgs: [localId]);
            mergedChanges++;
          }
          final finalUid = (existing['sync_uid'] ?? uid).toString();
          if (finalUid.isNotEmpty) staffIdByUid[finalUid] = localId;
          staffIdByName[name] = localId;
        }
      }
      for (final s in await txn.query('staff')) {
        final id = (s['id'] as num).toInt();
        final uid = (s['sync_uid'] ?? '').toString();
        if (uid.isNotEmpty) staffIdByUid[uid] = id;
        staffIdByName[(s['name'] ?? '').toString()] = id;
      }

      // --- Menu Items ---
      final localItems = await txn.query('menu_items');
      final itemByUid = <String, Map<String, Object?>>{};
      final itemByName = <String, Map<String, Object?>>{};
      for (final it in localItems) {
        final uid = (it['sync_uid'] ?? '').toString();
        if (uid.isNotEmpty) itemByUid[uid] = it;
        itemByName[(it['name'] ?? '').toString()] = it;
      }
      final itemIdByUid = <String, int>{};
      final itemIdByName = <String, int>{};

      for (final raw in remoteItems) {
        final m = Map<String, Object?>.from(raw as Map);
        m.remove('id');
        final uid = (m['sync_uid'] ?? '').toString();
        final name = (m['name'] ?? '').toString();
        final remoteUpd = (m['updated_at'] ?? '').toString();
        final existing = (uid.isNotEmpty ? itemByUid[uid] : null) ?? itemByName[name];
        if (existing == null) {
          m['sync_uid'] = uid.isNotEmpty ? uid : _newSyncUid('mi');
          m['updated_at'] = remoteUpd.isNotEmpty ? remoteUpd : now;
          final newId = await txn.insert('menu_items', m);
          itemIdByUid[m['sync_uid'].toString()] = newId;
          itemIdByName[name] = newId;
          mergedChanges++;
        } else {
          final localId = (existing['id'] as num).toInt();
          final localUpd = (existing['updated_at'] ?? '').toString();
          if (remoteUpd.isNotEmpty && remoteUpd.compareTo(localUpd) > 0) {
            m['sync_uid'] = (existing['sync_uid'] ?? '').toString().isNotEmpty
                ? existing['sync_uid']
                : (uid.isNotEmpty ? uid : _newSyncUid('mi'));
            await txn.update('menu_items', m, where: 'id = ?', whereArgs: [localId]);
            mergedChanges++;
          }
          final finalUid = (existing['sync_uid'] ?? uid).toString();
          if (finalUid.isNotEmpty) itemIdByUid[finalUid] = localId;
          itemIdByName[name] = localId;
        }
      }
      for (final it in await txn.query('menu_items')) {
        final id = (it['id'] as num).toInt();
        final uid = (it['sync_uid'] ?? '').toString();
        if (uid.isNotEmpty) itemIdByUid[uid] = id;
        itemIdByName[(it['name'] ?? '').toString()] = id;
      }

      // --- Room Sessions ---
      final localSessions = await txn.query('room_sessions');
      final sessionByUid = <String, Map<String, Object?>>{};
      final sessionByKey = <String, Map<String, Object?>>{};
      for (final s in localSessions) {
        final uid = (s['sync_uid'] ?? '').toString();
        if (uid.isNotEmpty) sessionByUid[uid] = s;
        sessionByKey['${s['room_name']}|${s['start_time']}'] = s;
      }
      final sessionIdByUid = <String, int>{};

      for (final raw in remoteSessions) {
        final m = Map<String, Object?>.from(raw as Map);
        final roomSyncUid = (m.remove('room_sync_uid') ?? '').toString();
        m.remove('id');
        final uid = (m['sync_uid'] ?? '').toString();
        final roomName = (m['room_name'] ?? '').toString();
        final startTime = (m['start_time'] ?? '').toString();
        final key = '$roomName|$startTime';
        final remoteStatus = (m['status'] ?? 'active').toString();
        final remoteUpd = (m['updated_at'] ?? '').toString();
        final mappedRoomId = (roomSyncUid.isNotEmpty ? roomIdByUid[roomSyncUid] : null) ??
            roomIdByName[roomName] ??
            (m['room_id'] as num?)?.toInt() ??
            0;
        m['room_id'] = mappedRoomId;

        final existing = (uid.isNotEmpty ? sessionByUid[uid] : null) ?? sessionByKey[key];
        if (existing == null) {
          m['sync_uid'] = uid.isNotEmpty ? uid : _newSyncUid('rs');
          m['updated_at'] = remoteUpd.isNotEmpty ? remoteUpd : now;
          final newId = await txn.insert('room_sessions', m);
          sessionIdByUid[m['sync_uid'].toString()] = newId;
          mergedChanges++;
        } else {
          final localId = (existing['id'] as num).toInt();
          final localStatus = (existing['status'] ?? 'active').toString();
          final localUpd = (existing['updated_at'] ?? '').toString();
          final shouldTakeRemote = (remoteStatus == 'completed' && localStatus != 'completed') ||
              (remoteStatus == localStatus && remoteUpd.isNotEmpty && remoteUpd.compareTo(localUpd) > 0);
          if (shouldTakeRemote) {
            m['sync_uid'] = (existing['sync_uid'] ?? '').toString().isNotEmpty
                ? existing['sync_uid']
                : (uid.isNotEmpty ? uid : _newSyncUid('rs'));
            await txn.update('room_sessions', m, where: 'id = ?', whereArgs: [localId]);
            mergedChanges++;
          }
          final finalUid = (existing['sync_uid'] ?? uid).toString();
          if (finalUid.isNotEmpty) sessionIdByUid[finalUid] = localId;
        }
      }

      // --- Session Staff ---
      final localSS = await txn.query('session_staff');
      final ssByUid = <String, Map<String, Object?>>{};
      for (final s in localSS) {
        final uid = (s['sync_uid'] ?? '').toString();
        if (uid.isNotEmpty) ssByUid[uid] = s;
      }
      for (final raw in remoteSessionStaff) {
        final m = Map<String, Object?>.from(raw as Map);
        final sessionUid = (m.remove('session_sync_uid') ?? '').toString();
        final staffUid = (m.remove('staff_sync_uid') ?? '').toString();
        m.remove('id');
        final mappedSessionId = sessionIdByUid[sessionUid];
        if (mappedSessionId == null) continue;
        m['session_id'] = mappedSessionId;
        m['staff_id'] = (staffUid.isNotEmpty ? staffIdByUid[staffUid] : null) ??
            staffIdByName[(m['staff_name'] ?? '').toString()] ??
            (m['staff_id'] as num?)?.toInt() ??
            0;

        final uid = (m['sync_uid'] ?? '').toString();
        final remoteUpd = (m['updated_at'] ?? '').toString();
        final remoteEnd = m['end_time'];
        final existing = uid.isNotEmpty ? ssByUid[uid] : null;
        if (existing == null) {
          m['sync_uid'] = uid.isNotEmpty ? uid : _newSyncUid('ss');
          m['updated_at'] = remoteUpd.isNotEmpty ? remoteUpd : now;
          await txn.insert('session_staff', m);
          mergedChanges++;
        } else {
          final localId = (existing['id'] as num).toInt();
          final localEnd = existing['end_time'];
          final localUpd = (existing['updated_at'] ?? '').toString();
          final shouldTakeRemote = (remoteEnd != null && localEnd == null) ||
              (remoteUpd.isNotEmpty && remoteUpd.compareTo(localUpd) > 0);
          if (shouldTakeRemote) {
            await txn.update('session_staff', m, where: 'id = ?', whereArgs: [localId]);
            mergedChanges++;
          }
        }
      }

      // --- Session Items ---
      final localSI = await txn.query('session_items');
      final siByUid = <String, Map<String, Object?>>{};
      for (final s in localSI) {
        final uid = (s['sync_uid'] ?? '').toString();
        if (uid.isNotEmpty) siByUid[uid] = s;
      }
      for (final raw in remoteSessionItems) {
        final m = Map<String, Object?>.from(raw as Map);
        final sessionUid = (m.remove('session_sync_uid') ?? '').toString();
        final itemUid = (m.remove('item_sync_uid') ?? '').toString();
        m.remove('id');
        final mappedSessionId = sessionIdByUid[sessionUid];
        if (mappedSessionId == null) continue;
        m['session_id'] = mappedSessionId;
        m['item_id'] = (itemUid.isNotEmpty ? itemIdByUid[itemUid] : null) ??
            itemIdByName[(m['item_name'] ?? '').toString()] ??
            (m['item_id'] as num?)?.toInt() ??
            0;

        final uid = (m['sync_uid'] ?? '').toString();
        final remoteUpd = (m['updated_at'] ?? '').toString();
        final existing = uid.isNotEmpty ? siByUid[uid] : null;
        if (existing == null) {
          m['sync_uid'] = uid.isNotEmpty ? uid : _newSyncUid('si');
          m['updated_at'] = remoteUpd.isNotEmpty ? remoteUpd : now;
          await txn.insert('session_items', m);
          mergedChanges++;
        } else {
          final localId = (existing['id'] as num).toInt();
          final localUpd = (existing['updated_at'] ?? '').toString();
          if (remoteUpd.isNotEmpty && remoteUpd.compareTo(localUpd) > 0) {
            await txn.update('session_items', m, where: 'id = ?', whereArgs: [localId]);
            mergedChanges++;
          }
        }
      }

      // --- Invoices (union by immutable invoice_code) ---
      final localInvoices = await txn.query('invoices', columns: ['invoice_code']);
      final existingCodes = localInvoices.map((r) => (r['invoice_code'] ?? '').toString()).toSet();
      for (final raw in remoteInvoices) {
        final m = Map<String, Object?>.from(raw as Map);
        m.remove('id');
        final code = (m['invoice_code'] ?? '').toString();
        if (code.isEmpty || existingCodes.contains(code)) continue;
        await txn.insert('invoices', m);
        existingCodes.add(code);
        mergedChanges++;
      }
    });

    final totalRooms = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM rooms WHERE is_active = 1')) ?? 0;
    final totalStaff = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM staff WHERE is_active = 1')) ?? 0;
    final totalItems = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM menu_items WHERE is_active = 1')) ?? 0;
    final totalInvoices = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM invoices')) ?? 0;

    return {
      'rooms': totalRooms,
      'staff': totalStaff,
      'items': totalItems,
      'invoices': totalInvoices,
      'merged_changes': mergedChanges,
    };
  }

  Future<Map<String, int>> importFullBackupJson(String jsonText) => mergeFullBackupJson(jsonText);
}
