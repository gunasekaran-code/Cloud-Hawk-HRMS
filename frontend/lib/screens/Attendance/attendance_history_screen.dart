import 'dart:async';
import 'package:flutter/material.dart';
import '../../models/attendance_history_model.dart';
import '../../routes/app_routes.dart';
import '../../services/api_client.dart';
import '../../services/attendance_history_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/glass_toast.dart';
import '../../utils/formatters.dart';
import '../../utils/responsive.dart';
import '../../widgets/accent_card.dart';
import '../../widgets/app_loader.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/app_dropdown.dart';
import '../../widgets/app_date&time.dart';

class AttendanceHistoryScreen extends StatefulWidget {
  /// Defaults to [AttendanceHistoryService.instance].
  final AttendanceHistoryService? service;

  const AttendanceHistoryScreen({super.key, this.service});

  @override
  State<AttendanceHistoryScreen> createState() =>
      _AttendanceHistoryScreenState();
}

class _AttendanceHistoryScreenState extends State<AttendanceHistoryScreen> {
  static const double _gap = 14;

  // Filters State
  DateTime? _fromDate;
  DateTime? _toDate;

  /// Null shows every status.
  AttendanceStatus? _statusFilter;

  // Pagination State (the server pages; [_page] is 1-based)
  int _rowsPerPage = 10;
  int _page = 1;

  AttendanceHistoryPage _result = AttendanceHistoryPage.empty;
  bool _loading = true;
  Object? _error;

  /// Bumped on every load so a slow, older response can't overwrite a newer
  /// one after the filters change.
  int _request = 0;

  // Live Timer State
  late Timer _timer;
  DateTime _lastUpdated = DateTime.now();

  AttendanceHistoryService get _service =>
      widget.service ?? AttendanceHistoryService.instance;

