/// Everything the employee dashboard shows, as one snapshot from the server.
/// Figures that move with the clock (hours worked today, the month's
/// progress) are worked out from it at render time.
class EmployeeDashboardData {
  final EmployeeProfile employee;
  final TodayAttendance today;
  final MonthAttendance month;
  final PayslipEstimate payslip;
  final List<Notice> notices;
  final List<TaskItem> tasks;
  final List<Holiday> holidays;

  /// Newest first, not including today.
  final List<AttendanceRecord> recentAttendance;
  final List<Celebration> celebrations;

  /// All open tasks; [tasks] may hold only the first few.
  final int? openTaskCount;
  final int openTickets;
  final int pendingLeaves;
  final int unreadNotifications;
  final int unreadMessages;

  const EmployeeDashboardData({
    required this.employee,
    required this.today,
    required this.month,
    required this.payslip,
    this.notices = const [],
    this.tasks = const [],
    this.holidays = const [],
    this.recentAttendance = const [],
    this.celebrations = const [],
    this.openTaskCount,
    this.openTickets = 0,
    this.pendingLeaves = 0,
    this.unreadNotifications = 0,
    this.unreadMessages = 0,
  });

  EmployeeDashboardData copyWith({TodayAttendance? today}) {
    return EmployeeDashboardData(
      employee: employee,
      today: today ?? this.today,
      month: month,
      payslip: payslip,
      notices: notices,
      tasks: tasks,
      holidays: holidays,
      recentAttendance: recentAttendance,
      celebrations: celebrations,
      openTaskCount: openTaskCount,
      openTickets: openTickets,
      pendingLeaves: pendingLeaves,
      unreadNotifications: unreadNotifications,
      unreadMessages: unreadMessages,
    );
  }

  int get openTasks => openTaskCount ?? tasks.length;

  /// Today's status once checked in: as recorded by the server, else late
  /// after the shift's grace period.
  AttendanceStatus? get todayStatus {
    final checkIn = today.checkIn;
    if (checkIn == null) return null;
    if (today.status != null) return today.status;
    final lateAfter = DateTime(checkIn.year, checkIn.month, checkIn.day)
        .add(month.shiftStart + month.lateGrace);
    return checkIn.isAfter(lateAfter)
        ? AttendanceStatus.late
        : AttendanceStatus.present;
  }

  /// The month's day counts with today included once checked in.
  int countWithToday(AttendanceStatus status) =>
      month.count(status) + (todayStatus == status ? 1 : 0);

  /// Days attended so far this month, today included.
  int get daysAttended => [
        AttendanceStatus.present,
        AttendanceStatus.late,
        AttendanceStatus.halfDay,
        AttendanceStatus.wfh,
      ].fold(0, (sum, s) => sum + countWithToday(s));

  /// Hours worked this month as of [now].
  Duration monthWorked(DateTime now) =>
      month.workedBeforeToday + today.workedAt(now);

  /// Upcoming holidays, soonest first.
  List<Holiday> upcomingHolidays(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    return holidays.where((h) => !h.date.isBefore(today)).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
  }
}

class EmployeeProfile {
  final String name;
  final String designation;

  /// Base64 image, as [UserAvatar] expects.
  final String? avatarUrl;

  const EmployeeProfile({
    required this.name,
    required this.designation,
    this.avatarUrl,
  });

  String get firstName => name.trim().split(RegExp(r'\s+')).first;
}

enum AttendanceStatus {
  present('Present'),
  late('Late'),
  halfDay('Half Day'),
  wfh('WFH'),
  leave('Leave'),
  absent('Absent');

  const AttendanceStatus(this.label);
  final String label;

  /// The backend's `attendance.status` value, e.g. `half_day`.
  String get apiValue => switch (this) {
        AttendanceStatus.halfDay => 'half_day',
        _ => name,
      };

