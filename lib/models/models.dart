import 'dart:convert';

class KaraokeRoom {
  final int? id;
  final String name;
  final double hourlyRate;
  final double depreciationRatePerHour;
  final String unit;
  final String note;
  final bool isActive;

  const KaraokeRoom({
    this.id,
    required this.name,
    required this.hourlyRate,
    this.depreciationRatePerHour = 0,
    this.unit = 'giờ',
    this.note = '',
    this.isActive = true,
  });

  KaraokeRoom copyWith({
    int? id,
    String? name,
    double? hourlyRate,
    double? depreciationRatePerHour,
    String? unit,
    String? note,
    bool? isActive,
  }) {
    return KaraokeRoom(
      id: id ?? this.id,
      name: name ?? this.name,
      hourlyRate: hourlyRate ?? this.hourlyRate,
      depreciationRatePerHour: depreciationRatePerHour ?? this.depreciationRatePerHour,
      unit: unit ?? this.unit,
      note: note ?? this.note,
      isActive: isActive ?? this.isActive,
    );
  }

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'name': name,
        'hourly_rate': hourlyRate,
        'depreciation_rate': depreciationRatePerHour,
        'unit': unit,
        'note': note,
        'is_active': isActive ? 1 : 0,
      };

  factory KaraokeRoom.fromMap(Map<String, dynamic> m) => KaraokeRoom(
        id: m['id'] as int?,
        name: (m['name'] ?? '') as String,
        hourlyRate: (m['hourly_rate'] as num?)?.toDouble() ?? 0,
        depreciationRatePerHour: (m['depreciation_rate'] as num?)?.toDouble() ?? 0,
        unit: (m['unit'] ?? 'giờ') as String,
        note: (m['note'] ?? '') as String,
        isActive: (m['is_active'] ?? 1) == 1,
      );
}

class StaffMember {
  final int? id;
  final String name;
  final double hourlyRate;
  final double hireRatePerHour;
  final String unit;
  final String phone;
  final String note;
  final bool isActive;

  const StaffMember({
    this.id,
    required this.name,
    required this.hourlyRate,
    this.hireRatePerHour = 0,
    this.unit = 'giờ',
    this.phone = '',
    this.note = '',
    this.isActive = true,
  });

  StaffMember copyWith({
    int? id,
    String? name,
    double? hourlyRate,
    double? hireRatePerHour,
    String? unit,
    String? phone,
    String? note,
    bool? isActive,
  }) {
    return StaffMember(
      id: id ?? this.id,
      name: name ?? this.name,
      hourlyRate: hourlyRate ?? this.hourlyRate,
      hireRatePerHour: hireRatePerHour ?? this.hireRatePerHour,
      unit: unit ?? this.unit,
      phone: phone ?? this.phone,
      note: note ?? this.note,
      isActive: isActive ?? this.isActive,
    );
  }

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'name': name,
        'hourly_rate': hourlyRate,
        'hire_rate': hireRatePerHour,
        'unit': unit,
        'phone': phone,
        'note': note,
        'is_active': isActive ? 1 : 0,
      };

  factory StaffMember.fromMap(Map<String, dynamic> m) => StaffMember(
        id: m['id'] as int?,
        name: (m['name'] ?? '') as String,
        hourlyRate: (m['hourly_rate'] as num?)?.toDouble() ?? 0,
        hireRatePerHour: (m['hire_rate'] as num?)?.toDouble() ?? 0,
        unit: (m['unit'] ?? 'giờ') as String,
        phone: (m['phone'] ?? '') as String,
        note: (m['note'] ?? '') as String,
        isActive: (m['is_active'] ?? 1) == 1,
      );
}

class MenuItemModel {
  final int? id;
  final String name;
  final double unitPrice;
  final double costPrice;
  final String unit;
  final int stockQuantity;
  final String note;
  final bool isActive;

  const MenuItemModel({
    this.id,
    required this.name,
    required this.unitPrice,
    this.costPrice = 0,
    this.unit = 'lon',
    this.stockQuantity = 0,
    this.note = '',
    this.isActive = true,
  });

