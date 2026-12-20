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
import '../utils/formatters.dart';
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
  bool _checkedCloudRestore = false;

  @override
  void initState() {
    super.initState();
    NativeBridge.requestPermissions();
    OvertimeMonitor.instance.start();
    DriveSyncService.instance.init();
    _refreshAll();
    _checkAutoRestoreFromDrive();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    OvertimeMonitor.instance.stop();
    super.dispose();
  }

  Future<void> _checkAutoRestoreFromDrive() async {
    if (_checkedCloudRestore) return;
    _checkedCloudRestore = true;
    if (AuthService.instance.currentUser?.isGoogleAccount != true) return;

    final localCount = await DatabaseService.instance.getInvoiceCount();
    if (localCount > 0) return;

    final backupInfo = await DriveSyncService.instance.findBackupOnDrive();
    if (!mounted || backupInfo == null) return;

    final timeStr = backupInfo.modifiedTime != null
        ? formatDateTime(backupInfo.modifiedTime!)
        : 'gần đây';

    final shouldRestore = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.cloud_download_rounded),
            SizedBox(width: 8),
            Expanded(child: Text('Khôi phục dữ liệu Google Drive?')),
          ],
        ),
        content: Text(
          'Phát hiện bản sao lưu Karaoke Pro - DNT trên Google Drive của bạn '
          '(cập nhật lúc $timeStr).\n\n'
          'Bạn có muốn khôi phục toàn bộ phòng, nhân viên, đồ ăn và lịch sử hóa đơn về máy này ngay không?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Để sau'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.of(ctx).pop(true),
            icon: const Icon(Icons.restore_rounded, size: 18),
            label: const Text('Khôi phục ngay'),
          ),
        ],
      ),
    );

    if (shouldRestore == true) {
      try {
        final stats = await DriveSyncService.instance.restoreFromDrive();
        await _refreshAll();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Đã khôi phục ${stats['rooms']} phòng, ${stats['staff']} nhân viên, '
              '${stats['items']} món và ${stats['invoices']} hóa đơn từ Google Drive!',
            ),
          ),
        );
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Lỗi khôi phục từ Google Drive: $e')),
        );
      }
    }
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
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(titles[_tabIndex], style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
            if (user != null)
              Text(
                user.displayName,
                style: const TextStyle(fontSize: 11.5, color: Color(0xFF6B7280)),
              ),
          ],
        ),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: Color(0xFFE5E7EB)),
        ),
        actions: [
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
