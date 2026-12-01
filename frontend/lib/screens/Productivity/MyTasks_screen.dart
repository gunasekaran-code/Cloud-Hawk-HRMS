import 'package:flutter/material.dart';
import '../../models/task_model.dart';
import '../../routes/app_routes.dart';
import '../../services/api_client.dart';
import '../../services/task_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/glass_toast.dart';
import '../../utils/formatters.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/app_table.dart';
import '../../widgets/section_card.dart';

// ---------------------------------------------------------------------------
// MAIN SCREEN
// ---------------------------------------------------------------------------

class MyTasksScreen extends StatefulWidget {
  /// Defaults to [TaskService.instance].
  final TaskService? service;

  const MyTasksScreen({super.key, this.service});

  @override
  State<MyTasksScreen> createState() => _MyTasksScreenState();
}

class _MyTasksScreenState extends State<MyTasksScreen> {
  static const double _gap = 16;

  String _statusFilter = 'All';

  List<AppTask> _tasks = [];
  bool _loading = true;
  Object? _error;

  /// Bumped on every reload so an older answer can't replace a newer one
  /// after the filter changes.
  int _request = 0;

  /// Tasks whose status is being saved, by id.
  final Set<String> _saving = {};

  TaskService get _service => widget.service ?? TaskService.instance;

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
      final tasks =
          await _service.load(status: TaskStatus.fromLabel(_statusFilter));
      if (!mounted || request != _request) return;
      setState(() {
        _tasks = tasks;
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

  Future<void> _setStatus(AppTask task, TaskStatus status) async {
    if (status == task.status) return;
    setState(() => _saving.add(task.id));
    try {
      final saved = await _service.setStatus(task, status);
      if (!mounted) return;
      setState(() {
        final filter = TaskStatus.fromLabel(_statusFilter);
        _tasks = [
          for (final t in _tasks)
            if (t.id != task.id)
              t
            // Moved out of the filtered status: drop it from this view.
            else if (filter == null || saved.status == filter)
              saved,
        ];
      });
      ToastService.show(
        title: 'Task updated',
        message: '“${task.title}” is now ${status.label.toLowerCase()}.',
        type: ToastType.success,
      );
    } catch (e) {
      ToastService.show(
        title: "Couldn't update the task",
        message: e is ApiException ? e.message : 'Please try again.',
        type: ToastType.error,
      );
    } finally {
      if (mounted) setState(() => _saving.remove(task.id));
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
      currentRoute: AppRoutes.myTasks,
      title: 'My Tasks',
      titleWidget: const AppLogo(),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 28 + context.navBarClearance),
          children: [
            const _PageTitle(
              title: 'My Tasks',
              subtitle: 'Your assigned tasks — update progress',
            ),
            const SizedBox(height: _gap + 8),
            _buildTasksCard(context),
          ],
        ),
      ),
    );
  }

  Widget _buildTasksCard(BuildContext context) {
    final valueStyle = AppTable.valueStyle(context);
    final now = DateTime.now();
    final error = _error;

    return SectionCard(
      title: 'Tasks',
      trailing: AppTableFilter(
        value: _statusFilter,
        options: ['All', for (final s in TaskStatus.values) s.label],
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
            child: _loading && _tasks.isNotEmpty
                ? const LinearProgressIndicator()
                : null,
          ),
          AppTable(
            headers: const ['TASK', 'PRIORITY', 'DUE', 'STATUS'],
            columnWidths: const {
              0: FlexColumnWidth(2.2),
              1: FlexColumnWidth(2.9),
              2: FlexColumnWidth(1.6),
              3: FlexColumnWidth(3.3),
            },
            loading: _loading,
            emptyMessage: error != null
                ? (error is ApiException
                    ? error.message
                    : "Couldn't load your tasks.")
                : _statusFilter == 'All'
                    ? 'No tasks.'
                    : 'No ${_statusFilter.toLowerCase()} tasks.',
            rows: [
              for (final task in _tasks)
                [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        task.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: valueStyle,
                      ),
                      if (task.description != null)
                        Text(
                          task.description!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 12, color: context.textBody),
                        ),
                      if (task.assignedBy != null)
                        Text(
                          'From ${task.assignedBy}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 11.5, color: context.textSubtle),
                        ),
                    ],
                  ),
                  _PriorityBadge(priority: task.priority.label),
                  task.dueDate == null
                      ? Text('—', style: valueStyle)
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              formatDate(task.dueDate!),
                              style: task.isOverdue(now)
                                  ? valueStyle.copyWith(color: AppColors.kDanger)
                                  : valueStyle,
                            ),
                            if (task.isOverdue(now))
                              const Text(
                                'Overdue',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.kDanger,
                                ),
                              ),
                          ],
                        ),
                  _StatusMenu(
                    status: task.status,
                    saving: _saving.contains(task.id),
                    onSelected: (status) => _setStatus(task, status),
                  ),
                ],
            ],
          ),
          if (error != null && !_loading && _tasks.isEmpty)
            Center(
              child: TextButton(
                onPressed: _load,
                child: const Text('Try again'),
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

/// The status badge, which opens a menu to move the task along.
class _StatusMenu extends StatelessWidget {
  final TaskStatus status;
  final bool saving;
  final ValueChanged<TaskStatus> onSelected;

  const _StatusMenu({
    required this.status,
    required this.saving,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    if (saving) {
      return const SizedBox(
        width: 16,
        height: 16,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }
    return PopupMenuButton<TaskStatus>(
      tooltip: 'Update progress',
      initialValue: status,
      onSelected: onSelected,
      itemBuilder: (context) => [
        for (final s in TaskStatus.values)
          PopupMenuItem(value: s, child: Text(s.label)),
      ],
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _StatusBadge(status: status.label),
          const SizedBox(width: 2),
          Icon(Icons.arrow_drop_down_rounded,
              size: 20, color: context.textSubtle),
        ],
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
      case 'completed':
        bg = Colors.green.withValues(alpha: 0.15);
        fg = Colors.green[700]!;
        break;
      case 'in progress':
        bg = AppColors.ink500.withValues(alpha: 0.15);
        fg = AppColors.ink600;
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

class _PriorityBadge extends StatelessWidget {
  final String priority;

  const _PriorityBadge({required this.priority});

  @override
  Widget build(BuildContext context) {
    Color color;

    switch (priority.toLowerCase()) {
      case 'high':
        color = AppColors.rose;
        break;
      case 'medium':
        color = AppColors.gold600;
        break;
      default: // Low
        color = AppColors.emerald;
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.flag_rounded, size: 14, color: color),
        const SizedBox(width: 4),
        Text(
          priority,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: context.textStrong,
          ),
        ),
      ],
    );
  }
}
