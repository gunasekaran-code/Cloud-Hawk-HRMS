import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/responsive.dart';

/// "Update Notice" for a Google Play update, in the app's ink blues: a
/// header with a hill and clouds, the rocket rising out of it, a short
/// message and a "Go to update" button.
///
/// Standalone (no shared popup widget) and responsive: a full-width sheet
/// at the bottom on phones, a larger centred card on tablets, a centred
/// card with a close button on web, and compact sizes on short screens
/// (phone landscape). Returns true for "Go to update"; tapping outside,
/// the close button or Esc return null (not now).
class AppUpdateDialog extends StatelessWidget {
  const AppUpdateDialog({super.key});

  static const String rocketAsset = 'assets/images/rocket.png';
  static const String title = 'Update Notice';
  static const String message =
      'For more features and a better user experience, please update the app.';
  static const String actionLabel = 'Go to update';

  static Future<bool?> show(BuildContext context) {
    return showGeneralDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss',
      barrierColor: AppColors.ink950.withValues(alpha: 0.5),
      transitionDuration: const Duration(milliseconds: 380),
      pageBuilder: (_, __, ___) => const _Layout(),
      transitionBuilder: (context, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        final phone = _Spec.of(MediaQuery.sizeOf(context)).sheet;
        return SlideTransition(
          position: Tween<Offset>(
            begin: phone ? const Offset(0, 1) : const Offset(0, 0.12),
            end: Offset.zero,
          ).animate(curved),
          child: phone ? child : FadeTransition(opacity: curved, child: child),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => const _Layout();
}

/// Sizes for one screen class; see [_Spec.of].
class _Spec {
  /// Bottom sheet (phones) rather than a centred card.
  final bool sheet;

  /// Show the close button (cards, where tapping outside is less obvious).
  final bool closeButton;
  final double maxWidth;
  final double radius;
  final double rise;
  final double band;
  final double rocket;
  final double title;
  final double message;
  final double button;
  final EdgeInsets textPadding;

  const _Spec({
    required this.sheet,
    required this.closeButton,
    required this.maxWidth,
    required this.radius,
    required this.rise,
    required this.band,
    required this.rocket,
    required this.title,
    required this.message,
    required this.button,
    required this.textPadding,
  });

  /// Header art drawn for the phone size scales by this.
  double get scale => band / 116;

  /// - Mobile (< 600 wide): full-width sheet at the bottom.
  /// - Tablet (600–1023): a larger centred card.
  /// - Web / desktop (≥ 1024): a centred card.
  /// - Short screens (phone landscape, small windows): compact sizes.
  static _Spec of(Size size) {
    final short = size.height < 560;
    if (short) {
      return _Spec(
        sheet: size.width < Breakpoints.tablet,
        closeButton: size.width >= Breakpoints.tablet,
        maxWidth: 420,
        radius: 28,
        rise: 36,
        band: 84,
        rocket: 104,
        title: 20,
        message: 14,
        button: 50,
        textPadding: const EdgeInsets.fromLTRB(24, 16, 24, 14),
      );
    }
    switch (size.width.screenSize) {
      case ScreenSize.mobile:
        return const _Spec(
          sheet: true,
          closeButton: false,
          maxWidth: double.infinity,
          radius: 36,
          rise: 52,
          band: 116,
          rocket: 142,
          title: 24,
          message: 16,
          button: 62,
          textPadding: EdgeInsets.fromLTRB(28, 30, 28, 26),
        );
      case ScreenSize.tablet:
        return const _Spec(
          sheet: false,
          closeButton: true,
          maxWidth: 500,
          radius: 32,
          rise: 62,
          band: 136,
          rocket: 168,
          title: 27,
          message: 17,
          button: 64,
          textPadding: EdgeInsets.fromLTRB(40, 34, 40, 30),
        );
      case ScreenSize.desktop:
        return const _Spec(
          sheet: false,
          closeButton: true,
          maxWidth: 440,
          radius: 28,
          rise: 56,
          band: 124,
          rocket: 152,
          title: 25,
          message: 16,
          button: 58,
          textPadding: EdgeInsets.fromLTRB(36, 30, 36, 26),
        );
    }
  }
}

/// Full-width sheet on phones, centred card on tablets and web.
class _Layout extends StatelessWidget {
  const _Layout();

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final spec = _Spec.of(media.size);

    final card = Material(
      type: MaterialType.transparency,
      child: _Card(
        spec: spec,
        // The sheet runs under the gesture bar; keep the button above it.
        bottomInset: spec.sheet ? media.padding.bottom : 0,
      ),
    );

    if (spec.sheet) {
      return Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          // Clear of the status bar when the sheet is as tall as the screen.
          padding: EdgeInsets.only(top: media.padding.top + 8),
          child: card,
        ),
      );
    }
    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: spec.maxWidth),
            child: card,
          ),
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  final _Spec spec;
  final double bottomInset;

  const _Card({required this.spec, required this.bottomInset});

  @override
  Widget build(BuildContext context) {
    final dark = context.isDarkMode;
    final surface = dark ? AppColors.ink900 : AppColors.kSurface;

    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Hero(spec: spec, cloudColor: surface),
          DecoratedBox(
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.vertical(
                  bottom: Radius.circular(spec.sheet ? 0 : spec.radius)),
            ),
            child: Padding(
              padding: EdgeInsets.only(bottom: bottomInset),
              child: _Body(spec: spec, dark: dark),
            ),
          ),
        ],
      ),
    );
  }
}

/// The ink-blue header: hill, stars, the rocket rising above the top edge,
/// and clouds the flame sinks into.
class _Hero extends StatelessWidget {
  final _Spec spec;
  final Color cloudColor;

