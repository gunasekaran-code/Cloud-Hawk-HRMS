import 'dart:math' as math;
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../services/device_permissions.dart';
import '../../models/employee_dashboard.dart';
import '../../routes/app_routes.dart';
import '../../services/api_client.dart';
import '../../services/employee_dashboard_repository.dart';
import '../../services/shell_session.dart';
import '../../theme/app_theme.dart';
import '../../utils/formatters.dart';
import '../../utils/responsive.dart';
import '../../widgets/accent_card.dart';
import '../../widgets/app_loader.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/donut_chart.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/ios_widget.dart';
import '../../widgets/month_calendar.dart';
import '../../widgets/section_card.dart';
import '../../widgets/status_badge.dart';
import '../../widgets/user_avatar.dart';

class EmployeeDashboardScreen extends StatefulWidget {
  /// Defaults to [EmployeeDashboardRepository.instance].
  final EmployeeDashboardRepository? repository;

  const EmployeeDashboardScreen({super.key, this.repository});

  @override
  State<EmployeeDashboardScreen> createState() =>
      _EmployeeDashboardScreenState();
}

class _EmployeeDashboardScreenState extends State<EmployeeDashboardScreen> {
  static const double _gap = 14;

  EmployeeDashboardData? _data;
  Object? _error;
  DateTime _now = DateTime.now();

  /// Keeps the hours worked today counting up while the page is open.
  Timer? _ticker;

  EmployeeDashboardRepository get _repository =>
      widget.repository ?? EmployeeDashboardRepository.instance;

  @override
  void initState() {
    super.initState();
    _load();
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
    // Camera + location for Mark Attendance, asked once after sign-in.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) DevicePermissions.instance.askAfterSignIn(context);
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final data = await _repository.load();
      if (!mounted) return;
      setState(() {
        _data = data;
        _error = null;
        _now = DateTime.now();
      });
      ShellSession.unreadMessages.value = data.unreadMessages;
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  /// Opens a related page, then reloads so the dashboard reflects anything
  /// done there (check-in, a new leave, a closed ticket).
  Future<void> _open(String route) async {
    await Navigator.of(context).pushNamed(route);
    if (mounted) await _load();
  }

  /// Check-in and check-out need a selfie and location, taken on the Mark
  /// Attendance page.
  Future<void> _openMarkAttendance() => _open(AppRoutes.markAttendance);

  @override
  Widget build(BuildContext context) {
    final data = _data;

    return AppShell(
      currentRoute: AppRoutes.dashboard,
      title: 'Dashboard',
      titleWidget: const AppLogo(),
      body: data != null
          ? RefreshIndicator(
              onRefresh: _load,
              child: _buildContent(context, data),
            )
          : _error != null
              ? _buildError()
              : const AppLoader(message: 'Loading your dashboard…'),
    );
  }

  Widget _buildError() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          EmptyState(
            icon: Icons.cloud_off_rounded,
            title: "Couldn't load your dashboard",
            message: _error is ApiException
                ? (_error as ApiException).message
                : 'Check your connection and try again.',
          ),
          OutlinedButton(
            onPressed: () {
              setState(() => _error = null);
              _load();
            },
            child: const Text('Try again'),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(BuildContext context, EmployeeDashboardData data) {
    final now = _now;
    final gutter = responsiveValue<double>(
      context,
      mobile: 12,
      tablet: 20,
      desktop: 24,
    );

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 28 + context.navBarClearance),
      children: [
        DashboardHero(
          firstName: data.employee.firstName,
          now: now,
          today: data.today,
          busy: false,
          onCheckIn: _openMarkAttendance,
          onCheckOut: _openMarkAttendance,
        ),
        const SizedBox(height: _gap + 4),
        IosWidgetGrid(
          spacing: _gap,
          tiles: _buildWidgets(data, now),
        ),
        const SizedBox(height: _gap),
        LayoutBuilder(
          builder: (context, constraints) =>
              _buildSections(data, now, constraints.maxWidth),
        ),
      ],
    );
  }

  /// Home-screen widgets in an order that packs without gaps at 2, 4 and 6
  /// cells across (12 cells in all): phones, tablets and the web.
  List<IosWidgetTile> _buildWidgets(EmployeeDashboardData data, DateTime now) {
    final workingDays = data.month.workingDays;
    final tasks = data.tasks;

    return [
      IosWidgetTile(
        size: IosWidgetSize.medium,
        child: ShortcutsWidget(actions: [
          QuickAction(
            label: 'Mark Attendance',
            icon: Icons.photo_camera_outlined,
            color: AppColors.ink500,
            onTap: _openMarkAttendance,
          ),
          QuickAction(
            label: 'Apply Leave',
            icon: Icons.edit_calendar_outlined,
            color: AppColors.sky,
            onTap: () => _open(AppRoutes.myLeave),
          ),
          QuickAction(
            label: 'Claim Expense',
            icon: Icons.receipt_long_outlined,
            color: AppColors.kSuccess,
            onTap: () => _open(AppRoutes.myReimbursements),
          ),
          QuickAction(
            label: 'Help Desk',
            icon: Icons.support_rounded,
            color: AppColors.gold500,
            onTap: () => _open(AppRoutes.helpDesk),
          ),
        ]),
      ),
      IosWidgetTile(
        child: TodayHoursWidget(
          today: data.today,
          now: now,
          onTap: _openMarkAttendance,
        ),
      ),
      IosWidgetTile(child: AttendanceRingWidget(data: data)),
      IosWidgetTile(
        size: IosWidgetSize.medium,
        child: MonthHoursWidget(data: data, now: now),
      ),
      IosWidgetTile(
        child: IosStatWidget(
          label: 'Present',
          value: '${data.daysAttended}',
          caption: 'of $workingDays working days',
          icon: Icons.check_circle_rounded,
          accent: AppColors.ink500,
          onTap: () => _open(AppRoutes.attendanceHistory),
        ),
      ),
      IosWidgetTile(
        child: IosStatWidget(
          label: 'Late',
          value: '${data.countWithToday(AttendanceStatus.late)}',
          caption: 'days this month',
          icon: Icons.alarm_rounded,
          accent: AppColors.gold600,
          onTap: () => _open(AppRoutes.attendanceHistory),
        ),
      ),
      IosWidgetTile(
        child: NextHolidayWidget(
          holidays: data.upcomingHolidays(now),
          onTap: () => _open(AppRoutes.holidays),
        ),
      ),
      IosWidgetTile(
        child: IosStatWidget(
          label: 'Tasks',
          value: '${data.openTasks}',
          caption: tasks.isEmpty ? 'All clear' : tasks.first.title,
          icon: Icons.checklist_rounded,
          accent: AppColors.violet,
          onTap: () => _open(AppRoutes.myTasks),
        ),
      ),
      IosWidgetTile(
        child: IosStatWidget(
          label: 'Tickets',
          value: '${data.openTickets}',
          caption: 'open at help desk',
          icon: Icons.headset_mic_outlined,
          accent: AppColors.sky,
          onTap: () => _open(AppRoutes.helpDesk),
        ),
      ),
      IosWidgetTile(
        child: IosStatWidget(
          label: 'Leaves',
          value: '${data.pendingLeaves}',
          caption: 'awaiting approval',
          icon: Icons.hourglass_empty_rounded,
          accent: AppColors.rose,
          onTap: () => _open(AppRoutes.myLeave),
        ),
      ),
    ];
  }

