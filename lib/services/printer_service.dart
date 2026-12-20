import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import '../models/models.dart';
import '../utils/formatters.dart';
import 'native_bridge.dart';
import 'vip_service.dart';

class PrinterService {
  static final PrinterService instance = PrinterService._();
  PrinterService._();

  int _colsForPaper(int widthMm) => widthMm >= 80 ? 48 : 32;

  String _sanitize(String text, bool asciiOnly) {
    return asciiOnly ? removeVietnameseDiacritics(text) : text;
  }

  (String, String) _dividers(AppSettings settings, int cols) {
    switch (settings.receiptDividerStyle) {
      case 'star':
        return ('.' * cols, '*' * cols);
      case 'underscore':
        return ('_' * cols, '=' * cols);
      default:
        return ('-' * cols, '=' * cols);
    }
  }

  String _padTwoCols(String left, String right, int width) {
    final l = left.trim();
    final r = right.trim();
    final spaces = width - l.length - r.length;
    if (spaces >= 1) {
      return '$l${' ' * spaces}$r';
    }
    final maxLeft = (width - r.length - 1).clamp(4, width);
    final truncatedLeft = l.length > maxLeft ? l.substring(0, maxLeft) : l;
    final pad = (width - truncatedLeft.length - r.length).clamp(1, width);
    return '$truncatedLeft${' ' * pad}$r';
  }

  String _effectiveStaffMode(AppSettings settings) {
    switch (settings.receiptStaffDisplayMode) {
      case 'detail':
      case 'masked_detail':
      case 'summary':
      case 'merge_room':
      case 'merge_surcharge':
        return settings.receiptStaffDisplayMode;
      default:
        return settings.showStaffDetailOnReceipt ? 'detail' : 'summary';
    }
  }

  String _staffCustomLabel(AppSettings settings) {
    final label = settings.receiptStaffCustomLabel.trim();
    return label.isEmpty ? 'Phí dịch vụ' : label;
  }

  String _centerText(String text, int width) {
    final t = text.trim();
    if (t.length >= width) return t;
    final leftPad = ((width - t.length) / 2).floor();
    return '${' ' * leftPad}$t';
  }

