import '../models/leave_model.dart';
import 'api_client.dart';
import 'auth_service.dart';

/// Where the My Leaves page gets balances and requests, and applies for or
/// cancels leave.
///
/// The app uses [instance]; swap in [DemoLeaveService] to work on the UI
/// without the backend.
abstract class LeaveService {
  static LeaveService instance = ApiLeaveService();

  /// This year's balance for every active leave type, which are also the
  /// types the employee can apply for.
  Future<List<LeaveBalance>> loadBalances();

  /// One page (1-based) of the employee's own requests, newest first. A null
  /// [status] means every status.
  Future<LeavePage> loadRequests({
    LeaveStatus? status,
    int page = 1,
    int perPage = 20,
  });

  /// Sends the request for approval and returns it as saved.
  Future<LeaveRequest> apply(NewLeave leave);

  /// Withdraws a pending request.
  Future<void> cancel(LeaveRequest request);
}

/// Backed by `/leaves`. The server counts working days, refuses requests
/// that overlap another one (409) and ranges with no working day (422).
class ApiLeaveService implements LeaveService {
  ApiLeaveService({ApiClient? api, int? Function()? userId})
      : _api = api ?? ApiClient.instance,
        _userId = userId ?? (() => AuthService.instance.user.value?.id);

  final ApiClient _api;
  final int? Function() _userId;

  @override
  Future<List<LeaveBalance>> loadBalances() async {
    final data = _map(await _api.get('/leaves/balance'));
    return [
      for (final b in _list(data['balance']))
        LeaveBalance(
          typeId: _int(b['id']),
          type: '${b['name'] ?? 'Leave'}',
          allowed: b['max_days_year'] == null ? null : _int(b['max_days_year']),
          used: _int(b['used']),
        ),
    ];
  }

  @override
  Future<LeavePage> loadRequests({
    LeaveStatus? status,
    int page = 1,
    int perPage = 20,
  }) async {
    final me = _userId();
    final data = _map(await _api.get('/leaves', query: {
      // Admins get everyone's requests unless asked for one person; this is
      // the employee's own page. Employees always get their own.
      if (me != null) 'user_id': '$me',
      if (status != null) 'status': status.apiValue,
      'page': '$page',
      'per_page': '$perPage',
    }));
    return LeavePage(
      requests: [
        for (final r in _list(data['data']))
          if (_request(r) case final request?) request,
      ],
      total: _int(_map(data['meta'])['total']),
    );
  }

  @override
  Future<LeaveRequest> apply(NewLeave leave) async {
    final saved = _map(await _api.post('/leaves', {
      'leave_type_id': leave.type.typeId,
      'from_date': _ymd(leave.from),
      'to_date': _ymd(leave.to),
      'reason': leave.reason.trim(),
    }));
    // The saved row has no type name; it's the one applied for.
    return _request({...saved, 'leave_type_name': leave.type.type}) ??
        LeaveRequest(
          id: '',
          type: leave.type.type,
          from: leave.from,
          to: leave.to,
          days: leave.daysExcludingSundays,
          reason: leave.reason.trim(),
        );
  }

  @override
  Future<void> cancel(LeaveRequest request) async {
    await _api.patch('/leaves/${request.id}/cancel');
  }

  static LeaveRequest? _request(Map<String, dynamic> r) {
    final from = _date(r['from_date']);
    final to = _date(r['to_date']);
    if (from == null || to == null) return null;
    final remarks = '${r['admin_remarks'] ?? ''}'.trim();
    return LeaveRequest(
      id: '${r['id']}',
      type: '${r['leave_type_name'] ?? 'Leave'}',
      from: from,
      to: to,
      days: _int(r['total_days']),
      reason: '${r['reason'] ?? ''}',
      status: LeaveStatus.fromApi(r['status']),
      adminRemarks: remarks.isEmpty ? null : remarks,
    );
  }

  static String _ymd(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static DateTime? _date(Object? value) {
    final d = DateTime.tryParse('${value ?? ''}');
    return d == null ? null : DateTime(d.year, d.month, d.day);
  }

  static Map<String, dynamic> _map(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : const {};

  static List<Map<String, dynamic>> _list(Object? value) => value is List
      ? [for (final v in value) if (v is Map) Map<String, dynamic>.from(v)]
      : const [];

  /// MySQL numbers often arrive as strings.
  static int _int(Object? value) =>
      (value is num ? value : num.tryParse('${value ?? ''}') ?? 0).round();
}

/// The four usual leave types and requests kept in memory, with the
/// server's no-overlap rule.
class DemoLeaveService implements LeaveService {
  static const Duration _latency = Duration(milliseconds: 350);

  final List<LeaveBalance> _balances = const [
    LeaveBalance(typeId: 1, type: 'Casual Leave', allowed: 10),
    LeaveBalance(typeId: 2, type: 'Earned Leave', allowed: 12),
    LeaveBalance(typeId: 3, type: 'Sick Leave', allowed: 10),
    LeaveBalance(typeId: 4, type: 'Work From Home', allowed: null),
  ];
  final List<LeaveRequest> _requests = [];

  @override
  Future<List<LeaveBalance>> loadBalances() async {
    await Future<void>.delayed(_latency);
    return _balances;
  }

  @override
  Future<LeavePage> loadRequests({
    LeaveStatus? status,
    int page = 1,
    int perPage = 20,
  }) async {
    await Future<void>.delayed(_latency);
    final matching =
        _requests.where((r) => status == null || r.status == status).toList();
    return LeavePage(
      requests: matching.skip((page - 1) * perPage).take(perPage).toList(),
      total: matching.length,
    );
  }

  @override
  Future<LeaveRequest> apply(NewLeave leave) async {
    await Future<void>.delayed(_latency);
    final overlaps = _requests.any((r) =>
        (r.status == LeaveStatus.pending || r.status == LeaveStatus.approved) &&
        !r.to.isBefore(leave.from) &&
        !r.from.isAfter(leave.to));
    if (overlaps) {
      throw const ApiException(
        'You already have a leave request overlapping these dates.',
        statusCode: 409,
      );
    }
    final saved = LeaveRequest(
      id: 'demo-${_requests.length + 1}',
      type: leave.type.type,
      from: leave.from,
      to: leave.to,
      days: leave.daysExcludingSundays,
      reason: leave.reason.trim(),
    );
    _requests.insert(0, saved);
    return saved;
  }

  @override
  Future<void> cancel(LeaveRequest request) async {
    await Future<void>.delayed(_latency);
    final i = _requests.indexWhere((r) => r.id == request.id);
    if (i < 0) return;
    final r = _requests[i];
    _requests[i] = LeaveRequest(
      id: r.id,
      type: r.type,
      from: r.from,
      to: r.to,
      days: r.days,
      reason: r.reason,
      status: LeaveStatus.cancelled,
    );
  }
}
