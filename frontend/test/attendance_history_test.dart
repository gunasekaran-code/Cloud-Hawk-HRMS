import 'package:cloudhawk_hrms/l10n/generated/app_localizations.dart';
import 'package:cloudhawk_hrms/models/attendance_history_model.dart';
import 'package:cloudhawk_hrms/screens/Attendance/attendance_history_screen.dart';
import 'package:cloudhawk_hrms/services/api_client.dart';
import 'package:cloudhawk_hrms/services/attendance_history_service.dart';
import 'package:cloudhawk_hrms/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers `/attendance/history` and records the query it was asked.
class _FakeApi implements ApiClient {
  _FakeApi(this.response);

  final Object? response;
  Map<String, String>? lastQuery;

  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async {
    expect(path, '/attendance/history');
    lastQuery = query;
    return response;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  // Shaped like Attendance::history with decorateHistoryRow/attachSessions.
  final response = {
    'data': [
      {
        'attendance_date': '2026-11-03',
        'check_in_time': '2026-11-03 09:58:00',
        'check_out_time': null,
        'working_minutes': 146,
        'status': 'present',
        'is_late': 0,
        'in_progress': true,
        'missed_checkout': false,
        'overtime_minutes': 0,
        'work_summary': null,
      },
      {
        'attendance_date': '2026-11-01',
        'check_in_time': '2026-11-01 12:24:00',
        'check_out_time': '2026-11-01 18:37:00',
        'working_minutes': '373',
        'status': 'late',
        'is_late': '1',
        'late_status': 'pending',
        'late_reason_text': 'Others: Bus delay',
        'in_progress': false,
        'missed_checkout': false,
        'overtime_minutes': 7,
        'work_summary': 'Payroll\nBug fixes',
      },
      {
        'attendance_date': '2026-10-31',
        'check_in_time': '2026-10-31 09:40:00',
        'check_out_time': null,
        'working_minutes': null,
        'status': 'half_day',
        'is_late': 0,
        'in_progress': false,
        'missed_checkout': true,
      },
    ],
    'meta': {'page': 2, 'per_page': 10, 'total': 23, 'total_pages': 3},
  };

  test('maps a history page and sends the filters', () async {
    final api = _FakeApi(response);
    final page = await ApiAttendanceHistoryService(api: api).load(
      from: DateTime(2026, 10, 1),
      to: DateTime(2026, 11, 3),
      status: AttendanceStatus.halfDay,
      page: 2,
      perPage: 10,
    );

    expect(api.lastQuery, {
      'from': '2026-10-01',
      'to': '2026-11-03',
      'status': 'half_day',
      'page': '2',
      'per_page': '10',
    });

    expect(page.total, 23);
    expect(page.totalPages, 3);
    expect((page.firstIndex, page.lastIndex), (11, 13));
    expect(page.hasPrevious, isTrue);
    expect(page.hasNext, isTrue);
    expect(page.hasLiveRecord, isTrue);

    final [today, late, missed] = page.records;
    expect(today.inProgress, isTrue);
    expect(today.worked, const Duration(minutes: 146));
    expect(today.checkIn, DateTime(2026, 11, 3, 9, 58));

    expect(late.isLate, isTrue);
    expect(late.status, AttendanceStatus.late);
    expect(late.lateApproval, LateApproval.pending);
    expect(late.lateReason, 'Others: Bus delay');
    expect(late.worked, const Duration(minutes: 373));
    expect(late.overtime, const Duration(minutes: 7));

    expect(missed.missedCheckout, isTrue);
    expect(missed.worked, isNull);
    expect(missed.status, AttendanceStatus.halfDay);
  });

  test('no filters sends only the page', () async {
    final api = _FakeApi({'data': [], 'meta': {'total': 0}});
    final page = await ApiAttendanceHistoryService(api: api).load();

    expect(api.lastQuery, {'page': '1', 'per_page': '10'});
    expect(page.records, isEmpty);
    expect(page.totalPages, 1);
  });

  testWidgets('pages through the history from the service', (tester) async {
    tester.view.physicalSize = const Size(1400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      // The desktop sidebar needs the app's strings.
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: AttendanceHistoryScreen(
        service: DemoAttendanceHistoryService(
          clock: () => DateTime(2026, 11, 3, 12, 24),
        ),
      ),
    ));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('42 records'), findsOneWidget);
    expect(find.text('1 - 10 of 42'), findsOneWidget);
    expect(find.text('Working'), findsOneWidget);
    expect(find.text('2h 26m (so far)'), findsOneWidget);
    expect(find.text('Awaiting approval'), findsOneWidget);

    await tester.tap(find.byTooltip('Next page'));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('11 - 20 of 42'), findsOneWidget);
    expect(find.text('Working'), findsNothing);

    // Let the one-minute refresh timer go quiet before the test ends.
    await tester.pumpWidget(const SizedBox());
  });
}
