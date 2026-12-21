import 'package:shared_preferences/shared_preferences.dart';
import '../app_version.dart';
import '../models/models.dart';

class SettingsService {
  static final SettingsService instance = SettingsService._();
  SettingsService._();

  static const String _prefUpdatedAt = 'settings_updated_at';

  AppSettings _current = const AppSettings();
  AppSettings get current => _current;

  String _updatedAt = '';
  String get settingsUpdatedAt => _updatedAt;

  void Function()? onLocalSettingsChanged;

  Future<AppSettings> load() async {
    final p = await SharedPreferences.getInstance();
    _updatedAt = p.getString(_prefUpdatedAt) ?? '';
    _current = AppSettings(
      shopName: p.getString('shop_name') ?? 'KARAOKE PRO - DNT',
      shopAddress: p.getString('shop_address') ?? 'Sơn La, Việt Nam',
      shopPhone: p.getString('shop_phone') ?? '09xx.xxx.xxx',
      receiptHeader: p.getString('receipt_header') ?? 'HÓA ĐƠN THANH TOÁN',
      receiptFooter: p.getString('receipt_footer') ?? 'Cảm ơn quý khách & Hẹn gặp lại!',
      receiptSubtitle: p.getString('receipt_subtitle') ?? '',
      receiptWifiInfo: p.getString('receipt_wifi_info') ?? '',
      receiptBankInfo: p.getString('receipt_bank_info') ?? '',
      receiptShowAddressPhone: p.getBool('receipt_show_address_phone') ?? true,
      receiptShowInvoiceCode: p.getBool('receipt_show_invoice_code') ?? true,
      receiptShowCheckInOut: p.getBool('receipt_show_check_in_out') ?? true,
      receiptShowSubtotalBreakdown: p.getBool('receipt_show_subtotal_breakdown') ?? true,
      receiptShowExtraInfo: p.getBool('receipt_show_extra_info') ?? true,
      receiptShowSignatureLine: p.getBool('receipt_show_signature_line') ?? false,
      receiptShopNameLarge: p.getBool('receipt_shop_name_large') ?? true,
      receiptTotalLarge: p.getBool('receipt_total_large') ?? true,
      receiptDividerStyle: p.getString('receipt_divider_style') ?? 'dash',
      receiptFeedLines: p.getInt('receipt_feed_lines') ?? 3,
      receiptAutoCut: p.getBool('receipt_auto_cut') ?? true,
      receiptCopies: p.getInt('receipt_copies') ?? 1,
      paperWidthMm: p.getInt('paper_width_mm') ?? 58,
      printerType: p.getString('printer_type') ?? 'bluetooth',
      printerBluetoothName: p.getString('printer_bt_name') ?? '',
      printerBluetoothAddress: p.getString('printer_bt_addr') ?? '',
      printerLanIp: p.getString('printer_lan_ip') ?? '192.168.1.100',
      printerLanPort: p.getInt('printer_lan_port') ?? 9100,
      printAsciiOnly: p.getBool('print_ascii_only') ?? true,
      showStaffDetailOnReceipt: p.getBool('show_staff_detail') ?? true,
      receiptStaffDisplayMode: p.getString('receipt_staff_display_mode') ??
          ((p.getBool('show_staff_detail') ?? true) ? 'detail' : 'summary'),
      receiptStaffCustomLabel: p.getString('receipt_staff_custom_label') ?? 'Phí dịch vụ',
      autoPromptPrintAfterCheckout: p.getBool('auto_prompt_print') ?? true,
      enableRoomOvertimeAlert: p.getBool('enable_room_overtime') ?? true,
      roomOvertimeMinutes: p.getInt('room_overtime_minutes') ?? 120,
      enableStaffOvertimeAlert: p.getBool('enable_staff_overtime') ?? true,
      staffOvertimeMinutes: p.getInt('staff_overtime_minutes') ?? 120,
      billingRoundingMode: p.getString('billing_rounding_mode') ?? 'exact',
      staffBillingRoundingMode: p.getString('staff_billing_rounding_mode') ?? 'exact',
      enablePriceRounding: p.getBool('enable_price_rounding') ?? false,
      priceRoundingStep: (p.getInt('price_rounding_step') ?? 1000).clamp(1000, 1000000),
      allowEditSessionTime: p.getBool('allow_edit_session_time') ?? true,
      autoDownloadUpdate: true,
      updateRepo: kDefaultGitHubRepo,
      autoBackupGoogleDrive: true,
    );
    return _current;
  }

