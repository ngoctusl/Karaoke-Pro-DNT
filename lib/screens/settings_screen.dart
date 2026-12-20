import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../app_version.dart';
import '../models/models.dart';
import '../services/auth_service.dart';
import '../services/database_service.dart';
import '../services/drive_sync_service.dart';
import '../services/native_bridge.dart';
import '../services/overtime_monitor.dart';
import '../services/printer_service.dart';
import '../services/settings_service.dart';
import '../services/update_service.dart';
import '../services/vip_service.dart';
import '../utils/formatters.dart';
import '../widgets/update_dialog.dart';
import 'vip_upgrade_screen.dart';

class SettingsScreen extends StatefulWidget {
  final VoidCallback onSignedOut;

  const SettingsScreen({super.key, required this.onSignedOut});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late AppSettings _s;
  late TextEditingController _shopNameCtrl;
  late TextEditingController _shopAddrCtrl;
  late TextEditingController _shopPhoneCtrl;
  late TextEditingController _headerCtrl;
  late TextEditingController _footerCtrl;
  late TextEditingController _lanIpCtrl;
  late TextEditingController _lanPortCtrl;
  late TextEditingController _roomLimitCtrl;
  late TextEditingController _staffLimitCtrl;

  bool _printingTest = false;
  bool _scanningBt = false;

  @override
  void initState() {
    super.initState();
    _s = SettingsService.instance.current;
    _shopNameCtrl = TextEditingController(text: _s.shopName);
    _shopAddrCtrl = TextEditingController(text: _s.shopAddress);
    _shopPhoneCtrl = TextEditingController(text: _s.shopPhone);
    _headerCtrl = TextEditingController(text: _s.receiptHeader);
    _footerCtrl = TextEditingController(text: _s.receiptFooter);
    _lanIpCtrl = TextEditingController(text: _s.printerLanIp);
    _lanPortCtrl = TextEditingController(text: _s.printerLanPort.toString());
    _roomLimitCtrl = TextEditingController(text: (_s.roomOvertimeMinutes / 60).toStringAsFixed(1));
    _staffLimitCtrl = TextEditingController(text: (_s.staffOvertimeMinutes / 60).toStringAsFixed(1));
  }

  @override
  void dispose() {
    _shopNameCtrl.dispose();
    _shopAddrCtrl.dispose();
    _shopPhoneCtrl.dispose();
    _headerCtrl.dispose();
    _footerCtrl.dispose();
    _lanIpCtrl.dispose();
    _lanPortCtrl.dispose();
    _roomLimitCtrl.dispose();
    _staffLimitCtrl.dispose();
    super.dispose();
  }

  AppSettings _collectForm() {
    final roomHours = double.tryParse(_roomLimitCtrl.text.replaceAll(',', '.').trim()) ?? 2.0;
    final staffHours = double.tryParse(_staffLimitCtrl.text.replaceAll(',', '.').trim()) ?? 2.0;
    final lanPort = int.tryParse(_lanPortCtrl.text.trim()) ?? 9100;

    return _s.copyWith(
      shopName: _shopNameCtrl.text.trim().isEmpty ? 'KARAOKE PRO - DNT' : _shopNameCtrl.text.trim(),
      shopAddress: _shopAddrCtrl.text.trim(),
      shopPhone: _shopPhoneCtrl.text.trim(),
      receiptHeader: _headerCtrl.text.trim().isEmpty ? 'HÓA ĐƠN THANH TOÁN' : _headerCtrl.text.trim(),
      receiptFooter: _footerCtrl.text.trim(),
      printerLanIp: _lanIpCtrl.text.trim(),
      printerLanPort: lanPort,
      roomOvertimeMinutes: (roomHours * 60).round().clamp(5, 1440),
      staffOvertimeMinutes: (staffHours * 60).round().clamp(5, 1440),
    );
  }