  MenuItemModel copyWith({
    int? id,
    String? name,
    double? unitPrice,
    double? costPrice,
    String? unit,
    int? stockQuantity,
    String? note,
    bool? isActive,
  }) {
    return MenuItemModel(
      id: id ?? this.id,
      name: name ?? this.name,
      unitPrice: unitPrice ?? this.unitPrice,
      costPrice: costPrice ?? this.costPrice,
      unit: unit ?? this.unit,
      stockQuantity: stockQuantity ?? this.stockQuantity,
      note: note ?? this.note,
      isActive: isActive ?? this.isActive,
    );
  }

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'name': name,
        'unit_price': unitPrice,
        'cost_price': costPrice,
        'unit': unit,
        'stock_quantity': stockQuantity,
        'note': note,
        'is_active': isActive ? 1 : 0,
      };

  factory MenuItemModel.fromMap(Map<String, dynamic> m) => MenuItemModel(
        id: m['id'] as int?,
        name: (m['name'] ?? '') as String,
        unitPrice: (m['unit_price'] as num?)?.toDouble() ?? 0,
        costPrice: (m['cost_price'] as num?)?.toDouble() ?? 0,
        unit: (m['unit'] ?? 'phần') as String,
        stockQuantity: (m['stock_quantity'] as num?)?.toInt() ?? 0,
        note: (m['note'] ?? '') as String,
        isActive: (m['is_active'] ?? 1) == 1,
      );
}

class RoomSession {
  final int? id;
  final int roomId;
  final String roomName;
  final double hourlyRate;
  final double depreciationRatePerHour;
  final String unit;
  final DateTime startTime;
  final DateTime? endTime;
  final String status; // 'active' | 'completed'
  final String customerName;
  final String customerContact;
  final String note;

  const RoomSession({
    this.id,
    required this.roomId,
    required this.roomName,
    required this.hourlyRate,
    this.depreciationRatePerHour = 0,
    this.unit = 'giờ',
    required this.startTime,
    this.endTime,
    this.status = 'active',
    this.customerName = '',
    this.customerContact = '',
    this.note = '',
  });

  bool get hasCustomerInfo =>
      customerName.trim().isNotEmpty ||
      customerContact.trim().isNotEmpty ||
      note.trim().isNotEmpty;

  Duration elapsed([DateTime? now]) {
    final end = endTime ?? now ?? DateTime.now();
    final diff = end.difference(startTime);
    return diff.isNegative ? Duration.zero : diff;
  }

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'room_id': roomId,
        'room_name': roomName,
        'hourly_rate': hourlyRate,
        'depreciation_rate': depreciationRatePerHour,
        'unit': unit,
        'start_time': startTime.toIso8601String(),
        'end_time': endTime?.toIso8601String(),
        'status': status,
        'customer_name': customerName,
        'customer_contact': customerContact,
        'note': note,
      };

  factory RoomSession.fromMap(Map<String, dynamic> m) => RoomSession(
        id: m['id'] as int?,
        roomId: (m['room_id'] as num).toInt(),
        roomName: (m['room_name'] ?? '') as String,
        hourlyRate: (m['hourly_rate'] as num?)?.toDouble() ?? 0,
        depreciationRatePerHour: (m['depreciation_rate'] as num?)?.toDouble() ?? 0,
        unit: (m['unit'] ?? 'giờ') as String,
        startTime: DateTime.parse(m['start_time'] as String),
        endTime: m['end_time'] != null ? DateTime.parse(m['end_time'] as String) : null,
        status: (m['status'] ?? 'active') as String,
        customerName: (m['customer_name'] ?? '') as String,
        customerContact: (m['customer_contact'] ?? '') as String,
        note: (m['note'] ?? '') as String,
      );
}

class SessionStaffEntry {
  final int? id;
  final int sessionId;
  final int staffId;
  final String staffName;
  final double hourlyRate;
  final double hireRatePerHour;
  final String unit;
  final DateTime startTime;
  final DateTime? endTime;
  final String note;

  const SessionStaffEntry({
    this.id,
    required this.sessionId,
    required this.staffId,
    required this.staffName,
    required this.hourlyRate,
    this.hireRatePerHour = 0,
    this.unit = 'giờ',
    required this.startTime,
    this.endTime,
    this.note = '',
  });

  bool get isWorking => endTime == null;