  Future<void> save(AppSettings s, {bool notifySync = true, String? overrideUpdatedAt}) async {
    _current = s;
    _updatedAt = overrideUpdatedAt ?? DateTime.now().toUtc().toIso8601String();
    final p = await SharedPreferences.getInstance();
    await p.setString(_prefUpdatedAt, _updatedAt);
    await p.setString('shop_name', s.shopName);
    await p.setString('shop_address', s.shopAddress);
    await p.setString('shop_phone', s.shopPhone);
    await p.setString('receipt_header', s.receiptHeader);
    await p.setString('receipt_footer', s.receiptFooter);
    await p.setString('receipt_subtitle', s.receiptSubtitle);
    await p.setString('receipt_wifi_info', s.receiptWifiInfo);
    await p.setString('receipt_bank_info', s.receiptBankInfo);
    await p.setBool('receipt_show_address_phone', s.receiptShowAddressPhone);
    await p.setBool('receipt_show_invoice_code', s.receiptShowInvoiceCode);
    await p.setBool('receipt_show_check_in_out', s.receiptShowCheckInOut);
    await p.setBool('receipt_show_subtotal_breakdown', s.receiptShowSubtotalBreakdown);
    await p.setBool('receipt_show_extra_info', s.receiptShowExtraInfo);
    await p.setBool('receipt_show_signature_line', s.receiptShowSignatureLine);
    await p.setBool('receipt_shop_name_large', s.receiptShopNameLarge);
    await p.setBool('receipt_total_large', s.receiptTotalLarge);
    await p.setString('receipt_divider_style', s.receiptDividerStyle);
    await p.setInt('receipt_feed_lines', s.receiptFeedLines);
    await p.setBool('receipt_auto_cut', s.receiptAutoCut);
    await p.setInt('receipt_copies', s.receiptCopies);
    await p.setInt('paper_width_mm', s.paperWidthMm);
    await p.setString('printer_type', s.printerType);
    await p.setString('printer_bt_name', s.printerBluetoothName);
    await p.setString('printer_bt_addr', s.printerBluetoothAddress);
    await p.setString('printer_lan_ip', s.printerLanIp);
    await p.setInt('printer_lan_port', s.printerLanPort);
    await p.setBool('print_ascii_only', s.printAsciiOnly);
    await p.setBool('show_staff_detail', s.receiptStaffDisplayMode == 'detail');
    await p.setString('receipt_staff_display_mode', s.receiptStaffDisplayMode);
    await p.setString('receipt_staff_custom_label', s.receiptStaffCustomLabel);
    await p.setBool('auto_prompt_print', s.autoPromptPrintAfterCheckout);
    await p.setBool('enable_room_overtime', s.enableRoomOvertimeAlert);
    await p.setInt('room_overtime_minutes', s.roomOvertimeMinutes);
    await p.setBool('enable_staff_overtime', s.enableStaffOvertimeAlert);
    await p.setInt('staff_overtime_minutes', s.staffOvertimeMinutes);
    await p.setString('billing_rounding_mode', s.billingRoundingMode);
    await p.setString('staff_billing_rounding_mode', s.staffBillingRoundingMode);
    await p.setBool('enable_price_rounding', s.enablePriceRounding);
    await p.setInt('price_rounding_step', s.priceRoundingStep < 1000 ? 1000 : s.priceRoundingStep);
    await p.setBool('allow_edit_session_time', s.allowEditSessionTime);
    await p.setBool('auto_download_update', true);
    await p.setString('update_repo', kDefaultGitHubRepo);
    await p.setBool('auto_backup_google_drive', true);

    if (notifySync) {
      onLocalSettingsChanged?.call();
    }
  }

