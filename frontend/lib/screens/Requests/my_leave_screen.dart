import 'package:flutter/material.dart';
import '../../models/leave_model.dart';
import '../../routes/app_routes.dart';
import '../../services/api_client.dart';
import '../../services/leave_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/confirm_dialog.dart';
import '../../theme/glass_toast.dart';
import '../../utils/formatters.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/app_loader.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/app_table.dart';
import '../../widgets/kpi_card.dart';
import '../../widgets/responsive_stat_grid.dart';
import '../../widgets/section_card.dart';
import '../../widgets/app_dropdown.dart';
import '../../widgets/app_date&time.dart';

class MyLeaveScreen extends StatefulWidget {
  /// Defaults to [LeaveService.instance].
  final LeaveService? service;

  const MyLeaveScreen({super.key, this.service});

  @override
  State<MyLeaveScreen> createState() => _MyLeaveScreenState();
}

class _MyLeaveScreenState extends State<MyLeaveScreen> {
  static const double _gap = 14;
  static const int _pageSize = 20;

  // Form State
  final _formKey = GlobalKey<FormState>();

  /// The chosen leave type's id.
  int? _selectedType;

  DateTime? _fromDate;
  DateTime? _toDate;
  final TextEditingController _reasonController = TextEditingController();
  bool _submitting = false;

  // Balances (also the types that can be applied for)
  List<LeaveBalance> _balances = [];
  bool _balancesLoading = true;
  Object? _balancesError;

  // Requests, newest first, filtered on the server
  List<LeaveRequest> _requests = [];
  int _total = 0;
  bool _requestsLoading = true;
  bool _loadingMore = false;
  Object? _requestsError;
  String _statusFilter = 'All';

  /// Bumped on every reload so an older answer can't replace a newer one
  /// after the filter changes.
  int _request = 0;

  /// Requests being cancelled, by id.
  final Set<String> _cancelling = {};

  LeaveService get _service => widget.service ?? LeaveService.instance;

  @override
  void initState() {
    super.initState();
    _loadBalances();
    _loadRequests();
  }

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _refresh() => Future.wait([_loadBalances(), _loadRequests()]);

