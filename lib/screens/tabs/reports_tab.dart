import 'package:flutter/material.dart';
import '../../services/database_service.dart';
import '../../services/report_export_service.dart';
import '../../services/settings_service.dart';
import '../../services/vip_service.dart';
import '../../utils/formatters.dart';
import '../../widgets/invoice_dialog.dart';
import '../vip_upgrade_screen.dart';

enum ReportPeriodType { today, week, month, year, custom }

class ReportsTab extends StatefulWidget {
  final int refreshTick;
  const ReportsTab({super.key, this.refreshTick = 0});

  @override
  State<ReportsTab> createState() => _ReportsTabState();
}

class _ReportsTabState extends State<ReportsTab> {
  ReportPeriodType _period = ReportPeriodType.week;
  DateTime _customStart = DateTime.now().subtract(const Duration(days: 6));
  DateTime _customEnd = DateTime.now();
  ReportSummary? _summary;
  bool _loading = true;
  int _sectionIndex = 0;

  @override
  void initState() {
    super.initState();
    _loadReport();
  }

  @override
  void didUpdateWidget(covariant ReportsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshTick != widget.refreshTick) {
      _loadReport();
    }
  }

  (DateTime, DateTime, String) _resolveRange() {
    final now = DateTime.now();
    final endOfToday = DateTime(now.year, now.month, now.day, 23, 59, 59);
    switch (_period) {
      case ReportPeriodType.today:
        return (DateTime(now.year, now.month, now.day), endOfToday, 'Hôm nay');
      case ReportPeriodType.week:
        final monday = now.subtract(Duration(days: now.weekday - 1));
        return (DateTime(monday.year, monday.month, monday.day), endOfToday, 'Tuần này');
      case ReportPeriodType.month:
        return (DateTime(now.year, now.month, 1), endOfToday, 'Tháng ${now.month}/${now.year}');
      case ReportPeriodType.year:
        return (DateTime(now.year, 1, 1), endOfToday, 'Năm ${now.year}');
      case ReportPeriodType.custom:
        final s = DateTime(_customStart.year, _customStart.month, _customStart.day);
        final e = DateTime(_customEnd.year, _customEnd.month, _customEnd.day, 23, 59, 59);
        return (s, e, 'Tùy chọn');
    }
  }

  Future<void> _loadReport() async {
    setState(() => _loading = true);
    final (start, end, label) = _resolveRange();
    final invoices = await DatabaseService.instance.getInvoicesInRange(start, end);
    final summary = ReportSummary.fromInvoices(
      start: start,
      end: end,
      periodLabel: label,
      invoices: invoices,
    );
    if (!mounted) return;
    setState(() {
      _summary = summary;
      _loading = false;
    });
  }

  Future<void> _pickCustomDateRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2023),
      lastDate: DateTime.now().add(const Duration(days: 1)),
      initialDateRange: DateTimeRange(start: _customStart, end: _customEnd),
    );
    if (picked != null) {
      setState(() {
        _period = ReportPeriodType.custom;
        _customStart = picked.start;
        _customEnd = picked.end;
      });
      await _loadReport();
    }
  }

  Future<void> _handleExport(String type) async {
    if (!VipService.instance.state.value.isVip) {
      await VipUpgradeScreen.show(
        context,
        reason: 'Tính năng xuất và chia sẻ báo cáo (Zalo, Excel CSV, PDF) yêu cầu gói VIP.',
      );
      return;
    }
    final summary = _summary;
    if (summary == null) return;
    final settings = SettingsService.instance.current;
    try {
      if (type == 'text') {
        await ReportExportService.instance.shareTextSummary(summary, settings);
      } else if (type == 'csv') {
        await ReportExportService.instance.shareCsv(summary, settings);
      } else if (type == 'pdf') {
        await ReportExportService.instance.sharePdf(summary, settings);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Lỗi xuất báo cáo: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;

    return Column(
      children: [
        Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _periodChip('Hôm nay', ReportPeriodType.today),
                const SizedBox(width: 6),
                _periodChip('Tuần này', ReportPeriodType.week),
                const SizedBox(width: 6),
                _periodChip('Tháng này', ReportPeriodType.month),
                const SizedBox(width: 6),
                _periodChip('Năm nay', ReportPeriodType.year),
                const SizedBox(width: 6),
                ActionChip(
                  avatar: const Icon(Icons.date_range_rounded, size: 15),
                  label: Text(
                    _period == ReportPeriodType.custom
                        ? '${formatDate(_customStart)} - ${formatDate(_customEnd)}'
                        : 'Tùy chọn',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                  backgroundColor: _period == ReportPeriodType.custom ? const Color(0xFFEEF2FF) : Colors.white,
                  side: const BorderSide(color: Color(0xFFE5E7EB)),
                  onPressed: _pickCustomDateRange,
                ),
              ],
            ),
          ),
        ),
        const Divider(height: 1, color: Color(0xFFE5E7EB)),
        if (_loading || summary == null)
          const Expanded(child: Center(child: CircularProgressIndicator()))
        else
          Expanded(
            child: RefreshIndicator(
              onRefresh: _loadReport,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 90),
                children: [
                  // Gradient Revenue Hero Card
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF4F46E5), Color(0xFF6366F1)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF4F46E5).withAlpha(55),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '${summary.periodLabel} • ${summary.invoices.length} hóa đơn',
                              style: TextStyle(color: Colors.white.withAlpha(230), fontSize: 13, fontWeight: FontWeight.w500),
                            ),
                            PopupMenuButton<String>(
                              onSelected: _handleExport,
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                  value: 'text',
                                  child: ListTile(
                                    dense: true,
                                    leading: Icon(Icons.share_rounded),
                                    title: Text('Chia sẻ tóm tắt (Zalo/Tin nhắn)'),
                                  ),
                                ),
                                PopupMenuItem(
                                  value: 'csv',
                                  child: ListTile(
                                    dense: true,
                                    leading: Icon(Icons.table_chart_rounded),
                                    title: Text('Xuất & Chia sẻ Excel (CSV)'),
                                  ),
                                ),
                                PopupMenuItem(
                                  value: 'pdf',
                                  child: ListTile(
                                    dense: true,
                                    leading: Icon(Icons.picture_as_pdf_rounded),
                                    title: Text('Xuất & Chia sẻ PDF'),
                                  ),
                                ),
                              ],
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  color: Colors.white.withAlpha(45),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.ios_share_rounded, size: 14, color: Colors.white),
                                    SizedBox(width: 4),
                                    Text('Xuất / Chia sẻ', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          formatVnd(summary.totalGrandRevenue),
                          style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: Colors.white),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                          decoration: BoxDecoration(
                            color: Colors.white.withAlpha(34),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Chi phí gốc', style: TextStyle(fontSize: 11, color: Colors.white.withAlpha(210))),
                                  Text(
                                    formatVnd(summary.totalCost),
                                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: Colors.white),
                                  ),
                                ],
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text('Lãi cụ thể', style: TextStyle(fontSize: 11, color: Colors.white.withAlpha(210))),
                                  Text(
                                    formatVnd(summary.totalNetProfit),
                                    style: const TextStyle(
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w900,
                                      color: Color(0xFFBBF7D0),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: Colors.black.withAlpha(38),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: [
                              _miniBox('Phòng', formatVnd(summary.totalRoomRevenue)),
                              _miniBox('Nhân viên', formatVnd(summary.totalStaffRevenue)),
                              _miniBox('Đồ ăn/uống', formatVnd(summary.totalItemsRevenue)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  SegmentedButton<int>(
                    segments: const [
                      ButtonSegment(value: 0, label: Text('Hóa đơn', style: TextStyle(fontSize: 12))),
                      ButtonSegment(value: 1, label: Text('Phòng', style: TextStyle(fontSize: 12))),
                      ButtonSegment(value: 2, label: Text('Nhân viên', style: TextStyle(fontSize: 12))),
                      ButtonSegment(value: 3, label: Text('Đồ dùng', style: TextStyle(fontSize: 12))),
                    ],
                    selected: {_sectionIndex},
                    onSelectionChanged: (s) => setState(() => _sectionIndex = s.first),
                  ),
                  const SizedBox(height: 12),

                  if (_sectionIndex == 0) ..._buildInvoicesList(summary),
                  if (_sectionIndex == 1) ..._buildRoomsReport(summary),
                  if (_sectionIndex == 2) ..._buildStaffReport(summary),
                  if (_sectionIndex == 3) ..._buildItemsReport(summary),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _periodChip(String label, ReportPeriodType type) {
    final selected = _period == type;
    return ChoiceChip(
      label: Text(label, style: TextStyle(fontSize: 12.5, fontWeight: selected ? FontWeight.w700 : FontWeight.w500)),
      selected: selected,
      onSelected: (_) {
        setState(() => _period = type);
        _loadReport();
      },
    );
  }

  Widget _miniBox(String label, String value) {
    return Column(
      children: [
        Text(label, style: TextStyle(fontSize: 11, color: Colors.white.withAlpha(205))),
        const SizedBox(height: 2),
        Text(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.white)),
      ],
    );
  }

  Widget _whiteCard(Widget child) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: child,
    );
  }

  Widget _emptyMsg(String msg) {
    return _whiteCard(Padding(
      padding: const EdgeInsets.all(20),
      child: Center(child: Text(msg, style: const TextStyle(color: Color(0xFF6B7280)))),
    ));
  }

  List<Widget> _buildInvoicesList(ReportSummary summary) {
    if (summary.invoices.isEmpty) return [_emptyMsg('Chưa có hóa đơn nào trong kỳ này.')];
    return summary.invoices.map((inv) {
      final customerLine = [
        if (inv.customerName.trim().isNotEmpty) 'Khách: ${inv.customerName.trim()}',
        if (inv.customerContact.trim().isNotEmpty) inv.customerContact.trim(),
      ].join(' • ');
      return _whiteCard(ListTile(
        leading: const CircleAvatar(
          backgroundColor: Color(0xFFEEF2FF),
          child: Icon(Icons.receipt_long_rounded, color: Color(0xFF4F46E5), size: 20),
        ),
        title: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                inv.roomName,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
              ),
            ),
            Text(
              formatVnd(inv.grandTotal),
              style: TextStyle(fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.primary),
            ),
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${inv.invoiceCode} • ${formatDateTime(inv.startTime)} → ${formatTime(inv.endTime)} (${formatMinutesVi(inv.durationMinutes)})',
              style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
            ),
            if (customerLine.isNotEmpty)
              Text(customerLine, style: const TextStyle(fontSize: 12, color: Color(0xFF374151))),
            Text(
              'Chi phí: ${formatVnd(inv.totalCost)} • Lãi: ${formatVnd(inv.netProfit)}',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: inv.netProfit >= 0 ? const Color(0xFF15803D) : const Color(0xFFDC2626),
              ),
            ),
          ],
        ),
        onTap: () => InvoicePreviewDialog.show(context, inv),
      ));
    }).toList();
  }

  List<Widget> _buildRoomsReport(ReportSummary summary) {
    if (summary.roomRows.isEmpty) return [_emptyMsg('Chưa có dữ liệu phòng trong kỳ này.')];
    return summary.roomRows.map((r) {
      return _whiteCard(ListTile(
        leading: const CircleAvatar(
          backgroundColor: Color(0xFFEEF2FF),
          child: Icon(Icons.meeting_room_rounded, color: Color(0xFF4F46E5), size: 20),
        ),
        title: Text(r.roomName, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(
          '${r.sessionCount} lượt • ${formatMinutesVi(r.totalMinutes)}\n'
          'Thu phòng: ${formatVnd(r.roomRevenue)} • Khấu hao: ${formatVnd(r.roomCost)}\n'
          'Tổng HĐ: ${formatVnd(r.grandRevenue)}',
          style: const TextStyle(fontSize: 12),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            const Text('Lãi HĐ', style: TextStyle(fontSize: 11, color: Color(0xFF6B7280))),
            Text(
              formatVnd(r.netProfit),
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: r.netProfit >= 0 ? const Color(0xFF15803D) : const Color(0xFFDC2626),
              ),
            ),
          ],
        ),
      ));
    }).toList();
  }

  List<Widget> _buildStaffReport(ReportSummary summary) {
    if (summary.staffRows.isEmpty) return [_emptyMsg('Chưa có dữ liệu nhân viên trong kỳ này.')];
    return summary.staffRows.map((s) {
      return _whiteCard(ListTile(
        leading: const CircleAvatar(
          backgroundColor: Color(0xFFFEF3C7),
          child: Icon(Icons.person_rounded, color: Color(0xFFD97706), size: 20),
        ),
        title: Text(s.staffName, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(
          '${s.shiftCount} lượt • ${formatMinutesVi(s.totalMinutes)}\n'
          'Thu: ${formatVnd(s.totalRevenue)} • Thuê: ${formatVnd(s.totalCost)}',
          style: const TextStyle(fontSize: 12),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            const Text('Lãi', style: TextStyle(fontSize: 11, color: Color(0xFF6B7280))),
            Text(
              formatVnd(s.netProfit),
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: s.netProfit >= 0 ? const Color(0xFF15803D) : const Color(0xFFDC2626),
              ),
            ),
          ],
        ),
      ));
    }).toList();
  }

  List<Widget> _buildItemsReport(ReportSummary summary) {
    if (summary.itemRows.isEmpty) return [_emptyMsg('Chưa có đồ ăn / đồ dùng tiêu thụ trong kỳ này.')];
    return summary.itemRows.map((i) {
      return _whiteCard(ListTile(
        leading: const CircleAvatar(
          backgroundColor: Color(0xFFDCFCE7),
          child: Icon(Icons.local_bar_rounded, color: Color(0xFF15803D), size: 20),
        ),
        title: Text(i.itemName, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(
          'Tiêu thụ: ${i.totalQuantity} ${i.unit}\n'
          'Bán: ${formatVnd(i.totalRevenue)} • Gốc: ${formatVnd(i.totalCost)}',
          style: const TextStyle(fontSize: 12),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            const Text('Lãi', style: TextStyle(fontSize: 11, color: Color(0xFF6B7280))),
            Text(
              formatVnd(i.netProfit),
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: i.netProfit >= 0 ? const Color(0xFF15803D) : const Color(0xFFDC2626),
              ),
            ),
          ],
        ),
      ));
    }).toList();
  }
}
