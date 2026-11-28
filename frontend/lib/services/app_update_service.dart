import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../routes/app_routes.dart';
import '../theme/glass_toast.dart';
import 'shell_session.dart';
import '../widgets/app_update_dialog.dart';

/// Where a Google Play update stands, for [AppUpdateBanner].
enum AppUpdatePhase {
  /// No update being downloaded.
  none,

  /// Downloading in the background; the app stays usable.
  downloading,

  /// Downloaded; a restart installs it.
  readyToInstall,
}

@immutable
class AppUpdateStatus {
  final AppUpdatePhase phase;

  /// 0–1 while downloading, null until Play reports the size.
  final double? progress;

  /// The person closed the banner (the download carries on).
  final bool hidden;

  const AppUpdateStatus._(this.phase, {this.progress, this.hidden = false});

  static const none = AppUpdateStatus._(AppUpdatePhase.none);
  const AppUpdateStatus.downloading([double? progress])
      : this._(AppUpdatePhase.downloading, progress: progress);
  static const readyToInstall =
      AppUpdateStatus._(AppUpdatePhase.readyToInstall);

  AppUpdateStatus copyWith({bool? hidden}) =>
      AppUpdateStatus._(phase, progress: progress, hidden: hidden ?? this.hidden);
}

/// Google Play in-app updates (Android only; does nothing on web and iOS).
///
/// - Checks Play when the app opens and when it comes back to the
///   foreground (at most every [_recheckAfter]).
/// - Asks in [AppUpdateDialog]. "Go to update" opens the app's Google Play
///   page ([playStoreUrl]; the Play Store app on Android), where the person
///   updates as usual; nothing is downloaded inside the app. "Not now"
///   leaves the app as it is and asks again after [_askAgainAfter] or on
///   the next sign-in.
/// - The question is only asked once someone is signed in: never on the
///   login, sign-up or password screens, the splash, another dialog, or
///   the check-in screen. Each sign-in checks Play again and shows it on
///   the first page after login (even if Cancel was tapped before).
/// - Any failure (offline, not installed from Play, old Play Store, no Play
///   at all) is silent: the app carries on without updating.
///
/// Preview: run a debug build with `--dart-define=APP_STATUS=update` to see
/// the dialog and the download banner on any platform (Chrome too) without
/// Google Play's update check. A fake update is offered after sign-in and
/// "Go to update" opens the Play page in a new tab. Release builds ignore
/// the flag.
///
/// Call [start] once, add [navigatorObserver] to the MaterialApp, and put
/// [AppUpdateBanner] above the navigator (MaterialApp.builder).
class AppUpdateService with WidgetsBindingObserver {
  AppUpdateService._();

  static final AppUpdateService instance = AppUpdateService._();

  /// A separate instance for tests.
  @visibleForTesting
  factory AppUpdateService.fresh() => AppUpdateService._();

  /// The app's Google Play listing.
  static const String packageId = 'com.cloudhawk.hrms';
  static const String playStoreUrl =
      'https://play.google.com/store/apps/details?id=$packageId&hl=en_IN';

  static const Duration _recheckAfter = Duration(minutes: 30);
  static const Duration _askAgainAfter = Duration(hours: 12);
  static const Duration _checkTimeout = Duration(seconds: 20);

  /// Byte counts from MainActivity (the plugin only reports the stage).
  static const EventChannel _progressChannel =
      EventChannel('com.cloudhawk.hrms/update_progress');

  final ValueNotifier<AppUpdateStatus> status =
      ValueNotifier(AppUpdateStatus.none);

  late final NavigatorObserver navigatorObserver = _TopRouteObserver(this);

  GlobalKey<NavigatorState>? _navigatorKey;
  bool _started = false;
  bool _checking = false;
  bool _asking = false;
  DateTime? _lastCheck;
  DateTime? _lastFailureToast;

  /// Version codes the person said Cancel to, and when.
  final Map<int, DateTime> _declined = {};

  /// A Play answer waiting for a suitable page to ask on.
  AppUpdateInfo? _pendingAsk;
  Route<dynamic>? _topRoute;

  StreamSubscription<InstallStatus>? _stageSub;
  StreamSubscription<dynamic>? _bytesSub;

