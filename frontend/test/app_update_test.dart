import 'package:flutter/foundation.dart';
import 'package:cloudhawk_hrms/services/app_update_service.dart';
import 'package:cloudhawk_hrms/services/shell_session.dart';
import 'package:cloudhawk_hrms/theme/app_theme.dart';
import 'package:cloudhawk_hrms/widgets/app_update_dialog.dart';
import 'package:cloudhawk_hrms/widgets/app_update_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Google Play's in-app update API, faked over the plugin's channels.
class _FakePlay {
  Object? checkResult; // a map, or a PlatformException to throw
  final calls = <String>[];

  static Map<String, Object?> available({int versionCode = 4}) => {
        'updateAvailability': 2, // updateAvailable
        'immediateAllowed': true,
        'flexibleAllowed': true,
        'availableVersionCode': versionCode,
        'installStatus': 0,
        'packageName': 'com.cloudhawk.hrms',
        'clientVersionStalenessDays': 2,
        'updatePriority': 0,
      };

  void install(WidgetTester tester) {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        const MethodChannel('de.ffuf.in_app_update/methods'), (call) async {
      calls.add(call.method);
      if (call.method == 'checkForUpdate') {
        final result = checkResult;
        if (result is PlatformException) throw result;
        return result;
      }
      return null; // start…/complete…: success
    });
    // The two status streams: accept listen / cancel.
    for (final name in [
      'de.ffuf.in_app_update/stateEvents',
      'com.cloudhawk.hrms/update_progress',
    ]) {
      messenger.setMockMethodCallHandler(
          MethodChannel(name), (call) async => null);
    }
  }
}

void main() {
  late AppUpdateService service;
  late _FakePlay play;
  late GlobalKey<NavigatorState> nav;
  var signedIn = true;
  late List<Uri> opened;
  var storeAppInstalled = true;

  setUp(() {
    PackageInfo.setMockInitialValues(
      appName: 'Cloud Hawk HRMS',
      packageName: 'com.cloudhawk.hrms',
      version: '1.0.1',
      buildNumber: '3',
      buildSignature: '',
    );
    service = AppUpdateService.fresh()
      ..isSupported = (() => true)
      ..isSignedIn = (() => signedIn)
      ..openLink = ((uri) async {
        opened.add(uri);
        return uri.scheme != 'market' || storeAppInstalled;
      });
    opened = [];
    storeAppInstalled = true;
    signedIn = true;
    play = _FakePlay();
    nav = GlobalKey<NavigatorState>();
  });

  tearDown(() => service.stop());

  Future<void> pumpApp(WidgetTester tester, {String home = '/dashboard'}) async {
    play.install(tester);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      navigatorKey: nav,
      navigatorObservers: [service.navigatorObserver],
      builder: (context, child) =>
          AppUpdateBanner(service: service, child: child!),
      initialRoute: home,
      onGenerateRoute: (settings) => MaterialPageRoute(
        settings: settings,
        builder: (_) => Scaffold(body: Text('page ${settings.name}')),
      ),
    ));
  }

  Future<void> startAndWait(WidgetTester tester) async {
    service.start(navigatorKey: nav);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  }

  const question = AppUpdateDialog.message;

  testWidgets('Go to update opens the Play Store, no in-app download',
      (tester) async {
    await pumpApp(tester);
    play.checkResult = _FakePlay.available();
    await startAndWait(tester);

    expect(find.text(question), findsOneWidget);
    await tester.tap(find.text(AppUpdateDialog.actionLabel));
    await tester.pumpAndSettle();

    expect(find.text(question), findsNothing);
    expect(opened, [Uri.parse('market://details?id=com.cloudhawk.hrms')]);
    expect(play.calls, isNot(contains('startFlexibleUpdate')));
    expect(service.status.value.phase, AppUpdatePhase.none);
    expect(find.text('Downloading update'), findsNothing);
  });

  testWidgets('without the Play Store app, opens the Play web page',
      (tester) async {
    storeAppInstalled = false;
    await pumpApp(tester);
    play.checkResult = _FakePlay.available();
    await startAndWait(tester);

    await tester.tap(find.text(AppUpdateDialog.actionLabel));
    await tester.pumpAndSettle();

    expect(opened.last, Uri.parse(AppUpdateService.playStoreUrl));
  });

  testWidgets('Not now: the app carries on and is not asked again at once',
      (tester) async {
    await pumpApp(tester);
    play.checkResult = _FakePlay.available();
    await startAndWait(tester);

    // Not now: tap outside the dialog.
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(find.text(question), findsNothing);
    expect(find.text('page /dashboard'), findsOneWidget);
    expect(play.calls, isNot(contains('startFlexibleUpdate')));

    // Back to the foreground later: the same version isn't asked again yet.
    await service.check();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text(question), findsNothing);
  });

  testWidgets('waits for the splash to finish before asking', (tester) async {
    await pumpApp(tester, home: '/');
    play.checkResult = _FakePlay.available();
    await startAndWait(tester);
    expect(find.text(question), findsNothing);

    nav.currentState!.pushReplacementNamed('/dashboard');
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text(question), findsOneWidget);
  });

  testWidgets('not on the login screen; shown right after signing in',
      (tester) async {
    signedIn = false;
    ShellSession.user.value = null;
    await pumpApp(tester, home: '/login');
    play.checkResult = _FakePlay.available();
    await startAndWait(tester);
    expect(find.text(question), findsNothing);

    // Signing in checks Play again and asks on the first page after login.
    signedIn = true;
    ShellSession.user.value = const ShellUser(name: 'A', roleLabel: 'Employee');
    nav.currentState!.pushNamedAndRemoveUntil('/dashboard', (_) => false);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text(question), findsOneWidget);
    expect(find.text('page /dashboard'), findsOneWidget);
    ShellSession.user.value = null;
  });

  testWidgets('APP_STATUS=update preview works without Play (e.g. Chrome)',
      (tester) async {
    // Not Android (as on Chrome): the Play web page, not the store app.
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    service
      ..isSupported = (() => false)
      ..preview = true;
    await pumpApp(tester);
    await startAndWait(tester);
    expect(find.text(question), findsOneWidget);

    await tester.tap(find.text(AppUpdateDialog.actionLabel));
    await tester.pumpAndSettle();
    expect(opened.last, Uri.parse(AppUpdateService.playStoreUrl));
    expect(opened, [Uri.parse(AppUpdateService.playStoreUrl)]);
    expect(play.calls, isEmpty); // Google Play's update API was never used.
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('no question when Play errors or offers no newer version',
      (tester) async {
    await pumpApp(tester);

    // Not installed from Play / offline.
    play.checkResult = PlatformException(code: 'TASK_FAILURE', message: '-10');
    await startAndWait(tester);
    expect(find.text(question), findsNothing);

    // Play offers the installed build (version code 3).
    play.checkResult = _FakePlay.available(versionCode: 3);
    await service.check();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text(question), findsNothing);

    // No update at all.
    play.checkResult = {
      ..._FakePlay.available(),
      'updateAvailability': 1,
    };
    await service.check();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text(question), findsNothing);
    expect(find.text('page /dashboard'), findsOneWidget);
  });

  testWidgets('web and iOS: never asks Play', (tester) async {
    await pumpApp(tester);
    service.isSupported = () => false;
    play.checkResult = _FakePlay.available();
    await startAndWait(tester);
    expect(play.calls, isEmpty);
  });
}
