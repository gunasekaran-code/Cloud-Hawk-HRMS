import '../models/employee_dashboard.dart';
import 'api_client.dart';
import 'auth_service.dart';

/// Where the employee dashboard gets its data. Check-in and check-out need a
/// selfie and location, so they happen on the Mark Attendance page.
///
/// The app uses [instance]; swap in [DemoEmployeeDashboardRepository] to
/// work on the UI without the backend.
abstract class EmployeeDashboardRepository {
  static EmployeeDashboardRepository instance = ApiEmployeeDashboardRepository();

  Future<EmployeeDashboardData> load();
}

/// Reads `GET /dashboard/employee`, plus the holiday list, celebrations and
/// unread counts that endpoint leaves out. Only the dashboard call is
/// required; if an extra one fails its card simply stays empty.
class ApiEmployeeDashboardRepository implements EmployeeDashboardRepository {
  ApiEmployeeDashboardRepository({ApiClient? api})
      : _api = api ?? ApiClient.instance;

  final ApiClient _api;

  @override
  Future<EmployeeDashboardData> load() async {
    final year = DateTime.now().year;
    final responses = await Future.wait([
      _api.get('/dashboard/employee'),
      _optional(_api.get('/holidays', query: {'year': '$year'})),
      _optional(_api.get('/holidays', query: {'year': '${year + 1}'})),
      _optional(_api.get('/celebrations', query: {'days': '60'})),
      _optional(_api.get('/notifications')),
      _optional(_api.get('/messages/unread')),
    ]);
    final dash = _map(responses[0]);
    final todayBlock = _map(dash['today']);
    final todayDate = _date(todayBlock['date']) ?? _dateOnly(DateTime.now());
    final todayRow = todayBlock['attendance'] is Map
        ? _map(todayBlock['attendance'])
        : null;
    final todayStatus = AttendanceStatus.fromApi(todayRow?['status']);
    final todayMinutes = _int(todayRow?['working_minutes']);

    // The month's figures include today's row; the model adds today itself.
    final monthly = _map(dash['monthly']);
    final counts = <AttendanceStatus, int>{};
    _map(monthly['counts']).forEach((key, value) {
      final status = AttendanceStatus.fromApi(key);
      if (status != null) counts[status] = _int(value);
    });
    if (todayStatus != null && (counts[todayStatus] ?? 0) > 0) {
      counts[todayStatus] = counts[todayStatus]! - 1;
    }
    final monthMinutes = _int(monthly['total_work_minutes']) - todayMinutes;

    final payroll = _map(dash['payroll']);
    final user = AuthService.instance.user.value;
    final notice = dash['latest_announcement'];

    // The holiday list for both years when it loaded, else the next few
    // that come with the dashboard.
    final holidays = [
      for (final r in [responses[1], responses[2]])
        if (r is List)
          for (final h in r)
            if (_date(_map(h)['occurs_on']) case final date?)
              Holiday(name: '${_map(h)['name']}', date: date),
    ];
    if (holidays.isEmpty) {
      for (final h in _list(dash['upcoming_holidays'])) {
        final date = _date(h['holiday_date']);
        if (date != null) holidays.add(Holiday(name: '${h['name']}', date: date));
      }
    }

    return EmployeeDashboardData(
      employee: EmployeeProfile(
        name: user?.fullName ?? 'Employee',
        designation: user?.designation ?? user?.roleName ?? 'Employee',
      ),
      today: TodayAttendance(
        checkIn: _dateTime(todayRow?['check_in_time']),
        checkOut: _dateTime(todayRow?['check_out_time']),
        status: todayStatus,
        recordedWorked: todayRow?['working_minutes'] == null
            ? null
            : Duration(minutes: todayMinutes),
      ),
      month: MonthAttendance(
        workingDays: _int(monthly['days_in_month']),
        hoursPerDay: Duration(
            minutes: (_num(monthly['full_day_hours'] ?? 8) * 60).round()),
        workedBeforeToday: Duration(minutes: monthMinutes < 0 ? 0 : monthMinutes),
        counts: counts,
      ),
      payslip: PayslipEstimate(
        monthlySalary: _num(payroll['monthly_salary']).toDouble(),
        paidDays: _days(payroll['paid_days']),
        workingDays: _int(payroll['working_days']),
        overtimePay: _num(payroll['overtime_incentive']).toDouble(),
        overtime: Duration(minutes: _int(payroll['overtime_minutes'])),
        // Extra earnings set by HR are netted in so the net pay matches the
        // server's.
        deductions: (_num(payroll['deductions']) -
                _num(payroll['additional_earnings']))
            .toDouble(),
        lopDays: _days(payroll['lop_days']),
      ),
      notices: [
        if (notice is Map)
          Notice(
            title: '${notice['title'] ?? ''}',
            body: '${notice['body'] ?? ''}',
            author: '${notice['author'] ?? 'HR Team'}',
            postedOn: _dateTime(notice['created_at']) ?? todayDate,
            pinned: _int(notice['pinned']) == 1,
          ),
      ],
      tasks: [
        for (final t in _list(dash['my_tasks']))
          TaskItem(title: '${t['title'] ?? ''}', dueOn: _date(t['due_date'])),
      ],
      holidays: holidays,
      recentAttendance: [
        for (final r in _list(dash['recent_attendance']))
          if (_date(r['attendance_date']) case final date?
              when date != todayDate)
            AttendanceRecord(
              date: date,
              checkIn: _dateTime(r['check_in_time']),
              checkOut: _dateTime(r['check_out_time']),
              status: AttendanceStatus.fromApi(r['status']) ??
                  AttendanceStatus.present,
            ),
      ],
      celebrations: _celebrations(responses[3], todayDate),
      openTaskCount: _int(dash['open_tasks_count']),
      openTickets: _int(dash['open_tickets_count']),
      pendingLeaves: _int(dash['pending_leaves']),
      unreadNotifications: _int(_map(responses[4])['unread_count']),
      unreadMessages: _int(_map(responses[5])['unread_total']),
    );
  }

