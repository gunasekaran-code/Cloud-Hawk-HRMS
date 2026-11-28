enum TaskStatus {
  todo('todo', 'Pending'),
  inProgress('in_progress', 'In Progress'),
  done('done', 'Completed');

  const TaskStatus(this.apiValue, this.label);
  final String apiValue;
  final String label;

  static TaskStatus fromApi(Object? value) => values.firstWhere(
        (s) => s.apiValue == value,
        orElse: () => TaskStatus.todo,
      );

  /// The filter label ("All", "Pending" …) as a status; null for "All".
  static TaskStatus? fromLabel(String label) {
    for (final s in values) {
      if (s.label == label) return s;
    }
    return null;
  }
}

enum TaskPriority {
  high('High'),
  medium('Medium'),
  low('Low');

  const TaskPriority(this.label);
  final String label;

  static TaskPriority fromApi(Object? value) => values.firstWhere(
        (p) => p.name == value,
        orElse: () => TaskPriority.medium,
      );
}

/// A task assigned to the employee (`tasks` row).
class AppTask {
  final String id;
  final String title;
  final String? description;
  final TaskPriority priority;
  final DateTime? dueDate;
  final TaskStatus status;

  /// Who assigned it.
  final String? assignedBy;

  const AppTask({
    required this.id,
    required this.title,
    this.description,
    this.priority = TaskPriority.medium,
    this.dueDate,
    this.status = TaskStatus.todo,
    this.assignedBy,
  });

  AppTask copyWith({TaskStatus? status}) => AppTask(
        id: id,
        title: title,
        description: description,
        priority: priority,
        dueDate: dueDate,
        status: status ?? this.status,
        assignedBy: assignedBy,
      );

  /// Past its due date and not finished.
  bool isOverdue(DateTime now) =>
      status != TaskStatus.done &&
      dueDate != null &&
      dueDate!.isBefore(DateTime(now.year, now.month, now.day));
}
