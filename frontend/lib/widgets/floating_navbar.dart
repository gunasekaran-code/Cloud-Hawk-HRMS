import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../routes/app_routes.dart';
import '../theme/app_theme.dart';

class _NavItem {
  final String label;
  final IconData icon;
  final IconData activeIcon;
  final String route;
  const _NavItem({
    required this.label,
    required this.icon,
    required this.activeIcon,
    required this.route,
  });
}

const List<_NavItem> _navItems = [
  _NavItem(
    label: 'Dashboard',
    icon: Icons.home_outlined,
    activeIcon: Icons.home_rounded,
    route: AppRoutes.dashboard,
  ),
  _NavItem(
    label: 'Mark attendance',
    icon: Icons.fingerprint_rounded,
    activeIcon: Icons.fingerprint_rounded,
    route: AppRoutes.markAttendance,
  ),
  _NavItem(
    label: 'Meetings',
    icon: Icons.videocam_outlined,
    activeIcon: Icons.videocam_rounded,
    route: AppRoutes.myMeetings,
  ),
  _NavItem(
    label: 'Payslip',
    icon: Icons.receipt_long_outlined,
    activeIcon: Icons.receipt_long_rounded,
    route: AppRoutes.payslip,
  ),
  _NavItem(
    label: 'Profile',
    icon: Icons.account_circle_outlined,
    activeIcon: Icons.account_circle_rounded,
    route: AppRoutes.profile,
  ),
];

/// Floating, frosted-glass pill nav bar shown at the bottom of every main
/// page on phones and tablets (web uses the sidebar instead).
///
/// No tab is highlighted when [currentRoute] isn't one of the five.
class FloatingNavBar extends StatelessWidget {
  final String currentRoute;
  final ValueChanged<String> onTabSelected;

  const FloatingNavBar({
    super.key,
    required this.currentRoute,
    required this.onTabSelected,
  });

  static const double _height = 64;
  static const double _radius = 32;
  static const EdgeInsets _margin = EdgeInsets.fromLTRB(20, 8, 20, 14);

  /// Full height the bar takes at the bottom of the screen, margins and the
  /// system gesture area included.
  static double occupiedHeight(BuildContext context) =>
      _margin.top +
      _height +
      math.max(MediaQuery.paddingOf(context).bottom, _margin.bottom);

  @override
  Widget build(BuildContext context) {
    final index = _navItems.indexWhere((i) => i.route == currentRoute);

    return SafeArea(
      top: false,
      minimum: _margin,
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          // Stays pill-shaped on tablets instead of stretching edge to edge.
          constraints: const BoxConstraints(maxWidth: 420),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(_radius),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.28),
                  blurRadius: 28,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(_radius),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                child: Container(
                  height: _height,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(_radius),
                    // Smoked glass: lighter at the top-left, darker towards
                    // the bottom-right, translucent so the page shows through.
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        // const Color.fromARGB(255, 218, 218, 223).withValues(alpha: 0.72),
                        // const Color.fromARGB(255, 228, 228, 232).withValues(alpha: 0.66),
                        // const Color.fromARGB(255, 201, 201, 206).withValues(alpha: 0.62),
                        AppColors.ink300.withValues(alpha: 0.72),
                        AppColors.ink200.withValues(alpha: 0.66),
                        AppColors.ink100.withValues(alpha: 0.62),
                        // AppColors.gold300.withValues(alpha: 0.72),
                        // AppColors.gold200.withValues(alpha: 0.66),
                        // AppColors.gold100.withValues(alpha: 0.62),
                      ],
                      stops: const [0.0, 0.55, 1.0],
                    ),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.22),
                      width: 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      for (int i = 0; i < _navItems.length; i++)
                        Expanded(
                          child: _NavTab(
                            item: _navItems[i],
                            selected: i == index,
                            onTap: () {
                              if (i == index) return;
                              HapticFeedback.selectionClick();
                              onTabSelected(_navItems[i].route);
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavTab extends StatelessWidget {
  const _NavTab({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final _NavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      child: Tooltip(
        message: item.label,
        child: InkResponse(
          onTap: onTap,
          radius: 28,
          highlightColor: Colors.transparent,
          splashColor: Colors.white.withValues(alpha: 0.12),
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              width: 50,
              height: 42,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(21),
                color: selected
                    ? Colors.white.withValues(alpha: 0.16)
                    : Colors.transparent,
                border: Border.all(
                  color: selected
                      ? Colors.white.withValues(alpha: 0.18)
                      : Colors.transparent,
                ),
              ),
              child: AnimatedScale(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                scale: selected ? 1.08 : 1,
                child: Icon(
                  selected ? item.activeIcon : item.icon,
                  size: 26,
                  color: selected
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.78),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
