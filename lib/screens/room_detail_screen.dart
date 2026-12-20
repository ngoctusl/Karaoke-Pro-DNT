import 'dart:ui';
import 'dart:async';
import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/auth_service.dart';
import '../services/database_service.dart';
import '../services/settings_service.dart';
import '../services/vip_service.dart';
import '../utils/formatters.dart';
import '../widgets/invoice_dialog.dart';

class RoomDetailScreen extends StatefulWidget {
  final int sessionId;

  const RoomDetailScreen({super.key, required this.sessionId});

  @override
  State<RoomDetailScreen> createState() => _RoomDetailScreenState();
}

class _RoomDetailScreenState extends State<RoomDetailScreen> {
  ActiveSessionDetail? _detail;
  List<StaffMember> _allStaff = [];
  List<MenuItemModel> _allItems = [];
  Set<int> _busyStaffIds = {};
  bool _loading = true;
  Timer? _ticker;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _loadData();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _loadData() async {
    final detail = await DatabaseService.instance.getSessionDetailById(widget.sessionId);
    final rawStaff = await DatabaseService.instance.getStaff();
    final allStaff = VipService.instance.state.value.isVip
        ? rawStaff
        : rawStaff.take(kFreeMaxStaff).toList();
    final allItems = await DatabaseService.instance.getMenuItems();
    final activeSessions = await DatabaseService.instance.getActiveSessionDetails();
    final busyIds = <int>{};
    for (final s in activeSessions) {
      for (final st in s.activeStaff) {
        busyIds.add(st.staffId);
      }
    }
    if (!mounted) return;
    setState(() {
      _detail = detail;
      _allStaff = allStaff;
      _allItems = allItems;
      _busyStaffIds = busyIds;
      _loading = false;
    });
  }

