import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../routes/app_routes.dart';
import '../services/connectivity_service.dart';
import '../services/notification_service.dart';
import '../services/shell_session.dart';
import '../theme/app_theme.dart';
import '../theme/glass_toast.dart';
import '../utils/formatters.dart';
import '../utils/responsive.dart';
import '../screens/Dashboard/employee_dashboard.dart';
import 'floating_navbar.dart';
import 'app_drawer.dart';
import 'glass.dart';
import 'no_internet_view.dart';
import 'user_avatar.dart';

class _AppShellContentOnly extends InheritedWidget {
  const _AppShellContentOnly({required super.child});

  static bool of(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<_AppShellContentOnly>() !=
        null;
  }

  @override
  bool updateShouldNotify(_AppShellContentOnly oldWidget) => false;
}

class AppShell extends StatefulWidget {
  final String currentRoute;
  final String title;

  /// Shown in the app bar instead of [title], e.g. a logo, while this page's
  /// own body is showing.
  final Widget? titleWidget;
  final String? subtitle;
  final Widget body;
  final List<Widget>? actions;
  final Widget? floatingActionButton;
  final bool showBackButton;
  final VoidCallback? onBack;

  /// Hides the app bar, drawer and floating nav bar on phones and tablets so
  /// [body] gets the whole screen (e.g. an open chat). The web sidebar stays.
  final bool fullScreen;

  const AppShell({
    super.key,
    required this.currentRoute,
    required this.title,
    this.titleWidget,
    this.subtitle,
    required this.body,
    this.actions,
    this.floatingActionButton,
    this.showBackButton = false,
    this.onBack,
    this.fullScreen = false,
  });

  static const Map<String, String> _tabTitles = {
    AppRoutes.dashboard: 'Dashboard',
  };

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  late String _activeRoute;

