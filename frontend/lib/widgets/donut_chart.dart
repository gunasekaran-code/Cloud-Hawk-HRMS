import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// One slice of a [DonutChart].
class DonutSegment {
  final String label;
  final double value;
  final Color color;

  const DonutSegment({
    required this.label,
    required this.value,
    required this.color,
  });
}

/// A ring chart with its share readout in the middle and a legend
/// underneath.
///
/// - Slices have rounded ends with a small gap between them, over a faint
///   track, and sweep in when the chart appears.
/// - Slices of at least [badgeMinShare] carry their percentage on a badge.
/// - The middle shows one slice's percentage, count and name: the
///   [initialIndex] slice (or the largest) until a slice or legend entry is
///   hovered or tapped.
/// - Every segment is listed in the legend with its count and share,
///   including empty ones, so the key stays the same month to month; with
///   nothing to show the ring is just the track.
class DonutChart extends StatefulWidget {
  final List<DonutSegment> segments;

  /// Largest the ring may get; it shrinks to fit narrower space.
  final double maxDiameter;

  /// Ring thickness as a fraction of the radius.
  final double thickness;

  /// Slice shown in the middle by default; null picks the largest.
  final int? initialIndex;

  /// Unit after the count in the middle, e.g. "days".
  final String unit;

  /// Smallest share that gets a percentage badge on the ring.
  final double badgeMinShare;

  const DonutChart({
    super.key,
    required this.segments,
    this.maxDiameter = 300,
    this.thickness = 0.24,
    this.initialIndex,
    this.unit = 'days',
    this.badgeMinShare = 0.1,
  });

  @override
  State<DonutChart> createState() => _DonutChartState();
}

class _DonutChartState extends State<DonutChart> {
  /// Slice under the pointer or last tapped; null falls back to the default.
  int? _active;

  double get _total =>
      widget.segments.fold<double>(0, (sum, s) => sum + s.value);

  int? get _defaultIndex {
    final i = widget.initialIndex;
    if (i != null && i < widget.segments.length && widget.segments[i].value > 0) {
      return i;
    }
    int? best;
    for (var j = 0; j < widget.segments.length; j++) {
      if (widget.segments[j].value <= 0) continue;
      if (best == null || widget.segments[j].value > widget.segments[best].value) {
        best = j;
      }
    }
    return best ?? (widget.segments.isEmpty ? null : i ?? 0);
  }

  int? get _shown => _active ?? _defaultIndex;

  static String _percent(double share) {
    final p = share * 100;
    if (p == 0 || p >= 10 || p == p.roundToDouble()) return '${p.round()}%';
    return '${p.toStringAsFixed(1)}%';
  }

  /// The slice under [local], if any, for a ring of [size].
  int? _hit(Offset local, Size size) {
    final total = _total;
    if (total <= 0) return null;
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    final d = (local - center).distance;
    final stroke = radius * widget.thickness;
    // A generous band around the ring so thin slices are easy to hit.
    if (d < radius - stroke - 12 || d > radius + 6) return null;

    var angle = math.atan2(local.dy - center.dy, local.dx - center.dx) + math.pi / 2;
    if (angle < 0) angle += math.pi * 2;
    var start = 0.0;
    for (var i = 0; i < widget.segments.length; i++) {
      final v = widget.segments[i].value;
      if (v <= 0) continue;
      final sweep = v / total * math.pi * 2;
      if (angle >= start && angle < start + sweep) return i;
      start += sweep;
    }
    return null;
  }

  void _set(int? index) {
    if (index != _active) setState(() => _active = index);
  }

