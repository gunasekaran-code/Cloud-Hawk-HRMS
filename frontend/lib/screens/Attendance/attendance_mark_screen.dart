import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import '../../models/attendance_mark_model.dart';
import '../../routes/app_routes.dart';
import '../../services/api_client.dart';
import '../../services/attendance_mark_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/glass_toast.dart';
import '../../utils/formatters.dart';
import '../../utils/responsive.dart';
import '../../widgets/accent_card.dart';
import '../../widgets/app_loader.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/kpi_card.dart';
import '../../widgets/responsive_stat_grid.dart';
import '../../widgets/section_card.dart';
import 'selfie_capture_screen.dart';
import '../../widgets/app_dialog.dart';

/// Check in and out with a fresh selfie and a GPS fix inside the office
/// geofence, plan the day's work and summarise each session.
class MarkAttendanceScreen extends StatefulWidget {
  /// Defaults to [AttendanceMarkService.instance].
  final AttendanceMarkService? service;

  const MarkAttendanceScreen({super.key, this.service});

  @override
  State<MarkAttendanceScreen> createState() => _MarkAttendanceScreenState();
}

class _MarkAttendanceScreenState extends State<MarkAttendanceScreen> {
  static const double _gap = 14;
  static const int _summaryLimit = 2000;

  final MapController _mapController = MapController();
  final TextEditingController _summary = TextEditingController();
  final TextEditingController _newTask = TextEditingController();
  final FocusNode _summaryFocus = FocusNode();

  // Where each check-in step lives, so tapping a step can scroll to it.
  final GlobalKey _selfieKey = GlobalKey();
  final GlobalKey _locationKey = GlobalKey();
  final GlobalKey _planKey = GlobalKey();
  final FocusNode _newTaskFocus = FocusNode();
  final GlobalKey _summaryKey = GlobalKey();

  AttendanceDay? _day;
  Object? _error;
  DateTime _now = DateTime.now();

  /// Keeps the open session's time counting up while the page is open.
  Timer? _ticker;

  Uint8List? _selfie;
  DateTime? _selfieAt;

  /// How [_selfie] compared with the face enrolled on the Profile page.
  FaceCheck? _face;
  Position? _position;
  _LocationIssue? _locationIssue;
  bool _locating = false;
  bool _punching = false;
  bool _verifyingSelfie = false;

  AttendanceMarkService get _service =>
      widget.service ?? AttendanceMarkService.instance;

  @override
  void initState() {
    super.initState();
    _load();
    _summary.addListener(_onSummaryChanged);
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _summary.dispose();
    _summaryFocus.dispose();
    _newTaskFocus.dispose();
    _newTask.dispose();
    _mapController.dispose();
    super.dispose();
  }

  void _onSummaryChanged() => setState(() {});

