import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/holiday_model.dart';
import '../../routes/app_routes.dart';
import '../../services/api_client.dart';
import '../../services/holiday_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/responsive.dart';
import '../../widgets/accent_card.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/app_table.dart';

// ---------------------------------------------------------------------------
// MAIN SCREEN
// ---------------------------------------------------------------------------

class HolidaysScreen extends StatefulWidget {
  /// Defaults to [HolidayService.instance].
  final HolidayService? service;

  const HolidaysScreen({super.key, this.service});

  @override
  State<HolidaysScreen> createState() => _HolidaysScreenState();
}

class _HolidaysScreenState extends State<HolidaysScreen> {
  static const double _gap = 16;

  /// Last year, this year and next, so the list moves on by itself.
  static final int _thisYear = DateTime.now().year;
  final List<String> _availableYears = [
    for (var y = _thisYear - 1; y <= _thisYear + 1; y++) '$y',
  ];
  String _selectedYear = '$_thisYear';

  List<CompanyHoliday> _holidays = [];
  bool _loading = true;
  Object? _error;

  /// Bumped on every load so a slow answer for a year the user already left
  /// can't replace the one on screen.
  int _request = 0;

  HolidayService get _service => widget.service ?? HolidayService.instance;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    // Already true on the first load, which runs before the first build.
    if (!_loading) setState(() => _loading = true);
    try {
      final holidays = await _service.load(int.parse(_selectedYear));
      if (!mounted || request != _request) return;
      setState(() {
        _holidays = holidays;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || request != _request) return;
      setState(() {
        _holidays = [];
        _error = e;
        _loading = false;
      });
    }
  }

  void _onYearChanged(String newYear) {
    if (newYear != _selectedYear) {
      setState(() {
        _selectedYear = newYear;
        _holidays = [];
      });
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final gutter = responsiveValue<double>(context, mobile: 12, tablet: 20, desktop: 24);

    return AppShell(
      currentRoute: AppRoutes.holidays,
      title: 'Holidays',
      titleWidget: const AppLogo(),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 28 + context.navBarClearance),
          children: [
            _buildHeaderAndControls(context),
            const SizedBox(height: _gap + 8),
            _buildMainCard(context),
          ],
        ),
      ),
    );
  }

  Widget _buildHeaderAndControls(BuildContext context) {
    final isMobile = responsiveValue<bool>(context, mobile: true, tablet: false, desktop: false);

    final titleColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Holidays',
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
          'Company holidays: no attendance needed and no leave deducted',
          style: TextStyle(fontSize: 14, color: context.textSubtle),
        ),
      ],
    );

    final yearDropdown = AppTableFilter(
      value: _selectedYear,
      options: _availableYears,
      width: 120,
      onChanged: _onYearChanged,
    );

    if (isMobile) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          titleColumn,
          const SizedBox(height: 16),
          Align(alignment: Alignment.centerRight, child: yearDropdown),
        ],
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(child: titleColumn),
        yearDropdown,
      ],
    );
  }

  Widget _buildMainCard(BuildContext context) {
    // Counts a holiday that falls today as still to come.
    final now = DateTime.now();
    final upcomingCount = _holidays.where((h) => h.isUpcoming(now)).length;
    final valueStyle = AppTable.valueStyle(context);
    final error = _error;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The app's standard card: a coloured top border can't be combined
        // with rounded corners (Flutter throws), so the accent is the
        // card's strip.
        AccentCard(
          padding: EdgeInsets.zero,
          child: AppTable(
            headers: const ['HOLIDAY', 'DATE', 'DAY', 'TYPE'],
            columnWidths: const {
              0: FlexColumnWidth(2.5),
              1: FlexColumnWidth(1.5),
              2: FlexColumnWidth(1.5),
              3: FlexColumnWidth(1.5),
            },
            minWidth: 600,
            loading: _loading,
            emptyMessage: error != null
                ? (error is ApiException
                    ? error.message
                    : "Couldn't load the holidays.")
                : 'No holidays scheduled for $_selectedYear.',
            rows: [
              for (final holiday in _holidays)
                [
                  Text(holiday.name, style: valueStyle),
                  Text(DateFormat('dd MMM yyyy').format(holiday.date),
                      style: valueStyle),
                  Text(DateFormat('EEEE').format(holiday.date),
                      style: valueStyle),
                  _buildTypeBadge(holiday.type, context),
                ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (error != null && !_loading)
          TextButton(onPressed: _load, child: const Text('Try again'))
        else if (!_loading)
          Text(
            '${_holidays.length} ${_holidays.length == 1 ? 'holiday' : 'holidays'} '
            'in $_selectedYear · $upcomingCount still to come.',
            style: TextStyle(fontSize: 13, color: context.textSubtle),
          ),
      ],
    );
  }

  /// Yearly holidays get a solid blue badge, one-off ones a light orange
  /// tint, so recurring dates stand out.
  Widget _buildTypeBadge(HolidayType type, BuildContext context) {
    final yearly = type == HolidayType.yearly;
    final dark = context.isDarkMode;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: yearly
            ? AppColors.ink500
            : AppColors.gold500.withValues(alpha: dark ? 0.25 : 0.15),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        type.label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: yearly
              ? Colors.white
              : (dark ? AppColors.gold300 : AppColors.gold700),
        ),
      ),
    );
  }
}