  /// Plain-text preview / shareable bill (keeps Vietnamese accents for screen & Zalo sharing)
  String buildReceiptPlainText(InvoiceRecord inv, AppSettings settings, {bool asciiOnly = false}) {
    final cols = _colsForPaper(settings.paperWidthMm);
    final (sep, dblSep) = _dividers(settings, cols);
    final buf = StringBuffer();

    String s(String v) => _sanitize(v, asciiOnly);

    buf.writeln(_centerText(s(settings.shopName.toUpperCase()), cols));
    if (settings.receiptSubtitle.trim().isNotEmpty) {
      buf.writeln(_centerText(s(settings.receiptSubtitle), cols));
    }
    if (settings.receiptShowAddressPhone) {
      if (settings.shopAddress.trim().isNotEmpty) {
        buf.writeln(_centerText(s(settings.shopAddress), cols));
      }
      if (settings.shopPhone.trim().isNotEmpty) {
        buf.writeln(_centerText(s('ĐT: ${settings.shopPhone}'), cols));
      }
    }
    buf.writeln(dblSep);
    buf.writeln(_centerText(s(settings.receiptHeader.toUpperCase()), cols));
    if (settings.receiptShowInvoiceCode) {
      buf.writeln(s('Mã HĐ: ${inv.invoiceCode}'));
    }
    buf.writeln(s('Phòng: ${inv.roomName}'));
    if (inv.customerName.trim().isNotEmpty) {
      buf.writeln(s('Khách: ${inv.customerName.trim()}'));
    }
    if (inv.customerContact.trim().isNotEmpty) {
      buf.writeln(s('Liên hệ: ${inv.customerContact.trim()}'));
    }
    if (settings.receiptShowCheckInOut) {
      buf.writeln(s('Giờ vào: ${formatDateTime(inv.startTime)}'));
      buf.writeln(s('Giờ ra : ${formatDateTime(inv.endTime)}'));
    }
    buf.writeln(s('Thời lượng: ${formatMinutesVi(inv.durationMinutes)}'));
    buf.writeln(sep);

    final staffMode = _effectiveStaffMode(settings);
    final staffLabel = _staffCustomLabel(settings);
    final showStaffSection = inv.staffItems.isNotEmpty &&
        (staffMode == 'detail' || staffMode == 'masked_detail' || staffMode == 'summary');
    final displayRoomTotal = staffMode == 'merge_room' ? (inv.roomTotal + inv.staffTotal) : inv.roomTotal;
    final displaySurcharge = staffMode == 'merge_surcharge' ? (inv.surcharge + inv.staffTotal) : inv.surcharge;

    // 1. Room charge
    buf.writeln(s('1. TIỀN PHÒNG'));
    buf.writeln(_padTwoCols(
      s('${inv.roomName} (${formatMinutesVi(inv.durationMinutes)})'),
      s(formatVnd(displayRoomTotal)),
      cols,
    ));

    // 2. Staff / Service charges (respecting discreet display mode)
    if (showStaffSection) {
      buf.writeln(sep);
      if (staffMode == 'detail') {
        buf.writeln(s('2. PHỤC VỤ / NHÂN VIÊN'));
        for (final st in inv.staffItems) {
          buf.writeln(s(st.staffName));
          buf.writeln(_padTwoCols(
            s('  ${formatTime(st.startTime)}-${formatTime(st.endTime)} (${formatMinutesVi(st.durationMinutes)})'),
            s(formatVnd(st.total)),
            cols,
          ));
        }
      } else if (staffMode == 'masked_detail') {
        buf.writeln(s('2. ${staffLabel.toUpperCase()}'));
        final multi = inv.staffItems.length > 1;
        for (int i = 0; i < inv.staffItems.length; i++) {
          final st = inv.staffItems[i];
          buf.writeln(s(multi ? '$staffLabel ${i + 1}' : staffLabel));
          buf.writeln(_padTwoCols(
            s('  ${formatTime(st.startTime)}-${formatTime(st.endTime)} (${formatMinutesVi(st.durationMinutes)})'),
            s(formatVnd(st.total)),
            cols,
          ));
        }
      } else {
        buf.writeln(s('2. ${staffLabel.toUpperCase()}'));
        buf.writeln(_padTwoCols(
          s(staffLabel),
          s(formatVnd(inv.staffTotal)),
          cols,
        ));
      }
    }

    // 3. Food & drinks (auto-numbered 2 or 3)
    if (inv.consumedItems.isNotEmpty) {
      final foodNum = showStaffSection ? 3 : 2;
      buf.writeln(sep);
      buf.writeln(s('$foodNum. ĐỒ ĂN / ĐỒ UỐNG'));
      for (final it in inv.consumedItems) {
        buf.writeln(s(it.itemName));
        buf.writeln(_padTwoCols(
          s('  ${it.quantity} ${it.unit} x ${formatNumber(it.unitPrice)}'),
          s(formatVnd(it.total)),
          cols,
        ));
      }
    }

    buf.writeln(dblSep);
    if (settings.receiptShowSubtotalBreakdown) {
      buf.writeln(_padTwoCols(s('Tiền phòng:'), s(formatVnd(displayRoomTotal)), cols));
      if (inv.staffTotal > 0 && showStaffSection) {
        final subLabel = staffMode == 'detail' ? 'Tiền nhân viên:' : '$staffLabel:';
        buf.writeln(_padTwoCols(s(subLabel), s(formatVnd(inv.staffTotal)), cols));
      }
      if (inv.itemsTotal > 0) {
        buf.writeln(_padTwoCols(s('Tiền đồ ăn/uống:'), s(formatVnd(inv.itemsTotal)), cols));
      }
    }
    if (inv.discount > 0) {
      buf.writeln(_padTwoCols(s('Giảm giá:'), s('-${formatVnd(inv.discount)}'), cols));
    }
    if (displaySurcharge > 0) {
      final surLabel = (staffMode == 'merge_surcharge' && inv.surcharge <= 0) ? '$staffLabel:' : 'Phụ thu:';
      final surVal = (staffMode == 'merge_surcharge' && inv.surcharge <= 0)
          ? formatVnd(displaySurcharge)
          : '+${formatVnd(displaySurcharge)}';
      buf.writeln(_padTwoCols(s(surLabel), s(surVal), cols));
    }
    if (settings.receiptShowSubtotalBreakdown || inv.discount > 0 || displaySurcharge > 0) {
      buf.writeln(sep);
    }
    buf.writeln(_padTwoCols(s('TỔNG CỘNG:'), s(formatVnd(inv.grandTotal)), cols));
    buf.writeln(dblSep);
    if (inv.note.trim().isNotEmpty) {
      buf.writeln(s('Ghi chú: ${inv.note}'));
    }
    if (settings.receiptShowExtraInfo) {
      if (settings.receiptWifiInfo.trim().isNotEmpty) {
        buf.writeln(_centerText(s(settings.receiptWifiInfo), cols));
      }
      if (settings.receiptBankInfo.trim().isNotEmpty) {
        buf.writeln(_centerText(s(settings.receiptBankInfo), cols));
      }
    }
    if (settings.receiptShowSignatureLine) {
      buf.writeln('');
      buf.writeln(_padTwoCols(s('Khách hàng'), s('Thu ngân'), cols));
      buf.writeln('');
    }
    if (settings.receiptFooter.trim().isNotEmpty) {
      buf.writeln(_centerText(s(settings.receiptFooter), cols));
    }
    return buf.toString();
  }

