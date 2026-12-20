import 'dart:async';
import '../models/models.dart';
import '../utils/formatters.dart';
import 'database_service.dart';
import 'native_bridge.dart';
import 'settings_service.dart';

class OvertimeMonitor {
  static final OvertimeMonitor instance = OvertimeMonitor._();
  OvertimeMonitor._();

  Timer? _timer;
  final Set<String> _notifiedKeys = {};

  void start() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 20), (_) => checkNow());
    checkNow();
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  void resetNotifiedKeys() {
    _notifiedKeys.clear();
  }

  Future<void> checkNow() async {
    final settings = SettingsService.instance.current;
    if (!settings.enableRoomOvertimeAlert && !settings.enableStaffOvertimeAlert) {
      return;
    }

    final activeSessions = await DatabaseService.instance.getActiveSessionDetails();
    final now = DateTime.now();

    for (final detail in activeSessions) {
      if (settings.enableRoomOvertimeAlert) {
        final mins = detail.session.elapsed(now).inMinutes;
        if (mins >= settings.roomOvertimeMinutes) {
          final key = 'room_${detail.session.id}';
          if (_notifiedKeys.add(key)) {
            await NativeBridge.showOvertimeNotification(
              id: 3000 + (detail.session.id ?? 0),
              title: 'Cảnh báo phòng quá giờ!',
              body: '${detail.session.roomName} đã hoạt động ${formatMinutesVi(mins)} '
                  '(vượt mức ${formatMinutesVi(settings.roomOvertimeMinutes)}).',
            );
          }
        }
      }

      if (settings.enableStaffOvertimeAlert) {
        for (final st in detail.activeStaff) {
          final mins = st.elapsed(now).inMinutes;
          if (mins >= settings.staffOvertimeMinutes) {
            final key = 'staff_${st.id}';
            if (_notifiedKeys.add(key)) {
              await NativeBridge.showOvertimeNotification(
                id: 5000 + (st.id ?? 0),
                title: 'Cảnh báo nhân viên quá giờ!',
                body: '${st.staffName} tại ${detail.session.roomName} đã làm ${formatMinutesVi(mins)} '
                    '(vượt mức ${formatMinutesVi(settings.staffOvertimeMinutes)}).',
              );
            }
          }
        }
      }
    }
  }
}