  Future<void> _showAddStaffSheet() async {
    final freeStaff = _allStaff.where((s) => !_busyStaffIds.contains(s.id)).toList();
    if (freeStaff.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Hiện không còn nhân viên rảnh.')),
      );
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Gọi thêm nhân viên vào phòng',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
              ),
            ),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: freeStaff.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final st = freeStaff[i];
                  return ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.person_rounded)),
                    title: Text(st.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text('${formatVnd(st.hourlyRate)} / ${st.unit}'),
                    trailing: FilledButton.tonal(
                      onPressed: () async {
                        await DatabaseService.instance.addStaffToSession(widget.sessionId, st);
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        await _loadData();
                      },
                      child: const Text('Thêm'),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmEndStaffShift(SessionStaffEntry entry) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Chốt ca / Bớt nhân viên?'),
        content: Text(
          'Kết thúc giờ phục vụ của ${entry.staffName} tại phòng này ngay bây giờ?\n'
          'Thời gian đã phục vụ (${formatDurationHms(entry.elapsed(_now))}) vẫn được giữ để tính vào hóa đơn phòng.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Xác nhận')),
        ],
      ),
    );
    if (ok == true && entry.id != null) {
      await DatabaseService.instance.endStaffShift(entry.id!);
      await _loadData();
    }
  }

  Future<void> _showAddMenuItemsSheet() async {
    if (_allItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Chưa có đồ ăn/đồ dùng nào. Hãy thêm ở Tab 3 (Danh mục).')),
      );
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.65,
        maxChildSize: 0.9,
        builder: (_, controller) => Column(
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Đặt thêm đồ ăn / đồ uống',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
              ),
            ),
            Expanded(
              child: ListView.separated(
                controller: controller,
                itemCount: _allItems.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final item = _allItems[i];
                  return ListTile(
                    title: Text(item.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text('${formatVnd(item.unitPrice)} / ${item.unit}  •  Tồn: ${item.stockQuantity}'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FilledButton.tonal(
                          onPressed: () async {
                            await DatabaseService.instance.addOrIncrementSessionItem(
                              sessionId: widget.sessionId,
                              item: item,
                              deltaQty: 1,
                            );
                            await _loadData();
                            if (ctx.mounted) {
                              ScaffoldMessenger.of(ctx).showSnackBar(
                                SnackBar(
                                  content: Text('Đã thêm +1 ${item.unit} ${item.name}'),
                                  duration: const Duration(milliseconds: 900),
                                ),
                              );
                            }
                          },
                          child: const Text('+1'),
                        ),
                        const SizedBox(width: 6),
                        OutlinedButton(
                          onPressed: () async {
                            await DatabaseService.instance.addOrIncrementSessionItem(
                              sessionId: widget.sessionId,
                              item: item,
                              deltaQty: 5,
                            );
                            await _loadData();
                            if (ctx.mounted) {
                              ScaffoldMessenger.of(ctx).showSnackBar(
                                SnackBar(
                                  content: Text('Đã thêm +5 ${item.unit} ${item.name}'),
                                  duration: const Duration(milliseconds: 900),
                                ),
                              );
                            }
                          },
                          child: const Text('+5'),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editCustomerInfoDialog() async {
    final detail = _detail;
    if (detail == null) return;
    final nameCtrl = TextEditingController(text: detail.session.customerName);
    final contactCtrl = TextEditingController(text: detail.session.customerContact);
    final noteCtrl = TextEditingController(text: detail.session.note);

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Thông tin khách đặt phòng'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Khách',
                  prefixIcon: Icon(Icons.person_outline_rounded, size: 19),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: contactCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Liên hệ',
                  prefixIcon: Icon(Icons.phone_outlined, size: 19),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(
                  labelText: 'Ghi chú',
                  prefixIcon: Icon(Icons.notes_rounded, size: 19),
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Lưu')),
        ],
      ),
    );
    if (ok == true && detail.session.id != null) {
      await DatabaseService.instance.updateSessionCustomerInfo(
        sessionId: detail.session.id!,
        customerName: nameCtrl.text.trim(),
        customerContact: contactCtrl.text.trim(),
        note: noteCtrl.text.trim(),
      );
      await _loadData();
    }
  }

  Future<void> _showCheckoutDialog() async {
    final detail = _detail;
    if (detail == null) return;
    final settings = SettingsService.instance.current;
    final now = DateTime.now();

    final roomTotal = calculateHourlyCharge(
      detail.session.elapsed(now),
      detail.session.hourlyRate,
      settings.billingRoundingMode,
      unit: detail.session.unit,
    );
    double staffTotal = 0;
    for (final s in detail.staffEntries) {
      staffTotal += calculateHourlyCharge(
        s.elapsed(now),
        s.hourlyRate,
        settings.staffBillingRoundingMode,
        unit: s.unit,
      );
    }
    double itemsTotal = 0;
    for (final it in detail.itemEntries) {
      itemsTotal += it.lineTotal;
    }

    final discountCtrl = TextEditingController(text: '0');
    final surchargeCtrl = TextEditingController(text: '0');
    final customerNameCtrl = TextEditingController(text: detail.session.customerName);
    final customerContactCtrl = TextEditingController(text: detail.session.customerContact);
    final noteCtrl = TextEditingController(text: detail.session.note);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final discount = double.tryParse(discountCtrl.text.replaceAll(',', '').trim()) ?? 0;
          final surcharge = double.tryParse(surchargeCtrl.text.replaceAll(',', '').trim()) ?? 0;
          final grand = (roomTotal + staffTotal + itemsTotal - discount + surcharge).clamp(0, double.infinity);

          return AlertDialog(
            title: Text('Thanh toán ${detail.session.roomName}'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _summaryRow('Thời gian hát', formatDurationVi(detail.session.elapsed(now))),
                  _summaryRow('Tiền phòng', formatVnd(roomTotal)),
                  _summaryRow('Tiền nhân viên (${detail.staffEntries.length} lượt)', formatVnd(staffTotal)),
                  _summaryRow('Tiền đồ ăn / uống', formatVnd(itemsTotal)),
                  const Divider(height: 18),
                  TextField(
                    controller: discountCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Giảm giá (VNĐ)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (_) => setLocal(() {}),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: surchargeCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Phụ thu (VNĐ)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (_) => setLocal(() {}),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: customerNameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Khách',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: customerContactCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Liên hệ',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: noteCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Ghi chú',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Theme.of(ctx).colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('TỔNG THANH TOÁN', style: TextStyle(fontWeight: FontWeight.bold)),
                        Text(
                          formatVnd(grand),
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Theme.of(ctx).colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Hủy')),
              FilledButton.icon(
                onPressed: () => Navigator.of(ctx).pop(true),
                icon: const Icon(Icons.check_circle_rounded),
                label: const Text('Xác nhận thanh toán'),
              ),
            ],
          );
        },
      ),
    );

    if (confirmed != true) return;

    final discount = double.tryParse(discountCtrl.text.replaceAll(',', '').trim()) ?? 0;
    final surcharge = double.tryParse(surchargeCtrl.text.replaceAll(',', '').trim()) ?? 0;
    final invoice = await DatabaseService.instance.checkoutSession(
      detail: detail,
      roundingMode: settings.billingRoundingMode,
      staffRoundingMode: settings.staffBillingRoundingMode,
      createdByEmail: AuthService.instance.currentUser?.email ?? 'local',
      discount: discount,
      surcharge: surcharge,
      customerName: customerNameCtrl.text.trim(),
      customerContact: customerContactCtrl.text.trim(),
      note: noteCtrl.text.trim(),
    );

    if (!mounted) return;
    if (settings.autoPromptPrintAfterCheckout) {
      await InvoicePreviewDialog.show(context, invoice);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Đã thanh toán ${invoice.roomName} • ${formatVnd(invoice.grandTotal)}')),
      );
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  Widget _summaryRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontSize: 13)),
          Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final settings = SettingsService.instance.current;

    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final detail = _detail;
    if (detail == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Chi tiết phòng')),
        body: const Center(child: Text('Không tìm thấy phiên hoạt động của phòng.')),
      );
    }

    final elapsed = detail.session.elapsed(_now);
    final isOvertime = settings.enableRoomOvertimeAlert &&
        elapsed.inMinutes >= settings.roomOvertimeMinutes;
    final roomTotal = calculateHourlyCharge(
      elapsed,
      detail.session.hourlyRate,
      settings.billingRoundingMode,
      unit: detail.session.unit,
    );
    double staffTotal = 0;
    for (final s in detail.staffEntries) {
      staffTotal += calculateHourlyCharge(
        s.elapsed(_now),
        s.hourlyRate,
        settings.staffBillingRoundingMode,
        unit: s.unit,
      );
    }
    double itemsTotal = 0;
    for (final it in detail.itemEntries) {
      itemsTotal += it.lineTotal;
    }
    final estTotal = roomTotal + staffTotal + itemsTotal;

    return Scaffold(
      appBar: AppBar(
        title: Text(detail.session.roomName),
        actions: [
          IconButton(
            tooltip: 'Làm mới',
            onPressed: _loadData,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
        children: [
          if (isOvertime)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: cs.errorContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(Icons.warning_amber_rounded, color: cs.onErrorContainer),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Phòng đã hoạt động vượt mức quy định (${formatMinutesVi(settings.roomOvertimeMinutes)})!',
                      style: TextStyle(color: cs.onErrorContainer, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),

          // Live timer & estimated total card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [cs.primary, cs.tertiary],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Giờ vào: ${formatTime(detail.session.startTime)}',
                      style: TextStyle(color: cs.onPrimary.withAlpha(220), fontSize: 13),
                    ),
                    Text(
                      '${formatVnd(detail.session.hourlyRate)}/${detail.session.unit}',
                      style: TextStyle(color: cs.onPrimary.withAlpha(220), fontSize: 13),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'THỜI GIAN HOẠT ĐỘNG',
                          style: TextStyle(color: cs.onPrimary.withAlpha(200), fontSize: 11),
                        ),
                        Text(
                          formatDurationHms(elapsed),
                          style: TextStyle(
                            color: cs.onPrimary,
                            fontSize: 30,
                            fontWeight: FontWeight.bold,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          'TẠM TÍNH',
                          style: TextStyle(color: cs.onPrimary.withAlpha(200), fontSize: 11),
                        ),
                        Text(
                          formatVnd(estTotal),
                          style: TextStyle(
                            color: cs.onPrimary,
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.black.withAlpha(45),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _miniStat('Phòng', formatVnd(roomTotal), cs.onPrimary),
                      _miniStat('Nhân viên', formatVnd(staffTotal), cs.onPrimary),
                      _miniStat('Đồ ăn/uống', formatVnd(itemsTotal), cs.onPrimary),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: Icon(Icons.person_pin_rounded, size: 20, color: Color(0xFF4F46E5)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: detail.session.hasCustomerInfo
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (detail.session.customerName.trim().isNotEmpty)
                              Text(
                                'Khách: ${detail.session.customerName.trim()}',
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                              ),
                            if (detail.session.customerContact.trim().isNotEmpty)
                              Text(
                                'Liên hệ: ${detail.session.customerContact.trim()}',
                                style: const TextStyle(fontSize: 12.5, color: Color(0xFF374151)),
                              ),
                            if (detail.session.note.trim().isNotEmpty)
                              Text(
                                'Ghi chú: ${detail.session.note.trim()}',
                                style: const TextStyle(fontSize: 12.5, color: Color(0xFF6B7280)),
                              ),
                          ],
                        )
                      : const Padding(
                          padding: EdgeInsets.only(top: 2),
                          child: Text(
                            'Chưa nhập thông tin khách đặt phòng',
                            style: TextStyle(fontSize: 13, color: Color(0xFF6B7280)),
                          ),
                        ),
                ),
                TextButton(
                  onPressed: _editCustomerInfoDialog,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(detail.session.hasCustomerInfo ? 'Sửa' : '+ Nhập'),
                ),
              ],
            ),
          ),

          const SizedBox(height: 18),
          // Staff Section
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Nhân viên phục vụ (${detail.activeStaff.length} đang làm)',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              FilledButton.tonalIcon(
                onPressed: _showAddStaffSheet,
                icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                label: const Text('Gọi thêm'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (detail.staffEntries.isEmpty)
            _emptyBox('Chưa có nhân viên nào trong phòng này.')
          else
            ...detail.staffEntries.map((st) {
              final stElapsed = st.elapsed(_now);
              final stFee = calculateHourlyCharge(
                stElapsed,
                st.hourlyRate,
                settings.staffBillingRoundingMode,
                unit: st.unit,
              );
              final stOvertime = st.isWorking &&
                  settings.enableStaffOvertimeAlert &&
                  stElapsed.inMinutes >= settings.staffOvertimeMinutes;

              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: stOvertime
                        ? cs.errorContainer
                        : (st.isWorking ? Colors.orange.withAlpha(40) : cs.surfaceContainerHighest),
                    child: Icon(
                      st.isWorking ? Icons.record_voice_over_rounded : Icons.check_rounded,
                      color: stOvertime
                          ? cs.error
                          : (st.isWorking ? Colors.deepOrange : cs.onSurfaceVariant),
                    ),
                  ),
                  title: Row(
                    children: [
                      Expanded(
                        child: Text(st.staffName, style: const TextStyle(fontWeight: FontWeight.w600)),
                      ),
                      Text(formatVnd(stFee), style: const TextStyle(fontWeight: FontWeight.bold)),
                    ],
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        st.isWorking
                            ? 'Đang phục vụ • ${formatDurationHms(stElapsed)} (từ ${formatTime(st.startTime)})'
                            : 'Đã chốt ca • ${formatTime(st.startTime)} - ${formatTime(st.endTime!)} (${formatDurationVi(stElapsed)})',
                        style: TextStyle(
                          color: stOvertime ? cs.error : null,
                          fontWeight: stOvertime ? FontWeight.w600 : FontWeight.normal,
                        ),
                      ),
                      if (stOvertime)
                        Text(
                          'Quá giờ quy định (${formatMinutesVi(settings.staffOvertimeMinutes)})',
                          style: TextStyle(color: cs.error, fontSize: 12),
                        ),
                    ],
                  ),
                  trailing: st.isWorking
                      ? OutlinedButton(
                          onPressed: () => _confirmEndStaffShift(st),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: cs.error,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                          ),
                          child: const Text('Bớt / Chốt'),
                        )
                      : null,
                ),
              );
            }),

          const SizedBox(height: 18),
          // Food & Drinks Section
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Đồ ăn / Đồ uống (${detail.itemEntries.length} món)',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              FilledButton.tonalIcon(
                onPressed: _showAddMenuItemsSheet,
                icon: const Icon(Icons.add_shopping_cart_rounded, size: 18),
                label: const Text('Đặt thêm'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (detail.itemEntries.isEmpty)
            _emptyBox('Chưa gọi đồ ăn / đồ uống.')
          else
            ...detail.itemEntries.map((item) => Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    title: Text(item.itemName, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text('${formatVnd(item.unitPrice)} / ${item.unit}  •  Thành tiền: ${formatVnd(item.lineTotal)}'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.remove_circle_outline_rounded),
                          onPressed: () async {
                            if (item.id != null) {
                              await DatabaseService.instance.updateSessionItemQuantityByEntryId(item.id!, -1);
                              await _loadData();
                            }
                          },
                        ),
                        Text(
                          '${item.quantity}',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                        IconButton(
                          icon: const Icon(Icons.add_circle_outline_rounded),
                          onPressed: () async {
                            if (item.id != null) {
                              await DatabaseService.instance.updateSessionItemQuantityByEntryId(item.id!, 1);
                              await _loadData();
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                )),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: SizedBox(
            height: 52,
            child: FilledButton.icon(
              onPressed: _showCheckoutDialog,
              icon: const Icon(Icons.payments_rounded),
              label: Text(
                'THANH TOÁN (${formatVnd(estTotal)})',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _miniStat(String label, String value, Color color) {
    return Column(
      children: [
        Text(label, style: TextStyle(color: color.withAlpha(200), fontSize: 11)),
        const SizedBox(height: 2),
        Text(value, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 13)),
      ],
    );
  }

  Widget _emptyBox(String msg) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest.withAlpha(110),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        msg,
        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    );
  }
}
