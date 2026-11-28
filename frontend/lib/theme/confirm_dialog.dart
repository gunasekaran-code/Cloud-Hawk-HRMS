import 'package:flutter/material.dart';

import '../widgets/app_dialog.dart';
import 'app_theme.dart';

/// A yes / no question in the app's [AppDialog]: slides up from the bottom,
/// a bottom card on phones and a centred card on tablets and web.
///
/// Completes with true when confirmed, false for Cancel, null when
/// dismissed.
class AppConfirmDialog {
  AppConfirmDialog._();

  static Future<bool?> show({
    required BuildContext context,
    required String title,
    required String message,
    String cancelLabel = 'Cancel',
    String confirmLabel = 'Delete',
    Color confirmButtonColor = AppColors.kDanger,

    /// Shown beside the title; defaults to a warning sign for red (danger)
    /// confirmations and a question mark otherwise.
    IconData? icon,
  }) {
    final danger = confirmButtonColor == AppColors.kDanger;
    return AppDialog.show<bool>(
      context: context,
      title: title,
      message: message,
      icon: icon ??
          (danger ? Icons.warning_amber_rounded : Icons.help_outline_rounded),
      iconColor: danger ? AppColors.kDanger : null,
      builder: (dialogContext) => AppDialogActions(
        cancelLabel: cancelLabel,
        confirmLabel: confirmLabel,
        confirmColor: confirmButtonColor,
        onCancel: () => Navigator.pop(dialogContext, false),
        onConfirm: () => Navigator.pop(dialogContext, true),
      ),
    );
  }
}
