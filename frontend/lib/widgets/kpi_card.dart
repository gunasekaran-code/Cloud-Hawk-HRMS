import 'dart:math' as math;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../utils/responsive.dart';
import 'accent_card.dart';

/// Which way a KPI moved since the period it's compared against.
enum KpiTrend { up, down, flat }

/// A dashboard KPI tile: accent icon, headline value, label, and optionally a
/// trend pill, a sparkline or progress bar, and a caption.
///
/// Sits on the shared glass background like the other cards — translucent
/// white in light mode, deep ink in dark — with a soft glow of [accent] in
/// the corner. Drop several into a [ResponsiveStatGrid]; the card grows to
/// the row's height and keeps its footer at the bottom.
///
/// ```dart
/// KpiCard(
///   label: 'Present Today',
///   value: '182',
///   icon: Icons.how_to_reg_rounded,
///   accent: AppColors.emerald,
///   delta: '+4.2%',
///   trend: KpiTrend.up,
///   caption: 'vs yesterday',
///   sparkline: const [160, 171, 168, 175, 182],
/// )
/// ```
class KpiCard extends StatefulWidget {
  final String label;
  final String value;
  final IconData icon;

  /// Colours the icon tile, corner glow, sparkline and progress bar.
  final Color accent;

  /// Change shown in the trend pill, e.g. "+12%". No pill when null.
  final String? delta;
  final KpiTrend trend;

  /// Whether a rise is good news. Set false for metrics like attrition or
  /// late check-ins, so "up" shows red and "down" shows green.
  final bool upIsGood;

  /// Small muted line at the bottom, e.g. "vs last month".
  final String? caption;

  /// Recent values, oldest first, drawn as a trend line. Needs at least two.
  final List<double>? sparkline;

  /// 0–1, drawn as a bar under the value — for rates against a target.
  /// Ignored when [sparkline] is given.
  final double? progress;

  /// Shows placeholder bars instead of the value while data loads.
  final bool loading;

  final VoidCallback? onTap;

  /// A shorter tile on an [AccentCard]: tinted icon on the left, uppercase
  /// label over the value. Shows only [label], [value], [icon] and [accent].
  final bool compact;

  const KpiCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.accent = AppColors.kGold,
    this.delta,
    this.trend = KpiTrend.flat,
    this.upIsGood = true,
    this.caption,
    this.sparkline,
    this.progress,
    this.loading = false,
    this.onTap,
    this.compact = false,
  }) : _isAction = false;

  /// A shortcut tile in the [compact] style — tinted icon and a title, no
  /// value — e.g. the dashboard's quick actions.
  const KpiCard.action({
    super.key,
    required this.label,
    required this.icon,
    required VoidCallback this.onTap,
    this.accent = AppColors.kGold,
  })  : value = '',
        delta = null,
        trend = KpiTrend.flat,
        upIsGood = true,
        caption = null,
        sparkline = null,
        progress = null,
        loading = false,
        compact = true,
        _isAction = true;

  /// Shows [label] as the tile's title instead of a label over a value.
  final bool _isAction;

  @override
  State<KpiCard> createState() => _KpiCardState();
}

class _KpiCardState extends State<KpiCard> {
  static const double _radius = 20;

  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    if (widget.compact) return _buildCompact(context);

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = widget.accent;
    // Only tappable cards lift, so the hover reads as "this opens something".
    final lifted = _hovered && widget.onTap != null;

    final surface =
        isDark ? AppColors.ink900.withValues(alpha: 0.72) : AppColors.kGlass;
    final border = lifted
        ? accent.withValues(alpha: 0.45)
        : isDark
            ? AppColors.kPanelDarkBorder
            : AppColors.kGlassBorder;

