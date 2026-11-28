import 'package:cloudhawk_hrms/models/attendance_permission_model.dart';
import 'package:cloudhawk_hrms/screens/Attendance/attendance_permissions_screen.dart';
import 'package:cloudhawk_hrms/services/api_client.dart';
import 'package:cloudhawk_hrms/services/attendance_permission_service.dart';
import 'package:cloudhawk_hrms/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers `/permissions` like the backend's `data` field and records calls.
class _FakeApi implements ApiClient {
  Map<String, String>? lastQuery;
  Map<String, dynamic>? lastBody;

  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async {
    expect(path, '/permissions');
    lastQuery = query;
    // Shaped like Permission::listFor.
    return {
      'data': [
        {
          'id': 7,
          'permission_date': '2026-11-02',
          'from_time': '09:30:00',
          'to_time': '11:00:00',
          'type': 'late_arrival',
          'reason': 'Doctor appointment',
          'status': 'approved',
          'admin_remarks': null,
        },
        {
          'id': 6,
          'permission_date': '2026-10-24',
          'from_time': '16:00:00',
          'to_time': '18:30:00',
          'type': 'short_leave',
          'reason': 'Bank work',
          'status': 'rejected',
          'admin_remarks': 'Release week',
        },
      ],
      'meta': {'page': 1, 'per_page': 20, 'total': '23'},
    };
  }

  @override
  Future<dynamic> post(String path, [Map<String, dynamic>? body]) async {
    expect(path, '/permissions');
    lastBody = body;
    return {
      'id': 8,
      ...body!,
      'from_time': '${body['from_time']}:00',
      'to_time': '${body['to_time']}:00',
      'status': 'pending',
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('lists the signed-in user\'s own requests', () async {
    final api = _FakeApi();
    final page = await ApiAttendancePermissionService(api: api, userId: () => 42)
        .load(status: PermissionStatus.approved);

    // Admins would otherwise get everyone's requests.
    expect(api.lastQuery, {
      'user_id': '42',
      'status': 'approved',
      'page': '1',
      'per_page': '20',
    });
    expect(page.total, 23);
    expect(page.hasMore, isTrue);

    final [approved, rejected] = page.requests;
    expect(approved.id, '7');
    expect(approved.date, DateTime(2026, 11, 2));
    expect(approved.type, PermissionType.lateArrival);
    expect(approved.from, const TimeOfDay(hour: 9, minute: 30));
    expect(approved.to, const TimeOfDay(hour: 11, minute: 0));
    expect(approved.status, PermissionStatus.approved);
    expect(approved.adminRemarks, isNull);

    expect(rejected.type, PermissionType.stepOut);
    expect(rejected.status, PermissionStatus.rejected);
    expect(rejected.adminRemarks, 'Release week');
  });

  test('submits in the backend\'s format', () async {
    final api = _FakeApi();
    final saved = await ApiAttendancePermissionService(api: api, userId: () => 42)
        .submit(NewPermission(
      date: DateTime(2026, 11, 5),
      type: PermissionType.earlyDeparture,
      from: const TimeOfDay(hour: 16, minute: 5),
      to: const TimeOfDay(hour: 18, minute: 0),
      reason: '  Parent-teacher meeting ',
    ));

    expect(api.lastBody, {
      'permission_date': '2026-11-05',
      'type': 'early_departure',
      'from_time': '16:05',
      'to_time': '18:00',
      'reason': 'Parent-teacher meeting',
    });
    expect(saved.id, '8');
    expect(saved.status, PermissionStatus.pending);
    expect(saved.from, const TimeOfDay(hour: 16, minute: 5));
  });

  test('a window must move forward', () {
    NewPermission window(int fromH, int toH) => NewPermission(
          date: DateTime(2026, 11, 5),
          type: PermissionType.stepOut,
          from: TimeOfDay(hour: fromH, minute: 0),
          to: TimeOfDay(hour: toH, minute: 0),
          reason: 'x',
        );
    expect(window(10, 11).isValidWindow, isTrue);
    expect(window(11, 11).isValidWindow, isFalse);
    expect(window(12, 11).isValidWindow, isFalse);
  });

  testWidgets('shows the requests and filters them', (tester) async {
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: AttendancePermissionsScreen(
        service: DemoAttendancePermissionService(
          clock: () => DateTime(2026, 11, 3, 12),
        ),
      ),
    ));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Doctor appointment'), findsOneWidget);
    expect(find.text('Family function'), findsOneWidget);
    expect(find.text('Release week — please reschedule.'), findsOneWidget);
    expect(find.text('Approved'), findsOneWidget);
    expect(find.text('Rejected'), findsWidgets);
  });
}
