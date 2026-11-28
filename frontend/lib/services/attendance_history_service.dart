import '../models/attendance_history_model.dart';
import 'api_client.dart';

/// Where the Attendance History page gets the employee's past days.
///
/// The app uses [instance]; swap in [DemoAttendanceHistoryService] to work
/// on the UI without the backend.
abstract class AttendanceHistoryService {
  static AttendanceHistoryService instance = ApiAttendanceHistoryService();

  /// One page (1-based) of days from [from] to [to] inclusive, newest first.
  /// A null [status] means every status.
  Future<AttendanceHistoryPage> load({
    DateTime? from,
    DateTime? to,
    AttendanceStatus? status,
    int page = 1,
    int perPage = 10,
  });
}

/// Backed by `GET /attendance/history`, which filters and pages on the
/// server (5–100 rows a page).
class ApiAttendanceHistoryService implements AttendanceHistoryService {
  ApiAttendanceHistoryService({ApiClient? api})
      : _api = api ?? ApiClient.instance;

  final ApiClient _api;

  @override
  Future<AttendanceHistoryPage> load({
    DateTime? from,
    DateTime? to,
    AttendanceStatus? status,
    int page = 1,
    int perPage = 10,
  }) async {
    final data = _map(await _api.get('/attendance/history', query: {
      if (from != null) 'from': _ymd(from),
      if (to != null) 'to': _ymd(to),
      if (status != null) 'status': status.apiValue,
      'page': '$page',
      'per_page': '$perPage',
    }));
    final meta = _map(data['meta']);

    return AttendanceHistoryPage(
      records: [
        for (final r in _list(data['data']))
          if (_date(r['attendance_date']) case final date?) _record(r, date),
      ],
      page: _int(meta['page'] ?? page),
      perPage: _int(meta['per_page'] ?? perPage),
      total: _int(meta['total']),
    );
  }

  static AttendanceHistoryRecord _record(
    Map<String, dynamic> r,
    DateTime date,
  ) {
    final missed = r['missed_checkout'] == true;
    final minutes = r['working_minutes'];
    return AttendanceHistoryRecord(
      date: date,
      checkIn: _dateTime(r['check_in_time']),
      checkOut: _dateTime(r['check_out_time']),
      // A missed check-out leaves the hours unknown, not zero.
      worked: missed || minutes == null ? null : Duration(minutes: _int(minutes)),
      overtime: Duration(minutes: _int(r['overtime_minutes'])),
      status: AttendanceStatus.fromApi(r['status']) ?? AttendanceStatus.present,
      isLate: _int(r['is_late']) == 1 || r['is_late'] == true,
      lateReason: _text(r['late_reason_text']),
      lateApproval: LateApproval.fromApi(r['late_status']),
      workSummary: _text(r['work_summary']),
      inProgress: r['in_progress'] == true,
      missedCheckout: missed,
    );
  }

  static String _ymd(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static Map<String, dynamic> _map(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : const {};

  static List<Map<String, dynamic>> _list(Object? value) => value is List
      ? [for (final v in value) if (v is Map) Map<String, dynamic>.from(v)]
      : const [];

  /// MySQL numbers often arrive as strings.
  static int _int(Object? value) =>
      (value is num ? value : num.tryParse('${value ?? ''}') ?? 0).round();

  static String? _text(Object? value) {
    final s = value?.toString().trim();
    return s == null || s.isEmpty ? null : s;
  }

  /// "2026-11-03 09:58:00" in the server's time (Asia/Kolkata), read as
  /// local time.
  static DateTime? _dateTime(Object? value) =>
      value == null ? null : DateTime.tryParse('$value'.replaceFirst(' ', 'T'));

  static DateTime? _date(Object? value) {
    final d = _dateTime(value);
    return d == null ? null : DateTime(d.year, d.month, d.day);
  }
}

/// 42 days of believable sample history ending today, filtered and paged in
/// memory like the server does.
class DemoAttendanceHistoryService implements AttendanceHistoryService {
  DemoAttendanceHistoryService({DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  static const Duration _latency = Duration(milliseconds: 350);

  @override
  Future<AttendanceHistoryPage> load({
    DateTime? from,
    DateTime? to,
    AttendanceStatus? status,
    int page = 1,
    int perPage = 10,
  }) async {
    await Future<void>.delayed(_latency);
    final matching = _records().where((r) {
      if (status != null && r.status != status) return false;
      if (from != null && r.date.isBefore(from)) return false;
      if (to != null && r.date.isAfter(to)) return false;
      return true;
    }).toList();

    return AttendanceHistoryPage(
      records: matching.skip((page - 1) * perPage).take(perPage).toList(),
      page: page,
      perPage: perPage,
      total: matching.length,
    );
  }

  List<AttendanceHistoryRecord> _records() {
    final now = _clock();
    return List.generate(42, (index) {
      final date = DateTime(now.year, now.month, now.day - index);
      DateTime at(int h, int m) => date.add(Duration(hours: h, minutes: m));

      if (index == 0) {
        final checkIn = at(9, 58);
        return AttendanceHistoryRecord(
          date: date,
          checkIn: checkIn,
          worked: now.isAfter(checkIn) ? now.difference(checkIn) : Duration.zero,
          status: AttendanceStatus.present,
          inProgress: true,
        );
      }
      if (index == 2) {
        return AttendanceHistoryRecord(
          date: date,
          checkIn: at(12, 24),
          checkOut: at(18, 37),
          worked: const Duration(hours: 6, minutes: 13),
          overtime: const Duration(minutes: 7),
          status: AttendanceStatus.late,
          isLate: true,
          lateReason: 'Prior Permission',
          lateApproval: LateApproval.pending,
          workSummary: 'Completed the payroll module.',
        );
      }
      return AttendanceHistoryRecord(
        date: date,
        checkIn: at(9, 43 + index % 6),
        checkOut: at(18, 31 + index % 8),
        worked: Duration(hours: 8, minutes: 45 + index % 5),
        overtime: Duration(minutes: index % 3 == 0 ? index % 10 : 0),
        status: AttendanceStatus.present,
        workSummary: 'Completed the planned tasks.',
      );
    });
  }
}