  /// One column on phones, in the reference order; two or three balanced
  /// columns on wider screens, with the attendance table full width below.
  Widget _buildSections(EmployeeDashboardData data, DateTime now, double width) {
    final hours = WorkingHoursCard(data: data, now: now);
    final payslip = PayslipCard(
      payslip: data.payslip,
      onViewPayslip: () => _open(AppRoutes.payslip),
    );
    final status = TodayStatusCard(data: data, now: now);
    final chart = MonthChartCard(data: data);
    final summary = MonthSummaryCard(data: data);
    final timeline = TodayTimelineCard(today: data.today);
    final notice = LatestNoticeCard(
      notices: data.notices,
      onViewAll: () => _open(AppRoutes.noticeBoard),
    );
    final tasks = MyTasksCard(
      tasks: data.tasks,
      onViewAll: () => _open(AppRoutes.myTasks),
    );
    final calendar = HolidayCalendarCard(holidays: data.holidays, now: now);
    final upcoming = UpcomingHolidaysCard(
      holidays: data.upcomingHolidays(now),
      onViewAll: () => _open(AppRoutes.holidays),
    );
    final attendance = RecentAttendanceCard(
      data: data,
      now: now,
      onViewAll: () => _open(AppRoutes.attendanceHistory),
    );
    final celebrations = CelebrationsCard(
      celebrations: data.celebrations,
      now: now,
    );

    final columns = width >= 1100 ? 3 : (width >= 700 ? 2 : 1);
    final layout = switch (columns) {
      1 => [
          [hours, payslip, status, chart, summary, timeline, notice, tasks,
            calendar, upcoming, attendance, celebrations],
        ],
      2 => [
          [status, timeline, hours, payslip, notice, tasks, celebrations],
          [chart, summary, calendar, upcoming],
        ],
      _ => [
          [status, timeline, hours, payslip, tasks],
          [chart, summary, notice],
          [calendar, upcoming, celebrations],
        ],
    };

    Widget stack(List<Widget> cards) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < cards.length; i++) ...[
              if (i > 0) const SizedBox(height: _gap),
              cards[i],
            ],
          ],
        );

    if (columns == 1) return stack(layout.single);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < layout.length; i++) ...[
              if (i > 0) const SizedBox(width: _gap),
              Expanded(child: stack(layout[i])),
            ],
          ],
        ),
        const SizedBox(height: _gap),
        attendance,
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// SHARED PIECES
// ---------------------------------------------------------------------------

/// Chart colour and badge tone for each attendance status.
extension AttendanceStatusStyle on AttendanceStatus {
  Color get color => switch (this) {
        AttendanceStatus.present => AppColors.emerald,
        AttendanceStatus.late => AppColors.gold500,
        AttendanceStatus.halfDay => AppColors.sky,
        AttendanceStatus.leave => AppColors.slate500,
        AttendanceStatus.wfh => AppColors.violet,
        AttendanceStatus.absent => AppColors.rose,
      };

  BadgeTone get tone => switch (this) {
        AttendanceStatus.present => BadgeTone.success,
        AttendanceStatus.late => BadgeTone.warning,
        AttendanceStatus.halfDay || AttendanceStatus.wfh => BadgeTone.info,
        AttendanceStatus.leave => BadgeTone.neutral,
        AttendanceStatus.absent => BadgeTone.danger,
      };
}

/// A centred label / big value / caption stack, as in the payslip and
/// today's-status cards.
class MetricBlock extends StatelessWidget {
  final String label;
  final IconData? icon;
  final String value;
  final Color? valueColor;
  final String? caption;
  final double valueSize;

  const MetricBlock({
    super.key,
    required this.label,
    required this.value,
    this.icon,
    this.valueColor,
    this.caption,
    this.valueSize = 22,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text.rich(
          TextSpan(children: [
            if (icon != null)
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Icon(icon, size: 15, color: context.textBody),
                ),
              ),
            TextSpan(text: label),
          ]),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13.5, color: context.textBody),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            maxLines: 1,
            style: TextStyle(
              fontFamily: AppTypography.heading,
              fontSize: valueSize,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              color: valueColor ?? context.textStrong,
            ),
          ),
        ),
        if (caption != null) ...[
          const SizedBox(height: 2),
          Text(
            caption!,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11.5, color: context.textSubtle),
          ),
        ],
      ],
    );
  }
}