  Map<String, dynamic> toSyncMap() => {
        'shop_name': _current.shopName,
        'shop_address': _current.shopAddress,
        'shop_phone': _current.shopPhone,
        'receipt_header': _current.receiptHeader,
        'receipt_footer': _current.receiptFooter,
        'receipt_subtitle': _current.receiptSubtitle,
        'receipt_wifi_info': _current.receiptWifiInfo,
        'receipt_bank_info': _current.receiptBankInfo,
        'receipt_show_address_phone': _current.receiptShowAddressPhone,
        'receipt_show_invoice_code': _current.receiptShowInvoiceCode,
        'receipt_show_check_in_out': _current.receiptShowCheckInOut,
        'receipt_show_subtotal_breakdown': _current.receiptShowSubtotalBreakdown,
        'receipt_show_extra_info': _current.receiptShowExtraInfo,
        'receipt_show_signature_line': _current.receiptShowSignatureLine,
        'receipt_shop_name_large': _current.receiptShopNameLarge,
        'receipt_total_large': _current.receiptTotalLarge,
        'receipt_divider_style': _current.receiptDividerStyle,
        'receipt_feed_lines': _current.receiptFeedLines,
        'receipt_auto_cut': _current.receiptAutoCut,
        'receipt_copies': _current.receiptCopies,
        'paper_width_mm': _current.paperWidthMm,
        'print_ascii_only': _current.printAsciiOnly,
        'show_staff_detail': _current.receiptStaffDisplayMode == 'detail',
        'receipt_staff_display_mode': _current.receiptStaffDisplayMode,
        'receipt_staff_custom_label': _current.receiptStaffCustomLabel,
        'auto_prompt_print': _current.autoPromptPrintAfterCheckout,
        'enable_room_overtime': _current.enableRoomOvertimeAlert,
        'room_overtime_minutes': _current.roomOvertimeMinutes,
        'enable_staff_overtime': _current.enableStaffOvertimeAlert,
        'staff_overtime_minutes': _current.staffOvertimeMinutes,
        'billing_rounding_mode': _current.billingRoundingMode,
        'staff_billing_rounding_mode': _current.staffBillingRoundingMode,
        'enable_price_rounding': _current.enablePriceRounding,
        'price_rounding_step': _current.priceRoundingStep,
        'allow_edit_session_time': _current.allowEditSessionTime,
      };

