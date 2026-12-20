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
        SettingsService.instance.current,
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
      SettingsService.instance.current,
      asciiOnly: false,
    );
    await Share.share(text, subject: 'Hóa đơn ${widget.invoice.invoiceCode}');
  }

  @override
  Widget build(BuildContext context) {
    final receiptText = PrinterService.instance.buildReceiptPlainText(
      widget.invoice,
      SettingsService.instance.current,
      asciiOnly: false,
    );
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
          child: Container(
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
