import 'dart:ui';
import 'package:flutter/material.dart';
import '../../models/models.dart';
import '../../services/database_service.dart';
import '../../services/settings_service.dart';
import '../../services/vip_service.dart';
import '../../utils/formatters.dart';
import '../../widgets/start_time_picker_card.dart';
import '../room_detail_screen.dart';
import '../vip_upgrade_screen.dart';

class RoomsTab extends StatelessWidget {
  final List<KaraokeRoom> rooms;
  final List<StaffMember> staff;
  final List<MenuItemModel> menuItems;
  final List<ActiveSessionDetail> activeSessions;
  final DateTime now;
  final VoidCallback onRefresh;

  const RoomsTab({
    super.key,
    required this.rooms,
    required this.staff,
    required this.menuItems,
    required this.activeSessions,
    required this.now,
    required this.onRefresh,
  });

  Future<void> _showOpenRoomDialog(BuildContext context, KaraokeRoom room) async {
    final busyStaffIds = <int>{};
    for (final s in activeSessions) {
      for (final st in s.activeStaff) {
        busyStaffIds.add(st.staffId);
      }
    }
    final isVip = VipService.instance.state.value.isVip;
    final allowedStaff = isVip ? staff : staff.take(kFreeMaxStaff).toList();
    final freeStaff = allowedStaff.where((s) => !busyStaffIds.contains(s.id)).toList();
    final selectedStaffIds = <int>{};
    final selectedItems = <int, int>{};
    final customerNameCtrl = TextEditingController();
    final customerContactCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    final allowEditTime = SettingsService.instance.current.allowEditSessionTime;
    DateTime? customStartTime;

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.78,
          maxChildSize: 0.92,
          builder: (_, scrollCtrl) => Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Mở ${room.name}',
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        Text(
                          '${formatVnd(room.hourlyRate)} / ${room.unit}',
                          style: TextStyle(color: Theme.of(ctx).colorScheme.primary, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                    FilledButton.icon(
                      onPressed: () => Navigator.of(ctx).pop(true),
                      icon: const Icon(Icons.play_arrow_rounded, size: 18),
                      label: const Text('Bắt đầu'),
                    ),
                  ],
                ),
              ),
              const Divider(),
              Expanded(
                child: ListView(
                  controller: scrollCtrl,
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  children: [
                    if (allowEditTime) ...[
                      StartTimePickerCard(
                        label: 'Giờ vào phòng',
                        selectedTime: customStartTime,
                        subtitleHint: 'Áp dụng cho giờ mở phòng và nhân viên đi kèm (nếu chọn)',
                        onChanged: (dt) => setLocal(() => customStartTime = dt),
                      ),
                      const SizedBox(height: 14),
                    ],
                    const Text(
                      'Thông tin khách đặt phòng (tùy chọn)',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: customerNameCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Khách',
                              hintText: 'Tên khách',
                              prefixIcon: Icon(Icons.person_outline_rounded, size: 19),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: customerContactCtrl,
                            keyboardType: TextInputType.phone,
                            decoration: const InputDecoration(
                              labelText: 'Liên hệ',
                              hintText: 'SĐT / Zalo',
                              prefixIcon: Icon(Icons.phone_outlined, size: 19),
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: noteCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Ghi chú',
                        hintText: 'Yêu cầu thêm của khách...',
                        prefixIcon: Icon(Icons.notes_rounded, size: 19),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Thêm nhân viên ngay (${selectedStaffIds.length} đã chọn)',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5),
                    ),
                    const SizedBox(height: 8),
                    if (freeStaff.isEmpty)
                      const Text('Không có nhân viên rảnh.', style: TextStyle(fontSize: 13, color: Color(0xFF6B7280)))
                    else
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: freeStaff.map((st) {
                          final selected = selectedStaffIds.contains(st.id);
                          return FilterChip(
                            label: Text('${st.name} (${formatNumber(st.hourlyRate)}/${st.unit})'),
                            selected: selected,
                            onSelected: (v) {
                              setLocal(() {
                                if (v) {
                                  selectedStaffIds.add(st.id!);
                                } else {
                                  selectedStaffIds.remove(st.id!);
                                }
                              });
                            },
                          );
                        }).toList(),
                      ),
                    const SizedBox(height: 18),
                    const Text(
                      'Đặt sẵn đồ ăn / đồ uống (tùy chọn)',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5),
                    ),
                    const SizedBox(height: 6),
                    ...menuItems.map((item) {
                      final qty = selectedItems[item.id] ?? 0;
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text(item.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text('${formatVnd(item.unitPrice)}/${item.unit} • Tồn: ${item.stockQuantity}'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.remove_circle_outline),
                              onPressed: qty > 0
                                  ? () => setLocal(() => selectedItems[item.id!] = qty - 1)
                                  : null,
                            ),
                            Text('$qty', style: const TextStyle(fontWeight: FontWeight.bold)),
                            IconButton(
                              icon: const Icon(Icons.add_circle_outline),
                              onPressed: () => setLocal(() => selectedItems[item.id!] = qty + 1),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (ok == true) {
      final chosenStaff = freeStaff.where((s) => selectedStaffIds.contains(s.id)).toList();
      final chosenItems = <MenuItemModel, int>{};
      for (final item in menuItems) {
        final q = selectedItems[item.id] ?? 0;
        if (q > 0) chosenItems[item] = q;
      }
      final sessionId = await DatabaseService.instance.openRoomSession(
        room: room,
        initialStaff: chosenStaff,
        initialItems: chosenItems,
        customerName: customerNameCtrl.text.trim(),
        customerContact: customerContactCtrl.text.trim(),
        note: noteCtrl.text.trim(),
        startTime: customStartTime,
      );
      onRefresh();
      if (context.mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => RoomDetailScreen(sessionId: sessionId)),
        );
        onRefresh();
      }
    }
  }

  double _calcSessionEstimate(
    ActiveSessionDetail detail,
    String roomRoundingMode,
    String staffRoundingMode,
    int priceRoundingStep,
  ) {
    final roomFee = calculateHourlyCharge(
      detail.session.elapsed(now),
      detail.session.hourlyRate,
      roomRoundingMode,
      unit: detail.session.unit,
      roundingStep: priceRoundingStep,
    );
    double staffFee = 0;
    for (final st in detail.staffEntries) {
      staffFee += calculateHourlyCharge(
        st.elapsed(now),
        st.hourlyRate,
        staffRoundingMode,
        unit: st.unit,
        roundingStep: priceRoundingStep,
      );
    }
    double itemFee = 0;
    for (final it in detail.itemEntries) {
      itemFee += it.lineTotal;
    }
    return roomFee + staffFee + itemFee;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final settings = SettingsService.instance.current;
    final vip = VipService.instance.state.value;
    final isVip = vip.isVip;
    final wasExpiredVip = !isVip && vip.expiresAt != null;
    final allowedRooms = isVip ? rooms : rooms.take(kFreeMaxRooms).toList();
    final hiddenRoomCount = rooms.length - allowedRooms.length;
    final activeRoomIds = activeSessions.map((e) => e.session.roomId).toSet();
    final emptyRooms = allowedRooms.where((r) => !activeRoomIds.contains(r.id)).toList();

    double totalActiveEstimate = 0;
    for (final d in activeSessions) {
      totalActiveEstimate += _calcSessionEstimate(d, settings.billingRoundingMode, settings.staffBillingRoundingMode, settings.effectivePriceRoundingStep);
    }

    return RefreshIndicator(
      onRefresh: () async => onRefresh(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 90),
        children: [
          // Compact KPI Strip
          Row(
            children: [
              _kpiTile('Phòng trống', '${emptyRooms.length}', const Color(0xFF10B981)),
              const SizedBox(width: 8),
              _kpiTile('Đang hát', '${activeSessions.length}', const Color(0xFFEA580C)),
              const SizedBox(width: 8),
              _kpiTile('Tạm tính', formatVnd(totalActiveEstimate), cs.primary, flex: 2),
            ],
          ),
          const SizedBox(height: 16),

          if (!isVip)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.workspace_premium_rounded, size: 17, color: Color(0xFFD97706)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      wasExpiredVip && hiddenRoomCount > 0
                          ? 'Gói VIP đã hết hạn (đang tạm ẩn $hiddenRoomCount phòng). Gia hạn VIP để mở lại.'
                          : 'Mở VIP để mở khóa nhiều chức năng khác.',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF92400E)),
                    ),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () => VipUpgradeScreen.show(context),
                    child: const Text('Mở VIP', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                  ),
                ],
              ),
            ),

          // TOP: EMPTY ROOMS
          _sectionHeader('Phòng trống', emptyRooms.length, const Color(0xFF10B981)),
          const SizedBox(height: 8),
          if (emptyRooms.isEmpty)
            _emptyNotice('Tất cả các phòng hiện đang hoạt động hoặc chưa khai báo phòng.')
          else
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 1.95,
              ),
              itemCount: emptyRooms.length,
              itemBuilder: (ctx, i) {
                final room = emptyRooms[i];
                return Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => _showOpenRoomDialog(context, room),
                    child: Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFD1FAE5)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: const BoxDecoration(
                                  color: Color(0xFF10B981),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  room.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                                ),
                              ),
                            ],
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '${formatNumber(room.hourlyRate)}đ/${room.unit}',
                                style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280), fontWeight: FontWeight.w500),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF10B981),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: const Text(
                                  '+ Mở',
                                  style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),

          const SizedBox(height: 20),
          // BOTTOM: ACTIVE ROOMS
          _sectionHeader('Phòng đang hoạt động', activeSessions.length, const Color(0xFFEA580C)),
          const SizedBox(height: 8),
          if (activeSessions.isEmpty)
            _emptyNotice('Chưa có phòng nào đang hoạt động. Bấm vào phòng trống ở trên để mở phòng.')
          else
            ...activeSessions.map((detail) {
              final elapsed = detail.session.elapsed(now);
              final isOvertime = settings.enableRoomOvertimeAlert &&
                  elapsed.inMinutes >= settings.roomOvertimeMinutes;
              final estTotal = _calcSessionEstimate(detail, settings.billingRoundingMode, settings.staffBillingRoundingMode, settings.effectivePriceRoundingStep);
              final accentColor = isOvertime ? const Color(0xFFDC2626) : const Color(0xFFEA580C);

              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(
                    color: isOvertime ? const Color(0xFFFCA5A5) : const Color(0xFFE5E7EB),
                    width: isOvertime ? 1.5 : 1.0,
                  ),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(15),
                  onTap: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => RoomDetailScreen(sessionId: detail.session.id!),
                      ),
                    );
                    onRefresh();
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(13),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  Container(
                                    width: 4,
                                    height: 20,
                                    decoration: BoxDecoration(
                                      color: accentColor,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      detail.session.roomName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: accentColor,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                formatDurationHms(elapsed),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12.5,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (detail.session.hasCustomerInfo) ...[
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              const Icon(Icons.person_outline_rounded, size: 14, color: Color(0xFF4F46E5)),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  [
                                    if (detail.session.customerName.trim().isNotEmpty) detail.session.customerName.trim(),
                                    if (detail.session.customerContact.trim().isNotEmpty) detail.session.customerContact.trim(),
                                    if (detail.session.note.trim().isNotEmpty) detail.session.note.trim(),
                                  ].join(' • '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12, color: Color(0xFF374151), fontWeight: FontWeight.w500),
                                ),
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Vào ${formatTime(detail.session.startTime)}  •  ${detail.itemEntries.length} món',
                              style: const TextStyle(fontSize: 12.5, color: Color(0xFF6B7280)),
                            ),
                            Text(
                              formatVnd(estTotal),
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: cs.primary),
                            ),
                          ],
                        ),
                        if (detail.activeStaff.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 5,
                            children: detail.activeStaff.map((st) {
                              return Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEEF2FF),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  '${st.staffName} • ${formatDurationHms(st.elapsed(now))}',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: Color(0xFF3730A3),
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: [FontFeature.tabularFigures()],
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ],
                        if (isOvertime) ...[
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF2F2),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.warning_amber_rounded, size: 15, color: Color(0xFFDC2626)),
                                const SizedBox(width: 4),
                                Text(
                                  'Quá ${formatMinutesVi(settings.roomOvertimeMinutes)}',
                                  style: const TextStyle(color: Color(0xFFDC2626), fontSize: 12, fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _kpiTile(String label, String value, Color accent, {int flex = 1}) {
    return Expanded(
      flex: flex,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE5E7EB)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 11, color: Color(0xFF6B7280))),
            const SizedBox(height: 2),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: accent),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionHeader(String title, int count, Color dotColor) {
    return Row(
      children: [
        Container(width: 9, height: 9, decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle)),
        const SizedBox(width: 7),
        Text(
          '$title ($count)',
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Color(0xFF111827)),
        ),
      ],
    );
  }

  Widget _emptyNotice(String text) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Text(text, style: const TextStyle(fontSize: 13, color: Color(0xFF6B7280))),
    );
  }
}