  @override
  Widget build(BuildContext context) {
    final total = _total;
    final shown = _shown;
    final segment = shown == null ? null : widget.segments[shown];
    final share = segment == null || total <= 0 ? 0.0 : segment.value / total;

    final ring = LayoutBuilder(builder: (context, constraints) {
      final size = Size.square(constraints.maxWidth);
      return MouseRegion(
        onHover: (e) => _set(_hit(e.localPosition, size)),
        onExit: (_) => _set(null),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (e) {
            final i = _hit(e.localPosition, size);
            _set(i == _active ? null : i);
          },
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 1100),
            curve: Curves.easeOutCubic,
            builder: (context, progress, _) => Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(
                  painter: _DonutPainter(
                    segments: widget.segments,
                    total: total,
                    thickness: widget.thickness,
                    trackColor: context.subtleFill,
                    progress: progress,
                    active: _active,
                  ),
                ),
                if (progress > 0.85)
                  ..._badges(size, total, (progress - 0.85) / 0.15),
                _CenterReadout(
                  percent: _percent(share),
                  count: segment?.value.round() ?? 0,
                  unit: widget.unit,
                  label: total <= 0 ? 'No data yet' : segment?.label ?? '',
                  color: total <= 0 ? null : segment?.color,
                  diameter: size.width * (1 - widget.thickness * 2),
                ),
              ],
            ),
          ),
        ),
      );
    });

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          label: [
            for (final s in widget.segments)
              if (s.value > 0)
                '${s.label} ${s.value.round()}, ${_percent(s.value / total)}',
          ].join('; '),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: widget.maxDiameter),
              child: AspectRatio(aspectRatio: 1, child: ring),
            ),
          ),
        ),
        const SizedBox(height: 18),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (i, s) in widget.segments.indexed)
              _LegendChip(
                segment: s,
                percent: total <= 0 ? '0%' : _percent(s.value / total),
                selected: i == shown && total > 0,
                onHover: (inside) => _set(inside ? i : null),
                onTap: () => _set(i == _active ? null : i),
              ),
          ],
        ),
      ],
    );
  }

  /// Percentage badges sitting on the middle of each large-enough slice.
  List<Widget> _badges(Size size, double total, double opacity) {
    if (total <= 0) return const [];
    final visible = widget.segments.where((s) => s.value > 0).length;
    // One full ring: the middle already says 100%.
    if (visible < 2) return const [];

    final radius = size.shortestSide / 2;
    final ringRadius = radius - radius * widget.thickness / 2;
    final center = size.center(Offset.zero);
    final badges = <Widget>[];
    var start = -math.pi / 2;
    for (final s in widget.segments) {
      if (s.value <= 0) continue;
      final share = s.value / total;
      final sweep = share * math.pi * 2;
      if (share >= widget.badgeMinShare) {
        final mid = start + sweep / 2;
        final at = center + Offset(math.cos(mid), math.sin(mid)) * ringRadius;
        badges.add(Positioned(
          left: at.dx - 40,
          top: at.dy - 14,
          width: 80,
          height: 28,
          child: IgnorePointer(
            child: Opacity(
              opacity: opacity.clamp(0.0, 1.0),
              child: Center(child: _PercentBadge(_percent(share))),
            ),
          ),
        ));
      }
      start += sweep;
    }
    return badges;
  }
}

/// White pill with dark text, readable on any slice colour.
class _PercentBadge extends StatelessWidget {
  final String text;
  const _PercentBadge(this.text);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(99),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.14),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: AppColors.slate800,
          height: 1.1,
        ),
      ),
    );
  }
}

/// Big percentage, count and name of the slice in focus.
class _CenterReadout extends StatelessWidget {
  final String percent;
  final int count;
  final String unit;
  final String label;
  final Color? color;
  final double diameter;

  const _CenterReadout({
    required this.percent,
    required this.count,
    required this.unit,
    required this.label,
    required this.color,
    required this.diameter,
  });

