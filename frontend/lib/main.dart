import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'l10n/generated/app_localizations.dart';
import 'routes/app_routes.dart';
import 'services/api_client.dart';
import 'services/app_update_service.dart';
import 'services/auth_service.dart';
import 'services/connectivity_service.dart';
import 'services/device_permissions.dart';
import 'services/shell_session.dart';
import 'theme/app_theme.dart';
import 'theme/glass_toast.dart';
import 'theme/theme_controller.dart';
import 'theme/locale_controller.dart';
import 'widgets/app_drawer.dart' show SidebarRouteSettings;
import 'widgets/app_loader.dart';
import 'widgets/app_update_banner.dart';
import 'widgets/secure_screen.dart';
import 'services/captcha_service.dart';

import 'screens/Attendance/attendance_mark_screen.dart';
import 'screens/Attendance/attendance_history_screen.dart';
import 'screens/Attendance/attendance_calendar_screen.dart';
import 'screens/Attendance/attendance_permissions_screen.dart';
import 'screens/Attendance/attendance_holidays_screen.dart';

import 'screens/auth/login_screen.dart';
import 'screens/splash/splash_screen.dart';

import 'screens/Dashboard/employee_dashboard.dart';

import 'screens/Requests/my_leave_screen.dart';
import 'screens/Requests/my_reimbursements_screen.dart';

import 'screens/Productivity/Messages_screen.dart';
import 'screens/Productivity/MyTasks_screen.dart'; 
import 'screens/Productivity/MyMeetings_screen.dart';
import 'screens/Productivity/HelpDesk_screen.dart'; 
import 'screens/Productivity/NoticeBoard_screen.dart'; 
import 'screens/Productivity/Documents_screen.dart';

import 'screens/Profile/MyPayslip_screen.dart';
import 'screens/Profile/MyProfile_screen.dart'; 

import 'screens/My letters/HrLetters_screen.dart';

Future<void> main() async {
  // Release builds print nothing: no error details, ids or server
  // messages in the device log. Debug and profile builds log as before.
  if (kReleaseMode) debugPrint = (String? message, {int? wrapWidth}) {};

  WidgetsFlutterBinding.ensureInitialized();
  AppLoader.warmUp();
  ConnectivityService.instance.start();
  _wireAuth();
  await AuthService.instance.restore();

  WidgetsFlutterBinding.ensureInitialized();

  await CaptchaService.initialize();
  runApp(const CloudHawkApp());

  // Google Play in-app updates (Android only): checks now and whenever the
  // app returns to the foreground.
  AppUpdateService.instance.start(navigatorKey: ToastService.navigatorKey);
}

/// Sign-out from the app bar / drawer, and the way back to the login screen
/// when the server ends the session.
void _wireAuth() {
  // Whenever the session ends (sign-out, expiry, revoked), drop pictures of
  // the last person (profile photo, receipts, documents) from memory, then
  // load the logo again so the login screen and loaders show it at once.
  AuthService.onSessionCleared = () {
    final images = PaintingBinding.instance.imageCache;
    images.clear();
    images.clearLiveImages();
    AppLoader.warmUp();
    // The next sign-in may ask for camera / location again if still needed.
    DevicePermissions.instance.reset();
  };

  void toLogin() => ToastService.navigatorKey.currentState
      ?.pushNamedAndRemoveUntil(AppRoutes.login, (route) => false);

  ShellSession.onSignOut = (context) async {
    await AuthService.instance.logout();
    toLogin();
  };

  // A server-side session timeout is renewed silently with the stored
  // sign-in; onUnauthorized below only runs when that is refused.
  AuthService.instance.attach();

  ApiClient.instance.onUnauthorized = () {
    final wasSignedIn = AuthService.instance.isSignedIn;
    AuthService.instance.clearLocalSession();
    if (!wasSignedIn) return;
    toLogin();
    ToastService.show(
      title: 'Session expired',
      message: 'Please sign in again.',
      type: ToastType.warning,
    );
  };
}