  @override
  void initState() {
    super.initState();
    _activeRoute = widget.currentRoute;
    ConnectivityService.instance.addListener(_onConnectivityChanged);
    ShellSession.user.addListener(_onUserChanged);
    ShellSession.notifications.addListener(_onUserChanged);
    ShellSession.unreadMessages.addListener(_onUserChanged);
    WidgetsBinding.instance.addObserver(this);
    // Read state comes from the server, so the badge matches what was
    // marked read on any device or before a restart.
    if (ShellSession.user.value != null) NotificationService.instance.refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && ShellSession.user.value != null) {
      NotificationService.instance.refresh();
    }
  }

  @override
  void dispose() {
    ConnectivityService.instance.removeListener(_onConnectivityChanged);
    ShellSession.user.removeListener(_onUserChanged);
    ShellSession.notifications.removeListener(_onUserChanged);
    ShellSession.unreadMessages.removeListener(_onUserChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _onUserChanged() {
    if (mounted) setState(() {});
  }

  void _onConnectivityChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentRoute != widget.currentRoute) {
      _activeRoute = widget.currentRoute;
    }
  }

  String get _headerTitle {
    if (_activeRoute == widget.currentRoute) return widget.title;
    return AppShell._tabTitles[_activeRoute] ?? widget.title;
  }

  // ---------------------------------------------------------------------------
  // NAVIGATION
  // ---------------------------------------------------------------------------

  /// Opens [route] in place of this page, the way the menu does: an instant
  /// swap beside the web sidebar, the usual transition elsewhere.
  void _goTo(String route) {
    if (route == widget.currentRoute) return;
    final navigator = Navigator.of(context);
    if (!widget.showBackButton && context.isDesktop) {
      final navRoute = navigator.widget.onGenerateRoute
          ?.call(SidebarRouteSettings(name: route));
      if (navRoute != null) {
        navigator.pushReplacement(navRoute);
        return;
      }
    }
    navigator.pushReplacementNamed(route);
  }

  /// Floating-nav tabs swap pages instantly, like tabs, instead of sliding in.
  void _switchTab(String route) {
    if (route == widget.currentRoute) return;
    final navigator = Navigator.of(context);
    final navRoute = navigator.widget.onGenerateRoute
        ?.call(SidebarRouteSettings(name: route));
    if (navRoute != null) {
      navigator.pushReplacement(navRoute);
    } else {
      navigator.pushReplacementNamed(route);
    }
  }

  // ---------------------------------------------------------------------------
  // DROPDOWN SIZING & ANCHORING
  // ---------------------------------------------------------------------------

  /// Key on the right-most app-bar button (the profile button). Both
  /// dropdowns anchor to its right edge so they open flush with the same
  /// gutter on every screen width, instead of the notifications panel hanging
  /// off the bell and spilling over the title.
  final GlobalKey _profileButtonKey = GlobalKey();

  static const double _screenGutter = 12.0;
  /// Both dropdowns open at this width so they read as one family.
  static const double _panelWidth = 300.0;
  static const double _panelRadius = 22.0;

  /// Distance from the screen's right edge to the right edge of [key]'s
  /// widget, clamped so the panel never runs past the left edge either.
  double _rightInsetFor(BuildContext context, GlobalKey key) {
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return _screenGutter;
    final screenWidth = MediaQuery.of(context).size.width;
    final topRight = box.localToGlobal(Offset(box.size.width, 0));
    final inset = screenWidth - topRight.dx;
    return inset.clamp(_screenGutter, screenWidth - _screenGutter);
  }

  /// [preferred] on anything roomy, but never wide enough to run past the
  /// left edge on a small phone.
  double _dropdownWidth(
    BuildContext context, {
    required double inset,
    required double preferred,
  }) {
    return math.min(
      preferred,
      MediaQuery.of(context).size.width - inset - _screenGutter,
    );
  }

  /// Keeps a panel inside the viewport when the screen is short — a small
  /// phone in landscape, or one with the keyboard up.
  double _dropdownMaxHeight(BuildContext context, double topPadding) {
    final media = MediaQuery.of(context);
    return media.size.height - topPadding - media.padding.bottom - 16;
  }

  /// Opens [builder]'s panel under the app bar, right-aligned with the
  /// profile button, scaling in from that corner.
  void _showAnchoredPanel({
    required String label,
    required double preferredWidth,
    required Widget Function(BuildContext dialogContext, double maxHeight) builder,
  }) {
    final topPadding = MediaQuery.of(context).padding.top + kToolbarHeight + 6;
    final rightInset = _rightInsetFor(context, _profileButtonKey);
    final panelWidth = _dropdownWidth(context, inset: rightInset, preferred: preferredWidth);
    final maxHeight = _dropdownMaxHeight(context, topPadding);

    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: label,
      barrierColor: AppColors.ink900.withValues(alpha: 0.18),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, __, ___) => const SizedBox.shrink(),
      transitionBuilder: (dialogContext, animation, _, __) {
        final curve = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
        final dark = dialogContext.isDarkMode;

        return Stack(
          children: [
            Positioned(
              top: topPadding,
              right: rightInset,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.9, end: 1.0).animate(curve),
                alignment: Alignment.topRight,
                child: FadeTransition(
                  opacity: curve,
                  child: Container(
                    width: panelWidth,
                    constraints: BoxConstraints(maxHeight: maxHeight),
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: dark ? AppColors.ink900 : AppColors.kSurface,
                      borderRadius: BorderRadius.circular(_panelRadius),
                      border: Border.all(color: dialogContext.hairline),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.ink900.withValues(alpha: dark ? 0.4 : 0.14),
                          blurRadius: 32,
                          offset: const Offset(0, 12),
                        ),
                      ],
                    ),
                    child: Material(
                      type: MaterialType.transparency,
                      child: builder(dialogContext, maxHeight),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // PROFILE DROPDOWN MENU
  // ---------------------------------------------------------------------------

  void _showProfileDropdown(ShellUser user) {
    _showAnchoredPanel(
      label: 'Dismiss profile menu',
      preferredWidth: _panelWidth,
      builder: (dialogContext, _) {
        void open(String route) {
          Navigator.pop(dialogContext);
          _goTo(route);
        }

        return SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
                child: Row(
                  children: [
                    _AvatarRing(user: user, radius: 24),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            user.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: AppTypography.heading,
                              fontSize: context.typography.headingSize(16),
                              fontWeight: FontWeight.w800,
                              color: dialogContext.textStrong,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            user.email ?? user.roleLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, color: dialogContext.textSubtle),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, indent: 12, endIndent: 12, color: dialogContext.hairline),
              const SizedBox(height: 6),
              _MenuItem(
                icon: Icons.person_outline_rounded,
                label: 'My Profile',
                onTap: () => open(AppRoutes.profile),
              ),
              _MenuItem(
                icon: Icons.shield_outlined,
                label: 'Change Password',
                onTap: () => open(AppRoutes.profile),
              ),
              _MenuItem(
                icon: Icons.logout_rounded,
                label: 'Logout',
                danger: true,
                onTap: () {
                  Navigator.pop(dialogContext);
                  if (ShellSession.onSignOut == null) {
                    ToastService.show(
                      title: 'Logout',
                      message: 'Sign out isn\'t connected yet.',
                      type: ToastType.info,
                    );
                    return;
                  }
                  ShellSession.confirmSignOut(context);
                },
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // NOTIFICATIONS DROPDOWN
  // ---------------------------------------------------------------------------

  void _showNotifications() {
    NotificationService.instance.refresh(force: true);
    _showAnchoredPanel(
      label: 'Dismiss notifications',
      preferredWidth: _panelWidth,
      builder: (dialogContext, maxHeight) => _NotificationsPanel(
        maxHeight: math.min(maxHeight, 560),
        onOpen: (route) {
          Navigator.pop(dialogContext);
          _goTo(route);
        },
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // APP BAR ACTIONS
  // ---------------------------------------------------------------------------

  /// Avatar only on phones; avatar, name and "role · company" with a chevron
  /// on tablets and web.
  Widget _buildProfileButton(ShellUser user) {
    final showDetails = !context.isMobile;
    final subtitle = [user.roleLabel, if (user.company != null) user.company!].join(' · ');

    return Material(
      color: Colors.transparent,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: () => _showProfileDropdown(user),
        child: Padding(
          padding: EdgeInsets.fromLTRB(2, 2, showDetails ? 8 : 2, 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _AvatarRing(user: user, radius: 18),
              if (showDetails) ...[
                const SizedBox(width: 10),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 190),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppTypography.heading,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: context.textStrong,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: context.isDarkMode ? AppColors.ink300 : AppColors.ink500,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Icon(Icons.keyboard_arrow_down_rounded, size: 22, color: context.textSubtle),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // SCAFFOLD & APPBAR
  // ---------------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    if (_AppShellContentOnly.of(context)) {
      return widget.body;
    }

    final user = ShellSession.user.value;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // Wide screens get the menu as a permanent sidebar instead of the
    // drawer + bottom bar. Pushed detail pages keep their back button.
    final showSidebar = !widget.showBackButton && context.isDesktop;
    final fullScreen = widget.fullScreen && !showSidebar;
    final hasDrawer = !widget.showBackButton && !showSidebar && !fullScreen;
    // Page-specific title and actions only apply while that page's body is
    // showing, not after a bottom tab swapped it out.
    final onOwnPage = _activeRoute == widget.currentRoute;
    // Floating nav on phones / tablets; not on pushed detail pages.
    final showNavBar = !showSidebar && !widget.showBackButton && !fullScreen;

    final scaffold = Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      // Page content scrolls behind the floating glass bar. Pages add
      // `context.navBarClearance` to their bottom padding so the last item
      // can still scroll clear of it.
      extendBody: showNavBar,
      appBar: fullScreen ? null : AppBar(
        backgroundColor: scheme.surface,
        elevation: 0,
        titleSpacing: 8,
        shape: Border(bottom: BorderSide(color: context.hairline)),
        title: onOwnPage && widget.titleWidget != null
            ? widget.titleWidget
            : Text(
                _headerTitle,
                style: TextStyle(
                  fontFamily: AppTypography.heading,
                  color: scheme.onSurface,
                  fontWeight: FontWeight.bold,
                  fontSize: context.typography.headingSize(18),
                ),
              ),
        leadingWidth: hasDrawer ? 62 : null,
        leading: widget.showBackButton
            ? IconButton(
                tooltip: 'Back',
                icon: const Icon(Icons.arrow_back),
                onPressed: widget.onBack ?? () => Navigator.of(context).pop(),
              )
            : hasDrawer
                ? Builder(
                    builder: (context) => Padding(
                      padding: const EdgeInsets.only(left: 12),
                      child: Center(
                        child: AppBarIconButton(
                          icon: Icons.menu_rounded,
                          tooltip: 'Menu',
                          square: true,
                          onPressed: Scaffold.of(context).openDrawer,
                        ),
                      ),
                    ),
                  )
                : null,
        actions: [
          if (onOwnPage)
            for (final action in widget.actions ?? const <Widget>[])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Center(child: action),
              ),
          // Shared on every page: Messages, Notifications, then the profile.
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Center(
              child: AppBarIconButton(
                icon: Icons.textsms_outlined,
                tooltip: 'Messages',
                badgeCount: ShellSession.unreadMessages.value,
                onPressed: () => _goTo(AppRoutes.messages),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.only(right: user != null ? 10 : 16),
            child: Center(
              child: AppBarIconButton(
                icon: Icons.notifications_none_rounded,
                tooltip: 'Notifications',
                badgeCount: ShellSession.unreadNotifications,
                onPressed: _showNotifications,
              ),
            ),
          ),
          if (user != null)
            Padding(
              key: _profileButtonKey,
              padding: const EdgeInsets.only(right: 14),
              child: Center(child: _buildProfileButton(user)),
            ),
        ],
      ),
      drawer: hasDrawer ? AppDrawer(currentRoute: currentRoute) : null,
      // Every page sits on the shared orb background. Inside it the
      // scaffold colour is transparent, so the many pages that paint
      // `scaffoldBackgroundColor` behind themselves let the orbs show.
      body: GlassBackground(
        child: Theme(
          data: theme.copyWith(scaffoldBackgroundColor: Colors.transparent),
          child: SafeArea(
            // Not the bottom while the nav bar shows: the space behind it is
            // left to the page (see `extendBody` above).
            bottom: !showNavBar,
            // Offline replaces the page body only; the app bar and bottom nav
            // stay usable. Coming back online remounts the page so it reloads
            // whatever failed meanwhile.
            child: ConnectivityService.instance.isOffline
                ? const NoInternetView()
                : KeyedSubtree(
                    key: ValueKey(ConnectivityService.instance.reconnectCount),
                    child: MaxWidthBox(child: _buildActiveBody()),
                  ),
          ),
        ),
      ),
      bottomNavigationBar: showNavBar
          ? FloatingNavBar(
              currentRoute: widget.currentRoute,
              onTabSelected: _switchTab,
            )
          : null,
      floatingActionButton: !ConnectivityService.instance.isOffline &&
              _activeRoute == widget.currentRoute
          ? widget.floatingActionButton
          : null,
    );

    if (!showSidebar) return scaffold;
    return Row(
      children: [
        AppDrawer(currentRoute: currentRoute, permanent: true),
        Expanded(child: scaffold),
      ],
    );
  }

  String get currentRoute => _activeRoute;

  Widget _buildActiveBody() {
    if (_activeRoute == widget.currentRoute) return widget.body;

    // Bottom-nav tabs swap the body in place instead of pushing a route.
    // Only used for in-place body swaps; the floating nav opens real routes.
    return _AppShellContentOnly(
      child: switch (_activeRoute) {
        AppRoutes.dashboard => const EmployeeDashboardScreen(),
        _ => widget.body,
      },
    );
  }
}

/// Round app-bar button with an optional unread-count badge. [square] gives
/// the rounded-square look used for the menu button.
class AppBarIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final int badgeCount;
  final bool square;

  const AppBarIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    this.onPressed,
    this.badgeCount = 0,
    this.square = false,
  });

  @override
  Widget build(BuildContext context) {
    final ShapeBorder shape = square
        ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))
        : const CircleBorder();

    final button = Material(
      color: context.isDarkMode ? AppColors.ink800 : AppColors.ink50,
      shape: shape,
      child: InkWell(
        customBorder: shape,
        onTap: onPressed,
        child: SizedBox(
          width: 42,
          height: 42,
          child: Icon(
            icon,
            size: 21,
            color: context.isDarkMode ? AppColors.kTextOnDark : AppColors.slate700,
          ),
        ),
      ),
    );

    return Tooltip(
      message: badgeCount > 0 ? '$tooltip ($badgeCount unread)' : tooltip,
      child: badgeCount <= 0
          ? button
          : Stack(
              clipBehavior: Clip.none,
              children: [
                button,
                Positioned(
                  top: -5,
                  right: -5,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 19),
                    height: 19,
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.kDanger,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: context.isDarkMode ? AppColors.ink900 : Colors.white,
                        width: 1.5,
                      ),
                    ),
                    child: Text(
                      badgeCount > 99 ? '99+' : '$badgeCount',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// DROPDOWN PIECES
// ---------------------------------------------------------------------------

/// The signed-in user's avatar inside a thin ink ring.
class _AvatarRing extends StatelessWidget {
  final ShellUser user;
  final double radius;

  const _AvatarRing({required this.user, required this.radius});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: context.isDarkMode ? AppColors.ink700 : AppColors.ink200,
          width: 1.5,
        ),
      ),
      child: UserAvatar(
        name: user.name,
        avatarUrl: user.avatarUrl,
        radius: radius,
        backgroundColor: AppColors.ink600,
        textStyle: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.bold,
          fontSize: radius * 0.72,
        ),
      ),
    );
  }
}

/// A row in the profile menu; [danger] gives the tinted Logout pill.
class _MenuItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  const _MenuItem({
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = danger ? AppColors.kDanger : context.textStrong;
    final radius = BorderRadius.circular(14);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Material(
        color: danger
            ? AppColors.kDanger.withValues(alpha: context.isDarkMode ? 0.16 : 0.07)
            : Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            child: Row(
              children: [
                Icon(icon, size: 21, color: danger ? color : context.textBody),
                const SizedBox(width: 16),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: danger ? FontWeight.w700 : FontWeight.w600,
                    color: color,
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

/// "2d ago" for the past week, otherwise the date.
String _relativeTime(DateTime t) {
  final diff = DateTime.now().difference(t);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inHours < 1) return '${diff.inMinutes}m ago';
  if (diff.inDays < 1) return '${diff.inHours}h ago';
  if (diff.inDays < 7) return '${diff.inDays}d ago';
  return formatDate(t);
}

/// Styled like the profile menu: a ringed bell with the unread count, then
/// the latest notifications as inset rounded rows, and a link to Attendance
/// History. Rebuilds as items are read.
class _NotificationsPanel extends StatelessWidget {
  final double maxHeight;
  final ValueChanged<String> onOpen;

  const _NotificationsPanel({required this.maxHeight, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<ShellNotification>>(
      valueListenable: ShellSession.notifications,
      builder: (context, items, _) {
        // The server's total, which also counts unread rows older than
        // the latest page shown here.
        final unread = ShellSession.unreadNotifications;

        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(context, unread, items.length),
              Divider(height: 1, indent: 12, endIndent: 12, color: context.hairline),
              Flexible(
                child: items.isEmpty
                    ? _buildEmpty(context)
                    : ListView.builder(
                        shrinkWrap: true,
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        itemCount: items.length,
                        itemBuilder: (context, i) => _NotificationTile(
                          notification: items[i],
                          onTap: () {
                            NotificationService.instance.markRead(items[i].id);
                            onOpen(items[i].route);
                          },
                        ),
                      ),
              ),
              Divider(height: 1, indent: 12, endIndent: 12, color: context.hairline),
              const SizedBox(height: 6),
              _MenuItem(
                icon: Icons.history_rounded,
                label: 'View attendance history',
                onTap: () => onOpen(AppRoutes.attendanceHistory),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  Widget _buildHeader(BuildContext context, int unread, int total) {
    final dark = context.isDarkMode;

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 18, 10, 16),
      child: Row(
        children: [
          // Same ring as the avatar in the profile menu.
          Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: dark ? AppColors.ink700 : AppColors.ink200, width: 1.5),
            ),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                const CircleAvatar(
                  radius: 24,
                  backgroundColor: AppColors.ink600,
                  child: Icon(Icons.notifications_rounded, color: Colors.white, size: 24),
                ),
                if (unread > 0)
                  Positioned(
                    top: -3,
                    right: -3,
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 20),
                      height: 20,
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.kDanger,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: dark ? AppColors.ink900 : AppColors.kSurface, width: 1.5),
                      ),
                      child: Text(
                        unread > 99 ? '99+' : '$unread',
                        style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Notifications',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontFamily: AppTypography.heading, fontSize: context.typography.headingSize(16), fontWeight: FontWeight.w800, color: context.textStrong),
                ),
                const SizedBox(height: 3),
                Text(
                  unread > 0 ? '$unread new · latest $total' : 'All caught up',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: context.textSubtle),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Mark all read',
            onPressed: unread == 0 ? null : NotificationService.instance.markAllRead,
            style: IconButton.styleFrom(
              backgroundColor: unread == 0 ? Colors.transparent : (dark ? AppColors.ink800 : AppColors.ink50),
              foregroundColor: dark ? AppColors.ink200 : AppColors.ink600,
            ),
            icon: const Icon(Icons.done_all_rounded, size: 20),
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.notifications_off_outlined, size: 32, color: context.textSubtle),
          const SizedBox(height: 10),
          Text(
            'You\'re all caught up',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: context.textStrong),
          ),
        ],
      ),
    );
  }
}

/// A notification as a profile-menu style row: inset, rounded, tinted while
/// unread.
class _NotificationTile extends StatelessWidget {
  final ShellNotification notification;
  final VoidCallback onTap;

  const _NotificationTile({required this.notification, required this.onTap});

  /// Icon tile background and icon colour for each tone.
  (Color, Color) _toneColors(bool dark) {
    switch (notification.tone) {
      case ShellNotificationTone.pending:
        return (
          dark ? AppColors.gold500.withValues(alpha: 0.2) : AppColors.gold100,
          dark ? AppColors.gold300 : AppColors.gold700,
        );
      case ShellNotificationTone.approved:
        return (AppColors.emerald.withValues(alpha: dark ? 0.2 : 0.14), AppColors.emerald);
      case ShellNotificationTone.rejected:
        return (AppColors.kDanger.withValues(alpha: dark ? 0.2 : 0.1), AppColors.kDanger);
      case ShellNotificationTone.info:
        return (
          AppColors.ink500.withValues(alpha: dark ? 0.22 : 0.1),
          dark ? AppColors.ink200 : AppColors.ink600,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = context.isDarkMode;
    final unread = !notification.read;
    final (tileBg, iconColor) = _toneColors(dark);
    final radius = BorderRadius.circular(14);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Material(
        color: unread ? AppColors.ink500.withValues(alpha: dark ? 0.14 : 0.06) : Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 11, 10, 11),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: tileBg, borderRadius: BorderRadius.circular(12)),
                  child: Icon(notification.icon, size: 20, color: iconColor),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              notification.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: AppTypography.heading,
                                fontSize: 14.5,
                                fontWeight: unread ? FontWeight.w800 : FontWeight.w600,
                                color: context.textStrong,
                              ),
                            ),
                          ),
                          if (unread) ...[
                            const SizedBox(width: 6),
                            Container(
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(color: AppColors.ink500, shape: BoxShape.circle),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        notification.message,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, height: 1.35, color: context.textBody),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _relativeTime(notification.createdAt),
                        style: TextStyle(fontSize: 12, color: context.textSubtle),
                      ),
                    ],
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