  Future<void> _load() async {
    try {
      final day = await _service.load();
      if (!mounted) return;
      setState(() {
        _day = day;
        _error = null;
        _now = DateTime.now();
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  // ---------------------------------------------------------------------------
  // PROOF: SELFIE + LOCATION
  // ---------------------------------------------------------------------------

  Future<void> _takeSelfie() async {
    final Uint8List? bytes;
    try {
      bytes = await Navigator.of(context).push<Uint8List>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => SelfieCaptureScreen(locationVerified: _locationOk),
        ),
      );
    } catch (_) {
      ToastService.show(
        title: "Couldn't open camera",
        message: 'Allow camera access for Cloud Hawk and try again.',
        type: ToastType.error,
      );
      return;
    }
    if (bytes == null || !mounted) return;

    // Show the new selfie straight away, with the face check running over it.
    setState(() {
      _selfie = bytes;
      _selfieAt = DateTime.now();
      _face = null;
      _verifyingSelfie = true;
    });
    try {
      final face = await _service.verifyFace(bytes);
      if (!mounted) return;
      setState(() => _face = face);
      _announceFace(face);
    } catch (e) {
      // Couldn't even load the enrolled face (no connection): take it again.
      if (!mounted) return;
      setState(() {
        _selfie = null;
        _selfieAt = null;
      });
      ToastService.show(
        title: "Couldn't verify face",
        message: e is ApiException
            ? e.message
            : 'Check your connection and retake the selfie.',
        type: ToastType.error,
      );
    } finally {
      if (mounted) setState(() => _verifyingSelfie = false);
    }
  }

  void _announceFace(FaceCheck face) {
    final (title, message, type) = switch (face.result) {
      FaceCheckResult.verified => (
          'Face verified',
          'Your selfie matches your enrolled face.',
          ToastType.success,
        ),
      FaceCheckResult.mismatch => (
          'Face mismatch',
          "This selfie doesn't match your enrolled face. Please retake it.",
          ToastType.error,
        ),
      FaceCheckResult.noFace => (
          'No face found',
          'Face the camera in good light and retake the selfie.',
          ToastType.error,
        ),
      FaceCheckResult.notEnrolled => (
          'Face not enrolled',
          'Enroll your face on the Profile page to verify it at check-in.',
          ToastType.warning,
        ),
      FaceCheckResult.unavailable => (
          "Couldn't verify face",
          face.message ?? 'Your selfie will be sent without face verification.',
          ToastType.warning,
        ),
    };
    ToastService.show(title: title, message: message, type: type);
  }

  Future<void> _captureLocation() async {
    setState(() {
      _locating = true;
      _locationIssue = null;
    });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw const _LocationIssue(
          'Location services are off. Turn them on to capture your location.',
          openSettings: Geolocator.openLocationSettings,
        );
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied) {
        throw const _LocationIssue(
          'Location permission was denied. It is needed to verify you are at the office.',
        );
      }
      if (permission == LocationPermission.deniedForever) {
        throw const _LocationIssue(
          'Location access is blocked. Allow it for Cloud Hawk in Settings.',
          openSettings: Geolocator.openAppSettings,
        );
      }

      await _ensurePreciseLocation();
      final position = await _freshPosition();
      if (!mounted) return;
      setState(() => _position = position);
      _fitMap(position);
    } on _LocationIssue catch (issue) {
      if (mounted) setState(() => _locationIssue = issue);
    } on TimeoutException {
      if (mounted) {
        setState(() => _locationIssue = const _LocationIssue(
              "Couldn't get a GPS fix in time. Move near a window and try again.",
            ));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _locationIssue = const _LocationIssue(
              "Couldn't read your location. Please try again.",
            ));
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  /// Stop listening early once a reading is at least this accurate.
  static const double _goodAccuracyMeters = 25;
  static const Duration _fixTimeout = Duration(seconds: 20);

  /// Android 12+ and iOS 14+ let people grant only an approximate location
  /// (off by 1–3 km), which can never pass a 100 m geofence. Ask for precise
  /// access, and explain how to turn it on if they still decline.
  Future<void> _ensurePreciseLocation() async {
    final platform = defaultTargetPlatform;
    if (kIsWeb ||
        (platform != TargetPlatform.android && platform != TargetPlatform.iOS)) {
      return;
    }
    if (await Geolocator.getLocationAccuracy() ==
        LocationAccuracyStatus.precise) {
      return;
    }
    if (platform == TargetPlatform.iOS) {
      // Key defined under NSLocationTemporaryUsageDescriptionDictionary.
      await Geolocator.requestTemporaryFullAccuracy(
          purposeKey: 'MarkAttendance');
    } else {
      // Asking again offers the "Use precise location" upgrade on Android.
      await Geolocator.requestPermission();
    }
    if (await Geolocator.getLocationAccuracy() !=
        LocationAccuracyStatus.precise) {
      throw const _LocationIssue(
        'Only your approximate location is shared, so it can be off by '
        'kilometres. Turn on "Precise location" for Cloud Hawk in Settings.',
        openSettings: Geolocator.openAppSettings,
      );
    }
  }

  /// A live reading from the device's GPS — never a cached or last-known
  /// one. Listens for up to [_fixTimeout] and keeps the most accurate fix,
  /// stopping as soon as one is within [_goodAccuracyMeters].
  Future<Position> _freshPosition() async {
    Position? best;
    var mocked = false;
    final settled = Completer<void>();
    final sub = Geolocator.getPositionStream(
      locationSettings: _liveLocationSettings(),
    ).listen(
      (p) {
        if (p.isMocked) mocked = true;
        if (best == null || p.accuracy < best!.accuracy) best = p;
        if ((mocked || p.accuracy <= _goodAccuracyMeters) &&
            !settled.isCompleted) {
          settled.complete();
        }
      },
      onError: (Object e) {
        if (!settled.isCompleted) settled.completeError(e);
      },
    );
    try {
      await settled.future.timeout(_fixTimeout, onTimeout: () {});
    } finally {
      await sub.cancel();
    }

    if (mocked) {
      throw const _LocationIssue(
        'A mock-location app is active. Turn it off to mark attendance.',
      );
    }
    final position = best;
    if (position == null) throw TimeoutException('No GPS fix');
    return position;
  }

  LocationSettings _liveLocationSettings() {
    if (kIsWeb) {
      // maximumAge 0: the browser must not hand back a cached position.
      return WebSettings(
        accuracy: LocationAccuracy.best,
        maximumAge: Duration.zero,
      );
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return AndroidSettings(
          accuracy: LocationAccuracy.best,
          intervalDuration: const Duration(seconds: 1),
        );
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
        return AppleSettings(
          accuracy: LocationAccuracy.best,
          pauseLocationUpdatesAutomatically: false,
          allowBackgroundLocationUpdates: false,
        );
      default:
        return const LocationSettings(accuracy: LocationAccuracy.best);
    }
  }

  /// Frames the nearest office circle and the employee's position together.
  void _fitMap(Position position) {
    final office = _office;
    final here = LatLng(position.latitude, position.longitude);
    if (office == null) {
      _mapController.move(here, 17);
      return;
    }
    _mapController.fitCamera(CameraFit.coordinates(
      coordinates: [LatLng(office.latitude, office.longitude), here],
      padding: const EdgeInsets.all(48),
      maxZoom: 17,
    ));
  }

  /// The branch nearest the captured location, else the main one.
  OfficeGeofence? get _office {
    final position = _position;
    final day = _day;
    if (day == null) return null;
    if (position == null) return day.office;
    return day.nearestOffice(position.latitude, position.longitude)?.$1;
  }

  double? get _distanceToOffice {
    final position = _position;
    final office = _office;
    if (position == null || office == null) return null;
    return office.distanceTo(position.latitude, position.longitude);
  }

  bool get _insideGeofence {
    final distance = _distanceToOffice;
    return distance != null && distance <= _office!.radiusMeters;
  }

  /// The location step is done: captured, and inside a branch whenever the
  /// geofence applies today.
  /// A selfie the face check didn't reject.
  bool get _selfieOk =>
      _selfie != null && !_verifyingSelfie && (_face?.allowsSubmit ?? false);

  bool get _locationOk =>
      _position != null && (!_day!.geofenceApplies || _insideGeofence);

  // ---------------------------------------------------------------------------
  // CHECK IN / OUT
  // ---------------------------------------------------------------------------

  Future<void> _punch() async {
    final day = _day!;
    final checkIn = !day.isCheckedIn;

    // A late first check-in needs a reason; ask before sending.
    LateReason? lateReason;
    if (checkIn && day.isLateAt(DateTime.now())) {
      lateReason = await _askLateReason(day);
      if (lateReason == null || !mounted) return;
    }
    await _send(checkIn: checkIn, lateReason: lateReason);
  }

  Future<void> _send({required bool checkIn, LateReason? lateReason}) async {
    final proof = AttendanceProof(
      selfie: _selfie!,
      latitude: _position!.latitude,
      longitude: _position!.longitude,
      accuracy: _position!.accuracy,
      faceVerified: _face?.isVerified ?? false,
    );

    setState(() => _punching = true);
    try {
      final updated = checkIn
          ? await _service.checkIn(proof, lateReason: lateReason)
          : await _service.checkOut(proof, summary: _summary.text.trim());
      if (!mounted) return;
      final session = updated.sessions.isEmpty ? null : updated.sessions.last;
      final at = checkIn ? session?.checkIn : session?.checkOut;
      // Every punch needs its own selfie and fix.
      setState(() {
        _day = updated;
        _now = DateTime.now();
        _selfie = null;
        _selfieAt = null;
        _face = null;
        _position = null;
        if (!checkIn) _summary.clear();
      });
      ToastService.show(
        title: checkIn ? 'Checked in' : 'Checked out',
        message: [
          if (at != null) 'Recorded at ${formatTime(at)}.',
          if (lateReason != null) 'Marked late.',
          if (!checkIn) 'You can check in again tomorrow.',
        ].join(' '),
        type: ToastType.success,
      );
    } on ApiException catch (e) {
      // The late cut-off may have passed while the page was open.
      if (checkIn && lateReason == null && e.errors.containsKey('late_reason')) {
        if (mounted) setState(() => _punching = false);
        final reason = await _askLateReason(_day!);
        if (reason != null && mounted) {
          await _send(checkIn: true, lateReason: reason);
        }
        return;
      }
      ToastService.show(
        title: checkIn ? "Couldn't check in" : "Couldn't check out",
        message: e.message,
        type: ToastType.error,
      );
      // Already checked in/out elsewhere (409): show the real state.
      if (e.statusCode == 409) _load();
    } catch (_) {
      ToastService.show(
        title: checkIn ? "Couldn't check in" : "Couldn't check out",
        message: 'Please try again.',
        type: ToastType.error,
      );
    } finally {
      if (mounted) setState(() => _punching = false);
    }
  }

  Future<LateReason?> _askLateReason(AttendanceDay day) {
    final lateAfter = day.lateAfter;
    return AppDialog.show<LateReason>(
      context: context,
      title: 'You are checking in late',
      icon: Icons.alarm_rounded,
      iconColor: AppColors.gold600,
      message: lateAfter == null
          ? 'Select a reason for being late.'
          : 'On-time check-in closed at ${formatTime(lateAfter)}. '
              'Select a reason for being late.',
      builder: (_) => _LateReasonDialog(reasons: day.lateReasons),
    );
  }

  // ---------------------------------------------------------------------------
  // WORK PLAN
  // ---------------------------------------------------------------------------

  /// Shows the change straight away and saves in the background, then
  /// takes the plan as the server saved it — or puts the old one back if the
  /// save fails.
  Future<void> _savePlan(
    List<PlanTask> optimistic,
    Future<List<PlanTask>> Function() save,
  ) async {
    final previous = _day!.plan;
    setState(() => _day = _day!.copyWith(plan: optimistic));
    try {
      final saved = await save();
      if (mounted) setState(() => _day = _day!.copyWith(plan: saved));
    } catch (e) {
      if (mounted) setState(() => _day = _day!.copyWith(plan: previous));
      ToastService.show(
        title: "Couldn't save your plan",
        message: e is ApiException ? e.message : 'Please try again.',
        type: ToastType.error,
      );
    }
  }

  void _addTask() {
    final title = _newTask.text.trim();
    if (title.isEmpty) return;
    _newTask.clear();
    _savePlan(
      [
        ..._day!.plan,
        PlanTask(
          id: 'new-${DateTime.now().microsecondsSinceEpoch}',
          title: title,
        ),
      ],
      () => _service.addPlanTask(title),
    );
  }

  void _toggleTask(PlanTask task) {
    _savePlan(
      [
        for (final t in _day!.plan)
          t.id == task.id ? t.copyWith(done: !t.done) : t,
      ],
      () => _service.setPlanTaskDone(task, !task.done),
    );
  }

  void _removeTask(PlanTask task) {
    _savePlan(
      _day!.plan.where((t) => t.id != task.id).toList(),
      () => _service.removePlanTask(task),
    );
  }

  // ---------------------------------------------------------------------------
  // BUILD
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final day = _day;

    return AppShell(
      currentRoute: AppRoutes.markAttendance,
      title: 'Mark Attendance',
      titleWidget: const AppLogo(),
      body: day != null
          ? RefreshIndicator(
              onRefresh: _load,
              child: _buildContent(context, day),
            )
          : _error != null
              ? _buildError()
              : const AppLoader(message: 'Loading attendance…'),
    );
  }

  Widget _buildError() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const EmptyState(
            icon: Icons.cloud_off_rounded,
            title: "Couldn't load attendance",
            message: 'Check your connection and try again.',
          ),
          OutlinedButton(
            onPressed: () {
              setState(() => _error = null);
              _load();
            },
            child: const Text('Try again'),
          ),
        ],
      ),
    );
  }

  /// Brings a step's card into view, then starts that step when it's still
  /// to do: opens the camera, captures GPS, or puts the cursor in the summary.
  Future<void> _goToStep(_Requirement step) async {
    final target = step.anchor.currentContext;
    if (target != null) {
      await Scrollable.ensureVisible(
        target,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
        alignment: 0.08,
      );
    }
    if (!mounted || step.met) return;
    step.onStart?.call();
  }

  Widget _buildContent(BuildContext context, AttendanceDay day) {
    final gutter = responsiveValue<double>(
      context,
      mobile: 12,
      tablet: 20,
      desktop: 24,
    );

    final selfie = _SelfieCard(
      key: _selfieKey,
      selfie: _selfie,
      takenAt: _selfieAt,
      face: _face,
      isVerifying: _verifyingSelfie,
      onCapture: _punching || _verifyingSelfie ? null : _takeSelfie,
      onOpenProfile: () => Navigator.of(context).pushNamed(AppRoutes.profile),
    );
    final location = _LocationCard(
      key: _locationKey,
      office: _office,
      enforced: day.geofenceApplies,
      isWfhToday: day.isWfhToday,
      mapController: _mapController,
      position: _position,
      distance: _distanceToOffice,
      inside: _insideGeofence,
      issue: _locationIssue,
      locating: _locating,
      onCapture: _locating || _punching ? null : _captureLocation,
    );
    final plan = _WorkPlanCard(
      key: _planKey,
      plan: day.plan,
      controller: _newTask,
      focusNode: _newTaskFocus,
      onAdd: _addTask,
      onToggle: _toggleTask,
      onRemove: _removeTask,
    );
    final summary = day.isCheckedIn
        ? _WorkSummaryCard(
            key: _summaryKey,
            controller: _summary,
            focusNode: _summaryFocus,
            maxLength: _summaryLimit,
          )
        : null;
    final punch = _buildPunch(day);
    final sessions = _SessionsCard(sessions: day.sessions, now: _now);

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 28 + context.navBarClearance),
      children: [
        const _PageTitle(
          title: 'Mark Attendance',
          subtitle: 'GPS + live selfie verification',
        ),
        const SizedBox(height: _gap),
        _StatusBanner(day: day),
        const SizedBox(height: _gap),
        ResponsiveStatGrid(
          spacing: _gap,
          minTileWidth: 150,
          children: _buildKpis(day),
        ),
        const SizedBox(height: _gap),
        LayoutBuilder(builder: (context, constraints) {
          // Proof on the left, the day's work on the right once there's room.
          if (constraints.maxWidth < 900) {
            return _stack([
              selfie,
              location,
              plan,
              if (summary != null) summary,
              punch,
            ]);
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _stack([selfie, location])),
              const SizedBox(width: _gap),
              Expanded(
                child: _stack([plan, if (summary != null) summary, punch]),
              ),
            ],
          );
        }),
        const SizedBox(height: _gap + 4),
        sessions,
      ],
    );
  }

  /// Today at a glance: status, time worked, sessions and plan progress.
  List<Widget> _buildKpis(AttendanceDay day) {
    final open = day.openSession;
    return [
      KpiCard(
        compact: true,
        label: 'Status',
        value: open != null
            ? 'In since ${formatTime(open.checkIn)}'
            : day.sessions.isEmpty
                ? 'Not checked in'
                : 'Checked out',
        icon: open != null
            ? Icons.radio_button_checked_rounded
            : Icons.how_to_reg_outlined,
        accent: open != null ? AppColors.ink500 : AppColors.gold500,
      ),
      KpiCard(
        compact: true,
        label: 'Worked Today',
        value: formatClock(day.workedAt(_now)),
        icon: Icons.access_time_filled_rounded,
        accent: AppColors.ink600,
      ),
      KpiCard(
        compact: true,
        label: 'Sessions',
        value: '${day.sessions.length}',
        icon: Icons.format_list_numbered_rounded,
        accent: AppColors.gold600,
      ),
      KpiCard(
        compact: true,
        label: 'Plan Done',
        value: '${day.doneCount}/${day.plan.length}',
        icon: Icons.checklist_rounded,
        accent: AppColors.gold500,
      ),
    ];
  }

  Widget _stack(List<Widget> cards) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < cards.length; i++) ...[
            if (i > 0) const SizedBox(height: _gap),
            cards[i],
          ],
        ],
      );

  /// The steps still needed, then the check-in / check-out button.
  Widget _buildPunch(AttendanceDay day) {
    final checkIn = !day.isCheckedIn;
    if (checkIn && !day.canCheckIn) {
      return _NoticeBox(
        icon: day.holiday != null
            ? Icons.celebration_outlined
            : Icons.event_available_rounded,
        fontSize: 15,
        child: Text(day.holiday != null
            ? "Today is a holiday (${day.holiday}). Attendance isn't needed."
            : "You've checked out for today. You can check in again tomorrow."),
      );
    }
    final distance = _distanceToOffice;
    final summaryLength = _summary.text.trim().length;

    final requirements = [
      _Requirement(
        label: 'Selfie',
        icon: Icons.photo_camera_outlined,
        met: _selfieOk,
        hint: _verifyingSelfie
            ? 'Verifying your face…'
            : _selfie == null
                ? 'Tap to open the camera'
                : switch (_face?.result) {
                    FaceCheckResult.verified =>
                      'Face verified · ${formatTime(_selfieAt!)}',
                    FaceCheckResult.mismatch => 'Face mismatch — retake',
                    FaceCheckResult.noFace => 'No face found — retake',
                    FaceCheckResult.notEnrolled =>
                      'Taken at ${formatTime(_selfieAt!)} · face not enrolled',
                    _ => 'Taken at ${formatTime(_selfieAt!)} · not verified',
                  },
        anchor: _selfieKey,
        onStart: _punching || _verifyingSelfie ? null : _takeSelfie,
      ),
      _Requirement(
        label: 'Location',
        icon: Icons.location_on_outlined,
        met: _locationOk,
        hint: _locating
            ? 'Getting your location…'
            : _position == null
                ? 'Tap to capture GPS'
                : !day.geofenceApplies
                    ? 'Captured'
                    : _insideGeofence
                        ? 'Inside · ${formatDistance(distance!)} from office'
                        : '${formatDistance(distance!)} away — move closer',
        anchor: _locationKey,
        onStart: _locating || _punching ? null : _captureLocation,
      ),
      // Required for check-out too, so it can't be emptied after check-in.
      _Requirement(
        label: 'Work plan',
        icon: Icons.format_list_bulleted_rounded,
        met: day.plan.isNotEmpty,
        hint: day.plan.isNotEmpty
            ? '${day.plan.length} task(s) planned'
            : 'Add at least one task',
        anchor: _planKey,
        onStart: _newTaskFocus.requestFocus,
      ),
      if (!checkIn)
        _Requirement(
          label: 'Work summary',
          icon: Icons.edit_note_rounded,
          met: summaryLength > 0,
          hint: summaryLength > 0 ? '$summaryLength characters written' : 'Tap to describe your work',
          anchor: _summaryKey,
          onStart: _summaryFocus.requestFocus,
        ),
    ];
    final ready = requirements.every((r) => r.met);
    final color = checkIn ? AppColors.ink600 : AppColors.gold600;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ReadinessSteps(
          steps: requirements,
          checkIn: checkIn,
          onTap: _goToStep,
        ),
        const SizedBox(height: _gap),
        SizedBox(
          height: 54,
          child: ElevatedButton.icon(
            onPressed: ready && !_punching && !_verifyingSelfie ? _punch : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: color,
              foregroundColor: Colors.white,
              disabledBackgroundColor: color.withValues(alpha: 0.45),
              disabledForegroundColor: Colors.white.withValues(alpha: 0.9),
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 22),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            icon: _punching
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: Colors.white,
                    ),
                  )
                : Icon(
                    checkIn ? Icons.login_rounded : Icons.logout_rounded,
                    size: 22,
                  ),
            label: Text(
              checkIn ? 'Check In' : 'Check Out',
              style: TextStyle(
                fontFamily: AppTypography.heading,
                fontSize: context.typography.headingSize(18),
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Why a location couldn't be captured, with a way into Settings when that's
/// where the fix is.
class _LocationIssue {
  final String message;
  final Future<bool> Function()? openSettings;
  const _LocationIssue(this.message, {this.openSettings});
}

/// One thing needed before the punch button unlocks.
class _Requirement {
  final String label;
  final IconData icon;
  final bool met;

  /// Status line under the label: what's done, or what tapping will do.
  final String hint;

  /// The card this step lives on.
  final GlobalKey anchor;

  /// Starts the step when it's still to do; null while it can't start.
  final VoidCallback? onStart;

  const _Requirement({
    required this.label,
    required this.icon,
    required this.met,
    required this.hint,
    required this.anchor,
    this.onStart,
  });
}

// ---------------------------------------------------------------------------
// SHARED PIECES
// ---------------------------------------------------------------------------

enum _Tone { blue, orange }

/// A tinted message box: the status banner, geofence notes, pending tasks.
class _NoticeBox extends StatelessWidget {
  final IconData icon;
  final _Tone tone;
  final Widget child;
  final double fontSize;

  const _NoticeBox({
    required this.icon,
    required this.child,
    this.tone = _Tone.blue,
    this.fontSize = 14,
  });

  @override
  Widget build(BuildContext context) {
    final dark = context.isDarkMode;
    final (bg, border, fg) = switch (tone) {
      _Tone.blue => dark
          ? (AppColors.ink800, AppColors.ink700, AppColors.ink100)
          : (AppColors.ink50, AppColors.ink200, AppColors.ink700),
      _Tone.orange => dark
          ? (AppColors.gold950, AppColors.gold800, AppColors.gold200)
          : (AppColors.gold50, AppColors.gold200, AppColors.gold800),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: fontSize + 4, color: fg),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: DefaultTextStyle.merge(
              style: TextStyle(fontSize: fontSize, height: 1.4, color: fg),
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}

/// Outlined blue button used for the camera, GPS and add-task actions.
ButtonStyle _outlineStyle(BuildContext context) {
  final color = context.isDarkMode ? AppColors.ink200 : AppColors.ink600;
  return OutlinedButton.styleFrom(
    foregroundColor: color,
    side: BorderSide(color: color.withValues(alpha: 0.6), width: 1.2),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    textStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
  );
}

class _PageTitle extends StatelessWidget {
  final String title;
  final String subtitle;
  const _PageTitle({required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontFamily: AppTypography.heading,
            fontSize: context.typography.headingSize(24),
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
            color: context.textStrong,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          subtitle,
          style: TextStyle(fontSize: 14, color: context.textSubtle),
        ),
      ],
    );
  }
}

/// Where the day stands: checked in, checked out, or not started.
class _StatusBanner extends StatelessWidget {
  final AttendanceDay day;
  const _StatusBanner({required this.day});

  @override
  Widget build(BuildContext context) {
    final open = day.openSession;
    if (open != null) {
      return _NoticeBox(
        icon: Icons.radio_button_checked_rounded,
        fontSize: 15,
        child: Text(
          'You are currently checked in since ${formatTime(open.checkIn)}. '
          'Check out when you finish this session.',
        ),
      );
    }
    if (day.sessions.isNotEmpty) {
      return _NoticeBox(
        icon: Icons.check_circle_outline_rounded,
        fontSize: 15,
        child: Text(
          'You checked out at '
          '${formatTime(day.sessions.last.checkOut!)}. '
          'You can check in again tomorrow.',
        ),
      );
    }
    if (day.holiday != null) {
      return _NoticeBox(
        icon: Icons.celebration_outlined,
        fontSize: 15,
        child: Text("Today is a holiday (${day.holiday}). Enjoy your day off!"),
      );
    }
    return const _NoticeBox(
      icon: Icons.schedule_rounded,
      tone: _Tone.orange,
      fontSize: 15,
      child: Text(
        "You haven't checked in yet today. Take a selfie, capture your "
        'location and plan your work to check in.',
      ),
    );
  }
}

/// The check-in steps as a tappable stepper: a progress bar, then numbered
/// dots joined by lines that fill in as steps are done. Side by side on
/// tablets and web, a vertical list on phones.
class _ReadinessSteps extends StatelessWidget {
  final List<_Requirement> steps;
  final bool checkIn;
  final ValueChanged<_Requirement> onTap;

  const _ReadinessSteps({
    required this.steps,
    required this.checkIn,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final dark = context.isDarkMode;
    final done = steps.where((s) => s.met).length;
    final allDone = done == steps.length;
    // The first step still to do is highlighted as "up next".
    final current = steps.indexWhere((s) => !s.met);
    final accent = dark ? AppColors.ink200 : AppColors.ink600;

    return AccentCard(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: Icon(
                  allDone ? Icons.verified_rounded : Icons.checklist_rounded,
                  key: ValueKey(allDone),
                  size: 20,
                  color: allDone ? AppColors.emerald : AppColors.ink500,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  allDone
                      ? 'All set — you can ${checkIn ? 'check in' : 'check out'}'
                      : 'Before you ${checkIn ? 'check in' : 'check out'}',
                  style: TextStyle(
                    fontFamily: AppTypography.heading,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                    color: context.textStrong,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: allDone
                      ? AppColors.emerald.withValues(alpha: dark ? 0.2 : 0.12)
                      : AppColors.ink500.withValues(alpha: dark ? 0.22 : 0.1),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '$done / ${steps.length}',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: allDone ? AppColors.emerald : accent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: done / steps.length),
              duration: const Duration(milliseconds: 450),
              curve: Curves.easeOutCubic,
              builder: (context, value, _) => LinearProgressIndicator(
                value: value,
                minHeight: 6,
                color: allDone ? AppColors.emerald : AppColors.ink500,
                backgroundColor: context.subtleFill,
              ),
            ),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(builder: (context, constraints) {
            if (constraints.maxWidth >= 480) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < steps.length; i++)
                    Expanded(child: _buildColumnStep(context, i, current)),
                ],
              );
            }
            return Column(
              children: [
                for (var i = 0; i < steps.length; i++) _buildRowStep(context, i, current),
              ],
            );
          }),
        ],
      ),
    );
  }

  Color _lineColor(BuildContext context, bool filled) =>
      filled ? AppColors.ink500 : context.mutedFill;

  /// Tablet / web: dot on a line, label and hint centred under it.
  Widget _buildColumnStep(BuildContext context, int i, int current) {
    final step = steps[i];
    return InkWell(
      onTap: () => onTap(step),
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: i == 0
                      ? const SizedBox.shrink()
                      : _Line(color: _lineColor(context, steps[i - 1].met)),
                ),
                _StepDot(index: i, step: step, current: i == current),
                Expanded(
                  child: i == steps.length - 1
                      ? const SizedBox.shrink()
                      : _Line(color: _lineColor(context, step.met)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: _StepText(step: step, current: i == current, center: true),
            ),
          ],
        ),
      ),
    );
  }

  /// Phones: dot and a vertical line on the left, text on the right.
  Widget _buildRowStep(BuildContext context, int i, int current) {
    final step = steps[i];
    final last = i == steps.length - 1;

    return InkWell(
      onTap: () => onTap(step),
      borderRadius: BorderRadius.circular(14),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Column(
                children: [
                  const SizedBox(height: 6),
                  _StepDot(index: i, step: step, current: i == current),
                  Expanded(
                    child: last
                        ? const SizedBox.shrink()
                        : Container(
                            width: 3,
                            margin: const EdgeInsets.symmetric(vertical: 4),
                            decoration: BoxDecoration(
                              color: _lineColor(context, step.met),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(top: 8, bottom: last ? 8 : 18),
                child: _StepText(step: step, current: i == current),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 14, right: 4),
              child: Icon(
                step.met ? Icons.check_rounded : Icons.chevron_right_rounded,
                size: 20,
                color: step.met ? AppColors.emerald : context.textSubtle,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  final Color color;
  const _Line({required this.color});

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      height: 3,
      margin: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
    );
  }
}

class _StepText extends StatelessWidget {
  final _Requirement step;
  final bool current;
  final bool center;

  const _StepText({required this.step, required this.current, this.center = false});

  @override
  Widget build(BuildContext context) {
    final dark = context.isDarkMode;
    final hintColor = step.met
        ? AppColors.emerald
        : current
            ? (dark ? AppColors.gold300 : AppColors.gold700)
            : context.textSubtle;

    return Column(
      crossAxisAlignment: center ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: [
        Text(
          step.label,
          textAlign: center ? TextAlign.center : TextAlign.start,
          style: TextStyle(
            fontFamily: AppTypography.heading,
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: step.met || current ? context.textStrong : context.textBody,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          step.hint,
          textAlign: center ? TextAlign.center : TextAlign.start,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12.5, height: 1.3, fontWeight: FontWeight.w500, color: hintColor),
        ),
      ],
    );
  }
}

/// A step's dot: blue with a tick when done, a softly pulsing gold ring when
/// it's up next, grey with the step's icon otherwise.
class _StepDot extends StatefulWidget {
  final int index;
  final _Requirement step;
  final bool current;

  const _StepDot({required this.index, required this.step, required this.current});

  @override
  State<_StepDot> createState() => _StepDotState();
}

class _StepDotState extends State<_StepDot> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void initState() {
    super.initState();
    _syncPulse();
  }

  @override
  void didUpdateWidget(covariant _StepDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncPulse();
  }

  void _syncPulse() {
    if (widget.current && !widget.step.met) {
      if (!_pulse.isAnimating) _pulse.repeat(reverse: true);
    } else {
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = context.isDarkMode;
    final met = widget.step.met;
    final current = widget.current;

    final Color fill;
    final Color border;
    final Color iconColor;
    if (met) {
      fill = AppColors.ink500;
      border = AppColors.ink500;
      iconColor = Colors.white;
    } else if (current) {
      fill = dark ? AppColors.gold500.withValues(alpha: 0.2) : AppColors.gold50;
      border = AppColors.gold500;
      iconColor = dark ? AppColors.gold300 : AppColors.gold700;
    } else {
      fill = context.subtleFill;
      border = context.mutedFill;
      iconColor = context.textSubtle;
    }

    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, child) => Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [
            if (met)
              BoxShadow(
                color: AppColors.ink500.withValues(alpha: 0.3),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            if (current && !met)
              BoxShadow(
                color: AppColors.gold500.withValues(alpha: 0.18 + 0.22 * _pulse.value),
                blurRadius: 4 + 10 * _pulse.value,
                spreadRadius: 1 + 3 * _pulse.value,
              ),
          ],
        ),
        child: child,
      ),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: fill,
          shape: BoxShape.circle,
          border: Border.all(color: border, width: 2),
        ),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          transitionBuilder: (child, animation) => ScaleTransition(scale: animation, child: child),
          child: met
              ? const Icon(Icons.check_rounded, key: ValueKey('done'), size: 22, color: Colors.white)
              : Icon(widget.step.icon, key: const ValueKey('todo'), size: 20, color: iconColor),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// SELFIE
// ---------------------------------------------------------------------------

class _SelfieCard extends StatelessWidget {
  final Uint8List? selfie;
  final DateTime? takenAt;

  /// How the selfie compared with the enrolled face; null while checking.
  final FaceCheck? face;
  final bool isVerifying;
  final VoidCallback? onCapture;
  final VoidCallback onOpenProfile;

  const _SelfieCard({
    super.key,
    required this.selfie,
    required this.takenAt,
    required this.face,
    this.isVerifying = false,
    required this.onCapture,
    required this.onOpenProfile,
  });

  @override
  Widget build(BuildContext context) {
    final photo = selfie;

    return SectionCard(
      title: 'Live Selfie Capture',
      icon: Icons.photo_camera_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: AspectRatio(
              aspectRatio: 4 / 3,
              child: ColoredBox(
                color: AppColors.ink950,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (photo == null && !isVerifying) 
                      _buildPlaceholder(),
                    
                    if (photo != null)
                      Image.memory(photo, fit: BoxFit.cover),
                    
                    if (takenAt != null && !isVerifying)
                      Positioned(
                        left: 10,
                        bottom: 10,
                        child: _buildTakenChip(takenAt!),
                      ),

                    if (face case final face? when photo != null && !isVerifying)
                      Positioned(
                        left: 10,
                        top: 10,
                        child: _FaceBadge(face: face),
                      ),

                    // The selfie shows through while it's checked.
                    if (isVerifying)
                      Container(
                        color: AppColors.ink950.withValues(alpha: 0.6),
                        child: const Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CircularProgressIndicator(
                                strokeWidth: 3, 
                                color: AppColors.gold500
                              ),
                              SizedBox(height: 16),
                              Text(
                                'Verifying face…',
                                style: TextStyle(
                                  color: Colors.white, 
                                  fontWeight: FontWeight.w600
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (face case final face? when photo != null && !isVerifying) ...[
            const SizedBox(height: 12),
            _FaceStatus(face: face, onOpenProfile: onOpenProfile),
          ],
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: onCapture,
            style: _outlineStyle(context),
            icon: Icon(
              photo == null
                  ? Icons.photo_camera_front_outlined
                  : Icons.refresh_rounded,
              size: 19,
            ),
            label: Text(isVerifying
                ? 'Verifying…'
                : (photo == null ? 'Start Camera' : 'Retake Selfie')),
          ),
        ],
      ),
    );
  }

  Widget _buildPlaceholder() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.ink500.withValues(alpha: 0.25),
              border: Border.all(color: AppColors.ink400.withValues(alpha: 0.6)),
            ),
            child: const Icon(
              Icons.face_retouching_natural_rounded,
              size: 30,
              color: AppColors.ink200,
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Tap “Start Camera” to take a selfie',
            style: TextStyle(fontSize: 13.5, color: AppColors.ink300),
          ),
        ],
      ),
    );
  }

  Widget _buildTakenChip(DateTime at) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.ink950.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.check_circle_rounded,
              size: 14, color: AppColors.gold400),
          const SizedBox(width: 5),
          Text(
            'Captured ${formatTime(at)}',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}

