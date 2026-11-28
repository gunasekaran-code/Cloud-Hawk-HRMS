import 'dart:convert';
import 'dart:typed_data';
import '../models/attendance_mark_model.dart';
import 'api_client.dart';
import 'face_engine.dart';

/// Where the Mark Attendance page gets today's sessions and work plan, and
/// sends check-ins and check-outs.
///
/// The app uses [instance]; swap in [DemoAttendanceMarkService] to work on
/// the UI without the backend.
abstract class AttendanceMarkService {
  static AttendanceMarkService instance = ApiAttendanceMarkService();

  Future<AttendanceDay> load();

  /// Compares [selfie] with the face enrolled on the Profile page.
  Future<FaceCheck> verifyFace(Uint8List selfie);

  /// Opens a session now and returns the updated day. A late first
  /// check-in needs [lateReason].
  Future<AttendanceDay> checkIn(AttendanceProof proof, {LateReason? lateReason});

  /// Closes the open session with [summary] of the work done and returns the
  /// updated day.
  Future<AttendanceDay> checkOut(AttendanceProof proof, {required String summary});

  /// Each returns today's whole plan as saved.
  Future<List<PlanTask>> addPlanTask(String title);
  Future<List<PlanTask>> setPlanTaskDone(PlanTask task, bool done);
  Future<List<PlanTask>> removePlanTask(PlanTask task);
}

/// Backed by `/attendance/*` and `/work-plan`.
///
/// The server enforces the rules (one check-in a day, work plan before
/// check-in, office geofence, late reason) and answers with a message when
/// one isn't met; those surface as [ApiException]s.
class ApiAttendanceMarkService implements AttendanceMarkService {
  ApiAttendanceMarkService({ApiClient? api, FaceEngine? faceEngine})
      : _api = api ?? ApiClient.instance,
        _faceEngine = faceEngine;

  final ApiClient _api;
  final FaceEngine? _faceEngine;

  @override
  Future<AttendanceDay> load() async {
    final responses = await Future.wait([
      _api.get('/attendance/today'),
      _api.get('/work-plan'),
    ]);
    final today = _map(responses[0]);
    final holiday = today['holiday'];
    final reasons = _map(today['late_reasons']);

    return AttendanceDay(
      offices: [
        for (final g in _list(today['geofences']))
          OfficeGeofence(
            name: '${g['name'] ?? 'Office'}',
            latitude: _num(g['latitude']).toDouble(),
            longitude: _num(g['longitude']).toDouble(),
            radiusMeters: _num(g['radius_m'] ?? 100).toDouble(),
          ),
      ],
      geofenceEnforced: today['geofence_enforced'] == true,
      isWfhToday: today['is_wfh_today'] == true,
      holiday: holiday is Map ? '${holiday['name']}' : null,
      sessions: [
        for (final s in _list(today['sessions']))
          if (_dateTime(s['check_in_time']) case final checkIn?)
            AttendanceSession(
              checkIn: checkIn,
              checkOut: _dateTime(s['check_out_time']),
              summary: _text(s['work_note']),
            ),
      ],
      plan: _plan(responses[1]),
      canCheckIn: today['can_checkin'] == true,
      // `late_after` is sent even when lateness is excused; only use it when
      // a late check-in would really need a reason.
      lateAfter: today['late_excused'] == true
          ? null
          : _dateTime(today['late_after']),
      lateReasons: reasons.isEmpty
          ? AttendanceDay.defaultLateReasons
          : {for (final e in reasons.entries) e.key: '${e.value}'},
    );
  }

  /// The enrolled descriptor comes from `GET /profile`
  /// (`face_descriptor`); the selfie is described on the device with the
  /// same face-api.js model and the two are compared here, as the backend
  /// expects. The result goes with the punch as `face_verified`.
  @override
  Future<FaceCheck> verifyFace(Uint8List selfie) async {
    final enrolled = _descriptor(_map(await _api.get('/profile'))['face_descriptor']);
    if (enrolled == null) return const FaceCheck(FaceCheckResult.notEnrolled);

    final List<double>? live;
    try {
      live = await (_faceEngine ?? FaceEngine.instance).describe(selfie);
    } on FaceEngineException catch (e) {
      return FaceCheck(FaceCheckResult.unavailable, message: e.message);
    }
    if (live == null) return const FaceCheck(FaceCheckResult.noFace);

    final distance = FaceEngine.distance(enrolled, live);
    return FaceCheck(
      distance < FaceEngine.matchThreshold
          ? FaceCheckResult.verified
          : FaceCheckResult.mismatch,
      distance: distance,
    );
  }

  /// A JSON array of numbers, or that array as a string.
  static List<double>? _descriptor(Object? value) {
    final decoded = value is String && value.trim().isNotEmpty
        ? jsonDecode(value)
        : value;
    if (decoded is! List || decoded.isEmpty) return null;
    return [for (final v in decoded) if (v is num) v.toDouble()];
  }

  @override
  Future<AttendanceDay> checkIn(
    AttendanceProof proof, {
    LateReason? lateReason,
  }) async {
    await _api.post('/attendance/check-in', {
      ..._proofBody(proof),
      if (lateReason != null) 'late_reason': lateReason.key,
      if (lateReason?.note case final note? when note.trim().isNotEmpty)
        'late_note': note.trim(),
    });
    return load();
  }

  @override
  Future<AttendanceDay> checkOut(
    AttendanceProof proof, {
    required String summary,
  }) async {
    await _api.post('/attendance/check-out', {
      ..._proofBody(proof),
      'work_note': summary.trim(),
    });
    return load();
  }

