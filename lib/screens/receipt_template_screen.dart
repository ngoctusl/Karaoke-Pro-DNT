import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/printer_service.dart';
import '../services/settings_service.dart';
import '../services/vip_service.dart';
import 'vip_upgrade_screen.dart';

class ReceiptTemplateScreen extends StatefulWidget {
  final AppSettings initialSettings;

  const ReceiptTemplateScreen({super.key, required this.initialSettings});

  static Future<AppSettings?> show(BuildContext context, AppSettings current) {
    return Navigator.of(context).push<AppSettings>(
      MaterialPageRoute(
        builder: (_) => ReceiptTemplateScreen(initialSettings: current),
      ),
    );
  }

  @override
  State<ReceiptTemplateScreen> createState() => _ReceiptTemplateScreenState();
}

class _ReceiptTemplateScreenState extends State<ReceiptTemplateScreen> {
  late AppSettings _s;
  late TextEditingController _shopNameCtrl;
  late TextEditingController _subtitleCtrl;
  late TextEditingController _addrCtrl;
  late TextEditingController _phoneCtrl;
  late TextEditingController _headerCtrl;
  late TextEditingController _footerCtrl;
  late TextEditingController _wifiCtrl;
  late TextEditingController _bankCtrl;
  late TextEditingController _staffLabelCtrl;
  bool _printing = false;

  @override
  void initState() {
    super.initState();
    _s = widget.initialSettings;
    _shopNameCtrl = TextEditingController(text: _s.shopName)..addListener(_onTextChanged);
    _subtitleCtrl = TextEditingController(text: _s.receiptSubtitle)..addListener(_onTextChanged);
    _addrCtrl = TextEditingController(text: _s.shopAddress)..addListener(_onTextChanged);
    _phoneCtrl = TextEditingController(text: _s.shopPhone)..addListener(_onTextChanged);
    _headerCtrl = TextEditingController(text: _s.receiptHeader)..addListener(_onTextChanged);
    _footerCtrl = TextEditingController(text: _s.receiptFooter)..addListener(_onTextChanged);
    _wifiCtrl = TextEditingController(text: _s.receiptWifiInfo)..addListener(_onTextChanged);
    _bankCtrl = TextEditingController(text: _s.receiptBankInfo)..addListener(_onTextChanged);
    _staffLabelCtrl = TextEditingController(text: _s.receiptStaffCustomLabel)..addListener(_onTextChanged);
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _shopNameCtrl.dispose();
    _subtitleCtrl.dispose();
    _addrCtrl.dispose();
    _phoneCtrl.dispose();
    _headerCtrl.dispose();
    _footerCtrl.dispose();
    _wifiCtrl.dispose();
    _bankCtrl.dispose();
    _staffLabelCtrl.dispose();
    super.dispose();
  }

  AppSettings _currentDraft() {
    return _s.copyWith(
      shopName: _shopNameCtrl.text.trim().isEmpty ? 'KARAOKE PRO - DNT' : _shopNameCtrl.text.trim(),
      receiptSubtitle: _subtitleCtrl.text.trim(),
      shopAddress: _addrCtrl.text.trim(),
      shopPhone: _phoneCtrl.text.trim(),
      receiptHeader: _headerCtrl.text.trim().isEmpty ? 'HÓA ĐƠN THANH TOÁN' : _headerCtrl.text.trim(),
      receiptFooter: _footerCtrl.text.trim(),
      receiptWifiInfo: _wifiCtrl.text.trim(),
      receiptBankInfo: _bankCtrl.text.trim(),
      receiptStaffCustomLabel: _staffLabelCtrl.text.trim().isEmpty ? 'Phí dịch vụ' : _staffLabelCtrl.text.trim(),
    );
  }

