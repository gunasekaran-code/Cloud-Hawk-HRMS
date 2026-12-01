import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Footprint of an iOS-style home-screen widget, in grid cells.
enum IosWidgetSize {
  /// One cell: a square.
  small(1, 1),

  /// Two cells across, one down.
  medium(2, 1),

  /// Two cells across, two down.
  large(2, 2);

  const IosWidgetSize(this.columns, this.rows);
  final int columns;
  final int rows;
}

/// One entry in an [IosWidgetGrid].
class IosWidgetTile {
  final IosWidgetSize size;
  final Widget child;

  const IosWidgetTile({this.size = IosWidgetSize.small, required this.child});
}

/// Lays out [tiles] like the iPhone / iPad home screen: square cells whose
/// count follows the available width — 2 across on phones, 4 on tablets and
/// up to 6 on the web — with small, medium and large widgets spanning one,
/// two or four cells.
///
/// Tiles fill the grid in order, each taking the first free spot that fits,
/// so a later small widget can drop into a gap left by a wider one.
class IosWidgetGrid extends StatelessWidget {
  const IosWidgetGrid({
    super.key,
    required this.tiles,
    this.spacing = 14,
    this.minCellExtent = 140,
    this.maxColumns = 6,
  });

  final List<IosWidgetTile> tiles;

  /// Gap between cells, both across and down.
  final double spacing;

  /// Narrowest a cell may get before a column is dropped.
  final double minCellExtent;
  final int maxColumns;

  /// Cells across for [width]: always even, so medium and large widgets
  /// line up with the small ones, and never fewer than 2.
  static int columnsFor(
    double width, {
    double spacing = 14,
    double minCellExtent = 140,
    int maxColumns = 6,
  }) {
    final fit = ((width + spacing) / (minCellExtent + spacing)).floor();
    final even = fit - fit % 2;
    return even.clamp(2, math.max(2, maxColumns));
  }

  @override
  Widget build(BuildContext context) {
    if (tiles.isEmpty) return const SizedBox.shrink();

    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      final columns = columnsFor(
        width,
        spacing: spacing,
        minCellExtent: minCellExtent,
        maxColumns: maxColumns,
      );
      final cell = (width - spacing * (columns - 1)) / columns;

      final occupied = <List<bool>>[];
      bool isFree(int row, int col, IosWidgetSize size) {
        for (var r = row; r < row + size.rows; r++) {
          if (r >= occupied.length) continue;
          for (var c = col; c < col + size.columns; c++) {
            if (occupied[r][c]) return false;
          }
        }
        return true;
      }

      final placed = <Widget>[];
      for (final tile in tiles) {
        final size = tile.size;
        var row = 0, col = 0;
        search:
        for (row = 0;; row++) {
          for (col = 0; col + size.columns <= columns; col++) {
            if (isFree(row, col, size)) break search;
          }
        }
        while (occupied.length < row + size.rows) {
          occupied.add(List.filled(columns, false));
        }
        for (var r = row; r < row + size.rows; r++) {
          for (var c = col; c < col + size.columns; c++) {
            occupied[r][c] = true;
          }
        }

        placed.add(Positioned(
          left: col * (cell + spacing),
          top: row * (cell + spacing),
          width: cell * size.columns + spacing * (size.columns - 1),
          height: cell * size.rows + spacing * (size.rows - 1),
          child: tile.child,
        ));
      }

      final rows = occupied.length;
      return SizedBox(
        height: rows * cell + (rows - 1) * spacing,
        child: Stack(children: placed),
      );
    });
  }
}

/// The surface of an iOS-style widget: continuous (squircle) corners, a
/// solid card colour or a [gradient], and a soft press-to-shrink response
/// instead of a ripple.
///
/// With a [gradient], text and icons inside default to white.
class IosWidgetCard extends StatefulWidget {
  const IosWidgetCard({
    super.key,
    required this.child,
    this.gradient,
    this.onTap,
    this.padding = const EdgeInsets.all(14),
    this.radius = 24,
  });

  final Widget child;
  final Gradient? gradient;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final double radius;

  /// Card colour for widgets without a gradient.
  static Color surfaceOf(BuildContext context) =>
      context.isDarkMode ? AppColors.ink900 : Colors.white;

  @override
  State<IosWidgetCard> createState() => _IosWidgetCardState();
}

class _IosWidgetCardState extends State<IosWidgetCard> {
  bool _pressed = false;
  bool _hovered = false;

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final dark = context.isDarkMode;
    final tinted = widget.gradient != null;
    final shape = RoundedSuperellipseBorder(
      borderRadius: BorderRadius.circular(widget.radius),
      side: tinted
          ? BorderSide.none
          : BorderSide(
              color: dark
                  ? Colors.white.withValues(alpha: 0.08)
                  : AppColors.ink900.withValues(alpha: 0.04),
            ),
    );

