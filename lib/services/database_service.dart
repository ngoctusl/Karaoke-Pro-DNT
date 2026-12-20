import 'dart:convert';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../models/models.dart';
import '../utils/formatters.dart';
import 'drive_sync_service.dart';

class DatabaseService {
  static final DatabaseService instance = DatabaseService._();
  DatabaseService._();

  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    final dbPath = await getDatabasesPath();
    final fullPath = p.join(dbPath, 'karaoke_pro_dnt.db');
    _db = await openDatabase(
      fullPath,
      version: 2,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
    return _db!;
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
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE rooms (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        hourly_rate REAL NOT NULL,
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
        start_time TEXT NOT NULL,
        end_time TEXT,
        status TEXT NOT NULL DEFAULT 'active',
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
        discount REAL NOT NULL DEFAULT 0,
        surcharge REAL NOT NULL DEFAULT 0,
        grand_total REAL NOT NULL,
        staff_snapshot_json TEXT NOT NULL DEFAULT '[]',
        items_snapshot_json TEXT NOT NULL DEFAULT '[]',
        created_by_email TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL,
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
      const KaraokeRoom(name: 'Phòng VIP 1', hourlyRate: 300000, unit: 'giờ', note: 'Phòng lớn 15-20 khách'),
      const KaraokeRoom(name: 'Phòng VIP 2', hourlyRate: 250000, unit: 'giờ', note: 'Phòng VIP tiêu chuẩn'),
      const KaraokeRoom(name: 'Phòng Thường 1', hourlyRate: 180000, unit: 'giờ', note: 'Phòng 8-10 khách'),
      const KaraokeRoom(name: 'Phòng Thường 2', hourlyRate: 150000, unit: 'giờ', note: 'Phòng nhỏ 5-8 khách'),
    ];
    for (final r in sampleRooms) {
      await db.insert('rooms', r.toMap());
    }

    final sampleStaff = [
      const StaffMember(name: 'Lan Anh', hourlyRate: 200000, unit: 'giờ', note: 'Phục vụ phòng'),
      const StaffMember(name: 'Minh Thư', hourlyRate: 200000, unit: 'giờ', note: 'Phục vụ phòng'),
      const StaffMember(name: 'Ngọc Hân', hourlyRate: 250000, unit: 'giờ', note: 'Phục vụ VIP'),
      const StaffMember(name: 'Thảo Vy', hourlyRate: 200000, unit: 'giờ', note: 'Phục vụ phòng'),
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
    int id;
    if (room.id == null) {
      id = await db.insert('rooms', room.toMap());
    } else {
      await db.update('rooms', room.toMap(), where: 'id = ?', whereArgs: [room.id]);
      id = room.id!;
    }
    DriveSyncService.instance.triggerAutoBackupIfEnabled();
    return id;
  }

  Future<void> deleteRoom(int id) async {
    final db = await database;
    await db.update('rooms', {'is_active': 0}, where: 'id = ?', whereArgs: [id]);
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
    int id;
    if (staff.id == null) {
      id = await db.insert('staff', staff.toMap());
    } else {
      await db.update('staff', staff.toMap(), where: 'id = ?', whereArgs: [staff.id]);
      id = staff.id!;
    }
    DriveSyncService.instance.triggerAutoBackupIfEnabled();
    return id;
  }

  Future<void> deleteStaff(int id) async {
    final db = await database;
    await db.update('staff', {'is_active': 0}, where: 'id = ?', whereArgs: [id]);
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
    int id;
    if (item.id == null) {
      id = await db.insert('menu_items', item.toMap());
    } else {
      await db.update('menu_items', item.toMap(), where: 'id = ?', whereArgs: [item.id]);
      id = item.id!;
    }
    DriveSyncService.instance.triggerAutoBackupIfEnabled();
    return id;
  }

  Future<void> deleteMenuItem(int id) async {
    final db = await database;
    await db.update('menu_items', {'is_active': 0}, where: 'id = ?', whereArgs: [id]);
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
    String note = '',
  }) async {
    final db = await database;
    final now = DateTime.now();
    return db.transaction((txn) async {
      final sessionId = await txn.insert('room_sessions', {
        'room_id': room.id,
        'room_name': room.name,
        'hourly_rate': room.hourlyRate,
        'start_time': now.toIso8601String(),
        'end_time': null,
        'status': 'active',
        'note': note,
      });

      for (final s in initialStaff) {
        await txn.insert('session_staff', {
          'session_id': sessionId,
          'staff_id': s.id,
          'staff_name': s.name,
          'hourly_rate': s.hourlyRate,
          'start_time': now.toIso8601String(),
          'end_time': null,
          'note': '',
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
          'quantity': entry.value,
          'added_at': now.toIso8601String(),
        });
        await txn.rawUpdate(
          'UPDATE menu_items SET stock_quantity = MAX(0, stock_quantity - ?) WHERE id = ?',
          [entry.value, item.id],
        );
      }

      return sessionId;
    });
  }

  Future<void> addStaffToSession(int sessionId, StaffMember staff) async {
    final db = await database;
    await db.insert('session_staff', {
      'session_id': sessionId,
      'staff_id': staff.id,
      'staff_name': staff.name,
      'hourly_rate': staff.hourlyRate,
      'start_time': DateTime.now().toIso8601String(),
      'end_time': null,
      'note': '',
    });
  }