/// Colour, icon and words for a face check result.
extension on FaceCheck {
  Color get color => switch (result) {
        FaceCheckResult.verified => AppColors.kSuccess,
        FaceCheckResult.mismatch || FaceCheckResult.noFace => AppColors.kDanger,
        _ => AppColors.kWarning,
      };

  IconData get icon => switch (result) {
        FaceCheckResult.verified => Icons.verified_user_rounded,
        FaceCheckResult.mismatch => Icons.gpp_bad_rounded,
        FaceCheckResult.noFace => Icons.face_retouching_off_rounded,
        _ => Icons.shield_outlined,
      };

  String get label => switch (result) {
        FaceCheckResult.verified => 'Face verified',
        FaceCheckResult.mismatch => 'Face mismatch',
        FaceCheckResult.noFace => 'No face found',
        FaceCheckResult.notEnrolled => 'Face not enrolled',
        FaceCheckResult.unavailable => 'Not verified',
      };

  String get detail => switch (result) {
        FaceCheckResult.verified => 'Matches the face enrolled on your profile.',
        FaceCheckResult.mismatch =>
          "Doesn't match the face enrolled on your profile. Retake the selfie.",
        FaceCheckResult.noFace =>
          'Face the camera in good light and retake the selfie.',
        FaceCheckResult.notEnrolled =>
          'Enroll your face on your profile to verify it at check-in.',
        FaceCheckResult.unavailable => message ??
            'Face verification could not run. The selfie is sent unverified.',
      };
}