  /// Generates ESC/POS raw command bytes for 58mm/80mm thermal printers.
  Uint8List buildEscPosInvoiceBytes(InvoiceRecord inv, AppSettings settings) {
    final cols = _colsForPaper(settings.paperWidthMm);
    final (sep, dblSep) = _dividers(settings, cols);
    final out = BytesBuilder();

    void raw(List<int> b) => out.add(b);
    void line(String text) {
      final clean = _sanitize(text, settings.printAsciiOnly);
      out.add(utf8.encode('$clean\n'));
    }

    // Initialize printer
    raw([0x1B, 0x40]);
    // Align center + bold + optional double size for shop name
    raw([0x1B, 0x61, 0x01]);
    raw([0x1B, 0x45, 0x01]);
    raw([0x1D, 0x21, settings.receiptShopNameLarge ? 0x11 : 0x01]);
    line(settings.shopName.toUpperCase());
    raw([0x1D, 0x21, 0x00]);
    raw([0x1B, 0x45, 0x00]);

    if (settings.receiptSubtitle.trim().isNotEmpty) {
      line(settings.receiptSubtitle);
    }
    if (settings.receiptShowAddressPhone) {
      if (settings.shopAddress.trim().isNotEmpty) {
        line(settings.shopAddress);
      }
      if (settings.shopPhone.trim().isNotEmpty) {
        line('DT: ${settings.shopPhone}');
      }
    }
    line(dblSep);

    raw([0x1B, 0x45, 0x01]);
    line(settings.receiptHeader.toUpperCase());
    raw([0x1B, 0x45, 0x00]);

    // Align left for body
    raw([0x1B, 0x61, 0x00]);
    if (settings.receiptShowInvoiceCode) {
      line('Ma HD : ${inv.invoiceCode}');
    }
    line('Phong : ${inv.roomName}');
    if (inv.customerName.trim().isNotEmpty) {
      line('Khach : ${inv.customerName.trim()}');
    }
    if (inv.customerContact.trim().isNotEmpty) {
      line('Lien he: ${inv.customerContact.trim()}');
    }
    if (settings.receiptShowCheckInOut) {
      line('Vao   : ${formatDateTime(inv.startTime)}');
      line('Ra    : ${formatDateTime(inv.endTime)}');
    }
    line('Gio   : ${formatMinutesVi(inv.durationMinutes)}');
    line(sep);

    final staffMode = _effectiveStaffMode(settings);
    final staffLabel = _staffCustomLabel(settings);
    final showStaffSection = inv.staffItems.isNotEmpty &&
        (staffMode == 'detail' || staffMode == 'masked_detail' || staffMode == 'summary');
    final displayRoomTotal = staffMode == 'merge_room' ? (inv.roomTotal + inv.staffTotal) : inv.roomTotal;
    final displaySurcharge = staffMode == 'merge_surcharge' ? (inv.surcharge + inv.staffTotal) : inv.surcharge;

    raw([0x1B, 0x45, 0x01]);
    line('1. TIEN PHONG');
    raw([0x1B, 0x45, 0x00]);
    line(_padTwoCols(
      _sanitize('${inv.roomName} (${formatMinutesVi(inv.durationMinutes)})', settings.printAsciiOnly),
      _sanitize(formatVnd(displayRoomTotal), settings.printAsciiOnly),
      cols,
    ));

    if (showStaffSection) {
      line(sep);
      raw([0x1B, 0x45, 0x01]);
      if (staffMode == 'detail') {
        line('2. NHAN VIEN PHUC VU');
      } else {
        line('2. ${staffLabel.toUpperCase()}');
      }
      raw([0x1B, 0x45, 0x00]);
      if (staffMode == 'detail') {
        for (final st in inv.staffItems) {
          line(st.staffName);
          line(_padTwoCols(
            _sanitize(' ${formatTime(st.startTime)}-${formatTime(st.endTime)} (${formatMinutesVi(st.durationMinutes)})', settings.printAsciiOnly),
            _sanitize(formatVnd(st.total), settings.printAsciiOnly),
            cols,
          ));
        }
      } else if (staffMode == 'masked_detail') {
        final multi = inv.staffItems.length > 1;
        for (int i = 0; i < inv.staffItems.length; i++) {
          final st = inv.staffItems[i];
          line(multi ? '$staffLabel ${i + 1}' : staffLabel);
          line(_padTwoCols(
            _sanitize(' ${formatTime(st.startTime)}-${formatTime(st.endTime)} (${formatMinutesVi(st.durationMinutes)})', settings.printAsciiOnly),
            _sanitize(formatVnd(st.total), settings.printAsciiOnly),
            cols,
          ));
        }
      } else {
        line(_padTwoCols(
          _sanitize(staffLabel, settings.printAsciiOnly),
          _sanitize(formatVnd(inv.staffTotal), settings.printAsciiOnly),
          cols,
        ));
      }
    }

    if (inv.consumedItems.isNotEmpty) {
      final foodNum = showStaffSection ? 3 : 2;
      line(sep);
      raw([0x1B, 0x45, 0x01]);
      line('$foodNum. DO AN / DO UONG');
      raw([0x1B, 0x45, 0x00]);
      for (final it in inv.consumedItems) {
        line(it.itemName);
        line(_padTwoCols(
          _sanitize(' ${it.quantity} ${it.unit} x ${formatNumber(it.unitPrice)}', settings.printAsciiOnly),
          _sanitize(formatVnd(it.total), settings.printAsciiOnly),
          cols,
        ));
      }
    }

    line(dblSep);
    if (settings.receiptShowSubtotalBreakdown) {
      line(_padTwoCols('Tien phong:', _sanitize(formatVnd(displayRoomTotal), settings.printAsciiOnly), cols));
      if (inv.staffTotal > 0 && showStaffSection) {
        final subLabel = staffMode == 'detail' ? 'Tien nhan vien:' : '${_sanitize(staffLabel, settings.printAsciiOnly)}:';
        line(_padTwoCols(subLabel, _sanitize(formatVnd(inv.staffTotal), settings.printAsciiOnly), cols));
      }
      if (inv.itemsTotal > 0) {
        line(_padTwoCols('Tien do an/uong:', _sanitize(formatVnd(inv.itemsTotal), settings.printAsciiOnly), cols));
      }
    }
    if (inv.discount > 0) {
      line(_padTwoCols('Giam gia:', _sanitize('-${formatVnd(inv.discount)}', settings.printAsciiOnly), cols));
    }
    if (displaySurcharge > 0) {
      final surLabel = (staffMode == 'merge_surcharge' && inv.surcharge <= 0)
          ? '${_sanitize(staffLabel, settings.printAsciiOnly)}:'
          : 'Phu thu:';
      final surVal = (staffMode == 'merge_surcharge' && inv.surcharge <= 0)
          ? _sanitize(formatVnd(displaySurcharge), settings.printAsciiOnly)
          : _sanitize('+${formatVnd(displaySurcharge)}', settings.printAsciiOnly);
      line(_padTwoCols(surLabel, surVal, cols));
    }
    if (settings.receiptShowSubtotalBreakdown || inv.discount > 0 || displaySurcharge > 0) {
      line(sep);
    }

    // Bold + optional Double height total
    raw([0x1B, 0x45, 0x01]);
    if (settings.receiptTotalLarge) {
      raw([0x1D, 0x21, 0x01]);
    }
    line(_padTwoCols('TONG CONG:', _sanitize(formatVnd(inv.grandTotal), settings.printAsciiOnly), cols));
    raw([0x1D, 0x21, 0x00]);
    raw([0x1B, 0x45, 0x00]);
    line(dblSep);

    if (inv.note.trim().isNotEmpty) {
      line('Ghi chu: ${inv.note}');
    }

    raw([0x1B, 0x61, 0x01]);
    if (settings.receiptShowExtraInfo) {
      if (settings.receiptWifiInfo.trim().isNotEmpty) {
        line(settings.receiptWifiInfo);
      }
      if (settings.receiptBankInfo.trim().isNotEmpty) {
        line(settings.receiptBankInfo);
      }
    }
    if (settings.receiptShowSignatureLine) {
      raw([0x1B, 0x61, 0x00]);
      line('');
      line(_padTwoCols('Khach hang', 'Thu ngan', cols));
      line('');
      line('');
      raw([0x1B, 0x61, 0x01]);
    }
    if (settings.receiptFooter.trim().isNotEmpty) {
      line(settings.receiptFooter);
    }
    final feeds = settings.receiptFeedLines.clamp(1, 8);
    for (int i = 0; i < feeds; i++) {
      line('');
    }
    if (settings.receiptAutoCut) {
      raw([0x1D, 0x56, 0x42, 0x00]);
    }

    return out.toBytes();
  }

