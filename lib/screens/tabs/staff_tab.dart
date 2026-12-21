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

    final allowEditTime = SettingsService.instance.current.allowEditSessionTime;
    DateTime? customStartTime;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.78,
            ),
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
                if (allowEditTime)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: StartTimePickerCard(
                      label: 'Giờ vào phòng',
                      selectedTime: customStartTime,
                      onChanged: (dt) => setLocal(() => customStartTime = dt),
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
                            await DatabaseService.instance.addStaffToSession(
                              s.session.id!,
                              member,
                              startTime: customStartTime,
                            );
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
      settings.staffBillingRoundingMode,
      unit: item.entry.unit,
      roundingStep: settings.effectivePriceRoundingStep,
    );

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(item.entry.staffName, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              _infoRow('Phòng đang phục vụ', item.session.roomName),
              _infoRow('Bắt đầu lúc', formatDateTime(item.entry.startTime)),
              _infoRow('Thời gian làm', formatDurationHms(elapsed)),
              _infoRow('Đơn giá', '${formatVnd(item.entry.hourlyRate)} / ${item.entry.unit}'),
              const Divider(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Tạm tính', style: TextStyle(fontWeight: FontWeight.w600)),
                  Text(
                    formatVnd(estFee),
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17, color: Theme.of(ctx).colorScheme.primary),
                  ),
                ],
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
                      icon: const Icon(Icons.stop_circle_outlined, size: 18),
                      label: const Text('Chốt ca'),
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
                      icon: const Icon(Icons.meeting_room_rounded, size: 18),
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

  Widget _infoRow(String label, String val) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: Color(0xFF6B7280), fontSize: 13.5)),
          Text(val, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.instance.current;

    final List<_ActiveStaffItem> workingList = [];
    final Set<int> busyIds = {};
    for (final s in activeSessions) {
      for (final st in s.activeStaff) {
        busyIds.add(st.staffId);
        workingList.add(_ActiveStaffItem(entry: st, session: s.session));
      }
    }
    final vip = VipService.instance.state.value;
    final isVip = vip.isVip;
    final wasExpiredVip = !isVip && vip.expiresAt != null;
    final allowedStaff = isVip ? staff : staff.take(kFreeMaxStaff).toList();
    final hiddenStaffCount = staff.length - allowedStaff.length;
    final freeStaff = allowedStaff.where((m) => !busyIds.contains(m.id)).toList();

    return RefreshIndicator(
      onRefresh: () async => onRefresh(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 90),
        children: [
          // KPI strip
          Row(
            children: [
              _kpiTile('Nhân viên rảnh', '${freeStaff.length}', const Color(0xFF10B981)),
              const SizedBox(width: 8),
              _kpiTile('Đang phục vụ', '${workingList.length}', const Color(0xFFEA580C)),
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
                      wasExpiredVip && hiddenStaffCount > 0
                          ? 'Gói VIP đã hết hạn (đang tạm ẩn $hiddenStaffCount nhân viên). Gia hạn VIP để mở lại.'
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

          // TOP: FREE STAFF
          _sectionHeader('Nhân viên đang rảnh', freeStaff.length, const Color(0xFF10B981)),
          const SizedBox(height: 8),
          if (freeStaff.isEmpty)
            _emptyNotice('Không có nhân viên rảnh.')
          else
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 2.0,
              ),
              itemCount: freeStaff.length,
              itemBuilder: (_, i) {
                final m = freeStaff[i];
                return Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => _assignFreeStaffToRoom(context, m),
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
                              const Icon(Icons.person_rounded, size: 17, color: Color(0xFF10B981)),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  m.name,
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
                                '${formatNumber(m.hourlyRate)}đ/${m.unit}',
                                style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                              ),
                              const Text(
                                '+ Vào phòng',
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF059669)),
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
          // BOTTOM: WORKING STAFF
          _sectionHeader('Nhân viên đang hoạt động', workingList.length, const Color(0xFFEA580C)),
          const SizedBox(height: 8),
          if (workingList.isEmpty)
            _emptyNotice('Chưa có nhân viên nào đang phục vụ trong phòng.')
          else
            ...workingList.map((item) {
              final elapsed = item.entry.elapsed(now);
              final isOvertime = settings.enableStaffOvertimeAlert &&
                  elapsed.inMinutes >= settings.staffOvertimeMinutes;
              final fee = calculateHourlyCharge(
                elapsed,
                item.entry.hourlyRate,
                settings.staffBillingRoundingMode,
                unit: item.entry.unit,
              );
              final accent = isOvertime ? const Color(0xFFDC2626) : const Color(0xFFEA580C);

              return Container(
                margin: const EdgeInsets.only(bottom: 9),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isOvertime ? const Color(0xFFFCA5A5) : const Color(0xFFE5E7EB),
                    width: isOvertime ? 1.5 : 1.0,
                  ),
                ),
                child: ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  onTap: () => _showActiveStaffDetail(context, item),
                  leading: CircleAvatar(
                    backgroundColor: accent.withAlpha(24),
                    child: Icon(Icons.record_voice_over_rounded, color: accent, size: 20),
                  ),
                  title: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(item.entry.staffName, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                        decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(16)),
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
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              item.session.roomName,
                              style: const TextStyle(fontWeight: FontWeight.w600, color: Color(0xFF374151), fontSize: 13),
                            ),
                            Text(
                              formatVnd(fee),
                              style: TextStyle(fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.primary, fontSize: 13.5),
                            ),
                          ],
                        ),
                        if (isOvertime)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              'Cảnh báo: Đã làm vượt ${formatMinutesVi(settings.staffOvertimeMinutes)}',
                              style: const TextStyle(color: Color(0xFFDC2626), fontSize: 11.5, fontWeight: FontWeight.bold),
                            ),
                          ),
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

  Widget _kpiTile(String label, String value, Color accent) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE5E7EB)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: const TextStyle(fontSize: 12.5, color: Color(0xFF6B7280))),
            Text(value, style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: accent)),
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
        Text('$title ($count)', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Color(0xFF111827))),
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