  Future<void> _loadBalances() async {
    // Already true on the first load, which runs before the first build.
    if (!_balancesLoading) setState(() => _balancesLoading = true);
    try {
      final balances = await _service.loadBalances();
      if (!mounted) return;
      setState(() {
        _balances = balances;
        _balancesError = null;
        _balancesLoading = false;
        // A type that's no longer offered can't stay selected.
        if (!balances.any((b) => b.typeId == _selectedType)) {
          _selectedType = null;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _balancesError = e;
        _balancesLoading = false;
      });
    }
  }

  /// Reloads the first page for the current filter.
  Future<void> _loadRequests() async {
    final request = ++_request;
    if (!_requestsLoading) setState(() => _requestsLoading = true);
    try {
      final page = await _service.loadRequests(
        status: LeaveStatus.fromLabel(_statusFilter),
        perPage: _pageSize,
      );
      if (!mounted || request != _request) return;
      setState(() {
        _requests = page.requests;
        _total = page.total;
        _requestsError = null;
        _requestsLoading = false;
      });
    } catch (e) {
      if (!mounted || request != _request) return;
      setState(() {
        _requestsError = e;
        _requestsLoading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    final request = _request;
    setState(() => _loadingMore = true);
    try {
      final page = await _service.loadRequests(
        status: LeaveStatus.fromLabel(_statusFilter),
        page: _requests.length ~/ _pageSize + 1,
        perPage: _pageSize,
      );
      if (!mounted || request != _request) return;
      setState(() {
        _requests = [..._requests, ...page.requests];
        _total = page.total;
      });
    } catch (e) {
      _showError("Couldn't load more", e);
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _cancel(LeaveRequest request) async {
    final confirm = await AppConfirmDialog.show(
      context: context,
      title: 'Cancel this request?',
      message: '${request.type}, ${formatDate(request.from)} – '
          '${formatDate(request.to)}. This cannot be undone.',
      cancelLabel: 'Keep it',
      confirmLabel: 'Cancel request',
    );
    if (confirm != true || !mounted) return;

    setState(() => _cancelling.add(request.id));
    try {
      await _service.cancel(request);
      ToastService.show(
        title: 'Request cancelled',
        message: 'Your leave request has been withdrawn.',
        type: ToastType.success,
      );
      await _loadRequests();
    } catch (e) {
      _showError("Couldn't cancel", e);
      // It may have been approved or rejected meanwhile.
      if (e is ApiException && e.statusCode == 409) _loadRequests();
    } finally {
      if (mounted) setState(() => _cancelling.remove(request.id));
    }
  }

  void _showError(String title, Object error) {
    ToastService.show(
      title: title,
      message: error is ApiException ? error.message : 'Please try again.',
      type: ToastType.error,
    );
  }

  Future<void> _selectDate(BuildContext context, bool isFrom) async {
    final initialDate = isFrom
        ? (_fromDate ?? DateTime.now())
        : (_toDate ?? _fromDate ?? DateTime.now());
    final firstDate = isFrom ? DateTime.now() : (_fromDate ?? DateTime.now());

    final picked = await AppDateTimePicker.show(
      context: context,
      mode: AppDateTimeMode.date,
      initial: initialDate,
      firstDate: firstDate,
      lastDate: DateTime(DateTime.now().year + 2),
    );

    if (picked != null) {
      setState(() {
        if (isFrom) {
          _fromDate = picked;
          if (_toDate != null && _toDate!.isBefore(_fromDate!)) {
            _toDate = null; // Reset end date if it's before new start date
          }
        } else {
          _toDate = picked;
        }
      });
    }
  }

  Future<void> _submitRequest() async {
    if (!_formKey.currentState!.validate()) return;
    if (_fromDate == null || _toDate == null) {
      ToastService.show(
        title: 'Missing dates',
        message: 'Please select both from and to dates.',
        type: ToastType.error,
      );
      return;
    }

    final balance = _balances.firstWhere((b) => b.typeId == _selectedType);
    final leave = NewLeave(
      type: balance,
      from: _fromDate!,
      to: _toDate!,
      reason: _reasonController.text,
    );
    final days = leave.daysExcludingSundays;
    if (days == 0) {
      ToastService.show(
        title: 'No working days',
        message: 'These dates are all Sundays — no leave is needed.',
        type: ToastType.error,
      );
      return;
    }
    final left = balance.left;
    if (left != null && days > left) {
      ToastService.show(
        title: 'Not enough balance',
        message: 'You have $left ${balance.type} day(s) left, '
            'but asked for $days.',
        type: ToastType.error,
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      final saved = await _service.apply(leave);
      if (!mounted) return;
      setState(() {
        // Reset form
        _selectedType = null;
        _fromDate = null;
        _toDate = null;
        _reasonController.clear();
      });
      ToastService.show(
        title: 'Request Submitted',
        message: 'Your leave request for ${saved.days} working day(s) '
            'has been sent for approval.',
        type: ToastType.success,
      );
      _loadRequests();
    } catch (e) {
      _showError("Couldn't submit", e);
    } finally {
      if (mounted) setState(() => _submitting = false);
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
      currentRoute: AppRoutes.myLeave,
      title: 'My Leaves',
      titleWidget: const AppLogo(),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 28 + context.navBarClearance),
          children: [
            const _PageTitle(
              title: 'My Leaves',
              subtitle: 'Apply & track your leaves',
            ),
            const SizedBox(height: _gap + 6),

            // Balances Grid
            _buildBalancesGrid(context),
            const SizedBox(height: _gap),

            // Main Content Layout
            LayoutBuilder(builder: (context, constraints) {
              final applyForm = _buildApplyForm(context);
              final requestsTable = _buildRequestsTable(context);

              if (constraints.maxWidth < 900) {
                // Mobile / Tablet Portrait: Stack vertically
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    applyForm,
                    const SizedBox(height: _gap),
                    requestsTable,
                  ],
                );
              }
              // Web / Desktop: Form on left (smaller), Table on right (larger)
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: applyForm),
                  const SizedBox(width: _gap),
                  Expanded(flex: 5, child: requestsTable),
                ],
              );
            }),
          ],
        ),
      ),
    );
  }

  /// One compact KPI tile per leave type, as on the dashboard: days left over
  /// the year's allowance. Two across on phones, four on wider screens.
  Widget _buildBalancesGrid(BuildContext context) {
    final error = _balancesError;
    if (_balances.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: _balancesLoading
            ? const LinearProgressIndicator()
            : Row(
                children: [
                  Expanded(
                    child: Text(
                      error == null
                          ? 'No leave types are set up yet. Ask HR to add them.'
                          : error is ApiException
                              ? error.message
                              : "Couldn't load your leave balance.",
                      style: TextStyle(fontSize: 14, color: context.textSubtle),
                    ),
                  ),
                  if (error != null)
                    TextButton(
                      onPressed: _loadBalances,
                      child: const Text('Try again'),
                    ),
                ],
              ),
      );
    }
    return ResponsiveStatGrid(
      spacing: _gap,
      minTileWidth: 150,
      children: [
        for (final b in _balances)
          KpiCard(
            compact: true,
            label: b.type,
            value: b.isInfinite ? '∞' : '${b.left} / ${b.allowed}',
            icon: _balanceIcon(b.type),
            accent: _balanceAccent(b.type),
          ),
      ],
    );
  }

  static IconData _balanceIcon(String type) => switch (type) {
        'Casual Leave' => Icons.beach_access_outlined,
        'Earned Leave' => Icons.workspace_premium_outlined,
        'Sick Leave' => Icons.medical_services_outlined,
        'Work From Home' => Icons.home_work_outlined,
        _ => Icons.event_note_outlined,
      };

  static Color _balanceAccent(String type) => switch (type) {
        'Casual Leave' => AppColors.gold500,
        'Earned Leave' => AppColors.ink500,
        'Sick Leave' => AppColors.ink600,
        'Work From Home' => AppColors.gold600,
        _ => AppColors.ink500,
      };

  Widget _buildApplyForm(BuildContext context) {
    return SectionCard(
      title: 'Apply for Leave',
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppDropdown<int>(
              value: _selectedType,
              hintText: _balancesLoading && _balances.isEmpty
                  ? 'Loading leave types…'
                  : 'Leave type...',
              items: _balances
                  .map((b) => DropdownMenuItem(
                        value: b.typeId,
                        child: Text(b.type, overflow: TextOverflow.ellipsis),
                      ))
                  .toList(),
              onChanged: (val) => setState(() => _selectedType = val),
              validator: (val) =>
                  val == null ? 'Please select a leave type' : null,
            ),
            const SizedBox(height: 12),
            const Text('From',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            InkWell(
              onTap: () => _selectDate(context, true),
              child: InputDecorator(
                decoration: const InputDecoration(
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  suffixIcon: Icon(Icons.calendar_today_outlined, size: 18),
                ),
                child: Text(
                  _fromDate != null ? formatDate(_fromDate!) : 'dd/mm/yyyy',
                  style: TextStyle(
                    color: _fromDate != null
                        ? context.textStrong
                        : context.textSubtle,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            const Text('To',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            InkWell(
              onTap: () => _selectDate(context, false),
              child: InputDecorator(
                decoration: const InputDecoration(
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  suffixIcon: Icon(Icons.calendar_today_outlined, size: 18),
                ),
                child: Text(
                  _toDate != null ? formatDate(_toDate!) : 'dd/mm/yyyy',
                  style: TextStyle(
                    color: _toDate != null
                        ? context.textStrong
                        : context.textSubtle,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _reasonController,
              maxLines: 3,
              decoration: const InputDecoration(
                hintText: 'Reason',
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              ),
              validator: (val) => val == null || val.trim().isEmpty
                  ? 'Please provide a reason'
                  : null,
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 48,
              child: ElevatedButton(
                onPressed: _submitting ? null : _submitRequest,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.ink600,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor:
                      AppColors.ink600.withValues(alpha: 0.45),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  elevation: 0,
                ),
                child: _submitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2.5, color: Colors.white),
                      )
                    : const Text(
                        'Submit Request',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w700),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRequestsTable(BuildContext context) {
    final filteredRequests = _requests;
    final error = _requestsError;

    return SectionCard(
      title: 'Requests',
      trailing: AppTableFilter(
        value: _statusFilter,
        options: ['All', for (final s in LeaveStatus.values) s.label],
        onChanged: (val) {
          setState(() => _statusFilter = val);
          _loadRequests();
        },
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 2,
            child: _requestsLoading && _requests.isNotEmpty
                ? const LinearProgressIndicator()
                : null,
          ),
          // Phones get one card per request; tablets and web a table
          // whose status column always fits its badge.
          LayoutBuilder(builder: (context, constraints) {
            if (constraints.maxWidth < _tableMinWidth) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final request in filteredRequests)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: _LeaveRequestCard(
                        request: request,
                        cancelling: _cancelling.contains(request.id),
                        onCancel: () => _cancel(request),
                      ),
                    ),
                ],
              );
            }
            return _buildTable(context, filteredRequests);
          }),
          if (filteredRequests.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 28),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: context.hairline)),
              ),
              child: Column(
                children: [
                  if (_requestsLoading)
                    const AppLoader(message: 'Loading…')
                  else
                    Text(
                      error != null
                          ? (error is ApiException
                              ? error.message
                              : "Couldn't load your requests.")
                          : _statusFilter == 'All'
                              ? 'No requests.'
                              : 'No ${_statusFilter.toLowerCase()} requests.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 15, color: context.textSubtle),
                    ),
                  if (error != null && !_requestsLoading)
                    TextButton(
                      onPressed: _loadRequests,
                      child: const Text('Try again'),
                    ),
                ],
              ),
            ),
          if (_requests.length < _total && !_requestsLoading)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Center(
                child: TextButton(
                  onPressed: _loadingMore ? null : _loadMore,
                  child: Text(_loadingMore
                      ? 'Loading…'
                      : 'Show more (${_total - _requests.length} older)'),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Narrower than this, requests show as cards instead of a table.
  static const double _tableMinWidth = 600;

  Widget _buildTable(BuildContext context, List<LeaveRequest> requests) {
    Widget cell(Widget child, {double vertical = 12}) => Padding(
          padding: EdgeInsets.symmetric(horizontal: 12, vertical: vertical),
          child: Align(
            alignment: Alignment.centerLeft,
            child: child,
          ),
        );

    final headerStyle = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.6,
      color: context.textSubtle,
    );
    final valueStyle = TextStyle(
      fontSize: 13.5,
      fontWeight: FontWeight.w500,
      color: context.textStrong,
    );

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
      child: Table(
        // Dates, days and status take what they need; type and reason
        // share the rest, so the status badge never wraps.
        columnWidths: const {
          0: FlexColumnWidth(1.2),
          1: IntrinsicColumnWidth(),
          2: IntrinsicColumnWidth(),
          3: IntrinsicColumnWidth(),
          4: FlexColumnWidth(2),
          5: IntrinsicColumnWidth(),
        },
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          TableRow(
            decoration: BoxDecoration(
              color: context.subtleFill,
              border: Border(bottom: BorderSide(color: context.hairline)),
            ),
            children: [
              for (final h in [
                'TYPE',
                'FROM',
                'TO',
                'DAYS',
                'REASON',
                'STATUS'
              ])
                cell(
                  Text(h, maxLines: 1, softWrap: false, style: headerStyle),
                  vertical: 16,
                ),
            ],
          ),
          for (final request in requests)
            TableRow(
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: context.hairline)),
              ),
              children: [
                cell(Text(request.type, style: valueStyle)),
                cell(Text(formatDate(request.from), style: valueStyle)),
                cell(Text(formatDate(request.to), style: valueStyle)),
                cell(Text('${request.days}', style: valueStyle)),
                cell(Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      request.reason,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: valueStyle.copyWith(color: context.textBody),
                    ),
                    // The reviewer's note, e.g. why it was rejected.
                    if (request.adminRemarks != null)
                      Text(
                        request.adminRemarks!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style:
                            TextStyle(fontSize: 11.5, color: context.textSubtle),
                      ),
                  ],
                )),
                // Badge and Cancel side by side on one line.
                cell(Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _StatusBadge(status: request.status.label),
                    if (request.canCancel) ...[
                      const SizedBox(width: 10),
                      _CancelAction(
                        busy: _cancelling.contains(request.id),
                        onTap: () => _cancel(request),
                      ),
                    ],
                  ],
                )),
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

