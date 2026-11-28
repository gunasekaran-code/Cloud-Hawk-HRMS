import 'package:intl/intl.dart';

final NumberFormat _rupees =
    NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);

/// ₹1,50,000 — Indian digit grouping, no paise.
String formatRupees(num amount) => _rupees.format(amount);

/// Hours and minutes as a clock reading: 00:51, 199:09.
String formatClock(Duration d) {
  final minutes = d.inMinutes.abs();
  final h = (minutes ~/ 60).toString().padLeft(2, '0');
  final m = (minutes % 60).toString().padLeft(2, '0');
  return '${d.isNegative ? '-' : ''}$h:$m';
}

/// 8h 48m, or 0h 51m under an hour.
String formatHoursMinutes(Duration d) {
  final minutes = d.inMinutes.abs();
  return '${minutes ~/ 60}h ${minutes % 60}m';
}

/// 09:58 (24-hour).
String formatTime(DateTime t) => DateFormat('HH:mm').format(t);

/// 02/11/2026.
String formatDate(DateTime d) => DateFormat('dd/MM/yyyy').format(d);

/// 85 m under a kilometre, 2.4 km beyond.
String formatDistance(double meters) => meters < 1000
    ? '${meters.round()} m'
    : '${(meters / 1000).toStringAsFixed(1)} km';
