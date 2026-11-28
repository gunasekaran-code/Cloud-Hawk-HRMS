import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cloudhawk_hrms/routes/app_routes.dart';
import 'package:cloudhawk_hrms/screens/Dashboard/employee_dashboard.dart';
import 'package:cloudhawk_hrms/services/employee_dashboard_repository.dart';

void main() {
  testWidgets('Dashboard loads and sends Check Out to Mark Attendance',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 5200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    // The full app opens on the login screen without a session, so the
    // dashboard is pumped on its own with demo data.
    await tester.pumpWidget(MaterialApp(
      home: EmployeeDashboardScreen(
        // Mid-morning, so the demo day starts checked in at 09:58.
        repository: DemoEmployeeDashboardRepository(
          clock: () => DateTime(2026, 11, 2, 10, 49),
        ),
      ),
      onGenerateRoute: (settings) => MaterialPageRoute(
        settings: settings,
        builder: (_) => Scaffold(body: Text('Route ${settings.name}')),
      ),
    ));
    await tester.pump(const Duration(seconds: 1));

    expect(find.textContaining('Monthly Working Hours', findRichText: true), findsOneWidget);
    expect(find.textContaining('Recent Attendance', findRichText: true), findsOneWidget);
    expect(find.text('Logged in'), findsOneWidget);

    // Check-out needs a selfie and location, taken on Mark Attendance.
    await tester.tap(find.text('Check Out'));
    await tester.pumpAndSettle();

    expect(find.text('Route ${AppRoutes.markAttendance}'), findsOneWidget);
  });
}