class _PageTitle extends StatelessWidget {
  final String title;
  final String subtitle;
  const _PageTitle({required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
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
          subtitle,
          style: TextStyle(fontSize: 14, color: context.textSubtle),
        ),
      ],
    );
  }
}

/// One leave request on a phone: type and status on top, then the dates,
/// days and reason, with Cancel while it is still pending.
class _LeaveRequestCard extends StatelessWidget {
  final LeaveRequest request;
  final bool cancelling;
  final VoidCallback onCancel;

  const _LeaveRequestCard({
    required this.request,
    required this.cancelling,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final days = '${request.days} ${request.days == 1 ? 'day' : 'days'}';
    final sameDay = formatDate(request.from) == formatDate(request.to);

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: context.subtleFill.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  request.type,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: context.textStrong,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              _StatusBadge(status: request.status.label),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(Icons.event_rounded, size: 15, color: context.textSubtle),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  sameDay
                      ? formatDate(request.from)
                      : '${formatDate(request.from)}  →  ${formatDate(request.to)}',
                  style: TextStyle(fontSize: 13, color: context.textBody),
                ),
              ),
              Text(
                days,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: context.textStrong,
                ),
              ),
            ],
          ),
          if (request.reason.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              request.reason,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13.5, color: context.textBody),
            ),
          ],
          // The reviewer's note, e.g. why it was rejected.
          if (request.adminRemarks != null) ...[
            const SizedBox(height: 4),
            Text(
              request.adminRemarks!,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontStyle: FontStyle.italic,
                color: context.textSubtle,
              ),
            ),
          ],
          if (request.canCancel) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: _CancelAction(busy: cancelling, onTap: onCancel, prominent: true),
            ),
          ],
        ],
      ),
    );
  }
}

