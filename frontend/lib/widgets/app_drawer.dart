import 'package:flutter/material.dart';
import '../l10n/generated/app_localizations.dart';
import '../routes/app_routes.dart';
import '../services/shell_session.dart';
import '../theme/app_theme.dart';
import 'user_avatar.dart';

class _DrawerItem {
  final String label;
  final IconData icon;
  final String route;

  const _DrawerItem({
    required this.label,
    required this.icon,
    required this.route,
  });
}

class _DrawerSection {
  final String title;
  final IconData icon;
  final String? route;
  final List<_DrawerItem> items;

  const _DrawerSection({
    required this.title,
    required this.icon,
    this.route,
    this.items = const [],
  });

  bool get isDropdown => items.isNotEmpty;
}

const List<_DrawerSection> _sections = [
  _DrawerSection(
    title: 'Dashboard',
    icon: Icons.grid_view_rounded,
    route: AppRoutes.dashboard,
  ),
  _DrawerSection(
    title: 'Attendance',
    icon: Icons.location_on_rounded,
    items: [
      _DrawerItem(label: 'Mark Attendance', icon: Icons.how_to_reg_rounded, route: AppRoutes.markAttendance),
      _DrawerItem(label: 'Attendance History', icon: Icons.history_rounded, route: AppRoutes.attendanceHistory),
      _DrawerItem(label: 'Calendar', icon: Icons.calendar_today_rounded, route: AppRoutes.attendanceCalendar),
      _DrawerItem(label: 'Permissions', icon: Icons.lock_open_rounded, route: AppRoutes.attendancePermissions),
      _DrawerItem(label: 'Holidays', icon: Icons.celebration_rounded, route: AppRoutes.holidays),
    ],
  ),
  _DrawerSection(
    title: 'Requests',
    icon: Icons.cloud_outlined,
    items: [
      _DrawerItem(label: 'My Leaves', icon: Icons.event_busy_rounded, route: AppRoutes.myLeave),
      _DrawerItem(label: 'Expenses', icon: Icons.money_rounded, route: AppRoutes.myReimbursements),
    ],
  ),
  _DrawerSection(
    title: 'Productivity',
    icon: Icons.widgets_rounded,
    items: [
      _DrawerItem(label: 'Messages', icon: Icons.chat_bubble_outline_rounded, route: AppRoutes.messages),
      _DrawerItem(label: 'My Tasks', icon: Icons.format_list_bulleted_rounded, route: AppRoutes.myTasks),
      _DrawerItem(label: 'Meetings', icon: Icons.videocam_outlined, route: AppRoutes.myMeetings),
      _DrawerItem(label: 'Help Desk', icon: Icons.headset_mic_outlined, route: AppRoutes.helpDesk),
      _DrawerItem(label: 'Notice Board', icon: Icons.campaign_outlined, route: AppRoutes.noticeBoard),
      _DrawerItem(label: 'My Documents', icon: Icons.folder_open_rounded, route: AppRoutes.myDocuments),
    ],
  ),
  _DrawerSection(
    title: 'My Letters',
    icon: Icons.mail_outline_rounded,
    route: AppRoutes.hrLetters,
  ),
  _DrawerSection(
    title: 'Me',
    icon: Icons.person_outline_rounded,
    items: [
      _DrawerItem(label: 'Payslip', icon: Icons.receipt_long_rounded, route: AppRoutes.payslip),
      _DrawerItem(label: 'Profile', icon: Icons.person_rounded, route: AppRoutes.profile),
    ],
  ),
];

class SidebarRouteSettings extends RouteSettings {
  const SidebarRouteSettings({super.name, super.arguments});
}

class _MenuList extends StatefulWidget {
  const _MenuList({required this.children, required this.rememberOffset});

  final List<Widget> children;
  final bool rememberOffset;

  @override
  State<_MenuList> createState() => _MenuListState();
}

class _MenuListState extends State<_MenuList> {
  static double _sidebarOffset = 0;
  late final ScrollController _controller = ScrollController(
    initialScrollOffset: widget.rememberOffset ? _sidebarOffset : 0,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollUpdateNotification>(
      onNotification: (n) {
        if (widget.rememberOffset) _sidebarOffset = n.metrics.pixels;
        return false;
      },
      child: ListView(
        controller: _controller,
        padding: const EdgeInsets.only(top: 8, bottom: 20),
        physics: const BouncingScrollPhysics(),
        children: widget.children,
      ),
    );
  }
}

class AppDrawer extends StatefulWidget {
  final String currentRoute;
  final bool permanent;

  const AppDrawer({
    super.key,
    required this.currentRoute,
    this.permanent = false,
  });

  static const double sidebarWidth = 270;

  @override
  State<AppDrawer> createState() => _AppDrawerState();
}

class _AppDrawerState extends State<AppDrawer> {
  final Map<String, bool> _expandedSections = {};

