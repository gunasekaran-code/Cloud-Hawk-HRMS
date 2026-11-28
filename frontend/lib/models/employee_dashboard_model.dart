import 'package:flutter/foundation.dart';

class EmployeeDashboardData {
  final EmployeeProfile employee;
  final TodayAttendance today;
  final MonthAttendance month;
  final PayslipEstimate payslip;
  final List<Notice> notices;
  final List<TaskItem> tasks;
  final List<Holiday> holidays;
  final List<AttendanceRecord> recentAttendance;
  final List<Celebration> celebrations;
  final int openTickets;
  final int pendingLeaves;
  final int unreadNotifications;
  final int unreadMessages;

  const EmployeeDashboardData({
    required this.employee,
    required this.today,
    required this.month,
    required this.payslip,
    this.notices = const [],
    this.tasks = const [],
    this.holidays = const [],
    this.recentAttendance = const [],
    this.celebrations = const [],
    this.openTickets = 0,
    this.pendingLeaves = 0,
    this.unreadNotifications = 0,
    this.unreadMessages = 0,
  });

  factory EmployeeDashboardData.fromJson(Map<String, dynamic> json) {
    // latest_announcement from backend is returned as a single object, we put it in a list.
    final latestNotice = json['latest_announcement'];
    
    return EmployeeDashboardData(
      // The backend employee dashboard doesn't return full profile info; 
      // typically fetched from Auth/User state, but instantiated here with placeholders/nulls.
      employee: const EmployeeProfile(name: 'Employee', designation: 'Staff'), 
      today: TodayAttendance.fromJson(json['today']?['attendance'] ?? {}),
      month: MonthAttendance.fromJson(json['monthly'] ?? {}),
      payslip: PayslipEstimate.fromJson(json['payroll'] ?? {}),
      notices: latestNotice != null ? [Notice.fromJson(latestNotice)] : [],
      tasks: (json['my_tasks'] as List?)?.map((t) => TaskItem.fromJson(t)).toList() ?? [],
      holidays: (json['upcoming_holidays'] as List?)?.map((h) => Holiday.fromJson(h)).toList() ?? [],
      recentAttendance: (json['recent_attendance'] as List?)?.map((r) => AttendanceRecord.fromJson(r)).toList() ?? [],
      pendingLeaves: json['pending_leaves'] ?? 0,
      openTickets: json['open_tickets_count'] ?? 0,
      unreadNotifications: json['open_tasks_count'] ?? 0, 
    );
  }

  // ... (Keep all your existing helper methods like get todayStatus, countWithToday, etc.)
}

class EmployeeProfile {
  final String name;
  final String designation;
  final String? avatarUrl;

  const EmployeeProfile({required this.name, required this.designation, this.avatarUrl});
  String get firstName => name.trim().split(RegExp(r'\s+')).first;
}

enum AttendanceStatus {
  present('Present'), late('Late'), halfDay('Half Day'),
  wfh('WFH'), leave('Leave'), absent('Absent');

  const AttendanceStatus(this.label);
  final String label;

  static AttendanceStatus fromString(String? status) {
    switch (status) {
      case 'present': return AttendanceStatus.present;
      case 'late': return AttendanceStatus.late;
      case 'half_day': return AttendanceStatus.halfDay;
      case 'wfh': return AttendanceStatus.wfh;
      case 'leave': return AttendanceStatus.leave;
      default: return AttendanceStatus.absent;
    }
  }
}

class TodayAttendance {
  final DateTime? checkIn;
  final DateTime? checkOut;

  const TodayAttendance({this.checkIn, this.checkOut});

  factory TodayAttendance.fromJson(Map<String, dynamic> json) {
    return TodayAttendance(
      checkIn: json['check_in_time'] != null ? DateTime.tryParse(json['check_in_time']) : null,
      checkOut: json['check_out_time'] != null ? DateTime.tryParse(json['check_out_time']) : null,
    );
  }

  bool get isWorking => checkIn != null && checkOut == null;
  bool get isDone => checkOut != null;
}

class MonthAttendance {
  final int workingDays;
  final Duration hoursPerDay;
  final Duration shiftStart;
  final Duration lateGrace;
  final Duration workedBeforeToday;
  final Map<AttendanceStatus, int> counts;

