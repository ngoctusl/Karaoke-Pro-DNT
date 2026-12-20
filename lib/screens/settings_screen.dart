import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../app_version.dart';
import '../models/models.dart';
import '../services/auth_service.dart';
import '../services/database_service.dart';
import '../services/native_bridge.dart';
import '../services/overtime_monitor.dart';
import '../services/printer_service.dart';
import '../services/settings_service.dart';
import '../services/update_service.dart';
import '../utils/formatters.dart';
import '../widgets/update_dialog.dart';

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
  late TextEditingController _updateRepoCtrl;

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
    _updateRepoCtrl = TextEditingController(text: _s.updateRepo);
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
    _updateRepoCtrl.dispose();
    super.dispose();
  }

  AppSettings _collectForm() {
    final roomHours = double.tryParse(_roomLimitCtrl.text.replaceAll(',', '.').trim()) ?? 2.0;
    final staffHours = double.tryParse(_staffLimitCtrl.text.replaceAll(',', '.').trim()) ?? 2.0;
    final lanPort = int.tryParse(_lanPortCtrl.text.trim()) ?? 9100;
    final repoText = _updateRepoCtrl.text.trim();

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
      updateRepo: repoText.isEmpty ? kDefaultGitHubRepo : repoText,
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

  Future<void> _pickBluetoothPrinter() async {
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
    final jsonText = await DatabaseService.instance.exportFullBackupJson();
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/Karaoke_Pro_DNT_Backup.json');
    await file.writeAsString(jsonText, flush: true);
    await Share.shareXFiles([XFile(file.path)], subject: 'Sao lưu dữ liệu Karaoke Pro - DNT');
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Cài đặt'),
        actions: [
          FilledButton.icon(
            onPressed: _saveSettings,
            icon: const Icon(Icons.save_rounded, size: 18),
            label: const Text('Lưu'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
        children: [
          // 0. App Auto-Update Section
          _sectionTitle('Cập nhật ứng dụng'),
          ValueListenableBuilder<UpdateState>(
            valueListenable: UpdateService.instance.state,
            builder: (ctx, st, _) {
              final isReady = st.status == UpdateStatus.readyToInstall;
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Karaoke Pro - DNT',
                                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                              ),
                              Text(
                                'Phiên bản hiện tại: v$kAppVersion (Build $kAppBuildNumber)',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                          FilledButton.tonalIcon(
                            onPressed: () {
                              if (!isReady && st.status != UpdateStatus.downloading) {
                                final updated = _collectForm();
                                SettingsService.instance.save(updated);
                                UpdateService.instance.checkForUpdates(silent: false);
                              }
                              UpdateDialog.show(context);
                            },
                            icon: Icon(
                              isReady ? Icons.system_update_rounded : Icons.refresh_rounded,
                              size: 18,
                            ),
                            label: Text(isReady ? 'Cài v${st.latestVersion}' : 'Kiểm tra'),
                          ),
                        ],
                      ),
                      const Divider(height: 16),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: const Text('Tự động tải bản cập nhật mới'),
                        subtitle: const Text('Tự tải ngầm khi có bản mới và báo để bạn bấm cài đặt'),
                        value: _s.autoDownloadUpdate,
                        onChanged: (v) => setState(() => _s = _s.copyWith(autoDownloadUpdate: v)),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _updateRepoCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Kho phát hành (owner/repo)',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),

          const SizedBox(height: 20),
          // 1. Account Section
          _sectionTitle('Tài khoản & Dữ liệu'),
          Card(
            child: ListTile(
              leading: CircleAvatar(
                child: Icon(user?.isGoogleAccount == true ? Icons.g_mobiledata_rounded : Icons.person_rounded),
              ),
              title: Text(user?.displayName ?? 'Chưa đăng nhập', style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text(
                '${user?.email ?? ''}\n${user?.isGoogleAccount == true ? 'Tài khoản Google' : 'Chế độ nội bộ trên máy'}',
              ),
              trailing: TextButton(
                onPressed: () async {
                  await AuthService.instance.signOut();
                  if (!mounted) return;
                  Navigator.of(context).pop();
                  widget.onSignedOut();
                },
                child: const Text('Đăng xuất'),
              ),
            ),
          ),
          const SizedBox(height: 6),
          OutlinedButton.icon(
            onPressed: _exportBackup,
            icon: const Icon(Icons.backup_rounded),
            label: const Text('Sao lưu & Chia sẻ dữ liệu (JSON)'),
          ),

          const SizedBox(height: 20),
          // 2. Overtime Alerts Section
          _sectionTitle('Cảnh báo nhắc nhở quá giờ'),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Cảnh báo phòng hoạt động quá giờ'),
            subtitle: Text('Hiện tại: ${formatMinutesVi(_s.roomOvertimeMinutes)}'),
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
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Cảnh báo nhân viên hoạt động quá giờ'),
            subtitle: Text('Hiện tại: ${formatMinutesVi(_s.staffOvertimeMinutes)}'),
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
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),

          const SizedBox(height: 16),
          // 3. Billing Rounding
          _sectionTitle('Cách làm tròn giờ tính tiền'),
          DropdownButtonFormField<String>(
            value: _s.billingRoundingMode,
            decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true),
            items: const [
              DropdownMenuItem(value: 'exact', child: Text('Chính xác theo từng phút')),
              DropdownMenuItem(value: 'block15', child: Text('Làm tròn theo block 15 phút')),
              DropdownMenuItem(value: 'block30', child: Text('Làm tròn theo block 30 phút')),
              DropdownMenuItem(value: 'min60', child: Text('Tối thiểu 1 giờ, sau đó tính từng phút')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _s = _s.copyWith(billingRoundingMode: v));
            },
          ),

          const SizedBox(height: 22),
          // 4. Thermal Printer & Receipt Customization
          _sectionTitle('Máy in nhiệt & Tùy chỉnh hóa đơn'),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'bluetooth', icon: Icon(Icons.bluetooth_rounded), label: Text('Bluetooth')),
              ButtonSegment(value: 'lan', icon: Icon(Icons.wifi_rounded), label: Text('Mạng LAN / Wi-Fi')),
            ],
            selected: {_s.printerType},
            onSelectionChanged: (v) => setState(() => _s = _s.copyWith(printerType: v.first)),
          ),
          const SizedBox(height: 10),
          if (_s.printerType == 'bluetooth')
            Card(
              child: ListTile(
                leading: const Icon(Icons.print_rounded),
                title: Text(
                  _s.printerBluetoothName.isEmpty ? 'Chưa chọn máy in Bluetooth' : _s.printerBluetoothName,
                ),
                subtitle: Text(
                  _s.printerBluetoothAddress.isEmpty
                      ? 'Hãy ghép đôi máy in trong Cài đặt Bluetooth trước'
                      : _s.printerBluetoothAddress,
                ),
                trailing: FilledButton.tonal(
                  onPressed: _scanningBt ? null : _pickBluetoothPrinter,
                  child: Text(_scanningBt ? 'Đang quét...' : 'Chọn máy in'),
                ),
              ),
            )
          else
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _lanIpCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Địa chỉ IP máy in LAN',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _lanPortCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Cổng (9100)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
          const SizedBox(height: 10),
          Row(
            children: [
              const Text('Khổ giấy in nhiệt: ', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(width: 8),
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
          TextField(
            controller: _shopNameCtrl,
            decoration: const InputDecoration(labelText: 'Tên quán trên hóa đơn', border: OutlineInputBorder(), isDense: true),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _shopAddrCtrl,
            decoration: const InputDecoration(labelText: 'Địa chỉ quán', border: OutlineInputBorder(), isDense: true),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _shopPhoneCtrl,
            decoration: const InputDecoration(labelText: 'Số điện thoại quán', border: OutlineInputBorder(), isDense: true),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _headerCtrl,
            decoration: const InputDecoration(labelText: 'Tiêu đề hóa đơn', border: OutlineInputBorder(), isDense: true),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _footerCtrl,
            decoration: const InputDecoration(labelText: 'Lời cảm ơn chân trang', border: OutlineInputBorder(), isDense: true),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('In tiếng Việt không dấu (ESC/POS chuẩn)'),
            subtitle: const Text('Tránh lỗi font trên máy in nhiệt Bluetooth/LAN phổ thông'),
            value: _s.printAsciiOnly,
            onChanged: (v) => setState(() => _s = _s.copyWith(printAsciiOnly: v)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Hiển thị chi tiết giờ từng nhân viên trên hóa đơn'),
            value: _s.showStaffDetailOnReceipt,
            onChanged: (v) => setState(() => _s = _s.copyWith(showStaffDetailOnReceipt: v)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Tự động mở hộp thoại in sau khi thanh toán'),
            value: _s.autoPromptPrintAfterCheckout,
            onChanged: (v) => setState(() => _s = _s.copyWith(autoPromptPrintAfterCheckout: v)),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _printingTest ? null : _testPrint,
                  icon: _printingTest
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.print_rounded),
                  label: const Text('In thử máy in nhiệt'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _saveSettings,
                  icon: const Icon(Icons.save_rounded),
                  label: const Text('Lưu cài đặt'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.bold,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}