  @override
  Future<List<PlanTask>> addPlanTask(String title) async =>
      _plan(await _api.post('/work-plan', {'title': title.trim()}));

  @override
  Future<List<PlanTask>> setPlanTaskDone(PlanTask task, bool done) async =>
      _plan(await _api.patch('/work-plan/${task.id}', {'done': done}));

  @override
  Future<List<PlanTask>> removePlanTask(PlanTask task) async =>
      _plan(await _api.delete('/work-plan/${task.id}'));

  static Map<String, dynamic> _proofBody(AttendanceProof proof) => {
        'latitude': proof.latitude,
        'longitude': proof.longitude,
        'selfie': selfieDataUri(proof.selfie),
        'face_verified': proof.faceVerified,
      };

  /// The backend stores the selfie from a `data:image/...;base64,` URI.
  static String selfieDataUri(Uint8List bytes) {
    final isPng = bytes.length > 4 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47;
    return 'data:image/${isPng ? 'png' : 'jpeg'};base64,${base64Encode(bytes)}';
  }

  /// `DailyPlanItem::payload`: `{ items: [{ id, title, done }], ... }`.
  static List<PlanTask> _plan(Object? payload) => [
        for (final i in _list(_map(payload)['items']))
          PlanTask(
            id: '${i['id']}',
            title: '${i['title'] ?? ''}',
            done: _num(i['done']) == 1 || i['done'] == true,
          ),
      ];

  static Map<String, dynamic> _map(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : const {};

  static List<Map<String, dynamic>> _list(Object? value) => value is List
      ? [for (final v in value) if (v is Map) Map<String, dynamic>.from(v)]
      : const [];

  /// MySQL numbers and decimals often arrive as strings.
  static num _num(Object? value) =>
      value is num ? value : num.tryParse('${value ?? ''}') ?? 0;

  static String? _text(Object? value) {
    final s = value?.toString().trim();
    return s == null || s.isEmpty ? null : s;
  }

  /// "2026-11-03 09:58:00" in the server's time (Asia/Kolkata), read as
  /// local time.
  static DateTime? _dateTime(Object? value) =>
      value == null ? null : DateTime.tryParse('$value'.replaceFirst(' ', 'T'));
}

/// Sample data built around today's date, for building the UI before the
/// backend exists. Everything is kept in memory.
class DemoAttendanceMarkService implements AttendanceMarkService {
  DemoAttendanceMarkService({DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  static const Duration _latency = Duration(milliseconds: 350);

  /// Demo office at Periya Kadai Street and VE Road, Thoothukudi.
  static const OfficeGeofence _office = OfficeGeofence(
    name: 'Head Office',
    latitude: 8.8019,
    longitude: 78.1563,
    radiusMeters: 100,
  );

  AttendanceDay? _day;

  @override
  Future<AttendanceDay> load() async {
    await Future<void>.delayed(_latency);
    final now = _clock();
    final today = DateTime(now.year, now.month, now.day);

    // Start the day already checked in at 09:58 when it's past that, like
    // the dashboard's demo.
    return _day ??= () {
      final checkIn = today.add(const Duration(hours: 9, minutes: 58));
      final started = now.isAfter(checkIn);
      return AttendanceDay(
        offices: const [_office],
        geofenceEnforced: true,
        sessions: [if (started) AttendanceSession(checkIn: checkIn)],
        plan: const [PlanTask(id: 'demo-1', title: 'Payroll module')],
        canCheckIn: !started,
        lateAfter: today.add(const Duration(hours: 10, minutes: 15)),
        unreadNotifications: 15,
      );
    }();
  }

  @override
  Future<FaceCheck> verifyFace(Uint8List selfie) async {
    await Future<void>.delayed(_latency);
    return const FaceCheck(FaceCheckResult.verified, distance: 0.3);
  }

  @override
  Future<AttendanceDay> checkIn(
    AttendanceProof proof, {
    LateReason? lateReason,
  }) async {
    await Future<void>.delayed(_latency);
    final day = _day ?? await load();
    _day = AttendanceDay(
      offices: day.offices,
      geofenceEnforced: day.geofenceEnforced,
      sessions: [...day.sessions, AttendanceSession(checkIn: _clock())],
      plan: day.plan,
      canCheckIn: false,
      lateAfter: day.lateAfter,
    );
    return _day!;
  }

  @override
  Future<AttendanceDay> checkOut(
    AttendanceProof proof, {
    required String summary,
  }) async {
    await Future<void>.delayed(_latency);
    final day = _day ?? await load();
    final open = day.openSession;
    if (open == null) return day;
    _day = day.copyWith(sessions: [
      ...day.sessions.take(day.sessions.length - 1),
      AttendanceSession(
        checkIn: open.checkIn,
        checkOut: _clock(),
        summary: summary,
      ),
    ]);
    return _day!;
  }

  @override
  Future<List<PlanTask>> addPlanTask(String title) => _savePlan((plan) => [
        ...plan,
        PlanTask(id: '${_clock().microsecondsSinceEpoch}', title: title),
      ]);

  @override
  Future<List<PlanTask>> setPlanTaskDone(PlanTask task, bool done) =>
      _savePlan((plan) => [
            for (final t in plan) t.id == task.id ? t.copyWith(done: done) : t,
          ]);

  @override
  Future<List<PlanTask>> removePlanTask(PlanTask task) =>
      _savePlan((plan) => plan.where((t) => t.id != task.id).toList());

  Future<List<PlanTask>> _savePlan(
    List<PlanTask> Function(List<PlanTask>) change,
  ) async {
    await Future<void>.delayed(_latency);
    final day = _day ?? await load();
    _day = day.copyWith(plan: change(day.plan));
    return _day!.plan;
  }
}
