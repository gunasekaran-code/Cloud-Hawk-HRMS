import 'package:flutter/material.dart';

import '../services/app_update_service.dart';
import '../theme/app_theme.dart';
import '../utils/responsive.dart';
import 'accent_card.dart';
import 'floating_navbar.dart';

/// Floating card for a Google Play update in progress: download progress,
/// then "Restart" to install. Sits over every page (MaterialApp.builder),
/// above the bottom nav bar on phones and tablets.
class AppUpdateBanner extends StatelessWidget {
  final Widget child;
  final AppUpdateService? service;

  const AppUpdateBanner({super.key, required this.child, this.service});

  @override
  Widget build(BuildContext context) {
    final updates = service ?? AppUpdateService.instance;
    return Stack(
      children: [
        child,
        ValueListenableBuilder<AppUpdateStatus>(
          valueListenable: updates.status,
          builder: (context, status, _) {
            final visible =
                status.phase != AppUpdatePhase.none && !status.hidden;
            // Clear of the floating nav bar wherever there's no sidebar.
            final bottom = context.isDesktop
                ? 24.0 + MediaQuery.paddingOf(context).bottom
                : FloatingNavBar.occupiedHeight(context) + 8;

            return Positioned(
              left: 12,
              right: 12,
              bottom: bottom,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 320),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) => SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.6),
                    end: Offset.zero,
                  ).animate(animation),
                  child: FadeTransition(opacity: animation, child: child),
                ),
                child: visible
                    ? Align(
                        key: ValueKey(status.phase),
                        alignment: context.isDesktop
                            ? Alignment.bottomRight
                            : Alignment.bottomCenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 440),
                          child: _UpdateCard(status: status, service: updates),
                        ),
                      )
                    : const SizedBox.shrink(key: ValueKey('none')),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _UpdateCard extends StatelessWidget {
  final AppUpdateStatus status;
  final AppUpdateService service;

  const _UpdateCard({required this.status, required this.service});

  @override
  Widget build(BuildContext context) {
    final dark = context.isDarkMode;
    final ready = status.phase == AppUpdatePhase.readyToInstall;
    final progress = status.progress;
    final accent = dark ? AppColors.ink200 : AppColors.ink600;

    final title = ready ? 'Update ready' : 'Downloading update';
    final subtitle = ready
        ? 'Restart the app to finish installing.'
        : progress == null
            ? 'You can keep using the app.'
            : '${(progress * 100).round()}% · You can keep using the app.';

    return Material(
      type: MaterialType.transparency,
      child: DecoratedBox(
        // Solid behind AccentCard so the page doesn't show through.
        decoration: BoxDecoration(
          color: dark ? AppColors.ink900 : AppColors.kSurface,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: AppColors.ink950.withValues(alpha: dark ? 0.45 : 0.16),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: AccentCard(
          isGlass: false,
          radius: 20,
          padding: const EdgeInsets.fromLTRB(14, 14, 8, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: AppColors.ink500
                          .withValues(alpha: dark ? 0.22 : 0.10),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(
                      ready
                          ? Icons.restart_alt_rounded
                          : Icons.downloading_rounded,
                      size: 21,
                      color: accent,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: context.textStrong,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: TextStyle(
                              fontSize: 12.5, color: context.textSubtle),
                        ),
                      ],
                    ),
                  ),
                  if (!ready)
                    IconButton(
                      onPressed: service.hideBanner,
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.close_rounded,
                          size: 20, color: context.textSubtle),
                    ),
                ],
              ),
              if (ready) ...[
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: service.hideBanner,
                        style: TextButton.styleFrom(
                          foregroundColor: context.textBody,
                        ),
                        child: const Text('Later'),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: service.installAndRestart,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.ink600,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(horizontal: 22),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                        child: const Text('Restart',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                ),
              ],
              if (!ready) ...[
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 6,
                      color: AppColors.kGold,
                      backgroundColor: accent.withValues(alpha: 0.14),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