class CloudHawkApp extends StatelessWidget {
  const CloudHawkApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeController.mode,
      builder: (context, themeMode, _) {
        return ValueListenableBuilder<Locale>(
          valueListenable: LocaleController.locale,
          builder: (context, locale, __) {
            return MaterialApp(
              navigatorKey: ToastService.navigatorKey,
              navigatorObservers: [AppUpdateService.instance.navigatorObserver],
              // Update download progress / "Restart to install", over every
              // page.
              // Text sized for the screen (phone / tablet / web), then the
              // update banner over every page.
              builder: (context, child) => AppTypography.responsive(
                context,
                AppUpdateBanner(child: child ?? const SizedBox.shrink()),
              ),
              onGenerateTitle: (context) =>
                  AppLocalizations.of(context).appTitle,
              debugShowCheckedModeBanner: false,
              theme: AppTheme.light,
              darkTheme: AppTheme.dark,
              themeMode: themeMode,

              // --- Localization wiring ---
              locale: locale,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,

              // App launch opens '/' (the splash). A web deep link such as
              // '/dashboard' opens just that page: the default would stack
              // the splash under it and give the first page a back button.
              onGenerateInitialRoutes: (initialRoute) =>
                  [_onGenerateRoute(RouteSettings(name: initialRoute))],
              onGenerateRoute: _onGenerateRoute,
            );
          },
        );
      },
    );
  }

  Route<dynamic> _onGenerateRoute(RouteSettings settings) {
    Widget page;

    // Every page but the splash and login screens needs a session.
    final name = settings.name == AppRoutes.splash ||
            settings.name == AppRoutes.login
        ? settings.name
        : !AuthService.instance.isSignedIn
            ? AppRoutes.login
            : settings.name;

    switch (name) {
      case AppRoutes.splash:
        page = const SplashScreen();
      case AppRoutes.login:
        page = const LoginScreen();
      case AppRoutes.markAttendance:
        page = const MarkAttendanceScreen();
      case AppRoutes.attendanceHistory:
        page = const AttendanceHistoryScreen();
      case AppRoutes.attendanceCalendar:
        page = const AttendanceCalendarScreen();
      case AppRoutes.attendancePermissions:
        page = const AttendancePermissionsScreen();
      case AppRoutes.myLeave:
        page = const MyLeaveScreen();
      case AppRoutes.myReimbursements:
        page = const MyReimbursementsScreen();
      case AppRoutes.holidays:
        page = const HolidaysScreen();
      case AppRoutes.messages:
        page = const MessagesScreen();
      case AppRoutes.myTasks:
        page = const MyTasksScreen();
      case AppRoutes.myMeetings:
        page = const MyMeetingsScreen();
      case AppRoutes.helpDesk:
        page = const HelpDeskScreen();
      case AppRoutes.noticeBoard:
        page = const NoticeBoardScreen();
      // Sensitive screens: no screenshots or recordings (Android) and a
      // covered app-switcher preview (iOS).
      case AppRoutes.myDocuments:
        page = const SecureScreen(child: DocumentsScreen());
      case AppRoutes.payslip:
        page = const SecureScreen(child: MyPayslipScreen());
      case AppRoutes.profile:
        page = const MyProfileScreen();
      case AppRoutes.hrLetters:
        page = const SecureScreen(child: HrLettersScreen());

      case AppRoutes.dashboard:

      default:
        page = const EmployeeDashboardScreen();
    }

    // Pages opened from the web sidebar swap instantly: the new page draws
    // the same sidebar in the same place, so only the content changes.
    if (settings is SidebarRouteSettings) {
      return PageRouteBuilder(
        settings: settings,
        pageBuilder: (_, __, ___) => page,
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
      );
    }
    return MaterialPageRoute(builder: (_) => page, settings: settings);
  }
}
