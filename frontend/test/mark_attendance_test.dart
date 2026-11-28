import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cloudhawk_hrms/screens/Attendance/attendance_mark_screen.dart';
import 'package:cloudhawk_hrms/services/attendance_mark_service.dart';
import 'package:cloudhawk_hrms/theme/app_theme.dart';

void main() {
  testWidgets('Mark Attendance shows the open session and edits the plan',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: MarkAttendanceScreen(
        // Mid-morning, so the demo day starts checked in at 09:58.
        service: DemoAttendanceMarkService(
          clock: () => DateTime(2026, 11, 2, 10, 49),
        ),
      ),
    ));
    await tester.pump(const Duration(seconds: 1));

    expect(find.textContaining('currently checked in since 09:58'), findsOneWidget);
    // KPI row: status, time worked so far, sessions, plan.
    expect(find.text('In since 09:58'), findsOneWidget);
    expect(find.text('WORKED TODAY'), findsOneWidget);
    expect(find.text('0/1'), findsOneWidget);
    expect(find.text('Start Camera'), findsOneWidget);
    expect(find.text('Capture Location'), findsOneWidget);
    expect(find.text('0/1 done · 0%'), findsOneWidget);
    expect(find.text('1 planned task still pending:'), findsOneWidget);
    expect(find.text('In progress'), findsOneWidget);

    // No selfie, fix or summary yet, so Check Out stays disabled.
    final checkOut = tester.widget<ButtonStyleButton>(find.ancestor(
      of: find.text('Check Out'),
      matching: find.bySubtype<ButtonStyleButton>(),
    ));
    expect(checkOut.onPressed, isNull);

    await tester.enterText(
      find.widgetWithText(TextField, 'What will you work on today? e.g. Finish payroll'),
      'Fix login bug',
    );
    await tester.tap(find.text('Add'));
    await tester.pump();
    expect(find.text('0/2 done · 0%'), findsOneWidget);

    await tester.tap(find.text('Payroll module'));
    await tester.pump();
    expect(find.text('1/2 done · 50%'), findsOneWidget);
    expect(find.text('1 planned task still pending:'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
  });
}
