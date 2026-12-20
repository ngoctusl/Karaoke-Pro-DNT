import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../services/native_bridge.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/auth_service.dart';
import '../services/vip_service.dart';
import '../utils/formatters.dart';

class VipUpgradeScreen extends StatefulWidget {
  final String? reasonMessage;

  const VipUpgradeScreen({super.key, this.reasonMessage});

  static Future<bool?> show(BuildContext context, {String? reason}) {
    return Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => VipUpgradeScreen(reasonMessage: reason),
      ),
    );
  }

  @override
  State<VipUpgradeScreen> createState() => _VipUpgradeScreenState();
}

class _VipUpgradeScreenState extends State<VipUpgradeScreen> {
  String _selectedPlan = 'yearly';
  VipOrder? _activeOrder;
  bool _creatingOrder = false;
  bool _checkingNow = false;
  bool _savingQr = false;
  bool _sharingQr = false;
  String? _error;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    VipService.instance.refreshStatus(silent: true);
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _startOrder() async {
    setState(() {
      _creatingOrder = true;
      _error = null;
    });
    try {
      final order = await VipService.instance.createOrder(_selectedPlan);
      if (!mounted) return;
      setState(() {
        _activeOrder = order;
        _creatingOrder = false;
      });
      _startPolling(order.code);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _creatingOrder = false;
        _error = 'Không tạo được mã QR. Vui lòng kiểm tra kết nối mạng và thử lại.\n($e)';
      });
    }
  }

  Future<Uint8List> _downloadQrBytes(String url) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      final req = await client.getUrl(Uri.parse(url));
      final resp = await req.close();
      if (resp.statusCode != 200) {
        throw Exception('Không tải được ảnh QR (mã ${resp.statusCode}).');
      }
      final chunks = <int>[];
      await for (final c in resp) {
        chunks.addAll(c);
      }
      return Uint8List.fromList(chunks);
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _saveQrToGallery(VipOrder order) async {
    if (_savingQr) return;
    setState(() => _savingQr = true);
    try {
      final bytes = await _downloadQrBytes(order.qrUrl);
      final savedPath = await NativeBridge.saveImageToGallery('VietQR_${order.code}.png', bytes);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Đã lưu ảnh mã QR vào thư viện ($savedPath)! Bạn mở app ngân hàng và chọn ảnh để quét nhé.'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Lỗi lưu ảnh QR: $e'),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _savingQr = false);
    }
  }

  Future<void> _shareQrImage(VipOrder order) async {
    if (_sharingQr) return;
    setState(() => _sharingQr = true);
    try {
      final bytes = await _downloadQrBytes(order.qrUrl);
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/VietQR_${order.code}.png');
      await file.writeAsBytes(bytes, flush: true);
      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'image/png')],
        text: 'Thanh toán ${order.planLabel} Karaoke Pro - DNT • ${formatVnd(order.amount)} • Nội dung: ${order.code}',
        subject: 'Mã VietQR ${order.code}',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Lỗi chia sẻ ảnh QR: $e'),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _sharingQr = false);
    }
  }

  String _buildVietQrDeeplink(VipOrder order, {String? appId}) {
    final params = <String, String>{
      if (appId != null && appId.isNotEmpty) 'app': appId,
      'ba': '${order.accountNumber}@mb',
      'am': order.amount.toString(),
      'tn': order.code,
      if (order.accountName.trim().isNotEmpty) 'bn': order.accountName.trim(),
      'url': 'https://karaoke-pro-vip.ngoctuk50.workers.dev',
    };
    return Uri.https('dl.vietqr.io', '/pay', params).toString();
  }

  Future<void> _openWalletWithSavedQr(VipOrder order, _BankAppOption bank) async {
    bool saved = false;
    try {
      final bytes = await _downloadQrBytes(order.qrUrl);
      await NativeBridge.saveImageToGallery('VietQR_${order.code}.png', bytes);
      saved = true;
    } catch (_) {
      // Proceed to launch wallet even if gallery save fails
    }
    final launched = await NativeBridge.launchAppPackages(bank.packages);
    if (!mounted) return;
    if (launched) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            saved
                ? 'Đã lưu mã QR vào thư viện! Đang mở ${bank.name} — bạn chọn Quét mã → Chọn ảnh từ thư viện nhé.'
                : 'Đang mở ${bank.name}. Bạn hãy quét mã QR hoặc nhập đúng nội dung ${order.code}.',
          ),
          duration: const Duration(seconds: 5),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            saved
                ? 'Đã lưu ảnh QR vào thư viện. Bạn hãy mở ${bank.name} và chọn ảnh QR để quét nhé.'
                : 'Không mở được ${bank.name}. Bạn hãy dùng nút "Lưu ảnh QR" hoặc "Chia sẻ QR" nhé.',
          ),
          backgroundColor: saved ? null : Theme.of(context).colorScheme.error,
        ),
      );
    }
  }

  Future<void> _openBankApp(VipOrder order, _BankAppOption bank) async {
    // Only the 5 official VietQR Android Autofill banks (MB, VietinBank, BIDV, ACB, OCB)
    // jump straight to the pre-filled transfer confirmation screen via dl.vietqr.io.
    // All other banks & e-wallets save the VietQR image to Gallery and launch the app directly!
    if (!bank.supportsAutofill) {
      await _openWalletWithSavedQr(order, bank);
      return;
    }
    final link = _buildVietQrDeeplink(order, appId: bank.appId);
    try {
      await NativeBridge.openExternalUrl(link);
    } catch (_) {
      await _openWalletWithSavedQr(order, bank);
    }
  }

  Future<void> _showBankPickerSheet(VipOrder order) async {
    final allPackages = _kBankAppOptions.expand((b) => b.packages).toSet().toList();
    final installedSet = (await NativeBridge.getInstalledPackages(allPackages)).toSet();
    final installedApps = _kBankAppOptions
        .where((b) => b.packages.any(installedSet.contains))
        .toList();
    if (!mounted) return;

    final genericLink = _buildVietQrDeeplink(order);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Chọn app ngân hàng / ví trên máy',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  'Số tiền ${formatVnd(order.amount)} • Nội dung: ${order.code}',
                  style: const TextStyle(fontSize: 12.5, color: Color(0xFF6B7280)),
                ),
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFFECACA)),
                  ),
                  child: const Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.warning_amber_rounded, color: Color(0xFFDC2626), size: 17),
                      SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Không sửa hoặc xóa nội dung chuyển khoản để VIP tự kích hoạt ngay.',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF991B1B),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                if (installedApps.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF9FAFB),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE5E7EB)),
                    ),
                    child: const Text(
                      'Không tìm thấy app ngân hàng hoặc ví điện tử trên máy này. Bạn hãy dùng nút "Lưu ảnh QR", "Chia sẻ QR" hoặc sao chép link thanh toán bên dưới.',
                      style: TextStyle(fontSize: 12.5, color: Color(0xFF4B5563), height: 1.4),
                    ),
                  )
                else
                  Flexible(
                    child: GridView.builder(
                      shrinkWrap: true,
                      itemCount: installedApps.length,
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                        childAspectRatio: 2.15,
                      ),
                      itemBuilder: (_, i) {
                        final bank = installedApps[i];
                        return InkWell(
                          onTap: () {
                            Navigator.of(ctx).pop();
                            _openBankApp(order, bank);
                          },
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                            decoration: BoxDecoration(
                              color: bank.supportsAutofill
                                  ? const Color(0xFFECFDF5)
                                  : (bank.isWallet ? const Color(0xFFF5F3FF) : const Color(0xFFF9FAFB)),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: bank.supportsAutofill
                                    ? const Color(0xFFA7F3D0)
                                    : (bank.isWallet ? const Color(0xFFDDD6FE) : const Color(0xFFE5E7EB)),
                              ),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  bank.shortName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13,
                                    color: bank.supportsAutofill
                                        ? const Color(0xFF065F46)
                                        : (bank.isWallet ? const Color(0xFF5B21B6) : const Color(0xFF1F2937)),
                                  ),
                                ),
                                Text(
                                  bank.supportsAutofill
                                      ? 'Tự điền sẵn'
                                      : (bank.isWallet ? 'Lưu QR & mở ví' : 'Lưu QR & mở app'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: bank.supportsAutofill ? FontWeight.w700 : FontWeight.normal,
                                    color: bank.supportsAutofill
                                        ? const Color(0xFF059669)
                                        : (bank.isWallet ? const Color(0xFF7C3AED) : const Color(0xFF6B7280)),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _copy('link thanh toán VietQR', genericLink);
                    },
                    icon: const Icon(Icons.link_rounded, size: 18),
                    label: const Text('Sao chép link thanh toán VietQR'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _startPolling(String code) {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
      final paid = await VipService.instance.checkOrderPaid(code);
      if (paid && mounted) {
        _pollTimer?.cancel();
        _onPaidSuccess();
      }
    });
  }

  Future<void> _manualCheck() async {
    final order = _activeOrder;
    if (order == null || _checkingNow) return;
    setState(() => _checkingNow = true);
    final paid = await VipService.instance.checkOrderPaid(order.code);
    if (!mounted) return;
    setState(() => _checkingNow = false);
    if (paid) {
      _pollTimer?.cancel();
      _onPaidSuccess();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Chưa ghi nhận chuyển khoản. Hệ thống vẫn đang tự động kiểm tra mỗi 3 giây...'),
        ),
      );
    }
  }

  Future<void> _onPaidSuccess() async {
    final st = VipService.instance.state.value;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.verified_rounded, color: Color(0xFF059669), size: 28),
            SizedBox(width: 8),
            Expanded(child: Text('Nâng cấp VIP thành công!')),
          ],
        ),
        content: Text(
          'Tài khoản ${AuthService.instance.currentUser?.email ?? ""} đã được kích hoạt ${st.planTitle}.\n'
          '${st.expiresAt != null ? "Hạn sử dụng đến: ${formatDate(st.expiresAt!)}\n" : ""}'
          'Bạn đã có thể thêm không giới hạn phòng hát và nhân viên!',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Bắt đầu sử dụng'),
          ),
        ],
      ),
    );
    if (mounted) Navigator.of(context).pop(true);
  }

  void _copy(String label, String value) {
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Đã sao chép $label: $value'), duration: const Duration(seconds: 1)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Nâng cấp VIP', style: TextStyle(fontWeight: FontWeight.w800)),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: Color(0xFFE5E7EB)),
        ),
      ),
      body: ValueListenableBuilder<VipState>(
        valueListenable: VipService.instance.state,
        builder: (context, vip, _) {
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // Status Hero Card
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: vip.isVip
                        ? const [Color(0xFF059669), Color(0xFF10B981)]
                        : const [Color(0xFF4F46E5), Color(0xFF7C3AED)],
                  ),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          vip.isVip ? Icons.workspace_premium_rounded : Icons.star_outline_rounded,
                          color: Colors.amberAccent,
                          size: 28,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            vip.planTitle,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      user?.email ?? '',
                      style: TextStyle(color: Colors.white.withAlpha(220), fontSize: 13),
                    ),
                    if (vip.isVip && !vip.isOwner && vip.expiresAt != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Hạn dùng đến ${formatDate(vip.expiresAt!)} (còn ${vip.daysLeft} ngày)',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13),
                      ),
                    ] else if (!vip.isVip) ...[
                      const SizedBox(height: 8),
                      Text(
                        widget.reasonMessage ??
                            'Bản miễn phí giới hạn tối đa $kFreeMaxRooms phòng hát và $kFreeMaxStaff nhân viên.',
                        style: const TextStyle(color: Colors.white, fontSize: 13),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),

              if (vip.isOwner) ...[
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFE5E7EB)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.verified_user_rounded, color: Color(0xFF059669)),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Tài khoản của bạn là Chủ sở hữu, đã mở khóa toàn bộ tính năng VIP vĩnh viễn.',
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
              ] else if (_activeOrder == null) ...[
                // Benefits
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFE5E7EB)),
                  ),
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Quyền lợi gói VIP', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                      SizedBox(height: 10),
                      _BenefitRow(text: 'Không giới hạn số lượng phòng & nhân viên'),
                      _BenefitRow(text: 'Kết nối & in hóa đơn máy in nhiệt (Bluetooth / LAN)'),
                      _BenefitRow(text: 'Xuất & chia sẻ hóa đơn, báo cáo (PDF, Excel CSV, Zalo) và sao lưu JSON'),
                      _BenefitRow(text: 'Đồng bộ Google Drive dùng song song nhiều máy'),
                      _BenefitRow(text: 'Tự động kích hoạt sau 3–5 giây khi chuyển khoản VietQR'),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                const Text('Chọn gói nâng cấp', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                const SizedBox(height: 10),
                _planTile(
                  keyName: 'yearly',
                  title: 'Gói VIP 1 Năm',
                  price: '599.000đ',
                  subtitle: '365 ngày sử dụng (~50.000đ/tháng)',
                  badge: 'Tiết kiệm 50%',
                ),
                const SizedBox(height: 10),
                _planTile(
                  keyName: 'monthly',
                  title: 'Gói VIP 1 Tháng',
                  price: '99.000đ',
                  subtitle: '30 ngày sử dụng (gia hạn cộng dồn ngày)',
                ),
                const SizedBox(height: 18),

                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: FilledButton.icon(
                    onPressed: _creatingOrder ? null : _startOrder,
                    icon: _creatingOrder
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.qr_code_2_rounded),
                    label: Text(
                      _creatingOrder
                          ? 'Đang tạo mã VietQR...'
                          : (vip.isVip ? 'Gia hạn bằng VietQR' : 'Thanh toán VietQR ngay'),
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ] else ...[
                // Active QR Payment View
                _buildQrPaymentCard(_activeOrder!),
              ],

              if (_error != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFFECACA)),
                  ),
                  child: Text(_error!, style: const TextStyle(color: Color(0xFFB91C1C), fontSize: 13)),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _planTile({
    required String keyName,
    required String title,
    required String price,
    required String subtitle,
    String? badge,
  }) {
    final selected = _selectedPlan == keyName;
    return InkWell(
      onTap: () => setState(() => _selectedPlan = keyName),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFEEF2FF) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? const Color(0xFF4F46E5) : const Color(0xFFE5E7EB),
            width: selected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
              color: selected ? const Color(0xFF4F46E5) : const Color(0xFF9CA3AF),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                      if (badge != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFFDCFCE7),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            badge,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF15803D),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(subtitle, style: const TextStyle(fontSize: 12.5, color: Color(0xFF6B7280))),
                ],
              ),
            ),
            Text(
              price,
              style: const TextStyle(
                fontWeight: FontWeight.w900,
                fontSize: 16,
                color: Color(0xFF4F46E5),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQrPaymentCard(VipOrder order) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Icon(Icons.qr_code_scanner_rounded, color: Color(0xFF4F46E5)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Quét mã VietQR (${order.planLabel})',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5),
                ),
              ),
              TextButton(
                onPressed: () {
                  _pollTimer?.cancel();
                  setState(() => _activeOrder = null);
                },
                child: const Text('Đổi gói'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: Image.network(
              order.qrUrl,
              width: 240,
              height: 240,
              fit: BoxFit.contain,
              loadingBuilder: (_, child, progress) {
                if (progress == null) return child;
                return const SizedBox(
                  width: 240,
                  height: 240,
                  child: Center(child: CircularProgressIndicator()),
                );
              },
              errorBuilder: (_, __, ___) => const SizedBox(
                width: 240,
                height: 120,
                child: Center(
                  child: Text(
                    'Không tải được ảnh QR.\nBạn có thể chuyển khoản thủ công theo thông tin bên dưới.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12.5, color: Color(0xFF6B7280)),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 46,
            child: FilledButton.icon(
              onPressed: () => _showBankPickerSheet(order),
              icon: const Icon(Icons.account_balance_rounded, size: 19),
              label: const Text(
                'Mở App Ngân hàng / Ví (VietQR)',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _savingQr ? null : () => _saveQrToGallery(order),
                  icon: _savingQr
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.download_rounded, size: 18),
                  label: const Text('Lưu ảnh QR'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: _sharingQr ? null : () => _shareQrImage(order),
                  icon: _sharingQr
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.share_rounded, size: 18),
                  label: const Text('Chia sẻ QR'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _infoRow('Ngân hàng', 'MB Bank (Quân Đội)'),
          _infoRow('Chủ tài khoản', order.accountName),
          _infoRow(
            'Số tài khoản',
            order.accountNumber,
            onCopy: () => _copy('số tài khoản', order.accountNumber),
          ),
          _infoRow(
            'Số tiền',
            formatVnd(order.amount),
            valueColor: const Color(0xFF4F46E5),
            onCopy: () => _copy('số tiền', order.amount.toString()),
          ),
          _infoRow(
            'Nội dung CK',
            order.code,
            valueColor: const Color(0xFFDC2626),
            onCopy: () => _copy('nội dung chuyển khoản', order.code),
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFFCA5A5), width: 1.2),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.warning_amber_rounded, color: Color(0xFFDC2626), size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'QUAN TRỌNG: Giữ nguyên nội dung chuyển khoản!',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF991B1B),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Không xóa hoặc sửa mã "${order.code}" để hệ thống tự kích hoạt VIP trong 3–5 giây.',
                        style: const TextStyle(
                          fontSize: 12,
                          height: 1.35,
                          color: Color(0xFF7F1D1D),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFEEF2FF),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Row(
              children: [
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF4F46E5)),
                ),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Đang tự động kiểm tra giao dịch mỗi 3 giây...',
                    style: TextStyle(fontSize: 12, color: Color(0xFF3730A3)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 46,
            child: FilledButton.tonalIcon(
              onPressed: _checkingNow ? null : _manualCheck,
              icon: _checkingNow
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.refresh_rounded),
              label: const Text('Tôi đã chuyển khoản — Kiểm tra ngay'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value, {Color? valueColor, VoidCallback? onCopy}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 105,
            child: Text(label, style: const TextStyle(fontSize: 13, color: Color(0xFF6B7280))),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: valueColor ?? const Color(0xFF111827),
              ),
            ),
          ),
          if (onCopy != null)
            IconButton(
              icon: const Icon(Icons.copy_rounded, size: 17, color: Color(0xFF4F46E5)),
              visualDensity: VisualDensity.compact,
              onPressed: onCopy,
            ),
        ],
      ),
    );
  }
}