  Duration elapsed([DateTime? now]) {
    final end = endTime ?? now ?? DateTime.now();
    final diff = end.difference(startTime);
    return diff.isNegative ? Duration.zero : diff;
  }

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'session_id': sessionId,
        'staff_id': staffId,
        'staff_name': staffName,
        'hourly_rate': hourlyRate,
        'hire_rate': hireRatePerHour,
        'unit': unit,
        'start_time': startTime.toIso8601String(),
        'end_time': endTime?.toIso8601String(),
        'note': note,
      };

  factory SessionStaffEntry.fromMap(Map<String, dynamic> m) => SessionStaffEntry(
        id: m['id'] as int?,
        sessionId: (m['session_id'] as num).toInt(),
        staffId: (m['staff_id'] as num).toInt(),
        staffName: (m['staff_name'] ?? '') as String,
        hourlyRate: (m['hourly_rate'] as num?)?.toDouble() ?? 0,
        hireRatePerHour: (m['hire_rate'] as num?)?.toDouble() ?? 0,
        unit: (m['unit'] ?? 'giờ') as String,
        startTime: DateTime.parse(m['start_time'] as String),
        endTime: m['end_time'] != null ? DateTime.parse(m['end_time'] as String) : null,
        note: (m['note'] ?? '') as String,
      );
}

class SessionItemEntry {
  final int? id;
  final int sessionId;
  final int itemId;
  final String itemName;
  final String unit;
  final double unitPrice;
  final double costPrice;
  final int quantity;
  final DateTime addedAt;

  const SessionItemEntry({
    this.id,
    required this.sessionId,
    required this.itemId,
    required this.itemName,
    required this.unit,
    required this.unitPrice,
    this.costPrice = 0,
    required this.quantity,
    required this.addedAt,
  });

  double get lineTotal => unitPrice * quantity;
  double get lineCost => costPrice * quantity;

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'session_id': sessionId,
        'item_id': itemId,
        'item_name': itemName,
        'unit': unit,
        'unit_price': unitPrice,
        'cost_price': costPrice,
        'quantity': quantity,
        'added_at': addedAt.toIso8601String(),
      };

  factory SessionItemEntry.fromMap(Map<String, dynamic> m) => SessionItemEntry(
        id: m['id'] as int?,
        sessionId: (m['session_id'] as num).toInt(),
        itemId: (m['item_id'] as num).toInt(),
        itemName: (m['item_name'] ?? '') as String,
        unit: (m['unit'] ?? 'phần') as String,
        unitPrice: (m['unit_price'] as num?)?.toDouble() ?? 0,
        costPrice: (m['cost_price'] as num?)?.toDouble() ?? 0,
        quantity: (m['quantity'] as num?)?.toInt() ?? 0,
        addedAt: DateTime.parse(m['added_at'] as String),
      );
}

class ActiveSessionDetail {
  final RoomSession session;
  final List<SessionStaffEntry> staffEntries;
  final List<SessionItemEntry> itemEntries;

  const ActiveSessionDetail({
    required this.session,
    required this.staffEntries,
    required this.itemEntries,
  });

  List<SessionStaffEntry> get activeStaff =>
      staffEntries.where((e) => e.isWorking).toList();
}

class InvoiceStaffSnapshot {
  final int staffId;
  final String staffName;
  final double hourlyRate;
  final double hireRatePerHour;
  final DateTime startTime;
  final DateTime endTime;
  final int durationMinutes;
  final double total;
  final double costTotal;

  const InvoiceStaffSnapshot({
    required this.staffId,
    required this.staffName,
    required this.hourlyRate,
    this.hireRatePerHour = 0,
    required this.startTime,
    required this.endTime,
    required this.durationMinutes,
    required this.total,
    this.costTotal = 0,
  });

  double get profit => total - costTotal;

  Map<String, dynamic> toJson() => {
        'staffId': staffId,
        'staffName': staffName,
        'hourlyRate': hourlyRate,
        'hireRatePerHour': hireRatePerHour,
        'startTime': startTime.toIso8601String(),
        'endTime': endTime.toIso8601String(),
        'durationMinutes': durationMinutes,
        'total': total,
        'costTotal': costTotal,
      };

