import 'dart:math' as math;
import 'dart:ui'; 

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../routes/app_routes.dart';
import '../../services/auth_service.dart';
import '../../theme/app_theme.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  static const _tagline = 'Next-generation HR management,\nbuilt for your team.';

  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4200),
  );

  late final AnimationController _drift = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 7),
  );

  late final Animation<double> _glow = _phase(0.0, 0.28, Curves.easeOutCubic);
  late final Animation<double> _logo = _phase(0.14, 0.46, Curves.easeInOutCubic);
  late final Animation<double> _typing = _phase(0.46, 0.74, Curves.linear);
  late final Animation<double> _button = _phase(0.72, 0.90, Curves.easeOutCubic);
  late final Animation<double> _terms = _phase(0.82, 1.0, Curves.easeOut);

  Animation<double> _phase(double begin, double end, Curve curve) =>
      CurvedAnimation(parent: _intro, curve: Interval(begin, end, curve: curve));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_intro.status != AnimationStatus.dismissed) return;
    if (MediaQuery.of(context).disableAnimations) {
      _intro.value = 1;
    } else {
      _intro.forward();
      _drift.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _intro.dispose();
    _drift.dispose();
    super.dispose();
  }

  void _continue() {
    Navigator.of(context).pushReplacementNamed(
      AuthService.instance.isSignedIn ? AppRoutes.dashboard : AppRoutes.login,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: Scaffold(
        backgroundColor: Colors.white,
        body: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final isDesktop = width >= 900;
            final isTablet = width >= 600 && width < 900;

            final double logoSize = isDesktop ? 360 : (isTablet ? 300 : 210);
            final double tagFontSize = isDesktop ? 34 : (isTablet ? 28 : 22);
            final double contentMaxWidth = isDesktop ? 800 : (isTablet ? 600 : 440);
            
            final TextAlign tagAlign = isDesktop ? TextAlign.center : TextAlign.left;
            final Alignment tagAlignment = isDesktop ? Alignment.center : Alignment.centerLeft;

            return Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: Listenable.merge([_glow, _drift]),
                    builder: (context, _) => CustomPaint(
                      painter: _GlowPainter(
                        intensity: _glow.value,
                        drift: _drift.value,
                      ),
                    ),
                  ),
                ),

                SafeArea(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: contentMaxWidth),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
                        child: Column(
                          children: [
                            const Spacer(flex: 4),
                            
                            AnimatedBuilder(
                              animation: _logo,
                              builder: (context, child) => _LogoReveal(
                                progress: _logo.value,
                                child: child!,
                              ),
                              child: _CloudHawkLogo(width: logoSize),
                            ),
                            
                            const Spacer(flex: 2),
                            
                            Align(
                              alignment: tagAlignment,
                              child: Padding(
                                padding: EdgeInsets.symmetric(horizontal: isDesktop ? 0 : 12),
                                child: AnimatedBuilder(
                                  animation: _typing,
                                  builder: (context, _) => _TypedText(
                                    _tagline,
                                    progress: _typing.value,
                                    fontSize: tagFontSize,
                                    textAlign: tagAlign,
                                  ),
                                ),
                              ),
                            ),
                            
                            const Spacer(flex: 5),
                            
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 360),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _FadeSlide(
                                    animation: _button,
                                    child: _ContinueButton(onPressed: _continue),
                                  ),
                                  const SizedBox(height: 22),
                                  FadeTransition(
                                    opacity: _terms,
                                    child: const _TermsText(),
                                  ),
                                ],
                              ),
                            ),
                            
                            const Spacer(flex: 1),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _GlowPainter extends CustomPainter {
  _GlowPainter({required this.intensity, required this.drift});

  final double intensity;
  final double drift;

  static const _colors = [
    Color(0xFF94BDFB), 
    Color(0xFF5A8DF0),
    Color(0xFF2E4BD0), 
    Color(0xFF5866D2),
    Color(0xFFA9B1EB), 
    Color(0xFFE9ECFB),
    Color(0x00FFFFFF), 
  ];
  static const _stops = [0.0, 0.34, 0.62, 0.74, 0.86, 0.95, 1.0];

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);

    final d = Curves.easeInOut.transform(drift);
    final center = Offset(w * (0.5 + 0.05 * (d - 0.5)), h * (0.03 + 0.025 * d));
    
    final rx = math.max(w * 1.35, h * 0.6);
    final ry = h * (0.72 + 0.025 * math.sin(d * math.pi));

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(rx / ry, 1);
    final shader = const RadialGradient(colors: _colors, stops: _stops)
        .createShader(Rect.fromCircle(center: Offset.zero, radius: ry));
    canvas.drawRect(
      Rect.fromLTRB(-w * 4, -h * 2, w * 4, h * 2),
      Paint()..shader = shader,
    );
    canvas.restore();

    final hl = Offset(w * (0.25 + 0.5 * d), h * 0.16);
    canvas.drawCircle(
      hl,
      w * 0.7,
      Paint()
        ..shader = RadialGradient(colors: [
          Colors.white.withValues(alpha: 0.22),
          Colors.white.withValues(alpha: 0),
        ]).createShader(Rect.fromCircle(center: hl, radius: w * 0.7)),
    );

    if (intensity < 1) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = Colors.white.withValues(alpha: 0.72 * (1 - intensity)),
      );
    }
  }

  @override
  bool shouldRepaint(_GlowPainter old) =>
      old.intensity != intensity || old.drift != drift;
}