/// "Face verified" / "Face mismatch" chip on the selfie.
class _FaceBadge extends StatelessWidget {
  final FaceCheck face;

  const _FaceBadge({required this.face});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: face.color,
        borderRadius: BorderRadius.circular(99),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(face.icon, size: 15, color: Colors.white),
          const SizedBox(width: 5),
          Text(
            face.label,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}

/// The face check result under the selfie, with a way to the Profile page
/// when no face is enrolled.
class _FaceStatus extends StatelessWidget {
  final FaceCheck face;
  final VoidCallback onOpenProfile;

  const _FaceStatus({required this.face, required this.onOpenProfile});

  @override
  Widget build(BuildContext context) {
    final color = face.color;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: context.isDarkMode ? 0.16 : 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(face.icon, size: 20, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  face.label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  face.detail,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.35,
                    color: context.textBody,
                  ),
                ),
                if (face.result == FaceCheckResult.notEnrolled)
                  TextButton(
                    onPressed: onOpenProfile,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.only(top: 6),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('Enroll face on Profile'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// GPS LOCATION
// ---------------------------------------------------------------------------

class _LocationCard extends StatelessWidget {
  /// The branch nearest the captured location; null when the company has
  /// no office branches set up.
  final OfficeGeofence? office;

  /// Check-ins must be inside [office] today.
  final bool enforced;
  final bool isWfhToday;
  final MapController mapController;
  final Position? position;
  final double? distance;
  final bool inside;
  final _LocationIssue? issue;
  final bool locating;
  final VoidCallback? onCapture;

  const _LocationCard({
    super.key,
    required this.office,
    required this.enforced,
    required this.isWfhToday,
    required this.mapController,
    required this.position,
    required this.distance,
    required this.inside,
    required this.issue,
    required this.locating,
    required this.onCapture,
  });

  @override
  Widget build(BuildContext context) {
    final here = position;
    final office = this.office;
    final radius = office == null ? '' : formatDistance(office.radiusMeters);

    return SectionCard(
      title: 'GPS Location',
      icon: Icons.location_on_outlined,
      trailing: enforced ? const _OfficeOnlyBadge() : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            here == null
                ? 'No location captured. Tap “Capture Location” — your spot '
                    'is read automatically from GPS.'
                : office == null || distance == null
                    ? 'Location captured · accurate to '
                        '±${formatDistance(here.accuracy)}'
                    : '${formatDistance(distance!)} from ${office.name} '
                        '· accurate to ±${formatDistance(here.accuracy)}',
            style: TextStyle(fontSize: 14, height: 1.4, color: context.textBody),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              height: 230,
              child: _buildMap(context),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(Icons.shield_outlined,
                    size: 14, color: context.textSubtle),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  "The pin is set automatically from GPS and can't be moved "
                  '— this keeps attendance honest.',
                  style: TextStyle(fontSize: 12, color: context.textSubtle),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (!enforced)
            _NoticeBox(
              icon: isWfhToday
                  ? Icons.home_work_outlined
                  : Icons.person_pin_circle_outlined,
              child: Text(isWfhToday
                  ? "You're working from home today, so any location is "
                      'accepted. It is still recorded with your attendance.'
                  : 'Your location is recorded with your attendance.'),
            )
          else if (here == null)
            _NoticeBox(
              icon: Icons.person_pin_circle_outlined,
              child: Text(
                'Check-in/out is only allowed within $radius of the office. '
                'Capture your location to verify.',
              ),
            )
          else if (inside)
            const _NoticeBox(
              icon: Icons.verified_outlined,
              child: Text("You're inside the office geofence."),
            )
          else
            _NoticeBox(
              icon: Icons.wrong_location_outlined,
              tone: _Tone.orange,
              child: Text(
                "You're outside the office geofence. Move within $radius of "
                '${office!.name} and capture your location again.',
              ),
            ),
          if (issue != null) ...[
            const SizedBox(height: 10),
            _NoticeBox(
              icon: Icons.error_outline_rounded,
              tone: _Tone.orange,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(issue!.message),
                  if (issue!.openSettings != null)
                    TextButton(
                      onPressed: issue!.openSettings,
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.gold700,
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(0, 34),
                        textStyle: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      child: const Text('Open Settings'),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: onCapture,
              style: _outlineStyle(context),
              icon: locating
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.my_location_rounded, size: 19),
              label: Text(locating
                  ? 'Locating…'
                  : here == null
                      ? 'Capture Location'
                      : 'Recapture Location'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMap(BuildContext context) {
    final office = this.office;
    final here = position;
    final herePoint =
        here == null ? null : LatLng(here.latitude, here.longitude);
    final officePoint =
        office == null ? null : LatLng(office.latitude, office.longitude);
    // No branch and no fix yet: show the country until GPS comes in.
    final center = officePoint ?? herePoint ?? const LatLng(20.59, 78.96);

    return Stack(
      children: [
        FlutterMap(
          mapController: mapController,
          options: MapOptions(
            initialCenter: center,
            initialZoom: officePoint != null || herePoint != null ? 17 : 4,
            // No dragging, so the page still scrolls over the map; zoom with
            // a pinch, a double tap or the buttons.
            interactionOptions: const InteractionOptions(
              flags: InteractiveFlag.pinchZoom | InteractiveFlag.doubleTapZoom,
            ),
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.cloudhawk.hrms',
            ),
            CircleLayer(circles: [
              if (office != null)
                CircleMarker(
                  point: officePoint!,
                  radius: office.radiusMeters,
                  useRadiusInMeter: true,
                  color: AppColors.ink500.withValues(alpha: 0.12),
                  borderColor: AppColors.ink500,
                  borderStrokeWidth: 2.5,
                ),
              if (herePoint != null)
                CircleMarker(
                  point: herePoint,
                  radius: here!.accuracy,
                  useRadiusInMeter: true,
                  color: AppColors.gold400.withValues(alpha: 0.18),
                  borderColor: AppColors.gold400.withValues(alpha: 0.5),
                  borderStrokeWidth: 1,
                ),
            ]),
            MarkerLayer(markers: [
              if (officePoint != null)
                Marker(
                  point: officePoint,
                  width: 30,
                  height: 30,
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppColors.ink600,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                    child: const Icon(Icons.business_rounded,
                        size: 15, color: Colors.white),
                  ),
                ),
              if (herePoint != null)
                Marker(
                  point: herePoint,
                  width: 22,
                  height: 22,
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppColors.gold600,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 3),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.gold600.withValues(alpha: 0.45),
                          blurRadius: 10,
                        ),
                      ],
                    ),
                  ),
                ),
            ]),
          ],
        ),
        // OpenStreetMap's tile licence asks for this credit.
        Positioned(
          right: 0,
          bottom: 0,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            color: Colors.white.withValues(alpha: 0.8),
            child: const Text(
              '© OpenStreetMap',
              style: TextStyle(fontSize: 10, color: AppColors.slate700),
            ),
          ),
        ),
        Positioned(
          top: 10,
          left: 10,
          child: _ZoomButtons(controller: mapController),
        ),
      ],
    );
  }
}

class _OfficeOnlyBadge extends StatelessWidget {
  const _OfficeOnlyBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.ink600,
        borderRadius: BorderRadius.circular(8),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.person_pin_outlined, size: 14, color: Colors.white),
          SizedBox(width: 4),
          Text(
            'Office only',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}

class _ZoomButtons extends StatelessWidget {
  final MapController controller;
  const _ZoomButtons({required this.controller});

