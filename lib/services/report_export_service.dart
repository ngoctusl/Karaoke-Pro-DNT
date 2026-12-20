import 'dart:convert';
import 'dart:io';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';
import '../models/models.dart';
import '../utils/formatters.dart';
import 'vip_service.dart';

class RoomReportRow {
  final String roomName;
  int sessionCount = 0;
  int totalMinutes = 0;
  double roomRevenue = 0;
  double grandRevenue = 0;

  RoomReportRow(this.roomName);
}

class StaffReportRow {
  final String staffName;
  int shiftCount = 0;
  int totalMinutes = 0;
  double totalRevenue = 0;

  StaffReportRow(this.staffName);
}

class ConsumedItemReportRow {
  final String itemName;
  final String unit;
  int totalQuantity = 0;
  double totalRevenue = 0;

  ConsumedItemReportRow(this.itemName, this.unit);
}

class ReportSummary {
  final DateTime start;
  final DateTime end;
  final String periodLabel;
  final List<InvoiceRecord> invoices;
  final double totalRoomRevenue;
  final double totalStaffRevenue;
  final double totalItemsRevenue;
  final double totalDiscount;
  final double totalSurcharge;
  final double totalGrandRevenue;
  final List<RoomReportRow> roomRows;
  final List<StaffReportRow> staffRows;
  final List<ConsumedItemReportRow> itemRows;

  const ReportSummary({
    required this.start,
    required this.end,
    required this.periodLabel,
    required this.invoices,
    required this.totalRoomRevenue,
    required this.totalStaffRevenue,
    required this.totalItemsRevenue,
    required this.totalDiscount,
    required this.totalSurcharge,
    required this.totalGrandRevenue,
    required this.roomRows,
    required this.staffRows,
    required this.itemRows,
  });

  factory ReportSummary.fromInvoices({
    required DateTime start,
    required DateTime end,
    required String periodLabel,
    required List<InvoiceRecord> invoices,
  }) {
    double roomSum = 0;
    double staffSum = 0;
    double itemSum = 0;
    double discountSum = 0;
    double surchargeSum = 0;
    double grandSum = 0;

    final Map<String, RoomReportRow> roomMap = {};
    final Map<String, StaffReportRow> staffMap = {};
    final Map<String, ConsumedItemReportRow> itemMap = {};

    for (final inv in invoices) {
      roomSum += inv.roomTotal;
      staffSum += inv.staffTotal;
      itemSum += inv.itemsTotal;
      discountSum += inv.discount;
      surchargeSum += inv.surcharge;
      grandSum += inv.grandTotal;

      final r = roomMap.putIfAbsent(inv.roomName, () => RoomReportRow(inv.roomName));
      r.sessionCount += 1;
      r.totalMinutes += inv.durationMinutes;
      r.roomRevenue += inv.roomTotal;
      r.grandRevenue += inv.grandTotal;

      for (final st in inv.staffItems) {
        final sRow = staffMap.putIfAbsent(st.staffName, () => StaffReportRow(st.staffName));
        sRow.shiftCount += 1;
        sRow.totalMinutes += st.durationMinutes;
        sRow.totalRevenue += st.total;
      }

      for (final it in inv.consumedItems) {
        final key = '${it.itemName}__${it.unit}';
        final iRow = itemMap.putIfAbsent(key, () => ConsumedItemReportRow(it.itemName, it.unit));
        iRow.totalQuantity += it.quantity;
        iRow.totalRevenue += it.total;
      }
    }

    final roomList = roomMap.values.toList()..sort((a, b) => b.grandRevenue.compareTo(a.grandRevenue));
    final staffList = staffMap.values.toList()..sort((a, b) => b.totalRevenue.compareTo(a.totalRevenue));
    final itemList = itemMap.values.toList()..sort((a, b) => b.totalRevenue.compareTo(a.totalRevenue));

    return ReportSummary(
      start: start,
      end: end,
      periodLabel: periodLabel,
      invoices: invoices,
      totalRoomRevenue: roomSum,
      totalStaffRevenue: staffSum,
      totalItemsRevenue: itemSum,
      totalDiscount: discountSum,
      totalSurcharge: surchargeSum,
      totalGrandRevenue: grandSum,
      roomRows: roomList,
      staffRows: staffList,
      itemRows: itemList,
    );
  }
}

class ReportExportService {
  static final ReportExportService instance = ReportExportService._();
  ReportExportService._();