  /// Overridable in tests.
  @visibleForTesting
  bool Function() isSupported =
      () => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Overridable in tests.
  @visibleForTesting
  DateTime Function() clock = DateTime.now;

  /// `--dart-define=APP_STATUS=update` in a debug / profile build.
  static const bool previewFromEnvironment = !kReleaseMode &&
      String.fromEnvironment('APP_STATUS') == 'update';

  /// Offers a fake update instead of asking Play; see the class docs.
  /// Overridable in tests.
  @visibleForTesting
  bool preview = previewFromEnvironment;

  bool get _enabled => preview || isSupported();

  /// Opens a link outside the app. Overridable in tests.
  @visibleForTesting
  Future<bool> Function(Uri uri) openLink =
      (uri) => launchUrl(uri, mode: LaunchMode.externalApplication);

  /// Whether someone is signed in; the question waits until then.
  /// Overridable in tests.
  @visibleForTesting
  bool Function() isSignedIn = () => ShellSession.user.value != null;

  bool _wasSignedIn = false;

  /// Starts watching for updates: one check now, then on every resume.
  void start({required GlobalKey<NavigatorState> navigatorKey}) {
    if (_started || !_enabled) return;
    _started = true;
    _navigatorKey = navigatorKey;
    WidgetsBinding.instance.addObserver(this);
    _wasSignedIn = isSignedIn();
    ShellSession.user.addListener(_onUserChanged);
    unawaited(check());
  }

  /// A fresh sign-in asks Play again, so the update is offered right after
  /// login even if it was declined earlier or checked minutes ago.
  void _onUserChanged() {
    final signedIn = isSignedIn();
    final justSignedIn = signedIn && !_wasSignedIn;
    _wasSignedIn = signedIn;
    if (!justSignedIn) return;
    _declined.clear();
    if (_pendingAsk != null) {
      _askWhenSuitable();
    } else {
      unawaited(check());
    }
  }

  @visibleForTesting
  void stop() {
    if (!_started) return;
    _started = false;
    WidgetsBinding.instance.removeObserver(this);
    ShellSession.user.removeListener(_onUserChanged);
    _stageSub?.cancel();
    _bytesSub?.cancel();
    _stageSub = null;
    _bytesSub = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(check(onResume: true));
  }

  /// Asks Play whether a newer version is published. Safe to call any
  /// time; returns quietly on any error.
  Future<void> check({bool onResume = false}) async {
    if (!_enabled || _checking || _asking) return;

    // Coming back from the camera, a file picker or Play itself shouldn't
    // ask Play again each time. A running download is always re-checked:
    // it may have finished while the app was in the background.
    final busy = status.value.phase != AppUpdatePhase.none;
    final last = _lastCheck;
    if (onResume &&
        !busy &&
        last != null &&
        clock().difference(last) < _recheckAfter) {
      return;
    }

    if (preview) {
      _lastCheck = clock();
      await _handle(_previewInfo);
      return;
    }

    _checking = true;
    try {
      final info = await InAppUpdate.checkForUpdate().timeout(_checkTimeout);
      _lastCheck = clock();
      await _handle(info);
    } on TimeoutException {
      debugPrint('AppUpdate: Play did not answer in time');
    } on PlatformException catch (e) {
      // e.g. ERROR_APP_NOT_OWNED (not installed from Play: debug builds,
      // sideloaded APKs), ERROR_API_NOT_AVAILABLE (no Play Store), offline.
      debugPrint('AppUpdate: check failed (${e.code}) ${e.message}');
    } on MissingPluginException {
      debugPrint('AppUpdate: plugin not available on this device');
    } catch (e) {
      debugPrint('AppUpdate: check failed: $e');
    } finally {
      _checking = false;
    }
  }