  void _zoom(double by) {
    final camera = controller.camera;
    controller.move(camera.center, camera.zoom + by);
  }

  @override
  Widget build(BuildContext context) {
    Widget button(IconData icon, String tooltip, double by) => Tooltip(
          message: tooltip,
          child: InkWell(
            onTap: () => _zoom(by),
            child: SizedBox(
              width: 34,
              height: 34,
              child: Icon(icon, size: 20, color: AppColors.slate800),
            ),
          ),
        );

    return Material(
      color: Colors.white,
      elevation: 2,
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          button(Icons.add_rounded, 'Zoom in', 1),
          const SizedBox(
            width: 34,
            child: Divider(height: 1, color: AppColors.slate200),
          ),
          button(Icons.remove_rounded, 'Zoom out', -1),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// WORK PLAN
// ---------------------------------------------------------------------------

class _WorkPlanCard extends StatelessWidget {
  final List<PlanTask> plan;
  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onAdd;
  final ValueChanged<PlanTask> onToggle;
  final ValueChanged<PlanTask> onRemove;

  const _WorkPlanCard({
    super.key,
    required this.plan,
    required this.controller,
    required this.focusNode,
    required this.onAdd,
    required this.onToggle,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final done = plan.where((t) => t.done).length;
    final progress = plan.isEmpty ? 0.0 : done / plan.length;

    return SectionCard(
      title: "Today's Work Plan",
      icon: Icons.format_list_bulleted_rounded,
      isRequired: true,
      trailing: Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(
          '$done/${plan.length} done · ${(progress * 100).round()}%',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: context.textStrong,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 7,
              color: AppColors.gold500,
              backgroundColor: context.subtleFill,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  focusNode: focusNode,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => onAdd(),
                  decoration: const InputDecoration(
                    hintText: 'What will you work on today? e.g. Finish payroll',
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                height: 50,
                child: OutlinedButton.icon(
                  onPressed: onAdd,
                  style: _outlineStyle(context),
                  icon: const Icon(Icons.add_rounded, size: 19),
                  label: const Text('Add'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (plan.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Add at least one task. A work plan is required to check in '
                'and check out.',
                style: TextStyle(fontSize: 13.5, color: context.textSubtle),
              ),
            )
          else ...[
            for (final task in plan) _buildTask(context, task),
            Padding(
              padding: const EdgeInsets.only(left: 12, top: 4),
              child: Row(
                children: [
                  Icon(Icons.copy_rounded, size: 13, color: context.textSubtle),
                  const SizedBox(width: 5),
                  Text(
                    'Long press a task to copy all',
                    style: TextStyle(fontSize: 12, color: context.textSubtle),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Copies every task as a numbered list, e.g. to paste in a chat.
  Future<void> _copyPlan() async {
    final text = [
      for (var i = 0; i < plan.length; i++) '${i + 1}. ${plan[i].title}',
    ].join('\n');
    await Clipboard.setData(ClipboardData(text: text));
    HapticFeedback.mediumImpact();
    ToastService.show(
      title: 'Copied',
      message: plan.length == 1
          ? '1 task copied to the clipboard.'
          : '${plan.length} tasks copied to the clipboard.',
      type: ToastType.success,
    );
  }

  Widget _buildTask(BuildContext context, PlanTask task) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: _copyPlan,
      child: Row(
        children: [
          Checkbox(
            value: task.done,
            onChanged: (_) => onToggle(task),
            activeColor: AppColors.gold600,
            side: BorderSide(color: context.textSubtle, width: 1.4),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          ),
          Expanded(
            child: GestureDetector(
              onTap: () => onToggle(task),
              child: Text(
                task.title,
                style: TextStyle(
                  fontSize: 15,
                  color: task.done ? context.textSubtle : context.textStrong,
                  decoration: task.done ? TextDecoration.lineThrough : null,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Remove',
            onPressed: () => onRemove(task),
            icon: const Icon(Icons.close_rounded, size: 20),
            color: AppColors.gold600,
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// WORK SUMMARY
// ---------------------------------------------------------------------------

class _WorkSummaryCard extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final int maxLength;

  const _WorkSummaryCard({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.maxLength,
  });

  @override
  Widget build(BuildContext context) {
    return AccentCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text.rich(
            TextSpan(children: [
              const WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Padding(
                  padding: EdgeInsets.only(right: 6),
                  child: Icon(Icons.description_outlined,
                      size: 20, color: AppColors.ink500),
                ),
              ),
              TextSpan(
                text: 'Work Summary',
                style: TextStyle(
                  fontFamily: AppTypography.heading,
                  fontSize: context.typography.headingSize(16.5),
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                  color: context.textStrong,
                ),
              ),
              TextSpan(
                text: ' *',
                style: TextStyle(
                  fontFamily: AppTypography.heading,
                  fontSize: context.typography.headingSize(16.5),
                  fontWeight: FontWeight.w700,
                  color: AppColors.gold600,
                ),
              ),
            ]),
          ),
          const SizedBox(height: 6),
          Text(
            'Before checking out, describe what you worked on this session.',
            style: TextStyle(fontSize: 14, height: 1.4, color: context.textBody),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: controller,
            focusNode: focusNode,
            minLines: 3,
            maxLines: 6,
            maxLength: maxLength,
            keyboardType: TextInputType.multiline,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              hintText: 'e.g. Completed the payroll module, fixed 3 bugs, '
                  'attended client call…',
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// TODAY'S SESSIONS
// ---------------------------------------------------------------------------

class _SessionsCard extends StatelessWidget {
  final List<AttendanceSession> sessions;
  final DateTime now;

  const _SessionsCard({required this.sessions, required this.now});

  /// Below this the table scrolls sideways rather than squeezing the times.
  static const double _minTableWidth = 340;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: "Today's Sessions",
      icon: Icons.format_list_numbered_rounded,
      child: sessions.isEmpty
          ? Text(
              'No sessions yet today.',
              style: TextStyle(fontSize: 14, color: context.textBody),
            )
          : LayoutBuilder(builder: (context, constraints) {
              final table = _buildTable(context);
              if (constraints.maxWidth >= _minTableWidth) return table;
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(width: _minTableWidth, child: table),
              );
            }),
    );
  }

  Widget _buildTable(BuildContext context) {
    Widget cell(Widget child, {bool fit = true}) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 11),
          child: Align(
            alignment: Alignment.centerLeft,
            child: fit ? FittedBox(fit: BoxFit.scaleDown, child: child) : child,
          ),
        );

    final headerStyle = TextStyle(
      fontSize: 11.5,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.5,
      color: context.textSubtle,
    );
    final valueStyle = TextStyle(
      fontSize: 13.5,
      fontWeight: FontWeight.w500,
      color: context.textStrong,
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Table(
        columnWidths: const {
          0: FixedColumnWidth(32),
          1: FlexColumnWidth(1),
          2: FlexColumnWidth(1.25),
          3: FlexColumnWidth(1),
          4: FlexColumnWidth(1.8),
        },
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          TableRow(
            decoration: BoxDecoration(color: context.subtleFill),
            children: [
              for (final h in ['#', 'CHECK IN', 'CHECK OUT', 'WORKED', 'SUMMARY'])
                cell(Text(h, style: headerStyle)),
            ],
          ),
          for (var i = 0; i < sessions.length; i++)
            TableRow(
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: context.hairline)),
              ),
              children: [
                cell(Text('${i + 1}', style: valueStyle)),
                cell(Text(formatTime(sessions[i].checkIn), style: valueStyle)),
                cell(sessions[i].isOpen
                    ? const _InProgressBadge()
                    : Text(formatTime(sessions[i].checkOut!), style: valueStyle)),
                cell(Text(
                  formatHoursMinutes(sessions[i].workedAt(now)),
                  style: valueStyle,
                )),
                cell(
                  Text(
                    sessions[i].summary ?? '—',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: valueStyle.copyWith(
                      fontSize: 13,
                      color: context.textBody,
                    ),
                  ),
                  fit: false,
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _InProgressBadge extends StatelessWidget {
  const _InProgressBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.ink500,
        borderRadius: BorderRadius.circular(6),
      ),
      child: const Text(
        'In progress',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// LATE REASON
// ---------------------------------------------------------------------------

/// The body of the late check-in dialog: the reasons, a note for
/// "Others", and Cancel / Check In. Pops with the chosen [LateReason].
class _LateReasonDialog extends StatefulWidget {
  final Map<String, String> reasons;

  const _LateReasonDialog({required this.reasons});

  @override
  State<_LateReasonDialog> createState() => _LateReasonDialogState();
}

class _LateReasonDialogState extends State<_LateReasonDialog> {
  final TextEditingController _note = TextEditingController();
  String? _reason;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  bool get _needsNote => _reason == AttendanceDay.otherLateReason;

  bool get _ready =>
      _reason != null && (!_needsNote || _note.text.trim().isNotEmpty);

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RadioGroup<String>(
          groupValue: _reason,
          onChanged: (v) => setState(() => _reason = v),
          child: Column(
            children: [
              for (final e in widget.reasons.entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _ReasonOption(
                    value: e.key,
                    label: e.value,
                    selected: _reason == e.key,
                    onTap: () => setState(() => _reason = e.key),
                  ),
                ),
            ],
          ),
        ),
        if (_needsNote) ...[
          const SizedBox(height: 4),
          TextField(
            controller: _note,
            autofocus: true,
            maxLength: 255,
            maxLines: 2,
            minLines: 1,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              hintText: 'Type your reason',
              contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            ),
          ),
        ],
        const SizedBox(height: 12),
        AppDialogActions(
          confirmLabel: 'Check In',
          onConfirm: _ready
              ? () => Navigator.of(context).pop(LateReason(
                    _reason!,
                    note: _needsNote ? _note.text.trim() : null,
                  ))
              : null,
        ),
      ],
    );
  }
}

/// One reason: a rounded row with a radio, highlighted when chosen.
class _ReasonOption extends StatelessWidget {
  final String value;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ReasonOption({
    required this.value,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final dark = context.isDarkMode;
    final accent = dark ? AppColors.ink300 : AppColors.ink600;
    return Material(
      color: selected
          ? (dark ? AppColors.ink800 : AppColors.ink50)
          : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: selected ? accent : context.hairline,
          width: selected ? 1.4 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 4, 14, 4),
          child: Row(
            children: [
              Radio<String>(value: value, activeColor: accent),
              const SizedBox(width: 2),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: context.textStrong,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
