import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/attendance_calendar_model.dart';
import '../../routes/app_routes.dart';
import '../../services/api_client.dart';
import '../../services/attendance_calendar_service.dart';
import '../../utils/formatters.dart';
import '../../widgets/accent_card.dart';
import '../../widgets/app_loader.dart';
import '../../theme/app_theme.dart';
import '../../theme/glass_toast.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/app_dropdown.dart';

// ---------------------------------------------------------------------------
// MAIN SCREEN
// ---------------------------------------------------------------------------

class AttendanceCalendarScreen extends StatefulWidget {
  /// Defaults to [AttendanceCalendarService.instance].
  final AttendanceCalendarService? service;

  const AttendanceCalendarScreen({super.key, this.service});

  @override
  State<AttendanceCalendarScreen> createState() =>
      _AttendanceCalendarScreenState();
}

class _AttendanceCalendarScreenState extends State<AttendanceCalendarScreen> {
  static const double _gap = 16;

  DateTime _currentMonth = DateTime(DateTime.now().year, DateTime.now().month);
  AttendanceMonth? _month;
  bool _loading = true;
  Object? _error;

  /// Bumped on every load so a slow answer for a month the user already
  /// left can't replace the one on screen.
  int _request = 0;

  AttendanceCalendarService get _service =>
      widget.service ?? AttendanceCalendarService.instance;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    final month = _currentMonth;
    // Already true on the first load, which runs before the first build.
    if (!_loading) setState(() => _loading = true);
    try {
      final data = await _service.load(month);
      if (!mounted || request != _request) return;
      setState(() {
        _month = data;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || request != _request) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  void _changeMonth(int offset) {
    setState(() {
      _currentMonth = DateTime(_currentMonth.year, _currentMonth.month + offset);
      // Don't show last month's days under the new month's name.
      _month = null;
    });
    _load();
  }

  void _openDayDetails(CalendarDay record) {
    AppBottomSheet.show<void>(
      context: context,
      title: DateFormat('EEEE, d MMMM yyyy').format(record.date),
      icon: Icons.calendar_month_rounded,
      builder: (_) => _DayDetailsSheet(record: record),
    );
  }

  @override
  Widget build(BuildContext context) {
    final gutter = responsiveValue<double>(context, mobile: 12, tablet: 20, desktop: 24);

    return AppShell(
      currentRoute: AppRoutes.attendanceCalendar, // Assuming you add this to AppRoutes
      title: 'Attendance Calendar',
      titleWidget: const AppLogo(),
      body: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 28 + context.navBarClearance),
        children: [
          _buildHeaderAndControls(context),
          const SizedBox(height: _gap),
          _buildKpiSummary(context),
          const SizedBox(height: _gap),
          _buildCalendarGrid(context),
          const SizedBox(height: 24),
          _buildLegend(context),
        ],
      ),
    );
  }