/// Lays out four [MetricBlock]s two by two.
class MetricGrid extends StatelessWidget {
  final List<Widget> children;
  const MetricGrid({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var row = 0; row * 2 < children.length; row++) ...[
          if (row > 0) const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: children[row * 2]),
              const SizedBox(width: 8),
              Expanded(
                child: row * 2 + 1 < children.length
                    ? children[row * 2 + 1]
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// A small tinted icon square, as on list rows.
class TintedIcon extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;

  const TintedIcon({
    super.key,
    required this.icon,
    required this.color,
    this.size = 44,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: context.isDarkMode ? 0.2 : 0.12),
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: Icon(icon, color: color, size: size * 0.5),
    );
  }
}

/// A one-line muted message for a section with nothing in it.
class SectionEmptyText extends StatelessWidget {
  final String text;
  final IconData? icon;
  const SectionEmptyText(this.text, {super.key, this.icon});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        if (icon != null) ...[
          Icon(icon, size: 18, color: context.textBody),
          const SizedBox(width: 6),
        ],
        Expanded(
          child: Text(
            text,
            style: TextStyle(fontSize: 14, color: context.textBody),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// WELCOME BANNER
// ---------------------------------------------------------------------------

/// Part of the day on the device's clock, which picks the hero banner's
/// artwork, sky colours and greeting.
enum DayPart {
  morning,
  afternoon,
  evening,
  night;

  /// 05:00–11:59 morning, 12:00–16:59 afternoon, 17:00–19:59 evening,
  /// otherwise night.
  static DayPart of(DateTime time) {
    final hour = time.hour;
    if (hour >= 5 && hour < 12) return DayPart.morning;
    if (hour >= 12 && hour < 17) return DayPart.afternoon;
    if (hour >= 17 && hour < 20) return DayPart.evening;
    return DayPart.night;
  }
}

/// How the banner looks for one [DayPart], all from the app's palette.
class _HeroScene {
  final String asset;
  final String greeting;
  final String label;

  /// Sky gradient, top-left to bottom-right; same stops for every scene so
  /// the banner can blend smoothly from one to the next.
  final List<Color> sky;
  final Color shadow;
  final Color topGlow;
  final Color bottomGlow;

  /// How strongly the painted stars show, 0 (none) to 1 (full night sky).
  final double stars;

  const _HeroScene({
    required this.asset,
    required this.greeting,
    required this.label,
    required this.sky,
    required this.shadow,
    required this.topGlow,
    required this.bottomGlow,
    this.stars = 0,
  });

  static const List<double> skyStops = [0, 0.35, 0.72, 1];

  static const Map<DayPart, _HeroScene> all = {
    DayPart.morning: _HeroScene(
      asset: 'assets/images/banner_morning.webp',
      greeting: 'Good morning',
      label: 'Morning',
      // Blue sky warming to sunrise gold in the far corner.
      sky: [AppColors.ink600, AppColors.ink500, AppColors.ink400, AppColors.gold300],
      shadow: AppColors.ink500,
      topGlow: AppColors.gold300,
      bottomGlow: AppColors.gold400,
    ),
    DayPart.afternoon: _HeroScene(
      asset: 'assets/images/banner_afternoon.webp',
      greeting: 'Good afternoon',
      label: 'Afternoon',
      sky: [AppColors.ink700, AppColors.ink600, AppColors.ink500, AppColors.ink400],
      shadow: AppColors.ink600,
      topGlow: AppColors.ink300,
      bottomGlow: AppColors.gold400,
    ),
    DayPart.evening: _HeroScene(
      asset: 'assets/images/banner_evening.webp',
      greeting: 'Good evening',
      label: 'Evening',
      // Dusk: deepening blue with the last sunset gold in the far corner.
      sky: [AppColors.ink800, AppColors.ink700, AppColors.ink500, AppColors.gold500],
      shadow: AppColors.ink700,
      topGlow: AppColors.gold400,
      bottomGlow: AppColors.gold500,
      stars: 0.5,
    ),
    DayPart.night: _HeroScene(
      asset: 'assets/images/banner_night.webp',
      greeting: 'Good night',
      label: 'Night',
      // Deep night blue.
      sky: [AppColors.ink950, AppColors.ink900, AppColors.ink800, AppColors.ink700],
      shadow: AppColors.ink900,
      topGlow: AppColors.ink500,
      bottomGlow: AppColors.ink600,
      stars: 1,
    ),
  };
}

class DashboardHero extends StatelessWidget {
  final String firstName;
  final DateTime now;
  final TodayAttendance today;

  /// A check-in or check-out is in flight.
  final bool busy;
  final VoidCallback onCheckIn;
  final VoidCallback onCheckOut;

  const DashboardHero({
    super.key,
    required this.firstName,
    required this.now,
    required this.today,
    required this.busy,
    required this.onCheckIn,
    required this.onCheckOut,
  });

  static const Duration _sceneChange = Duration(milliseconds: 900);

  _HeroScene get _scene => _HeroScene.all[DayPart.of(now)]!;

  @override
  Widget build(BuildContext context) {
    final scene = _scene;

    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      final Widget content;
      if (width >= 860) {
        content = _buildWide(width);
      } else if (width >= 560) {
        content = _buildMedium(width);
      } else {
        content = _buildNarrow(width);
      }

      return AnimatedContainer(
        duration: _sceneChange,
        curve: Curves.easeInOut,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          // Tighter corners on phones so the card doesn't look like a pill.
          borderRadius: BorderRadius.circular(width < 560 ? 22 : 28),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: scene.sky,
            stops: _HeroScene.skyStops,
          ),
          boxShadow: [
            BoxShadow(
              color: scene.shadow.withValues(alpha: 0.32),
              blurRadius: 32,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        child: Stack(
          children: [
            ..._buildBackdrop(width, scene),
            content,
          ],
        ),
      );
    });
  }

  /// Soft light, stars at night and drifting clouds behind the content.
  List<Widget> _buildBackdrop(double width, _HeroScene scene) {
    Widget glow(Color color, double alpha, double w, double h) => IgnorePointer(
          child: AnimatedContainer(
            duration: _sceneChange,
            curve: Curves.easeInOut,
            width: w,
            height: h,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(colors: [
                color.withValues(alpha: alpha),
                color.withValues(alpha: 0),
              ]),
            ),
          ),
        );

    return [
      Positioned.fill(
        child: IgnorePointer(
          child: AnimatedOpacity(
            duration: _sceneChange,
            opacity: scene.stars,
            child: const CustomPaint(painter: _StarsPainter()),
          ),
        ),
      ),
      // Sky glow behind where the artwork sits.
      Positioned(
        top: -120,
        right: width >= 860 ? width * 0.22 : -80,
        child: glow(scene.topGlow, 0.45, 360, 360),
      ),
      Positioned(
        bottom: -60,
        left: -40,
        child: glow(scene.bottomGlow, 0.18, 260, 200),
      ),
      Positioned(
        right: -24,
        bottom: -18,
        // Background clouds dim as the stars come out.
        child: _SoftCloud(width: math.min(280, width * 0.5), opacity: 0.32 - 0.16 * scene.stars),
      ),
      Positioned(
        left: width * 0.28,
        bottom: -30,
        child: _SoftCloud(width: math.min(220, width * 0.4), opacity: 0.16 - 0.08 * scene.stars),
      ),
      Positioned(
        left: -36,
        top: 18,
        child: _SoftCloud(width: math.min(150, width * 0.3), opacity: 0.10),
      ),
    ];
  }

  // ---- layouts -------------------------------------------------------------

  Widget _buildWide(double width) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 30, 32, 30),
      child: Row(
        children: [
          Expanded(flex: 5, child: _buildGreeting(titleSize: 32)),
          _HeroArt(scene: _scene, width: math.min(360, width * 0.30)),
          const SizedBox(width: 48),
          SizedBox(
            width: 250,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildButton(),
                const SizedBox(height: 12),
                _buildCaption(center: true),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMedium(double width) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(26, 26, 26, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: _buildGreeting(titleSize: width >= 700 ? 28 : 26)),
              const SizedBox(width: 12),
              _HeroArt(scene: _scene, width: math.min(290, width * 0.42)),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(child: _buildButton()),
              const SizedBox(width: 16),
              Flexible(child: _buildCaption()),
            ],
          ),
        ],
      ),
    );
  }

  /// Phones: greeting (name on its own line) and a short date beside the
  /// artwork, then the status pill, button and caption at full width.
  Widget _buildNarrow(double width) {
    final small = width < 360;
    final padding = small ? 16.0 : 18.0;
    final inner = width - padding * 2;

    return Padding(
      padding: EdgeInsets.fromLTRB(padding, 18, padding, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _buildGreeting(
                  titleSize: small ? 19 : 21,
                  compact: true,
                  showStatus: false,
                  splitName: true,
                ),
              ),
              const SizedBox(width: 8),
              _HeroArt(scene: _scene, width: math.min(150, inner * 0.38)),
            ],
          ),
          const SizedBox(height: 12),
          Align(alignment: Alignment.centerLeft, child: _buildStatusPill(compact: true)),
          const SizedBox(height: 16),
          _buildButton(compact: true),
          const SizedBox(height: 10),
          _buildCaption(center: true, compact: true),
        ],
      ),
    );
  }

  // ---- pieces --------------------------------------------------------------

  /// Greeting and date, then the status pill unless [showStatus] is off
  /// (phones place the pill themselves, below the artwork). [splitName] puts
  /// the name on its own line and shortens the date, for narrow columns.
  Widget _buildGreeting({
    required double titleSize,
    bool compact = false,
    bool showStatus = true,
    bool splitName = false,
  }) {
    final title = Text(
      splitName
          ? '${_scene.greeting},\n$firstName 👋'
          : '${_scene.greeting}, $firstName 👋',
      style: TextStyle(
        fontFamily: AppTypography.heading,
        fontSize: titleSize,
        height: 1.15,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.6,
        color: Colors.white,
        shadows: [
          Shadow(
            color: AppColors.ink900.withValues(alpha: 0.35),
            blurRadius: 12,
            offset: const Offset(0, 2),
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Split titles keep their two lines on tiny phones, shrinking a
        // touch instead of wrapping "Good afternoon," onto a third.
        if (splitName)
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: title)
        else
          title,
        SizedBox(height: compact ? 8 : 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(Icons.calendar_month_outlined,
                  size: compact ? 15 : 18, color: Colors.white.withValues(alpha: 0.85)),
            ),
            SizedBox(width: compact ? 6 : 8),
            Flexible(
              child: Text(
                DateFormat(splitName ? 'EEE, dd MMM yyyy' : 'EEEE, dd MMMM yyyy')
                    .format(now),
                style: TextStyle(
                  fontSize: compact ? 13.5 : 17,
                  height: 1.3,
                  fontWeight: FontWeight.w500,
                  color: Colors.white.withValues(alpha: 0.92),
                ),
              ),
            ),
          ],
        ),
        if (showStatus) ...[
          SizedBox(height: compact ? 14 : 18),
          _buildStatusPill(),
        ],
      ],
    );
  }

  Widget _buildStatusPill({bool compact = false}) {
    final String label;
    final Color dot;
    if (today.checkIn == null) {
      label = 'Not checked in yet';
      dot = AppColors.gold500;
    } else if (today.isWorking) {
      label = "You're currently working";
      dot = AppColors.emerald;
    } else {
      label = 'Day complete';
      dot = AppColors.ink400;
    }

    return Container(
      padding: compact
          ? const EdgeInsets.fromLTRB(10, 6, 13, 6)
          : const EdgeInsets.fromLTRB(12, 8, 16, 8),
      decoration: BoxDecoration(
        // A whisper of the dot's colour over white, like frosted glass.
        color: Color.alphaBlend(dot.withValues(alpha: 0.16), Colors.white),
        borderRadius: BorderRadius.circular(99),
        boxShadow: [
          BoxShadow(
            color: dot.withValues(alpha: 0.22),
            blurRadius: 14,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: compact ? 8 : 10,
            height: compact ? 8 : 10,
            decoration: BoxDecoration(
              color: dot,
              shape: BoxShape.circle,
              boxShadow: [BoxShadow(color: dot.withValues(alpha: 0.6), blurRadius: 6)],
            ),
          ),
          SizedBox(width: compact ? 7 : 9),
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                fontSize: compact ? 12.5 : 14,
                fontWeight: FontWeight.w700,
                color: AppColors.slate800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCaption({bool center = false, bool compact = false}) {
    final String text;
    final IconData icon;
    if (today.checkIn == null) {
      text = 'Start your day with a selfie check-in';
      icon = Icons.wb_sunny_outlined;
    } else if (today.isWorking) {
      text = 'Your shift is in progress';
      icon = Icons.schedule_rounded;
    } else {
      text = 'See you tomorrow';
      icon = Icons.nightlight_outlined;
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: center ? MainAxisAlignment.center : MainAxisAlignment.start,
      children: [
        Icon(icon, size: compact ? 15 : 17, color: Colors.white.withValues(alpha: 0.85)),
        SizedBox(width: compact ? 6 : 7),
        Flexible(
          child: Text(
            text,
            textAlign: center ? TextAlign.center : TextAlign.start,
            style: TextStyle(
              fontSize: compact ? 12.5 : 14,
              fontWeight: FontWeight.w500,
              color: Colors.white.withValues(alpha: 0.88),
            ),
          ),
        ),
      ],
    );
  }

  /// The check-in / check-out button; [compact] is the phone size.
  Widget _buildButton({bool compact = false}) {
    final String label;
    final VoidCallback? onPressed;
    if (today.checkIn == null) {
      label = 'Check In';
      onPressed = onCheckIn;
    } else if (today.isWorking) {
      label = 'Check Out';
      onPressed = onCheckOut;
    } else {
      label = 'Checked out at ${formatTime(today.checkOut!)}';
      onPressed = null;
    }

    final radius = compact ? 14.0 : 16.0;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: AppColors.ink900.withValues(alpha: 0.2),
            blurRadius: compact ? 14 : 18,
            offset: Offset(0, compact ? 5 : 7),
          ),
        ],
      ),
      child: SizedBox(
        height: compact ? 46 : 52,
        child: ElevatedButton(
          onPressed: busy ? null : onPressed,
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.white,
            foregroundColor: AppColors.ink900,
            disabledBackgroundColor: Colors.white.withValues(alpha: 0.8),
            disabledForegroundColor: AppColors.slate600,
            overlayColor: AppColors.ink500,
            elevation: 0,
            padding: EdgeInsets.symmetric(horizontal: compact ? 14 : 18),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radius),
              side: BorderSide(color: AppColors.ink200.withValues(alpha: 0.9), width: 1.2),
            ),
          ),
          child: busy
              ? SizedBox(
                  width: compact ? 18 : 22,
                  height: compact ? 18 : 22,
                  child: const CircularProgressIndicator(strokeWidth: 2.5),
                )
              : FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.photo_camera_outlined, size: compact ? 19 : 22),
                      SizedBox(width: compact ? 8 : 10),
                      Text(
                        label,
                        style: TextStyle(
                          fontFamily: AppTypography.heading,
                          fontSize: compact ? 15.5 : 17.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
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

/// A soft white cloud drawn behind the banner content.
class _SoftCloud extends StatelessWidget {
  final double width;
  final double opacity;

  const _SoftCloud({required this.width, required this.opacity});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: CustomPaint(
        size: Size(width, width * 0.46),
        painter: _SoftCloudPainter(opacity),
      ),
    );
  }
}