  factory InvoiceStaffSnapshot.fromJson(Map<String, dynamic> j) => InvoiceStaffSnapshot(
        staffId: (j['staffId'] as num).toInt(),
        staffName: (j['staffName'] ?? '') as String,
        hourlyRate: (j['hourlyRate'] as num?)?.toDouble() ?? 0,
        hireRatePerHour: (j['hireRatePerHour'] as num?)?.toDouble() ?? 0,
        startTime: DateTime.parse(j['startTime'] as String),
        endTime: DateTime.parse(j['endTime'] as String),
        durationMinutes: (j['durationMinutes'] as num?)?.toInt() ?? 0,
        total: (j['total'] as num?)?.toDouble() ?? 0,
        costTotal: (j['costTotal'] as num?)?.toDouble() ?? 0,
      );
}

class InvoiceItemSnapshot {
  final int itemId;
  final String itemName;
  final String unit;
  final double unitPrice;
  final double costPrice;
  final int quantity;
  final double total;
  final double costTotal;

  const InvoiceItemSnapshot({
    required this.itemId,
    required this.itemName,
    required this.unit,
    required this.unitPrice,
    this.costPrice = 0,
    required this.quantity,
    required this.total,
    this.costTotal = 0,
  });

  double get profit => total - costTotal;

  Map<String, dynamic> toJson() => {
        'itemId': itemId,
        'itemName': itemName,
        'unit': unit,
        'unitPrice': unitPrice,
        'costPrice': costPrice,
        'quantity': quantity,
        'total': total,
        'costTotal': costTotal,
      };

  factory InvoiceItemSnapshot.fromJson(Map<String, dynamic> j) {
    final qty = (j['quantity'] as num?)?.toInt() ?? 0;
    final cp = (j['costPrice'] as num?)?.toDouble() ?? 0;
    final ct = (j['costTotal'] as num?)?.toDouble() ?? (cp * qty);
    return InvoiceItemSnapshot(
      itemId: (j['itemId'] as num).toInt(),
      itemName: (j['itemName'] ?? '') as String,
      unit: (j['unit'] ?? 'phần') as String,
      unitPrice: (j['unitPrice'] as num?)?.toDouble() ?? 0,
      costPrice: cp,
      quantity: qty,
      total: (j['total'] as num?)?.toDouble() ?? 0,
      costTotal: ct,
    );
  }
}

class InvoiceRecord {
  final int? id;
  final String invoiceCode;
  final int sessionId;
  final int roomId;
  final String roomName;
  final double roomHourlyRate;
  final DateTime startTime;
  final DateTime endTime;
  final int durationMinutes;
  final double roomTotal;
  final double staffTotal;
  final double itemsTotal;
  final double roomCost;
  final double staffCost;
  final double itemsCost;
  final double totalCost;
  final double netProfit;
  final double discount;
  final double surcharge;
  final double grandTotal;
  final List<InvoiceStaffSnapshot> staffItems;
  final List<InvoiceItemSnapshot> consumedItems;
  final String createdByEmail;
  final DateTime createdAt;
  final String customerName;
  final String customerContact;
  final String note;