  /// `GET /celebrations`: today's birthdays and work anniversaries, then the
  /// upcoming ones.
  static List<Celebration> _celebrations(Object? data, DateTime today) {
    final json = _map(data);
    final todayLists = _map(json['today']);
    Celebration make(Map<String, dynamic> c, CelebrationKind kind, DateTime date) =>
        Celebration(
          name: '${c['full_name'] ?? ''}',
          kind: kind,
          date: date,
          years: c['years'] == null ? null : _int(c['years']),
        );

    return [
      for (final c in _list(todayLists['birthdays']))
        make(c, CelebrationKind.birthday, today),
      for (final c in _list(todayLists['anniversaries']))
        make(c, CelebrationKind.workAnniversary, today),
      for (final c in _list(json['upcoming']))
        if (_date(c['date']) case final date?)
          make(
            c,
            c['type'] == 'anniversary'
                ? CelebrationKind.workAnniversary
                : CelebrationKind.birthday,
            date,
          ),
    ];
  }

  static Future<Object?> _optional(Future<dynamic> call) async {
    try {
      return await call;
    } catch (_) {
      return null;
    }
  }

  static Map<String, dynamic> _map(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : const {};

  static List<Map<String, dynamic>> _list(Object? value) => value is List
      ? [for (final v in value) if (v is Map) Map<String, dynamic>.from(v)]
      : const [];

  /// PHP/MySQL numbers sometimes arrive as strings ("12", "7.5").
  static num _num(Object? value) => value is num
      ? value
      : num.tryParse('${value ?? ''}') ?? 0;

  static int _int(Object? value) => _num(value).round();

  /// Day counts: half days stay as .5, whole numbers drop the ".0".
  static num _days(Object? value) {
    final n = _num(value);
    return n == n.roundToDouble() ? n.round() : n;
  }

  /// "2026-11-03 09:58:00" in the server's time (Asia/Kolkata), read as
  /// local time.
  static DateTime? _dateTime(Object? value) {
    if (value == null) return null;
    return DateTime.tryParse('$value'.replaceFirst(' ', 'T'));
  }

  static DateTime? _date(Object? value) {
    final d = _dateTime(value);
    return d == null ? null : _dateOnly(d);
  }

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);
}

