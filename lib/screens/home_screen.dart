import 'dart:async';
import 'package:flutter/material.dart';
import '../app_version.dart';
import '../models/models.dart';
import '../services/auth_service.dart';
import '../services/database_service.dart';
import '../services/native_bridge.dart';
import '../services/overtime_monitor.dart';
import '../services/settings_service.dart';
import '../services/update_service.dart';
import '../widgets/update_dialog.dart';
import 'settings_screen.dart';
import 'tabs/catalog_tab.dart';
import 'tabs/reports_tab.dart';
import 'tabs/rooms_tab.dart';
import 'tabs/staff_tab.dart';

class HomeScreen extends StatefulWidget {
  final VoidCallback onSignedOut;

  const HomeScreen({super.key, required this.onSignedOut});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tabIndex = 0;
  int _reportRefreshTick = 0;
  List<KaraokeRoom> _rooms = [];
  List<StaffMember> _staff = [];
  List<MenuItemModel> _menuItems = [];
  List<ActiveSessionDetail> _activeSessions = [];
  DateTime _now = DateTime.now();
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    NativeBridge.requestPermissions();
    OvertimeMonitor.instance.start();
    UpdateService.instance.startBackgroundPolling();
    _refreshAll();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    OvertimeMonitor.instance.stop();
    UpdateService.instance.stopBackgroundPolling();
    super.dispose();
  }

  Future<void> _refreshAll() async {
    final rooms = await DatabaseService.instance.getRooms();
    final staff = await DatabaseService.instance.getStaff();
    final items = await DatabaseService.instance.getMenuItems();
    final sessions = await DatabaseService.instance.getActiveSessionDetails();
    if (!mounted) return;
    setState(() {
      _rooms = rooms;
      _staff = staff;
      _menuItems = items;
      _activeSessions = sessions;
      _reportRefreshTick++;
    });
    OvertimeMonitor.instance.checkNow();
  }

  int _countOvertimeAlerts() {
    final s = SettingsService.instance.current;
    int count = 0;
    for (final d in _activeSessions) {
      if (s.enableRoomOvertimeAlert && d.session.elapsed(_now).inMinutes >= s.roomOvertimeMinutes) {
        count++;
      }
      if (s.enableStaffOvertimeAlert) {
        for (final st in d.activeStaff) {
          if (st.elapsed(_now).inMinutes >= s.staffOvertimeMinutes) {
            count++;
          }
        }
      }
    }
    return count;
  }

  void _onTapVersionBadge(UpdateState st) {
    if (!st.hasUpdate && st.status != UpdateStatus.checking) {
      UpdateService.instance.checkForUpdates(silent: false);
    }
    UpdateDialog.show(context);
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    final overtimeCount = _countOvertimeAlerts();
    final titles = ['Phòng Karaoke', 'Nhân viên', 'Khai báo danh mục', 'Báo cáo & Hóa đơn'];

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(titles[_tabIndex], style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            if (user != null)
              Text(
                user.displayName,
                style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
          ],
        ),
        actions: [
          ValueListenableBuilder<UpdateState>(
            valueListenable: UpdateService.instance.state,
            builder: (ctx, st, _) {
              final isReady = st.status == UpdateStatus.readyToInstall;
              final hasUpd = st.hasUpdate;
              final label = isReady
                  ? 'Cập nhật v${st.latestVersion}'
                  : (st.status == UpdateStatus.downloading
                      ? 'Tải ${(st.progress * 100).round()}%'
                      : 'v$kAppVersion');
              return Padding(
                padding: const EdgeInsets.only(right: 4),
                child: ActionChip(
                  onPressed: () => _onTapVersionBadge(st),
                  avatar: hasUpd
                      ? Icon(
                          isReady ? Icons.system_update_rounded : Icons.downloading_rounded,
                          size: 16,
                          color: Colors.white,
                        )
                      : null,
                  label: Text(
                    label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: hasUpd ? Colors.white : Theme.of(ctx).colorScheme.primary,
                    ),
                  ),
                  backgroundColor: hasUpd
                      ? Colors.green.shade700
                      : Theme.of(ctx).colorScheme.primaryContainer.withAlpha(160),
                  side: BorderSide.none,
                  visualDensity: VisualDensity.compact,
                ),
              );
            },
          ),
          if (overtimeCount > 0)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Chip(
                avatar: Icon(Icons.warning_amber_rounded, size: 16, color: Theme.of(context).colorScheme.error),
                label: Text(
                  '$overtimeCount',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
                backgroundColor: Theme.of(context).colorScheme.errorContainer,
                side: BorderSide.none,
                visualDensity: VisualDensity.compact,
              ),
            ),
          IconButton(
            tooltip: 'Cài đặt',
            icon: const Icon(Icons.settings_rounded),
            onPressed: () async {
              await Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SettingsScreen(onSignedOut: widget.onSignedOut),
                ),
              );
              _refreshAll();
            },
          ),
        ],
      ),
      body: IndexedStack(
        index: _tabIndex,
        children: [
          RoomsTab(
            rooms: _rooms,
            staff: _staff,
            menuItems: _menuItems,
            activeSessions: _activeSessions,
            now: _now,
            onRefresh: _refreshAll,
          ),
          StaffTab(
            staff: _staff,
            activeSessions: _activeSessions,
            now: _now,
            onRefresh: _refreshAll,
          ),
          CatalogTab(
            rooms: _rooms,
            staff: _staff,
            menuItems: _menuItems,
            onRefresh: _refreshAll,
          ),
          ReportsTab(refreshTick: _reportRefreshTick),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (idx) {
          setState(() => _tabIndex = idx);
          _refreshAll();
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.meeting_room_outlined),
            selectedIcon: Icon(Icons.meeting_room_rounded),
            label: 'Phòng',
          ),
          NavigationDestination(
            icon: Icon(Icons.people_outline_rounded),
            selectedIcon: Icon(Icons.people_rounded),
            label: 'Nhân viên',
          ),
          NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            selectedIcon: Icon(Icons.inventory_2_rounded),
            label: 'Danh mục',
          ),
          NavigationDestination(
            icon: Icon(Icons.bar_chart_outlined),
            selectedIcon: Icon(Icons.bar_chart_rounded),
            label: 'Báo cáo',
          ),
        ],
      ),
    );
  }
}