  const InvoiceRecord({
    this.id,
    required this.invoiceCode,
    required this.sessionId,
    required this.roomId,
    required this.roomName,
    required this.roomHourlyRate,
    required this.startTime,
    required this.endTime,
    required this.durationMinutes,
    required this.roomTotal,
    required this.staffTotal,
    required this.itemsTotal,
    this.roomCost = 0,
    this.staffCost = 0,
    this.itemsCost = 0,
    this.totalCost = 0,
    this.netProfit = 0,
    this.discount = 0,
    this.surcharge = 0,
    required this.grandTotal,
    required this.staffItems,
    required this.consumedItems,
    required this.createdByEmail,
    required this.createdAt,
    this.customerName = '',
    this.customerContact = '',
    this.note = '',
  });

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'invoice_code': invoiceCode,
        'session_id': sessionId,
        'room_id': roomId,
        'room_name': roomName,
        'room_hourly_rate': roomHourlyRate,
        'start_time': startTime.toIso8601String(),
        'end_time': endTime.toIso8601String(),
        'duration_minutes': durationMinutes,
        'room_total': roomTotal,
        'staff_total': staffTotal,
        'items_total': itemsTotal,
        'room_cost': roomCost,
        'staff_cost': staffCost,
        'items_cost': itemsCost,
        'total_cost': totalCost,
        'net_profit': netProfit,
        'discount': discount,
        'surcharge': surcharge,
        'grand_total': grandTotal,
        'staff_snapshot_json': jsonEncode(staffItems.map((e) => e.toJson()).toList()),
        'items_snapshot_json': jsonEncode(consumedItems.map((e) => e.toJson()).toList()),
        'created_by_email': createdByEmail,
        'created_at': createdAt.toIso8601String(),
        'customer_name': customerName,
        'customer_contact': customerContact,
        'note': note,
      };

  factory InvoiceRecord.fromMap(Map<String, dynamic> m) {
    final staffRaw = jsonDecode((m['staff_snapshot_json'] ?? '[]') as String) as List<dynamic>;
    final itemsRaw = jsonDecode((m['items_snapshot_json'] ?? '[]') as String) as List<dynamic>;
    final grand = (m['grand_total'] as num?)?.toDouble() ?? 0;
    final rCost = (m['room_cost'] as num?)?.toDouble() ?? 0;
    final sCost = (m['staff_cost'] as num?)?.toDouble() ?? 0;
    final iCost = (m['items_cost'] as num?)?.toDouble() ?? 0;
    final tCost = (m['total_cost'] as num?)?.toDouble() ?? (rCost + sCost + iCost);
    final profit = m['net_profit'] != null
        ? (m['net_profit'] as num).toDouble()
        : (grand - tCost);
    return InvoiceRecord(
      id: m['id'] as int?,
      invoiceCode: (m['invoice_code'] ?? '') as String,
      sessionId: (m['session_id'] as num).toInt(),
      roomId: (m['room_id'] as num).toInt(),
      roomName: (m['room_name'] ?? '') as String,
      roomHourlyRate: (m['room_hourly_rate'] as num?)?.toDouble() ?? 0,
      startTime: DateTime.parse(m['start_time'] as String),
      endTime: DateTime.parse(m['end_time'] as String),
      durationMinutes: (m['duration_minutes'] as num?)?.toInt() ?? 0,
      roomTotal: (m['room_total'] as num?)?.toDouble() ?? 0,
      staffTotal: (m['staff_total'] as num?)?.toDouble() ?? 0,
      itemsTotal: (m['items_total'] as num?)?.toDouble() ?? 0,
      roomCost: rCost,
      staffCost: sCost,
      itemsCost: iCost,
      totalCost: tCost,
      netProfit: profit,
      discount: (m['discount'] as num?)?.toDouble() ?? 0,
      surcharge: (m['surcharge'] as num?)?.toDouble() ?? 0,
      grandTotal: grand,
      staffItems: staffRaw
          .map((e) => InvoiceStaffSnapshot.fromJson(e as Map<String, dynamic>))
          .toList(),
      consumedItems: itemsRaw
          .map((e) => InvoiceItemSnapshot.fromJson(e as Map<String, dynamic>))
          .toList(),
      createdByEmail: (m['created_by_email'] ?? '') as String,
      createdAt: DateTime.parse(m['created_at'] as String),
      customerName: (m['customer_name'] ?? '') as String,
      customerContact: (m['customer_contact'] ?? '') as String,
      note: (m['note'] ?? '') as String,
    );
  }
}

class AppSettings {
  final String shopName;
  final String shopAddress;
  final String shopPhone;
  final String receiptHeader;
  final String receiptFooter;
  final String receiptSubtitle;
  final String receiptWifiInfo;
  final String receiptBankInfo;
  final bool receiptShowAddressPhone;
  final bool receiptShowInvoiceCode;
  final bool receiptShowCheckInOut;
  final bool receiptShowSubtotalBreakdown;
  final bool receiptShowExtraInfo;
  final bool receiptShowSignatureLine;
  final bool receiptShopNameLarge;
  final bool receiptTotalLarge;
  final String receiptDividerStyle; // 'dash' | 'star' | 'underscore'
  final int receiptFeedLines;
  final bool receiptAutoCut;
  final int receiptCopies;
  final int paperWidthMm; // 58 or 80
  final String printerType; // 'bluetooth' | 'lan'
  final String printerBluetoothName;
  final String printerBluetoothAddress;
  final String printerLanIp;
  final int printerLanPort;
  final bool printAsciiOnly;
  final bool showStaffDetailOnReceipt;
  final String receiptStaffDisplayMode; // 'detail' | 'summary' | 'merge_room' | 'merge_surcharge'
  final String receiptStaffCustomLabel;
  final bool autoPromptPrintAfterCheckout;
  final bool enableRoomOvertimeAlert;
  final int roomOvertimeMinutes;
  final bool enableStaffOvertimeAlert;
  final int staffOvertimeMinutes;
  final String billingRoundingMode; // 'hour' | 'exact' | 'second' | 'block15' | 'block30' | 'min60'
  final String staffBillingRoundingMode;
  final bool enablePriceRounding;
  final int priceRoundingStep;
  final bool allowEditSessionTime;
  final bool autoDownloadUpdate;
  final String updateRepo;
  final bool autoBackupGoogleDrive;

