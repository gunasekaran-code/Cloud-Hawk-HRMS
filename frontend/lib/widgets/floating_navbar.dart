import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import '../routes/app_routes.dart';
import '../theme/app_theme.dart';

class _NavItem {
  final String label;
  final String shortLabel;
  final IconData icon;
  final IconData activeIcon;
  final String route;

  const _NavItem({
    required this.label,
    required this.shortLabel,
    required this.icon,
    required this.activeIcon,
    required this.route,
  });
}

const List<_NavItem> _navItems = [
  _NavItem(
    label: 'Dashboard',
    shortLabel: 'Dashboard',
    icon: Icons.home_outlined,
    activeIcon: Icons.home_rounded,
    route: AppRoutes.dashboard,
  ),
  _NavItem(
    label: 'Mark attendance',
    shortLabel: 'Attendance',
    icon: Icons.fingerprint_rounded,
    activeIcon: Icons.fingerprint_rounded,
    route: AppRoutes.markAttendance,
  ),
  _NavItem(
    label: 'Meetings',
    shortLabel: 'Meetings',
    icon: Icons.videocam_outlined,
    activeIcon: Icons.videocam_rounded,
    route: AppRoutes.myMeetings,
  ),
  _NavItem(
    label: 'Payslip',
    shortLabel: 'Payslip',
    icon: Icons.receipt_long_outlined,
    activeIcon: Icons.receipt_long_rounded,
    route: AppRoutes.payslip,
  ),
  _NavItem(
    label: 'Profile',
    shortLabel: 'Profile',
    icon: Icons.account_circle_outlined,
    activeIcon: Icons.account_circle_rounded,
    route: AppRoutes.profile,
  ),
];

/// Floating iOS 26 App Store–style Liquid Glass pill nav bar.
/// Supports both tap-to-glide and smooth left-to-right liquid swipe.
class FloatingNavBar extends StatefulWidget {
  final String currentRoute;
  final ValueChanged<String> onTabSelected;

  /// If true, triggers [onTabSelected] live as the finger crosses each tab.
  /// Leave false when using Navigator routes to switch cleanly on release.
  final bool switchWhileDragging;

  const FloatingNavBar({
    super.key,
    required this.currentRoute,
    required this.onTabSelected,
    this.switchWhileDragging = false,
  });

  static const double _height = 66;
  static const double _radius = 33;
  static const double _hPadding = 6;
  static const EdgeInsets _margin = EdgeInsets.fromLTRB(16, 8, 16, 14);

  /// Full height the bar takes at the bottom of the screen, margins and the
  /// system gesture area included.
  static double occupiedHeight(BuildContext context) =>
      _margin.top +
      _height +
      math.max(MediaQuery.paddingOf(context).bottom, _margin.bottom);

  @override
  State<FloatingNavBar> createState() => _FloatingNavBarState();
}

