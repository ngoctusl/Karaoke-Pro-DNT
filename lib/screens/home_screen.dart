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
import 'tabs/catalog_tab.dart';
import 'tabs/reports_tab.dart';
import 'tabs/rooms_tab.dart';
import 'tabs/staff_tab.dart';
import 'vip_upgrade_screen.dart';

class HomeScreen extends StatefulWidget {
  final VoidCallback onSignedOut;

  const HomeScreen({super.key, required this.onSignedOut});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  int _tabIndex = 0;
  int _reportRefreshTick = 0;
  late final TabController _opsTabCtrl;
  List<KaraokeRoom> _rooms = [];
  List<StaffMember> _staff = [];
  List<MenuItemModel> _menuItems = [];
  List<ActiveSessionDetail> _activeSessions = [];
  DateTime _now = DateTime.now();
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _opsTabCtrl = TabController(length: 2, vsync: this);
    NativeBridge.requestPermissions();
    OvertimeMonitor.instance.start();
    DriveSyncService.instance.init().then((_) {
      DriveSyncService.instance.startBackgroundSync();
    });
    DriveSyncService.instance.syncVersion.addListener(_onRemoteSync);
    WidgetsBinding.instance.addObserver(this);
    VipService.instance.refreshStatus(silent: true);
    VipService.instance.startPeriodicVerification();
    _refreshAll();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _opsTabCtrl.dispose();
    DriveSyncService.instance.syncVersion.removeListener(_onRemoteSync);
    DriveSyncService.instance.stopBackgroundSync();
    WidgetsBinding.instance.removeObserver(this);
    VipService.instance.stopPeriodicVerification();
    OvertimeMonitor.instance.stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      VipService.instance.refreshStatus(silent: true);
    }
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
    final titles = ['Quản lý phòng', 'Danh mục', 'Báo cáo', 'Cài đặt'];

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 12,
        title: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.asset(
                'assets/icon/app_icon.png',
                width: 28,
                height: 28,
                fit: BoxFit.cover,
                gaplessPlayback: true,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    titles[_tabIndex],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                  ),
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
                valueListenable: DriveSyncService.instance.isStorageQuotaFull,
                builder: (context, quotaFull, _) => ValueListenableBuilder<bool>(
                valueListenable: DriveSyncService.instance.hasPendingChanges,
                builder: (context, pending, _) {
                  return IconButton(
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                    padding: EdgeInsets.zero,
                    tooltip: quotaFull
                        ? 'Google Drive đã đầy dung lượng — không thể đồng bộ'
                        : pending
                            ? 'Đang chờ mạng để đồng bộ Google Drive'
                            : 'Đã đồng bộ Google Drive (bấm để đồng bộ ngay)',
                    icon: Icon(
                      quotaFull
                          ? Icons.cloud_off_rounded
                          : pending
                              ? Icons.cloud_upload_outlined
                              : Icons.cloud_done_outlined,
                      size: 20,
                      color: quotaFull
                          ? const Color(0xFFDC2626)
                          : pending
                              ? const Color(0xFFD97706)
                              : const Color(0xFF059669),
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
                ),
              );
            },
          ),
          ValueListenableBuilder<VipState>(
            valueListenable: VipService.instance.state,
            builder: (context, vip, _) => Padding(
              padding: const EdgeInsets.only(right: 4),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => VipUpgradeScreen.show(context),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: vip.isVip ? const Color(0xFFDCFCE7) : const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.workspace_premium_rounded,
                        size: 13.5,
                        color: vip.isVip ? const Color(0xFF15803D) : const Color(0xFFD97706),
                      ),
                      const SizedBox(width: 3),
                      Text(
                        vip.isVip ? 'VIP' : 'Free',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: vip.isVip ? const Color(0xFF15803D) : const Color(0xFFB45309),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ValueListenableBuilder<AppUpdateDownloadState>(
              valueListenable: UpdateService.instance.downloadState,
              builder: (context, upd, _) {
                final isReady = upd.isReady;
                final isDl = upd.isDownloading;
                final pct = (upd.progress * 100).round();
                final bg = isReady
                    ? const Color(0xFFDCFCE7)
                    : isDl
                        ? const Color(0xFFDBEAFE)
                        : const Color(0xFFEEF2FF);
                final fg = isReady
                    ? const Color(0xFF15803D)
                    : isDl
                        ? const Color(0xFF1D4ED8)
                        : const Color(0xFF4F46E5);
                final label = isReady
                    ? 'Cài v${upd.latestVersion ?? ""}'
                    : isDl
                        ? 'Tải $pct%'
                        : 'v$kAppVersion';
                return InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () {
                    if (!upd.hasUpdate) {
                      UpdateService.instance.checkForUpdates(silent: false);
                    }
                    UpdateDialog.show(context);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      label,
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: fg),
                    ),
                  ),
                );
              },
            ),
          ),
          if (overtimeCount > 0)
            Padding(
              padding: const EdgeInsets.only(right: 8),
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
        ],
      ),
      body: Column(
        children: [
          ValueListenableBuilder<bool>(
            valueListenable: DriveSyncService.instance.isStorageQuotaFull,
            builder: (context, quotaFull, _) {
              if (!quotaFull) return const SizedBox.shrink();
              return Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                color: const Color(0xFFFEF2F2),
                child: Row(
                  children: [
                    const Icon(Icons.sd_storage_rounded, size: 18, color: Color(0xFFDC2626)),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Google Drive đã đầy dung lượng. Dữ liệu vẫn lưu trên máy — hãy dọn bớt Drive để tiếp tục đồng bộ.',
                        style: TextStyle(fontSize: 12, color: Color(0xFF991B1B), fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 6),
                    TextButton(
                      onPressed: () => NativeBridge.openExternalUrl('https://one.google.com/storage'),
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFFB91C1C),
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      ),
                      child: const Text('Dọn Drive', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
              );
            },
          ),
          Expanded(
            child: IndexedStack(
        index: _tabIndex,
        children: [
          Column(
            children: [
              Container(
                color: Colors.white,
                child: TabBar(
                  controller: _opsTabCtrl,
                  labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                  unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: 13.5),
                  tabs: const [
                    Tab(text: 'Quản lý phòng'),
                    Tab(text: 'Nhân viên'),
                  ],
                ),
              ),
              Expanded(
                child: TabBarView(
                  controller: _opsTabCtrl,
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
                  ],
                ),
              ),
            ],
          ),
          CatalogTab(
            rooms: _rooms,
            staff: _staff,
            menuItems: _menuItems,
            onRefresh: _refreshAll,
          ),
          ReportsTab(refreshTick: _reportRefreshTick),
          SettingsScreen(
            embedded: true,
            onSignedOut: widget.onSignedOut,
          ),
        ],
      ),
          ),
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
            if (idx != 3) _refreshAll();
          },
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.meeting_room_outlined),
              selectedIcon: Icon(Icons.meeting_room_rounded, color: Color(0xFF4F46E5)),
              label: 'Phòng & NV',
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
            NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings_rounded, color: Color(0xFF4F46E5)),
              label: 'Cài đặt',
            ),
          ],
        ),
      ),
    );
  }
}