  @override
  void initState() {
    super.initState();
    for (final section in _sections) {
      if (section.isDropdown) {
        final hasActiveChild = section.items.any((item) => item.route == widget.currentRoute);
        _expandedSections[section.title] = hasActiveChild;
      }
    }
  }

  // ---- palette (all from AppColors / the context palette) ----------------

  /// Text and icon colour for an item whose page is open.
  Color _accent(BuildContext context) =>
      context.isDarkMode ? AppColors.ink300 : AppColors.ink600;

  /// Soft ink tint behind an open sub-item or an active section's icon.
  Color _accentFill(BuildContext context) =>
      AppColors.ink500.withValues(alpha: context.isDarkMode ? 0.22 : 0.10);

  Color _idleIcon(BuildContext context) =>
      context.isDarkMode ? AppColors.ink300 : AppColors.ink500;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    final content = SafeArea(
      child: Column(
        children: [
          _buildHeader(context),

          // --- MENU ITEMS ---
          Expanded(
            child: _MenuList(
              rememberOffset: widget.permanent,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(26, 14, 16, 8),
                  child: Text(
                    'MAIN MENU',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: context.textSubtle,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
                for (final section in _sections)
                  _buildSectionWidget(context, section),
              ],
            ),
          ),

          // --- FOOTER ---
          ValueListenableBuilder<ShellUser?>(
            valueListenable: ShellSession.user,
            builder: (context, user, _) => user == null
                ? const SizedBox.shrink()
                : _buildUserFooter(context, user),
          ),
        ],
      ),
    );