/// Believable sample data built around today's date, for building the UI
/// before the backend exists. Check-ins and check-outs are kept in memory.
class DemoEmployeeDashboardRepository implements EmployeeDashboardRepository {
  DemoEmployeeDashboardRepository({DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  static const Duration _latency = Duration(milliseconds: 350);

  TodayAttendance? _today;

  @override
  Future<EmployeeDashboardData> load() async {
    await Future<void>.delayed(_latency);
    final now = _clock();
    final today = DateTime(now.year, now.month, now.day);

    // Start the day already checked in at 09:58 when it's past that.
    _today ??= () {
      final checkIn = today.add(const Duration(hours: 9, minutes: 58));
      return now.isAfter(checkIn)
          ? TodayAttendance(checkIn: checkIn)
          : const TodayAttendance();
    }();

    final holidays = [..._holidaysIn(now.year), ..._holidaysIn(now.year + 1)];
    final holidayDates = {for (final h in holidays) h.date};
    bool isWorkingDay(DateTime d) =>
        d.weekday != DateTime.sunday && !holidayDates.contains(d);

    // Every working day from the start of last month up to yesterday.
    final records = <AttendanceRecord>[];
    for (var d = DateTime(today.year, today.month - 1, 1);
        d.isBefore(today);
        d = DateTime(d.year, d.month, d.day + 1)) {
      if (isWorkingDay(d)) records.add(_recordFor(d));
    }

    final thisMonth = records.where((r) => r.date.month == today.month);
    final counts = <AttendanceStatus, int>{};
    var worked = Duration.zero;
    for (final r in thisMonth) {
      counts[r.status] = (counts[r.status] ?? 0) + 1;
      worked += r.worked ?? Duration.zero;
    }

    var workingDays = 0;
    for (var d = DateTime(today.year, today.month, 1);
        d.month == today.month;
        d = DateTime(d.year, d.month, d.day + 1)) {
      if (isWorkingDay(d)) workingDays++;
    }

    return EmployeeDashboardData(
      employee: const EmployeeProfile(
        name: 'Guna Sekaran V',
        designation: 'Software Engineer',
      ),
      today: _today!,
      month: MonthAttendance(
        workingDays: workingDays,
        workedBeforeToday: worked,
        counts: counts,
      ),
      payslip: PayslipEstimate(
        monthlySalary: 15000,
        paidDays: thisMonth.length + (_today!.checkIn != null ? 1 : 0),
        workingDays: workingDays,
      ),
      notices: [
        Notice(
          title: 'Quarterly Town Hall',
          body: 'All-hands meeting on Friday at 4 PM in the main hall.',
          author: 'HR Team',
          postedOn: today.subtract(const Duration(days: 3)),
          pinned: true,
        ),
      ],
      holidays: holidays,
      recentAttendance: records.reversed.take(6).toList(),
      celebrations: [
        Celebration(
          name: 'Priya Raman',
          kind: CelebrationKind.birthday,
          date: today.add(const Duration(days: 9)),
        ),
        Celebration(
          name: 'Arun Kumar',
          kind: CelebrationKind.workAnniversary,
          date: today.add(const Duration(days: 28)),
          years: 3,
        ),
      ],
      unreadNotifications: 15,
    );
  }

  /// Punch times that vary from day to day but are the same on every load:
  /// mostly on time, now and then a late start.
  static AttendanceRecord _recordFor(DateTime day) {
    final seed = day.day * 7 + day.month * 13;
    final late = seed % 11 == 4;
    final checkIn = late
        ? day.add(Duration(hours: 12, minutes: 10 + seed % 30))
        : day.add(Duration(hours: 9, minutes: 40 + seed % 19));
    final checkOut = day.add(Duration(hours: 18, minutes: 30 + seed % 9));
    return AttendanceRecord(
      date: day,
      checkIn: checkIn,
      checkOut: checkOut,
      status: late ? AttendanceStatus.late : AttendanceStatus.present,
    );
  }

  static List<Holiday> _holidaysIn(int year) => [
        Holiday(name: "New Year's Day", date: DateTime(year, 1, 1)),
        Holiday(name: 'Pongal', date: DateTime(year, 1, 15)),
        Holiday(name: 'Republic Day', date: DateTime(year, 1, 26)),
        Holiday(name: 'Tamil New Year', date: DateTime(year, 4, 14)),
        Holiday(name: 'May Day', date: DateTime(year, 5, 1)),
        Holiday(name: 'Independence Day', date: DateTime(year, 8, 15)),
        Holiday(name: 'Gandhi Jayanti', date: DateTime(year, 10, 2)),
        Holiday(name: 'Christmas', date: DateTime(year, 12, 25)),
      ];
}