  Widget _buildHeaderAndControls(BuildContext context) {
    final isMobile = responsiveValue<bool>(context, mobile: true, tablet: false, desktop: false);
    final monthStr = DateFormat('MMMM yyyy').format(_currentMonth);

    final titleColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Attendance Calendar',
          style: TextStyle(
            fontFamily: AppTypography.heading,
            fontSize: context.typography.headingSize(24),
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
            color: context.textStrong,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'Monthly view of attendance, leaves & holidays · click a day to schedule a meeting',
          style: TextStyle(fontSize: 13, color: context.textSubtle),
        ),
      ],
    );

    final navControls = Container(
      decoration: BoxDecoration(
        border: Border.all(color: context.hairline),
        borderRadius: BorderRadius.circular(8),
        color: context.isDarkMode ? AppColors.ink900 : Colors.white,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left_rounded),
            onPressed: () => _changeMonth(-1),
            color: context.textStrong,
            splashRadius: 20,
          ),
          Container(
            width: 130,
            alignment: Alignment.center,
            child: Text(
              monthStr,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: context.textStrong),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right_rounded),
            onPressed: () => _changeMonth(1),
            color: context.textStrong,
            splashRadius: 20,
          ),
        ],
      ),
    );

    if (isMobile) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          titleColumn,
          const SizedBox(height: 16),
          navControls,
        ],
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(child: titleColumn),
        navControls,
      ],
    );
  }

  Widget _buildKpiSummary(BuildContext context) {
    Widget buildTag(String label, int count, Color color) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$count ',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: color),
            ),
            Text(
              label,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color),
            ),
          ],
        ),
      );
    }

    final month = _month;
    int count(DayStatus status) => month?.count(status) ?? 0;

    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        buildTag('Present', count(DayStatus.present), AppColors.emerald),
        buildTag('Late', count(DayStatus.late), AppColors.yellow),
        buildTag('Half day', count(DayStatus.halfDay), AppColors.ink500),
        buildTag('WFH', count(DayStatus.wfh), AppColors.sky),
        buildTag('Leave', count(DayStatus.leave), AppColors.slate500),
        buildTag('Absent', count(DayStatus.absent), AppColors.rose),
      ],
    );
  }

  Widget _buildCalendarGrid(BuildContext context) {
    final month = _month;
    final error = _error;
    if (month == null) {
      return AccentCard(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 48),
          child: Center(
            child: error == null
                ? const AppLoader(message: 'Loading calendar…')
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        error is ApiException
                            ? error.message
                            : "Couldn't load your attendance for this month.",
                        textAlign: TextAlign.center,
                        style:
                            TextStyle(fontSize: 15, color: context.textSubtle),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: _load,
                        child: const Text('Try again'),
                      ),
                    ],
                  ),
          ),
        ),
      );
    }

    final firstDayOfMonth = DateTime(_currentMonth.year, _currentMonth.month, 1);
    final daysInMonth = DateUtils.getDaysInMonth(_currentMonth.year, _currentMonth.month);
    // 1 = Monday, 7 = Sunday. We want Sunday = 0 for standard grid offset.
    final firstWeekdayOffset = firstDayOfMonth.weekday % 7; 

    final totalCells = ((daysInMonth + firstWeekdayOffset) / 7).ceil() * 7;

    return AccentCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          // Days Header
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: ['SUN', 'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT'].map((day) {
                return Expanded(
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        day,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
                          color: context.textSubtle,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          Divider(height: 1, color: context.hairline),
          // Grid. The cell height is fixed per layout rather than tied to the
          // width: a ratio that suits a phone makes web cells huge, and one
          // that suits web can't hold three lines of text on a phone.
          LayoutBuilder(builder: (context, constraints) {
            const padding = 8.0;
            final spacing = constraints.maxWidth < 500 ? 4.0 : 8.0;
            final cellWidth =
                (constraints.maxWidth - padding * 2 - spacing * 6) / 7;
            // Phones get a near-square cell with a status dot; tablets and
            // web have room for the status, check-in and hours.
            final compact = cellWidth < 64;
            final cellHeight = compact
                ? cellWidth.clamp(44.0, 60.0)
                : (cellWidth < 110 ? 84.0 : 100.0);

            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: totalCells,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                mainAxisExtent: cellHeight,
                mainAxisSpacing: spacing,
                crossAxisSpacing: spacing,
              ),
              padding: const EdgeInsets.all(padding),
              itemBuilder: (context, index) {
                final dayNum = index - firstWeekdayOffset + 1;
                if (dayNum < 1 || dayNum > daysInMonth) {
                  return const SizedBox.shrink(); // Empty cells before 1st and after end
                }
                final record = month.dayOf(dayNum);
                return _CalendarCell(
                  record: record,
                  compact: compact,
                  onTap: () => _openDayDetails(record),
                );
              },
            );
          }),
        ],
      ),
    );
  }

  Widget _buildLegend(BuildContext context) {
    Widget legendItem(String label, Color color, {bool isIcon = false}) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isIcon)
            Icon(Icons.videocam_rounded, size: 16, color: color)
          else
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.15),
                border: Border.all(color: color.withValues(alpha: 0.5)),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(fontSize: 12, color: context.textStrong)),
        ],
      );
    }

    return Wrap(
      spacing: 16,
      runSpacing: 10,
      children: [
        legendItem('Present', AppColors.emerald),
        legendItem('Late', AppColors.yellow),
        legendItem('Half day', AppColors.ink500),
        legendItem('WFH', AppColors.sky),
        legendItem('Leave', AppColors.slate500),
        legendItem('Absent', AppColors.rose),
        legendItem('Holiday', AppColors.rose), // Using rose for holiday matching image pink
        legendItem('Week off (Sun)', AppColors.slate500),
        legendItem('Meeting', AppColors.ink600, isIcon: true),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// CALENDAR CELL WIDGET
// ---------------------------------------------------------------------------

class _CalendarCell extends StatelessWidget {
  final CalendarDay record;
  final VoidCallback onTap;

  /// Narrow phone cell: the date and a status dot or icon only. The full
  /// details are a tap away in the day sheet.
  final bool compact;

  const _CalendarCell({
    required this.record,
    required this.onTap,
    this.compact = false,
  });

  /// Status colour shared by the dot, the label and the cell tint.
  Color? get _statusColor => switch (record.status) {
        DayStatus.present => AppColors.emerald,
        DayStatus.late => AppColors.gold600,
        DayStatus.halfDay => AppColors.ink500,
        DayStatus.wfh => AppColors.sky,
        DayStatus.leave => AppColors.slate500,
        DayStatus.absent => AppColors.rose,
        DayStatus.holiday => AppColors.rose,
        DayStatus.weekOff => AppColors.slate500,
        DayStatus.none => null,
      };

  @override
  Widget build(BuildContext context) {
    Color bgColor = Colors.transparent;
    Color borderColor = context.hairline;

    switch (record.status) {
      case DayStatus.present:
        bgColor = AppColors.emerald.withValues(alpha: 0.05);
        borderColor = AppColors.emerald.withValues(alpha: 0.2);
        break;
      case DayStatus.late:
        bgColor = AppColors.yellow.withValues(alpha: 0.08);
        borderColor = AppColors.yellow.withValues(alpha: 0.3);
        break;
      case DayStatus.weekOff:
        bgColor = context.isDarkMode ? AppColors.ink900 : AppColors.slate50;
        borderColor = context.hairline;
        break;
      case DayStatus.holiday:
        bgColor = AppColors.rose.withValues(alpha: 0.05);
        borderColor = AppColors.rose.withValues(alpha: 0.2);
        break;
      case DayStatus.halfDay:
      case DayStatus.wfh:
      case DayStatus.leave:
      case DayStatus.absent:
        final color = _statusColor!;
        bgColor = color.withValues(alpha: 0.06);
        borderColor = color.withValues(alpha: 0.25);
        break;
      default:
        bgColor = context.isDarkMode ? AppColors.ink950 : Colors.white;
        break;
    }

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        decoration: BoxDecoration(
          color: bgColor,
          border: Border.all(color: borderColor),
          borderRadius: BorderRadius.circular(6),
        ),
        padding: EdgeInsets.all(compact ? 4 : 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${record.date.day}',
              maxLines: 1,
              style: TextStyle(
                fontSize: compact ? 12.5 : 14,
                height: 1.2,
                fontWeight: FontWeight.w600,
                color: context.textStrong,
              ),
            ),
            Expanded(
              child: compact
                  ? _buildIndicator()
                  : _buildDetails(context),
            ),
          ],
        ),
      ),
    );
  }

  /// A dot for a worked day, an icon for a holiday or week off.
  Widget _buildIndicator() {
    final color = _statusColor;
    if (color == null) return const SizedBox.shrink();
    final icon = switch (record.status) {
      DayStatus.holiday => Icons.festival_outlined,
      DayStatus.weekOff => Icons.coffee_outlined,
      _ => null,
    };
    return Align(
      alignment: Alignment.bottomLeft,
      child: icon != null
          ? Icon(icon, size: 12, color: color)
          : Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
    );
  }

  /// Status, check-in and hours, cut off with an ellipsis when long and
  /// scaled down rather than overflowing with a large system font.
  Widget _buildDetails(BuildContext context) {
    final color = _statusColor;
    if (color == null) return const SizedBox.shrink();

    TextStyle style(Color c, {FontWeight weight = FontWeight.w500}) =>
        TextStyle(fontSize: 10, height: 1.2, fontWeight: weight, color: c);
    Widget line(String text, TextStyle style) => Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style,
        );

    final lines = <Widget>[
      if (record.status == DayStatus.weekOff || record.status == DayStatus.holiday)
        Row(
          children: [
            Icon(
              record.status == DayStatus.holiday
                  ? Icons.festival_outlined
                  : Icons.coffee_outlined,
              size: 10,
              color: color,
            ),
            const SizedBox(width: 3),
            Expanded(
              child: line(
                record.note ??
                    (record.status == DayStatus.holiday ? 'Holiday' : 'Week Off'),
                style(color, weight: FontWeight.w600),
              ),
            ),
          ],
        )
      else ...[
        line(record.status.label.toLowerCase(),
            style(color, weight: FontWeight.w700)),
        if (record.checkIn != null)
          line(formatTime(record.checkIn!), style(context.textSubtle)),
        if (record.worked != null)
          line(formatHoursMinutes(record.worked!), style(context.textSubtle)),
      ],
    ];

    return LayoutBuilder(
      builder: (context, constraints) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.bottomLeft,
        child: SizedBox(
          width: constraints.maxWidth,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: lines,
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// BOTTOM SHEET (POP-UP DOWN TO UP)
// ---------------------------------------------------------------------------

class _DayDetailsSheet extends StatefulWidget {
  final CalendarDay record;

  const _DayDetailsSheet({required this.record});

  @override
  State<_DayDetailsSheet> createState() => _DayDetailsSheetState();
}

class _DayDetailsSheetState extends State<_DayDetailsSheet> {
  bool _isScheduling = false;

  // Form State
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _durationCtrl = TextEditingController(text: '30');
  final TextEditingController _agendaCtrl = TextEditingController();
  final TextEditingController _locationCtrl = TextEditingController();
  String _selectedTime = '10:00 AM';
  
  // Mock Attendees
  final Map<String, bool> _attendees = {
    'Anantha Kumar G': false,
    'Guna Sekaran V': false,
    'GURU MANOJ R': false,
    'K.Loha Lakshmi': false,
    'Krishnan K': false,
    'Shunmuga Eswari M': false,
  };

  @override
  void dispose() {
    _titleCtrl.dispose();
    _durationCtrl.dispose();
    _agendaCtrl.dispose();
    _locationCtrl.dispose();
    super.dispose();
  }

  /// Just the body: [AppBottomSheet] supplies the frame, the date header,
  /// the close button and scrolling.
  @override
  Widget build(BuildContext context) {
    return _isScheduling
        ? _buildScheduleForm(context)
        : _buildSummaryState(context);
  }

  // --- STATE 1: SUMMARY ---
  
  Widget _buildSummaryState(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _summary(widget.record),
          style: TextStyle(fontSize: 15, color: context.textBody),
        ),
        const SizedBox(height: 24),
        Row(
          children: [
            Icon(Icons.videocam_outlined, size: 22, color: context.textStrong),
            const SizedBox(width: 8),
            Text(
              'Meetings',
              style: TextStyle(fontFamily: AppTypography.heading, fontSize: context.typography.headingSize(18), fontWeight: FontWeight.w700, color: context.textStrong),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'No meetings scheduled.',
          style: TextStyle(fontSize: 15, color: context.textBody),
        ),
        const SizedBox(height: 24),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            ElevatedButton.icon(
              onPressed: () => setState(() => _isScheduling = true),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.ink500, // Matching the image blue
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Schedule Meeting', style: TextStyle(fontWeight: FontWeight.w600)),
            ),
            OutlinedButton.icon(
              onPressed: () => ToastService.show(title: 'Apply Leave', message: 'Coming soon', type: ToastType.info),
              style: _outlineButtonStyle(context),
              icon: const Icon(Icons.event_busy_outlined, size: 18),
              label: const Text('Apply Leave'),
            ),
            OutlinedButton.icon(
              onPressed: () => ToastService.show(title: 'Permission', message: 'Coming soon', type: ToastType.info),
              style: _outlineButtonStyle(context),
              icon: const Icon(Icons.hourglass_bottom_rounded, size: 18),
              label: const Text('Permission'),
            ),
          ],
        )
      ],
    );
  }

  /// One line about the day. Phone cells only show a dot, so the times and
  /// hours live here too.
  static String _summary(CalendarDay day) {
    if (day.status == DayStatus.none) return 'No attendance record for this day.';
    return [
      'Attendance: ${day.status.label.toUpperCase()}',
      if (day.checkIn != null) 'Checked in at ${formatTime(day.checkIn!)}',
      if (day.checkOut != null) 'Checked out at ${formatTime(day.checkOut!)}',
      if (day.worked != null) 'Worked ${formatHoursMinutes(day.worked!)}',
      if (day.status.isWorked && day.checkIn != null && day.checkOut == null)
        'Not checked out',
      if (day.holidayName != null) day.holidayName!,
    ].join(' · ');
  }

  ButtonStyle _outlineButtonStyle(BuildContext context) {
    return OutlinedButton.styleFrom(
      foregroundColor: context.textStrong,
      side: BorderSide(color: context.isDarkMode ? AppColors.ink700 : AppColors.ink200, width: 1.2),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
    );
  }

  // --- STATE 2: SCHEDULE FORM ---

  Widget _buildScheduleForm(BuildContext context) {
    final dateStr = DateFormat('EEEE, d MMMM yyyy').format(widget.record.date);
    final selectedCount = _attendees.values.where((v) => v).length;

    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'New Meeting · $dateStr',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: context.textStrong),
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _titleCtrl,
            decoration: const InputDecoration(hintText: 'Meeting title'),
            validator: (v) => v == null || v.isEmpty ? 'Required' : null,
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Time', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: context.textStrong)),
                    const SizedBox(height: 6),
                    AppDropdown<String>(
                      value: _selectedTime,
                      prefixIcon: Icons.access_time_rounded,
                      items: ['09:00 AM', '09:30 AM', '10:00 AM', '10:30 AM', '11:00 AM']
                          .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                          .toList(),
                      onChanged: (val) => setState(() => _selectedTime = val!),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Duration (min)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: context.textStrong)),
                    const SizedBox(height: 6),
                    TextFormField(
                      controller: _durationCtrl,
                      keyboardType: TextInputType.number,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _agendaCtrl,
            maxLines: 3,
            decoration: const InputDecoration(hintText: 'Agenda (optional)'),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _locationCtrl,
            decoration: const InputDecoration(hintText: 'Location or meeting link (optional — auto-generated if blank)'),
          ),
          const SizedBox(height: 24),
          
          Text(
            'Attendees ($selectedCount selected)',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: context.textStrong),
          ),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              color: context.isDarkMode ? AppColors.ink800 : AppColors.ink50,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: context.hairline),
            ),
            child: ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _attendees.length,
              separatorBuilder: (context, index) => Divider(height: 1, color: context.hairline),
              itemBuilder: (context, index) {
                String name = _attendees.keys.elementAt(index);
                bool isChecked = _attendees[name]!;
                return CheckboxListTile(
                  title: Text(name, style: TextStyle(fontSize: 14, color: context.textStrong)),
                  value: isChecked,
                  activeColor: AppColors.ink600,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
                  dense: true,
                  visualDensity: VisualDensity.compact,
                  controlAffinity: ListTileControlAffinity.leading,
                  onChanged: (val) => setState(() => _attendees[name] = val!),
                );
              },
            ),
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              ElevatedButton(
                onPressed: () {
                  if (_formKey.currentState!.validate()) {
                    Navigator.pop(context);
                    ToastService.show(title: 'Meeting Scheduled', message: 'Invites have been sent.', type: ToastType.success);
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.ink600,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: const Text('Schedule & Invite', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
              const SizedBox(width: 12),
              TextButton(
                onPressed: () => setState(() => _isScheduling = false),
                style: TextButton.styleFrom(
                  foregroundColor: context.textStrong,
                  backgroundColor: context.isDarkMode ? AppColors.ink800 : AppColors.ink50,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: const Text('Cancel', style: TextStyle(fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}