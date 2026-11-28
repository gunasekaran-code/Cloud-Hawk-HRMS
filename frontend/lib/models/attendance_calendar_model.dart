/// What a calendar day shows, worked or not.
enum DayStatus {
  present('Present'),
  late('Late'),
  halfDay('Half day'),
  wfh('WFH'),
  leave('Leave'),
  absent('Absent'),
  holiday('Holiday'),
  weekOff('Week off'),

  /// Nothing recorded: a future day, or today before checking in.
  none('No record');

  const DayStatus(this.label);
  final String label;

  /// The backend's `attendance.status` value.
  static DayStatus? fromApi(Object? value) => switch (value) {
        'present' => DayStatus.present,
        'late' => DayStatus.late,
        'half_day' => DayStatus.halfDay,
        'wfh' => DayStatus.wfh,
        'leave' => DayStatus.leave,
        'absent' => DayStatus.absent,
        _ => null,
      };

  /// A day that was worked, so it has check-in times and hours.
  bool get isWorked =>
      this == present || this == late || this == halfDay || this == wfh;
}

/// One day on the attendance calendar.
class CalendarDay {
  final DateTime date;
  final DayStatus status;
  final DateTime? checkIn;
  final DateTime? checkOut;

  /// Null until the day is checked out.
  final Duration? worked;

  /// The holiday's name, also set when a holiday was worked anyway.
  final String? holidayName;

  const CalendarDay({
    required this.date,
    this.status = DayStatus.none,
    this.checkIn,
    this.checkOut,
    this.worked,
    this.holidayName,
  });

  /// The short note shown for a holiday or week off.
  String? get note => switch (status) {
        DayStatus.holiday => holidayName ?? 'Holiday',
        DayStatus.weekOff => 'Week Off',
        _ => holidayName,
      };
}

/// A month of attendance (`GET /attendance/calendar?month=YYYY-MM`).
class AttendanceMonth {
  /// The 1st of the month.
  final DateTime month;

  /// Day of the month (1-based) -> that day. Days with nothing on them
  /// can be missing; [dayOf] fills them in.
  final Map<int, CalendarDay> days;

  /// Recorded days per status, as the server counted them.
  final Map<DayStatus, int> counts;

  const AttendanceMonth({
    required this.month,
    this.days = const {},
    this.counts = const {},
  });

  int count(DayStatus status) => counts[status] ?? 0;

  /// The day's entry; an unrecorded Sunday is the company's week off.
  CalendarDay dayOf(int day) {
    final known = days[day];
    if (known != null) return known;
    final date = DateTime(month.year, month.month, day);
    return CalendarDay(
      date: date,
      status: date.weekday == DateTime.sunday ? DayStatus.weekOff : DayStatus.none,
    );
  }
}