  Future<void> _handle(AppUpdateInfo info) async {
    // A flexible download that finished while the app was closed or in
    // the background: offer the restart again.
    if (info.installStatus == InstallStatus.downloaded) {
      _set(AppUpdateStatus.readyToInstall);
      return;
    }

    switch (info.updateAvailability) {
      case UpdateAvailability.developerTriggeredUpdateInProgress:
        if (_isDownloading(info.installStatus)) {
          // Our flexible download, still running.
          if (status.value.phase != AppUpdatePhase.downloading) {
            _set(const AppUpdateStatus.downloading());
          }
          _listen();
        } else if (info.immediateUpdateAllowed) {
          // An immediate update was interrupted: Play asks apps to resume
          // it.
          await _runImmediate();
        }
        return;

      case UpdateAvailability.updateAvailable:
        if (status.value.phase != AppUpdatePhase.none) return;
        if (!info.flexibleUpdateAllowed && !info.immediateUpdateAllowed) {
          return;
        }
        if (!await _isNewerThanInstalled(info.availableVersionCode)) return;
        if (_recentlyDeclined(info.availableVersionCode)) return;
        _pendingAsk = info;
        _askWhenSuitable();
        return;

      case UpdateAvailability.updateNotAvailable:
      case UpdateAvailability.unknown:
        _pendingAsk = null;
        if (status.value.phase == AppUpdatePhase.downloading) {
          _set(AppUpdateStatus.none);
        }
        return;
    }
  }

  /// Play already compares version codes; this also guards against Play
  /// offering the version that is installed (a stale Play cache).
  Future<bool> _isNewerThanInstalled(int? available) async {
    if (available == null || preview) return true;
    try {
      final installed = int.tryParse((await PackageInfo.fromPlatform()).buildNumber);
      return installed == null || available > installed;
    } catch (_) {
      return true; // can't tell: trust Play
    }
  }

  bool _recentlyDeclined(int? versionCode) {
    final at = _declined[versionCode ?? -1];
    return at != null && clock().difference(at) < _askAgainAfter;
  }

  // ---- Asking -------------------------------------------------------------

  void _onTopRouteChanged(Route<dynamic>? route) {
    _topRoute = route;
    if (_pendingAsk != null) _askWhenSuitable();
  }

  /// Not over the splash, another dialog or sheet, or the check-in screen
  /// (camera and location running); the question waits for the next page.
  bool get _canAskNow {
    if (!isSignedIn()) return false;
    final route = _topRoute;
    if (route == null) return _navigatorKey?.currentContext != null;
    if (route is! PageRoute) return false;
    final name = route.settings.name;
    return name != AppRoutes.splash &&
        name != AppRoutes.login &&
        name != AppRoutes.markAttendance;
  }

  void _askWhenSuitable() {
    // After the current navigation finishes and the page has settled.
    Future<void>.delayed(const Duration(milliseconds: 700), () {
      final info = _pendingAsk;
      if (info == null || _asking || !_canAskNow) return;
      final context = _navigatorKey?.currentContext;
      if (context == null || !context.mounted) return;
      _pendingAsk = null;
      unawaited(_ask(context, info));
    });
  }

  Future<void> _ask(BuildContext context, AppUpdateInfo info) async {
    _asking = true;
    bool? accepted;
    try {
      accepted = await AppUpdateDialog.show(context);
    } finally {
      _asking = false;
    }

    if (accepted != true) {
      _declined[info.availableVersionCode ?? -1] = clock();
      return;
    }
    await openStore();
  }

  /// Opens the app's Google Play page: the Play Store app on Android (the
  /// web page if it isn't installed), a new browser tab elsewhere.
  Future<void> openStore() async {
    final android = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    final links = [
      if (android) Uri.parse('market://details?id=$packageId'),
      Uri.parse(playStoreUrl),
    ];
    for (final link in links) {
      try {
        if (await openLink(link)) return;
      } catch (e) {
        debugPrint('AppUpdate: could not open $link: $e');
      }
    }
    ToastService.show(
      title: "Couldn't open Google Play",
      message: 'Open the Play Store and search for Cloud Hawk to update.',
      type: ToastType.error,
    );
  }

  // ---- Updating -----------------------------------------------------------

  Future<void> _runImmediate() async {
    try {
      // Full-screen Play flow; on success Play restarts the app itself.
      final result = await InAppUpdate.performImmediateUpdate();
      if (result == AppUpdateResult.inAppUpdateFailed) _failed(notify: true);
    } on PlatformException catch (e) {
      debugPrint('AppUpdate: immediate update failed (${e.code}) ${e.message}');
      _failed(notify: true);
    } catch (e) {
      debugPrint('AppUpdate: immediate update failed: $e');
      _failed(notify: true);
    }
  }

