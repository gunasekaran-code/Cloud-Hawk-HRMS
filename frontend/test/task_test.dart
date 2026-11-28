import 'package:cloudhawk_hrms/models/task_model.dart';
import 'package:cloudhawk_hrms/screens/Productivity/MyTasks_screen.dart';
import 'package:cloudhawk_hrms/services/api_client.dart';
import 'package:cloudhawk_hrms/services/task_service.dart';
import 'package:cloudhawk_hrms/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers `/tasks` like the backend's `data` field and records writes.
class _FakeApi implements ApiClient {
  Map<String, String>? lastQuery;
  (String, Map<String, dynamic>?)? lastPatch;

  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async {
    expect(path, '/tasks');
    lastQuery = query;
    // Shaped like Task::listFor.
    return [
      {
        'id': 7,
        'title': 'Fix payroll rounding',
        'description': 'Off by ₹1',
        'assigned_to': 42,
        'assigned_by': 5,
        'due_date': '2026-11-02',
        'priority': 'high',
        'status': 'in_progress',
        'assignee_name': 'Guna Sekaran V',
        'assigner_name': 'GURU MANOJ R',
      },
      {
        'id': 8,
        'title': 'Docs',
        'description': '',
        'due_date': null,
        'priority': 'low',
        'status': 'done',
        'assigner_name': null,
      },
    ];
  }

  @override
  Future<dynamic> patch(String path, [Map<String, dynamic>? body]) async {
    lastPatch = (path, body);
    return {
      'id': 7,
      'title': 'Fix payroll rounding',
      'due_date': '2026-11-02',
      'priority': 'high',
      'status': body!['status'],
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('lists the signed-in user\'s own tasks', () async {
    final api = _FakeApi();
    final tasks = await ApiTaskService(api: api, userId: () => 42)
        .load(status: TaskStatus.inProgress);

    // Admins would otherwise get everyone's tasks.
    expect(api.lastQuery, {'user_id': '42', 'status': 'in_progress'});

    final [fix, docs] = tasks;
    expect(fix.id, '7');
    expect(fix.priority, TaskPriority.high);
    expect(fix.status, TaskStatus.inProgress);
    expect(fix.dueDate, DateTime(2026, 11, 2));
    expect(fix.description, 'Off by ₹1');
    expect(fix.assignedBy, 'GURU MANOJ R');
    expect(fix.isOverdue(DateTime(2026, 11, 3)), isTrue);
    expect(fix.isOverdue(DateTime(2026, 11, 2, 18)), isFalse);

    expect(docs.dueDate, isNull);
    expect(docs.description, isNull);
    expect(docs.isOverdue(DateTime(2030)), isFalse);
  });

  test('updates progress and keeps the assigner', () async {
    final api = _FakeApi();
    final service = ApiTaskService(api: api, userId: () => 42);
    final task = (await service.load()).first;

    final saved = await service.setStatus(task, TaskStatus.done);

    expect(api.lastPatch!.$1, '/tasks/7/status');
    expect(api.lastPatch!.$2, {'status': 'done'});
    expect(saved.status, TaskStatus.done);
    expect(saved.assignedBy, 'GURU MANOJ R');
    expect(saved.isOverdue(DateTime(2030)), isFalse); // done is never overdue
  });

  testWidgets('shows tasks and updates a status from the badge',
      (tester) async {
    // Wide enough for the whole table (it scrolls sideways on phones).
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: MyTasksScreen(service: DemoTaskService()),
    ));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Fix payroll rounding'), findsOneWidget);
    expect(find.text('Overdue'), findsOneWidget);
    expect(find.text('From GURU MANOJ R'), findsNWidgets(2));

    // The first task is Pending; move it to In Progress.
    await tester.tap(find.byTooltip('Update progress').first);
    await tester.pumpAndSettle();
    await tester.tap(
        find.widgetWithText(PopupMenuItem<TaskStatus>, 'In Progress'));
    await tester.pump(const Duration(seconds: 1));

    expect(
        find.descendant(
            of: find.byType(Table), matching: find.text('Pending')),
        findsNothing);
    expect(
        find.descendant(
            of: find.byType(Table), matching: find.text('In Progress')),
        findsNWidgets(2));

    // Let the confirmation toast finish.
    await tester.pump(const Duration(seconds: 5));
  });
}
