import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'accent_card.dart';

/// A titled [AccentCard]: optional leading icon, title, a muted [subtitle]
/// run in after it, and a [trailing] widget (usually a [PillButton]) on the
/// right.
class SectionCard extends StatelessWidget {
  final String title;
  final IconData? icon;
  final Color iconColor;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;

  /// Marks the section mandatory with a gold asterisk after the title.
  final bool isRequired;

  /// Gap between the header and [child].
  final double spacing;

  const SectionCard({
    super.key,
    required this.title,
    required this.child,
    this.icon,
    this.iconColor = AppColors.ink500,
    this.subtitle,
    this.trailing,
    this.spacing = 14,
    this.isRequired = false,
  });

  @override
  Widget build(BuildContext context) {
    return AccentCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: title,
            icon: icon,
            iconColor: iconColor,
            subtitle: subtitle,
            trailing: trailing,
            isRequired: isRequired,
          ),
          SizedBox(height: spacing),
          child,
        ],
      ),
    );
  }
}

/// The header row of a [SectionCard], for cards that lay out their own.
class SectionHeader extends StatelessWidget {
  final String title;
  final IconData? icon;
  final Color iconColor;
  final String? subtitle;
  final Widget? trailing;
  final bool isRequired;

  const SectionHeader({
    super.key,
    required this.title,
    this.icon,
    this.iconColor = AppColors.ink500,
    this.subtitle,
    this.trailing,
    this.isRequired = false,
  });

  @override
  Widget build(BuildContext context) {
    final heading = Text.rich(
      TextSpan(children: [
        if (icon != null)
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Icon(icon, size: 20, color: iconColor),
            ),
          ),
        TextSpan(
          text: title,
          style: TextStyle(
            fontFamily: AppTypography.heading,
            fontSize: context.typography.headingSize(16.5),
            fontWeight: FontWeight.w700,
            letterSpacing: -0.2,
            color: context.textStrong,
          ),
        ),
        if (isRequired)
          TextSpan(
            text: ' *',
            style: TextStyle(
              fontFamily: AppTypography.heading,
              fontSize: context.typography.headingSize(16.5),
              fontWeight: FontWeight.w700,
              color: AppColors.gold600,
            ),
          ),
        if (subtitle != null)
          TextSpan(
            text: ' · $subtitle',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: context.textSubtle,
            ),
          ),
      ]),
    );

    if (trailing == null) return heading;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: heading),
        const SizedBox(width: 8),
        trailing!,
      ],
    );
  }
}

/// Small rounded link button used in card headers: "All", "View all →".
class PillButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool showArrow;

  const PillButton({
    super.key,
    required this.label,
    this.onPressed,
    this.showArrow = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = context.isDarkMode ? AppColors.ink200 : AppColors.ink500;

    return Material(
      color: (context.isDarkMode ? AppColors.ink700 : AppColors.ink100)
          .withValues(alpha: 0.8),
      borderRadius: BorderRadius.circular(99),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(99),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
              if (showArrow) ...[
                const SizedBox(width: 4),
                Icon(Icons.arrow_forward_rounded, size: 15, color: color),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