  Future<void> _saveAndClose() async {
    final updated = _currentDraft();
    await SettingsService.instance.save(updated);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Đã lưu mẫu hóa đơn thành công!')),
    );
    Navigator.of(context).pop(updated);
  }

  Future<void> _testPrintDraft() async {
    if (!VipService.instance.state.value.isVip) {
      await VipUpgradeScreen.show(
        context,
        reason: 'Tính năng in thử mẫu hóa đơn trên máy in nhiệt yêu cầu gói VIP.',
      );
      return;
    }
    setState(() => _printing = true);
    try {
      final draft = _currentDraft();
      await SettingsService.instance.save(draft);
      await PrinterService.instance.printTest(draft);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Đã gửi lệnh in thử mẫu hóa đơn mới!')),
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
      if (mounted) setState(() => _printing = false);
    }
  }

  Widget _sectionCard({required IconData icon, required String title, required List<Widget> children}) {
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
              Icon(icon, size: 18, color: cs.primary),
              const SizedBox(width: 8),
              Text(title, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800)),
            ],
          ),
          const Divider(height: 18, color: Color(0xFFF3F4F6)),
          ...children,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final draft = _currentDraft();
    final sample = PrinterService.instance.buildSampleInvoice();
    final previewText = PrinterService.instance.buildReceiptPlainText(
      sample,
      draft,
      asciiOnly: draft.printAsciiOnly,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Tùy chỉnh mẫu hóa đơn', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: FilledButton.icon(
              onPressed: _saveAndClose,
              icon: const Icon(Icons.save_rounded, size: 17),
              label: const Text('Lưu mẫu'),
            ),
          ),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: Color(0xFFE5E7EB)),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 32),
        children: [
          // 1. Live Receipt Preview
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFFDE68A)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.receipt_long_rounded, size: 18, color: Color(0xFFB45309)),
                    const SizedBox(width: 6),
                    Text(
                      'Xem trước hóa đơn (${draft.paperWidthMm}mm)',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                        color: Color(0xFF92400E),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      draft.printAsciiOnly ? 'Không dấu' : 'Có dấu',
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFFB45309)),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFE5E7EB)),
                  ),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Text(
                      previewText,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: draft.paperWidthMm >= 80 ? 10.5 : 12,
                        height: 1.32,
                        color: const Color(0xFF111827),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // 2. Text Content
          _sectionCard(
            icon: Icons.edit_note_rounded,
            title: 'Nội dung & Thông tin bổ sung',
            children: [
              TextField(
                controller: _shopNameCtrl,
                decoration: const InputDecoration(labelText: 'Tên quán (in trên cùng)', isDense: true),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _subtitleCtrl,
                decoration: const InputDecoration(
                  labelText: 'Khẩu hiệu / Dòng phụ dưới tên quán',
                  hintText: 'VD: Âm thanh chuyên nghiệp • Phục vụ 24/7',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _addrCtrl,
                decoration: const InputDecoration(labelText: 'Địa chỉ quán', isDense: true),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _phoneCtrl,
                decoration: const InputDecoration(labelText: 'Số điện thoại quán', isDense: true),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _headerCtrl,
                decoration: const InputDecoration(labelText: 'Tiêu đề hóa đơn', isDense: true),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _wifiCtrl,
                decoration: const InputDecoration(
                  labelText: 'Thông tin Wi-Fi quán (tùy chọn)',
                  hintText: 'VD: Wi-Fi: Karaoke_5G • MK: 88888888',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _bankCtrl,
                decoration: const InputDecoration(
                  labelText: 'Thông tin chuyển khoản của quán (tùy chọn)',
                  hintText: 'VD: MB Bank • 0345511996 • DUONG NGOC TU',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _footerCtrl,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Lời cảm ơn chân trang', isDense: true),
              ),
            ],
          ),

          // 3. Toggleable Components
          _sectionCard(
            icon: Icons.tune_rounded,
            title: 'Bật / Tắt thành phần trên hóa đơn',
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Hiển thị địa chỉ & số điện thoại quán', style: TextStyle(fontSize: 13.5)),
                value: _s.receiptShowAddressPhone,
                onChanged: (v) => setState(() => _s = _s.copyWith(receiptShowAddressPhone: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Hiển thị mã hóa đơn', style: TextStyle(fontSize: 13.5)),
                value: _s.receiptShowInvoiceCode,
                onChanged: (v) => setState(() => _s = _s.copyWith(receiptShowInvoiceCode: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Hiển thị giờ vào / giờ ra', style: TextStyle(fontSize: 13.5)),
                value: _s.receiptShowCheckInOut,
                onChanged: (v) => setState(() => _s = _s.copyWith(receiptShowCheckInOut: v)),
              ),
              const SizedBox(height: 6),
              DropdownButtonFormField<String>(
                value: const ['detail', 'masked_detail', 'summary', 'merge_room', 'merge_surcharge'].contains(_s.receiptStaffDisplayMode)
                    ? _s.receiptStaffDisplayMode
                    : 'detail',
                decoration: const InputDecoration(
                  labelText: 'Hiển thị mục Nhân viên trên hóa đơn (chế độ tế nhị)',
                  isDense: true,
                ),
                items: const [
                  DropdownMenuItem(value: 'detail', child: Text('Chi tiết tên & giờ từng nhân viên')),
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
              if (_s.receiptStaffDisplayMode == 'masked_detail' ||
                  _s.receiptStaffDisplayMode == 'summary' ||
                  _s.receiptStaffDisplayMode == 'merge_surcharge') ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _staffLabelCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Tên hiển thị thay thế trên hóa đơn',
                    hintText: 'VD: Phí dịch vụ, Dịch vụ phòng, Phụ thu VIP',
                    isDense: true,
                  ),
                ),
              ],
              const SizedBox(height: 4),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Hiển thị bảng tóm tắt tiền phòng / NV / đồ ăn', style: TextStyle(fontSize: 13.5)),
                value: _s.receiptShowSubtotalBreakdown,
                onChanged: (v) => setState(() => _s = _s.copyWith(receiptShowSubtotalBreakdown: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Hiển thị thông tin Wi-Fi & Chuyển khoản', style: TextStyle(fontSize: 13.5)),
                value: _s.receiptShowExtraInfo,
                onChanged: (v) => setState(() => _s = _s.copyWith(receiptShowExtraInfo: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Hiển thị dòng ký tên (Khách hàng / Thu ngân)', style: TextStyle(fontSize: 13.5)),
                value: _s.receiptShowSignatureLine,
                onChanged: (v) => setState(() => _s = _s.copyWith(receiptShowSignatureLine: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('In tiếng Việt không dấu (chuẩn ESC/POS)', style: TextStyle(fontSize: 13.5)),
                value: _s.printAsciiOnly,
                onChanged: (v) => setState(() => _s = _s.copyWith(printAsciiOnly: v)),
              ),
            ],
          ),

          // 4. Layout & ESC/POS Print Style
          _sectionCard(
            icon: Icons.print_rounded,
            title: 'Kiểu trình bày & Lệnh máy in ESC/POS',
            children: [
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
              DropdownButtonFormField<String>(
                value: _s.receiptDividerStyle,
                decoration: const InputDecoration(labelText: 'Kiểu đường kẻ phân cách', isDense: true),
                items: const [
                  DropdownMenuItem(value: 'dash', child: Text('Nét gạch ngang (--- / ===)')),
                  DropdownMenuItem(value: 'star', child: Text('Nét chấm & sao (... / ***)')),
                  DropdownMenuItem(value: 'underscore', child: Text('Nét gạch dưới (___ / ===)')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _s = _s.copyWith(receiptDividerStyle: v));
                },
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      value: _s.receiptCopies.clamp(1, 3),
                      decoration: const InputDecoration(labelText: 'Số liên in', isDense: true),
                      items: const [
                        DropdownMenuItem(value: 1, child: Text('1 liên')),
                        DropdownMenuItem(value: 2, child: Text('2 liên (Khách + Quán)')),
                        DropdownMenuItem(value: 3, child: Text('3 liên')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _s = _s.copyWith(receiptCopies: v));
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      value: _s.receiptFeedLines.clamp(2, 6),
                      decoration: const InputDecoration(labelText: 'Đẩy giấy cuối', isDense: true),
                      items: const [
                        DropdownMenuItem(value: 2, child: Text('2 dòng')),
                        DropdownMenuItem(value: 3, child: Text('3 dòng (Mặc định)')),
                        DropdownMenuItem(value: 4, child: Text('4 dòng')),
                        DropdownMenuItem(value: 5, child: Text('5 dòng')),
                        DropdownMenuItem(value: 6, child: Text('6 dòng')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _s = _s.copyWith(receiptFeedLines: v));
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('In chữ cỡ lớn cho Tên quán', style: TextStyle(fontSize: 13.5)),
                value: _s.receiptShopNameLarge,
                onChanged: (v) => setState(() => _s = _s.copyWith(receiptShopNameLarge: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('In chữ to đậm cho dòng TỔNG CỘNG', style: TextStyle(fontSize: 13.5)),
                value: _s.receiptTotalLarge,
                onChanged: (v) => setState(() => _s = _s.copyWith(receiptTotalLarge: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Tự động cắt giấy sau khi in (ESC/POS)', style: TextStyle(fontSize: 13.5)),
                value: _s.receiptAutoCut,
                onChanged: (v) => setState(() => _s = _s.copyWith(receiptAutoCut: v)),
              ),
            ],
          ),

          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _printing ? null : _testPrintDraft,
                  icon: _printing
                      ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.print_rounded, size: 18),
                  label: const Text('In thử mẫu này'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _saveAndClose,
                  icon: const Icon(Icons.check_rounded, size: 18),
                  label: const Text('Lưu mẫu hóa đơn'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