class _SoftCloudPainter extends CustomPainter {
  final double opacity;
  const _SoftCloudPainter(this.opacity);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    // Puffs over a flat base, as fractions of the box.
    final path = Path()
      ..addOval(Rect.fromCircle(center: Offset(w * 0.24, h * 0.66), radius: h * 0.30))
      ..addOval(Rect.fromCircle(center: Offset(w * 0.44, h * 0.44), radius: h * 0.42))
      ..addOval(Rect.fromCircle(center: Offset(w * 0.68, h * 0.54), radius: h * 0.34))
      ..addOval(Rect.fromCircle(center: Offset(w * 0.84, h * 0.72), radius: h * 0.22))
      ..addRRect(RRect.fromLTRBR(w * 0.08, h * 0.62, w * 0.96, h, Radius.circular(h * 0.3)));

    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.white.withValues(alpha: opacity),
          AppColors.ink100.withValues(alpha: opacity * 0.45),
        ],
      ).createShader(Offset.zero & size)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_SoftCloudPainter oldDelegate) => oldDelegate.opacity != opacity;
}

/// A light scatter of stars for the night sky, at fixed spots so they
/// don't jump between frames.
class _StarsPainter extends CustomPainter {
  const _StarsPainter();

  // (x, y, radius) as fractions of the banner.
  static const List<(double, double, double)> _stars = [
    (0.06, 0.18, 1.4), (0.14, 0.62, 1.0), (0.22, 0.12, 1.1), (0.31, 0.80, 0.9),
    (0.38, 0.22, 1.5), (0.46, 0.08, 1.0), (0.52, 0.70, 1.2), (0.58, 0.30, 0.9),
    (0.66, 0.12, 1.3), (0.72, 0.86, 1.0), (0.79, 0.20, 1.1), (0.86, 0.58, 1.4),
    (0.92, 0.10, 1.0), (0.96, 0.40, 0.9), (0.10, 0.90, 1.2), (0.42, 0.52, 0.8),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final glow = Paint()
      ..color = AppColors.ink100.withValues(alpha: 0.35)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);
    final dot = Paint()..color = AppColors.ink50.withValues(alpha: 0.9);
    for (final (x, y, r) in _stars) {
      final c = Offset(x * size.width, y * size.height);
      canvas.drawCircle(c, r * 3, glow);
      canvas.drawCircle(c, r, dot);
    }
  }

  @override
  bool shouldRepaint(_StarsPainter oldDelegate) => false;
}

