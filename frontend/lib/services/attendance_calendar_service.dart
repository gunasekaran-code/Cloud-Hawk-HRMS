import '../models/attendance_calendar_model.dart';
import 'api_client.dart';

/// Where the Attendance Calendar page gets a month of attendance.
///
/// The app uses [instance]; swap in [DemoAttendanceCalendarService] to work
/// on the UI without the backend.
abstract class AttendanceCalendarService {
  static AttendanceCalendarService instance = ApiAttendanceCalendarService();

  /// The month containing [month].
  Future<AttendanceMonth> load(DateTime month);
}

/// Backed by `GET /attendance/calendar?month=YYYY-MM`, which returns the
/// month's attendance rows and holidays, each keyed by date.
class ApiAttendanceCalendarService implements AttendanceCalendarService {
  ApiAttendanceCalendarService({ApiClient? api})
      : _api = api ?? ApiClient.instance;

  final ApiClient _api;

  @override
  Future<AttendanceMonth> load(DateTime month) async {
    final first = DateTime(month.year, month.month);
    final data = _map(await _api.get('/attendance/calendar', query: {
      'month': '${first.year.toString().padLeft(4, '0')}-'
          '${first.month.toString().padLeft(2, '0')}',
    }));

    final holidays = <int, String>{};
    _keyed(data['holidays']).forEach((date, name) {
      final d = _date(date);
      if (d != null && d.year == first.year && d.month == first.month) {
        holidays[d.day] = '$name';
      }
    });

    final days = <int, CalendarDay>{};
    _keyed(data['days']).forEach((date, value) {
      final d = _date(date);
      final row = _map(value);
      if (d == null || d.year != first.year || d.month != first.month) return;
      final minutes = row['working_minutes'];
      days[d.day] = CalendarDay(
        date: d,
        status: DayStatus.fromApi(row['status']) ?? DayStatus.present,
        checkIn: _dateTime(row['check_in_time']),
        checkOut: _dateTime(row['check_out_time']),
        worked: minutes == null ? null : Duration(minutes: _int(minutes)),
        holidayName: holidays[d.day],
      );
    });
    // Holidays that weren't worked.
    holidays.forEach((day, name) {
      days.putIfAbsent(
        day,
        () => CalendarDay(
          date: DateTime(first.year, first.month, day),
          status: DayStatus.holiday,
          holidayName: name,
        ),
      );
    });

    final counts = <DayStatus, int>{};
    _map(data['counts']).forEach((key, value) {
      final status = DayStatus.fromApi(key);
      if (status != null) counts[status] = _int(value);
    });

    return AttendanceMonth(month: first, days: days, counts: counts);
  }

  /// A date-keyed object. PHP sends an empty one as `[]`.
  static Map<String, dynamic> _keyed(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : const {};

  static Map<String, dynamic> _map(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : const {};

  /// MySQL numbers often arrive as strings.
  static int _int(Object? value) =>
      (value is num ? value : num.tryParse('${value ?? ''}') ?? 0).round();

  /// "2026-11-03 09:58:00" in the server's time (Asia/Kolkata), read as
  /// local time.
  static DateTime? _dateTime(Object? value) =>
      value == null ? null : DateTime.tryParse('$value'.replaceFirst(' ', 'T'));

  static DateTime? _date(Object? value) {
    final d = _dateTime(value);
    return d == null ? null : DateTime(d.year, d.month, d.day);
  }
}

/// Sample attendance for any month: worked weekdays up to today, a couple of
/// late days and two holidays in October.
class DemoAttendanceCalendarService implements AttendanceCalendarService {
  DemoAttendanceCalendarService({DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  static const Duration _latency = Duration(milliseconds: 350);

  @override
  Future<AttendanceMonth> load(DateTime month) async {
    await Future<void>.delayed(_latency);
    final first = DateTime(month.year, month.month);
    final now = _clock();
    final today = DateTime(now.year, now.month, now.day);
    final holidays = {
      if (first.month == 10) ...{19: 'Saraswathi Pooja', 20: 'Vijayadasami'},
    };

    final days = <int, CalendarDay>{};
    final counts = <DayStatus, int>{};
    final daysInMonth = DateTime(first.year, first.month + 1, 0).day;
    for (var i = 1; i <= daysInMonth; i++) {
      final date = DateTime(first.year, first.month, i);
      if (holidays[i] case final name?) {
        days[i] = CalendarDay(
            date: date, status: DayStatus.holiday, holidayName: name);
        continue;
      }
      if (date.weekday == DateTime.sunday || !date.isBefore(today)) continue;

      final late = i % 15 == 1;
      final checkIn = late
          ? date.add(const Duration(hours: 12, minutes: 24))
          : date.add(Duration(hours: 9, minutes: 50 + i % 10));
      final status = late ? DayStatus.late : DayStatus.present;
      days[i] = CalendarDay(
        date: date,
        status: status,
        checkIn: checkIn,
        checkOut: date.add(const Duration(hours: 18, minutes: 37)),
        worked: Duration(hours: late ? 6 : 8, minutes: 13 + i % 30),
      );
      counts[status] = (counts[status] ?? 0) + 1;
    }
    return AttendanceMonth(month: first, days: days, counts: counts);
  }
}
