import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../theme/app_theme.dart';
import '../../utils/responsive.dart';

/// Shared shell for the sign-in / sign-up screens.
///
/// - Phone: the glass form card fills the width.
/// - Tablet: the card is centred at [cardMaxWidth] with roomier padding.
/// - Desktop / web: a brand panel on the left, the card centred on the right.
class AuthLayout extends StatelessWidget {
  const AuthLayout({
    super.key,
    required this.child,
    this.cardMaxWidth = 440,
  });

  final Widget child;
  final double cardMaxWidth;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              AppColors.ink300,
              Color(0xFFFCFCFC),
              Colors.white,
              AppColors.ink50,
              AppColors.ink300,
            ],
            stops: [0.0, 0.3, 0.5, 0.8, 1.0],
          ),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.maxWidth.screenSize;
            final form = _FormArea(
              size: size,
              cardMaxWidth: cardMaxWidth,
              child: child,
            );
            if (size != ScreenSize.desktop) return SafeArea(child: form);

            final panelWidth =
                (constraints.maxWidth * 0.42).clamp(380.0, 560.0);
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(width: panelWidth, child: const _BrandPanel()),
                Expanded(child: SafeArea(left: false, child: form)),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _FormArea extends StatelessWidget {
  const _FormArea({
    required this.size,
    required this.cardMaxWidth,
    required this.child,
  });

  final ScreenSize size;
  final double cardMaxWidth;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isMobile = size == ScreenSize.mobile;
    return Center(
      child: SingleChildScrollView(
        padding: isMobile
            ? const EdgeInsets.symmetric(horizontal: 16, vertical: 24)
            : const EdgeInsets.symmetric(horizontal: 32, vertical: 40),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: cardMaxWidth),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(36),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
              child: Container(
                padding: isMobile
                    ? const EdgeInsets.symmetric(horizontal: 24, vertical: 32)
                    : const EdgeInsets.symmetric(horizontal: 40, vertical: 44),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.75),
                  borderRadius: BorderRadius.circular(36),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.9),
                    width: 1.5,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.05),
                      blurRadius: 30,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Left-hand panel on desktop / web.
class _BrandPanel extends StatelessWidget {
  const _BrandPanel();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.ink800, AppColors.ink600],
        ),
      ),
      child: Stack(
        children: [
          // Soft decorative circles.
          const Positioned(
            top: -120,
            right: -100,
            child: _Circle(size: 320, alpha: 0.06),
          ),
          const Positioned(
            bottom: -140,
            left: -80,
            child: _Circle(size: 380, alpha: 0.05),
          ),
          SafeArea(
            right: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 56, vertical: 48),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const AuthBrandLogo(size: 64),
                  const Spacer(),
                  Text(
                    'Cloud Hawk HRMS',
                    style: TextStyle(
                      fontFamily: AppTypography.heading,
                      fontSize: context.typography.headingSize(34),
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Attendance, leave, approvals and your whole team — in one place.',
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.5,
                      color: AppColors.kTextOnDarkMuted,
                    ),
                  ),
                  const SizedBox(height: 36),
                  const _Feature(
                    icon: Icons.face_retouching_natural_rounded,
                    text: 'Face & location check-in',
                  ),
                  const SizedBox(height: 16),
                  const _Feature(
                    icon: Icons.fact_check_outlined,
                    text: 'Leave, permissions and approvals',
                  ),
                  const SizedBox(height: 16),
                  const _Feature(
                    icon: Icons.description_outlined,
                    text: 'Letters, assets and appraisals',
                  ),
                  const Spacer(flex: 2),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Circle extends StatelessWidget {
  const _Circle({required this.size, required this.alpha});

  final double size;
  final double alpha;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white.withValues(alpha: alpha),
      ),
    );
  }
}

class _Feature extends StatelessWidget {
  const _Feature({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: Colors.white, size: 20),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w500,
              color: AppColors.kTextOnDark,
            ),
          ),
        ),
      ],
    );
  }
}

/// Round logo badge.
class AuthBrandLogo extends StatelessWidget {
  const AuthBrandLogo({super.key, this.size = 88});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
        border: Border.all(color: AppColors.ink100, width: 2.0),
      ),
      child: ClipOval(
        child: Image.asset(
          'assets/images/logo_app_icon.png',
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) => Icon(
            Icons.lock_person_rounded,
            color: AppColors.ink600,
            size: size * 0.43,
          ),
        ),
      ),
    );
  }
}

