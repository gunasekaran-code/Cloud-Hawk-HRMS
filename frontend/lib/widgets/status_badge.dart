import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

enum BadgeTone { success, warning, danger, info, neutral }
enum StatusTone { success, warning, danger, info, neutral }



class StatusBadge extends StatelessWidget {
  final String label;
  final BadgeTone tone;

  /// Filled with the tone colour and white text, instead of a tint.
  final bool solid;

  const StatusBadge({
    super.key,
    required this.label,
    this.tone = BadgeTone.neutral,
    this.solid = false,
  });

  Color _bg() {
    switch (tone) {
      case BadgeTone.success:
        return AppColors.kSuccess.withOpacity(0.12);
      case BadgeTone.warning:
        return AppColors.kWarning.withOpacity(0.12);
      case BadgeTone.danger:
        return AppColors.kDanger.withOpacity(0.12);
      case BadgeTone.info:
        return AppColors.kInfo.withOpacity(0.12);
      case BadgeTone.neutral:
        return AppColors.kBorder;
    }
  }

  Color _fg() {
    switch (tone) {
      case BadgeTone.success:
        return AppColors.kSuccess;
      case BadgeTone.warning:
        return AppColors.kWarning;
      case BadgeTone.danger:
        return AppColors.kDanger;
      case BadgeTone.info:
        return AppColors.kInfo;
      case BadgeTone.neutral:
        return AppColors.kTextMuted;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (solid) {
      // Warning's yellow is too light for white text.
      final warning = tone == BadgeTone.warning;
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: warning ? AppColors.yellow : _fg(),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: warning ? AppColors.slate800 : Colors.white,
          ),
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: _bg(), borderRadius: BorderRadius.circular(20)),
      child: Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: _fg())),
    );
  }
}
