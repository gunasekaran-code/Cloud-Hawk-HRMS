import 'package:cloudhawk_hrms/models/holiday_model.dart';
import 'package:cloudhawk_hrms/screens/Attendance/attendance_holidays_screen.dart';
import 'package:cloudhawk_hrms/services/api_client.dart';
import 'package:cloudhawk_hrms/services/holiday_service.dart';
import 'package:cloudhawk_hrms/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers `/holidays?year=` like Holiday::forYear.
class _FakeApi implements ApiClient {
  Map<String, String>? lastQuery;

  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async {
    expect(path, '/holidays');
    lastQuery = query;
    return [
      {
        'id': 4,
        'name': 'Vijayadasami',
        'holiday_date': '2026-10-20',
        'recurring': 0,
        'occurs_on': '2026-10-20',
      },
      {
        'id': 1,
        'name': 'Independence Day',
        'holiday_date': '2024-08-15',
        'recurring': '1',
        'occurs_on': '2026-08-15',
      },
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('maps the year\'s holidays, soonest first', () async {
    final api = _FakeApi();
    final holidays = await ApiHolidayService(api: api).load(2026);

    expect(api.lastQuery, {'year': '2026'});
    final [independence, vijayadasami] = holidays;
    // A yearly holiday shows on this year's date, not the year it was added.
    expect(independence.date, DateTime(2026, 8, 15));
    expect(independence.type, HolidayType.yearly);
    expect(vijayadasami.id, '4');
    expect(vijayadasami.type, HolidayType.oneTime);

    expect(vijayadasami.isUpcoming(DateTime(2026, 10, 20, 18)), isTrue);
    expect(vijayadasami.isUpcoming(DateTime(2026, 10, 21)), isFalse);
  });

  testWidgets('lists the holidays and switches years', (tester) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final year = DateTime.now().year;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: HolidaysScreen(service: DemoHolidayService()),
    ));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Vijayadasami'), findsOneWidget);
    expect(find.text('Christmas'), findsOneWidget);
    expect(find.textContaining('5 holidays in $year'), findsOneWidget);

    await tester.tap(find.text('$year'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('${year + 1}').last);
    await tester.pump(const Duration(seconds: 1));

    // The one-off holidays were only this year.
    expect(find.text('Vijayadasami'), findsNothing);
    expect(find.textContaining('3 holidays in ${year + 1}'), findsOneWidget);
  });
}