class _FloatingNavBarState extends State<FloatingNavBar>
    with TickerProviderStateMixin {
  late final AnimationController _pillPos;
  late final AnimationController _liftCtrl;

  bool _isDragging = false;
  double _dragVelocity = 0.0;
  int _lastHapticIndex = -1;

  static const _spring = SpringDescription(
    mass: 1.0,
    stiffness: 340.0,
    damping: 25.0,
  );

  int get _currentIndex =>
      _navItems.indexWhere((i) => i.route == widget.currentRoute);

  @override
  void initState() {
    super.initState();
    final initial = _currentIndex >= 0 ? _currentIndex.toDouble() : 0.0;
    _lastHapticIndex = _currentIndex;
    _pillPos = AnimationController.unbounded(vsync: this, value: initial);
    _liftCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      reverseDuration: const Duration(milliseconds: 280),
    );
  }

  @override
  void didUpdateWidget(covariant FloatingNavBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentRoute != widget.currentRoute && !_isDragging) {
      final target = _currentIndex;
      if (target >= 0) {
        _springTo(target.toDouble());
        _lastHapticIndex = target;
      }
    }
  }

  @override
  void dispose() {
    _pillPos.dispose();
    _liftCtrl.dispose();
    super.dispose();
  }

  void _springTo(double target, {double velocity = 0.0}) {
    final simulation = SpringSimulation(
      _spring,
      _pillPos.value,
      target,
      velocity,
    );
    _pillPos.animateWith(simulation);
  }

  double _dxToIndex(double localDx, double innerWidth) {
    final slotWidth = innerWidth / _navItems.length;
    final raw = ((localDx - FloatingNavBar._hPadding) / slotWidth) - 0.5;
    final maxIdx = (_navItems.length - 1).toDouble();

    // Gentle rubber-band resistance past the first/last tab
    if (raw < 0) return raw * 0.25;
    if (raw > maxIdx) return maxIdx + (raw - maxIdx) * 0.25;
    return raw;
  }

  void _onDragStart(DragStartDetails details, double innerWidth) {
    _pillPos.stop();
    setState(() {
      _isDragging = true;
      _dragVelocity = 0.0;
    });
    _liftCtrl.forward();
    _updateDrag(details.localPosition.dx, innerWidth, deltaDx: 0);
  }

  void _onDragUpdate(DragUpdateDetails details, double innerWidth) {
    _updateDrag(
      details.localPosition.dx,
      innerWidth,
      deltaDx: details.delta.dx,
    );
  }

  void _updateDrag(double localDx, double innerWidth, {required double deltaDx}) {
    final nextPos = _dxToIndex(localDx, innerWidth);
    _pillPos.value = nextPos;
    _dragVelocity = lerpDouble(_dragVelocity, deltaDx * 24, 0.35) ?? 0.0;

    final snapped = nextPos.round().clamp(0, _navItems.length - 1);
    if (snapped != _lastHapticIndex) {
      _lastHapticIndex = snapped;
      HapticFeedback.selectionClick();
      if (widget.switchWhileDragging) {
        widget.onTabSelected(_navItems[snapped].route);
      }
    }
  }

  void _onDragEnd(DragEndDetails details, double innerWidth) {
    final slotWidth = innerWidth / _navItems.length;
    final target = _pillPos.value.round().clamp(0, _navItems.length - 1);
    final velocityInTabs = (details.primaryVelocity ?? 0.0) / slotWidth;

    setState(() {
      _isDragging = false;
      _dragVelocity = 0.0;
    });
    _liftCtrl.reverse();
    _springTo(target.toDouble(), velocity: velocityInTabs.clamp(-6.0, 6.0));

    if (_navItems[target].route != widget.currentRoute) {
      HapticFeedback.selectionClick();
      widget.onTabSelected(_navItems[target].route);
    }
  }

  void _onDragCancel() {
    final target = _currentIndex >= 0 ? _currentIndex : 0;
    setState(() {
      _isDragging = false;
      _dragVelocity = 0.0;
    });
    _liftCtrl.reverse();
    _springTo(target.toDouble());
  }

  void _onTapIndex(int i) {
    if (i == _currentIndex) return;
    HapticFeedback.selectionClick();
    _lastHapticIndex = i;

    // Brief liquid pulse as the lens glides to the tapped tab
    _liftCtrl.forward().then((_) {
      if (mounted && !_isDragging) _liftCtrl.reverse();
    });
    _springTo(i.toDouble());
    widget.onTabSelected(_navItems[i].route);
  }

  @override
  Widget build(BuildContext context) {
    final hasActive = _currentIndex >= 0 || _isDragging;

    return SafeArea(
      top: false,
      minimum: FloatingNavBar._margin,
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 430),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final totalWidth = constraints.maxWidth;
              final innerWidth = totalWidth - (FloatingNavBar._hPadding * 2);
              final slotWidth = innerWidth / _navItems.length;

              return GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragStart: (d) => _onDragStart(d, innerWidth),
                onHorizontalDragUpdate: (d) => _onDragUpdate(d, innerWidth),
                onHorizontalDragEnd: (d) => _onDragEnd(d, innerWidth),
                onHorizontalDragCancel: _onDragCancel,
                child: SizedBox(
                  height: FloatingNavBar._height,
                  child: AnimatedBuilder(
                    animation: Listenable.merge([_pillPos, _liftCtrl]),
                    builder: (context, _) {
                      final lift = Curves.easeOutBack.transform(
                        _liftCtrl.value.clamp(0.0, 1.0),
                      );
                      final speedStretch =
                          (_dragVelocity.abs() * 0.0006).clamp(0.0, 0.16);
                      final scaleX = 1.0 + (lift * 0.10) + speedStretch;
                      final scaleY = 1.0 + (lift * 0.14) - (speedStretch * 0.45);

                      final dropletW = slotWidth + 6;
                      final dropletH = FloatingNavBar._height - 10;
                      final centerX = FloatingNavBar._hPadding +
                          (_pillPos.value + 0.5) * slotWidth;

                      return Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.center,
                        children: [
                          // 1. Base frosted Liquid Glass pill bar
                          _GlassBarSurface(
                            height: FloatingNavBar._height,
                            radius: FloatingNavBar._radius,
                          ),

                          // 2. Refractive liquid droplet (behind icons)
                          if (hasActive)
                            Positioned(
                              left: centerX - (dropletW / 2),
                              top: (FloatingNavBar._height - dropletH) / 2,
                              width: dropletW,
                              height: dropletH,
                              child: IgnorePointer(
                                child: Transform.scale(
                                  scaleX: scaleX,
                                  scaleY: scaleY,
                                  child: _LiquidDroplet(
                                    lift: _liftCtrl.value,
                                  ),
                                ),
                              ),
                            ),

                          // 3. Icons & compact App Store–style labels
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: FloatingNavBar._hPadding,
                            ),
                            child: Row(
                              children: [
                                for (int i = 0; i < _navItems.length; i++)
                                  Expanded(
                                    child: _LiquidNavTab(
                                      item: _navItems[i],
                                      proximity: hasActive
                                          ? (1.0 - (_pillPos.value - i).abs())
                                              .clamp(0.0, 1.0)
                                          : 0.0,
                                      lift: _liftCtrl.value,
                                      onTap: () => _onTapIndex(i),
                                    ),
                                  ),
                              ],
                            ),
                          ),

                          // 4. Specular glass rim overlay when lifted (App Store lens sheen)
                          if (hasActive && _liftCtrl.value > 0.02)
                            Positioned(
                              left: centerX - (dropletW / 2),
                              top: (FloatingNavBar._height - dropletH) / 2,
                              width: dropletW,
                              height: dropletH,
                              child: IgnorePointer(
                                child: Transform.scale(
                                  scaleX: scaleX,
                                  scaleY: scaleY,
                                  child: CustomPaint(
                                    painter: _LiquidSpecularRimPainter(
                                      intensity: _liftCtrl.value,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _GlassBarSurface extends StatelessWidget {
  const _GlassBarSurface({required this.height, required this.radius});

  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.20),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
          BoxShadow(
            color: Colors.white.withValues(alpha: 0.14),
            blurRadius: 1,
            spreadRadius: 0.5,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
          child: Container(
            height: height,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.white.withValues(alpha: 0.78),
                  const Color(0xFFF2F4F8).withValues(alpha: 0.66),
                  const Color(0xFFE6EAF2).withValues(alpha: 0.62),
                ],
                stops: const [0.0, 0.5, 1.0],
              ),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.65),
                width: 1.1,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LiquidDroplet extends StatelessWidget {
  const _LiquidDroplet({required this.lift});

  final double lift;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08 + (lift * 0.14)),
            blurRadius: 10 + (lift * 14),
            offset: Offset(0, 3 + (lift * 5)),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: BackdropFilter(
          filter: ImageFilter.blur(
            sigmaX: 10 + (lift * 8),
            sigmaY: 10 + (lift * 8),
          ),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.white.withValues(alpha: 0.62 - (lift * 0.22)),
                  const Color(0xFFDCEBFF).withValues(alpha: 0.28 + (lift * 0.12)),
                  Colors.white.withValues(alpha: 0.42 - (lift * 0.12)),
                ],
              ),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.78),
                width: 1.2,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Paints the curved top/bottom specular reflections and subtle prismatic edge
/// seen on the iOS 26 App Store glass lens while swiping.
class _LiquidSpecularRimPainter extends CustomPainter {
  const _LiquidSpecularRimPainter({required this.intensity});

  final double intensity;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(size.height / 2));

    // Iridescent refractive rim (cyan -> white -> warm amber-pink)
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withValues(alpha: 0.92 * intensity),
          const Color(0xFF70C4FF).withValues(alpha: 0.55 * intensity),
          const Color(0xFFFFB88C).withValues(alpha: 0.40 * intensity),
          Colors.white.withValues(alpha: 0.85 * intensity),
        ],
        stops: const [0.0, 0.35, 0.72, 1.0],
      ).createShader(rect);

    canvas.drawRRect(rrect.deflate(0.8), rimPaint);

    // Top inner glass highlight crescent
    final topGlint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.white.withValues(alpha: 0.55 * intensity),
          Colors.white.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height * 0.42));

    canvas.save();
    canvas.clipRRect(rrect);
    canvas.drawOval(
      Rect.fromLTWH(
        size.width * 0.12,
        -size.height * 0.25,
        size.width * 0.76,
        size.height * 0.52,
      ),
      topGlint,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _LiquidSpecularRimPainter oldDelegate) =>
      oldDelegate.intensity != intensity;
}

class _LiquidNavTab extends StatelessWidget {
  const _LiquidNavTab({
    required this.item,
    required this.proximity,
    required this.lift,
    required this.onTap,
  });

  final _NavItem item;
  final double proximity; // 1.0 when droplet is centered on this tab
  final double lift;
  final VoidCallback onTap;

  // App Store active blue; swap with your AppColors primary if preferred.
  static const Color _activeColor = Color(0xFF007AFF);
  static const Color _inactiveColor = Color(0xFF1C1C1E);

  @override
  Widget build(BuildContext context) {
    final isSelected = proximity > 0.5;
    final color = Color.lerp(_inactiveColor, _activeColor, proximity)!;
    final magnify = 1.0 + (proximity * (0.06 + (lift * 0.10)));

    return Semantics(
      button: true,
      selected: isSelected,
      label: item.label,
      child: Tooltip(
        message: item.label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Center(
            child: Transform.scale(
              scale: magnify,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    isSelected ? item.activeIcon : item.icon,
                    size: 22,
                    color: color,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.shortLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      height: 1.1,
                      fontWeight:
                          isSelected ? FontWeight.w600 : FontWeight.w500,
                      color: color,
                      letterSpacing: -0.1,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}