  const AppSettings({
    this.shopName = 'KARAOKE PRO - DNT',
    this.shopAddress = 'Sơn La, Việt Nam',
    this.shopPhone = '09xx.xxx.xxx',
    this.receiptHeader = 'HÓA ĐƠN THANH TOÁN',
    this.receiptFooter = 'Cảm ơn quý khách & Hẹn gặp lại!',
    this.receiptSubtitle = '',
    this.receiptWifiInfo = '',
    this.receiptBankInfo = '',
    this.receiptShowAddressPhone = true,
    this.receiptShowInvoiceCode = true,
    this.receiptShowCheckInOut = true,
    this.receiptShowSubtotalBreakdown = true,
    this.receiptShowExtraInfo = true,
    this.receiptShowSignatureLine = false,
    this.receiptShopNameLarge = true,
    this.receiptTotalLarge = true,
    this.receiptDividerStyle = 'dash',
    this.receiptFeedLines = 3,
    this.receiptAutoCut = true,
    this.receiptCopies = 1,
    this.paperWidthMm = 58,
    this.printerType = 'bluetooth',
    this.printerBluetoothName = '',
    this.printerBluetoothAddress = '',
    this.printerLanIp = '192.168.1.100',
    this.printerLanPort = 9100,
    this.printAsciiOnly = true,
    this.showStaffDetailOnReceipt = true,
    this.receiptStaffDisplayMode = 'detail',
    this.receiptStaffCustomLabel = 'Phí dịch vụ',
    this.autoPromptPrintAfterCheckout = true,
    this.enableRoomOvertimeAlert = true,
    this.roomOvertimeMinutes = 120,
    this.enableStaffOvertimeAlert = true,
    this.staffOvertimeMinutes = 120,
    this.billingRoundingMode = 'exact',
    this.staffBillingRoundingMode = 'exact',
    this.enablePriceRounding = false,
    this.priceRoundingStep = 1000,
    this.allowEditSessionTime = true,
    this.autoDownloadUpdate = true,
    this.updateRepo = 'ngoctusl/Karaoke-Pro-DNT',
    this.autoBackupGoogleDrive = true,
  });

  int get effectivePriceRoundingStep =>
      enablePriceRounding ? (priceRoundingStep < 1000 ? 1000 : priceRoundingStep) : 0;

