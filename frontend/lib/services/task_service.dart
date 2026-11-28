import '../models/task_model.dart';
import 'api_client.dart';
import 'auth_service.dart';

/// Where the My Tasks page gets the employee's tasks and updates progress.
///
/// The app uses [instance]; swap in [DemoTaskService] to work on the UI
/// without the backend.
abstract class TaskService {
  static TaskService instance = ApiTaskService();

  /// Tasks assigned to the employee: open ones first, then by priority and
  /// due date. A null [status] means every status.
  Future<List<AppTask>> load({TaskStatus? status});

  /// Moves [task] to [status] and returns it as saved.
  Future<AppTask> setStatus(AppTask task, TaskStatus status);
}

/// Backed by `GET /tasks` and `PATCH /tasks/{id}/status`.
class ApiTaskService implements TaskService {
  ApiTaskService({ApiClient? api, int? Function()? userId})
      : _api = api ?? ApiClient.instance,
        _userId = userId ?? (() => AuthService.instance.user.value?.id);

  final ApiClient _api;
  final int? Function() _userId;

  @override
  Future<List<AppTask>> load({TaskStatus? status}) async {
    final me = _userId();
    final data = await _api.get('/tasks', query: {
      // Admins get everyone's tasks unless asked for one person; this is
      // the employee's own page. Employees always get their own.
      if (me != null) 'user_id': '$me',
      if (status != null) 'status': status.apiValue,
    });
    return [
      if (data is List)
        for (final t in data)
          if (t is Map) _task(Map<String, dynamic>.from(t)),
    ];
  }

  @override
  Future<AppTask> setStatus(AppTask task, TaskStatus status) async {
    final saved = await _api.patch('/tasks/${task.id}/status', {
      'status': status.apiValue,
    });
    // The saved row has no assigner name; keep the one already shown.
    return saved is Map
        ? _task({...Map<String, dynamic>.from(saved), 'assigner_name': task.assignedBy})
        : task.copyWith(status: status);
  }

  static AppTask _task(Map<String, dynamic> t) {
    final due = DateTime.tryParse('${t['due_date'] ?? ''}');
    return AppTask(
      id: '${t['id']}',
      title: '${t['title'] ?? ''}',
      description: _text(t['description']),
      priority: TaskPriority.fromApi(t['priority']),
      dueDate: due == null ? null : DateTime(due.year, due.month, due.day),
      status: TaskStatus.fromApi(t['status']),
      assignedBy: _text(t['assigner_name']),
    );
  }

  static String? _text(Object? value) {
    final s = value?.toString().trim();
    return s == null || s.isEmpty ? null : s;
  }
}

/// A few sample tasks kept in memory.
class DemoTaskService implements TaskService {
  DemoTaskService({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  static const Duration _latency = Duration(milliseconds: 300);

  late final List<AppTask> _tasks = () {
    final now = _clock();
    DateTime inDays(int d) => DateTime(now.year, now.month, now.day + d);
    return [
      AppTask(id: '1', title: 'Fix payroll rounding', description: 'Net pay is off by ₹1 for half days.', priority: TaskPriority.high, dueDate: inDays(-1), assignedBy: 'GURU MANOJ R'),
      AppTask(id: '2', title: 'Leave screen review', priority: TaskPriority.medium, dueDate: inDays(3), status: TaskStatus.inProgress, assignedBy: 'GURU MANOJ R'),
      const AppTask(id: '3', title: 'Update onboarding docs', priority: TaskPriority.low, status: TaskStatus.done, assignedBy: 'Shunmuga Eswari M'),
    ];
  }();

  @override
  Future<List<AppTask>> load({TaskStatus? status}) async {
    await Future<void>.delayed(_latency);
    return [for (final t in _tasks) if (status == null || t.status == status) t];
  }

  @override
  Future<AppTask> setStatus(AppTask task, TaskStatus status) async {
    await Future<void>.delayed(_latency);
    final saved = task.copyWith(status: status);
    final i = _tasks.indexWhere((t) => t.id == task.id);
    if (i >= 0) _tasks[i] = saved;
    return saved;
  }
}
