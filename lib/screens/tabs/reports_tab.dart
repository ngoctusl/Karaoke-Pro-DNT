import 'package:flutter/material.dart';
import '../../services/database_service.dart';
import '../../services/report_export_service.dart';
import '../../services/settings_service.dart';
import '../../utils/formatters.dart';
import '../../widgets/invoice_dialog.dart';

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
  int _sectionIndex = 0; // 0: Hóa đơn, 1: Phòng, 2: Nhân viên, 3: Đồ tiêu thụ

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
    final cs = Theme.of(context).colorScheme;
    final summary = _summary;

    return Column(
      children: [
        // Period Filter Bar
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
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
                avatar: const Icon(Icons.date_range_rounded, size: 16),
                label: Text(
                  _period == ReportPeriodType.custom
                      ? '${formatDate(_customStart)} - ${formatDate(_customEnd)}'
                      : 'Tùy chọn ngày',
                ),
                backgroundColor: _period == ReportPeriodType.custom ? cs.primaryContainer : null,
                onPressed: _pickCustomDateRange,
              ),
            ],
          ),
        ),

        if (_loading || summary == null)
          const Expanded(child: Center(child: CircularProgressIndicator()))
        else
          Expanded(
            child: RefreshIndicator(
              onRefresh: _loadReport,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 90),
                children: [
                  // Revenue Summary Card
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: cs.primaryContainer.withAlpha(160),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '${summary.periodLabel} (${summary.invoices.length} hóa đơn)',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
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
                                  color: cs.primary,
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.ios_share_rounded, size: 15, color: cs.onPrimary),
                                    const SizedBox(width: 4),
                                    Text(
                                      'Xuất / Chia sẻ',
                                      style: TextStyle(color: cs.onPrimary, fontSize: 12, fontWeight: FontWeight.bold),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          formatVnd(summary.totalGrandRevenue),
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.bold,
                            color: cs.primary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _miniBox('Phòng', formatVnd(summary.totalRoomRevenue)),
                            _miniBox('Nhân viên', formatVnd(summary.totalStaffRevenue)),
                            _miniBox('Đồ ăn/uống', formatVnd(summary.totalItemsRevenue)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Sub-view Segmented Selector
                  SegmentedButton<int>(
                    segments: const [
                      ButtonSegment(value: 0, label: Text('Hóa đơn')),
                      ButtonSegment(value: 1, label: Text('Phòng')),
                      ButtonSegment(value: 2, label: Text('Nhân viên')),
                      ButtonSegment(value: 3, label: Text('Đồ dùng')),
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
    return ChoiceChip(
      label: Text(label),
      selected: _period == type,
      onSelected: (_) {
        setState(() => _period = type);
        _loadReport();
      },
    );
  }

  Widget _miniBox(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 11)),
        Text(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
      ],
    );
  }

  List<Widget> _buildInvoicesList(ReportSummary summary) {
    if (summary.invoices.isEmpty) {
      return [const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Chưa có hóa đơn nào trong kỳ này.')))];
    }
    return summary.invoices.map((inv) {
      return Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: ListTile(
          leading: const CircleAvatar(child: Icon(Icons.receipt_long_rounded)),
          title: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(inv.roomName, style: const TextStyle(fontWeight: FontWeight.bold)),
              Text(
                formatVnd(inv.grandTotal),
                style: TextStyle(fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.primary),
              ),
            ],
          ),
          subtitle: Text(
            '${inv.invoiceCode} • ${formatDateTime(inv.startTime)} → ${formatTime(inv.endTime)} (${formatMinutesVi(inv.durationMinutes)})',
            style: const TextStyle(fontSize: 12),
          ),
          onTap: () => InvoicePreviewDialog.show(context, inv),
        ),
      );
    }).toList();
  }

  List<Widget> _buildRoomsReport(ReportSummary summary) {
    if (summary.roomRows.isEmpty) {
      return [const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Chưa có dữ liệu phòng trong kỳ này.')))];
    }
    return summary.roomRows.map((r) {
      return Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: ListTile(
          leading: const CircleAvatar(child: Icon(Icons.meeting_room_rounded)),
          title: Text(r.roomName, style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text('${r.sessionCount} lượt hát • Tổng thời gian: ${formatMinutesVi(r.totalMinutes)}\nTiền giờ phòng: ${formatVnd(r.roomRevenue)}'),
          trailing: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              const Text('Tổng HĐ', style: TextStyle(fontSize: 11)),
              Text(
                formatVnd(r.grandRevenue),
                style: TextStyle(fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.primary),
              ),
            ],
          ),
        ),
      );
    }).toList();
  }

  List<Widget> _buildStaffReport(ReportSummary summary) {
    if (summary.staffRows.isEmpty) {
      return [const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Chưa có dữ liệu nhân viên trong kỳ này.')))];
    }
    return summary.staffRows.map((s) {
      return Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: ListTile(
          leading: const CircleAvatar(child: Icon(Icons.person_rounded)),
          title: Text(s.staffName, style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text('${s.shiftCount} lượt phục vụ • Tổng thời gian: ${formatMinutesVi(s.totalMinutes)}'),
          trailing: Text(
            formatVnd(s.totalRevenue),
            style: TextStyle(fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.primary),
          ),
        ),
      );
    }).toList();
  }

  List<Widget> _buildItemsReport(ReportSummary summary) {
    if (summary.itemRows.isEmpty) {
      return [const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Chưa có đồ ăn / đồ dùng tiêu thụ trong kỳ này.')))];
    }
    return summary.itemRows.map((i) {
      return Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: ListTile(
          leading: const CircleAvatar(child: Icon(Icons.local_bar_rounded)),
          title: Text(i.itemName, style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text('Đã tiêu thụ: ${i.totalQuantity} ${i.unit}'),
          trailing: Text(
            formatVnd(i.totalRevenue),
            style: TextStyle(fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.primary),
          ),
        ),
      );
    }).toList();
  }
}