  @override
  Widget build(BuildContext context) {
    final big = (diameter * 0.26).clamp(22.0, 52.0);
    return Center(
      child: SizedBox(
        width: diameter * 0.8,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          transitionBuilder: (child, anim) => FadeTransition(
            opacity: anim,
            child: ScaleTransition(
              scale: Tween(begin: 0.92, end: 1.0).animate(anim),
              child: child,
            ),
          ),
          child: Column(
            key: ValueKey('$label$percent'),
            mainAxisSize: MainAxisSize.min,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  percent,
                  style: TextStyle(
                    fontFamily: AppTypography.heading,
                    fontSize: big,
                    height: 1.05,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1,
                    color: context.textStrong,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (color != null) ...[
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: context.textBody,
                      ),
                    ),
                  ),
                ],
              ),
              if (color != null) ...[
                const SizedBox(height: 2),
                Text(
                  '$count $unit',
                  style: TextStyle(fontSize: 11.5, color: context.textSubtle),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _LegendChip extends StatelessWidget {
  final DonutSegment segment;
  final String percent;
  final bool selected;
  final ValueChanged<bool> onHover;
  final VoidCallback onTap;

  const _LegendChip({
    required this.segment,
    required this.percent,
    required this.selected,
    required this.onHover,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final empty = segment.value <= 0;
    return MouseRegion(
      onEnter: empty ? null : (_) => onHover(true),
      onExit: empty ? null : (_) => onHover(false),
      child: GestureDetector(
        onTap: empty ? null : onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            color: selected ? context.subtleFill : Colors.transparent,
            borderRadius: BorderRadius.circular(99),
            border: Border.all(
              color: selected ? context.hairline : Colors.transparent,
            ),
          ),
          child: Opacity(
            opacity: empty ? 0.5 : 1,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: segment.color,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  segment.label,
                  style: TextStyle(fontSize: 11.5, color: context.textSubtle),
                ),
                const SizedBox(width: 5),
                Text(
                  '${segment.value.round()} · $percent',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: context.textStrong,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter({
    required this.segments,
    required this.total,
    required this.thickness,
    required this.trackColor,
    required this.progress,
    required this.active,
  });

  final List<DonutSegment> segments;
  final double total;
  final double thickness;
  final Color trackColor;

  /// 0…1 while the slices sweep in.
  final double progress;

  /// Slice under the pointer; it is drawn thicker and the rest dimmed.
  final int? active;

  /// Gap between slices, in logical pixels along the ring.
  static const double _gap = 5;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.shortestSide / 2;
    final stroke = radius * thickness;
    final ringRadius = radius - stroke / 2 - 3;
    final center = size.center(Offset.zero);
    final rect = Rect.fromCircle(center: center, radius: ringRadius);

    canvas.drawCircle(
      center,
      ringRadius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = trackColor,
    );
    if (total <= 0 || progress <= 0) return;

    final visible = [for (final s in segments) if (s.value > 0) s];
    final full = math.pi * 2 * progress;

    // One slice: a closed ring, no ends to round.
    if (visible.length == 1) {
      final s = visible.first;
      canvas.drawArc(
        rect,
        -math.pi / 2,
        full,
        false,
        _paint(s.color, stroke, rounded: progress < 1),
      );
      return;
    }

    // Round caps stick out half the stroke past each end; trim the sweep by
    // that plus the gap so neighbours never touch.
    final trim = (stroke / 2 + _gap / 2) / ringRadius;
    var start = -math.pi / 2;
    for (var i = 0; i < segments.length; i++) {
      final s = segments[i];
      if (s.value <= 0) continue;
      final sweep = s.value / total * full;
      final isActive = active == i;
      final dim = active != null && !isActive;
      final paint = _paint(
        dim ? s.color.withValues(alpha: 0.35) : s.color,
        isActive ? stroke + 8 : stroke,
        rounded: true,
      );
      final drawn = sweep - trim * 2;
      if (drawn > 0) {
        canvas.drawArc(rect, start + trim, drawn, false, paint);
      } else {
        // Too thin for an arc: a dot in the middle of its share.
        final mid = start + sweep / 2;
        canvas.drawCircle(
          center + Offset(math.cos(mid), math.sin(mid)) * ringRadius,
          paint.strokeWidth / 2 * math.min(1, sweep * ringRadius / stroke + 0.4),
          Paint()..color = paint.color,
        );
      }
      start += sweep;
    }
  }

  Paint _paint(Color color, double width, {required bool rounded}) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = rounded ? StrokeCap.round : StrokeCap.butt
    ..color = color;

  @override
  bool shouldRepaint(_DonutPainter old) {
    if (old.total != total ||
        old.thickness != thickness ||
        old.trackColor != trackColor ||
        old.progress != progress ||
        old.active != active ||
        old.segments.length != segments.length) {
      return true;
    }
    for (var i = 0; i < segments.length; i++) {
      if (old.segments[i].value != segments[i].value ||
          old.segments[i].color != segments[i].color) {
        return true;
      }
    }
    return false;
  }
}
