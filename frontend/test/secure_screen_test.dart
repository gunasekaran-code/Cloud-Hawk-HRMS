import 'package:cloudhawk_hrms/services/auth_service.dart';
import 'package:cloudhawk_hrms/services/shell_session.dart';
import 'package:cloudhawk_hrms/widgets/secure_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.cloudhawk.hrms/secure_screen');

  testWidgets('Android: FLAG_SECURE is on while any secure screen is open',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final calls = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
        (call) async {
      expect(call.method, 'setSecure');
      calls.add(call.arguments);
      return null;
    });

    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: nav,
      home: const Text('Dashboard'),
    ));
    expect(calls, isEmpty); // ordinary screens are left alone

    nav.currentState!.push(MaterialPageRoute(
        builder: (_) => const SecureScreen(child: Text('Payslip'))));
    await tester.pumpAndSettle();
    expect(calls, [true]);

    // A second secure screen on top: still on, no extra call.
    nav.currentState!.push(MaterialPageRoute(
        builder: (_) => const SecureScreen(child: Text('Letters'))));
    await tester.pumpAndSettle();
    expect(calls, [true]);

    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(calls, [true]); // the payslip is still open

    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(calls, [true, false]);

    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('iOS: the screen is covered while the app is in the background',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await tester.pumpWidget(const MaterialApp(
      home: SecureScreen(child: Text('Net pay 15,000')),
    ));
    expect(find.byType(Image), findsNothing);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(find.byType(Image), findsOneWidget); // the logo cover

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.byType(Image), findsNothing);
    expect(find.text('Net pay 15,000'), findsOneWidget);

    debugDefaultTargetPlatformOverride = null;
  });

  test('logging out clears what the last person left in memory', () async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    var cleared = false;
    AuthService.onSessionCleared = () => cleared = true;
    ShellSession.unreadMessages.value = 4;
    ShellSession.setNotifications([
      ShellNotification(
        id: '1',
        title: 'Leave approved',
        message: '',
        createdAt: DateTime(2026, 11, 1),
        icon: Icons.notifications_none_rounded,
        route: '/dashboard',
      ),
    ], 1);

    await AuthService.instance.logout();

    expect(cleared, isTrue);
    expect(ShellSession.user.value, isNull);
    expect(ShellSession.unreadMessages.value, 0);
    // The last person's notifications are gone; the next sign-in loads its own.
    expect(ShellSession.notifications.value, isEmpty);
    expect(ShellSession.unreadNotifications, 0);
    AuthService.onSessionCleared = null;
  });
}
