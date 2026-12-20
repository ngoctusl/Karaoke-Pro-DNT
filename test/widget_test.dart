import 'package:flutter_test/flutter_test.dart';
import 'package:karaoke_pro_dnt/utils/formatters.dart';

void main() {
  test('Vietnamese diacritic removal and hourly charge calculation', () {
    expect(removeVietnameseDiacritics('Phòng VIP 1 - Hóa đơn'), 'Phong VIP 1 - Hoa don');
    expect(
      calculateHourlyCharge(const Duration(minutes: 90), 200000, 'exact'),
      300000,
    );
    expect(
      calculateHourlyCharge(const Duration(minutes: 20), 200000, 'min60'),
      200000,
    );
  });
}