  InvoiceRecord buildSampleInvoice() {
    final now = DateTime.now();
    return InvoiceRecord(
      invoiceCode: 'HD-${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}',
      sessionId: 0,
      roomId: 1,
      roomName: 'Phòng 1',
      roomHourlyRate: 200000,
      startTime: now.subtract(const Duration(hours: 1, minutes: 30)),
      endTime: now,
      durationMinutes: 90,
      roomTotal: 300000,
      staffTotal: 200000,
      itemsTotal: 180000,
      grandTotal: 680000,
      staffItems: [
        InvoiceStaffSnapshot(
          staffId: 1,
          staffName: 'Nhân viên 1',
          hourlyRate: 200000,
          startTime: now.subtract(const Duration(hours: 1)),
          endTime: now,
          durationMinutes: 60,
          total: 200000,
        ),
      ],
      consumedItems: const [
        InvoiceItemSnapshot(
          itemId: 1,
          itemName: 'Bia Tiger',
          unit: 'lon',
          unitPrice: 30000,
          quantity: 6,
          total: 180000,
        ),
      ],
      createdByEmail: 'preview@karaoke-dnt.vn',
      createdAt: now,
      note: 'Mẫu xem trước hóa đơn',
    );
  }

  Uint8List buildTestPrintBytes(AppSettings settings) {
    return buildEscPosInvoiceBytes(buildSampleInvoice(), settings);
  }