/// The Cloud Hawk wordmark with the cloud and "Cloud" in white so they read
/// on the blue glow; "Hawk" keeps its orange.
class _CloudHawkLogo extends StatelessWidget {
  const _CloudHawkLogo({required this.width});

  final double width;

  /// logo_wordmark_white.png is 874 × 324.
  static const double _aspect = 874 / 324;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/images/logo_wordmark_white.png',
      width: width,
      height: width / _aspect,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      semanticLabel: 'Cloud Hawk',
    );
  }
}

class _LogoReveal extends StatelessWidget {
  const _LogoReveal({required this.progress, required this.child});
  final double progress;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (progress <= 0) return const SizedBox.shrink();
    const feather = 0.3;
    final edge = -feather + (1 + feather) * progress;
    return Opacity(
      opacity: Curves.easeOut.transform(math.min(1, progress * 2)),
      child: Transform.translate(
        offset: Offset(0, 10 * (1 - progress)),
        child: Transform.scale(
          scale: 0.94 + 0.06 * progress,
          child: progress >= 1
              ? child
              : ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (rect) => LinearGradient(
                    colors: const [Colors.transparent, Colors.white],
                    stops: [
                      edge.clamp(0.0, 1.0),
                      (edge + feather).clamp(0.0, 1.0),
                    ],
                  ).createShader(rect),
                  child: child,
                ),
        ),
      ),
    );
  }
}

class _TypedText extends StatelessWidget {
  const _TypedText(
    this.text, {
    required this.progress,
    required this.fontSize,
    required this.textAlign,
  });
  
  final String text;
  final double progress;
  final double fontSize;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) {
    final shown = (text.length * progress).round();
    final style = TextStyle(
      fontSize: fontSize,
      height: 1.3,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.4,
      color: Colors.white, // Kept white, as this sits over the blue gradient
    );
    
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          TextSpan(text: text.substring(0, shown)),
          TextSpan(
            text: text.substring(shown),
            style: const TextStyle(color: Colors.transparent), 
          ),
        ],
      ),
      textAlign: textAlign,
    );
  }
}

class _FadeSlide extends StatelessWidget {
  const _FadeSlide({required this.animation, required this.child});
  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) => Opacity(
        opacity: animation.value,
        child: Transform.translate(
          offset: Offset(0, 18 * (1 - animation.value)),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

/// Liquid Glass styled button - Updated with dark text for visibility
class _ContinueButton extends StatelessWidget {
  const _ContinueButton({required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(99),
        boxShadow: [
          BoxShadow(
            color: AppColors.ink900.withValues(alpha: 0.08), // Restored original shadow for depth
            blurRadius: 28,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(99),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12.0, sigmaY: 12.0),
          child: Container(
            width: double.infinity,
            height: 58,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.5), 
              borderRadius: BorderRadius.circular(99),
              border: Border.all(
                color: Colors.black.withValues(alpha: 0.1), // Subtle dark border for the glass on white bg
                width: 1.2,
              ),
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: onPressed,
                borderRadius: BorderRadius.circular(99),
                child: const Center(
                  child: Text(
                    'Continue to App',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.2,
                      color: AppColors.slate800, // Reverted to dark for visibility
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TermsText extends StatelessWidget {
  const _TermsText();

  @override
  Widget build(BuildContext context) {
    const link = TextStyle(
      color: AppColors.slate800, 
      decoration: TextDecoration.underline,
    );
    return const Text.rich(
      TextSpan(
        children: [
          TextSpan(text: 'By continuing, you agree to our '),
          TextSpan(text: 'Privacy Policy', style: link),
          TextSpan(text: '\nand '),
          TextSpan(text: 'Terms of Use.', style: link),
        ],
      ),
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 12.5, 
        height: 1.6, 
        color: AppColors.slate500, // Reverted to dark for visibility
      ),
    );
  }
}