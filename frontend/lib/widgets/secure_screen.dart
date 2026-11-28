import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';

/// Protects a screen showing sensitive data (payslip, HR letters,
/// documents) while it is open:
///
/// - **Android:** turns on `FLAG_SECURE`, so screenshots and screen
///   recordings come out black and the recent-apps preview is blank.
/// - **iOS:** iOS cannot block screenshots, so the screen is covered with
///   the app logo whenever the app leaves the foreground; the app-switcher
///   preview then shows the cover, not the data.
///
/// Other screens, the web and desktop are unaffected. Nested or stacked
/// secure screens share the flag: it stays on until the last one closes.
class SecureScreen extends StatefulWidget {
  final Widget child;

  const SecureScreen({super.key, required this.child});

  static const MethodChannel _channel =
      MethodChannel('com.cloudhawk.hrms/secure_screen');

  /// Secure screens currently open.
  static int _open = 0;

  static bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static bool get _isIOS =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  static Future<void> _setSecure(bool secure) async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<void>('setSecure', secure);
    } catch (_) {
      // No native side (tests, an older build): carry on unprotected.
    }
  }

  @override
  State<SecureScreen> createState() => _SecureScreenState();
}

class _SecureScreenState extends State<SecureScreen>
    with WidgetsBindingObserver {
  bool _covered = false;

  @override
  void initState() {
    super.initState();
    if (SecureScreen._open++ == 0) SecureScreen._setSecure(true);
    if (SecureScreen._isIOS) WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    if (--SecureScreen._open == 0) SecureScreen._setSecure(false);
    if (SecureScreen._isIOS) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Inactive comes first when iOS opens the app switcher, before it takes
    // the preview snapshot; cover then, uncover when back in front.
    final cover = state != AppLifecycleState.resumed;
    if (cover != _covered && mounted) setState(() => _covered = cover);
  }

  @override
  Widget build(BuildContext context) {
    if (!SecureScreen._isIOS) return widget.child;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        if (_covered) const Positioned.fill(child: _PrivacyCover()),
      ],
    );
  }
}

/// What the app switcher shows instead of the protected screen.
class _PrivacyCover extends StatelessWidget {
  const _PrivacyCover();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: context.isDarkMode ? AppColors.ink900 : Colors.white,
      child: Center(
        child: Image.asset(
          context.isDarkMode
              ? 'assets/images/logo_wordmark_white.png'
              : 'assets/images/logo_wordmark.png',
          width: 180,
          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
        ),
      ),
    );
  }
}