  Future<void> printBytes(Uint8List bytes, AppSettings settings) async {
    if (settings.printerType == 'lan') {
      final ip = settings.printerLanIp.trim();
      if (ip.isEmpty) {
        throw Exception('Chưa nhập địa chỉ IP máy in mạng LAN trong Cài đặt.');
      }
      final socket = await Socket.connect(
        ip,
        settings.printerLanPort,
        timeout: const Duration(seconds: 6),
      );
      try {
        socket.add(bytes);
        await socket.flush();
        await Future<void>.delayed(const Duration(milliseconds: 250));
      } finally {
        await socket.close();
      }
    } else {
      final addr = settings.printerBluetoothAddress.trim();
      if (addr.isEmpty) {
        throw Exception('Chưa chọn máy in Bluetooth trong Cài đặt.');
      }
      await NativeBridge.printBluetoothBytes(addr, bytes);
    }
  }

  Future<void> printInvoice(InvoiceRecord invoice, AppSettings settings) async {
    if (!VipService.instance.state.value.isVip) {
      throw Exception('Tính năng in hóa đơn máy in nhiệt yêu cầu gói VIP.');
    }
    final bytes = buildEscPosInvoiceBytes(invoice, settings);
    final copies = settings.receiptCopies.clamp(1, 3);
    for (int c = 0; c < copies; c++) {
      await printBytes(bytes, settings);
      if (c + 1 < copies) {
        await Future<void>.delayed(const Duration(milliseconds: 450));
      }
    }
  }

