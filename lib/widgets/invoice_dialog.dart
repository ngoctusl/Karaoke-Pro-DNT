import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../models/models.dart';
import '../services/printer_service.dart';
import '../services/settings_service.dart';
import '../services/vip_service.dart';
import '../screens/vip_upgrade_screen.dart';

class InvoicePreviewDialog extends StatefulWidget {
  final InvoiceRecord invoice;

  const InvoicePreviewDialog({super.key, required this.invoice});

  static Future<void> show(BuildContext context, InvoiceRecord invoice) {
    return showDialog<void>(
      context: context,
      builder: (_) => InvoicePreviewDialog(invoice: invoice),
    );
  }

  @override
  State<InvoicePreviewDialog> createState() => _InvoicePreviewDialogState();
}

class _InvoicePreviewDialogState extends State<InvoicePreviewDialog> {
  bool _printing = false;
  late String _staffMode;
  late TextEditingController _customLabelCtrl;

  @override
  void initState() {
    super.initState();
    final cur = SettingsService.instance.current;
    _staffMode = const ['detail', 'masked_detail', 'summary', 'merge_room', 'merge_surcharge']
            .contains(cur.receiptStaffDisplayMode)
        ? cur.receiptStaffDisplayMode
        : (cur.showStaffDetailOnReceipt ? 'detail' : 'summary');
    _customLabelCtrl = TextEditingController(
      text: cur.receiptStaffCustomLabel.trim().isEmpty ? 'Phí dịch vụ' : cur.receiptStaffCustomLabel.trim(),
    )..addListener(() {
        if (mounted) setState(() {});
      });
  }

  @override
  void dispose() {
    _customLabelCtrl.dispose();
    super.dispose();
  }

  AppSettings _effectiveSettings() {
    final label = _customLabelCtrl.text.trim().isEmpty ? 'Phí dịch vụ' : _customLabelCtrl.text.trim();
    return SettingsService.instance.current.copyWith(
      receiptStaffDisplayMode: _staffMode,
      showStaffDetailOnReceipt: _staffMode == 'detail',
      receiptStaffCustomLabel: label,
    );
  }

  Future<void> _printThermal() async {
    if (!VipService.instance.state.value.isVip) {
      await VipUpgradeScreen.show(
        context,
        reason: 'Tính năng sử dụng máy in nhiệt yêu cầu gói VIP.',
      );
      return;
    }
    setState(() => _printing = true);
    try {
      await PrinterService.instance.printInvoice(
        widget.invoice,
        _effectiveSettings(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Đã gửi lệnh in hóa đơn tới máy in nhiệt!')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Lỗi in máy in nhiệt: $e'),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  Future<void> _shareText() async {
    if (!VipService.instance.state.value.isVip) {
      await VipUpgradeScreen.show(
        context,
        reason: 'Tính năng chia sẻ hóa đơn yêu cầu gói VIP.',
      );
      return;
    }
    final text = PrinterService.instance.buildReceiptPlainText(
      widget.invoice,
      _effectiveSettings(),
      asciiOnly: false,
    );
    await Share.share(text, subject: 'Hóa đơn ${widget.invoice.invoiceCode}');
  }

  Widget _modeChip(String value, String label) {
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 11.5)),
      selected: _staffMode == value,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      onSelected: (_) => setState(() => _staffMode = value),
    );
  }

  @override
  Widget build(BuildContext context) {
    final effSettings = _effectiveSettings();
    final receiptText = PrinterService.instance.buildReceiptPlainText(
      widget.invoice,
      effSettings,
      asciiOnly: false,
    );
    final showCustomLabelInput =
        _staffMode == 'masked_detail' || _staffMode == 'summary' || _staffMode == 'merge_surcharge';

    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.receipt_long_rounded),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Hóa đơn ${widget.invoice.invoiceCode}',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.invoice.staffItems.isNotEmpty) ...[
                const Text(
                  'Hiển thị mục Nhân viên trên hóa đơn này:',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF4B5563)),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _modeChip('detail', 'Chi tiết NV'),
                    _modeChip('masked_detail', 'Giữ giờ (ẩn tên)'),
                    _modeChip('summary', 'Gộp 1 dòng'),
                    _modeChip('merge_room', 'Gộp tiền phòng'),
                    _modeChip('merge_surcharge', 'Gộp phụ thu'),
                  ],
                ),
                if (showCustomLabelInput) ...[
                  const SizedBox(height: 8),
                  TextField(
                    controller: _customLabelCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Tên dịch vụ thay thế trên hóa đơn',
                      hintText: 'VD: Phí dịch vụ, Dịch vụ phòng, Phụ thu VIP',
                      isDense: true,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
              ],
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest.withAlpha(140),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: SelectableText(
                  receiptText,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Đóng'),
        ),
        OutlinedButton.icon(
          onPressed: _shareText,
          icon: const Icon(Icons.share_rounded, size: 18),
          label: const Text('Chia sẻ'),
        ),
        FilledButton.icon(
          onPressed: _printing ? null : _printThermal,
          icon: _printing
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.print_rounded, size: 18),
          label: const Text('In nhiệt'),
        ),
      ],
    );
  }
}