  @override
  void initState() {
    super.initState();
    _load();
    // While today is still being worked, reload every minute so its hours
    // keep counting up.
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && !_loading && _result.hasLiveRecord) _load();
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final request = ++_request;
    // Already true on the first load, which runs before the first build.
    if (!_loading) setState(() => _loading = true);
    try {
      final result = await _service.load(
        from: _fromDate,
        to: _toDate,
        status: _statusFilter,
        page: _page,
        perPage: _rowsPerPage,
      );
      if (!mounted || request != _request) return;
      // Fewer records than before can leave this page past the last one.
      if (result.records.isEmpty && _page > result.totalPages) {
        _page = result.totalPages;
        return _load();
      }
      setState(() {
        _result = result;
        _error = null;
        _loading = false;
        _lastUpdated = DateTime.now();
      });
    } catch (e) {
      if (!mounted || request != _request) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  /// Applies a filter or page change, then reloads.
  void _update(VoidCallback change) {
    setState(change);
    _load();
  }

  Future<void> _refresh() async {
    await _load();
    if (!mounted) return;
    final error = _error;
    ToastService.show(
      title: error == null ? 'Refreshed' : "Couldn't refresh",
      message: error == null
          ? 'Data is up to date.'
          : error is ApiException
              ? error.message
              : 'Please try again.',
      type: error == null ? ToastType.success : ToastType.error,
    );
  }

  Future<void> _selectDate(BuildContext context, bool isFrom) async {
    final initialDate = isFrom
        ? (_fromDate ?? DateTime.now())
        : (_toDate ?? _fromDate ?? DateTime.now());
    final firstDate = isFrom ? DateTime(2020) : (_fromDate ?? DateTime(2020));

    final picked = await AppDateTimePicker.show(
      context: context,
      mode: AppDateTimeMode.date,
      initial: initialDate,
      firstDate: firstDate,
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );

    if (picked != null) {
      _update(() {
        if (isFrom) {
          _fromDate = picked;
          if (_toDate != null && _toDate!.isBefore(_fromDate!)) {
            _toDate = null;
          }
        } else {
          _toDate = picked;
        }
        _page = 1; // Reset pagination on filter change
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final gutter = responsiveValue<double>(
      context,
      mobile: 12,
      tablet: 20,
      desktop: 24,
    );

    return AppShell(
      currentRoute: AppRoutes.attendanceHistory, // Assuming you add this route
      title: 'Attendance History',
      titleWidget: const AppLogo(),
      body: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 28 + context.navBarClearance),
        children: [
          _buildHeader(context),
          const SizedBox(height: _gap + 6),
          _buildMainCard(context),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Attendance History',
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
                'Your past check-ins',
                style: TextStyle(fontSize: 14, color: context.textSubtle),
              ),
            ],
          ),
        ),
        _LiveIndicator(lastUpdated: _lastUpdated, onRefresh: _refresh),
      ],
    );
  }

  /// The app's standard card. A coloured top border can't be combined with
  /// rounded corners (Flutter throws), so the accent is AccentCard's strip.
  Widget _buildMainCard(BuildContext context) {
    return AccentCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildFilters(context),
          Divider(height: 1, color: context.hairline),
          _buildTableArea(context),
          Divider(height: 1, color: context.hairline),
          _buildPagination(context),
        ],
      ),
    );
  }

  Widget _buildFilters(BuildContext context) {
    final filteredCount = _result.total;
    final isMobile = responsiveValue<bool>(context,
        mobile: true, tablet: false, desktop: false);

    Widget datePicker(String label, DateTime? date, bool isFrom) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: TextStyle(fontSize: 12, color: context.textSubtle)),
          const SizedBox(height: 4),
          InkWell(
            onTap: () => _selectDate(context, isFrom),
            child: Container(
              width: 140,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                border: Border.all(
                    color: context.isDarkMode
                        ? AppColors.ink700
                        : AppColors.ink300),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  // Shrinks rather than overflowing the fixed-width box,
                  // e.g. with a large system font.
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        date != null ? formatDate(date) : 'dd/mm/yyyy',
                        style: TextStyle(
                          fontSize: 13,
                          color: date != null
                              ? context.textStrong
                              : context.textSubtle,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  const Icon(Icons.calendar_today_outlined, size: 16),
                ],
              ),
            ),
          ),
        ],
      );
    }

    final filtersRow = Wrap(
      spacing: 16,
      runSpacing: 12,
      crossAxisAlignment: WrapCrossAlignment.end,
      children: [
        datePicker('From', _fromDate, true),
        datePicker('To', _toDate, false),
        if (_fromDate != null || _toDate != null)
          TextButton(
            onPressed: () => _update(() {
              _fromDate = null;
              _toDate = null;
              _page = 1;
            }),
            child: const Text('Clear dates'),
          ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Status',
                style: TextStyle(fontSize: 12, color: context.textSubtle)),
            const SizedBox(height: 4),
            SizedBox(
              width: 150,
              child: AppDropdown<AttendanceStatus?>(
                dense: true,
                value: _statusFilter,
                items: [
                  const DropdownMenuItem(value: null, child: Text('All')),
                  for (final s in AttendanceStatus.values)
                    DropdownMenuItem(value: s, child: Text(s.label)),
                ],
                onChanged: (val) => _update(() {
                  _statusFilter = val;
                  _page = 1;
                }),
              ),
            ),
          ],
        ),
      ],
    );

    final countWidget = Text(
      '$filteredCount records',
      style: TextStyle(fontSize: 13, color: context.textSubtle),
    );

    return Padding(
      padding: const EdgeInsets.all(16),
      child: isMobile
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                filtersRow,
                const SizedBox(height: 16),
                Align(alignment: Alignment.centerRight, child: countWidget),
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                // Bounded, so the filters wrap on a tablet instead of
                // pushing the count off the edge.
                Expanded(child: filtersRow),
                const SizedBox(width: 12),
                countWidget,
              ],
            ),
    );
  }

  Widget _buildTableArea(BuildContext context) {
    final records = _result.records;

    if (records.isEmpty) {
      final error = _error;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 48),
        child: Center(
          child: _loading
              ? const AppLoader(message: 'Loading attendance…')
              : error != null
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          error is ApiException
                              ? error.message
                              : "Couldn't load your attendance history.",
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 15, color: context.textSubtle),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton(
                          onPressed: _load,
                          child: const Text('Try again'),
                        ),
                      ],
                    )
                  : Text(
                      'No records found.',
                      style: TextStyle(fontSize: 15, color: context.textSubtle),
                    ),
        ),
      );
    }

    final tableArea = LayoutBuilder(builder: (context, constraints) {
      final table = _buildTable(context, records);
      // Horizontal scroll on smaller screens
      if (constraints.maxWidth < 900) {
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: 1000, // Minimum width to fit all columns nicely
            child: table,
          ),
        );
      }
      return table;
    });

    // Keep the current rows visible while the next page loads.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 2,
          child: _loading ? const LinearProgressIndicator() : null,
        ),
        tableArea,
      ],
    );
  }

  Widget _buildTable(
      BuildContext context, List<AttendanceHistoryRecord> records) {
    Widget cell(Widget child) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          child: Align(
            alignment: Alignment.centerLeft,
            child: child,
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

    return Table(
      columnWidths: const {
        0: FlexColumnWidth(1.2), // DATE
        1: FlexColumnWidth(1), // CHECK IN
        2: FlexColumnWidth(1.2), // CHECK OUT
        3: FlexColumnWidth(1.4), // HOURS
        4: FlexColumnWidth(1), // OVERTIME
        5: FlexColumnWidth(2), // LATE
        6: FlexColumnWidth(1), // STATUS
        7: FlexColumnWidth(1.5), // WORK SUMMARY
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(
          decoration: BoxDecoration(
            color: context.isDarkMode ? AppColors.ink800 : AppColors.ink50,
            border: Border(bottom: BorderSide(color: context.hairline)),
          ),
          children: [
            for (final h in [
              'DATE',
              'CHECK IN',
              'CHECK OUT',
              'HOURS',
              'OVERTIME',
              'LATE',
              'STATUS',
              'WORK SUMMARY'
            ])
              cell(Text(h, style: headerStyle)),
          ],
        ),
        for (final record in records)
          TableRow(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: context.hairline)),
            ),
            children: [
              cell(Text(formatDate(record.date), style: valueStyle)),
              cell(Text(
                record.checkIn != null ? formatTime(record.checkIn!) : '—',
                style: valueStyle,
              )),
              cell(record.inProgress
                  ? const _PillBadge(text: 'Working', type: _BadgeType.success)
                  : record.missedCheckout
                      ? const _PillBadge(
                          text: 'Missed', type: _BadgeType.warning)
                      : Text(
                          record.checkOut != null
                              ? formatTime(record.checkOut!)
                              : '—',
                          style: valueStyle,
                        )),
              cell(Text(
                record.worked == null
                    ? '—'
                    : '${formatHoursMinutes(record.worked!)}'
                        '${record.inProgress ? ' (so far)' : ''}',
                style: valueStyle,
              )),
              cell(record.overtime > Duration.zero
                  ? _PillBadge(
                      text: formatHoursMinutes(record.overtime),
                      type: _BadgeType.info)
                  : Text('—', style: valueStyle)),
              cell(
                record.isLate
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Wraps the approval state under the badge when
                          // the column is narrow.
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              const _PillBadge(
                                  text: 'Late', type: _BadgeType.warning),
                              if (_approvalLabel(record.lateApproval)
                                  case (final text, final color))
                                Text(text,
                                    style:
                                        TextStyle(fontSize: 11, color: color)),
                            ],
                          ),
                          if (record.lateReason != null) ...[
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                Icon(Icons.chat_bubble_outline,
                                    size: 11, color: context.textSubtle),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(record.lateReason!,
                                      style: TextStyle(
                                          fontSize: 11,
                                          color: context.textSubtle)),
                                ),
                              ],
                            ),
                          ],
                        ],
                      )
                    : Text('—', style: valueStyle),
              ),
              cell(_PillBadge(
                  text: record.status.label,
                  type: record.status == AttendanceStatus.present ||
                          record.status == AttendanceStatus.wfh
                      ? _BadgeType.success
                      : _BadgeType.warning)),
              cell(record.workSummary == null
                  ? Text('—', style: valueStyle)
                  : Tooltip(
                      message: record.workSummary!,
                      child: Text(
                        record.workSummary!.replaceAll('\n', ' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: valueStyle.copyWith(color: context.textBody),
                      ),
                    )),
            ],
          ),
      ],
    );
  }

  /// The review state shown next to a Late badge, if any.
  static (String, Color)? _approvalLabel(LateApproval approval) =>
      switch (approval) {
        LateApproval.pending => ('Awaiting approval', AppColors.gold700),
        LateApproval.approved => ('Approved', AppColors.ink500),
        LateApproval.rejected => ('Rejected', AppColors.kDanger),
        LateApproval.none => null,
      };

  Widget _buildPagination(BuildContext context) {
    final result = _result;
    final totalRecords = result.total;
    final canGoBack = !_loading && result.hasPrevious;
    final canGoForward = !_loading && result.hasNext;

    // Two groups that sit at either end on wide screens and stack on a phone
    // too narrow for both.
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        runSpacing: 4,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Rows per page:',
                  style: TextStyle(fontSize: 13, color: context.textSubtle)),
              const SizedBox(width: 8),
              SizedBox(
                width: 84,
                child: AppDropdown<int>(
                  dense: true,
                  value: _rowsPerPage,
                  items: [10, 30, 50, 100]
                      .map((v) => DropdownMenuItem(value: v, child: Text('$v')))
                      .toList(),
                  onChanged: (val) {
                    if (val != null) {
                      _update(() {
                        _rowsPerPage = val;
                        _page = 1; // Reset to page 1 on limit change
                      });
                    }
                  },
                ),
              ),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    totalRecords == 0
                        ? '0 - 0 of 0'
                        : '${result.firstIndex} - ${result.lastIndex} of $totalRecords',
                    style: TextStyle(fontSize: 13, color: context.textSubtle),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Previous page',
                icon: const Icon(Icons.chevron_left_rounded),
                onPressed: canGoBack ? () => _update(() => _page--) : null,
                color: context.textStrong,
                disabledColor: context.textSubtle.withValues(alpha: 0.3),
                splashRadius: 20,
              ),
              IconButton(
                tooltip: 'Next page',
                icon: const Icon(Icons.chevron_right_rounded),
                onPressed: canGoForward ? () => _update(() => _page++) : null,
                color: context.textStrong,
                disabledColor: context.textSubtle.withValues(alpha: 0.3),
                splashRadius: 20,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// SHARED PIECES
// ---------------------------------------------------------------------------

class _LiveIndicator extends StatelessWidget {
  final DateTime lastUpdated;
  final VoidCallback onRefresh;

  const _LiveIndicator({required this.lastUpdated, required this.onRefresh});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: const BoxDecoration(
            color: AppColors.ink500,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 6),
        Text(
          'Live · updated ${formatTime(lastUpdated).toLowerCase()}',
          style: TextStyle(fontSize: 12, color: context.textSubtle),
        ),
        const SizedBox(width: 8),
        InkWell(
          onTap: onRefresh,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Icon(Icons.refresh_rounded,
                size: 16, color: context.textSubtle),
          ),
        ),
      ],
    );
  }
}

enum _BadgeType { success, warning, info }

class _PillBadge extends StatelessWidget {
  final String text;
  final _BadgeType type;

  const _PillBadge({required this.text, required this.type});

  @override
  Widget build(BuildContext context) {
    Color bg, fg;

    switch (type) {
      case _BadgeType.success: // Present, Working
        bg = AppColors.ink500;
        fg = Colors.white;
        break;
      case _BadgeType.warning: // Late
        bg = AppColors.gold500;
        fg = AppColors.ink950;
        break;
      case _BadgeType.info: // Overtime
        bg = context.isDarkMode ? AppColors.ink700 : AppColors.ink100;
        fg = context.isDarkMode ? AppColors.ink100 : AppColors.ink700;
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }
}