  Future<bool> applyFromSyncMap(Map<String, dynamic> map, String remoteUpdatedAt) async {
    if (remoteUpdatedAt.isEmpty) return false;
    if (_updatedAt.isNotEmpty && remoteUpdatedAt.compareTo(_updatedAt) <= 0) {
      return false;
    }
    final merged = _current.copyWith(
      shopName: map['shop_name'] is String ? map['shop_name'] as String : _current.shopName,
      shopAddress: map['shop_address'] is String ? map['shop_address'] as String : _current.shopAddress,
      shopPhone: map['shop_phone'] is String ? map['shop_phone'] as String : _current.shopPhone,
      receiptHeader: map['receipt_header'] is String ? map['receipt_header'] as String : _current.receiptHeader,
      receiptFooter: map['receipt_footer'] is String ? map['receipt_footer'] as String : _current.receiptFooter,
      receiptSubtitle: map['receipt_subtitle'] is String ? map['receipt_subtitle'] as String : _current.receiptSubtitle,
      receiptWifiInfo: map['receipt_wifi_info'] is String ? map['receipt_wifi_info'] as String : _current.receiptWifiInfo,
      receiptBankInfo: map['receipt_bank_info'] is String ? map['receipt_bank_info'] as String : _current.receiptBankInfo,
      receiptShowAddressPhone: map['receipt_show_address_phone'] is bool
          ? map['receipt_show_address_phone'] as bool
          : _current.receiptShowAddressPhone,
      receiptShowInvoiceCode: map['receipt_show_invoice_code'] is bool
          ? map['receipt_show_invoice_code'] as bool
          : _current.receiptShowInvoiceCode,
      receiptShowCheckInOut: map['receipt_show_check_in_out'] is bool
          ? map['receipt_show_check_in_out'] as bool
          : _current.receiptShowCheckInOut,
      receiptShowSubtotalBreakdown: map['receipt_show_subtotal_breakdown'] is bool
          ? map['receipt_show_subtotal_breakdown'] as bool
          : _current.receiptShowSubtotalBreakdown,
      receiptShowExtraInfo: map['receipt_show_extra_info'] is bool
          ? map['receipt_show_extra_info'] as bool
          : _current.receiptShowExtraInfo,
      receiptShowSignatureLine: map['receipt_show_signature_line'] is bool
          ? map['receipt_show_signature_line'] as bool
          : _current.receiptShowSignatureLine,
      receiptShopNameLarge: map['receipt_shop_name_large'] is bool
          ? map['receipt_shop_name_large'] as bool
          : _current.receiptShopNameLarge,
      receiptTotalLarge: map['receipt_total_large'] is bool
          ? map['receipt_total_large'] as bool
          : _current.receiptTotalLarge,
      receiptDividerStyle: map['receipt_divider_style'] is String
          ? map['receipt_divider_style'] as String
          : _current.receiptDividerStyle,
      receiptFeedLines: map['receipt_feed_lines'] is num
          ? (map['receipt_feed_lines'] as num).toInt()
          : _current.receiptFeedLines,
      receiptAutoCut: map['receipt_auto_cut'] is bool ? map['receipt_auto_cut'] as bool : _current.receiptAutoCut,
      receiptCopies: map['receipt_copies'] is num ? (map['receipt_copies'] as num).toInt() : _current.receiptCopies,
      paperWidthMm: map['paper_width_mm'] is num ? (map['paper_width_mm'] as num).toInt() : _current.paperWidthMm,
      printAsciiOnly: map['print_ascii_only'] is bool ? map['print_ascii_only'] as bool : _current.printAsciiOnly,
      showStaffDetailOnReceipt:
          map['show_staff_detail'] is bool ? map['show_staff_detail'] as bool : _current.showStaffDetailOnReceipt,
      receiptStaffDisplayMode: map['receipt_staff_display_mode'] is String
          ? map['receipt_staff_display_mode'] as String
          : (map['show_staff_detail'] is bool
              ? ((map['show_staff_detail'] as bool) ? 'detail' : 'summary')
              : _current.receiptStaffDisplayMode),
      receiptStaffCustomLabel: map['receipt_staff_custom_label'] is String
          ? map['receipt_staff_custom_label'] as String
          : _current.receiptStaffCustomLabel,
      autoPromptPrintAfterCheckout: map['auto_prompt_print'] is bool
          ? map['auto_prompt_print'] as bool
          : _current.autoPromptPrintAfterCheckout,
      enableRoomOvertimeAlert:
          map['enable_room_overtime'] is bool ? map['enable_room_overtime'] as bool : _current.enableRoomOvertimeAlert,
      roomOvertimeMinutes: map['room_overtime_minutes'] is num
          ? (map['room_overtime_minutes'] as num).toInt()
          : _current.roomOvertimeMinutes,
      enableStaffOvertimeAlert: map['enable_staff_overtime'] is bool
          ? map['enable_staff_overtime'] as bool
          : _current.enableStaffOvertimeAlert,
      staffOvertimeMinutes: map['staff_overtime_minutes'] is num
          ? (map['staff_overtime_minutes'] as num).toInt()
          : _current.staffOvertimeMinutes,
      billingRoundingMode: map['billing_rounding_mode'] is String
          ? map['billing_rounding_mode'] as String
          : _current.billingRoundingMode,
      staffBillingRoundingMode: map['staff_billing_rounding_mode'] is String
          ? map['staff_billing_rounding_mode'] as String
          : _current.staffBillingRoundingMode,
      enablePriceRounding: map['enable_price_rounding'] is bool
          ? map['enable_price_rounding'] as bool
          : _current.enablePriceRounding,
      priceRoundingStep: map['price_rounding_step'] is num
          ? (map['price_rounding_step'] as num).toInt().clamp(1000, 1000000)
          : _current.priceRoundingStep,
      allowEditSessionTime: map['allow_edit_session_time'] is bool
          ? map['allow_edit_session_time'] as bool
          : _current.allowEditSessionTime,
      autoDownloadUpdate: true,
      updateRepo: kDefaultGitHubRepo,
      autoBackupGoogleDrive: true,
    );
    await save(merged, notifySync: false, overrideUpdatedAt: remoteUpdatedAt);
    return true;
  }
}
