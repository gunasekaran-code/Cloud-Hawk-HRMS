import 'package:flutter/material.dart';

import '../utils/responsive.dart';

/// The app's typography: **Inter** for text, **Plus Jakarta Sans** for
/// headings, sized for the screen — phones, tablets and web.
///
/// - [AppTheme] sets Inter as the base font and builds its [TextTheme] from
///   [textTheme], so every `Text` uses Inter unless it says otherwise.
/// - [responsive] (wired into `MaterialApp.builder`) swaps in the
///   [TextTheme] for the current screen size as the window changes.
/// - In widgets, use the ready-made styles: `context.typography.h1`,
///   `context.typography.body`, … or, for a one-off heading,
///   `TextStyle(fontFamily: AppTypography.heading,
///   fontSize: context.typography.headingSize(24))`.
///
/// Styles carry no colour, so they take the colour of the text around them;
/// add one with `copyWith(color: context.textStrong)`.
class AppTypography {
  AppTypography._();

  /// Text: paragraphs, labels, buttons, fields, tables.
  static const String body = 'Inter';

  /// Headings: page and card titles, dialog titles, big numbers.
  static const String heading = 'PlusJakartaSans';

  /// How much headings grow on bigger screens (phones are the base).
  static double headingScaleFor(ScreenSize size) => switch (size) {
        ScreenSize.mobile => 1.0,
        ScreenSize.tablet => 1.08,
        ScreenSize.desktop => 1.12,
      };

  /// How much text grows: a little on tablets, which are read from further
  /// away; web keeps the denser phone sizes.
  static double bodyScaleFor(ScreenSize size) => switch (size) {
        ScreenSize.mobile => 1.0,
        ScreenSize.tablet => 1.04,
        ScreenSize.desktop => 1.0,
      };

  /// The styles for [size].
  static AppTextStyles stylesFor(ScreenSize size) => AppTextStyles._(
        headingScaleFor(size),
        bodyScaleFor(size),
      );

  /// The Material [TextTheme] for [size]: display, headline and the larger
  /// title styles in Plus Jakarta Sans, everything else in Inter. No
  /// colours, so it merges onto the theme's light / dark text colours.
  static TextTheme textTheme([ScreenSize size = ScreenSize.mobile]) {
    final t = stylesFor(size);
    return TextTheme(
      displayLarge: t.display.copyWith(fontSize: t.headingSize(40)),
      displayMedium: t.display.copyWith(fontSize: t.headingSize(34)),
      displaySmall: t.display,
      headlineLarge: t.h1.copyWith(fontSize: t.headingSize(26)),
      headlineMedium: t.h1,
      headlineSmall: t.h2,
      titleLarge: t.h3,
      titleMedium: t.h4,
      titleSmall: t.label.copyWith(fontSize: t.bodySize(14)),
      bodyLarge: t.bodyLarge,
      bodyMedium: t.body,
      bodySmall: t.bodySmall,
      labelLarge: t.button,
      labelMedium: t.label,
      labelSmall: t.caption,
    );
  }

  /// Applies the [TextTheme] for the current screen size below
  /// `MaterialApp`, so text resizes when a window or tablet is resized or
  /// rotated. Use as (part of) `MaterialApp.builder`.
  static Widget responsive(BuildContext context, Widget child) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        textTheme: theme.textTheme.merge(textTheme(context.screenSize)),
      ),
      child: child,
    );
  }
}

/// Ready-made styles for one screen size; get them with
/// `context.typography`.
class AppTextStyles {
  final double _headingScale;
  final double _bodyScale;

  const AppTextStyles._(this._headingScale, this._bodyScale);

  /// [base] (the phone size) scaled for this screen, for headings.
  double headingSize(double base) => base * _headingScale;

  /// [base] (the phone size) scaled for this screen, for text.
  double bodySize(double base) => base * _bodyScale;

  TextStyle _heading(double size, FontWeight weight,
          {double height = 1.2, double letterSpacing = -0.3}) =>
      TextStyle(
        fontFamily: AppTypography.heading,
        fontSize: headingSize(size),
        fontWeight: weight,
        height: height,
        letterSpacing: letterSpacing,
      );

  TextStyle _text(double size, FontWeight weight,
          {double height = 1.45, double letterSpacing = 0}) =>
      TextStyle(
        fontFamily: AppTypography.body,
        fontSize: bodySize(size),
        fontWeight: weight,
        height: height,
        letterSpacing: letterSpacing,
      );

  // ---- Headings: Plus Jakarta Sans -------------------------------------

  /// Hero text and big welcome lines. 30 / 32 / 34.
  TextStyle get display => _heading(30, FontWeight.w800, height: 1.15, letterSpacing: -0.6);

  /// Page titles ("My Meetings"). 24 / 26 / 27.
  TextStyle get h1 => _heading(24, FontWeight.w800, letterSpacing: -0.4);

  /// Section titles. 20 / 21.6 / 22.4.
  TextStyle get h2 => _heading(20, FontWeight.w700);

  /// Card and dialog titles. 18 / 19.4 / 20.
  TextStyle get h3 => _heading(18, FontWeight.w700, letterSpacing: -0.2);

  /// Small headings, list group titles. 16 / 17.3 / 17.9.
  TextStyle get h4 => _heading(16, FontWeight.w700, height: 1.3, letterSpacing: -0.1);

  /// KPI and stat values ("12 / 12", "05:24"). 26 / 28 / 29.
  TextStyle get metric => _heading(26, FontWeight.w800, height: 1.1, letterSpacing: -0.5);

  // ---- Text: Inter -----------------------------------------------------

  /// Lead paragraphs, page subtitles. 16.
  TextStyle get bodyLarge => _text(16, FontWeight.w400, height: 1.5);

  /// Default text. 14.
  TextStyle get body => _text(14, FontWeight.w400);

  /// Secondary text, helper lines. 12.5.
  TextStyle get bodySmall => _text(12.5, FontWeight.w400, height: 1.4);

  /// Field labels, list titles. 13 semi-bold.
  TextStyle get label => _text(13, FontWeight.w600, height: 1.35);

  /// Captions, timestamps, badges. 12 medium.
  TextStyle get caption => _text(12, FontWeight.w500, height: 1.35);

  /// Small caps headers ("CASUAL LEAVE"). 11 bold, spaced.
  TextStyle get overline => _text(11, FontWeight.w700, height: 1.3, letterSpacing: 0.9);

  /// Buttons. 15 semi-bold.
  TextStyle get button => _text(15, FontWeight.w600, height: 1.2, letterSpacing: 0.1);
}

extension AppTypographyContext on BuildContext {
  /// The typography for this screen size (phone, tablet or web).
  AppTextStyles get typography => AppTypography.stylesFor(screenSize);
}