  /// What Play would answer when an update is published (preview only).
  static final AppUpdateInfo _previewInfo = AppUpdateInfo(
    updateAvailability: UpdateAvailability.updateAvailable,
    immediateUpdateAllowed: false,
    immediateAllowedPreconditions: null,
    flexibleUpdateAllowed: true,
    flexibleAllowedPreconditions: null,
    availableVersionCode: 999999,
    installStatus: InstallStatus.unknown,
    packageName: 'preview',
    clientVersionStalenessDays: null,
    updatePriority: 0,
  );

  /// Installs a downloaded flexible update; Android restarts the app.
  Future<void> installAndRestart() async {
    try {
      await InAppUpdate.completeFlexibleUpdate();
    } catch (e) {
      debugPrint('AppUpdate: install failed: $e');
      _failed(notify: true);
    }
  }

  /// Hides the banner; the download continues, and the restart is offered
  /// again when the app next comes to the foreground.
  void hideBanner() => status.value = status.value.copyWith(hidden: true);

  bool _isDownloading(InstallStatus s) =>
      s == InstallStatus.pending || s == InstallStatus.downloading;

  void _listen() {
    _stageSub ??= InAppUpdate.installUpdateListener.listen(
      _onStage,
      onError: (Object e) => debugPrint('AppUpdate: status stream: $e'),
    );
    _bytesSub ??= _progressChannel.receiveBroadcastStream().listen(
      _onBytes,
      // Not on this build (or in tests): the bar just runs without a
      // percentage.
      onError: (Object _) {},
    );
  }

  void _onStage(InstallStatus stage) {
    switch (stage) {
      case InstallStatus.pending:
      case InstallStatus.downloading:
        if (status.value.phase != AppUpdatePhase.downloading) {
          _set(const AppUpdateStatus.downloading());
        }
      case InstallStatus.downloaded:
        _set(AppUpdateStatus.readyToInstall);
      case InstallStatus.failed:
        _failed();
      case InstallStatus.canceled:
      case InstallStatus.installed:
        _set(AppUpdateStatus.none);
      case InstallStatus.installing:
      case InstallStatus.unknown:
        break;
    }
  }

  void _onBytes(dynamic event) {
    if (event is! Map) return;
    final done = (event['downloaded'] as num?)?.toDouble() ?? 0;
    final total = (event['total'] as num?)?.toDouble() ?? 0;
    if (status.value.phase != AppUpdatePhase.downloading || total <= 0) return;
    status.value = AppUpdateStatus.downloading((done / total).clamp(0.0, 1.0))
        .copyWith(hidden: status.value.hidden);
  }

  /// [notify]: tell the person even if no download had started yet (the
  /// update they asked for couldn't begin).
  void _failed({bool notify = false}) {
    final wasUpdating = status.value.phase != AppUpdatePhase.none;
    _set(AppUpdateStatus.none);
    if (!wasUpdating && !notify) return;
    // Play reports one failure twice (status stream and result): one toast.
    final now = clock();
    final last = _lastFailureToast;
    if (last != null && now.difference(last) < const Duration(seconds: 3)) {
      return;
    }
    _lastFailureToast = now;
    ToastService.show(
      title: 'Update failed',
      message: "The update couldn't be downloaded. We'll try again later.",
      type: ToastType.error,
    );
  }

  void _set(AppUpdateStatus next) {
    status.value = next;
    if (next.phase == AppUpdatePhase.none) {
      _bytesSub?.cancel();
      _bytesSub = null;
    }
  }
}

/// Tracks the top route so the update question waits for a normal page.
class _TopRouteObserver extends NavigatorObserver {
  final AppUpdateService _service;
  _TopRouteObserver(this._service);

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _service._onTopRouteChanged(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _service._onTopRouteChanged(previousRoute);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route == _service._topRoute) _service._onTopRouteChanged(previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute == _service._topRoute) _service._onTopRouteChanged(newRoute);
  }
}