  const MonthAttendance({
    required this.workingDays,
    this.hoursPerDay = const Duration(hours: 8),
    this.shiftStart = const Duration(hours: 10),
    this.lateGrace = Duration.zero,
    this.workedBeforeToday = Duration.zero,
    this.counts = const {},
  });

  factory MonthAttendance.fromJson(Map<String, dynamic> json) {
    return MonthAttendance(
      workingDays: json['working_days'] ?? 0,
      counts: {
        AttendanceStatus.present: json['counts']?['present'] ?? 0,
        AttendanceStatus.late: json['counts']?['late'] ?? 0,
        AttendanceStatus.halfDay: json['counts']?['half_day'] ?? 0,
        AttendanceStatus.leave: json['counts']?['leave'] ?? 0,
        AttendanceStatus.absent: json['counts']?['absent'] ?? 0,
        AttendanceStatus.wfh: json['counts']?['wfh'] ?? 0,
      },
    );
  }
}

class PayslipEstimate {
  final double monthlySalary;
  final int paidDays;
  final int workingDays;
  final double overtimePay;
  final Duration overtime;
  final double deductions;
  final int lopDays;

  const PayslipEstimate({
    required this.monthlySalary,
    required this.paidDays,
    required this.workingDays,
    this.overtimePay = 0,
    this.overtime = Duration.zero,
    this.deductions = 0,
    this.lopDays = 0,
  });

  factory PayslipEstimate.fromJson(Map<String, dynamic> json) {
    return PayslipEstimate(
      monthlySalary: double.tryParse(json['monthly_salary']?.toString() ?? '0') ?? 0.0,
      paidDays: json['paid_days'] ?? 0,
      workingDays: json['working_days'] ?? 0,
      deductions: double.tryParse(json['deductions']?.toString() ?? '0') ?? 0.0,
      lopDays: json['lop_days'] ?? 0,
    );
  }
}

class Notice {
  final String title;
  final String body;
  final String author;
  final DateTime postedOn;
  final bool pinned;

  const Notice({
    required this.title, required this.body, required this.author,
    required this.postedOn, this.pinned = false,
  });

  factory Notice.fromJson(Map<String, dynamic> json) {
    return Notice(
      title: json['title'] ?? '',
      body: json['body'] ?? '',
      author: json['author'] ?? 'Admin',
      postedOn: DateTime.tryParse(json['created_at'] ?? '') ?? DateTime.now(),
      pinned: (json['pinned'] == 1 || json['pinned'] == true),
    );
  }
}

class TaskItem {
  final String title;
  final DateTime? dueOn;

  const TaskItem({required this.title, this.dueOn});

  factory TaskItem.fromJson(Map<String, dynamic> json) {
    return TaskItem(
      title: json['title'] ?? '',
      dueOn: json['due_date'] != null ? DateTime.tryParse(json['due_date']) : null,
    );
  }
}

class Holiday {
  final String name;
  final DateTime date;

  const Holiday({required this.name, required this.date});

  factory Holiday.fromJson(Map<String, dynamic> json) {
    return Holiday(
      name: json['name'] ?? '',
      date: DateTime.tryParse(json['holiday_date'] ?? '') ?? DateTime.now(),
    );
  }
}

class AttendanceRecord {
  final DateTime date;
  final DateTime? checkIn;
  final DateTime? checkOut;
  final AttendanceStatus status;

  const AttendanceRecord({
    required this.date, required this.status, this.checkIn, this.checkOut,
  });

  factory AttendanceRecord.fromJson(Map<String, dynamic> json) {
    return AttendanceRecord(
      date: DateTime.tryParse(json['attendance_date'] ?? '') ?? DateTime.now(),
      status: AttendanceStatus.fromString(json['status']),
      checkIn: json['check_in_time'] != null ? DateTime.tryParse(json['check_in_time']) : null,
      checkOut: json['check_out_time'] != null ? DateTime.tryParse(json['check_out_time']) : null,
    );
  }
}

// Celebration remains as you defined it (no direct PHP mapping shown in the provided controller payload).
enum CelebrationKind { birthday, workAnniversary }
class Celebration {
  final String name;
  final CelebrationKind kind;
  final DateTime date;
  final int? years;
  final String? avatarUrl;
  const Celebration({required this.name, required this.kind, required this.date, this.years, this.avatarUrl});
}