    return Semantics(
      container: true,
      button: widget.onTap != null,
      label: [
        widget.label,
        if (!widget.loading) widget.value,
        if (widget.delta != null) widget.delta!,
      ].join(', '),
      excludeSemantics: true,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          transform: Matrix4.translationValues(0, lifted ? -3 : 0, 0),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(_radius),
            border: Border.all(color: border, width: 1.2),
            boxShadow: [
              BoxShadow(
                color: (lifted ? accent : AppColors.ink900)
                    .withValues(alpha: lifted ? 0.18 : (isDark ? 0.25 : 0.06)),
                blurRadius: lifted ? 28 : 18,
                offset: Offset(0, lifted ? 12 : 8),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(_radius),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: widget.onTap,
                splashColor: accent.withValues(alpha: 0.10),
                highlightColor: accent.withValues(alpha: 0.05),
                // Passthrough so the card fills a stretched grid row but
                // still sizes to its content in a plain list.
                child: Stack(
                  fit: StackFit.passthrough,
                  children: [
                    Positioned(
                      top: -40,
                      right: -40,
                      child: IgnorePointer(
                        child: Container(
                          width: 130,
                          height: 130,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(colors: [
                              accent.withValues(alpha: isDark ? 0.24 : 0.16),
                              accent.withValues(alpha: 0),
                            ]),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: _buildContent(isDark),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCompact(BuildContext context) {
    final accent = widget.accent;
    // Steps up a size on tablets and again on web, where the tiles get wider.
    // Keyed to the screen, not the tile: the grid measures rows with
    // IntrinsicHeight, which a LayoutBuilder here can't answer.
    final iconBox = responsiveValue<double>(
      context,
      mobile: 46,
      tablet: 50,
      desktop: 54,
    );
    final labelSize = responsiveValue<double>(
      context,
      mobile: 10.5,
      tablet: 11,
      desktop: 11.5,
    );
    final valueSize = responsiveValue<double>(
      context,
      mobile: 20,
      tablet: 22,
      desktop: 24,
    );
    final gap = responsiveValue<double>(
      context,
      mobile: 12,
      tablet: 14,
      desktop: 16,
    );
    final titleSize = responsiveValue<double>(
      context,
      mobile: 15,
      tablet: 16,
      desktop: 17,
    );
    final padding = responsiveValue<EdgeInsets>(
      context,
      mobile: const EdgeInsets.fromLTRB(14, 16, 12, 14),
      tablet: const EdgeInsets.fromLTRB(16, 18, 14, 16),
      desktop: const EdgeInsets.fromLTRB(18, 20, 16, 18),
    );

    return Semantics(
      container: true,
      button: widget.onTap != null,
      label: [
        widget.label,
        if (!widget.loading && !widget._isAction) widget.value,
      ].join(', '),
      excludeSemantics: true,
      child: AccentCard(
        onTap: widget.onTap,
        radius: 18,
        padding: padding,
        child: Row(
          children: [
            Container(
              width: iconBox,
              height: iconBox,
              decoration: BoxDecoration(
                color:
                    accent.withValues(alpha: context.isDarkMode ? 0.2 : 0.12),
                borderRadius: BorderRadius.circular(iconBox * 0.26),
              ),
              child: Icon(widget.icon, color: accent, size: iconBox * 0.5),
            ),
            SizedBox(width: gap),
            Expanded(
              child: widget._isAction
                  ? Text(
                      widget.label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: titleSize,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                        color: context.textStrong,
                      ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.label.toUpperCase(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: labelSize,
                            height: 1.35,
                            fontWeight: FontWeight.w500,
                            letterSpacing: 0.3,
                            color: context.textSubtle,
                          ),
                        ),
                        const SizedBox(height: 3),
                        if (widget.loading)
                          _placeholderBar(context.isDarkMode,
                              width: 56, height: valueSize)
                        else
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              widget.value,
                              maxLines: 1,
                              style: TextStyle(
                                fontFamily: AppTypography.heading,
                                fontSize: valueSize,
                                height: 1.15,
                                fontWeight: FontWeight.w800,
                                color: context.textStrong,
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(bool isDark) {
    final valueColor = isDark ? AppColors.kTextOnDark : AppColors.ink800;
    final mutedColor =
        isDark ? AppColors.kTextOnDarkMuted : AppColors.kTextMuted;
    final sparkline = widget.sparkline;
    final hasSparkline = sparkline != null && sparkline.length >= 2;
    final hasProgress = !hasSparkline && widget.progress != null;

    final footer = <Widget>[
      if (hasSparkline && !widget.loading) ...[
        const SizedBox(height: 14),
        SizedBox(
          height: 36,
          width: double.infinity,
          child: CustomPaint(
            painter: _SparklinePainter(
              values: sparkline,
              color: widget.accent,
              dotFill: isDark ? AppColors.ink900 : Colors.white,
            ),
          ),
        ),
      ],
      if (hasProgress && !widget.loading) ...[
        const SizedBox(height: 14),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(
            value: widget.progress!.clamp(0.0, 1.0),
            minHeight: 6,
            color: widget.accent,
            backgroundColor: widget.accent.withValues(alpha: 0.14),
          ),
        ),
      ],
      if (widget.caption != null) ...[
        const SizedBox(height: 8),
        Text(
          widget.caption!,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            color: mutedColor.withValues(alpha: 0.85),
          ),
        ),
      ],
    ];

    // Two groups pushed apart, so in a stretched grid row the spare height
    // lands between the value and the footer rather than under the footer.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _buildIconTile(),
                if (widget.delta != null && !widget.loading) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: _buildTrendPill(isDark),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 16),
            if (widget.loading) ...[
              _placeholderBar(isDark, width: 96, height: 24),
              const SizedBox(height: 8),
              _placeholderBar(isDark, width: 64, height: 11),
            ] else ...[
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  widget.value,
                  maxLines: 1,
                  style: TextStyle(
                    fontFamily: AppTypography.heading,
                    fontSize: context.typography.headingSize(26),
                    height: 1.1,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.6,
                    color: valueColor,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: mutedColor,
                ),
              ),
            ],
          ],
        ),
        if (footer.isNotEmpty)
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: footer,
          ),
      ],
    );
  }

  Widget _buildIconTile() {
    final accent = widget.accent;
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(13),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [accent, Color.lerp(accent, Colors.black, 0.22)!],
        ),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.35),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Icon(widget.icon, color: Colors.white, size: 22),
    );
  }

  Widget _buildTrendPill(bool isDark) {
    final good = switch (widget.trend) {
      KpiTrend.up => widget.upIsGood,
      KpiTrend.down => !widget.upIsGood,
      KpiTrend.flat => null,
    };
    final color = switch (good) {
      true => AppColors.emerald,
      false => AppColors.rose,
      null => isDark ? AppColors.ink300 : AppColors.ink500,
    };
    final icon = switch (widget.trend) {
      KpiTrend.up => Icons.trending_up_rounded,
      KpiTrend.down => Icons.trending_down_rounded,
      KpiTrend.flat => Icons.trending_flat_rounded,
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.18 : 0.12),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Text(
            widget.delta!,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _placeholderBar(bool isDark,
      {required double width, required double height}) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: isDark ? AppColors.ink800 : AppColors.ink100,
        borderRadius: BorderRadius.circular(6),
      ),
    );
  }
}

/// Smoothed trend line with a fading fill and a dot on the latest value.
class _SparklinePainter extends CustomPainter {
  _SparklinePainter({
    required this.values,
    required this.color,
    required this.dotFill,
  });

  final List<double> values;
  final Color color;
  final Color dotFill;

  @override
  void paint(Canvas canvas, Size size) {
    final lo = values.reduce(math.min);
    final hi = values.reduce(math.max);
    final span = hi - lo == 0 ? 1.0 : hi - lo;

    // Keeps the stroke and the end dot inside the box.
    const pad = 4.0;
    final w = size.width - pad * 2;
    final h = size.height - pad * 2;
    final dx = w / (values.length - 1);
    final points = [
      for (var i = 0; i < values.length; i++)
        Offset(pad + i * dx, pad + h - (values[i] - lo) / span * h),
    ];

    final line = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      final prev = points[i - 1];
      final p = points[i];
      final midX = (prev.dx + p.dx) / 2;
      line.cubicTo(midX, prev.dy, midX, p.dy, p.dx, p.dy);
    }

    final fill = Path.from(line)
      ..lineTo(points.last.dx, size.height)
      ..lineTo(points.first.dx, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.28), color.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );

    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    canvas.drawCircle(points.last, 3.5, Paint()..color = dotFill);
    canvas.drawCircle(
      points.last,
      3.5,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_SparklinePainter old) =>
      old.color != color ||
      old.dotFill != dotFill ||
      !listEquals(old.values, values);
}
