import 'dart:ui'; // Required for ImageFilter.blur
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import '../routes/app_routes.dart';
import '../theme/app_theme.dart'; // <-- Added import for AppColors

class _NavItem {
  final String label;
  final IconData icon;
  final String route;
  const _NavItem({
    required this.label,
    required this.icon,
    required this.route,
  });
}

// Add a page here to give it a bottom tab. The bar hides itself until there
// are at least two.
const List<_NavItem> _navItems = [
  _NavItem(
      label: 'Dashboard',
      icon: CupertinoIcons.square_grid_2x2,
      route: AppRoutes.dashboard),
];

class AppBottomNav extends StatelessWidget {
  final String currentRoute;
  final ValueChanged<String> onTabSelected;

  const AppBottomNav({
    super.key,
    required this.currentRoute,
    required this.onTabSelected,
  });

  @override
  Widget build(BuildContext context) {
    const items = _navItems;
    if (items.length < 2) return const SizedBox.shrink();
    final int index = items.indexWhere((i) => i.route == currentRoute);

    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Colors.transparent,
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(34),
          child: BackdropFilter(
            // 💡 This creates the physical "glass" refraction blur
            filter: ImageFilter.blur(sigmaX: 15.0, sigmaY: 15.0),
            child: Container(
              height: 68,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              decoration: BoxDecoration(
                // Using ink50 (light blue) with opacity for the glass effect
                color: AppColors.ink50.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(34),
                border: Border.all(
                  color: AppColors.ink200.withValues(alpha: 0.5), // Blue-tinted border
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.ink900.withValues(alpha: 0.08), // Dark blue shadow
                    blurRadius: 24,
                    offset: const Offset(0, 10),
                  ),
                  BoxShadow(
                    color: AppColors.ink600.withValues(alpha: 0.08), // Subtle blue glow
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (int i = 0; i < items.length; i++)
                    Expanded(
                      child: _buildTab(context, items[i], i == index),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTab(BuildContext context, _NavItem item, bool selected) {
    // Active state uses Brand Gold, Inactive uses Muted Blue
    final Color color = selected ? AppColors.ink600 : AppColors.ink500;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          if (!selected) onTabSelected(item.route);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(34),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedScale(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                scale: selected ? 1.08 : 1,
                child: Container(
                  width: 34,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Colors.transparent,
                    shape: BoxShape.circle,
                    border: selected
                        ? Border.all(
                            color: AppColors.ink300.withValues(alpha: 0.8),
                            width: 1,
                          )
                        : null,
                    boxShadow: selected
                        ? [
                            BoxShadow(
                              color: AppColors.ink300.withValues(alpha: 0.15), // Gold glow when selected
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ]
                        : null,
                  ),
                  child: Icon(
                    item.icon,
                    size: selected ? 21 : 19,
                    color: color,
                  ),
                ),
              ),
              const SizedBox(height: 3),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  item.label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 10,
                    color: color,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}