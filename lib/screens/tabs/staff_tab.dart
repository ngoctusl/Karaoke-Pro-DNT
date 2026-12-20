import 'dart:ui';
import 'package:flutter/material.dart';
import '../../models/models.dart';
import '../../services/database_service.dart';
import '../../services/settings_service.dart';
import '../../utils/formatters.dart';
import '../room_detail_screen.dart';

class _ActiveStaffItem {
  final SessionStaffEntry entry;
  final RoomSession session;

  const _ActiveStaffItem({required this.entry, required this.session});
}

class StaffTab extends StatelessWidget {
  final List<StaffMember> staff;
  final List<ActiveSessionDetail> activeSessions;
  final DateTime now;
  final VoidCallback onRefresh;

  const StaffTab({
    super.key,
    required this.staff,
    required this.activeSessions,
    required this.now,
    required this.onRefresh,
  });

  Future<void> _assignFreeStaffToRoom(BuildContext context, StaffMember member) async {
    if (activeSessions.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Hiện chưa có phòng nào đang hoạt động để gán nhân viên.')),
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
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Điều động ${member.name} vào phòng',
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
              ),
            ),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: activeSessions.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final s = activeSessions[i];
                  return ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.meeting_room_rounded)),
                    title: Text(s.session.roomName, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text('Đang hát: ${formatDurationHms(s.session.elapsed(now))}'),
                    trailing: FilledButton.tonal(
                      onPressed: () async {
                        await DatabaseService.instance.addStaffToSession(s.session.id!, member);
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        onRefresh();
                      },
                      child: const Text('Vào phòng'),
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

  Future<void> _showActiveStaffDetail(BuildContext context, _ActiveStaffItem item) async {
    final settings = SettingsService.instance.current;
    final elapsed = item.entry.elapsed(now);
    final estFee = calculateHourlyCharge(
      elapsed,
      item.entry.hourlyRate,
      settings.billingRoundingMode,
    );

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.entry.staffName,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text('Đang phục vụ tại: ${item.session.roomName}'),
              Text('Bắt đầu lúc: ${formatDateTime(item.entry.startTime)}'),
              Text('Thời gian hoạt động: ${formatDurationHms(elapsed)}'),
              Text('Đơn giá: ${formatVnd(item.entry.hourlyRate)} / giờ'),
              Text(
                'Tạm tính: ${formatVnd(estFee)}',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: Theme.of(ctx).colorScheme.primary,
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        Navigator.of(ctx).pop();
                        if (item.entry.id != null) {
                          await DatabaseService.instance.endStaffShift(item.entry.id!);
                          onRefresh();
                        }
                      },
                      icon: const Icon(Icons.stop_circle_outlined),
                      label: const Text('Chốt ca rời phòng'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () async {
                        Navigator.of(ctx).pop();
                        await Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => RoomDetailScreen(sessionId: item.session.id!),
                          ),
                        );
                        onRefresh();
                      },
                      icon: const Icon(Icons.meeting_room_rounded),
                      label: const Text('Xem phòng'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final settings = SettingsService.instance.current;

    final List<_ActiveStaffItem> workingList = [];
    final Set<int> busyIds = {};
    for (final s in activeSessions) {
      for (final st in s.activeStaff) {
        busyIds.add(st.staffId);
        workingList.add(_ActiveStaffItem(entry: st, session: s.session));
      }
    }
    final freeStaff = staff.where((m) => !busyIds.contains(m.id)).toList();

    return RefreshIndicator(
      onRefresh: () async => onRefresh(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 90),
        children: [
          // TOP SECTION: FREE STAFF
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: const BoxDecoration(color: Colors.green, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Text(
                'Nhân viên đang rảnh (${freeStaff.length})',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (freeStaff.isEmpty)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest.withAlpha(110),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text('Không có nhân viên rảnh.'),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: freeStaff.map((m) {
                return InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _assignFreeStaffToRoom(context, m),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: Colors.green.withAlpha(24),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.green.withAlpha(90)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.person_rounded, size: 18, color: Colors.green),
                            const SizedBox(width: 4),
                            Text(m.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${formatVnd(m.hourlyRate)}/${m.unit}',
                          style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),

          const SizedBox(height: 22),
          // BOTTOM SECTION: WORKING STAFF
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: const BoxDecoration(color: Colors.deepOrange, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Text(
                'Nhân viên đang hoạt động (${workingList.length})',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (workingList.isEmpty)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest.withAlpha(110),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text('Chưa có nhân viên nào đang phục vụ trong phòng.'),
            )
          else
            ...workingList.map((item) {
              final elapsed = item.entry.elapsed(now);
              final isOvertime = settings.enableStaffOvertimeAlert &&
                  elapsed.inMinutes >= settings.staffOvertimeMinutes;
              final fee = calculateHourlyCharge(
                elapsed,
                item.entry.hourlyRate,
                settings.billingRoundingMode,
              );

              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(
                    color: isOvertime ? cs.error : Colors.deepOrange.withAlpha(120),
                    width: isOvertime ? 1.8 : 1.0,
                  ),
                ),
                child: ListTile(
                  onTap: () => _showActiveStaffDetail(context, item),
                  leading: CircleAvatar(
                    backgroundColor: isOvertime ? cs.errorContainer : Colors.deepOrange.withAlpha(35),
                    child: Icon(
                      Icons.record_voice_over_rounded,
                      color: isOvertime ? cs.error : Colors.deepOrange,
                    ),
                  ),
                  title: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(item.entry.staffName, style: const TextStyle(fontWeight: FontWeight.bold)),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: isOvertime ? cs.error : Colors.deepOrange,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Text(
                          formatDurationHms(elapsed),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 4),
                      Text(
                        'Phòng: ${item.session.roomName}  •  Tạm tính: ${formatVnd(fee)}',
                        style: const TextStyle(fontWeight: FontWeight.w500),
                      ),
                      if (isOvertime)
                        Text(
                          'Cảnh báo: Đã làm vượt ${formatMinutesVi(settings.staffOvertimeMinutes)}!',
                          style: TextStyle(color: cs.error, fontSize: 12, fontWeight: FontWeight.bold),
                        ),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}
