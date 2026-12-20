import 'dart:async';
import 'package:flutter/material.dart';
import '../app_version.dart';
import '../models/models.dart';
import '../services/auth_service.dart';
import '../services/database_service.dart';
import '../services/drive_sync_service.dart';
import '../services/native_bridge.dart';
import '../services/overtime_monitor.dart';
import '../services/settings_service.dart';
import '../services/update_service.dart';
import '../services/vip_service.dart';
import '../widgets/update_dialog.dart';
import 'settings_screen.dart';
import 'vip_upgrade_screen.dart';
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
    DriveSyncService.instance.init().then((_) {
      DriveSyncService.instance.startBackgroundSync();
    });
    DriveSyncService.instance.syncVersion.addListener(_onRemoteSync);
    _refreshAll();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    DriveSyncService.instance.syncVersion.removeListener(_onRemoteSync);
    DriveSyncService.instance.stopBackgroundSync();
    OvertimeMonitor.instance.stop();
    super.dispose();
  }

  void _onRemoteSync() {
    if (!mounted) return;
    _refreshAll();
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

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    final overtimeCount = _countOvertimeAlerts();
    final titles = ['Phòng Karaoke', 'Nhân viên', 'Danh mục', 'Báo cáo'];

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.asset(
                'assets/icon/app_icon.png',
                width: 30,
                height: 30,
                fit: BoxFit.cover,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(titles[_tabIndex], style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                  if (user != null)
                    Text(
                      user.displayName,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11.5, color: Color(0xFF6B7280)),
                    ),
                ],
              ),
            ),
          ],
        ),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: Color(0xFFE5E7EB)),
        ),
        actions: [
          ValueListenableBuilder<bool>(
            valueListenable: DriveSyncService.instance.isSyncing,
            builder: (context, syncing, _) {
              if (syncing) {
                return const Padding(
                  padding: EdgeInsets.only(right: 6),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF4F46E5)),
                  ),
                );
              }
              return ValueListenableBuilder<bool>(
                valueListenable: DriveSyncService.instance.hasPendingChanges,
                builder: (context, pending, _) {
                  return IconButton(
                    tooltip: pending
                        ? 'Đang chờ mạng để đồng bộ Google Drive'
                        : 'Đã đồng bộ Google Drive (bấm để đồng bộ ngay)',
                    icon: Icon(
                      pending ? Icons.cloud_upload_outlined : Icons.cloud_done_outlined,
                      size: 20,
                      color: pending ? const Color(0xFFD97706) : const Color(0xFF059669),
                    ),
                    onPressed: () async {
                      try {
                        await DriveSyncService.instance.syncWithDrive(silent: false, forcePush: true);
                        await _refreshAll();
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Đã đồng bộ dữ liệu với Google Drive!')),
                        );
                      } catch (e) {
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('$e')),
                        );
                      }
                    },
                  );
                },
              );
            },
          ),
          ValueListenableBuilder<VipState>(
            valueListenable: VipService.instance.state,
            builder: (context, vip, _) => Padding(
              padding: const EdgeInsets.only(right: 4),
              child: ActionChip(
                onPressed: () => VipUpgradeScreen.show(context),
                avatar: Icon(
                  Icons.workspace_premium_rounded,
                  size: 15,
                  color: vip.isVip ? const Color(0xFF15803D) : const Color(0xFFD97706),
                ),
                label: Text(
                  vip.isVip ? 'VIP' : 'Free',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: vip.isVip ? const Color(0xFF15803D) : const Color(0xFFB45309),
                  ),
                ),
                backgroundColor: vip.isVip ? const Color(0xFFDCFCE7) : const Color(0xFFFEF3C7),
                side: BorderSide.none,
                visualDensity: VisualDensity.compact,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: ActionChip(
              onPressed: () {
                UpdateService.instance.checkForUpdates(silent: false);
                UpdateDialog.show(context);
              },
              label: const Text(
                'v$kAppVersion',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF4F46E5)),
              ),
              backgroundColor: const Color(0xFFEEF2FF),
              side: BorderSide.none,
              visualDensity: VisualDensity.compact,
            ),
          ),
          if (overtimeCount > 0)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Chip(
                avatar: const Icon(Icons.warning_amber_rounded, size: 15, color: Color(0xFFDC2626)),
                label: Text(
                  '$overtimeCount',
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFFDC2626)),
                ),
                backgroundColor: const Color(0xFFFEF2F2),
                side: BorderSide.none,
                visualDensity: VisualDensity.compact,
              ),
            ),
          IconButton(
            tooltip: 'Cài đặt',
            icon: const Icon(Icons.settings_outlined),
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
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Color(0xFFE5E7EB))),
        ),
        child: NavigationBar(
          selectedIndex: _tabIndex,
          onDestinationSelected: (idx) {
            setState(() => _tabIndex = idx);
            _refreshAll();
          },
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.meeting_room_outlined),
              selectedIcon: Icon(Icons.meeting_room_rounded, color: Color(0xFF4F46E5)),
              label: 'Phòng',
            ),
            NavigationDestination(
              icon: Icon(Icons.people_outline_rounded),
              selectedIcon: Icon(Icons.people_rounded, color: Color(0xFF4F46E5)),
              label: 'Nhân viên',
            ),
            NavigationDestination(
              icon: Icon(Icons.inventory_2_outlined),
              selectedIcon: Icon(Icons.inventory_2_rounded, color: Color(0xFF4F46E5)),
              label: 'Danh mục',
            ),
            NavigationDestination(
              icon: Icon(Icons.bar_chart_outlined),
              selectedIcon: Icon(Icons.bar_chart_rounded, color: Color(0xFF4F46E5)),
              label: 'Báo cáo',
            ),
          ],
        ),
      ),
    );
  }
}