  String buildTextSummary(ReportSummary report, AppSettings settings) {
    final buf = StringBuffer();
    buf.writeln('BÁO CÁO HOẠT ĐỘNG - ${settings.shopName}');
    buf.writeln('Kỳ báo cáo: ${report.periodLabel} (${formatDate(report.start)} - ${formatDate(report.end)})');
    buf.writeln('------------------------------------');
    buf.writeln('Tổng số hóa đơn: ${report.invoices.length}');
    buf.writeln('Tiền phòng: ${formatVnd(report.totalRoomRevenue)}');
    buf.writeln('Tiền nhân viên: ${formatVnd(report.totalStaffRevenue)}');
    buf.writeln('Tiền đồ ăn/uống: ${formatVnd(report.totalItemsRevenue)}');
    if (report.totalDiscount > 0) {
      buf.writeln('Giảm giá: -${formatVnd(report.totalDiscount)}');
    }
    if (report.totalSurcharge > 0) {
      buf.writeln('Phụ thu: +${formatVnd(report.totalSurcharge)}');
    }
    buf.writeln('TỔNG DOANH THU: ${formatVnd(report.totalGrandRevenue)}');

    if (report.roomRows.isNotEmpty) {
      buf.writeln('\n[THEO PHÒNG]');
      for (final r in report.roomRows) {
        buf.writeln('- ${r.roomName}: ${r.sessionCount} lượt | ${formatMinutesVi(r.totalMinutes)} | Tiền phòng ${formatVnd(r.roomRevenue)} | Tổng HĐ ${formatVnd(r.grandRevenue)}');
      }
    }

    if (report.staffRows.isNotEmpty) {
      buf.writeln('\n[THEO NHÂN VIÊN]');
      for (final s in report.staffRows) {
        buf.writeln('- ${s.staffName}: ${s.shiftCount} lượt | ${formatMinutesVi(s.totalMinutes)} | ${formatVnd(s.totalRevenue)}');
      }
    }

    if (report.itemRows.isNotEmpty) {
      buf.writeln('\n[ĐỒ ĂN / ĐỒ DÙNG TIÊU THỤ]');
      for (final i in report.itemRows) {
        buf.writeln('- ${i.itemName}: ${i.totalQuantity} ${i.unit} | ${formatVnd(i.totalRevenue)}');
      }
    }

    return buf.toString();
  }

  Future<void> shareTextSummary(ReportSummary report, AppSettings settings) async {
    final text = buildTextSummary(report, settings);
    await Share.share(text, subject: 'Báo cáo ${settings.shopName} (${report.periodLabel})');
  }

  String _csvEsc(String v) {
    final escaped = v.replaceAll('"', '""');
    return '"$escaped"';
  }

