import 'package:cloudhawk_hrms/models/auth_user.dart';
import 'package:cloudhawk_hrms/models/my_payslip_model.dart';
import 'package:cloudhawk_hrms/services/api_client.dart';
import 'package:cloudhawk_hrms/services/auth_service.dart';
import 'package:cloudhawk_hrms/services/my_payslip_service.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeApi implements ApiClient {
  _FakeApi(this.response);

  final Map<String, Object?> response;
  String? requestedPath;
  Map<String, String>? requestedQuery;

  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async {
    requestedPath = path;
    requestedQuery = query;
    return response;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final row = <String, Object?>{
    'user_id': 42,
    'employee_code': 'EMP-0042',
    'full_name': 'Alex Employee',
    'department_name': 'Engineering',
    'designation_name': 'Developer',
    'joining_date': '2024-06-15',
    'pay_period': '2026-10',
    'provisional': false,
    'as_of': '2026-10-31',
    'days_elapsed': 26,
    'days_remaining': 0,
    'monthly_salary': '50000.00',
    'additional_earnings': '1500.00',
    'other_deductions': '250.00',
    'working_days': 26,
    'per_day_rate': '1923.08',
    'present_days': 23,
    'half_days': 1,
    'leave_days': 1,
    'absent_days': 1,
    'late_count': 2,
    'paid_days': '24.5',
    'lop_days': '1.5',
    'lop_deductions': '2884.62',
    'deductions': '3134.62',
    'overtime_hours': '2.5',
    'overtime_incentive': '500.00',
    'net_pay': '48865.38',
  };

  test('maps the backend payslip response to payroll values', () {
    final payslip = MyPayslip.fromJson(row);

    expect(payslip.month, DateTime(2026, 10));
    expect(payslip.employeeName, 'Alex Employee');
    expect(payslip.workingDays, 26);
    expect(payslip.paidDays, 24.5);
    expect(payslip.lopDeductions, 2884.62);
    expect(payslip.totalEarnings, 52000);
    expect(payslip.netPay, 48865.38);
  });

  test('loads the selected month and only returns the signed-in user',
      () async {
    final previousUser = AuthService.instance.user.value;
    AuthService.instance.user.value = const AuthUser(
      id: 42,
      fullName: 'Alex Employee',
      email: 'alex@example.test',
    );
    final api = _FakeApi({
      'month': '2026-10',
      'payroll': [
        {...row, 'user_id': 41, 'full_name': 'Another Employee'},
        row,
      ],
    });

    try {
      final payslip =
          await MyPayslipService(api: api).load(DateTime(2026, 10, 12));

      expect(api.requestedPath, '/payroll');
      expect(api.requestedQuery, {'month': '2026-10', 'user_id': '42'});
      expect(payslip.userId, 42);
      expect(payslip.employeeName, 'Alex Employee');
    } finally {
      AuthService.instance.user.value = previousUser;
    }
  });

  test('generates a valid PDF from the backend payslip response', () async {
    final previousUser = AuthService.instance.user.value;
    AuthService.instance.user.value = const AuthUser(
      id: 42,
      fullName: 'Alex Employee',
      email: 'alex@example.test',
    );
    final api = _FakeApi({
      'month': '2026-10',
      'payroll': [row],
    });

    try {
      final bytes = await MyPayslipService(api: api).generatePdf(
        DateTime(2026, 10),
      );

      expect(bytes.take(5), [37, 80, 68, 70, 45]);
      expect(api.requestedPath, '/payroll');
    } finally {
      AuthService.instance.user.value = previousUser;
    }
  });
}
