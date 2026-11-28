import 'dart:typed_data';

import 'package:cloudhawk_hrms/models/attendance_mark_model.dart';
import 'package:cloudhawk_hrms/services/api_client.dart';
import 'package:cloudhawk_hrms/services/attendance_mark_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers like the backend's `data` field and records every write.
class _FakeApi implements ApiClient {
  _FakeApi(this.today, this.plan);

  Map<String, Object?> today;
  Map<String, Object?> plan;
  final List<(String, String, Map<String, dynamic>?)> writes = [];

  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async =>
      switch (path) {
        '/attendance/today' => today,
        '/work-plan' => plan,
        _ => throw const ApiException('Not found', statusCode: 404),
      };

  @override
  Future<dynamic> post(String path, [Map<String, dynamic>? body]) async {
    writes.add(('POST', path, body));
    return path == '/work-plan' ? plan : {};
  }

  @override
  Future<dynamic> patch(String path, [Map<String, dynamic>? body]) async {
    writes.add(('PATCH', path, body));
    return plan;
  }

  @override
  Future<dynamic> delete(String path) async {
    writes.add(('DELETE', path, null));
    return plan;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  // Shaped like AttendanceController::today.
  Map<String, Object?> today({List<Map<String, Object?>> sessions = const []}) => {
        'date': '2026-11-03',
        'holiday': null,
        'sessions': sessions,
        'can_checkin': sessions.isEmpty,
        'can_checkout': sessions.any((s) => s['check_out_time'] == null),
        'late_now': true,
        'late_after': '2026-11-03 09:45:00',
        'late_excused': false,
        'late_reasons': {
          'key_late': 'Key Late',
          'prior_permission': 'Prior Permission',
          'others': 'Others',
        },
        'is_wfh_today': false,
        'geofence_enforced': true,
        'geofences': [
          {'name': 'Head Office', 'latitude': '8.8019000', 'longitude': '78.1563000', 'radius_m': '100'},
          {'name': 'Branch', 'latitude': '9.9252', 'longitude': '78.1198', 'radius_m': 150},
        ],
      };

  // Shaped like DailyPlanItem::payload.
  final plan = {
    'items': [
      {'id': 11, 'title': 'Payroll module', 'done': 0},
      {'id': 12, 'title': 'Fix login', 'done': '1'},
    ],
  };

  final proof = AttendanceProof(
    selfie: Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]),
    latitude: 8.8019,
    longitude: 78.1563,
    accuracy: 12,
  );

  test('maps today, the branches and the plan', () async {
    final day = await ApiAttendanceMarkService(api: _FakeApi(today(), plan)).load();

    expect(day.offices.map((o) => o.name), ['Head Office', 'Branch']);
    expect(day.offices.first.latitude, 8.8019);
    expect(day.offices.last.radiusMeters, 150);
    expect(day.geofenceApplies, isTrue);
    expect(day.canCheckIn, isTrue);
    expect(day.isLateAt(DateTime(2026, 11, 3, 10)), isTrue);
    expect(day.isLateAt(DateTime(2026, 11, 3, 9, 30)), isFalse);
    expect(day.plan.map((t) => (t.id, t.done)), [('11', false), ('12', true)]);

    final nearest = day.nearestOffice(9.9255, 78.1200)!;
    expect(nearest.$1.name, 'Branch');
    expect(nearest.$2, lessThan(50));
  });

  test('reads sessions and the one-check-in-a-day rule', () async {
    final day = await ApiAttendanceMarkService(
      api: _FakeApi(
        today(sessions: [
          {
            'check_in_time': '2026-11-03 09:58:00',
            'check_out_time': '2026-11-03 18:30:00',
            'work_note': 'Shipped login',
          },
        ]),
        plan,
      ),
    ).load();

    expect(day.sessions.single.checkIn, DateTime(2026, 11, 3, 9, 58));
    expect(day.sessions.single.summary, 'Shipped login');
    expect(day.isCheckedIn, isFalse);
    expect(day.isDoneForToday, isTrue);
    // Lateness only matters before the first check-in.
    expect(day.isLateAt(DateTime(2026, 11, 3, 12)), isFalse);
  });

  test('an excused late check-in needs no reason', () async {
    final api = _FakeApi({...today(), 'late_excused': true}, plan);
    final day = await ApiAttendanceMarkService(api: api).load();

    expect(day.lateAfter, isNull);
    expect(day.isLateAt(DateTime(2026, 11, 3, 12)), isFalse);
  });

  test('check-in sends the selfie as a data URI with the late reason', () async {
    final api = _FakeApi(today(), plan);
    await ApiAttendanceMarkService(api: api).checkIn(
      proof,
      lateReason: const LateReason('others', note: '  Bus breakdown '),
    );

    final (method, path, body) = api.writes.single;
    expect((method, path), ('POST', '/attendance/check-in'));
    expect(body!['latitude'], 8.8019);
    expect(body['longitude'], 78.1563);
    expect(body['selfie'], 'data:image/jpeg;base64,/9j/4A==');
    expect(body['late_reason'], 'others');
    expect(body['late_note'], 'Bus breakdown');
  });

  test('check-out sends the work summary', () async {
    final api = _FakeApi(today(), plan);
    await ApiAttendanceMarkService(api: api).checkOut(proof, summary: ' Done ');

    final (_, path, body) = api.writes.single;
    expect(path, '/attendance/check-out');
    expect(body!['work_note'], 'Done');
    expect(body.containsKey('late_reason'), isFalse);
  });

  test('plan changes go to the work-plan routes', () async {
    final api = _FakeApi(today(), plan);
    final service = ApiAttendanceMarkService(api: api);
    const task = PlanTask(id: '11', title: 'Payroll module');

    final added = await service.addPlanTask(' Review PRs ');
    await service.setPlanTaskDone(task, true);
    await service.removePlanTask(task);

    expect(added, hasLength(2));
    expect(api.writes.map((w) => '${w.$1} ${w.$2}'), [
      'POST /work-plan',
      'PATCH /work-plan/11',
      'DELETE /work-plan/11',
    ]);
    expect(api.writes.map((w) => w.$3), [
      {'title': 'Review PRs'},
      {'done': true},
      null,
    ]);
  });

  test('PNG selfies are labelled as PNG', () {
    final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D]);
    expect(ApiAttendanceMarkService.selfieDataUri(png),
        startsWith('data:image/png;base64,'));
  });
}