    Widget card = DecoratedBox(
      decoration: ShapeDecoration(
        shape: shape,
        color: tinted ? null : IosWidgetCard.surfaceOf(context),
        gradient: widget.gradient,
        shadows: [
          BoxShadow(
            color: AppColors.ink900.withValues(
              alpha: dark ? 0.35 : (_hovered ? 0.12 : 0.07),
            ),
            blurRadius: _hovered ? 28 : 18,
            offset: Offset(0, _hovered ? 10 : 6),
          ),
        ],
      ),
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: shape),
        child: Padding(
          padding: widget.padding,
          child: tinted
              ? IconTheme.merge(
                  data: const IconThemeData(color: Colors.white),
                  child: DefaultTextStyle.merge(
                    style: const TextStyle(color: Colors.white),
                    child: widget.child,
                  ),
                )
              : widget.child,
        ),
      ),
    );

    if (widget.onTap == null) return card;

    card = AnimatedScale(
      scale: _pressed ? 0.96 : (_hovered ? 1.015 : 1),
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      child: card,
    );

    return Semantics(
      button: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _setPressed(true),
          onTapUp: (_) => _setPressed(false),
          onTapCancel: () => _setPressed(false),
          onTap: widget.onTap,
          child: card,
        ),
      ),
    );
  }
}

/// The small header iOS widgets open with: a tinted glyph and a short
/// title in the widget's accent colour.
class IosWidgetHeader extends StatelessWidget {
  const IosWidgetHeader({
    super.key,
    required this.title,
    required this.icon,
    required this.accent,
    this.trailing,
  });

  final String title;
  final IconData icon;
  final Color accent;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 16, color: accent),
        const SizedBox(width: 5),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.1,
              color: accent,
            ),
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

/// A big headline figure that shrinks rather than wraps when space is short.
class IosWidgetValue extends StatelessWidget {
  const IosWidgetValue(
    this.value, {
    super.key,
    this.size = 32,
    this.color,
  });

  final String value;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(
        value,
        maxLines: 1,
        style: TextStyle(
          fontFamily: AppTypography.heading,
          fontSize: size,
          height: 1.05,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.8,
          fontFeatures: const [FontFeature.tabularFigures()],
          color: color ?? DefaultTextStyle.of(context).style.color,
        ),
      ),
    );
  }
}

/// A small widget for one figure: header, value at the bottom, caption
/// under it, and optionally a progress bar — like iOS's Screen Time or
/// Reminders widgets.
class IosStatWidget extends StatelessWidget {
  const IosStatWidget({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.accent,
    this.caption,
    this.progress,
    this.gradient,
    this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color accent;
  final String? caption;

  /// 0–1, drawn as a bar under the value.
  final double? progress;

  /// Fills the widget with colour; text turns white.
  final Gradient? gradient;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tinted = gradient != null;
    final strong = tinted ? Colors.white : context.textStrong;
    final subtle =
        tinted ? Colors.white.withValues(alpha: 0.82) : context.textSubtle;

    return IosWidgetCard(
      gradient: gradient,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          IosWidgetHeader(
            title: label,
            icon: icon,
            accent: tinted ? Colors.white : accent,
          ),
          const Spacer(),
          IosWidgetValue(value, color: strong),
          if (caption != null) ...[
            const SizedBox(height: 3),
            Text(
              caption!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: subtle,
              ),
            ),
          ],
          if (progress != null) ...[
            const SizedBox(height: 8),
            IosProgressBar(
              value: progress!,
              color: tinted ? Colors.white : accent,
              track: tinted
                  ? Colors.white.withValues(alpha: 0.28)
                  : accent.withValues(alpha: context.isDarkMode ? 0.22 : 0.14),
            ),
          ],
        ],
      ),
    );
  }
}

/// A thick rounded progress bar.
class IosProgressBar extends StatelessWidget {
  const IosProgressBar({
    super.key,
    required this.value,
    required this.color,
    required this.track,
    this.height = 7,
  });

  final double value;
  final Color color;
  final Color track;
  final double height;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: LinearProgressIndicator(
        value: value.clamp(0.0, 1.0),
        minHeight: height,
        color: color,
        backgroundColor: track,
      ),
    );
  }
}

/// An Activity-style ring: a round-capped arc over a faint track, with
/// [child] in the middle. Sizes itself to the smaller side it is given.
class IosRing extends StatelessWidget {
  const IosRing({
    super.key,
    required this.value,
    required this.color,
    this.strokeWidth = 10,
    this.child,
  });

  /// 0–1.
  final double value;
  final Color color;
  final double strokeWidth;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final side = math.min(constraints.maxWidth, constraints.maxHeight);
      return Center(
        child: SizedBox.square(
          dimension: side,
          child: CustomPaint(
            painter: _RingPainter(
              value: value.clamp(0.0, 1.0),
              color: color,
              track: color.withValues(alpha: context.isDarkMode ? 0.25 : 0.16),
              strokeWidth: strokeWidth,
            ),
            child: Center(
              child: Padding(
                padding: EdgeInsets.all(strokeWidth + 2),
                child: child,
              ),
            ),
          ),
        ),
      );
    });
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.value,
    required this.color,
    required this.track,
    required this.strokeWidth,
  });

  final double value;
  final Color color;
  final Color track;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(strokeWidth / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(rect, 0, math.pi * 2, false, paint..color = track);
    if (value > 0) {
      canvas.drawArc(
        rect,
        -math.pi / 2,
        math.pi * 2 * value,
        false,
        paint..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value ||
      old.color != color ||
      old.track != track ||
      old.strokeWidth != strokeWidth;
}