  Future<void> _saveSettings() async {
    final updated = _collectForm();
    await SettingsService.instance.save(updated);
    OvertimeMonitor.instance.resetNotifiedKeys();
    OvertimeMonitor.instance.checkNow();
    if (!mounted) return;
    setState(() => _s = updated);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Đã lưu cài đặt thành công!')),
    );
  }

  Future<void> _backupDriveNow() async {
    try {
      await DriveSyncService.instance.backupToDrive(silent: false);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Đã sao lưu toàn bộ dữ liệu lên Google Drive!')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Lỗi sao lưu Google Drive: $e'),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
  }

  Future<void> _restoreDriveNow() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Khôi phục từ Google Drive?'),
        content: const Text(
          'Toàn bộ danh mục phòng, nhân viên, đồ ăn và lịch sử hóa đơn trên máy sẽ được cập nhật theo bản sao lưu trên Google Drive.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Khôi phục')),
        ],
      ),
    );
    if (confirm != true) return;

    try {
      final stats = await DriveSyncService.instance.restoreFromDrive();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Khôi phục thành công: ${stats['rooms']} phòng, ${stats['staff']} nhân viên, '
            '${stats['items']} món, ${stats['invoices']} hóa đơn.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Lỗi khôi phục: $e'),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
  }

  Future<void> _pickBluetoothPrinter() async {
    if (!VipService.instance.state.value.isVip) {
      await VipUpgradeScreen.show(
        context,
        reason: 'Tính năng kết nối và sử dụng máy in nhiệt yêu cầu gói VIP.',
      );
      return;
    }
    setState(() => _scanningBt = true);
    try {
      final devices = await NativeBridge.getPairedBluetoothDevices();
      if (!mounted) return;
      if (devices.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Chưa có máy in Bluetooth nào được ghép đôi trong Cài đặt Bluetooth của điện thoại.'),
          ),
        );
        return;
      }
      final picked = await showModalBottomSheet<PairedBluetoothDevice>(
        context: context,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.all(14),
                child: Text('Chọn máy in nhiệt Bluetooth đã ghép đôi',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              ),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: devices.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final d = devices[i];
                    return ListTile(
                      leading: const Icon(Icons.print_rounded),
                      title: Text(d.name),
                      subtitle: Text(d.address),
                      onTap: () => Navigator.of(ctx).pop(d),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
      if (picked != null) {
        setState(() {
          _s = _s.copyWith(
            printerBluetoothName: picked.name,
            printerBluetoothAddress: picked.address,
          );
        });
        await _saveSettings();
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Lỗi quét Bluetooth: $e')),
      );
    } finally {
      if (mounted) setState(() => _scanningBt = false);
    }
  }

  Future<void> _testPrint() async {
    if (!VipService.instance.state.value.isVip) {
      await VipUpgradeScreen.show(
        context,
        reason: 'Tính năng sử dụng máy in nhiệt yêu cầu gói VIP.',
      );
      return;
    }
    setState(() => _printingTest = true);
    try {
      final updated = _collectForm();
      await SettingsService.instance.save(updated);
      await PrinterService.instance.printTest(updated);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Đã gửi hóa đơn in thử tới máy in nhiệt!')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Lỗi in thử: $e'),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _printingTest = false);
    }
  }

  Future<void> _exportBackup() async {
    if (!VipService.instance.state.value.isVip) {
      await VipUpgradeScreen.show(
        context,
        reason: 'Tính năng xuất và chia sẻ tệp sao lưu JSON yêu cầu gói VIP.',
      );
      return;
    }
    final jsonText = await DatabaseService.instance.exportFullBackupJson();
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/Karaoke_Pro_DNT_Backup.json');
    await file.writeAsString(jsonText, flush: true);
    await Share.shareXFiles([XFile(file.path)], subject: 'Sao lưu dữ liệu Karaoke Pro - DNT');
  }

  Widget _groupCard({
    required IconData icon,
    required String title,
    required List<Widget> children,
  }) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: cs.primary.withAlpha(22),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 17, color: cs.primary),
              ),
              const SizedBox(width: 8),
              Text(
                title,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF111827)),
              ),
            ],
          ),
          const Divider(height: 20, color: Color(0xFFF3F4F6)),
          ...children,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Cài đặt', style: TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              onPressed: _saveSettings,
              icon: const Icon(Icons.save_rounded, size: 17),
              label: const Text('Lưu'),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 36),
        children: [
          // 1. Version & Mandatory Update
          _groupCard(
            icon: Icons.system_update_rounded,
            title: 'Phiên bản ứng dụng',
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Karaoke Pro - DNT', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                      SizedBox(height: 2),
                      Text(
                        'Phiên bản: v$kAppVersion (Build $kAppBuildNumber)',
                        style: TextStyle(fontSize: 12.5, color: Color(0xFF6B7280)),
                      ),
                    ],
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () {
                      UpdateService.instance.checkForUpdates(silent: false);
                      UpdateDialog.show(context);
                    },
                    icon: const Icon(Icons.refresh_rounded, size: 17),
                    label: const Text('Kiểm tra'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'Tự động phát hiện và yêu cầu cập nhật ngay khi có bản mới.',
                style: TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
              ),
            ],
          ),

          // 2. Account & Google Drive Sync
          _groupCard(
            icon: Icons.cloud_done_rounded,
            title: 'Tài khoản & Đồng bộ Google Drive',
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundColor: const Color(0xFF4F46E5).withAlpha(24),
                    child: Icon(
                      user?.isGoogleAccount == true ? Icons.g_mobiledata_rounded : Icons.person_rounded,
                      color: const Color(0xFF4F46E5),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user?.displayName ?? 'Chưa đăng nhập',
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                        ),
                        Text(
                          user?.email ?? '',
                          style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      await AuthService.instance.signOut();
                      if (!mounted) return;
                      Navigator.of(context).pop();
                      widget.onSignedOut();
                    },
                    child: const Text('Đăng xuất'),
                  ),
                ],
              ),
              const Divider(height: 18, color: Color(0xFFF3F4F6)),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Tự động sao lưu lên Google Drive', style: TextStyle(fontSize: 14)),
                subtitle: const Text('Lưu tự động sau mỗi lần thanh toán hoặc sửa danh mục', style: TextStyle(fontSize: 12)),
                value: _s.autoBackupGoogleDrive,
                onChanged: (v) => setState(() => _s = _s.copyWith(autoBackupGoogleDrive: v)),
              ),
              ValueListenableBuilder<DateTime?>(
                valueListenable: DriveSyncService.instance.lastSyncTime,
                builder: (_, lastSync, __) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    lastSync == null
                        ? 'Trạng thái: Chưa đồng bộ lên Drive'
                        : 'Đồng bộ gần nhất: ${formatDateTime(lastSync)}',
                    style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                  ),
                ),
              ),
              ValueListenableBuilder<bool>(
                valueListenable: DriveSyncService.instance.isSyncing,
                builder: (_, syncing, __) => Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: syncing ? null : _backupDriveNow,
                        icon: syncing
                            ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.cloud_upload_rounded, size: 17),
                        label: const Text('Sao lưu Drive'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: syncing ? null : _restoreDriveNow,
                        icon: const Icon(Icons.cloud_download_rounded, size: 17),
                        label: const Text('Khôi phục'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: TextButton.icon(
                  onPressed: _exportBackup,
                  icon: const Icon(Icons.file_download_outlined, size: 18),
                  label: const Text('Xuất tệp sao lưu thủ công (JSON)'),
                ),
              ),
            ],
          ),

          // 2.5. VIP Subscription Status
          ValueListenableBuilder<VipState>(
            valueListenable: VipService.instance.state,
            builder: (context, vip, _) {
              final expText = vip.isOwner
                  ? 'Quyền chủ sở hữu • Không giới hạn phòng & nhân viên'
                  : vip.isVip
                      ? (vip.expiresAt != null
                          ? 'Hết hạn: ${formatDateTime(vip.expiresAt!)} (còn ${vip.daysLeft} ngày)'
                          : 'Đang kích hoạt • Không giới hạn phòng & nhân viên')
                      : 'Giới hạn tối đa $kFreeMaxRooms phòng & $kFreeMaxStaff nhân viên';
              return _groupCard(
                icon: Icons.workspace_premium_rounded,
                title: 'Gói dịch vụ (VIP / Miễn phí)',
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: vip.isVip ? const Color(0xFFDCFCE7) : const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          vip.isVip ? Icons.verified_rounded : Icons.lock_open_rounded,
                          color: vip.isVip ? const Color(0xFF15803D) : const Color(0xFFD97706),
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              vip.planTitle,
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              expText,
                              style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () => VipUpgradeScreen.show(context),
                      style: FilledButton.styleFrom(
                        backgroundColor: vip.isVip ? const Color(0xFF4F46E5) : const Color(0xFFD97706),
                      ),
                      icon: const Icon(Icons.workspace_premium_rounded, size: 18),
                      label: Text(vip.isVip ? 'Xem / Gia hạn gói VIP' : 'Nâng cấp VIP (99k/tháng • 599k/năm)'),
                    ),
                  ),
                ],
              );
            },
          ),

          // 3. Overtime Alerts & Billing Rounding
          _groupCard(
            icon: Icons.alarm_on_rounded,
            title: 'Cảnh báo quá giờ & Cách tính tiền',
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Nhắc khi phòng hoạt động quá giờ', style: TextStyle(fontSize: 14)),
                subtitle: Text('Mức cảnh báo: ${formatMinutesVi(_s.roomOvertimeMinutes)}', style: const TextStyle(fontSize: 12)),
                value: _s.enableRoomOvertimeAlert,
                onChanged: (v) => setState(() => _s = _s.copyWith(enableRoomOvertimeAlert: v)),
              ),
              if (_s.enableRoomOvertimeAlert)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: TextField(
                    controller: _roomLimitCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Số giờ quy định cho Phòng (VD: 2 hoặc 2.5)',
                      isDense: true,
                    ),
                  ),
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Nhắc khi nhân viên làm quá giờ', style: TextStyle(fontSize: 14)),
                subtitle: Text('Mức cảnh báo: ${formatMinutesVi(_s.staffOvertimeMinutes)}', style: const TextStyle(fontSize: 12)),
                value: _s.enableStaffOvertimeAlert,
                onChanged: (v) => setState(() => _s = _s.copyWith(enableStaffOvertimeAlert: v)),
              ),
              if (_s.enableStaffOvertimeAlert)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: TextField(
                    controller: _staffLimitCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Số giờ quy định cho Nhân viên (VD: 2 hoặc 3)',
                      isDense: true,
                    ),
                  ),
                ),
              const SizedBox(height: 4),
              DropdownButtonFormField<String>(
                value: _s.billingRoundingMode,
                decoration: const InputDecoration(
                  labelText: 'Cách tính tiền Phòng',
                  isDense: true,
                ),
                items: const [
                  DropdownMenuItem(value: 'hour', child: Text('Theo giờ (qua giờ tính giờ tiếp theo)')),
                  DropdownMenuItem(value: 'exact', child: Text('Theo phút (qua phút tính phút tiếp theo)')),
                  DropdownMenuItem(value: 'second', child: Text('Theo giây (chính xác từng giây)')),
                  DropdownMenuItem(value: 'block15', child: Text('Làm tròn block 15 phút')),
                  DropdownMenuItem(value: 'block30', child: Text('Làm tròn block 30 phút')),
                  DropdownMenuItem(value: 'min60', child: Text('Tối thiểu 1 giờ, sau đó theo phút')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _s = _s.copyWith(billingRoundingMode: v));
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: _s.staffBillingRoundingMode,
                decoration: const InputDecoration(
                  labelText: 'Cách tính tiền Nhân viên',
                  isDense: true,
                ),
                items: const [
                  DropdownMenuItem(value: 'hour', child: Text('Theo giờ (qua giờ tính giờ tiếp theo)')),
                  DropdownMenuItem(value: 'exact', child: Text('Theo phút (qua phút tính phút tiếp theo)')),
                  DropdownMenuItem(value: 'second', child: Text('Theo giây (chính xác từng giây)')),
                  DropdownMenuItem(value: 'block15', child: Text('Làm tròn block 15 phút')),
                  DropdownMenuItem(value: 'block30', child: Text('Làm tròn block 30 phút')),
                  DropdownMenuItem(value: 'min60', child: Text('Tối thiểu 1 giờ, sau đó theo phút')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _s = _s.copyWith(staffBillingRoundingMode: v));
                },
              ),
            ],
          ),

          // 4. Thermal Printer & Receipt
          _groupCard(
            icon: Icons.print_rounded,
            title: 'Máy in nhiệt & Mẫu hóa đơn',
            children: [
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'bluetooth', icon: Icon(Icons.bluetooth_rounded, size: 17), label: Text('Bluetooth')),
                    ButtonSegment(value: 'lan', icon: Icon(Icons.wifi_rounded, size: 17), label: Text('LAN / Wi-Fi')),
                  ],
                  selected: {_s.printerType},
                  onSelectionChanged: (v) => setState(() => _s = _s.copyWith(printerType: v.first)),
                ),
              ),
              const SizedBox(height: 10),
              if (_s.printerType == 'bluetooth')
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF9FAFB),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE5E7EB)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.print_outlined, size: 20, color: Color(0xFF4B5563)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _s.printerBluetoothName.isEmpty ? 'Chưa chọn máy in Bluetooth' : _s.printerBluetoothName,
                              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                            ),
                            Text(
                              _s.printerBluetoothAddress.isEmpty ? 'Ghép đôi trong Bluetooth trước' : _s.printerBluetoothAddress,
                              style: const TextStyle(fontSize: 11.5, color: Color(0xFF6B7280)),
                            ),
                          ],
                        ),
                      ),
                      FilledButton.tonal(
                        onPressed: _scanningBt ? null : _pickBluetoothPrinter,
                        child: Text(_scanningBt ? 'Đang quét...' : 'Chọn'),
                      ),
                    ],
                  ),
                )
              else
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _lanIpCtrl,
                        decoration: const InputDecoration(labelText: 'IP máy in LAN', isDense: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _lanPortCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Cổng', isDense: true),
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Text('Khổ giấy:', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                  const SizedBox(width: 10),
                  ChoiceChip(
                    label: const Text('58mm'),
                    selected: _s.paperWidthMm == 58,
                    onSelected: (_) => setState(() => _s = _s.copyWith(paperWidthMm: 58)),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('80mm'),
                    selected: _s.paperWidthMm == 80,
                    onSelected: (_) => setState(() => _s = _s.copyWith(paperWidthMm: 80)),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(controller: _shopNameCtrl, decoration: const InputDecoration(labelText: 'Tên quán trên hóa đơn', isDense: true)),
              const SizedBox(height: 8),
              TextField(controller: _shopAddrCtrl, decoration: const InputDecoration(labelText: 'Địa chỉ quán', isDense: true)),
              const SizedBox(height: 8),
              TextField(controller: _shopPhoneCtrl, decoration: const InputDecoration(labelText: 'Số điện thoại quán', isDense: true)),
              const SizedBox(height: 8),
              TextField(controller: _headerCtrl, decoration: const InputDecoration(labelText: 'Tiêu đề hóa đơn', isDense: true)),
              const SizedBox(height: 8),
              TextField(controller: _footerCtrl, decoration: const InputDecoration(labelText: 'Lời cảm ơn chân trang', isDense: true)),
              const SizedBox(height: 6),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('In tiếng Việt không dấu (chuẩn ESC/POS)', style: TextStyle(fontSize: 13.5)),
                value: _s.printAsciiOnly,
                onChanged: (v) => setState(() => _s = _s.copyWith(printAsciiOnly: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Hiển thị chi tiết giờ từng nhân viên', style: TextStyle(fontSize: 13.5)),
                value: _s.showStaffDetailOnReceipt,
                onChanged: (v) => setState(() => _s = _s.copyWith(showStaffDetailOnReceipt: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Tự động mở in hóa đơn sau thanh toán', style: TextStyle(fontSize: 13.5)),
                value: _s.autoPromptPrintAfterCheckout,
                onChanged: (v) => setState(() => _s = _s.copyWith(autoPromptPrintAfterCheckout: v)),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _printingTest ? null : _testPrint,
                      icon: _printingTest
                          ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.print_rounded, size: 17),
                      label: const Text('In thử'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _saveSettings,
                      icon: const Icon(Icons.save_rounded, size: 17),
                      label: const Text('Lưu cài đặt'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}