    if (!widget.permanent) {
      return Drawer(
        backgroundColor: scheme.surface,
        elevation: 0,
        child: content,
      );
    }
    return Material(
      color: scheme.surface,
      child: Container(
        width: AppDrawer.sidebarWidth,
        decoration: BoxDecoration(
          border: Border(right: BorderSide(color: context.hairline)),
        ),
        child: content,
      ),
    );
  }

  /// Ink-blue gradient card, the same look as the dashboard's hero banner.
  Widget _buildHeader(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [AppColors.ink700, AppColors.ink600, AppColors.ink500],
          ),
          boxShadow: [
            BoxShadow(
              color: AppColors.ink600
                  .withValues(alpha: context.isDarkMode ? 0.45 : 0.28),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Stack(
          children: [
            // Soft glow in the top-right corner, like the banner's sky.
            Positioned(
              right: -40,
              top: -50,
              child: Container(
                width: 140,
                height: 140,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      AppColors.ink300.withValues(alpha: 0.45),
                      AppColors.ink300.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 8, 14),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.kSurface,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.7),
                        width: 1.5,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.ink900.withValues(alpha: 0.25),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: ClipOval(
                      child: Image.asset(
                        'assets/images/logo_app_icon.png',
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      AppLocalizations.of(context).appTitle,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTypography.heading,
                        fontWeight: FontWeight.w800,
                        fontSize: context.typography.headingSize(17),
                        letterSpacing: -0.4,
                        color: AppColors.kTextOnDark,
                      ),
                    ),
                  ),
                  if (!widget.permanent)
                    IconButton(
                      icon: const Icon(Icons.close_rounded,
                          color: Colors.white, size: 20),
                      onPressed: () => Navigator.of(context).pop(),
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.white.withValues(alpha: 0.16),
                        padding: const EdgeInsets.all(6),
                        minimumSize: Size.zero,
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

  Widget _buildUserFooter(BuildContext context, ShellUser user) {
    final scheme = Theme.of(context).colorScheme;

    return Container(
      margin: const EdgeInsets.fromLTRB(14, 6, 14, 14),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: context.subtleFill,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.hairline),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(2),
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [AppColors.ink400, AppColors.ink600],
              ),
            ),
            child: UserAvatar(
              name: user.name,
              avatarUrl: user.avatarUrl,
              radius: 19,
              backgroundColor: AppColors.ink500,
              textStyle: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  user.name,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                    color: context.textStrong,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 1),
                Text(
                  user.roleLabel,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: _accent(context),
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (ShellSession.onSignOut != null)
            IconButton(
              icon: Icon(Icons.logout_rounded, color: scheme.error, size: 20),
              tooltip: 'Logout',
              onPressed: () => ShellSession.confirmSignOut(context),
              style: IconButton.styleFrom(
                backgroundColor: scheme.error.withValues(alpha: 0.1),
                padding: const EdgeInsets.all(8),
                minimumSize: Size.zero,
              ),
            ),
        ],
      ),
    );
  }

  /// Rounded square behind a section icon, like the dashboard widget icons.
  Widget _iconTile(BuildContext context, IconData icon,
      {required bool selected, required bool active}) {
    final Color fill;
    final Color color;
    if (selected) {
      fill = Colors.white.withValues(alpha: 0.18);
      color = Colors.white;
    } else if (active) {
      fill = _accentFill(context);
      color = _accent(context);
    } else {
      fill = context.subtleFill;
      color = _idleIcon(context);
    }
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, size: 19, color: color),
    );
  }

  /// One top-level row. [selected] paints the ink gradient pill; [active]
  /// (an open child page) tints the icon and label instead.
  Widget _sectionRow(
    BuildContext context, {
    required _DrawerSection section,
    required bool selected,
    required bool active,
    required VoidCallback onTap,
    Widget? trailing,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          gradient: selected
              ? const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [AppColors.ink600, AppColors.ink500],
                )
              : null,
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: AppColors.ink500
                        .withValues(alpha: context.isDarkMode ? 0.4 : 0.3),
                    blurRadius: 14,
                    offset: const Offset(0, 6),
                  ),
                ]
              : null,
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            splashColor: AppColors.ink500.withValues(alpha: 0.12),
            highlightColor: AppColors.ink500.withValues(alpha: 0.06),
            hoverColor: AppColors.ink500.withValues(alpha: 0.05),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  _iconTile(context, section.icon,
                      selected: selected, active: active),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      section.title,
                      style: TextStyle(
                        fontSize: 14,
                        color: selected
                            ? Colors.white
                            : active
                                ? _accent(context)
                                : context.textBody,
                        fontWeight: selected || active
                            ? FontWeight.w700
                            : FontWeight.w600,
                      ),
                    ),
                  ),
                  if (trailing != null) trailing,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSectionWidget(BuildContext context, _DrawerSection section) {
    if (!section.isDropdown) {
      return _sectionRow(
        context,
        section: section,
        selected: widget.currentRoute == section.route,
        active: false,
        onTap: () => _handleNavigation(section.route!),
      );
    }

    // Dropdown Logic
    final bool isExpanded = _expandedSections[section.title] ?? false;
    final bool hasActiveChild =
        section.items.any((item) => item.route == widget.currentRoute);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionRow(
          context,
          section: section,
          selected: false,
          active: hasActiveChild,
          onTap: () {
            setState(() {
              _expandedSections[section.title] = !isExpanded;
            });
          },
          trailing: AnimatedRotation(
            turns: isExpanded ? -0.5 : 0.0,
            duration: const Duration(milliseconds: 200),
            child: Icon(
              Icons.expand_more_rounded,
              size: 20,
              color: hasActiveChild ? _accent(context) : context.textSubtle,
            ),
          ),
        ),
        // Sub-items, hanging off a line under the section's icon tile.
        AnimatedCrossFade(
          firstChild: const SizedBox(width: double.infinity, height: 0),
          secondChild: Padding(
            padding: const EdgeInsets.only(left: 38, right: 12, bottom: 4),
            child: Container(
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: context.hairline, width: 1.5),
                ),
              ),
              child: Column(
                children: [
                  for (final item in section.items)
                    _buildSubItem(context, item),
                ],
              ),
            ),
          ),
          crossFadeState: isExpanded
              ? CrossFadeState.showSecond
              : CrossFadeState.showFirst,
          duration: const Duration(milliseconds: 250),
        ),
      ],
    );
  }

  Widget _buildSubItem(BuildContext context, _DrawerItem item) {
    final bool selected = widget.currentRoute == item.route;

    return Padding(
      padding: const EdgeInsets.only(left: 12, bottom: 2, top: 2),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            decoration: BoxDecoration(
              color: selected ? _accentFill(context) : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                splashColor: AppColors.ink500.withValues(alpha: 0.12),
                highlightColor: AppColors.ink500.withValues(alpha: 0.06),
                hoverColor: AppColors.ink500.withValues(alpha: 0.05),
                onTap: () => _handleNavigation(item.route),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                  child: Row(
                    children: [
                      Icon(
                        item.icon,
                        size: 18,
                        color: selected
                            ? _accent(context)
                            : context.textSubtle,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          item.label,
                          style: TextStyle(
                            fontSize: 13.5,
                            color: selected
                                ? _accent(context)
                                : context.textBody,
                            fontWeight:
                                selected ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // Active marker sitting on the section's vertical line.
          if (selected)
            Positioned(
              left: -13.5,
              top: 10,
              bottom: 10,
              child: Container(
                width: 3,
                decoration: BoxDecoration(
                  color: AppColors.ink500,
                  borderRadius: BorderRadius.circular(3),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.ink500.withValues(alpha: 0.5),
                      blurRadius: 4,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _handleNavigation(String route) {
    if (!widget.permanent) Navigator.of(context).pop();
    if (widget.currentRoute == route) return;
    
    if (!widget.permanent) {
      Navigator.of(context).pushReplacementNamed(route);
      return;
    }

    final navigator = Navigator.of(context);
    final navRoute = navigator.widget.onGenerateRoute
        ?.call(SidebarRouteSettings(name: route));
    if (navRoute != null) {
      navigator.pushReplacement(navRoute);
    } else {
      navigator.pushReplacementNamed(route);
    }
  }
}