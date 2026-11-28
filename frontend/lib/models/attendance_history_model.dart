import 'employee_dashboard.dart' show AttendanceStatus;

export 'employee_dashboard.dart' show AttendanceStatus;

/// One page of the employee's attendance history, newest first
/// (`GET /attendance/history`).
class AttendanceHistoryPage {
  final List<AttendanceHistoryRecord> records;

  /// 1-based.
  final int page;
  final int perPage;

  /// Records matching the filters, across all pages.
  final int total;

  const AttendanceHistoryPage({
    required this.records,
    required this.page,
    required this.perPage,
    required this.total,
  });

  static const empty =
      AttendanceHistoryPage(records: [], page: 1, perPage: 10, total: 0);

  int get totalPages => total == 0 ? 1 : (total / perPage).ceil();
  bool get hasPrevious => page > 1;
  bool get hasNext => page < totalPages;

  /// 1-based positions of the first and last record shown, e.g. 11–20.
  int get firstIndex => records.isEmpty ? 0 : (page - 1) * perPage + 1;
  int get lastIndex => records.isEmpty ? 0 : firstIndex + records.length - 1;

  /// Today's row is still counting up.
  bool get hasLiveRecord => records.any((r) => r.inProgress);
}

/// How a late check-in was reviewed, when the company asks for approval.
enum LateApproval {
  /// No approval needed.
  none,
  pending,
  approved,
  rejected;

  static LateApproval fromApi(Object? value) => switch (value) {
        'pending' => LateApproval.pending,
        'approved' => LateApproval.approved,
        'rejected' => LateApproval.rejected,
        _ => LateApproval.none,
      };
}

/// One day of attendance (`attendance` row with its sessions summed up).
class AttendanceHistoryRecord {
  final DateTime date;

  /// First check-in of the day; null on an absent or leave day.
  final DateTime? checkIn;

  /// Last check-out; null while working or when it was never recorded.
  final DateTime? checkOut;

  /// Time worked across the day's sessions. Live while [inProgress];
  /// null when unknown (see [missedCheckout]).
  final Duration? worked;

  /// Time worked past the office end time.
  final Duration overtime;

  final AttendanceStatus status;
  final bool isLate;

  /// Why the employee was late, e.g. "Others: Bus delay".
  final String? lateReason;
  final LateApproval lateApproval;

  /// Every session's work summary, one per line.
  final String? workSummary;

  /// Today, still checked in.
  final bool inProgress;

  /// A past day that was never checked out.
  final bool missedCheckout;

  const AttendanceHistoryRecord({
    required this.date,
    required this.status,
    this.checkIn,
    this.checkOut,
    this.worked,
    this.overtime = Duration.zero,
    this.isLate = false,
    this.lateReason,
    this.lateApproval = LateApproval.none,
    this.workSummary,
    this.inProgress = false,
    this.missedCheckout = false,
  });
}
