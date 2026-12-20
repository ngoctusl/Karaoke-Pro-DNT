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

  /// Plain-text preview / shareable bill (keeps Vietnamese accents for screen & Zalo sharing)
  String buildReceiptPlainText(InvoiceRecord inv, AppSettings settings, {bool asciiOnly = false}) {
    final cols = _colsForPaper(settings.paperWidthMm);
    final sep = '-' * cols;
    final dblSep = '=' * cols;
    final buf = StringBuffer();

    String s(String v) => _sanitize(v, asciiOnly);

    buf.writeln(s(settings.shopName.toUpperCase()));
    if (settings.shopAddress.trim().isNotEmpty) {
      buf.writeln(s(settings.shopAddress));
    }
    if (settings.shopPhone.trim().isNotEmpty) {
      buf.writeln(s('ĐT: ${settings.shopPhone}'));
    }
    buf.writeln(dblSep);
    buf.writeln(s(settings.receiptHeader.toUpperCase()));
    buf.writeln(s('Mã HĐ: ${inv.invoiceCode}'));
    buf.writeln(s('Phòng: ${inv.roomName}'));
    buf.writeln(s('Giờ vào: ${formatDateTime(inv.startTime)}'));
    buf.writeln(s('Giờ ra : ${formatDateTime(inv.endTime)}'));
    buf.writeln(s('Thời lượng: ${formatMinutesVi(inv.durationMinutes)}'));
    buf.writeln(sep);

    // 1. Room charge
    buf.writeln(s('1. TIỀN PHÒNG'));
    buf.writeln(_padTwoCols(
      s('${inv.roomName} (${formatMinutesVi(inv.durationMinutes)})'),
      s(formatVnd(inv.roomTotal)),
      cols,
    ));

    // 2. Staff charges
    if (inv.staffItems.isNotEmpty) {
      buf.writeln(sep);
      buf.writeln(s('2. PHỤC VỤ / NHÂN VIÊN'));
      if (settings.showStaffDetailOnReceipt) {
        for (final st in inv.staffItems) {
          buf.writeln(s(st.staffName));
          buf.writeln(_padTwoCols(
            s('  ${formatTime(st.startTime)}-${formatTime(st.endTime)} (${formatMinutesVi(st.durationMinutes)})'),
            s(formatVnd(st.total)),
            cols,
          ));
        }
      } else {
        buf.writeln(_padTwoCols(
          s('Phí phục vụ (${inv.staffItems.length} lượt)'),
          s(formatVnd(inv.staffTotal)),
          cols,
        ));
      }
    }

    // 3. Food & drinks
    if (inv.consumedItems.isNotEmpty) {
      buf.writeln(sep);
      buf.writeln(s('3. ĐỒ ĂN / ĐỒ UỐNG'));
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
    buf.writeln(_padTwoCols(s('Tiền phòng:'), s(formatVnd(inv.roomTotal)), cols));
    if (inv.staffTotal > 0) {
      buf.writeln(_padTwoCols(s('Tiền nhân viên:'), s(formatVnd(inv.staffTotal)), cols));
    }
    if (inv.itemsTotal > 0) {
      buf.writeln(_padTwoCols(s('Tiền đồ ăn/uống:'), s(formatVnd(inv.itemsTotal)), cols));
    }
    if (inv.discount > 0) {
      buf.writeln(_padTwoCols(s('Giảm giá:'), s('-${formatVnd(inv.discount)}'), cols));
    }
    if (inv.surcharge > 0) {
      buf.writeln(_padTwoCols(s('Phụ thu:'), s('+${formatVnd(inv.surcharge)}'), cols));
    }
    buf.writeln(sep);
    buf.writeln(_padTwoCols(s('TỔNG CỘNG:'), s(formatVnd(inv.grandTotal)), cols));
    buf.writeln(dblSep);
    if (inv.note.trim().isNotEmpty) {
      buf.writeln(s('Ghi chú: ${inv.note}'));
    }
    if (settings.receiptFooter.trim().isNotEmpty) {
      buf.writeln(s(settings.receiptFooter));
    }
    return buf.toString();
  }

  /// Generates ESC/POS raw command bytes for 58mm/80mm thermal printers.
  Uint8List buildEscPosInvoiceBytes(InvoiceRecord inv, AppSettings settings) {
    final cols = _colsForPaper(settings.paperWidthMm);
    final sep = '-' * cols;
    final dblSep = '=' * cols;
    final out = BytesBuilder();

    void raw(List<int> b) => out.add(b);
    void line(String text) {
      final clean = _sanitize(text, settings.printAsciiOnly);
      out.add(utf8.encode('$clean\n'));
    }

    // Initialize printer
    raw([0x1B, 0x40]);
    // Align center + bold + double height/width for shop name
    raw([0x1B, 0x61, 0x01]);
    raw([0x1B, 0x45, 0x01]);
    raw([0x1D, 0x21, 0x11]);
    line(settings.shopName.toUpperCase());
    raw([0x1D, 0x21, 0x00]);
    raw([0x1B, 0x45, 0x00]);

    if (settings.shopAddress.trim().isNotEmpty) {
      line(settings.shopAddress);
    }
    if (settings.shopPhone.trim().isNotEmpty) {
      line('DT: ${settings.shopPhone}');
    }
    line(dblSep);

    raw([0x1B, 0x45, 0x01]);
    line(settings.receiptHeader.toUpperCase());
    raw([0x1B, 0x45, 0x00]);

    // Align left for body
    raw([0x1B, 0x61, 0x00]);
    line('Ma HD : ${inv.invoiceCode}');
    line('Phong : ${inv.roomName}');
    line('Vao   : ${formatDateTime(inv.startTime)}');
    line('Ra    : ${formatDateTime(inv.endTime)}');
    line('Gio   : ${formatMinutesVi(inv.durationMinutes)}');
    line(sep);

    raw([0x1B, 0x45, 0x01]);
    line('1. TIEN PHONG');
    raw([0x1B, 0x45, 0x00]);
    line(_padTwoCols(
      _sanitize('${inv.roomName} (${formatMinutesVi(inv.durationMinutes)})', settings.printAsciiOnly),
      _sanitize(formatVnd(inv.roomTotal), settings.printAsciiOnly),
      cols,
    ));

    if (inv.staffItems.isNotEmpty) {
      line(sep);
      raw([0x1B, 0x45, 0x01]);
      line('2. NHAN VIEN PHUC VU');
      raw([0x1B, 0x45, 0x00]);
      if (settings.showStaffDetailOnReceipt) {
        for (final st in inv.staffItems) {
          line(st.staffName);
          line(_padTwoCols(
            _sanitize(' ${formatTime(st.startTime)}-${formatTime(st.endTime)} (${formatMinutesVi(st.durationMinutes)})', settings.printAsciiOnly),
            _sanitize(formatVnd(st.total), settings.printAsciiOnly),
            cols,
          ));
        }
      } else {
        line(_padTwoCols(
          _sanitize('Phuc vu (${inv.staffItems.length} luot)', settings.printAsciiOnly),
          _sanitize(formatVnd(inv.staffTotal), settings.printAsciiOnly),
          cols,
        ));
      }
    }

    if (inv.consumedItems.isNotEmpty) {
      line(sep);
      raw([0x1B, 0x45, 0x01]);
      line('3. DO AN / DO UONG');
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
    line(_padTwoCols('Tien phong:', _sanitize(formatVnd(inv.roomTotal), settings.printAsciiOnly), cols));
    if (inv.staffTotal > 0) {
      line(_padTwoCols('Tien nhan vien:', _sanitize(formatVnd(inv.staffTotal), settings.printAsciiOnly), cols));
    }
    if (inv.itemsTotal > 0) {
      line(_padTwoCols('Tien do an/uong:', _sanitize(formatVnd(inv.itemsTotal), settings.printAsciiOnly), cols));
    }
    if (inv.discount > 0) {
      line(_padTwoCols('Giam gia:', _sanitize('-${formatVnd(inv.discount)}', settings.printAsciiOnly), cols));
    }
    if (inv.surcharge > 0) {
      line(_padTwoCols('Phu thu:', _sanitize('+${formatVnd(inv.surcharge)}', settings.printAsciiOnly), cols));
    }
    line(sep);

    // Bold + Double height total
    raw([0x1B, 0x45, 0x01]);
    raw([0x1D, 0x21, 0x01]);
    line(_padTwoCols('TONG CONG:', _sanitize(formatVnd(inv.grandTotal), settings.printAsciiOnly), cols));
    raw([0x1D, 0x21, 0x00]);
    raw([0x1B, 0x45, 0x00]);
    line(dblSep);

    if (inv.note.trim().isNotEmpty) {
      line('Ghi chu: ${inv.note}');
    }

    raw([0x1B, 0x61, 0x01]);
    if (settings.receiptFooter.trim().isNotEmpty) {
      line(settings.receiptFooter);
    }
    line('');
    line('');
    line('');
    // Partial cut
    raw([0x1D, 0x56, 0x42, 0x00]);

    return out.toBytes();
  }

  Uint8List buildTestPrintBytes(AppSettings settings) {
    final now = DateTime.now();
    final sample = InvoiceRecord(
      invoiceCode: 'TEST-${now.hour}${now.minute}',
      sessionId: 0,
      roomId: 1,
      roomName: 'Phòng VIP 1 (In thử)',
      roomHourlyRate: 250000,
      startTime: now.subtract(const Duration(hours: 1, minutes: 30)),
      endTime: now,
      durationMinutes: 90,
      roomTotal: 375000,
      staffTotal: 200000,
      itemsTotal: 180000,
      grandTotal: 755000,
      staffItems: [
        InvoiceStaffSnapshot(
          staffId: 1,
          staffName: 'Lan Anh',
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
      createdByEmail: 'test@karaoke-dnt.vn',
      createdAt: now,
      note: 'Kiểm tra kết nối máy in nhiệt',
    );
    return buildEscPosInvoiceBytes(sample, settings);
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
    await printBytes(bytes, settings);
  }

  Future<void> printTest(AppSettings settings) async {
    final bytes = buildTestPrintBytes(settings);
    await printBytes(bytes, settings);
  }
}