/// The time-of-day artwork. Rises and fades in once when the dashboard
/// opens, then cross-fades to the next scene when the part of the day
/// changes. All scenes are decoded up front so the switch never flashes.
class _HeroArt extends StatefulWidget {
  final _HeroScene scene;
  final double width;

  const _HeroArt({required this.scene, required this.width});

  /// Width over height; every scene is drawn into this box so the layout
  /// stays put when the artwork changes.
  static const double aspectRatio = 2.1;

  @override
  State<_HeroArt> createState() => _HeroArtState();
}

class _HeroArtState extends State<_HeroArt> {
  bool _precached = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_precached) return;
    _precached = true;
    for (final scene in _HeroScene.all.values) {
      precacheImage(AssetImage(scene.asset), context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scene = widget.scene;

    return IgnorePointer(
      child: SizedBox(
        width: widget.width,
        height: widget.width / _HeroArt.aspectRatio,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 900),
          curve: Curves.easeOutCubic,
          builder: (context, t, child) => Opacity(
            opacity: t,
            child: Transform.translate(
              offset: Offset(0, 16 * (1 - t)),
              child: Transform.scale(scale: 0.92 + 0.08 * t, child: child),
            ),
          ),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 800),
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeIn,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.96, end: 1).animate(animation),
                child: child,
              ),
            ),
            child: Image.asset(
              scene.asset,
              key: ValueKey(scene.asset),
              width: widget.width,
              height: widget.width / _HeroArt.aspectRatio,
              fit: BoxFit.contain,
              // Smooth downscaling of the high-resolution artwork.
              filterQuality: FilterQuality.high,
              semanticLabel: 'Cloud Hawk · ${scene.label}',
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// HOME-SCREEN WIDGETS
// ---------------------------------------------------------------------------

class QuickAction {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const QuickAction({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
  });
}

/// A medium widget of up to four shortcut buttons, two by two, in the style
/// of the iOS Shortcuts widget.
class ShortcutsWidget extends StatelessWidget {
  final List<QuickAction> actions;
  const ShortcutsWidget({super.key, required this.actions});

  @override
  Widget build(BuildContext context) {
    Widget button(QuickAction a) => IosWidgetCard(
          radius: 16,
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color.lerp(a.color, Colors.white, 0.18)!, a.color],
          ),
          onTap: a.onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(a.icon, size: 19),
              Text(
                a.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.1,
                ),
              ),
            ],
          ),
        );

    Widget row(int start) => Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = start; i < start + 2; i++) ...[
                if (i > start) const SizedBox(width: 8),
                Expanded(
                  child: i < actions.length
                      ? button(actions[i])
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        );

    return IosWidgetCard(
      padding: const EdgeInsets.all(10),
      child: Column(
        children: [row(0), const SizedBox(height: 8), row(2)],
      ),
    );
  }
}

/// Small widget for hours worked today, filled green while checked in.
class TodayHoursWidget extends StatelessWidget {
  final TodayAttendance today;
  final DateTime now;
  final VoidCallback? onTap;

  const TodayHoursWidget({
    super.key,
    required this.today,
    required this.now,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final (List<Color> colors, String caption) = today.isWorking
        ? (
            [AppColors.emerald, AppColors.kSuccess],
            'Working since ${formatTime(today.checkIn!)}',
          )
        : today.isDone
            ? (
                [AppColors.ink400, AppColors.ink600],
                'Checked out ${formatTime(today.checkOut!)}',
              )
            : (
                [AppColors.slate400, AppColors.slate600],
                'Not checked in',
              );

    return IosWidgetCard(
      onTap: onTap,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: colors,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          IosWidgetHeader(
            title: 'Today',
            icon: Icons.access_time_filled_rounded,
            accent: Colors.white,
            trailing: today.isWorking
                ? const _Dot(color: Colors.white)
                : null,
          ),
          const Spacer(),
          IosWidgetValue(formatClock(today.workedAt(now)), size: 34),
          const SizedBox(height: 3),
          Text(
            caption,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Colors.white.withValues(alpha: 0.85),
            ),
          ),
        ],
      ),
    );
  }
}

/// Small widget: share of working days attended, as an Activity-style ring.
class AttendanceRingWidget extends StatelessWidget {
  final EmployeeDashboardData data;
  const AttendanceRingWidget({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final workingDays = data.month.workingDays;
    final ratio = workingDays == 0 ? 0.0 : data.daysAttended / workingDays;

    return IosWidgetCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const IosWidgetHeader(
            title: 'Attendance',
            icon: Icons.show_chart_rounded,
            accent: AppColors.kSuccess,
          ),
          const SizedBox(height: 8),
          Expanded(
            child: IosRing(
              value: ratio,
              color: AppColors.kSuccess,
              strokeWidth: 9,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${(ratio * 100).round()}%',
                  style: TextStyle(
                    fontFamily: AppTypography.heading,
                    fontSize: context.typography.headingSize(20),
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                    color: context.textStrong,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Medium widget: hours worked this month against the target, in the style
/// of the iOS Screen Time widget.
class MonthHoursWidget extends StatelessWidget {
  final EmployeeDashboardData data;
  final DateTime now;

  const MonthHoursWidget({super.key, required this.data, required this.now});

  @override
  Widget build(BuildContext context) {
    final target = data.month.target;
    final worked = data.monthWorked(now);
    final ratio =
        target.inSeconds == 0 ? 0.0 : worked.inSeconds / target.inSeconds;
    final remaining = target - worked;

    return IosWidgetCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          IosWidgetHeader(
            title: 'Month Hours',
            icon: Icons.history_rounded,
            accent: AppColors.sky,
            trailing: Text(
              '${(ratio * 100).toStringAsFixed(1)}%',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: context.textStrong,
              ),
            ),
          ),
          const Spacer(),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Flexible(
                child: IosWidgetValue(
                  formatClock(worked),
                  size: 34,
                  color: context.textStrong,
                ),
              ),
              const SizedBox(width: 6),
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '/ ${formatClock(target)}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: context.textSubtle,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            remaining.isNegative
                ? '${formatClock(-remaining)} over target'
                : '${formatClock(remaining)} to go',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: context.textSubtle,
            ),
          ),
          const SizedBox(height: 8),
          IosProgressBar(
            value: ratio,
            color: AppColors.sky,
            track: AppColors.sky.withValues(
              alpha: context.isDarkMode ? 0.22 : 0.14,
            ),
          ),
        ],
      ),
    );
  }
}

/// Small widget for the next holiday, laid out like the iOS Calendar
/// widget: weekday in red, the date large, the name under it.
class NextHolidayWidget extends StatelessWidget {
  /// Soonest first.
  final List<Holiday> holidays;
  final VoidCallback? onTap;

  const NextHolidayWidget({super.key, required this.holidays, this.onTap});

