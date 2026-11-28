/// This year's allowance for one leave type (`GET /leaves/balance` row).
class LeaveBalance {
  final int typeId;
  final String type;

  /// Days allowed per year; null for a type with no limit (e.g. Work From
  /// Home).
  final int? allowed;

  /// Approved days taken this year.
  final int used;

  const LeaveBalance({
    required this.typeId,
    required this.type,
    required this.allowed,
    this.used = 0,
  });

  bool get isInfinite => allowed == null;

  /// Days still available; null when unlimited.
  int? get left => allowed == null ? null : (allowed! - used).clamp(0, allowed!);
}

enum LeaveStatus {
  pending('Pending'),
  approved('Approved'),
  rejected('Rejected'),
  cancelled('Cancelled');

  const LeaveStatus(this.label);
  final String label;

  String get apiValue => name;

  static LeaveStatus fromApi(Object? value) => values.firstWhere(
        (s) => s.name == value,
        orElse: () => LeaveStatus.pending,
      );

  /// The filter label ("All", "Pending" …) as a status; null for "All".
  static LeaveStatus? fromLabel(String label) {
    for (final s in values) {
      if (s.label == label) return s;
    }
    return null;
  }
}

/// One leave request (`leaves` row).
class LeaveRequest {
  final String id;

  /// The leave type's name; "Leave" when none was chosen.
  final String type;
  final DateTime from;
  final DateTime to;

  /// Working days only — the server leaves out Sundays and holidays.
  final int days;
  final String reason;
  final LeaveStatus status;

  /// The reviewer's note on an approval or rejection.
  final String? adminRemarks;

  const LeaveRequest({
    required this.id,
    required this.type,
    required this.from,
    required this.to,
    required this.days,
    required this.reason,
    this.status = LeaveStatus.pending,
    this.adminRemarks,
  });

  bool get canCancel => status == LeaveStatus.pending;
}

/// What the employee fills in to apply for leave.
class NewLeave {
  final LeaveBalance type;
  final DateTime from;
  final DateTime to;
  final String reason;

  const NewLeave({
    required this.type,
    required this.from,
    required this.to,
    required this.reason,
  });

  /// Days in the range not counting Sundays, the company's week off. The
  /// server also leaves out holidays, so it may count fewer.
  int get daysExcludingSundays {
    var days = 0;
    for (var d = DateTime(from.year, from.month, from.day);
        !d.isAfter(to);
        d = DateTime(d.year, d.month, d.day + 1)) {
      if (d.weekday != DateTime.sunday) days++;
    }
    return days;
  }
}

/// The newest requests first, and how many there are in all.
class LeavePage {
  final List<LeaveRequest> requests;
  final int total;

  const LeavePage({required this.requests, required this.total});

  bool get hasMore => requests.length < total;
}
