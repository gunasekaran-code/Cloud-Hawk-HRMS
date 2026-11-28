import 'dart:ui'; // Required for ImageFilter
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// A rounded card with a thin indigo-to-gold strip along its top edge — the
/// base for dashboard tiles and sections.
///
/// Sizes to its content in a list, and fills the cell when a grid row
/// stretches it.
class AccentCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onTap;

  /// Hides the top strip, e.g. for cards nested inside another card.
  final bool showStrip;

  /// Outline colour; defaults to the theme's card border. Set it to flag a
  /// card, e.g. a pinned notice.
  final Color? borderColor;

  /// Enables the iPhone glassmorphism blur effect.
  final bool isGlass;

  const AccentCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 20,
    this.onTap,
    this.showStrip = true,
    this.borderColor,
    this.isGlass = true, // Default to true since you asked for it
  });

  static const LinearGradient stripGradient = LinearGradient(
    colors: [AppColors.gold300, AppColors.gold500],
  );

  @override
  Widget build(BuildContext context) {
    final shape = BorderRadius.circular(radius);

    // Dynamic glass colors depending on dark/light mode
    final glassColor = context.isDarkMode
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.white.withValues(alpha: 0.65);

    final defaultBorder = context.isDarkMode
        ? Colors.white.withValues(alpha: 0.15)
        : Colors.white.withValues(alpha: 0.4);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: isGlass ? glassColor : context.cardSurface,
        borderRadius: shape,
        border: Border.all(
          color: borderColor ?? (isGlass ? defaultBorder : context.cardBorder),
          width: isGlass ? 1.2 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.ink900
                .withValues(alpha: context.isDarkMode ? 0.25 : 0.06),
            blurRadius: isGlass ? 20 : 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: shape,
        child: BackdropFilter(
          filter: ImageFilter.blur(
            sigmaX: isGlass ? 16.0 : 0.0,
            sigmaY: isGlass ? 16.0 : 0.0,
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              child: Stack(
                fit: StackFit.passthrough,
                children: [
                  Padding(padding: padding, child: child),
                  if (showStrip)
                    Positioned(
                      top: 0,
                      left: radius,
                      right: radius,
                      child: Container(
                        height: 3,
                        decoration: const BoxDecoration(
                          gradient: stripGradient,
                          borderRadius:
                              BorderRadius.vertical(bottom: Radius.circular(3)),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}