  Future<File> exportCsvFile(ReportSummary report, AppSettings settings) async {
    if (!VipService.instance.state.value.isVip) {
      throw Exception('Tính năng xuất báo cáo CSV yêu cầu gói VIP.');
    }
    final buf = StringBuffer();
    buf.writeln('${_csvEsc("BÁO CÁO HOẠT ĐỘNG")},${_csvEsc(settings.shopName)}');
    buf.writeln('${_csvEsc("Kỳ báo cáo")},${_csvEsc("${report.periodLabel} (${formatDate(report.start)} - ${formatDate(report.end)})")}');
    buf.writeln('${_csvEsc("Tổng hóa đơn")},${report.invoices.length}');
    buf.writeln('${_csvEsc("Tiền phòng")},${report.totalRoomRevenue.round()}');
    buf.writeln('${_csvEsc("Tiền nhân viên")},${report.totalStaffRevenue.round()}');
    buf.writeln('${_csvEsc("Tiền đồ ăn/uống")},${report.totalItemsRevenue.round()}');
    buf.writeln('${_csvEsc("TỔNG DOANH THU")},${report.totalGrandRevenue.round()}');
    buf.writeln('');

    buf.writeln(_csvEsc('1. THỐNG KÊ THEO PHÒNG'));
    buf.writeln('Phòng,Số lượt,Tổng phút,Tiền phòng (VNĐ),Tổng hóa đơn (VNĐ)');
    for (final r in report.roomRows) {
      buf.writeln('${_csvEsc(r.roomName)},${r.sessionCount},${r.totalMinutes},${r.roomRevenue.round()},${r.grandRevenue.round()}');
    }
    buf.writeln('');

    buf.writeln(_csvEsc('2. THỐNG KÊ THEO NHÂN VIÊN'));
    buf.writeln('Nhân viên,Số lượt phục vụ,Tổng phút,Doanh thu (VNĐ)');
    for (final s in report.staffRows) {
      buf.writeln('${_csvEsc(s.staffName)},${s.shiftCount},${s.totalMinutes},${s.totalRevenue.round()}');
    }
    buf.writeln('');

    buf.writeln(_csvEsc('3. ĐỒ ĂN / ĐỒ DÙNG TIÊU THỤ'));
    buf.writeln('Tên mặt hàng,Đơn vị tính,Số lượng tiêu thụ,Thành tiền (VNĐ)');
    for (final i in report.itemRows) {
      buf.writeln('${_csvEsc(i.itemName)},${_csvEsc(i.unit)},${i.totalQuantity},${i.totalRevenue.round()}');
    }
    buf.writeln('');

    buf.writeln(_csvEsc('4. DANH SÁCH HÓA ĐƠN'));
    buf.writeln('Mã HĐ,Phòng,Giờ vào,Giờ ra,Số phút,Tiền phòng,Tiền NV,Tiền đồ ăn,Giảm giá,Phụ thu,Tổng cộng,Người lập');
    for (final inv in report.invoices) {
      buf.writeln(
        '${_csvEsc(inv.invoiceCode)},${_csvEsc(inv.roomName)},${_csvEsc(formatDateTime(inv.startTime))},${_csvEsc(formatDateTime(inv.endTime))},'
        '${inv.durationMinutes},${inv.roomTotal.round()},${inv.staffTotal.round()},${inv.itemsTotal.round()},'
        '${inv.discount.round()},${inv.surcharge.round()},${inv.grandTotal.round()},${_csvEsc(inv.createdByEmail)}',
      );
    }

    final dir = await getTemporaryDirectory();
    final stamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
    final file = File('${dir.path}/BaoCao_Karaoke_$stamp.csv');
    // UTF-8 with BOM so Microsoft Excel on Windows/Android opens Vietnamese diacritics cleanly
    final bytes = <int>[0xEF, 0xBB, 0xBF, ...utf8.encode(buf.toString())];
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  Future<File> exportPdfFile(ReportSummary report, AppSettings settings) async {
    if (!VipService.instance.state.value.isVip) {
      throw Exception('Tính năng xuất báo cáo PDF yêu cầu gói VIP.');
    }
    final doc = pw.Document();
    String s(String v) => removeVietnameseDiacritics(v);

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (context) => [
          pw.Text(
            s('BAO CAO HOAT DONG - ${settings.shopName.toUpperCase()}'),
            style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            s('Ky bao cao: ${report.periodLabel} (${formatDate(report.start)} - ${formatDate(report.end)})'),
            style: const pw.TextStyle(fontSize: 10),
          ),
          pw.SizedBox(height: 12),
          pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey400),
              borderRadius: pw.BorderRadius.circular(4),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(s('TONG QUAN DOANH THU'), style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 4),
                pw.Text(s('So hoa don: ${report.invoices.length}')),
                pw.Text(s('Tien phong: ${formatVnd(report.totalRoomRevenue)}')),
                pw.Text(s('Tien nhan vien: ${formatVnd(report.totalStaffRevenue)}')),
                pw.Text(s('Tien do an / do uong: ${formatVnd(report.totalItemsRevenue)}')),
                pw.Text(
                  s('TONG DOANH THU: ${formatVnd(report.totalGrandRevenue)}'),
                  style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 14),
          pw.Text(s('1. BAO CAO THEO PHONG'), style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 4),
          pw.TableHelper.fromTextArray(
            headers: ['Phong', 'So luot', 'Thoi gian', 'Tien phong', 'Tong HD'],
            data: report.roomRows
                .map((r) => [
                      s(r.roomName),
                      '${r.sessionCount}',
                      s(formatMinutesVi(r.totalMinutes)),
                      s(formatVnd(r.roomRevenue)),
                      s(formatVnd(r.grandRevenue)),
                    ])
                .toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9),
            cellStyle: const pw.TextStyle(fontSize: 9),
          ),
          pw.SizedBox(height: 14),
          pw.Text(s('2. BAO CAO THEO NHAN VIEN'), style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 4),
          pw.TableHelper.fromTextArray(
            headers: ['Nhan vien', 'So luot', 'Thoi gian', 'Doanh thu'],
            data: report.staffRows
                .map((r) => [
                      s(r.staffName),
                      '${r.shiftCount}',
                      s(formatMinutesVi(r.totalMinutes)),
                      s(formatVnd(r.totalRevenue)),
                    ])
                .toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9),
            cellStyle: const pw.TextStyle(fontSize: 9),
          ),
          pw.SizedBox(height: 14),
          pw.Text(s('3. DO AN / DO DUNG TIEU THU'), style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 4),
          pw.TableHelper.fromTextArray(
            headers: ['Ten mat hang', 'DVT', 'So luong', 'Thanh tien'],
            data: report.itemRows
                .map((i) => [
                      s(i.itemName),
                      s(i.unit),
                      '${i.totalQuantity}',
                      s(formatVnd(i.totalRevenue)),
                    ])
                .toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9),
            cellStyle: const pw.TextStyle(fontSize: 9),
          ),
        ],
      ),
    );

    final dir = await getTemporaryDirectory();
    final stamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
    final file = File('${dir.path}/BaoCao_Karaoke_$stamp.pdf');
    await file.writeAsBytes(await doc.save(), flush: true);
    return file;
  }

  Future<void> shareCsv(ReportSummary report, AppSettings settings) async {
    final file = await exportCsvFile(report, settings);
    await Share.shareXFiles(
      [XFile(file.path)],
      subject: 'Báo cáo CSV ${settings.shopName}',
      text: 'Báo cáo hoạt động ${report.periodLabel} (${formatDate(report.start)} - ${formatDate(report.end)})',
    );
  }

  Future<void> sharePdf(ReportSummary report, AppSettings settings) async {
    final file = await exportPdfFile(report, settings);
    await Share.shareXFiles(
      [XFile(file.path)],
      subject: 'Báo cáo PDF ${settings.shopName}',
      text: 'Báo cáo hoạt động ${report.periodLabel} (${formatDate(report.start)} - ${formatDate(report.end)})',
    );
  }
}
