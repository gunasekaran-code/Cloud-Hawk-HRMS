import 'package:cloudhawk_hrms/models/attendance_calendar_model.dart';
import 'package:cloudhawk_hrms/screens/Attendance/attendance_calendar_screen.dart';
import 'package:cloudhawk_hrms/services/api_client.dart';
import 'package:cloudhawk_hrms/services/attendance_calendar_service.dart';
import 'package:cloudhawk_hrms/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers `/attendance/calendar` and records the month it was asked for.
class _FakeApi implements ApiClient {
  _FakeApi(this.response);

  final Object? response;
  Map<String, String>? lastQuery;

  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async {
    expect(path, '/attendance/calendar');
    lastQuery = query;
    return response;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('maps the month: worked days, holidays and Sundays', () async {
    // Shaped like AttendanceController::calendar.
    final api = _FakeApi({
      'month': '2026-10',
      'days': {
        '2026-10-16': {
          'attendance_date': '2026-10-16',
          'status': 'late',
          'check_in_time': '2026-10-16 10:00:00',
          'check_out_time': '2026-10-16 18:33:00',
          'working_minutes': '513',
          'is_late': 1,
        },
        '2026-10-19': {
          'attendance_date': '2026-10-19',
          'status': 'half_day',
          'check_in_time': '2026-10-19 09:50:00',
          'check_out_time': null,
          'working_minutes': null,
        },
      },
      'holidays': {'2026-10-19': 'Saraswathi Pooja', '2026-10-20': 'Vijayadasami'},
      'counts': {'present': 0, 'late': 1, 'half_day': 1, 'wfh': '0'},
    });

    final month =
        await ApiAttendanceCalendarService(api: api).load(DateTime(2026, 10, 15));

    expect(api.lastQuery, {'month': '2026-10'});
    expect(month.month, DateTime(2026, 10));

    final late = month.dayOf(16);
    expect(late.status, DayStatus.late);
    expect(late.checkIn, DateTime(2026, 10, 16, 10));
    expect(late.worked, const Duration(minutes: 513));

    // Worked on a holiday: the attendance wins, the name is kept.
    final worked = month.dayOf(19);
    expect(worked.status, DayStatus.halfDay);
    expect(worked.holidayName, 'Saraswathi Pooja');
    expect(worked.worked, isNull);

    expect(month.dayOf(20).status, DayStatus.holiday);
    expect(month.dayOf(20).note, 'Vijayadasami');
    expect(month.dayOf(18).status, DayStatus.weekOff); // a Sunday
    expect(month.dayOf(21).status, DayStatus.none);

    expect(month.count(DayStatus.late), 1);
    expect(month.count(DayStatus.halfDay), 1);
    expect(month.count(DayStatus.present), 0);
  });

  test('an empty month arrives as PHP empty arrays', () async {
    final api = _FakeApi({
      'month': '2026-12',
      'days': [],
      'holidays': [],
      'counts': {'present': 0},
    });

    final month = await ApiAttendanceCalendarService(api: api).load(DateTime(2026, 12));

    expect(month.days, isEmpty);
    expect(month.dayOf(6).status, DayStatus.weekOff);
    expect(month.dayOf(7).status, DayStatus.none);
  });

  testWidgets('shows the month from the service and moves between months',
      (tester) async {
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: AttendanceCalendarScreen(
        service: DemoAttendanceCalendarService(
          clock: () => DateTime(2026, 11, 3, 12),
        ),
      ),
    ));
    await tester.pump(const Duration(seconds: 1));

    final now = DateTime.now();
    final monthName = '${const [
      'January', 'February', 'March', 'April', 'May', 'June', 'July',
      'August', 'September', 'October', 'November', 'December',
    ][now.month - 1]} ${now.year}';
    expect(find.text(monthName), findsOneWidget);

    // Back to October 2026 from wherever the test runs.
    final back = (now.year - 2026) * 12 + now.month - 10;
    for (var i = 0; i < back; i++) {
      await tester.tap(find.byIcon(Icons.chevron_left_rounded));
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.text('October 2026'), findsOneWidget);
    // The demo is late on the 1st, 16th and 31st, all weekdays in October.
    expect(find.text('3 '), findsOneWidget);

    await tester.tap(find.text('20'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Vijayadasami'), findsWidgets);
  });
}
