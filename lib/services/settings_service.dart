import 'package:shared_preferences/shared_preferences.dart';
import '../app_version.dart';
import '../models/models.dart';

class SettingsService {
  static final SettingsService instance = SettingsService._();
  SettingsService._();

  AppSettings _current = const AppSettings();
  AppSettings get current => _current;

  Future<AppSettings> load() async {
    final p = await SharedPreferences.getInstance();
    _current = AppSettings(
      shopName: p.getString('shop_name') ?? 'KARAOKE PRO - DNT',
      shopAddress: p.getString('shop_address') ?? 'Sơn La, Việt Nam',
      shopPhone: p.getString('shop_phone') ?? '09xx.xxx.xxx',
      receiptHeader: p.getString('receipt_header') ?? 'HÓA ĐƠN THANH TOÁN',
      receiptFooter: p.getString('receipt_footer') ?? 'Cảm ơn quý khách & Hẹn gặp lại!',
      paperWidthMm: p.getInt('paper_width_mm') ?? 58,
      printerType: p.getString('printer_type') ?? 'bluetooth',
      printerBluetoothName: p.getString('printer_bt_name') ?? '',
      printerBluetoothAddress: p.getString('printer_bt_addr') ?? '',
      printerLanIp: p.getString('printer_lan_ip') ?? '192.168.1.100',
      printerLanPort: p.getInt('printer_lan_port') ?? 9100,
      printAsciiOnly: p.getBool('print_ascii_only') ?? true,
      showStaffDetailOnReceipt: p.getBool('show_staff_detail') ?? true,
      autoPromptPrintAfterCheckout: p.getBool('auto_prompt_print') ?? true,
      enableRoomOvertimeAlert: p.getBool('enable_room_overtime') ?? true,
      roomOvertimeMinutes: p.getInt('room_overtime_minutes') ?? 120,
      enableStaffOvertimeAlert: p.getBool('enable_staff_overtime') ?? true,
      staffOvertimeMinutes: p.getInt('staff_overtime_minutes') ?? 120,
      billingRoundingMode: p.getString('billing_rounding_mode') ?? 'exact',
      autoDownloadUpdate: p.getBool('auto_download_update') ?? true,
      updateRepo: p.getString('update_repo') ?? kDefaultGitHubRepo,
      autoBackupGoogleDrive: p.getBool('auto_backup_google_drive') ?? true,
    );
    return _current;
  }

  Future<void> save(AppSettings s) async {
    _current = s;
    final p = await SharedPreferences.getInstance();
    await p.setString('shop_name', s.shopName);
    await p.setString('shop_address', s.shopAddress);
    await p.setString('shop_phone', s.shopPhone);
    await p.setString('receipt_header', s.receiptHeader);
    await p.setString('receipt_footer', s.receiptFooter);
    await p.setInt('paper_width_mm', s.paperWidthMm);
    await p.setString('printer_type', s.printerType);
    await p.setString('printer_bt_name', s.printerBluetoothName);
    await p.setString('printer_bt_addr', s.printerBluetoothAddress);
    await p.setString('printer_lan_ip', s.printerLanIp);
    await p.setInt('printer_lan_port', s.printerLanPort);
    await p.setBool('print_ascii_only', s.printAsciiOnly);
    await p.setBool('show_staff_detail', s.showStaffDetailOnReceipt);
    await p.setBool('auto_prompt_print', s.autoPromptPrintAfterCheckout);
    await p.setBool('enable_room_overtime', s.enableRoomOvertimeAlert);
    await p.setInt('room_overtime_minutes', s.roomOvertimeMinutes);
    await p.setBool('enable_staff_overtime', s.enableStaffOvertimeAlert);
    await p.setInt('staff_overtime_minutes', s.staffOvertimeMinutes);
    await p.setString('billing_rounding_mode', s.billingRoundingMode);
    await p.setBool('auto_download_update', s.autoDownloadUpdate);
    await p.setString('update_repo', s.updateRepo);
    await p.setBool('auto_backup_google_drive', s.autoBackupGoogleDrive);
  }
}