  Future<void> printTest(AppSettings settings) async {
    final bytes = buildTestPrintBytes(settings);
    await printBytes(bytes, settings);
  }

  /// Scans the current Wi-Fi / LAN /24 subnet for ESC/POS thermal printers listening on [port] (default 9100).
  Future<List<String>> scanLanPrinters({
    int port = 9100,
    void Function(double progress)? onProgress,
    void Function(String ip)? onFound,
  }) async {
    final subnets = <String>{};
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (ip.startsWith('192.168.') || ip.startsWith('10.') || ip.startsWith('172.')) {
            final parts = ip.split('.');
            if (parts.length == 4) {
              subnets.add('${parts[0]}.${parts[1]}.${parts[2]}');
            }
          }
        }
      }
    } catch (_) {}

    if (subnets.isEmpty) {
      throw Exception('Không tìm thấy mạng Wi-Fi / LAN nội bộ. Vui lòng bật Wi-Fi và kết nối cùng mạng với máy in.');
    }

    final targets = <String>[];
    for (final sub in subnets.take(2)) {
      for (int i = 1; i <= 254; i++) {
        targets.add('$sub.$i');
      }
    }

    final found = <String>[];
    const batchSize = 32;
    int scanned = 0;

    for (int start = 0; start < targets.length; start += batchSize) {
      final end = (start + batchSize) > targets.length ? targets.length : (start + batchSize);
      final batch = targets.sublist(start, end);
      await Future.wait(batch.map((ip) async {
        Socket? s;
        try {
          s = await Socket.connect(ip, port, timeout: const Duration(milliseconds: 350));
          found.add(ip);
          onFound?.call(ip);
        } catch (_) {
          // Host unreachable or port closed
        } finally {
          try {
            s?.destroy();
          } catch (_) {}
        }
      }));
      scanned = end;
      onProgress?.call(scanned / targets.length);
    }

    found.sort((a, b) {
      final ap = a.split('.').map((e) => int.tryParse(e) ?? 0).toList();
      final bp = b.split('.').map((e) => int.tryParse(e) ?? 0).toList();
      for (int i = 0; i < 4 && i < ap.length && i < bp.length; i++) {
        if (ap[i] != bp[i]) return ap[i].compareTo(bp[i]);
      }
      return a.compareTo(b);
    });
    return found;
  }
}