  /// The backend's `attendance.status` value.
  static AttendanceStatus? fromApi(Object? value) => switch (value) {
        'present' => AttendanceStatus.present,
        'late' => AttendanceStatus.late,
        'half_day' => AttendanceStatus.halfDay,
        'wfh' => AttendanceStatus.wfh,
        'leave' => AttendanceStatus.leave,
        'absent' => AttendanceStatus.absent,
        _ => null,
      };
}

class TodayAttendance {
  final DateTime? checkIn;
  final DateTime? checkOut;

  /// Set by the server once the day is recorded.
  final AttendanceStatus? status;

  /// Worked time the server worked out at check-out (breaks excluded).
  final Duration? recordedWorked;

  const TodayAttendance({
    this.checkIn,
    this.checkOut,
    this.status,
    this.recordedWorked,
  });

  bool get isWorking => checkIn != null && checkOut == null;
  bool get isDone => checkOut != null;

  Duration workedAt(DateTime now) {
    if (isDone && recordedWorked != null) return recordedWorked!;
    final start = checkIn;
    if (start == null) return Duration.zero;
    final worked = (checkOut ?? now).difference(start);
    return worked.isNegative ? Duration.zero : worked;
  }
}

class MonthAttendance {
  /// Working days in the whole month (week-offs and holidays excluded).
  final int workingDays;
  final Duration hoursPerDay;

  /// Shift start as an offset from midnight, e.g. 10:00.
  final Duration shiftStart;

  /// How long after [shiftStart] a check-in still counts as on time.
  final Duration lateGrace;

  /// Worked before today; today's hours are added live.
  final Duration workedBeforeToday;

  /// Day counts before today.
  final Map<AttendanceStatus, int> counts;

  const MonthAttendance({
    required this.workingDays,
    this.hoursPerDay = const Duration(hours: 8),
    this.shiftStart = const Duration(hours: 10),
    this.lateGrace = Duration.zero,
    this.workedBeforeToday = Duration.zero,
    this.counts = const {},
  });

  Duration get target => hoursPerDay * workingDays;

  int count(AttendanceStatus status) => counts[status] ?? 0;
}

class PayslipEstimate {
  final double monthlySalary;

  /// Whole or half days (half days count 0.5).
  final num paidDays;
  final int workingDays;
  final double overtimePay;
  final Duration overtime;
  final double deductions;
  final num lopDays;

  const PayslipEstimate({
    required this.monthlySalary,
    required this.paidDays,
    required this.workingDays,
    this.overtimePay = 0,
    this.overtime = Duration.zero,
    this.deductions = 0,
    this.lopDays = 0,
  });

  double get perDay => workingDays == 0 ? 0 : monthlySalary / workingDays;
  double get netPay => monthlySalary + overtimePay - deductions;
}

class Notice {
  final String title;
  final String body;
  final String author;
  final DateTime postedOn;
  final bool pinned;

  const Notice({
    required this.title,
    required this.body,
    required this.author,
    required this.postedOn,
    this.pinned = false,
  });
}

class TaskItem {
  final String title;
  final DateTime? dueOn;

  const TaskItem({required this.title, this.dueOn});
}

class Holiday {
  final String name;
  final DateTime date;

  const Holiday({required this.name, required this.date});
}

class AttendanceRecord {
  final DateTime date;
  final DateTime? checkIn;
  final DateTime? checkOut;
  final AttendanceStatus status;

  const AttendanceRecord({
    required this.date,
    required this.status,
    this.checkIn,
    this.checkOut,
  });

  Duration? get worked => checkIn != null && checkOut != null
      ? checkOut!.difference(checkIn!)
      : null;
}

enum CelebrationKind { birthday, workAnniversary }

class Celebration {
  final String name;
  final CelebrationKind kind;

  /// The next occurrence.
  final DateTime date;

  /// Completed years, for work anniversaries.
  final int? years;
  final String? avatarUrl;

  const Celebration({
    required this.name,
    required this.kind,
    required this.date,
    this.years,
    this.avatarUrl,
  });
}
