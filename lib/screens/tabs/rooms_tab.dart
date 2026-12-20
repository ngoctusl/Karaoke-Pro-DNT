import 'dart:ui';
import 'package:flutter/material.dart';
import '../../models/models.dart';
import '../../services/database_service.dart';
import '../../services/settings_service.dart';
import '../../utils/formatters.dart';
import '../room_detail_screen.dart';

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
    final freeStaff = staff.where((s) => !busyStaffIds.contains(s.id)).toList();
    final selectedStaffIds = <int>{};
    final selectedItems = <int, int>{}; // itemId -> qty
    final noteCtrl = TextEditingController();

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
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
                          'Mở phòng: ${room.name}',
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'Giá: ${formatVnd(room.hourlyRate)} / ${room.unit}',
                          style: TextStyle(color: Theme.of(ctx).colorScheme.primary),
                        ),
                      ],
                    ),
                    FilledButton.icon(
                      onPressed: () => Navigator.of(ctx).pop(true),
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: const Text('Bắt đầu tính giờ'),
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
                    TextField(
                      controller: noteCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Ghi chú khách đặt phòng (tùy chọn)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Thêm nhân viên ngay (${selectedStaffIds.length} đã chọn)',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                    const SizedBox(height: 6),
                    if (freeStaff.isEmpty)
                      const Text('Không có nhân viên rảnh.', style: TextStyle(fontSize: 13))
                    else
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: freeStaff.map((st) {
                          final selected = selectedStaffIds.contains(st.id);
                          return FilterChip(
                            label: Text('${st.name} (${formatNumber(st.hourlyRate)}/h)'),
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
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                    const SizedBox(height: 6),
                    ...menuItems.map((item) {
                      final qty = selectedItems[item.id] ?? 0;
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text(item.name),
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
        note: noteCtrl.text.trim(),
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

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final settings = SettingsService.instance.current;
    final activeRoomIds = activeSessions.map((e) => e.session.roomId).toSet();
    final emptyRooms = rooms.where((r) => !activeRoomIds.contains(r.id)).toList();

    return RefreshIndicator(
      onRefresh: () async => onRefresh(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 90),
        children: [
          // TOP SECTION: EMPTY ROOMS
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: const BoxDecoration(color: Colors.green, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Text(
                'Phòng trống (${emptyRooms.length})',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (emptyRooms.isEmpty)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest.withAlpha(110),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text('Tất cả các phòng hiện đang hoạt động hoặc chưa khai báo phòng.'),
            )
          else
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 1.75,
              ),
              itemCount: emptyRooms.length,
              itemBuilder: (ctx, i) {
                final room = emptyRooms[i];
                return InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => _showOpenRoomDialog(context, room),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.green.withAlpha(24),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.green.withAlpha(90)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.meeting_room_rounded, color: Colors.green, size: 20),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                room.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                              ),
                            ),
                          ],
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '${formatVnd(room.hourlyRate)}/h',
                              style: TextStyle(
                                fontSize: 12,
                                color: cs.onSurfaceVariant,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.green,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: const Text(
                                'Mở',
                                style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),

          const SizedBox(height: 22),
          // BOTTOM SECTION: ACTIVE ROOMS
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: const BoxDecoration(color: Colors.deepOrange, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Text(
                'Phòng đang hoạt động (${activeSessions.length})',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (activeSessions.isEmpty)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest.withAlpha(110),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text('Chưa có phòng nào đang hoạt động. Bấm vào phòng trống ở trên để mở phòng.'),
            )
          else
            ...activeSessions.map((detail) {
              final elapsed = detail.session.elapsed(now);
              final isOvertime = settings.enableRoomOvertimeAlert &&
                  elapsed.inMinutes >= settings.roomOvertimeMinutes;
              final roomFee = calculateHourlyCharge(
                elapsed,
                detail.session.hourlyRate,
                settings.billingRoundingMode,
              );
              double staffFee = 0;
              for (final st in detail.staffEntries) {
                staffFee += calculateHourlyCharge(
                  st.elapsed(now),
                  st.hourlyRate,
                  settings.billingRoundingMode,
                );
              }
              double itemFee = 0;
              for (final it in detail.itemEntries) {
                itemFee += it.lineTotal;
              }
              final estTotal = roomFee + staffFee + itemFee;

              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(
                    color: isOvertime ? cs.error : Colors.deepOrange.withAlpha(120),
                    width: isOvertime ? 1.8 : 1.0,
                  ),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => RoomDetailScreen(sessionId: detail.session.id!),
                      ),
                    );
                    onRefresh();
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.music_note_rounded,
                                  color: isOvertime ? cs.error : Colors.deepOrange,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  detail.session.roomName,
                                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: isOvertime ? cs.error : Colors.deepOrange,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                formatDurationHms(elapsed),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Vào lúc ${formatTime(detail.session.startTime)} • ${detail.itemEntries.length} món',
                              style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                            ),
                            Text(
                              'Tạm tính: ${formatVnd(estTotal)}',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: cs.primary,
                              ),
                            ),
                          ],
                        ),
                        if (detail.activeStaff.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: detail.activeStaff.map((st) {
                              final stDur = st.elapsed(now);
                              return Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: cs.secondaryContainer,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  '${st.staffName} (${formatDurationHms(stDur)})',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: cs.onSecondaryContainer,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ],
                        if (isOvertime) ...[
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Icon(Icons.warning_amber_rounded, size: 16, color: cs.error),
                              const SizedBox(width: 4),
                              Text(
                                'Cảnh báo: Đã quá ${formatMinutesVi(settings.roomOvertimeMinutes)}!',
                                style: TextStyle(color: cs.error, fontSize: 12, fontWeight: FontWeight.bold),
                              ),
                            ],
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
}
