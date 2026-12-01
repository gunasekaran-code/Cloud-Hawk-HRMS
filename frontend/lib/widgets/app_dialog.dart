import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'accent_card.dart';

/// The app's dialog: an [AccentCard] (blue-to-orange strip on top) that
/// slides up from the bottom of the screen.
///
/// - **Phones:** a full-width card at the bottom, above the gesture bar and
///   the keyboard.
/// - **Tablets and web:** a centred card, at most [maxWidth] wide.
///
/// The header (icon, title, close button) and [message] are optional; the
/// [builder] gives the body, which scrolls when taller than the screen. Use
/// [AppDialogActions] for the usual Cancel / confirm buttons.
///
/// ```dart
/// final ok = await AppDialog.show<bool>(
///   context: context,
///   title: 'Withdraw this claim?',
///   icon: Icons.receipt_long_rounded,
///   message: 'This cannot be undone.',
///   builder: (context) => AppDialogActions(
///     confirmLabel: 'Withdraw',
///     destructive: true,
///     onConfirm: () => Navigator.pop(context, true),
///   ),
/// );
/// ```
class AppDialog {
  AppDialog._();

  /// Phones (narrower than this) get the bottom card.
  static const double _sheetBelow = 600;

  static Future<T?> show<T>({
    required BuildContext context,
    required WidgetBuilder builder,
    String? title,
    String? message,
    IconData? icon,
    Color? iconColor,
    bool showCloseButton = true,
    bool barrierDismissible = true,
    double maxWidth = 480,
  }) {
    return showGeneralDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      barrierLabel: 'Dismiss',
      barrierColor: AppColors.ink950.withValues(alpha: 0.45),
      transitionDuration: const Duration(milliseconds: 340),
      pageBuilder: (dialogContext, _, __) => _DialogLayout(
        maxWidth: maxWidth,
        child: _DialogCard(
          title: title,
          message: message,
          icon: icon,
          iconColor: iconColor,
          showCloseButton: showCloseButton,
          child: Builder(builder: builder),
        ),
      ),
      transitionBuilder: (context, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        final phone = MediaQuery.sizeOf(context).width < _sheetBelow;
        // Phones: the whole way up from below the screen. Larger screens:
        // a shorter rise into the centre, with a fade.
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
}

/// Bottom card on phones, centred card elsewhere; keeps clear of the
/// keyboard and the system bars.
class _DialogLayout extends StatelessWidget {
  final double maxWidth;
  final Widget child;

  const _DialogLayout({required this.maxWidth, required this.child});

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final phone = media.size.width < AppDialog._sheetBelow;
    final keyboard = media.viewInsets.bottom;

    return SafeArea(
      bottom: keyboard == 0,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          phone ? 10 : 24,
          16,
          phone ? 10 : 24,
          (phone ? 10 : 24) + keyboard,
        ),
        child: Align(
          alignment: phone ? Alignment.bottomCenter : Alignment.center,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: phone ? 640 : maxWidth),
            child: Material(type: MaterialType.transparency, child: child),
          ),
        ),
      ),
    );
  }
}

class _DialogCard extends StatelessWidget {
  final String? title;
  final String? message;
  final IconData? icon;
  final Color? iconColor;
  final bool showCloseButton;
  final Widget child;

  const _DialogCard({
    required this.child,
    this.title,
    this.message,
    this.icon,
    this.iconColor,
    this.showCloseButton = true,
  });

  @override
  Widget build(BuildContext context) {
    final dark = context.isDarkMode;
    final accent = iconColor ?? (dark ? AppColors.ink200 : AppColors.ink600);
    final hasHeader = title != null || icon != null || showCloseButton;

    // AccentCard's surface is slightly see-through (made for cards on the
    // page background); a dialog must hide the page behind it completely.
    return DecoratedBox(
      decoration: BoxDecoration(
        color: dark ? AppColors.ink900 : AppColors.kSurface,
        borderRadius: BorderRadius.circular(24),
      ),
      child: AccentCard(
        // Solid card: the dialog sits over a dimmed page, where frosted glass
        // would read as grey.
        isGlass: false,
        radius: 24,
        padding: EdgeInsets.zero,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (hasHeader)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (icon != null) ...[
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: dark ? 0.18 : 0.10),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(icon, size: 22, color: accent),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(top: icon != null ? 9 : 2),
                        child: title == null
                            ? const SizedBox.shrink()
                            : Text(
                                title!,
                                style: TextStyle(
                                  fontFamily: AppTypography.heading,
                                  fontSize: context.typography.headingSize(19),
                                  height: 1.25,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.2,
                                  color: context.textStrong,
                                ),
                              ),
                      ),
                    ),
                    if (showCloseButton)
                      IconButton(
                        tooltip: 'Close',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: Icon(Icons.close_rounded,
                            color: context.textSubtle),
                      ),
                  ],
                ),
              if (message != null) ...[
                SizedBox(height: hasHeader ? 12 : 0),
                Text(
                  message!,
                  style: TextStyle(
                      fontSize: 14.5, height: 1.45, color: context.textBody),
                ),
              ],
              SizedBox(height: hasHeader || message != null ? 16 : 0),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

/// Cancel (outlined) and a confirm button side by side, full width. The
/// confirm button is navy, or red when [destructive]; it is disabled while
/// [onConfirm] is null.
class AppDialogActions extends StatelessWidget {
  final String cancelLabel;
  final String confirmLabel;
  final VoidCallback? onConfirm;

  /// Defaults to closing the dialog with no result.
  final VoidCallback? onCancel;
  final bool destructive;

  /// Overrides the confirm button colour.
  final Color? confirmColor;

  const AppDialogActions({
    super.key,
    required this.confirmLabel,
    required this.onConfirm,
    this.cancelLabel = 'Cancel',
    this.onCancel,
    this.destructive = false,
    this.confirmColor,
  });

  @override
  Widget build(BuildContext context) {
    final color =
        confirmColor ?? (destructive ? AppColors.kDanger : AppColors.ink600);
    final shape =
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));

    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: shape,
              foregroundColor: context.textStrong,
              side: BorderSide(color: context.hairline),
            ),
            onPressed: onCancel ?? () => Navigator.of(context).pop(),
            child: Text(cancelLabel,
                style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: color,
              foregroundColor: Colors.white,
              disabledBackgroundColor: color.withValues(alpha: 0.35),
              disabledForegroundColor: Colors.white.withValues(alpha: 0.85),
              elevation: 0,
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: shape,
            ),
            onPressed: onConfirm,
            child: Text(
              confirmLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ],
    );
  }
}
