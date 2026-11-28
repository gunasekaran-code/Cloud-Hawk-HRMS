import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// The Cloud Hawk wordmark, shown in the app bar in place of the page
/// title. Dark mode uses the white-lettered version so the cloud and
/// "Cloud" stay readable.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.height = 38});

  final double height;

  static const String asset = 'assets/images/logo_wordmark.png';
  static const String assetOnDark = 'assets/images/logo_wordmark_white.png';

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      context.isDarkMode ? assetOnDark : asset,
      height: height,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      semanticLabel: 'Cloud Hawk',
    );
  }
}
