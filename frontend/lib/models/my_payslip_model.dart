class MyPayslip {
  final int userId;
  final String? employeeCode;
  final String? employeeName;
  final String? department;
  final String? designation;
  final DateTime? joiningDate;
  final DateTime month;
  final bool isProvisional;
  final DateTime? countedUpTo;
  final int countedDays;
  final int remainingDays;
  final double monthlySalary;
  final double additionalEarnings;
  final double otherDeductions;
  final int workingDays;
  final double perDayRate;
  final int present;
  final double halfDays;
  final double paidLeave;
  final int absent;
  final int late;
  final double paidDays;
  final double lopDays;
  final double lopDeductions;
  final double deductions;
  final double overtimeHours;
  final double overtimeIncentive;
  final double netPay;

  const MyPayslip({
    required this.userId,
    required this.month,
    required this.isProvisional,
    required this.countedDays,
    required this.remainingDays,
    required this.monthlySalary,
    required this.additionalEarnings,
    required this.otherDeductions,
    required this.workingDays,
    required this.perDayRate,
    required this.present,
    required this.halfDays,
    required this.paidLeave,
    required this.absent,
    required this.late,
    required this.paidDays,
    required this.lopDays,
    required this.lopDeductions,
    required this.deductions,
    required this.overtimeHours,
    required this.overtimeIncentive,
    required this.netPay,
    this.employeeCode,
    this.employeeName,
    this.department,
    this.designation,
    this.joiningDate,
    this.countedUpTo,
  });

  double get totalEarnings =>
      monthlySalary + additionalEarnings + overtimeIncentive;

  factory MyPayslip.fromJson(Map<String, dynamic> json) {
    final period = _text(json['pay_period']);
    final parsedMonth = period == null ? null : DateTime.tryParse('$period-01');
    if (parsedMonth == null) {
      throw const FormatException('Payslip has an invalid pay period.');
    }

    return MyPayslip(
      userId: _int(json['user_id']),
      employeeCode: _text(json['employee_code']),
      employeeName: _text(json['full_name']),
      department: _text(json['department_name']),
      designation: _text(json['designation_name']),
      joiningDate: _date(json['joining_date']),
      month: DateTime(parsedMonth.year, parsedMonth.month),
      isProvisional: json['provisional'] == true,
      countedUpTo: _date(json['as_of']),
      countedDays: _int(json['days_elapsed']),
      remainingDays: _int(json['days_remaining']),
      monthlySalary: _double(json['monthly_salary']),
      additionalEarnings: _double(json['additional_earnings']),
      otherDeductions: _double(json['other_deductions']),
      workingDays: _int(json['working_days']),
      perDayRate: _double(json['per_day_rate']),
      present: _int(json['present_days']),
      halfDays: _double(json['half_days']),
      paidLeave: _double(json['leave_days']),
      absent: _int(json['absent_days']),
      late: _int(json['late_count']),
      paidDays: _double(json['paid_days']),
      lopDays: _double(json['lop_days']),
      lopDeductions: _double(json['lop_deductions']),
      deductions: _double(json['deductions']),
      overtimeHours: _double(json['overtime_hours']),
      overtimeIncentive: _double(json['overtime_incentive']),
      netPay: _double(json['net_pay']),
    );
  }

  static int _int(Object? value) =>
      (value is num ? value : num.tryParse('$value') ?? 0).round();

  static double _double(Object? value) =>
      value is num ? value.toDouble() : double.tryParse('$value') ?? 0;

  static String? _text(Object? value) {
    final text = value?.toString().trim();
    return text == null || text.isEmpty ? null : text;
  }

  static DateTime? _date(Object? value) {
    final text = _text(value);
    if (text == null) return null;
    return DateTime.tryParse(text.replaceFirst(' ', 'T'));
  }
}
