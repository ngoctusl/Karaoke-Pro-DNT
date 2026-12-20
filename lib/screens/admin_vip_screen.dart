import 'package:flutter/material.dart';
import '../services/native_bridge.dart';
import '../services/vip_service.dart';
import '../utils/formatters.dart';

class AdminVipScreen extends StatefulWidget {
  const AdminVipScreen({super.key});

  static Future<void> show(BuildContext context) async {
    try {
      final ok = await NativeBridge.authenticateDeviceLock(
        title: 'Xác thực Chủ sở hữu',
        description: 'Mở khóa màn hình để vào Quản trị VIP thủ công',
      );
      if (!ok || !context.mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => const AdminVipScreen()),
      );
    } catch (e) {
      if (!context.mounted) return;
      final msg = e.toString().replaceFirst('PlatformException', '').trim();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            msg.contains('NO_SCREEN_LOCK')
                ? 'Thiết bị chưa cài khóa màn hình (PIN / Hình vẽ / Mật khẩu / Vân tay). Vui lòng bật khóa màn hình trong Cài đặt Android trước.'
                : 'Không thể xác thực khóa màn hình: $msg',
          ),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
  }

  @override
  State<AdminVipScreen> createState() => _AdminVipScreenState();
}

class _AdminVipScreenState extends State<AdminVipScreen> {
  final _emailCtrl = TextEditingController();
  final _daysCtrl = TextEditingController(text: '30');