  Future<void> endStaffShift(int sessionStaffEntryId) async {
    final db = await database;
    await db.update(
      'session_staff',
      {'end_time': DateTime.now().toIso8601String()},
      where: 'id = ?',
      whereArgs: [sessionStaffEntryId],
    );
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
            'quantity': deltaQty,
            'added_at': DateTime.now().toIso8601String(),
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
            {'quantity': newQty},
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
        await txn.update('session_items', {'quantity': newQty}, where: 'id = ?', whereArgs: [entryId]);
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
  }

  Future<InvoiceRecord> checkoutSession({
    required ActiveSessionDetail detail,
    required String roundingMode,
    required String createdByEmail,
    double discount = 0,
    double surcharge = 0,
    String note = '',
  }) async {
    final db = await database;
    final now = DateTime.now();

    final roomDuration = detail.session.elapsed(now);
    final roomTotal = calculateHourlyCharge(roomDuration, detail.session.hourlyRate, roundingMode);

    final List<InvoiceStaffSnapshot> staffSnapshots = [];
    double staffTotal = 0;
    for (final s in detail.staffEntries) {
      final end = s.endTime ?? now;
      final dur = end.difference(s.startTime).isNegative ? Duration.zero : end.difference(s.startTime);
      final fee = calculateHourlyCharge(dur, s.hourlyRate, roundingMode);
      staffTotal += fee;
      staffSnapshots.add(InvoiceStaffSnapshot(
        staffId: s.staffId,
        staffName: s.staffName,
        hourlyRate: s.hourlyRate,
        startTime: s.startTime,
        endTime: end,
        durationMinutes: (dur.inSeconds / 60).ceil(),
        total: fee,
      ));
    }

    final List<InvoiceItemSnapshot> itemSnapshots = [];
    double itemsTotal = 0;
    for (final it in detail.itemEntries) {
      final t = it.lineTotal;
      itemsTotal += t;
      itemSnapshots.add(InvoiceItemSnapshot(
        itemId: it.itemId,
        itemName: it.itemName,
        unit: it.unit,
        unitPrice: it.unitPrice,
        quantity: it.quantity,
        total: t,
      ));
    }

    final grandTotal = (roomTotal + staffTotal + itemsTotal - discount + surcharge).clamp(0, double.infinity).toDouble();
    final code = 'HD${DateFormat('yyMMddHHmmss').format(now)}';

    final invoice = InvoiceRecord(
      invoiceCode: code,
      sessionId: detail.session.id!,
      roomId: detail.session.roomId,
      roomName: detail.session.roomName,
      roomHourlyRate: detail.session.hourlyRate,
      startTime: detail.session.startTime,
      endTime: now,
      durationMinutes: (roomDuration.inSeconds / 60).ceil(),
      roomTotal: roomTotal,
      staffTotal: staffTotal,
      itemsTotal: itemsTotal,
      discount: discount,
      surcharge: surcharge,
      grandTotal: grandTotal,
      staffItems: staffSnapshots,
      consumedItems: itemSnapshots,
      createdByEmail: createdByEmail,
      createdAt: now,
      note: note,
    );

    final insertedId = await db.transaction((txn) async {
      await txn.update(
        'session_staff',
        {'end_time': now.toIso8601String()},
        where: 'session_id = ? AND end_time IS NULL',
        whereArgs: [detail.session.id],
      );
      await txn.update(
        'room_sessions',
        {
          'end_time': now.toIso8601String(),
          'status': 'completed',
          'note': note,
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
      discount: invoice.discount,
      surcharge: invoice.surcharge,
      grandTotal: invoice.grandTotal,
      staffItems: invoice.staffItems,
      consumedItems: invoice.consumedItems,
      createdByEmail: invoice.createdByEmail,
      createdAt: invoice.createdAt,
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

  // ==================== BACKUP / RESTORE ====================
  Future<String> exportFullBackupJson() async {
    final db = await database;
    final payload = {
      'exported_at': DateTime.now().toIso8601String(),
      'app': 'Karaoke Pro - DNT',
      'schema_version': 2,
      'rooms': await db.query('rooms'),
      'staff': await db.query('staff'),
      'menu_items': await db.query('menu_items'),
      'invoices': await db.query('invoices'),
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  Future<Map<String, int>> importFullBackupJson(String jsonText) async {
    final decoded = jsonDecode(jsonText);
    if (decoded is! Map<String, dynamic>) {
      throw Exception('Định dạng dữ liệu sao lưu không hợp lệ.');
    }
    final rooms = (decoded['rooms'] as List<dynamic>?) ?? const [];
    final staff = (decoded['staff'] as List<dynamic>?) ?? const [];
    final items = (decoded['menu_items'] as List<dynamic>?) ?? const [];
    final invoices = (decoded['invoices'] as List<dynamic>?) ?? const [];

    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('rooms');
      await txn.delete('staff');
      await txn.delete('menu_items');
      await txn.delete('invoices');

      for (final r in rooms) {
        await txn.insert('rooms', Map<String, Object?>.from(r as Map),
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final s in staff) {
        await txn.insert('staff', Map<String, Object?>.from(s as Map),
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final it in items) {
        await txn.insert('menu_items', Map<String, Object?>.from(it as Map),
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final inv in invoices) {
        await txn.insert('invoices', Map<String, Object?>.from(inv as Map),
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });

    return {
      'rooms': rooms.length,
      'staff': staff.length,
      'items': items.length,
      'invoices': invoices.length,
    };
  }
}