  @override
  Widget build(BuildContext context) {
    final next = holidays.isEmpty ? null : holidays.first;

    return IosWidgetCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            next == null
                ? 'HOLIDAYS'
                : DateFormat('EEEE').format(next.date).toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.4,
              color: AppColors.rose,
            ),
          ),
          if (next != null)
            IosWidgetValue(
              DateFormat('d').format(next.date),
              size: 38,
              color: context.textStrong,
            ),
          const Spacer(),
          Text(
            next?.name ?? 'None coming up',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              height: 1.2,
              fontWeight: FontWeight.w700,
              color: context.textStrong,
            ),
          ),
          if (next != null)
            Text(
              DateFormat('MMMM').format(next.date),
              maxLines: 1,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: context.textSubtle,
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// ATTENDANCE
// ---------------------------------------------------------------------------

/// Hours worked this month against the month's target.
class WorkingHoursCard extends StatelessWidget {
  final EmployeeDashboardData data;
  final DateTime now;

  const WorkingHoursCard({super.key, required this.data, required this.now});

  @override
  Widget build(BuildContext context) {
    final month = data.month;
    final worked = data.monthWorked(now);
    final target = month.target;
    final ratio = target.inSeconds == 0 ? 0.0 : worked.inSeconds / target.inSeconds;
    final remaining = target - worked;

    return SectionCard(
      title: 'Monthly Working Hours',
      icon: Icons.schedule_rounded,
      spacing: 6,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text.rich(
            TextSpan(children: [
              const TextSpan(text: 'Target '),
              TextSpan(
                text: formatClock(target),
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: context.textStrong,
                ),
              ),
              TextSpan(
                text: ' (${month.workingDays} days × '
                    '${month.hoursPerDay.inHours}h)',
              ),
            ]),
            style: TextStyle(fontSize: 14, color: context.textBody),
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(
                      text: formatClock(worked),
                      style: TextStyle(
                        fontFamily: AppTypography.heading,
                        fontSize: context.typography.headingSize(26),
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.5,
                        color: AppColors.kSuccess,
                      ),
                    ),
                    TextSpan(text: ' / ${formatClock(target)} worked'),
                  ]),
                  style: TextStyle(fontSize: 15, color: context.textBody),
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${(ratio * 100).toStringAsFixed(1)}%',
                    style: TextStyle(
                      fontFamily: AppTypography.heading,
                      fontSize: context.typography.headingSize(17),
                      fontWeight: FontWeight.w800,
                      color: context.textStrong,
                    ),
                  ),
                  Text(
                    remaining.isNegative
                        ? '${formatClock(-remaining)} over'
                        : '${formatClock(remaining)} remaining',
                    style: TextStyle(fontSize: 12.5, color: context.textBody),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: ratio.clamp(0.0, 1.0),
              minHeight: 8,
              color: AppColors.kSuccess,
              backgroundColor: context.mutedFill,
            ),
          ),
        ],
      ),
    );
  }
}

/// Check-in, check-out and hours so far today.
class TodayStatusCard extends StatelessWidget {
  final EmployeeDashboardData data;
  final DateTime now;

  const TodayStatusCard({super.key, required this.data, required this.now});