  AppSettings copyWith({
    String? shopName,
    String? shopAddress,
    String? shopPhone,
    String? receiptHeader,
    String? receiptFooter,
    String? receiptSubtitle,
    String? receiptWifiInfo,
    String? receiptBankInfo,
    bool? receiptShowAddressPhone,
    bool? receiptShowInvoiceCode,
    bool? receiptShowCheckInOut,
    bool? receiptShowSubtotalBreakdown,
    bool? receiptShowExtraInfo,
    bool? receiptShowSignatureLine,
    bool? receiptShopNameLarge,
    bool? receiptTotalLarge,
    String? receiptDividerStyle,
    int? receiptFeedLines,
    bool? receiptAutoCut,
    int? receiptCopies,
    int? paperWidthMm,
    String? printerType,
    String? printerBluetoothName,
    String? printerBluetoothAddress,
    String? printerLanIp,
    int? printerLanPort,
    bool? printAsciiOnly,
    bool? showStaffDetailOnReceipt,
    String? receiptStaffDisplayMode,
    String? receiptStaffCustomLabel,
    bool? autoPromptPrintAfterCheckout,
    bool? enableRoomOvertimeAlert,
    int? roomOvertimeMinutes,
    bool? enableStaffOvertimeAlert,
    int? staffOvertimeMinutes,
    String? billingRoundingMode,
    String? staffBillingRoundingMode,
    bool? enablePriceRounding,
    int? priceRoundingStep,
    bool? allowEditSessionTime,
    bool? autoDownloadUpdate,
    String? updateRepo,
    bool? autoBackupGoogleDrive,
  }) {
    return AppSettings(
      shopName: shopName ?? this.shopName,
      shopAddress: shopAddress ?? this.shopAddress,
      shopPhone: shopPhone ?? this.shopPhone,
      receiptHeader: receiptHeader ?? this.receiptHeader,
      receiptFooter: receiptFooter ?? this.receiptFooter,
      receiptSubtitle: receiptSubtitle ?? this.receiptSubtitle,
      receiptWifiInfo: receiptWifiInfo ?? this.receiptWifiInfo,
      receiptBankInfo: receiptBankInfo ?? this.receiptBankInfo,
      receiptShowAddressPhone: receiptShowAddressPhone ?? this.receiptShowAddressPhone,
      receiptShowInvoiceCode: receiptShowInvoiceCode ?? this.receiptShowInvoiceCode,
      receiptShowCheckInOut: receiptShowCheckInOut ?? this.receiptShowCheckInOut,
      receiptShowSubtotalBreakdown: receiptShowSubtotalBreakdown ?? this.receiptShowSubtotalBreakdown,
      receiptShowExtraInfo: receiptShowExtraInfo ?? this.receiptShowExtraInfo,
      receiptShowSignatureLine: receiptShowSignatureLine ?? this.receiptShowSignatureLine,
      receiptShopNameLarge: receiptShopNameLarge ?? this.receiptShopNameLarge,
      receiptTotalLarge: receiptTotalLarge ?? this.receiptTotalLarge,
      receiptDividerStyle: receiptDividerStyle ?? this.receiptDividerStyle,
      receiptFeedLines: receiptFeedLines ?? this.receiptFeedLines,
      receiptAutoCut: receiptAutoCut ?? this.receiptAutoCut,
      receiptCopies: receiptCopies ?? this.receiptCopies,
      paperWidthMm: paperWidthMm ?? this.paperWidthMm,
      printerType: printerType ?? this.printerType,
      printerBluetoothName: printerBluetoothName ?? this.printerBluetoothName,
      printerBluetoothAddress: printerBluetoothAddress ?? this.printerBluetoothAddress,
      printerLanIp: printerLanIp ?? this.printerLanIp,
      printerLanPort: printerLanPort ?? this.printerLanPort,
      printAsciiOnly: printAsciiOnly ?? this.printAsciiOnly,
      showStaffDetailOnReceipt: showStaffDetailOnReceipt ?? this.showStaffDetailOnReceipt,
      receiptStaffDisplayMode: receiptStaffDisplayMode ?? this.receiptStaffDisplayMode,
      receiptStaffCustomLabel: receiptStaffCustomLabel ?? this.receiptStaffCustomLabel,
      autoPromptPrintAfterCheckout: autoPromptPrintAfterCheckout ?? this.autoPromptPrintAfterCheckout,
      enableRoomOvertimeAlert: enableRoomOvertimeAlert ?? this.enableRoomOvertimeAlert,
      roomOvertimeMinutes: roomOvertimeMinutes ?? this.roomOvertimeMinutes,
      enableStaffOvertimeAlert: enableStaffOvertimeAlert ?? this.enableStaffOvertimeAlert,
      staffOvertimeMinutes: staffOvertimeMinutes ?? this.staffOvertimeMinutes,
      billingRoundingMode: billingRoundingMode ?? this.billingRoundingMode,
      staffBillingRoundingMode: staffBillingRoundingMode ?? this.staffBillingRoundingMode,
      enablePriceRounding: enablePriceRounding ?? this.enablePriceRounding,
      priceRoundingStep: priceRoundingStep ?? this.priceRoundingStep,
      allowEditSessionTime: allowEditSessionTime ?? this.allowEditSessionTime,
      autoDownloadUpdate: autoDownloadUpdate ?? this.autoDownloadUpdate,
      updateRepo: updateRepo ?? this.updateRepo,
      autoBackupGoogleDrive: autoBackupGoogleDrive ?? this.autoBackupGoogleDrive,
    );
  }
}

class AppUser {
  final String displayName;
  final String email;
  final String? photoUrl;
  final bool isGoogleAccount;

  const AppUser({
    required this.displayName,
    required this.email,
    this.photoUrl,
    required this.isGoogleAccount,
  });
}