  const _Hero({required this.spec, required this.cloudColor});

  @override
  Widget build(BuildContext context) {
    final dark = context.isDarkMode;
    final s = spec.scale;
    // The PNG has transparent space round the rocket: its flame ends 94%
    // of the way down. Put the flame's tip inside the clouds.
    final rocketTop = spec.rise + spec.band - 30 * s - 0.94 * spec.rocket;

    return SizedBox(
      height: spec.rise + spec.band,
      child: Stack(
        children: [
          Positioned(
            top: spec.rise,
            left: 0,
            right: 0,
            bottom: 0,
            child: ClipRRect(
              borderRadius:
                  BorderRadius.vertical(top: Radius.circular(spec.radius)),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: dark
                        ? const [AppColors.ink800, AppColors.ink600]
                        : const [AppColors.ink700, AppColors.ink500],
                  ),
                ),
                child: CustomPaint(
                  painter: _HillPainter(
                    color: (dark ? AppColors.ink500 : AppColors.ink400)
                        .withValues(alpha: 0.75),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: rocketTop,
            left: 0,
            right: 0,
            child: Center(
              child: Image.asset(
                AppUpdateDialog.rocketAsset,
                height: spec.rocket,
                fit: BoxFit.contain,
                // ~3x the shown size is plenty; don't decode all 1000 px.
                cacheHeight: (spec.rocket * 3).round(),
                semanticLabel: 'Rocket',
                frameBuilder: (context, child, frame, sync) => sync
                    ? child
                    : AnimatedOpacity(
                        opacity: frame == null ? 0 : 1,
                        duration: const Duration(milliseconds: 250),
                        child: child,
                      ),
                errorBuilder: (_, __, ___) => Padding(
                  padding: EdgeInsets.only(top: spec.rocket * 0.3),
                  child: Icon(Icons.rocket_launch_rounded,
                      size: spec.rocket * 0.45, color: Colors.white),
                ),
              ),
            ),
          ),
          // Clouds over the flame, the same colour as the body below so
          // they flow into it.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 56 * s,
            child: CustomPaint(
              painter: _CloudPainter(
                scale: s,
                cloud: cloudColor,
                star: Colors.white.withValues(alpha: dark ? 0.75 : 0.95),
              ),
            ),
          ),
          if (spec.closeButton)
            Positioned(
              top: spec.rise + 10,
              right: 10,
              child: IconButton(
                tooltip: 'Not now',
                visualDensity: VisualDensity.compact,
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white.withValues(alpha: 0.16),
                  foregroundColor: Colors.white,
                  hoverColor: Colors.white.withValues(alpha: 0.24),
                ),
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.close_rounded, size: 20),
              ),
            ),
        ],
      ),
    );
  }
}

/// A lighter hill rising from the bottom of the header.
class _HillPainter extends CustomPainter {
  final Color color;

  const _HillPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w / 2, h * 1.05),
        width: w * 1.0,
        height: h * 1.1,
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_HillPainter old) => old.color != color;
}

/// Puffy clouds along the bottom middle, plus two "stars".
class _CloudPainter extends CustomPainter {
  final double scale;
  final Color cloud;
  final Color star;

  const _CloudPainter(
      {required this.scale, required this.cloud, required this.star});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final k = scale;
    final paint = Paint()..color = cloud;

    // Flat base the puffs sit on, flush with the body.
    canvas.drawRRect(
      RRect.fromLTRBR(
          w * 0.15, h - 20 * k, w * 0.85, h + 1, Radius.circular(20 * k)),
      paint,
    );
    // (centre x as a share of the width, radius, how far above the bottom)
    for (final (x, r, up) in const [
      (0.20, 20.0, 6.0),
      (0.31, 30.0, 8.0),
      (0.43, 21.0, 4.0),
      (0.52, 18.0, 2.0),
      (0.62, 31.0, 9.0),
      (0.73, 25.0, 4.0),
      (0.81, 19.0, 3.0),
      (0.85, 13.0, 0.0),
    ]) {
      canvas.drawCircle(Offset(w * x, h - up * k), r * k, paint);
    }

    final starPaint = Paint()..color = star;
    canvas.drawCircle(Offset(w * 0.335, h - 52 * k), 7.5 * k, starPaint);
    canvas.drawCircle(Offset(w * 0.69, h - 46 * k), 4.5 * k, starPaint);
  }

  @override
  bool shouldRepaint(_CloudPainter old) =>
      old.scale != scale || old.cloud != cloud || old.star != star;
}

class _Body extends StatelessWidget {
  final _Spec spec;
  final bool dark;

  const _Body({required this.spec, required this.dark});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: spec.textPadding,
          child: Column(
            children: [
              Text(
                AppUpdateDialog.title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: AppTypography.heading,
                  fontSize: spec.title,
                  height: 1.2,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                  color: dark ? Colors.white : AppColors.ink800,
                ),
              ),
              SizedBox(height: spec.message * 0.75),
              Text(
                AppUpdateDialog.message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: spec.message,
                  height: 1.5,
                  color: dark ? AppColors.ink200 : AppColors.ink600,
                ),
              ),
            ],
          ),
        ),
        Divider(
          height: 1,
          thickness: 1,
          color: dark ? AppColors.ink700 : AppColors.ink100,
        ),
        SizedBox(
          height: spec.button,
          child: TextButton(
            style: TextButton.styleFrom(
              foregroundColor: dark ? AppColors.ink300 : AppColors.ink600,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(
                    bottom: Radius.circular(spec.sheet ? 0 : spec.radius)),
              ),
              textStyle: TextStyle(
                fontSize: spec.message + 1.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.1,
              ),
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(AppUpdateDialog.actionLabel),
          ),
        ),
      ],
    );
  }
}