  @override
  Widget build(BuildContext context) {
    final today = data.today;
    final status = data.todayStatus;
    final worked = today.workedAt(now);
    final overtime = worked - data.month.hoursPerDay;

    final (String stateLabel, Color stateColor) = today.isWorking
        ? ('Working', AppColors.kSuccess)
        : today.isDone
            ? ('Checked out', AppColors.ink500)
            : ('Not checked in', AppColors.slate500);

    final footer = today.isWorking
        ? 'Live · auto-tracked from check-in'
        : today.isDone
            ? 'Day complete'
            : 'Check in to start tracking';

    return SectionCard(
      title: "Today's Status",
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: stateColor.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _Dot(color: stateColor),
            const SizedBox(width: 6),
            Text(
              stateLabel,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: context.isDarkMode
                    ? Color.lerp(stateColor, Colors.white, 0.2)
                    : Color.lerp(stateColor, Colors.black, 0.2),
              ),
            ),
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          StatusBadge(
            label: status?.label ?? 'Not marked',
            tone: status?.tone ?? BadgeTone.neutral,
            solid: status != null,
          ),
          const SizedBox(height: 14),
          MetricGrid(children: [
            MetricBlock(
              label: 'Check-in',
              value: today.checkIn == null ? '—' : formatTime(today.checkIn!),
              valueSize: 17,
            ),
            MetricBlock(
              label: 'Check-out',
              value: today.checkOut == null ? '—' : formatTime(today.checkOut!),
              valueSize: 17,
            ),
            MetricBlock(
              label: 'Worked',
              icon: Icons.bolt_rounded,
              value: formatHoursMinutes(worked),
              valueColor: worked > Duration.zero ? AppColors.kSuccess : null,
              valueSize: 17,
            ),
            MetricBlock(
              label: 'Overtime',
              icon: Icons.timer_outlined,
              value: overtime > Duration.zero ? formatHoursMinutes(overtime) : '—',
              valueColor: overtime > Duration.zero ? AppColors.sky : null,
              valueSize: 17,
            ),
          ]),
          const SizedBox(height: 14),
          Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (today.isWorking) ...[
                  const _Dot(color: AppColors.kSuccess),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: Text(
                    footer,
                    style: TextStyle(fontSize: 13, color: context.textBody),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The month's attendance split as a ring chart.
class MonthChartCard extends StatelessWidget {
  final EmployeeDashboardData data;
  const MonthChartCard({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: 'This Month',
      child: DonutChart(
        maxDiameter: 280,
        // Lead with Present; the legend and a tap show the rest.
        initialIndex: AttendanceStatus.values.indexOf(AttendanceStatus.present),
        segments: [
          for (final s in AttendanceStatus.values)
            DonutSegment(
              label: s.label,
              value: data.countWithToday(s).toDouble(),
              color: s.color,
            ),
        ],
      ),
    );
  }
}

/// Day counts per status this month.
class MonthSummaryCard extends StatelessWidget {
  final EmployeeDashboardData data;
  const MonthSummaryCard({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: 'Summary (${data.month.workingDays}d)',
      spacing: 8,
      child: Column(
        children: [
          for (final s in AttendanceStatus.values)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      s.label,
                      style: TextStyle(fontSize: 14.5, color: context.textBody),
                    ),
                  ),
                  Text(
                    '${data.countWithToday(s)}',
                    style: TextStyle(
                      fontFamily: AppTypography.heading,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      color: context.textStrong,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Today's punches on a horizontal line.
class TodayTimelineCard extends StatelessWidget {
  final TodayAttendance today;
  const TodayTimelineCard({super.key, required this.today});

  @override
  Widget build(BuildContext context) {
    final events = [
      if (today.checkIn != null)
        ('Logged in', today.checkIn!, AppColors.kSuccess),
      if (today.checkOut != null)
        ('Logged out', today.checkOut!, AppColors.rose),
    ];

    return SectionCard(
      title: "Today's Timeline",
      icon: Icons.schedule_rounded,
      spacing: 18,
      child: events.isEmpty
          ? const SectionEmptyText('No activity yet today.')
          : Stack(
              children: [
                Positioned(
                  top: 5,
                  left: 0,
                  right: 0,
                  child: Container(height: 2, color: context.hairline),
                ),
                Row(
                  children: [
                    for (final (label, time, color) in events)
                      Expanded(
                        child: Column(
                          children: [
                            _Dot(color: color, size: 12),
                            const SizedBox(height: 10),
                            Text(
                              label,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: context.textStrong,
                              ),
                            ),
                            Text(
                              formatTime(time),
                              style: TextStyle(
                                fontSize: 12,
                                color: context.textSubtle,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
    );
  }
}

/// The last few days' punches as a table, today first.
class RecentAttendanceCard extends StatelessWidget {
  final EmployeeDashboardData data;
  final DateTime now;
  final VoidCallback? onViewAll;

  const RecentAttendanceCard({
    super.key,
    required this.data,
    required this.now,
    this.onViewAll,
  });

  /// Below this the table scrolls sideways rather than squeezing the dates.
  static const double _minTableWidth = 320;

  @override
  Widget build(BuildContext context) {
    final today = data.today;
    final rows = [
      if (today.checkIn != null)
        AttendanceRecord(
          date: DateTime(now.year, now.month, now.day),
          checkIn: today.checkIn,
          checkOut: today.checkOut,
          status: data.todayStatus!,
        ),
      ...data.recentAttendance,
    ];

    return SectionCard(
      title: 'Recent Attendance',
      trailing: PillButton(label: 'View all', showArrow: true, onPressed: onViewAll),
      child: rows.isEmpty
          ? const SectionEmptyText('No attendance recorded yet.')
          : LayoutBuilder(builder: (context, constraints) {
              final table = _buildTable(context, rows);
              if (constraints.maxWidth >= _minTableWidth) return table;
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(width: _minTableWidth, child: table),
              );
            }),
    );
  }

  Widget _buildTable(BuildContext context, List<AttendanceRecord> rows) {
    Widget cell(Widget child) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 11),
          child: Align(
            alignment: Alignment.centerLeft,
            child: FittedBox(fit: BoxFit.scaleDown, child: child),
          ),
        );

    final headerStyle = TextStyle(
      fontSize: 11.5,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.5,
      color: context.textSubtle,
    );
    final valueStyle = TextStyle(
      fontSize: 13.5,
      fontWeight: FontWeight.w500,
      color: context.textStrong,
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Table(
        columnWidths: const {
          0: FlexColumnWidth(1.5),
          1: FlexColumnWidth(0.95),
          2: FlexColumnWidth(0.95),
          3: FlexColumnWidth(1.15),
          4: FlexColumnWidth(1.4),
        },
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          TableRow(
            decoration: BoxDecoration(color: context.subtleFill),
            children: [
              for (final h in ['DATE', 'IN', 'OUT', 'HOURS', 'STATUS'])
                cell(Text(h, style: headerStyle)),
            ],
          ),
          for (final r in rows)
            TableRow(
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: context.hairline)),
              ),
              children: [
                cell(Text(formatDate(r.date), style: valueStyle)),
                cell(Text(
                  r.checkIn == null ? '—' : formatTime(r.checkIn!),
                  style: valueStyle,
                )),
                cell(Text(
                  r.checkOut == null ? '—' : formatTime(r.checkOut!),
                  style: valueStyle,
                )),
                cell(Text(
                  r.worked == null ? '—' : formatHoursMinutes(r.worked!),
                  style: valueStyle,
                )),
                cell(StatusBadge(
                  label: r.status.label,
                  tone: r.status.tone,
                  solid: true,
                )),
              ],
            ),
        ],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  final Color color;
  final double size;
  const _Dot({required this.color, this.size = 8});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: size > 10
            ? Border.all(color: context.cardSurface, width: 2)
            : null,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// PAYSLIP
// ---------------------------------------------------------------------------

/// This month's estimated pay: base, overtime, deductions and take-home.
class PayslipCard extends StatelessWidget {
  final PayslipEstimate payslip;
  final VoidCallback? onViewPayslip;

  const PayslipCard({super.key, required this.payslip, this.onViewPayslip});

  @override
  Widget build(BuildContext context) {
    final p = payslip;
    final overtimeHours = p.overtime.inMinutes / 60;

    return SectionCard(
      title: 'Payslip Summary',
      icon: Icons.payments_outlined,
      iconColor: AppColors.kSuccess,
      subtitle: 'this month (estimated)',
      trailing: PillButton(
        label: 'View payslip',
        showArrow: true,
        onPressed: onViewPayslip,
      ),
      spacing: 16,
      child: MetricGrid(children: [
        MetricBlock(
          label: 'Base Salary',
          value: formatRupees(p.monthlySalary),
          caption: '${p.paidDays}/${p.workingDays} paid days',
        ),
        MetricBlock(
          label: 'Overtime',
          icon: Icons.timer_outlined,
          value: '+${formatRupees(p.overtimePay)}',
          valueColor: AppColors.kSuccess,
          caption: '${overtimeHours.toStringAsFixed(overtimeHours % 1 == 0 ? 0 : 1)}h extra',
        ),
        MetricBlock(
          label: 'Deductions',
          icon: Icons.remove_circle_outline_rounded,
          value: '-${formatRupees(p.deductions)}',
          valueColor: AppColors.kDanger,
          caption: '${p.lopDays} LOP day(s)',
        ),
        MetricBlock(
          label: 'Net Pay (take-home)',
          value: formatRupees(p.netPay),
          valueColor: AppColors.kSuccess,
          caption: '${formatRupees(p.perDay)}/day',
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// HOLIDAYS
// ---------------------------------------------------------------------------

/// Month grid of holidays and week-offs, browsable month to month.
class HolidayCalendarCard extends StatefulWidget {
  final List<Holiday> holidays;
  final DateTime now;

  const HolidayCalendarCard({
    super.key,
    required this.holidays,
    required this.now,
  });

  @override
  State<HolidayCalendarCard> createState() => _HolidayCalendarCardState();
}

class _HolidayCalendarCardState extends State<HolidayCalendarCard> {
  late DateTime _month = DateTime(widget.now.year, widget.now.month);

  void _shiftMonth(int delta) {
    setState(() => _month = DateTime(_month.year, _month.month + delta));
  }

  static Widget _expandIf(bool expand, Widget child) =>
      expand ? Expanded(child: child) : child;

  @override
  Widget build(BuildContext context) {
    final inMonth = widget.holidays
        .where((h) => h.date.year == _month.year && h.date.month == _month.month)
        .toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    final monthName = DateFormat.MMMM().format(_month);

    return AccentCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Title and month switcher share a line when they fit; on a phone
          // the switcher gets a full-width row of its own.
          LayoutBuilder(builder: (context, constraints) {
            const header = SectionHeader(
              title: 'Holidays Calendar',
              icon: Icons.event_available_outlined,
              iconColor: AppColors.kSuccess,
            );
            final wide = constraints.maxWidth >= 400;
            final switcher = Row(
              mainAxisSize: wide ? MainAxisSize.min : MainAxisSize.max,
              children: [
                _NavButton(
                  icon: Icons.chevron_left_rounded,
                  tooltip: 'Previous month',
                  onPressed: () => _shiftMonth(-1),
                ),
                const SizedBox(width: 6),
                _expandIf(
                  !wide,
                  Container(
                    alignment: Alignment.center,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    decoration: BoxDecoration(
                      color: context.subtleFill,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      DateFormat.yMMMM().format(_month),
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: context.textStrong,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                _NavButton(
                  icon: Icons.chevron_right_rounded,
                  tooltip: 'Next month',
                  onPressed: () => _shiftMonth(1),
                ),
              ],
            );

            if (wide) {
              return Row(
                children: [
                  const Expanded(child: header),
                  const SizedBox(width: 8),
                  switcher,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [header, const SizedBox(height: 12), switcher],
            );
          }),
          const SizedBox(height: 16),
          MonthCalendar(
            month: _month,
            today: widget.now,
            highlighted: {for (final h in widget.holidays) h.date},
            highlightColor: AppColors.kSuccess,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              CalendarLegendItem(
                label: 'Holiday',
                fill: AppColors.kSuccess.withValues(alpha: 0.16),
                border: AppColors.kSuccess.withValues(alpha: 0.5),
              ),
              CalendarLegendItem(
                label: 'Week-off',
                fill: context.mutedFill,
                border: AppColors.slate300,
              ),
              CalendarLegendItem(
                label: 'Today',
                fill: context.cardSurface,
                border: AppColors.ink500,
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (inMonth.isEmpty)
            SectionEmptyText(
              'No holidays in $monthName.',
              icon: Icons.sentiment_neutral_rounded,
            )
          else
            for (final h in inMonth)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(
                      text: DateFormat('dd MMM, EEE').format(h.date),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppColors.kSuccess,
                      ),
                    ),
                    TextSpan(text: '  ·  ${h.name}'),
                  ]),
                  style: TextStyle(fontSize: 14, color: context.textBody),
                ),
              ),
        ],
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  const _NavButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: context.subtleFill,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onPressed,
          child: SizedBox(
            width: 38,
            height: 38,
            child: Icon(icon, color: context.textStrong),
          ),
        ),
      ),
    );
  }
}

/// The next few holidays.
class UpcomingHolidaysCard extends StatelessWidget {
  /// Already filtered to upcoming and sorted soonest first.
  final List<Holiday> holidays;
  final int limit;
  final VoidCallback? onViewAll;

  const UpcomingHolidaysCard({
    super.key,
    required this.holidays,
    this.limit = 3,
    this.onViewAll,
  });

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: 'Upcoming Holidays',
      icon: Icons.event_outlined,
      iconColor: AppColors.kSuccess,
      trailing: PillButton(label: 'All', onPressed: onViewAll),
      spacing: 16,
      child: holidays.isEmpty
          ? const SectionEmptyText('No upcoming holidays.')
          : Column(
              children: [
                for (final (i, h) in holidays.take(limit).indexed) ...[
                  if (i > 0) const SizedBox(height: 12),
                  Row(
                    children: [
                      const TintedIcon(
                        icon: Icons.event_available_rounded,
                        color: AppColors.kSuccess,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              h.name,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: context.textStrong,
                              ),
                            ),
                            Text(
                              formatDate(h.date),
                              style: TextStyle(
                                fontSize: 12.5,
                                color: context.textSubtle,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// NOTICES, TASKS & CELEBRATIONS
// ---------------------------------------------------------------------------

/// The most recent notice, pinned ones first.
class LatestNoticeCard extends StatelessWidget {
  final List<Notice> notices;
  final VoidCallback? onViewAll;

  const LatestNoticeCard({super.key, required this.notices, this.onViewAll});

  @override
  Widget build(BuildContext context) {
    final sorted = [...notices]..sort((a, b) {
        if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
        return b.postedOn.compareTo(a.postedOn);
      });
    final notice = sorted.firstOrNull;

    return SectionCard(
      title: 'Latest Notice',
      icon: Icons.campaign_outlined,
      trailing: PillButton(label: 'All', onPressed: onViewAll),
      child: notice == null
          ? const SectionEmptyText('No notices yet.')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (notice.pinned) ...[
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppColors.yellow,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.push_pin_outlined,
                            size: 13, color: AppColors.slate800),
                        SizedBox(width: 4),
                        Text(
                          'Pinned',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.slate800,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                Text(
                  notice.title,
                  style: TextStyle(
                    fontFamily: AppTypography.heading,
                    fontSize: context.typography.headingSize(16),
                    fontWeight: FontWeight.w700,
                    color: context.textStrong,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  notice.body,
                  style: TextStyle(fontSize: 14.5, color: context.textBody),
                ),
                const SizedBox(height: 8),
                Text(
                  '${notice.author.toUpperCase()} · ${formatDate(notice.postedOn)}',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 0.2,
                    color: context.textSubtle,
                  ),
                ),
              ],
            ),
    );
  }
}

/// Open tasks assigned to the employee.
class MyTasksCard extends StatelessWidget {
  final List<TaskItem> tasks;
  final int limit;
  final VoidCallback? onViewAll;

  const MyTasksCard({
    super.key,
    required this.tasks,
    this.limit = 4,
    this.onViewAll,
  });

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: 'My Tasks',
      icon: Icons.checklist_rounded,
      trailing: PillButton(label: 'All', onPressed: onViewAll),
      child: tasks.isEmpty
          ? const SectionEmptyText('No open tasks. 🎉')
          : Column(
              children: [
                for (final t in tasks.take(limit))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        const Icon(Icons.radio_button_unchecked_rounded,
                            size: 18, color: AppColors.ink400),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            t.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14.5,
                              color: context.textStrong,
                            ),
                          ),
                        ),
                        if (t.dueOn != null)
                          Text(
                            formatDate(t.dueOn!),
                            style: TextStyle(
                              fontSize: 12,
                              color: context.textSubtle,
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

/// Upcoming birthdays and work anniversaries.
class CelebrationsCard extends StatelessWidget {
  final List<Celebration> celebrations;
  final DateTime now;

  const CelebrationsCard({
    super.key,
    required this.celebrations,
    required this.now,
  });

  static String _label(Celebration c) => switch (c) {
        Celebration(kind: CelebrationKind.birthday) => 'Birthday',
        Celebration(years: null) => 'Work anniversary',
        Celebration(:final years) => '$years-year work anniversary',
      };

  String _when(DateTime date) {
    final today = DateTime(now.year, now.month, now.day);
    final days = DateTime(date.year, date.month, date.day)
        .difference(today)
        .inDays;
    return switch (days) {
      0 => 'today',
      1 => 'tomorrow',
      _ => 'in $days days',
    };
  }

  @override
  Widget build(BuildContext context) {
    final upcoming = [...celebrations]..sort((a, b) => a.date.compareTo(b.date));

    return SectionCard(
      title: 'Celebrations',
      icon: Icons.card_giftcard_rounded,
      iconColor: AppColors.rose,
      child: upcoming.isEmpty
          ? const SectionEmptyText('Nothing coming up.')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'UPCOMING',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                    color: context.textSubtle,
                  ),
                ),
                const SizedBox(height: 6),
                for (final (i, c) in upcoming.indexed) ...[
                  if (i > 0) Divider(height: 1, color: context.hairline),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      children: [
                        UserAvatar(
                          name: c.name,
                          avatarUrl: c.avatarUrl,
                          radius: 21,
                          backgroundColor: c.kind == CelebrationKind.birthday
                              ? AppColors.rose.withValues(alpha: 0.85)
                              : AppColors.ink500,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                c.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: context.textStrong,
                                ),
                              ),
                              Text(
                                '${_label(c)} · ${_when(c.date)}',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: context.textSubtle,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          c.kind == CelebrationKind.birthday
                              ? Icons.cake_outlined
                              : Icons.workspace_premium_outlined,
                          size: 22,
                          color: c.kind == CelebrationKind.birthday
                              ? AppColors.rose
                              : AppColors.gold500,
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}