  bool _busy = false;
  String _mode = 'extend'; // 'extend' | 'set'
  VipState? _checkedState;
  String? _checkedEmail;
  String? _statusMessage;
  bool _statusIsError = false;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _daysCtrl.dispose();
    super.dispose();
  }

  String get _cleanEmail => _emailCtrl.text.trim().toLowerCase();

  void _setFeedback(String msg, {bool isError = false}) {
    setState(() {
      _statusMessage = msg;
      _statusIsError = isError;
    });
  }

  Future<void> _checkEmail() async {
    final email = _cleanEmail;
    if (email.isEmpty || !email.contains('@')) {
      _setFeedback('Vui lòng nhập địa chỉ Gmail khách hàng hợp lệ.', isError: true);
      return;
    }
    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    try {
      final st = await VipService.instance.adminCheckVip(email);
      if (!mounted) return;
      setState(() {
        _checkedState = st;
        _checkedEmail = email;
      });
    } catch (e) {
      if (!mounted) return;
      _setFeedback(e.toString().replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _grantVip() async {
    final email = _cleanEmail;
    if (email.isEmpty || !email.contains('@')) {
      _setFeedback('Vui lòng nhập địa chỉ Gmail khách hàng hợp lệ.', isError: true);
      return;
    }
    final days = int.tryParse(_daysCtrl.text.trim()) ?? 0;
    if (days <= 0 || days > 3650) {
      _setFeedback('Số ngày phải từ 1 đến 3650.', isError: true);
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xác nhận cấp VIP thủ công'),
        content: Text(
          'Tài khoản: $email\n'
          'Thời hạn: $days ngày (${_mode == "extend" ? "cộng dồn nếu đang còn hạn" : "tính lại từ hôm nay"})',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Cấp VIP')),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    try {
      final plan = days >= 300 ? 'yearly' : 'monthly';
      final st = await VipService.instance.adminGrantVip(
        email: email,
        days: days,
        plan: plan,
        mode: _mode,
      );
      if (!mounted) return;
      setState(() {
        _checkedState = st;
        _checkedEmail = email;
      });
      _setFeedback(
        'Đã cấp $days ngày VIP cho $email'
        '${st.expiresAt != null ? " (hạn đến ${formatDate(st.expiresAt!)})" : ""}.',
      );
    } catch (e) {
      if (!mounted) return;
      _setFeedback(e.toString().replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _revokeVip() async {
    final email = _cleanEmail;
    if (email.isEmpty || !email.contains('@')) {
      _setFeedback('Vui lòng nhập địa chỉ Gmail cần xóa VIP.', isError: true);
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Color(0xFFDC2626)),
            SizedBox(width: 8),
            Expanded(child: Text('Xóa VIP tài khoản này?')),
          ],
        ),
        content: Text(
          'Tài khoản "$email" sẽ bị hạ ngay về bản Miễn phí (Free) và mất toàn bộ thời hạn VIP hiện tại.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Hủy')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Xóa VIP'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    // Require device screen lock again before destructive revoke
    try {
      final authed = await NativeBridge.authenticateDeviceLock(
        title: 'Xác nhận xóa VIP',
        description: 'Mở khóa màn hình để xóa VIP của $email',
      );
      if (!authed || !mounted) return;
    } catch (e) {
      if (!mounted) return;
      _setFeedback('Xác thực khóa màn hình thất bại: $e', isError: true);
      return;
    }

    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    try {
      final st = await VipService.instance.adminRevokeVip(email);
      if (!mounted) return;
      setState(() {
        _checkedState = st;
        _checkedEmail = email;
      });
      _setFeedback('Đã xóa VIP của $email. Tài khoản đã trở về bản Miễn phí.');
    } catch (e) {
      if (!mounted) return;
      _setFeedback(e.toString().replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Quản trị VIP thủ công', style: TextStyle(fontWeight: FontWeight.w800)),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: Color(0xFFE5E7EB)),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFEEF2FF),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFC7D2FE)),
            ),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.verified_user_rounded, color: Color(0xFF4F46E5), size: 20),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Màn hình chỉ dành cho Chủ sở hữu, được bảo vệ bằng khóa màn hình thiết bị và xác thực Google OAuth trên máy chủ.',
                    style: TextStyle(fontSize: 12.5, color: Color(0xFF3730A3)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Target email + check
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('1. Nhập Gmail khách hàng', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        autocorrect: false,
                        decoration: const InputDecoration(
                          labelText: 'Gmail tài khoản',
                          hintText: 'khachhang@gmail.com',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      onPressed: _busy ? null : _checkEmail,
                      child: const Text('Kiểm tra'),
                    ),
                  ],
                ),
                if (_checkedState != null && _checkedEmail != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: _checkedState!.isVip ? const Color(0xFFECFDF5) : const Color(0xFFF9FAFB),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _checkedState!.isVip ? const Color(0xFFA7F3D0) : const Color(0xFFE5E7EB),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _checkedEmail!,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _checkedState!.isOwner
                              ? 'Trạng thái: VIP Chủ sở hữu (Vĩnh viễn)'
                              : _checkedState!.isVip
                                  ? 'Trạng thái: ${_checkedState!.planTitle} • Hết hạn ${_checkedState!.expiresAt != null ? formatDate(_checkedState!.expiresAt!) : ""} (còn ${_checkedState!.daysLeft} ngày)'
                                  : 'Trạng thái: Bản miễn phí (Free)',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: _checkedState!.isVip ? const Color(0xFF047857) : const Color(0xFF6B7280),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Grant VIP card
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('2. Cấp / Gia hạn VIP thủ công', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _dayChip('7 ngày', 7),
                    _dayChip('30 ngày (1 tháng)', 30),
                    _dayChip('90 ngày (3 tháng)', 90),
                    _dayChip('365 ngày (1 năm)', 365),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _daysCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Số ngày VIP',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'extend', label: Text('Cộng dồn hạn')),
                    ButtonSegment(value: 'set', label: Text('Tính từ hôm nay')),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (s) => setState(() => _mode = s.first),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _grantVip,
                    icon: _busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.workspace_premium_rounded),
                    label: const Text('Kích hoạt / Gia hạn VIP', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Revoke VIP card
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFFECACA)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '3. Xóa / Thu hồi VIP',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: Color(0xFF991B1B)),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Hạ tài khoản về bản Miễn phí (Free) ngay lập tức. Yêu cầu xác thực lại khóa màn hình.',
                  style: TextStyle(fontSize: 12.5, color: Color(0xFF7F1D1D)),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _revokeVip,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFDC2626),
                      side: const BorderSide(color: Color(0xFFF87171)),
                    ),
                    icon: const Icon(Icons.person_remove_rounded, size: 19),
                    label: const Text('Xóa VIP tài khoản này', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ),
          ),

          if (_statusMessage != null) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _statusIsError ? const Color(0xFFFEF2F2) : const Color(0xFFECFDF5),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _statusIsError ? const Color(0xFFFECACA) : const Color(0xFFA7F3D0),
                ),
              ),
              child: Text(
                _statusMessage!,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: _statusIsError ? const Color(0xFFB91C1C) : const Color(0xFF047857),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _dayChip(String label, int days) {
    final selected = _daysCtrl.text.trim() == days.toString();
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 12.5)),
      selected: selected,
      onSelected: (_) => setState(() => _daysCtrl.text = days.toString()),
    );
  }
}