class _BenefitRow extends StatelessWidget {
  final String text;
  const _BenefitRow({required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        children: [
          const Icon(Icons.check_circle_rounded, size: 18, color: Color(0xFF059669)),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13.5))),
        ],
      ),
    );
  }
}

class _BankAppOption {
  final String appId;
  final String shortName;
  final String name;
  final List<String> packages;
  final bool isWallet;
  final bool supportsAutofill;

  const _BankAppOption({
    required this.appId,
    required this.shortName,
    required this.name,
    required this.packages,
    this.isWallet = false,
    this.supportsAutofill = false,
  });
}

const List<_BankAppOption> _kBankAppOptions = [
  // 5 official VietQR Android Autofill banks (jump straight to pre-filled transfer confirmation)
  _BankAppOption(appId: 'mb', shortName: 'MB', name: 'MB Bank', packages: ['com.mbmobile'], supportsAutofill: true),
  _BankAppOption(appId: 'bidv', shortName: 'BIDV', name: 'BIDV', packages: ['com.vnpay.bidv'], supportsAutofill: true),
  _BankAppOption(appId: 'icb', shortName: 'VTB', name: 'VietinBank', packages: ['com.vietinbank.ipay'], supportsAutofill: true),
  _BankAppOption(appId: 'acb', shortName: 'ACB', name: 'ACB', packages: ['mobile.acb.com.vn'], supportsAutofill: true),
  _BankAppOption(appId: 'ocb', shortName: 'OCB', name: 'OCB OMNI', packages: ['vn.com.ocb.awe'], supportsAutofill: true),
  // Other banks (auto-save VietQR to Gallery + launch bank app directly)
  _BankAppOption(appId: 'vcb', shortName: 'VCB', name: 'Vietcombank', packages: ['com.VCB']),
  _BankAppOption(appId: 'tcb', shortName: 'TCB', name: 'Techcombank', packages: ['vn.com.techcombank.bb.app']),
  _BankAppOption(appId: 'vba', shortName: 'AGB', name: 'Agribank', packages: ['com.vnpay.Agribank3g']),
  _BankAppOption(appId: 'tpb', shortName: 'TPB', name: 'TPBank', packages: ['com.tpb.mb.gprsandroid']),
  _BankAppOption(appId: 'vpb', shortName: 'VPB', name: 'VPBank', packages: ['com.vnpay.vpbankonline']),
  _BankAppOption(appId: 'stb', shortName: 'STB', name: 'Sacombank', packages: ['src.com.sacombank', 'com.sacombank.ewallet']),
  _BankAppOption(appId: 'vib-2', shortName: 'VIB', name: 'MyVIB', packages: ['com.vib.myvib2']),
  _BankAppOption(appId: 'hdb', shortName: 'HDB', name: 'HDBank', packages: ['com.vnpay.hdbank']),
  _BankAppOption(appId: 'shb', shortName: 'SHB', name: 'SHB', packages: ['vn.shb.mbanking']),
  _BankAppOption(appId: 'msb', shortName: 'MSB', name: 'MSB mBank', packages: ['vn.com.msb.smartBanking']),
  _BankAppOption(appId: 'seab', shortName: 'SeABank', name: 'SeAMobile', packages: ['vn.com.seabank.mb1']),
  _BankAppOption(appId: 'lpb', shortName: 'LPB', name: 'LPBank', packages: ['com.lpb.lienviet24h']),
  _BankAppOption(appId: 'eib', shortName: 'EIB', name: 'Eximbank', packages: ['com.vnpay.eximbank']),
  _BankAppOption(appId: 'cake', shortName: 'Cake', name: 'Cake VPBank', packages: ['xyz.be.cake']),
  _BankAppOption(appId: 'timo', shortName: 'Timo', name: 'Timo', packages: ['io.lifestyle.plus']),
  _BankAppOption(appId: 'momo', shortName: 'MoMo', name: 'Ví MoMo', packages: ['com.mservice.momotransfer'], isWallet: true),
  _BankAppOption(appId: 'zalopay', shortName: 'ZaloPay', name: 'Ví ZaloPay', packages: ['vn.com.vng.zalopay'], isWallet: true),
  _BankAppOption(appId: 'viettelmoney', shortName: 'Viettel', name: 'Viettel Money', packages: ['com.bplus.vtpay'], isWallet: true),
  _BankAppOption(appId: 'vnptmoney', shortName: 'VNPT', name: 'VNPT Money', packages: ['com.vnptit.vnptpay'], isWallet: true),
  _BankAppOption(appId: 'shopeepay', shortName: 'ShopeePay', name: 'ShopeePay', packages: ['com.beeasy.toppay'], isWallet: true),
];
