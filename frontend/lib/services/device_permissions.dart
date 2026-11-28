import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/app_theme.dart';
import '../widgets/app_dialog.dart';

/// Camera and location access for Mark Attendance, asked for once after
/// signing in instead of in the middle of checking in.
///
/// Android and iOS remember the answer themselves: "While using the app"
/// is kept for good, "Only this time" only until the app is closed. The app
/// can't pick for the person, so a short note first asks them to choose
/// "While using the app"; after that Mark Attendance opens the camera and
/// reads GPS without asking again.
///
/// Asked at most once per sign-in (and never when both are already
/// allowed); signing out lets the next sign-in ask again if still needed.
/// Does nothing on web and desktop, where the browser or OS asks itself.
class DevicePermissions {
  DevicePermissions._();

  static final DevicePermissions instance = DevicePermissions._();

  static const _askedKey = 'device_permissions_asked';

  bool _busy = false;

  bool get _supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// Call from the first page after sign-in. Shows the note and the system
  /// prompts only if camera or location isn't allowed yet.
  Future<void> askAfterSignIn(BuildContext context) async {
    if (!_supported || _busy) return;
    _busy = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_askedKey) ?? false) return;

      final camera = await Permission.camera.status;
      final location = await Geolocator.checkPermission();
      final needCamera = !camera.isGranted && !camera.isLimited;
      final needLocation = location == LocationPermission.denied ||
          location == LocationPermission.deniedForever ||
          location == LocationPermission.unableToDetermine;
      if (!needCamera && !needLocation) {
        await prefs.setBool(_askedKey, true);
        return;
      }

      // Not over another dialog (e.g. the update notice): try again the
      // next time the page opens.
      if (!context.mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) {
        return;
      }

      // "Don't allow" chosen before: only Settings can change it now.
      final blocked = (needCamera && camera.isPermanentlyDenied) ||
          (needLocation && location == LocationPermission.deniedForever);

      final go = await _explain(context, blocked: blocked);
      await prefs.setBool(_askedKey, true);
      if (go != true) return;

      if (blocked) {
        await openAppSettings();
        return;
      }
      if (needCamera) await Permission.camera.request();
      if (needLocation) await Geolocator.requestPermission();
    } catch (e) {
      // Plugin unavailable (tests, unusual devices): Mark Attendance still
      // asks when it needs access.
      debugPrint('DevicePermissions: $e');
    } finally {
      _busy = false;
    }
  }

  /// After sign-out, so the next sign-in can ask again if still needed.
  Future<void> reset() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_askedKey);
    } catch (_) {}
  }

  Future<bool?> _explain(BuildContext context, {required bool blocked}) {
    return AppDialog.show<bool>(
      context: context,
      title: 'Allow camera & location',
      icon: Icons.verified_user_outlined,
      iconColor: AppColors.ink600,
      message: blocked
          ? 'Mark Attendance needs your camera for the check-in selfie and '
              'your location to confirm you are at the office. Access is '
              'turned off for Cloud Hawk: open Settings › Permissions and '
              'allow Camera and Location ("Allow only while using the app").'
          : 'Mark Attendance needs your camera for the check-in selfie and '
              'your location to confirm you are at the office.\n\n'
              'On the next screens choose "While using the app" so Cloud Hawk '
              'remembers it and does not ask again.',
      builder: (dialogContext) => AppDialogActions(
        cancelLabel: 'Not now',
        confirmLabel: blocked ? 'Open Settings' : 'Continue',
        onCancel: () => Navigator.pop(dialogContext, false),
        onConfirm: () => Navigator.pop(dialogContext, true),
      ),
    );
  }
}
