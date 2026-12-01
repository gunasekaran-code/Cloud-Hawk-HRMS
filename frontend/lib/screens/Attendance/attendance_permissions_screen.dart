import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/attendance_permission_model.dart';
import '../../routes/app_routes.dart';
import '../../services/api_client.dart';
import '../../services/attendance_permission_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/glass_toast.dart';
import '../../utils/formatters.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/app_table.dart';
import '../../widgets/section_card.dart';
import '../../widgets/app_dropdown.dart';
import '../../widgets/app_date&time.dart';

class AttendancePermissionsScreen extends StatefulWidget {
  /// Defaults to [AttendancePermissionService.instance].
  final AttendancePermissionService? service;

  const AttendancePermissionsScreen({super.key, this.service});

  @override
  State<AttendancePermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionsScreenState extends State<AttendancePermissionsScreen> {
  static const double _gap = 14;
  static const int _pageSize = 20;

  // Form State
  final _formKey = GlobalKey<FormState>();
  DateTime? _selectedDate;
  PermissionType _selectedType = PermissionType.lateArrival;

  TimeOfDay? _fromTime;
  TimeOfDay? _toTime;
  final TextEditingController _reasonController = TextEditingController();
  bool _submitting = false;

  // Requests, newest first, filtered on the server.
  List<PermissionRequest> _requests = [];
  int _total = 0;
  bool _loading = true;
  bool _loadingMore = false;
  Object? _error;
  String _statusFilter = 'All';

  /// Bumped on every reload so an older answer can't replace a newer one
  /// after the filter changes.
  int _request = 0;

  AttendancePermissionService get _service =>
      widget.service ?? AttendancePermissionService.instance;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Reloads the first page for the current filter.
  Future<void> _load() async {
    final request = ++_request;
    // Already true on the first load, which runs before the first build.
    if (!_loading) setState(() => _loading = true);
    try {
      final page = await _service.load(
        status: PermissionStatus.fromLabel(_statusFilter),
        perPage: _pageSize,
      );
      if (!mounted || request != _request) return;
      setState(() {
        _requests = page.requests;
        _total = page.total;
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

  Future<void> _loadMore() async {
    final request = _request;
    setState(() => _loadingMore = true);
    try {
      final page = await _service.load(
        status: PermissionStatus.fromLabel(_statusFilter),
        page: _requests.length ~/ _pageSize + 1,
        perPage: _pageSize,
      );
      if (!mounted || request != _request) return;
      setState(() {
        _requests = [..._requests, ...page.requests];
        _total = page.total;
      });
    } catch (e) {
      ToastService.show(
        title: "Couldn't load more",
        message: e is ApiException ? e.message : 'Please try again.',
        type: ToastType.error,
      );
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _selectDate(BuildContext context) async {
    final picked = await AppDateTimePicker.show(
      context: context,
      mode: AppDateTimeMode.date,
      initial: _selectedDate ?? DateTime.now(),
      firstDate: DateTime.now().subtract(const Duration(days: 30)),
      lastDate: DateTime.now().add(const Duration(days: 90)),
    );

    if (picked != null) {
      setState(() => _selectedDate = picked);
    }
  }

  Future<void> _selectTime(BuildContext context, bool isFrom) async {
    final initialTime = isFrom 
        ? (_fromTime ?? TimeOfDay.now()) 
        : (_toTime ?? _fromTime ?? TimeOfDay.now());

    final now = DateTime.now();
    final pickedAt = await AppDateTimePicker.show(
      context: context,
      mode: AppDateTimeMode.time,
      minuteStep: 1,
      initial: DateTime(now.year, now.month, now.day, initialTime.hour, initialTime.minute),
    );
    final picked = pickedAt == null ? null : TimeOfDay.fromDateTime(pickedAt);

    if (picked != null) {
      setState(() {
        if (isFrom) {
          _fromTime = picked;
        } else {
          _toTime = picked;
        }
      });
    }
  }

  Future<void> _submitRequest() async {
    if (!_formKey.currentState!.validate()) return;
    
    if (_selectedDate == null) {
      ToastService.show(title: 'Missing date', message: 'Please select a date.', type: ToastType.error);
      return;
    }
    if (_fromTime == null || _toTime == null) {
      ToastService.show(title: 'Missing time', message: 'Please select both from and to times.', type: ToastType.error);
      return;
    }

    final permission = NewPermission(
      date: _selectedDate!,
      type: _selectedType,
      from: _fromTime!,
      to: _toTime!,
      reason: _reasonController.text,
    );
    if (!permission.isValidWindow) {
      ToastService.show(
        title: 'Check the times',
        message: '“To” time must be after the “From” time.',
        type: ToastType.error,
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      await _service.submit(permission);
      if (!mounted) return;
      setState(() {
        // Reset form
        _selectedDate = null;
        _selectedType = PermissionType.lateArrival;
        _fromTime = null;
        _toTime = null;
        _reasonController.clear();
      });
      ToastService.show(
        title: 'Request Submitted',
        message: 'Your permission request has been sent for approval.',
        type: ToastType.success,
      );
      _load();
    } catch (e) {
      ToastService.show(
        title: "Couldn't submit",
        message: e is ApiException ? e.message : 'Please try again.',
        type: ToastType.error,
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  String _formatTimeOfDay(TimeOfDay? time) {
    if (time == null) return '--:-- --';
    final now = DateTime.now();
    final dt = DateTime(now.year, now.month, now.day, time.hour, time.minute);
    return DateFormat('hh:mm a').format(dt);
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
      currentRoute: AppRoutes.attendancePermissions,
      title: 'Permissions',
      titleWidget: const AppLogo(),
      body: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 28 + context.navBarClearance),
        children: [
          const _PageTitle(
            title: 'Permissions',
            subtitle: 'Request permission to come late, leave early or step out',
          ),
          const SizedBox(height: _gap + 6),

          // Main Content Layout
          LayoutBuilder(builder: (context, constraints) {
            final applyForm = _buildPermissionForm(context);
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
    );
  }

  Widget _buildPermissionForm(BuildContext context) {
    return SectionCard(
      title: 'New Permission',
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Date', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            InkWell(
              onTap: () => _selectDate(context),
              child: InputDecorator(
                decoration: const InputDecoration(
                  contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  suffixIcon: Icon(Icons.calendar_today_outlined, size: 18),
                ),
                child: Text(
                  _selectedDate != null ? formatDate(_selectedDate!) : 'dd/mm/yyyy',
                  style: TextStyle(
                    color: _selectedDate != null ? context.textStrong : context.textSubtle,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            
            const Text('Type', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            AppDropdown<PermissionType>(
              value: _selectedType,
              items: PermissionType.values
                  .map((c) => DropdownMenuItem(
                        value: c,
                        child: Text(c.label, overflow: TextOverflow.ellipsis),
                      ))
                  .toList(),
              onChanged: (val) => setState(() => _selectedType = val!),
            ),
            const SizedBox(height: 12),

            // Time Row
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('From', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 4),
                      InkWell(
                        onTap: () => _selectTime(context, true),
                        child: InputDecorator(
                          decoration: const InputDecoration(
                            contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            suffixIcon: Icon(Icons.access_time_rounded, size: 18),
                          ),
                          child: Text(
                            _formatTimeOfDay(_fromTime),
                            style: TextStyle(color: _fromTime != null ? context.textStrong : context.textSubtle),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('To', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 4),
                      InkWell(
                        onTap: () => _selectTime(context, false),
                        child: InputDecorator(
                          decoration: const InputDecoration(
                            contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            suffixIcon: Icon(Icons.access_time_rounded, size: 18),
                          ),
                          child: Text(
                            _formatTimeOfDay(_toTime),
                            style: TextStyle(color: _toTime != null ? context.textStrong : context.textSubtle),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            TextFormField(
              controller: _reasonController,
              maxLines: 2,
              decoration: const InputDecoration(
                hintText: 'Reason (e.g. doctor appointment)',
                contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              ),
              validator: (val) => val == null || val.trim().isEmpty ? 'Required' : null,
            ),
            const SizedBox(height: 16),

            SizedBox(
              height: 48,
              child: ElevatedButton(
                onPressed: _submitting ? null : _submitRequest,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.ink600, // Matches standard blue button
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: AppColors.ink600.withValues(alpha: 0.45),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  elevation: 0,
                ),
                child: _submitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                      )
                    : const Text(
                        'Submit Request',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                      ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              "Once approved, a late-arrival / short permission excuses your lateness for that day — your check-in won't be marked late within the permitted time.",
              style: TextStyle(fontSize: 12, color: context.textSubtle, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRequestsTable(BuildContext context) {
    final valueStyle = AppTable.valueStyle(context);
    final error = _error;

    return SectionCard(
      title: 'Requests',
      trailing: AppTableFilter(
        value: _statusFilter,
        onChanged: (val) {
          setState(() => _statusFilter = val);
          _load();
        },
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 2,
            child: _loading && _requests.isNotEmpty
                ? const LinearProgressIndicator()
                : null,
          ),
          AppTable(
            headers: const ['DATE', 'TYPE', 'WINDOW', 'REASON', 'STATUS'],
            columnWidths: const {
              0: FlexColumnWidth(1.4),
              1: FlexColumnWidth(1.4),
              2: FlexColumnWidth(1.9),
              3: FlexColumnWidth(1.8),
              4: FlexColumnWidth(1.4),
            },
            loading: _loading,
            emptyMessage: error != null
                ? (error is ApiException
                    ? error.message
                    : "Couldn't load your requests.")
                : _statusFilter == 'All'
                    ? 'No requests.'
                    : 'No ${_statusFilter.toLowerCase()} requests.',
            rows: [
              for (final request in _requests)
                [
                  Text(formatDate(request.date), style: valueStyle),
                  Text(request.type.label, style: valueStyle),
                  Text(
                    '${_formatTimeOfDay(request.from)} - ${_formatTimeOfDay(request.to)}',
                    style: valueStyle,
                  ),
                  Column(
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
                          style: TextStyle(
                              fontSize: 11.5, color: context.textSubtle),
                        ),
                    ],
                  ),
                  _StatusBadge(status: request.status.label),
                ],
            ],
          ),
          if (error != null && !_loading && _requests.isEmpty)
            Center(
              child: TextButton(
                onPressed: _load,
                child: const Text('Try again'),
              ),
            ),
          if (_requests.length < _total && !_loading)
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

class _StatusBadge extends StatelessWidget {
  final String status;

  const _StatusBadge({required this.status});

  @override
  Widget build(BuildContext context) {
    Color bg, fg;

    switch (status.toLowerCase()) {
      case 'approved':
        bg = Colors.green.withValues(alpha: 0.15);
        fg = Colors.green[700]!;
        break;
      case 'rejected':
        bg = Colors.red.withValues(alpha: 0.15);
        fg = Colors.red[700]!;
        break;
      default: // Pending
        bg = AppColors.gold500.withValues(alpha: 0.15);
        fg = AppColors.gold700;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: context.isDarkMode ? bg.withValues(alpha: 0.3) : bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        status,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: context.isDarkMode ? Colors.white : fg,
        ),
      ),
    );
  }
}