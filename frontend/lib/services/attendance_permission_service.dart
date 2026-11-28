import 'package:flutter/material.dart' show TimeOfDay;
import '../models/attendance_permission_model.dart';
import 'api_client.dart';
import 'auth_service.dart';

/// Where the Permissions page lists the employee's requests and sends new
/// ones.
///
/// The app uses [instance]; swap in [DemoAttendancePermissionService] to
/// work on the UI without the backend.
abstract class AttendancePermissionService {
  static AttendancePermissionService instance =
      ApiAttendancePermissionService();

  /// One page (1-based) of the employee's own requests, newest first. A null
  /// [status] means every status.
  Future<PermissionPage> load({
    PermissionStatus? status,
    int page = 1,
    int perPage = 20,
  });

  /// Sends the request for approval and returns it as saved.
  Future<PermissionRequest> submit(NewPermission request);
}

/// Backed by `GET` / `POST /permissions`. The server allows one pending
/// request per date and answers 409 for a second.
class ApiAttendancePermissionService implements AttendancePermissionService {
  ApiAttendancePermissionService({ApiClient? api, int? Function()? userId})
      : _api = api ?? ApiClient.instance,
        _userId = userId ?? (() => AuthService.instance.user.value?.id);

  final ApiClient _api;
  final int? Function() _userId;

  @override
  Future<PermissionPage> load({
    PermissionStatus? status,
    int page = 1,
    int perPage = 20,
  }) async {
    final me = _userId();
    final data = _map(await _api.get('/permissions', query: {
      // Admins get everyone's requests unless asked for one person; this is
      // the employee's own page. Employees always get their own.
      if (me != null) 'user_id': '$me',
      if (status != null) 'status': status.apiValue,
      'page': '$page',
      'per_page': '$perPage',
    }));
    return PermissionPage(
      requests: [
        for (final r in _list(data['data']))
          if (_request(r) case final request?) request,
      ],
      total: _int(_map(data['meta'])['total']),
    );
  }

  @override
  Future<PermissionRequest> submit(NewPermission request) async {
    final saved = await _api.post('/permissions', {
      'permission_date': _ymd(request.date),
      'type': request.type.apiValue,
      'from_time': _hm(request.from),
      'to_time': _hm(request.to),
      'reason': request.reason.trim(),
    });
    return _request(_map(saved)) ??
        PermissionRequest(
          id: '',
          date: request.date,
          type: request.type,
          from: request.from,
          to: request.to,
          reason: request.reason.trim(),
        );
  }

  static PermissionRequest? _request(Map<String, dynamic> r) {
    final date = DateTime.tryParse('${r['permission_date']}');
    final from = _time(r['from_time']);
    final to = _time(r['to_time']);
    if (date == null || from == null || to == null) return null;
    final remarks = '${r['admin_remarks'] ?? ''}'.trim();
    return PermissionRequest(
      id: '${r['id']}',
      date: DateTime(date.year, date.month, date.day),
      type: PermissionType.fromApi(r['type']),
      from: from,
      to: to,
      reason: '${r['reason'] ?? ''}',
      status: PermissionStatus.fromApi(r['status']),
      adminRemarks: remarks.isEmpty ? null : remarks,
    );
  }

  /// "09:30:00" -> 09:30.
  static TimeOfDay? _time(Object? value) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch('${value ?? ''}');
    if (m == null) return null;
    return TimeOfDay(hour: int.parse(m[1]!), minute: int.parse(m[2]!));
  }

  static String _hm(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  static String _ymd(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static Map<String, dynamic> _map(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : const {};

  static List<Map<String, dynamic>> _list(Object? value) => value is List
      ? [for (final v in value) if (v is Map) Map<String, dynamic>.from(v)]
      : const [];

  static int _int(Object? value) =>
      (value is num ? value : num.tryParse('${value ?? ''}') ?? 0).round();
}

/// A few sample requests kept in memory, with the server's one-pending-per-
/// date rule.
class DemoAttendancePermissionService implements AttendancePermissionService {
  DemoAttendancePermissionService({DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  static const Duration _latency = Duration(milliseconds: 350);

  late final List<PermissionRequest> _requests = () {
    final now = _clock();
    DateTime daysAgo(int d) => DateTime(now.year, now.month, now.day - d);
    return [
      PermissionRequest(
        id: 'demo-2',
        date: daysAgo(2),
        type: PermissionType.lateArrival,
        from: const TimeOfDay(hour: 9, minute: 30),
        to: const TimeOfDay(hour: 11, minute: 0),
        reason: 'Doctor appointment',
        status: PermissionStatus.approved,
      ),
      PermissionRequest(
        id: 'demo-1',
        date: daysAgo(9),
        type: PermissionType.earlyDeparture,
        from: const TimeOfDay(hour: 16, minute: 0),
        to: const TimeOfDay(hour: 18, minute: 30),
        reason: 'Family function',
        status: PermissionStatus.rejected,
        adminRemarks: 'Release week — please reschedule.',
      ),
    ];
  }();

  @override
  Future<PermissionPage> load({
    PermissionStatus? status,
    int page = 1,
    int perPage = 20,
  }) async {
    await Future<void>.delayed(_latency);
    final matching = _requests
        .where((r) => status == null || r.status == status)
        .toList();
    return PermissionPage(
      requests: matching.skip((page - 1) * perPage).take(perPage).toList(),
      total: matching.length,
    );
  }

  @override
  Future<PermissionRequest> submit(NewPermission request) async {
    await Future<void>.delayed(_latency);
    final clash = _requests.any((r) =>
        r.status == PermissionStatus.pending &&
        r.date.year == request.date.year &&
        r.date.month == request.date.month &&
        r.date.day == request.date.day);
    if (clash) {
      throw const ApiException(
        'You already have a pending permission for this date.',
        statusCode: 409,
      );
    }
    final saved = PermissionRequest(
      id: 'demo-${_clock().microsecondsSinceEpoch}',
      date: request.date,
      type: request.type,
      from: request.from,
      to: request.to,
      reason: request.reason.trim(),
    );
    _requests.insert(0, saved);
    return saved;
  }
}
