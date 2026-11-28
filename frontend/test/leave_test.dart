import 'package:cloudhawk_hrms/l10n/generated/app_localizations.dart';
import 'package:cloudhawk_hrms/models/leave_model.dart';
import 'package:cloudhawk_hrms/screens/Requests/my_leave_screen.dart';
import 'package:cloudhawk_hrms/services/api_client.dart';
import 'package:cloudhawk_hrms/services/leave_service.dart';
import 'package:cloudhawk_hrms/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers `/leaves*` like the backend's `data` field and records writes.
class _FakeApi implements ApiClient {
  Map<String, String>? lastQuery;
  final List<(String, String, Map<String, dynamic>?)> writes = [];

  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async {
    lastQuery = query;
    return switch (path) {
      // Shaped like LeaveController::balance.
      '/leaves/balance' => {
          'year': 2026,
          'balance': [
            {'id': 1, 'name': 'Casual Leave', 'max_days_year': 10, 'used': 3, 'remaining': 7},
            {'id': 4, 'name': 'Work From Home', 'max_days_year': null, 'used': 2, 'remaining': null},
          ],
        },
      // Shaped like Leave::listFor.
      '/leaves' => {
          'data': [
            {
              'id': 9,
              'leave_type_id': 1,
              'leave_type_name': 'Casual Leave',
              'from_date': '2026-11-10',
              'to_date': '2026-11-12',
              'total_days': '3',
              'reason': 'Wedding',
              'status': 'pending',
              'admin_remarks': null,
            },
            {
              'id': 8,
              'leave_type_id': null,
              'leave_type_name': null,
              'from_date': '2026-10-01',
              'to_date': '2026-10-01',
              'total_days': 1,
              'reason': 'Fever',
              'status': 'rejected',
              'admin_remarks': 'Please attach a certificate',
            },
          ],
          'meta': {'page': 1, 'per_page': 20, 'total': 21},
        },
      _ => throw const ApiException('Not found', statusCode: 404),
    };
  }

  @override
  Future<dynamic> post(String path, [Map<String, dynamic>? body]) async {
    writes.add(('POST', path, body));
    return {
      'id': 10,
      ...body!,
      'total_days': 2,
      'status': 'pending',
    };
  }

  @override
  Future<dynamic> patch(String path, [Map<String, dynamic>? body]) async {
    writes.add(('PATCH', path, body));
    return null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const casual = LeaveBalance(typeId: 1, type: 'Casual Leave', allowed: 10, used: 3);

  test('maps balances, including unlimited types', () async {
    final balances = await ApiLeaveService(api: _FakeApi(), userId: () => 42)
        .loadBalances();

    final [cl, wfh] = balances;
    expect((cl.typeId, cl.type, cl.allowed, cl.used, cl.left), (1, 'Casual Leave', 10, 3, 7));
    expect(cl.isInfinite, isFalse);
    expect(wfh.isInfinite, isTrue);
    expect(wfh.left, isNull);
  });

  test('lists the signed-in user\'s own requests', () async {
    final api = _FakeApi();
    final page = await ApiLeaveService(api: api, userId: () => 42)
        .loadRequests(status: LeaveStatus.pending);

    // Admins would otherwise get everyone's requests.
    expect(api.lastQuery, {
      'user_id': '42',
      'status': 'pending',
      'page': '1',
      'per_page': '20',
    });
    expect(page.total, 21);
    expect(page.hasMore, isTrue);

    final [pending, rejected] = page.requests;
    expect(pending.id, '9');
    expect(pending.type, 'Casual Leave');
    expect(pending.from, DateTime(2026, 11, 10));
    expect(pending.days, 3);
    expect(pending.canCancel, isTrue);

    expect(rejected.type, 'Leave'); // no type chosen
    expect(rejected.status, LeaveStatus.rejected);
    expect(rejected.adminRemarks, 'Please attach a certificate');
    expect(rejected.canCancel, isFalse);
  });

  test('applies and cancels through the leave routes', () async {
    final api = _FakeApi();
    final service = ApiLeaveService(api: api, userId: () => 42);

    final saved = await service.apply(NewLeave(
      type: casual,
      from: DateTime(2026, 11, 6),
      to: DateTime(2026, 11, 9),
      reason: ' Trip ',
    ));
    await service.cancel(saved);

    expect(api.writes.map((w) => '${w.$1} ${w.$2}'),
        ['POST /leaves', 'PATCH /leaves/10/cancel']);
    expect(api.writes.first.$3, {
      'leave_type_id': 1,
      'from_date': '2026-11-06',
      'to_date': '2026-11-09',
      'reason': 'Trip',
    });
    // The server's working-day count, not the calendar span.
    expect(saved.days, 2);
    expect(saved.type, 'Casual Leave');
  });

  test('Sundays are not counted', () {
    NewLeave range(DateTime from, DateTime to) =>
        NewLeave(type: casual, from: from, to: to, reason: 'x');
    // Fri 6 Nov – Mon 9 Nov 2026 has Sunday the 8th.
    expect(range(DateTime(2026, 11, 6), DateTime(2026, 11, 9)).daysExcludingSundays, 3);
    expect(range(DateTime(2026, 11, 8), DateTime(2026, 11, 8)).daysExcludingSundays, 0);
  });

  testWidgets('shows balances and requests, and cancels a pending one',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final service = DemoLeaveService();
    // Real time: the demo's latency would never pass on the test's fake
    // clock before the first pump.
    await tester.runAsync(() => service.apply(NewLeave(
          type: casual,
          from: DateTime(2026, 11, 10),
          to: DateTime(2026, 11, 11),
          reason: 'Family function',
        )));

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      // The desktop sidebar needs the app's strings.
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MyLeaveScreen(service: service),
    ));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('10 / 10'), findsNWidgets(2)); // Casual and Sick Leave
    expect(find.text('12 / 12'), findsOneWidget); // Earned Leave
    expect(find.text('∞'), findsOneWidget); // Work From Home tile
    expect(find.text('Family function'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel request'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Cancelled'), findsOneWidget);
    expect(find.text('Cancel'), findsNothing);

    // Let the confirmation toast finish.
    await tester.pump(const Duration(seconds: 5));
  });
}
