import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import 'admin_vip_screen.dart';
import 'receipt_template_screen.dart';
import 'vip_upgrade_screen.dart';

class SettingsScreen extends StatefulWidget {
  final VoidCallback onSignedOut;
  final bool embedded;

  const SettingsScreen({
    super.key,
    required this.onSignedOut,
    this.embedded = false,
  });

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
  late TextEditingController _priceRoundingCtrl;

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
    _priceRoundingCtrl = TextEditingController(text: _s.priceRoundingStep.toString());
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
    _priceRoundingCtrl.dispose();
    super.dispose();
  }

  AppSettings _collectForm() {
    final roomHours = double.tryParse(_roomLimitCtrl.text.replaceAll(',', '.').trim()) ?? 2.0;
    final staffHours = double.tryParse(_staffLimitCtrl.text.replaceAll(',', '.').trim()) ?? 2.0;
    final lanPort = int.tryParse(_lanPortCtrl.text.trim()) ?? 9100;
    final parsedStep = parseVndInput(_priceRoundingCtrl.text).round();
    final safeStep = parsedStep < 1000 ? 1000 : parsedStep.clamp(1000, 1000000);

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
      priceRoundingStep: safeStep,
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
    if (!VipService.instance.state.value.isVip) {
      await VipUpgradeScreen.show(
        context,
        reason: 'Tính năng đồng bộ & sao lưu Google Drive yêu cầu gói VIP.',
      );
      return;
    }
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
    if (!VipService.instance.state.value.isVip) {
      await VipUpgradeScreen.show(
        context,
        reason: 'Tính năng khôi phục dữ liệu từ Google Drive yêu cầu gói VIP.',
      );
      return;
    }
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

  static bool _looksLikePrinter(PairedBluetoothDevice d) {
    if (d.isImagingDevice) return true;
    if (d.isAudioDevice) return false;
    final n = d.name.toLowerCase();
    const keywords = [
      'pos-', 'pos58', 'pos80', 'xp-', 'xprinter', 'rpp', 'pt-', 'mtp-',
      'printer', 'thermal', 'hprt', 'sunmi', 'bixolon', 'epson', 'k58', 'k80',
      'gprinter', 'gp-', 'zywell', 'rongta', 'sewoo', 'zjiang', 'zj-',
    ];
    return keywords.any((k) => n.contains(k));
  }

  Future<void> _scanLanPrinters() async {
    if (!VipService.instance.state.value.isVip) {
      await VipUpgradeScreen.show(
        context,
        reason: 'Tính năng quét và kết nối máy in nhiệt Wi-Fi / LAN yêu cầu gói VIP.',
      );
      return;
    }

    final port = int.tryParse(_lanPortCtrl.text.trim()) ?? 9100;
    double progress = 0;
    bool scanning = true;
    String? scanError;
    final foundIps = <String>[];

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      builder: (ctx) {
        bool started = false;
        return StatefulBuilder(
          builder: (ctx, setSheet) {
            Future<void> runScan() async {
              setSheet(() {
                scanning = true;
                progress = 0;
                scanError = null;
                foundIps.clear();
              });
              try {
                await PrinterService.instance.scanLanPrinters(
                  port: port,
                  onProgress: (p) {
                    if (ctx.mounted) setSheet(() => progress = p);
                  },
                  onFound: (ip) {
                    if (ctx.mounted && !foundIps.contains(ip)) {
                      setSheet(() => foundIps.add(ip));
                    }
                  },
                );
              } catch (e) {
                if (ctx.mounted) {
                  setSheet(() => scanError = e.toString().replaceFirst('Exception: ', ''));
                }
              } finally {
                if (ctx.mounted) setSheet(() => scanning = false);
              }
            }

            if (!started) {
              started = true;
              Future<void>.microtask(runScan);
            }

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.wifi_find_rounded, color: Color(0xFF4F46E5)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Dò máy in Wi-Fi / LAN (cổng $port)',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Quét lại',
                          onPressed: scanning ? null : runScan,
                          icon: const Icon(Icons.refresh_rounded),
                        ),
                      ],
                    ),
                    if (scanning) ...[
                      const SizedBox(height: 8),
                      LinearProgressIndicator(value: progress > 0 ? progress : null),
                      const SizedBox(height: 6),
                      Text(
                        'Đang quét mạng Wi-Fi hiện tại (${(progress * 100).round()}%)...',
                        style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                      ),
                    ],
                    if (scanError != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFFECACA)),
                        ),
                        child: Text(scanError!, style: const TextStyle(fontSize: 12.5, color: Color(0xFFB91C1C))),
                      ),
                    ],
                    const SizedBox(height: 10),
                    if (!scanning && scanError == null && foundIps.isEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF9FAFB),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE5E7EB)),
                        ),
                        child: Text(
                          'Không tìm thấy máy in nào đang mở cổng $port trên mạng Wi-Fi này.\nHãy kiểm tra máy in đã bật nguồn, cắm dây LAN/kết nối cùng Wi-Fi với điện thoại chưa.',
                          style: const TextStyle(fontSize: 12.5, color: Color(0xFF4B5563), height: 1.4),
                        ),
                      )
                    else if (foundIps.isNotEmpty)
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 280),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: foundIps.length,
                          separatorBuilder: (_, __) => const Divider(height: 1, color: Color(0xFFF3F4F6)),
                          itemBuilder: (_, i) {
                            final ip = foundIps[i];
                            final isCurrent = ip == _lanIpCtrl.text.trim();
                            return ListTile(
                              contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                              leading: CircleAvatar(
                                backgroundColor: isCurrent ? const Color(0xFFDCFCE7) : const Color(0xFFEEF2FF),
                                child: Icon(
                                  isCurrent ? Icons.check_rounded : Icons.print_rounded,
                                  color: isCurrent ? const Color(0xFF15803D) : const Color(0xFF4F46E5),
                                ),
                              ),
                              title: Text(ip, style: const TextStyle(fontWeight: FontWeight.w700)),
                              subtitle: Text('Máy in LAN/Wi-Fi • Cổng $port', style: const TextStyle(fontSize: 12)),
                              trailing: isCurrent
                                  ? const Text('Đang dùng', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF15803D)))
                                  : const Icon(Icons.chevron_right_rounded),
                              onTap: () {
                                setState(() {
                                  _lanIpCtrl.text = ip;
                                  _s = _s.copyWith(printerLanIp: ip, printerLanPort: port);
                                });
                                Navigator.of(ctx).pop();
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('Đã chọn máy in Wi-Fi: $ip:$port')),
                                );
                              },
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _pickBluetoothPrinter() async {
    if (!VipService.instance.state.value.isVip) {
      await VipUpgradeScreen.show(
        context,
        reason: 'Tính năng kết nối và sử dụng máy in nhiệt yêu cầu gói VIP.',
      );
      return;
    }

    Future<List<PairedBluetoothDevice>?> loadDevices() async {
      setState(() => _scanningBt = true);
      try {
        final devices = await NativeBridge.getPairedBluetoothDevices();
        devices.sort((a, b) {
          final aCurrent = a.address == _s.printerBluetoothAddress ? 0 : 1;
          final bCurrent = b.address == _s.printerBluetoothAddress ? 0 : 1;
          if (aCurrent != bCurrent) return aCurrent.compareTo(bCurrent);
          final aPrn = _looksLikePrinter(a) ? 0 : 1;
          final bPrn = _looksLikePrinter(b) ? 0 : 1;
          if (aPrn != bPrn) return aPrn.compareTo(bPrn);
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
        return devices;
      } catch (e) {
        if (!mounted) return null;
        final msg = e.toString().replaceFirst('PlatformException', '').trim();
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.bluetooth_disabled_rounded, color: Color(0xFFD97706)),
                SizedBox(width: 8),
                Expanded(child: Text('Không đọc được Bluetooth', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold))),
              ],
            ),
            content: Text(
              msg.contains('BLUETOOTH_OFF') || msg.toLowerCase().contains('tắt')
                  ? 'Bluetooth đang tắt. Hãy bật Bluetooth và ghép đôi với máy in nhiệt trước khi chọn.'
                  : msg.contains('PERMISSION_DENIED') || msg.toLowerCase().contains('quyền')
                      ? 'Ứng dụng chưa có quyền Bluetooth. Hãy cấp quyền Thiết bị lân cận rồi bấm chọn lại.'
                      : 'Chưa thể đọc danh sách máy in Bluetooth.\n($msg)',
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Đóng')),
              FilledButton.icon(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  NativeBridge.openBluetoothSettings();
                },
                icon: const Icon(Icons.settings_bluetooth_rounded, size: 18),
                label: const Text('Mở Bluetooth'),
              ),
            ],
          ),
        );
        return null;
      } finally {
        if (mounted) setState(() => _scanningBt = false);
      }
    }

    var devices = await loadDevices();
    if (!mounted || devices == null) return;

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.72),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 10, 8),
                  child: Row(
                    children: [
                      const Icon(Icons.print_rounded, color: Color(0xFF4F46E5)),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Chọn máy in nhiệt Bluetooth',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16.5),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Làm mới danh sách',
                        icon: const Icon(Icons.refresh_rounded, size: 21),
                        onPressed: () async {
                          final refreshed = await loadDevices();
                          if (refreshed != null && ctx.mounted) {
                            setSheet(() => devices = refreshed);
                          }
                        },
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                if (devices!.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Column(
                      children: [
                        Icon(Icons.bluetooth_searching_rounded, size: 42, color: Color(0xFF9CA3AF)),
                        SizedBox(height: 10),
                        Text(
                          'Chưa có máy in nào được ghép đôi',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'Bấm "Mở Bluetooth" bên dưới để kết nối máy in (mã PIN thường là 0000 hoặc 1234), sau đó quay lại bấm Làm mới.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12.5, color: Color(0xFF6B7280)),
                        ),
                      ],
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: devices!.length,
                      separatorBuilder: (_, __) => const Divider(height: 1, color: Color(0xFFF3F4F6)),
                      itemBuilder: (_, i) {
                        final d = devices![i];
                        final isSelected = d.address == _s.printerBluetoothAddress;
                        final isLikely = _looksLikePrinter(d);
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundColor: isSelected
                                ? const Color(0xFFDCFCE7)
                                : isLikely
                                    ? const Color(0xFFEEF2FF)
                                    : const Color(0xFFF3F4F6),
                            child: Icon(
                              isSelected ? Icons.check_rounded : Icons.print_rounded,
                              color: isSelected
                                  ? const Color(0xFF15803D)
                                  : isLikely
                                      ? const Color(0xFF4F46E5)
                                      : const Color(0xFF6B7280),
                              size: 20,
                            ),
                          ),
                          title: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  d.name,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: isSelected || isLikely ? FontWeight.w700 : FontWeight.w500,
                                    fontSize: 14.5,
                                  ),
                                ),
                              ),
                              if (isLikely && !isSelected) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEEF2FF),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Text(
                                    'Gợi ý máy in',
                                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF4F46E5)),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          subtitle: Text(
                            isSelected ? '${d.address} • Đang chọn' : d.address,
                            style: TextStyle(
                              fontSize: 12,
                              color: isSelected ? const Color(0xFF15803D) : const Color(0xFF6B7280),
                            ),
                          ),
                          trailing: isSelected
                              ? const Text('Đang dùng', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFF15803D)))
                              : null,
                          onTap: () async {
                            Navigator.of(ctx).pop();
                            setState(() {
                              _s = _s.copyWith(
                                printerBluetoothName: d.name,
                                printerBluetoothAddress: d.address,
                              );
                            });
                            await _saveSettings();
                          },
                        );
                      },
                    ),
                  ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                  child: Row(
                    children: [
                      if (_s.printerBluetoothAddress.isNotEmpty) ...[
                        TextButton.icon(
                          onPressed: () async {
                            Navigator.of(ctx).pop();
                            setState(() {
                              _s = _s.copyWith(
                                printerBluetoothName: '',
                                printerBluetoothAddress: '',
                              );
                            });
                            await _saveSettings();
                          },
                          icon: const Icon(Icons.link_off_rounded, size: 17, color: Color(0xFFDC2626)),
                          label: const Text('Bỏ chọn', style: TextStyle(color: Color(0xFFDC2626))),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => NativeBridge.openBluetoothSettings(),
                          icon: const Icon(Icons.settings_bluetooth_rounded, size: 17),
                          label: const Text('Mở cài đặt Bluetooth'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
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
    final listView = ListView(
        padding: EdgeInsets.fromLTRB(14, 12, 14, widget.embedded ? 88 : 36),
        children: [
          // 1. Account & Google Drive Sync (Top)
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                initiallyExpanded: false,
                tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                leading: CircleAvatar(
                  radius: 20,
                  backgroundColor: const Color(0xFF4F46E5).withAlpha(24),
                  child: (user?.photoUrl != null && user!.photoUrl!.trim().isNotEmpty)
                      ? ClipOval(
                          child: Image.network(
                            user.photoUrl!.trim(),
                            width: 40,
                            height: 40,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Icon(
                              user.isGoogleAccount ? Icons.g_mobiledata_rounded : Icons.person_rounded,
                              color: const Color(0xFF4F46E5),
                            ),
                          ),
                        )
                      : Icon(
                          user?.isGoogleAccount == true ? Icons.g_mobiledata_rounded : Icons.person_rounded,
                          color: const Color(0xFF4F46E5),
                        ),
                ),
                title: const Text(
                  'Tài khoản & Đồng bộ Drive',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold, color: Color(0xFF111827)),
                ),
                subtitle: Text(
                  user?.email ?? 'Chưa đăng nhập',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                ),
                children: [
                  const Divider(height: 12, color: Color(0xFFF3F4F6)),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user?.displayName ?? 'Chưa đăng nhập',
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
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
                          if (!widget.embedded) {
                            Navigator.of(context).pop();
                          }
                          widget.onSignedOut();
                        },
                        child: const Text('Đăng xuất'),
                      ),
                    ],
                  ),
                  const Divider(height: 16, color: Color(0xFFF3F4F6)),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('Tự động sao lưu lên Google Drive', style: TextStyle(fontSize: 13.5)),
                    subtitle: const Text('Lưu tự động sau mỗi lần thanh toán hoặc sửa danh mục', style: TextStyle(fontSize: 12)),
                    value: _s.autoBackupGoogleDrive,
                    onChanged: (v) => setState(() => _s = _s.copyWith(autoBackupGoogleDrive: v)),
                  ),
                  ValueListenableBuilder<DateTime?>(
                    valueListenable: DriveSyncService.instance.lastSyncTime,
                    builder: (_, lastSync, __) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          lastSync == null
                              ? 'Trạng thái: Chưa đồng bộ lên Drive'
                              : 'Đồng bộ gần nhất: ${formatDateTime(lastSync)}',
                          style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                        ),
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
            ),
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
                  if (vip.isOwner) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () => AdminVipScreen.show(context),
                        icon: const Icon(Icons.admin_panel_settings_rounded, size: 18),
                        label: const Text('Quản trị VIP thủ công (Khóa màn hình)'),
                      ),
                    ),
                  ],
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
              const SizedBox(height: 8),
              const Text(
                'Áp dụng cho Phòng & Nhân viên có đơn vị tính là "giờ". Các mục chọn đơn vị "lượt", "phút" hoặc "block" trong Danh mục sẽ tính trực tiếp theo đúng đơn vị đó.',
                style: TextStyle(fontSize: 11.5, color: Color(0xFF6B7280)),
              ),
              const Divider(height: 22),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Cho phép sửa giờ phòng & nhân viên',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'Cho phép chỉnh giờ vào phòng, giờ vào/ra nhân viên và giờ chốt thanh toán',
                  style: TextStyle(fontSize: 12),
                ),
                value: _s.allowEditSessionTime,
                onChanged: (v) => setState(() => _s = _s.copyWith(allowEditSessionTime: v)),
              ),
              const Divider(height: 16),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Làm tròn tiền thanh toán (tối thiểu 1.000đ)',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  _s.enablePriceRounding
                      ? 'Đang làm tròn theo bội số ${formatVnd(_s.priceRoundingStep < 1000 ? 1000 : _s.priceRoundingStep)}'
                      : 'Đang tắt: tính chính xác từng đồng (nhảy mượt theo phút/giây)',
                  style: const TextStyle(fontSize: 12),
                ),
                value: _s.enablePriceRounding,
                onChanged: (v) => setState(() => _s = _s.copyWith(enablePriceRounding: v)),
              ),
              if (_s.enablePriceRounding) ...[
                const SizedBox(height: 6),
                TextField(
                  controller: _priceRoundingCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Mức làm tròn (VNĐ, tối thiểu 1.000)',
                    helperText: 'Ví dụ: 1000, 2000, 5000, 10000',
                    isDense: true,
                  ),
                  onChanged: (val) {
                    final parsed = parseVndInput(val).round();
                    if (parsed >= 1000) {
                      setState(() => _s = _s.copyWith(priceRoundingStep: parsed.clamp(1000, 1000000)));
                    }
                  },
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [1000, 2000, 5000, 10000].map((step) {
                    final selected = _s.priceRoundingStep == step;
                    return ChoiceChip(
                      label: Text(formatVnd(step)),
                      selected: selected,
                      onSelected: (_) {
                        setState(() {
                          _s = _s.copyWith(priceRoundingStep: step);
                          _priceRoundingCtrl.text = step.toString();
                        });
                      },
                    );
                  }).toList(),
                ),
              ],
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
                    color: _s.printerBluetoothAddress.isNotEmpty ? const Color(0xFFF0FDF4) : const Color(0xFFF9FAFB),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _s.printerBluetoothAddress.isNotEmpty ? const Color(0xFFBBF7D0) : const Color(0xFFE5E7EB),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _s.printerBluetoothAddress.isNotEmpty ? Icons.print_rounded : Icons.print_outlined,
                        size: 21,
                        color: _s.printerBluetoothAddress.isNotEmpty ? const Color(0xFF15803D) : const Color(0xFF4B5563),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _s.printerBluetoothName.isEmpty ? 'Chưa chọn máy in Bluetooth' : _s.printerBluetoothName,
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                            ),
                            Text(
                              _s.printerBluetoothAddress.isEmpty
                                  ? 'Ghép đôi trong Bluetooth rồi bấm Chọn'
                                  : 'Đã chọn • ${_s.printerBluetoothAddress}',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: _s.printerBluetoothAddress.isNotEmpty ? const Color(0xFF15803D) : const Color(0xFF6B7280),
                              ),
                            ),
                          ],
                        ),
                      ),
                      FilledButton.tonal(
                        onPressed: _scanningBt ? null : _pickBluetoothPrinter,
                        child: Text(
                          _scanningBt
                              ? 'Đang quét...'
                              : VipService.instance.state.value.isVip
                                  ? (_s.printerBluetoothAddress.isEmpty ? 'Chọn' : 'Đổi')
                                  : 'VIP',
                        ),
                      ),
                    ],
                  ),
                )
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: _lanIpCtrl,
                            decoration: const InputDecoration(
                              labelText: 'IP máy in LAN',
                              hintText: '192.168.1.200',
                              isDense: true,
                            ),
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
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.tonalIcon(
                        onPressed: _scanLanPrinters,
                        icon: const Icon(Icons.wifi_find_rounded, size: 18),
                        label: Text(
                          VipService.instance.state.value.isVip
                              ? 'Quét tìm máy in Wi-Fi / LAN'
                              : 'Quét tìm máy in Wi-Fi / LAN (VIP)',
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Cổng mặc định thường là 9100 (Xprinter / Epson / HPRT). Điện thoại và máy in cần chung Wi-Fi.',
                      style: TextStyle(fontSize: 11, color: Color(0xFF6B7280)),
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
              const SizedBox(height: 6),
              DropdownButtonFormField<String>(
                value: const ['detail', 'masked_detail', 'summary', 'merge_room', 'merge_surcharge'].contains(_s.receiptStaffDisplayMode)
                    ? _s.receiptStaffDisplayMode
                    : 'detail',
                decoration: const InputDecoration(
                  labelText: 'Hiển thị mục Nhân viên trên hóa đơn',
                  isDense: true,
                ),
                items: const [
                  DropdownMenuItem(value: 'detail', child: Text('Chi tiết tên & giờ từng NV')),
                  DropdownMenuItem(value: 'masked_detail', child: Text('Giữ giờ riêng, ẩn tên NV (đổi tên dịch vụ)')),
                  DropdownMenuItem(value: 'summary', child: Text('Gộp chung 1 dòng (ẩn tên & giờ)')),
                  DropdownMenuItem(value: 'merge_room', child: Text('Gộp chung vào Tiền phòng (ẩn hoàn toàn)')),
                  DropdownMenuItem(value: 'merge_surcharge', child: Text('Gộp vào Phụ thu cuối hóa đơn')),
                ],
                onChanged: (v) {
                  if (v != null) {
                    setState(() => _s = _s.copyWith(
                          receiptStaffDisplayMode: v,
                          showStaffDetailOnReceipt: v == 'detail',
                        ));
                  }
                },
              ),
              const SizedBox(height: 4),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Tự động mở in hóa đơn sau thanh toán', style: TextStyle(fontSize: 13.5)),
                value: _s.autoPromptPrintAfterCheckout,
                onChanged: (v) => setState(() => _s = _s.copyWith(autoPromptPrintAfterCheckout: v)),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  onPressed: () async {
                    final draft = _collectForm();
                    final updated = await ReceiptTemplateScreen.show(context, draft);
                    if (updated != null && mounted) {
                      setState(() {
                        _s = updated;
                        _shopNameCtrl.text = updated.shopName;
                        _shopAddrCtrl.text = updated.shopAddress;
                        _shopPhoneCtrl.text = updated.shopPhone;
                        _headerCtrl.text = updated.receiptHeader;
                        _footerCtrl.text = updated.receiptFooter;
                      });
                    }
                  },
                  icon: const Icon(Icons.receipt_long_rounded, size: 18),
                  label: const Text('Tùy chỉnh mẫu hóa đơn nâng cao & Xem trước'),
                ),
              ),
              const SizedBox(height: 8),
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
                  if (!widget.embedded) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _saveSettings,
                        icon: const Icon(Icons.save_rounded, size: 17),
                        label: const Text('Lưu cài đặt'),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),

          // 6. Redesigned App Version & Zalo Contact Footer
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.asset(
                        'assets/icon/app_icon.png',
                        width: 38,
                        height: 38,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Karaoke Pro - DNT',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF111827),
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Phiên bản hiện tại v$kAppVersion',
                            style: TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEEF2FF),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: const Text(
                        'v$kAppVersion',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF4F46E5),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ValueListenableBuilder<bool>(
                  valueListenable: UpdateService.instance.autoDownloadEnabled,
                  builder: (context, autoDl, _) => SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text(
                      'Tự động tải phiên bản mới',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      'Tự tải sẵn bản cập nhật ở nền và nhắc bạn ấn nút Cập nhật để cài đặt',
                      style: TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                    ),
                    value: autoDl,
                    onChanged: (val) => UpdateService.instance.setAutoDownloadEnabled(val),
                  ),
                ),
                const SizedBox(height: 8),
                ValueListenableBuilder<AppUpdateDownloadState>(
                  valueListenable: UpdateService.instance.downloadState,
                  builder: (context, upd, _) {
                    final isChecking = upd.status == UpdateStatus.checking;
                    final isDl = upd.isDownloading;
                    final isReady = upd.isReady;
                    final pct = (upd.progress * 100).round();
                    return SizedBox(
                      width: double.infinity,
                      child: FilledButton.tonalIcon(
                        onPressed: isChecking
                            ? null
                            : () async {
                                if (isDl || isReady) {
                                  if (context.mounted) {
                                    await UpdateDialog.show(context);
                                  }
                                  return;
                                }
                                final hasUpdate = await UpdateService.instance.checkForUpdates(silent: false);
                                if (!context.mounted) return;
                                final cur = UpdateService.instance.downloadState.value;
                                if (hasUpdate || cur.hasUpdate) {
                                  await UpdateDialog.show(context);
                                } else if (cur.status == UpdateStatus.error) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(cur.errorMessage ?? 'Không thể kiểm tra phiên bản mới.'),
                                    ),
                                  );
                                } else {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Bạn đang ở phiên bản mới nhất (v$kAppVersion).'),
                                    ),
                                  );
                                }
                              },
                        icon: isChecking
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Icon(
                                isReady
                                    ? Icons.install_mobile_rounded
                                    : isDl
                                        ? Icons.downloading_rounded
                                        : Icons.system_update_rounded,
                                size: 18,
                              ),
                        label: Text(
                          isChecking
                              ? 'Đang kiểm tra phiên bản mới...'
                              : isReady
                                  ? 'Cài đặt ngay bản v${upd.latestVersion ?? ""}'
                                  : isDl
                                      ? 'Đang tải bản mới ($pct%) — Chạm để xem'
                                      : 'Kiểm tra phiên bản mới',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    );
                  },
                ),
                const Divider(height: 20, color: Color(0xFFF3F4F6)),
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: const Color(0xFFEFF6FF),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.support_agent_rounded, size: 19, color: Color(0xFF1D4ED8)),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Zalo hỗ trợ',
                            style: TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                          ),
                          Text(
                            '0345511996',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF111827),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Sao chép số Zalo',
                      onPressed: () {
                        Clipboard.setData(const ClipboardData(text: '0345511996'));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Đã sao chép số Zalo: 0345511996')),
                        );
                      },
                      icon: const Icon(Icons.copy_rounded, size: 18, color: Color(0xFF4F46E5)),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        try {
                          await NativeBridge.openExternalUrl('https://zalo.me/0345511996');
                        } catch (_) {
                          Clipboard.setData(const ClipboardData(text: '0345511996'));
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Đã sao chép số Zalo: 0345511996')),
                            );
                          }
                        }
                      },
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(Icons.chat_rounded, size: 16),
                      label: const Text('Mở Zalo', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      );

    if (widget.embedded) {
      return Stack(
        children: [
          listView,
          Positioned(
            right: 16,
            bottom: 16,
            child: FloatingActionButton.extended(
              heroTag: 'save_settings_fab',
              onPressed: _saveSettings,
              icon: const Icon(Icons.save_rounded, size: 18),
              label: const Text('Lưu cài đặt'),
            ),
          ),
        ],
      );
    }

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
      body: listView,
    );
  }
}
