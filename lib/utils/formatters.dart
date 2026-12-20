import 'package:intl/intl.dart';

final _vndFormatter = NumberFormat('#,##0', 'vi_VN');
final _timeFormatter = DateFormat('HH:mm');
final _dateFormatter = DateFormat('dd/MM/yyyy');
final _dateTimeFormatter = DateFormat('dd/MM/yyyy HH:mm');

String formatVnd(num amount) {
  return '${_vndFormatter.format(amount.round())}đ';
}

String formatNumber(num value) {
  return _vndFormatter.format(value.round());
}

String formatTime(DateTime dt) => _timeFormatter.format(dt);
String formatDate(DateTime dt) => _dateFormatter.format(dt);
String formatDateTime(DateTime dt) => _dateTimeFormatter.format(dt);

String formatDurationHms(Duration d) {
  final totalSeconds = d.inSeconds < 0 ? 0 : d.inSeconds;
  final h = totalSeconds ~/ 3600;
  final m = (totalSeconds % 3600) ~/ 60;
  final s = totalSeconds % 60;
  return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}

String formatDurationVi(Duration d) {
  final totalMinutes = d.inMinutes < 0 ? 0 : d.inMinutes;
  final h = totalMinutes ~/ 60;
  final m = totalMinutes % 60;
  if (h == 0) return '$m phút';
  if (m == 0) return '$h giờ';
  return '$h giờ $m phút';
}

String formatMinutesVi(int totalMinutes) {
  return formatDurationVi(Duration(minutes: totalMinutes < 0 ? 0 : totalMinutes));
}

/// Calculates hourly fee based on billing rounding mode:
/// - 'hour': round up to full hour (crossing 1:00:00 -> bills 2 hours)
/// - 'exact': round up to full minute (crossing 0:01:00 -> bills 2 minutes)
/// - 'second': exact down to every second
/// - 'block15': round up to 15-minute blocks
/// - 'block30': round up to 30-minute blocks
/// - 'min60': minimum 60 minutes, then exact by minute
double calculateHourlyCharge(
  Duration duration,
  double hourlyRate,
  String roundingMode, {
  String unit = 'giờ',
}) {
  if (hourlyRate <= 0) return 0;
  final normalizedUnit = unit.trim().toLowerCase();

  // Fixed flat fee per visit/shift regardless of duration
  if (normalizedUnit == 'lượt') {
    if (hourlyRate >= 1000) {
      return (hourlyRate / 1000).round() * 1000.0;
    }
    return hourlyRate.roundToDouble();
  }

  final rawSeconds = duration.inSeconds < 0 ? 0 : duration.inSeconds;
  if (rawSeconds == 0) return 0;

  double rawAmount;
  if (normalizedUnit == 'phút') {
    final billableMinutes = (rawSeconds / 60).ceil();
    rawAmount = billableMinutes * hourlyRate;
  } else if (normalizedUnit == 'block 15 phút') {
    final billableMinutes = (rawSeconds / 60).ceil();
    final blocks = (billableMinutes + 14) ~/ 15;
    rawAmount = blocks * hourlyRate;
  } else if (normalizedUnit == 'block 30 phút') {
    final billableMinutes = (rawSeconds / 60).ceil();
    final blocks = (billableMinutes + 29) ~/ 30;
    rawAmount = blocks * hourlyRate;
  } else if (roundingMode == 'second') {
    rawAmount = (rawSeconds / 3600.0) * hourlyRate;
  } else if (roundingMode == 'hour') {
    final billableHours = (rawSeconds / 3600).ceil();
    rawAmount = billableHours * hourlyRate;
  } else {
    int billableMinutes = (rawSeconds / 60).ceil();
    switch (roundingMode) {
      case 'block15':
        billableMinutes = ((billableMinutes + 14) ~/ 15) * 15;
        break;
      case 'block30':
        billableMinutes = ((billableMinutes + 29) ~/ 30) * 30;
        break;
      case 'min60':
        if (billableMinutes < 60) billableMinutes = 60;
        break;
      case 'exact':
      default:
        break;
    }
    rawAmount = (billableMinutes / 60.0) * hourlyRate;
  }

  // Round to nearest 1,000 VND for practical cash checkout if >= 1000, else nearest 1
  if (rawAmount >= 1000) {
    return (rawAmount / 1000).round() * 1000.0;
  }
  return rawAmount.roundToDouble();
}

String roundingModeLabel(String mode) {
  switch (mode) {
    case 'hour':
      return 'Theo giờ (qua giờ tính giờ tiếp)';
    case 'second':
      return 'Theo giây (chính xác từng giây)';
    case 'block15':
      return 'Làm tròn block 15 phút';
    case 'block30':
      return 'Làm tròn block 30 phút';
    case 'min60':
      return 'Tối thiểu 1 giờ, sau đó theo phút';
    case 'exact':
    default:
      return 'Theo phút (qua phút tính phút tiếp)';
  }
}

/// Converts Vietnamese accented characters to clean ASCII for ESC/POS thermal printers and standard PDF fonts.
String removeVietnameseDiacritics(String input) {
  const withDia =
      'àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ'
      'ÀÁẠẢÃÂẦẤẬẨẪĂẰẮẶẲẴÈÉẸẺẼÊỀẾỆỂỄÌÍỊỈĨÒÓỌỎÕÔỒỐỘỔỖƠỜỚỢỞỠÙÚỤỦŨƯỪỨỰỬỮỲÝỴỶỸĐ';
  const withoutDia =
      'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd'
      'AAAAAAAAAAAAAAAAAEEEEEEEEEEEIIIIIOOOOOOOOOOOOOOOOOUUUUUUUUUUUYYYYYD';

  final buffer = StringBuffer();
  for (int i = 0; i < input.length; i++) {
    final ch = input[i];
    final idx = withDia.indexOf(ch);
    buffer.write(idx >= 0 ? withoutDia[idx] : ch);
  }
  return buffer.toString();
}
