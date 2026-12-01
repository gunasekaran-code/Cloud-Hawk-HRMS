import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'accent_card.dart';

/// The app's modal bottom sheet: themed surface with the blue-to-orange
/// strip along the top, a drag handle, an optional icon + title header with
/// a close button, and a body that scrolls when it's taller than the screen.
///
/// Docks to the bottom on phones; on tablets and web it's capped at
/// [maxWidth] and centred. Lifts above the keyboard for forms.
///
/// ```dart
/// final picked = await AppBottomSheet.show<String>(
///   context: context,
///   title: 'Choose a shift',
///   icon: Icons.schedule_rounded,
///   builder: (sheetContext) => Column(children: [
///     AppBottomSheetOption(
///       icon: Icons.wb_sunny_outlined,
///       title: 'Morning',
///       onTap: () => Navigator.pop(sheetContext, 'morning'),
///     ),
///   ]),
/// );
/// ```
class AppBottomSheet {
  AppBottomSheet._();

  /// Opens the sheet and completes with whatever the body pops with, or
  /// null when it's dismissed.
  static Future<T?> show<T>({
    required BuildContext context,
    required WidgetBuilder builder,
    String? title,
    String? subtitle,
    IconData? icon,
    bool showCloseButton = true,
    bool isDismissible = true,
    double maxWidth = 600,
    EdgeInsetsGeometry padding = const EdgeInsets.fromLTRB(20, 16, 20, 20),
  }) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: isDismissible,
      enableDrag: isDismissible,
      backgroundColor: Colors.transparent,
      elevation: 0,
      barrierColor: AppColors.ink950.withValues(alpha: 0.45),
      constraints: BoxConstraints(maxWidth: maxWidth),
      builder: (sheetContext) => AppBottomSheetFrame(
        title: title,
        subtitle: subtitle,
        icon: icon,
        showCloseButton: showCloseButton,
        padding: padding,
        child: Builder(builder: builder),
      ),
    );
  }
}

/// The sheet's look on its own, for routes that build their own sheet.
class AppBottomSheetFrame extends StatelessWidget {
  final String? title;
  final String? subtitle;
  final IconData? icon;
  final bool showCloseButton;
  final EdgeInsetsGeometry padding;
  final Widget child;

  const AppBottomSheetFrame({
    super.key,
    required this.child,
    this.title,
    this.subtitle,
    this.icon,
    this.showCloseButton = true,
    this.padding = const EdgeInsets.fromLTRB(20, 16, 20, 20),
  });

  static const double _radius = 24;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final dark = context.isDarkMode;
    final hasHeader = title != null || showCloseButton;

    return Padding(
      // Sits above the keyboard so form fields stay visible.
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: Container(
        constraints: BoxConstraints(maxHeight: media.size.height * 0.9),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: dark ? AppColors.ink900 : AppColors.kSurface,
          borderRadius:
              const BorderRadius.vertical(top: Radius.circular(_radius)),
          boxShadow: [
            BoxShadow(
              color: AppColors.ink900.withValues(alpha: dark ? 0.4 : 0.12),
              blurRadius: 24,
              offset: const Offset(0, -6),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 4,
              decoration:
                  const BoxDecoration(gradient: AccentCard.stripGradient),
            ),
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(top: 10, bottom: 4),
                decoration: BoxDecoration(
                  color: dark ? AppColors.ink700 : AppColors.ink200,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            if (hasHeader) _buildHeader(context),
            if (title != null) Divider(height: 1, color: context.hairline),
            Flexible(
              child: SingleChildScrollView(
                // The home indicator / nav bar sits under the last row.
                padding: padding.add(
                  EdgeInsets.only(bottom: media.padding.bottom),
                ),
                child: child,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final dark = context.isDarkMode;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 12, 12),
      child: Row(
        children: [
          if (icon != null) ...[
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: AppColors.ink500.withValues(alpha: dark ? 0.25 : 0.12),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(
                icon,
                size: 20,
                color: dark ? AppColors.ink200 : AppColors.ink600,
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (title != null)
                  Text(
                    title!,
                    style: TextStyle(
                      fontFamily: AppTypography.heading,
                      fontSize: context.typography.headingSize(18),
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                      color: context.textStrong,
                    ),
                  ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: TextStyle(fontSize: 13, color: context.textSubtle),
                  ),
                ],
              ],
            ),
          ),
          if (showCloseButton)
            IconButton(
              tooltip: 'Close',
              onPressed: () => Navigator.of(context).maybePop(),
              style: IconButton.styleFrom(
                backgroundColor: dark ? AppColors.ink800 : AppColors.ink50,
                foregroundColor: context.textStrong,
              ),
              icon: const Icon(Icons.close_rounded, size: 20),
            ),
        ],
      ),
    );
  }
}

/// A tappable row for pick-one sheets: tinted round icon, title and an
/// optional subtitle, e.g. "Open Camera · Take a new picture".
class AppBottomSheetOption extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;

  /// Tints the icon. Defaults to the brand orange.
  final Color accent;

  const AppBottomSheetOption({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
    this.accent = AppColors.kGold,
  });

  @override
  Widget build(BuildContext context) {
    final dark = context.isDarkMode;

    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: accent.withValues(alpha: dark ? 0.25 : 0.15),
                child: Icon(icon, color: accent),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: context.textStrong,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        style: TextStyle(fontSize: 13, color: context.textSubtle),
                      ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: context.textSubtle),
            ],
          ),
        ),
      ),
    );
  }
}