/// "Cancel" for a pending request, or a spinner while it is cancelling.
class _CancelAction extends StatelessWidget {
  final bool busy;
  final VoidCallback onTap;

  /// An outlined button (cards) rather than a text link (table).
  final bool prominent;

  const _CancelAction({
    required this.busy,
    required this.onTap,
    this.prominent = false,
  });

  @override
  Widget build(BuildContext context) {
    if (busy) {
      return const SizedBox(
        width: 16,
        height: 16,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }
    const style = TextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w700,
      color: AppColors.kDanger,
    );
    if (prominent) {
      return OutlinedButton.icon(
        onPressed: onTap,
        icon: const Icon(Icons.close_rounded, size: 16),
        label: const Text('Cancel request', style: style),
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.kDanger,
          side: BorderSide(color: AppColors.kDanger.withValues(alpha: 0.4)),
          visualDensity: VisualDensity.compact,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      );
    }
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 2, vertical: 2),
        child: Text('Cancel', style: style),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final String status;

  const _StatusBadge({required this.status});

  @override
  Widget build(BuildContext context) {
    Color bg, fg;

    switch (status.toLowerCase()) {
      case 'approved':
        bg = AppColors.ink500.withValues(alpha: 0.15);
        fg = AppColors.ink600;
        break;
      case 'rejected':
        bg = AppColors.kDanger.withValues(alpha: 0.15);
        fg = AppColors.kDanger;
        break;
      case 'cancelled':
        bg = AppColors.slate500.withValues(alpha: 0.15);
        fg = AppColors.slate600;
        break;
      default: // Pending
        bg = AppColors.gold500.withValues(alpha: 0.15);
        fg = AppColors.gold700;
    }

    final ink = context.isDarkMode ? Colors.white : fg;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: context.isDarkMode ? bg.withValues(alpha: 0.3) : bg,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          // One line, always: the column sizes itself to fit.
          Text(
            status,
            maxLines: 1,
            softWrap: false,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: ink,
            ),
          ),
        ],
      ),
    );
  }
}
