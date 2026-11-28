import 'package:cloudhawk_hrms/models/employee_dashboard.dart';
import 'package:cloudhawk_hrms/services/api_client.dart';
import 'package:cloudhawk_hrms/services/employee_dashboard_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers GETs from a path -> data map, like the backend's `data` field.
class _FakeApi implements ApiClient {
  _FakeApi(this.responses);
  final Map<String, Object?> responses;

  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async {
    final key = query == null ? path : '$path?${query.values.join()}';
    if (!responses.containsKey(key)) {
      throw const ApiException('Not found', statusCode: 404);
    }
    return responses[key];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final year = DateTime.now().year;

  // Shaped like DashboardController::employee.
  Map<String, Object?> dashboard() => {
        'today': {
          'date': '$year-11-03',
          'attendance': {
            'attendance_date': '$year-11-03',
            'check_in_time': '$year-11-03 09:58:00',
            'check_out_time': null,
            'working_minutes': null,
            'status': 'late',
          },
        },
        'monthly': {
          'counts': {'present': 1, 'late': 2, 'half_day': 1, 'absent': 0},
          'total_work_minutes': '900',
          'days_in_month': 25,
          'full_day_hours': 8,
        },
        'payroll': {
          'monthly_salary': 15000,
          'paid_days': 2.5,
          'working_days': 25,
          'overtime_incentive': 0,
          'overtime_minutes': 0,
          'deductions': 1200.5,
          'additional_earnings': 200,
          'lop_days': 1.0,
        },
        'pending_leaves': 1,
        'open_tasks_count': 7,
        'open_tickets_count': '2',
        'my_tasks': [
          {'id': 1, 'title': 'Ship login', 'due_date': '$year-11-05'},
        ],
        'latest_announcement': {
          'title': 'Town Hall',
          'body': 'Friday 4 PM',
          'pinned': 1,
          'created_at': '$year-11-01 10:00:00',
          'author': 'HR',
        },
        'upcoming_holidays': [
          {'name': 'Christmas', 'holiday_date': '$year-12-25'},
        ],
        'recent_attendance': [
          {
            'attendance_date': '$year-11-03',
            'check_in_time': '$year-11-03 09:58:00',
            'status': 'late',
          },
          {
            'attendance_date': '$year-11-02',
            'check_in_time': '$year-11-02 09:40:00',
            'check_out_time': '$year-11-02 18:30:00',
            'status': 'present',
          },
        ],
      };

  test('maps the employee dashboard and its extra calls', () async {
    final repo = ApiEmployeeDashboardRepository(
      api: _FakeApi({
        '/dashboard/employee': dashboard(),
        '/holidays?$year': [
          {'name': 'Diwali', 'occurs_on': '$year-11-01'},
        ],
        '/holidays?${year + 1}': [
          {'name': 'Pongal', 'occurs_on': '${year + 1}-01-15'},
        ],
        '/celebrations?60': {
          'today': {
            'birthdays': [
              {'full_name': 'Priya'},
            ],
            'anniversaries': [],
          },
          'upcoming': [
            {
              'full_name': 'Arun',
              'type': 'anniversary',
              'date': '$year-11-30',
              'years': 3,
            },
          ],
        },
        '/notifications': {'unread_count': 4},
        '/messages/unread': {'unread_total': 9},
      }),
    );

    final data = await repo.load();

    expect(data.today.checkIn, DateTime(year, 11, 3, 9, 58));
    expect(data.today.isWorking, isTrue);
    expect(data.todayStatus, AttendanceStatus.late);
    // Today's late row is taken out of the month and added back once.
    expect(data.month.count(AttendanceStatus.late), 1);
    expect(data.countWithToday(AttendanceStatus.late), 2);
    expect(data.month.workedBeforeToday, const Duration(minutes: 900));
    expect(data.month.workingDays, 25);

    expect(data.payslip.paidDays, 2.5);
    expect(data.payslip.lopDays, 1);
    expect(data.payslip.netPay, 15000 - 1000.5);

    expect(data.openTasks, 7);
    expect(data.openTickets, 2);
    expect(data.pendingLeaves, 1);
    expect(data.tasks.single.dueOn, DateTime(year, 11, 5));
    expect(data.notices.single.pinned, isTrue);

    expect(data.holidays.map((h) => h.name), ['Diwali', 'Pongal']);
    expect(data.recentAttendance.single.date, DateTime(year, 11, 2));
    expect(data.celebrations.map((c) => c.name), ['Priya', 'Arun']);
    expect(data.celebrations.last.kind, CelebrationKind.workAnniversary);
    expect(data.unreadNotifications, 4);
    expect(data.unreadMessages, 9);
  });

  test('falls back to the dashboard holidays when the extras fail', () async {
    final repo = ApiEmployeeDashboardRepository(
      api: _FakeApi({'/dashboard/employee': dashboard()}),
    );

    final data = await repo.load();

    expect(data.holidays.single.name, 'Christmas');
    expect(data.celebrations, isEmpty);
    expect(data.unreadMessages, 0);
  });

  test('a failed dashboard call fails the load', () async {
    final repo = ApiEmployeeDashboardRepository(api: _FakeApi({}));

    expect(repo.load(), throwsA(isA<ApiException>()));
  });
}