/// Screen title + subtitle; grows slightly on larger screens.
class AuthHeader extends StatelessWidget {
  const AuthHeader({super.key, required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: AppTypography.heading,
            fontSize: responsiveValue(context, mobile: 26, tablet: 28, desktop: 30),
            fontWeight: FontWeight.w700,
            color: AppColors.kTextDark,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w400,
            color: AppColors.kTextMuted,
            height: 1.4,
          ),
        ),
      ],
    );
  }
}

class AuthErrorBanner extends StatelessWidget {
  const AuthErrorBanner({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.kDanger.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.kDanger.withValues(alpha: 0.2)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.error_outline_rounded,
            color: AppColors.kDanger,
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: AppColors.kDanger,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Rounded, filled input used on every auth screen. Passing
/// [onToggleVisibility] adds the show / hide password eye.
class AuthTextField extends StatelessWidget {
  const AuthTextField({
    super.key,
    required this.controller,
    required this.hintText,
    required this.icon,
    this.obscureText = false,
    this.onToggleVisibility,
    this.keyboardType = TextInputType.text,
    this.textInputAction,
    this.autofillHints,
    this.inputFormatters,
    this.validator,
    this.onFieldSubmitted,
  });

  final TextEditingController controller;
  final String hintText;
  final IconData icon;
  final bool obscureText;
  final VoidCallback? onToggleVisibility;
  final TextInputType keyboardType;
  final TextInputAction? textInputAction;
  final Iterable<String>? autofillHints;
  final List<TextInputFormatter>? inputFormatters;
  final String? Function(String?)? validator;
  final ValueChanged<String>? onFieldSubmitted;

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder border(Color color, double width) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide(color: color, width: width),
        );

    return TextFormField(
      controller: controller,
      obscureText: obscureText,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      autofillHints: autofillHints,
      inputFormatters: inputFormatters,
      validator: validator,
      onFieldSubmitted: onFieldSubmitted,
      style: const TextStyle(
        fontSize: 15,
        color: AppColors.kTextDark,
        fontWeight: FontWeight.w500,
      ),
      decoration: InputDecoration(
        hintText: hintText,
        hintStyle: TextStyle(
          color: AppColors.kTextMuted.withValues(alpha: 0.6),
          fontSize: 14,
          fontWeight: FontWeight.w400,
        ),
        prefixIcon: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Icon(icon, color: AppColors.ink600, size: 22),
        ),
        prefixIconConstraints: const BoxConstraints(minWidth: 54),
        suffixIcon: onToggleVisibility == null
            ? null
            : Padding(
                padding: const EdgeInsets.only(right: 8),
                child: IconButton(
                  icon: Icon(
                    obscureText
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    color: AppColors.ink600,
                    size: 22,
                  ),
                  onPressed: onToggleVisibility,
                ),
              ),
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.85),
        // No grey tint under the mouse on web / desktop; every field stays
        // white, and focus shows through the border.
        hoverColor: Colors.transparent,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide.none,
        ),
        enabledBorder: border(Colors.black.withValues(alpha: 0.04), 1),
        focusedBorder: border(AppColors.ink500, 1.5),
        errorBorder: border(AppColors.kDanger, 1),
        focusedErrorBorder: border(AppColors.kDanger, 1.5),
      ),
    );
  }
}

class AuthPrimaryButton extends StatelessWidget {
  const AuthPrimaryButton({
    super.key,
    required this.label,
    required this.loading,
    required this.onPressed,
    this.letterSpacing = 1.0,
  });

  final String label;
  final bool loading;
  final VoidCallback onPressed;
  final double letterSpacing;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 54,
      child: ElevatedButton(
        onPressed: loading ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.ink600,
          foregroundColor: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
        child: loading
            ? const SizedBox(
                height: 22,
                width: 22,
                child: CircularProgressIndicator(
                  color: Colors.white,
                  strokeWidth: 2.5,
                ),
              )
            : Text(
                label,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  letterSpacing: letterSpacing,
                ),
              ),
      ),
    );
  }
}

/// "Don't have an account? Register"-style line. Wraps on narrow phones.
class AuthFooterLink extends StatelessWidget {
  const AuthFooterLink({
    super.key,
    required this.prompt,
    required this.action,
    required this.onTap,
  });

  final String prompt;
  final String action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          prompt,
          style: const TextStyle(
            color: AppColors.kTextMuted,
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
        ),
        MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: onTap,
            child: Text(
              action,
              style: const TextStyle(
                color: AppColors.ink700,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
