<?php

declare(strict_types=1);

namespace App\Controllers;

use App\Core\Auth;
use App\Core\Database;
use App\Core\Request;
use App\Core\Response;
use App\Models\Attendance;
use App\Services\PayrollService;
use App\Support\Guard;
use App\Support\Tenant;

final class DashboardController
{
    /**
     * GET /dashboard/live-board — real-time work status of every active employee.
     * Returns one row per employee: Working / Rest Mode / Overtime / Logged Out
     * plus live login, working, rest and overtime durations. Polled by the admin.
     */
    public function liveBoard(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $today = date('Y-m-d');

        $employees = Database::fetchAll(
            'SELECT u.id, u.full_name, u.employee_code, u.profile_photo, d.name AS department_name
             FROM users u LEFT JOIN departments d ON d.id = u.department_id
             WHERE u.role_id <> 1 AND u.status = "active" AND ' . Tenant::col('u') . '
             ORDER BY u.full_name'
        );

        $rows = [];
        $tally = ['working' => 0, 'rest' => 0, 'overtime' => 0, 'logged_out' => 0];
        foreach ($employees as $e) {
            $snap = \App\Controllers\AttendanceController::snapshot((int)$e['id'], $today);
            // Never logged in today => logged_out (no session at all).
            $status = $snap['login_time'] ? $snap['status'] : 'logged_out';
            $tally[$status] = ($tally[$status] ?? 0) + 1;
            $rows[] = [
                'user_id'          => (int)$e['id'],
                'full_name'        => $e['full_name'],
                'employee_code'    => $e['employee_code'],
                'profile_photo'    => $e['profile_photo'],
                'department_name'  => $e['department_name'],
                'status'           => $status,
                'login_time'       => $snap['login_time'],
                'gross_minutes'    => $snap['gross_minutes'],
                'active_minutes'   => $snap['active_minutes'],
                'rest_minutes'     => $snap['rest_minutes'],
                'overtime_minutes' => $snap['overtime_minutes'],
                // Today's declared task checklist, so an admin can see what each
                // person planned at check-in and how much of it is ticked off.
                'plan'             => \App\Models\DailyPlanItem::payload((int)$e['id'], $today),
            ];
        }

        Response::success(['date' => $today, 'tally' => $tally, 'employees' => $rows]);
    }

    /** GET /dashboard/admin — widgets + chart datasets + recent activity. */
    public function admin(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        Attendance::ensureLateColumns();
        $date = $request->query['date'] ?? date('Y-m-d');
        $year = (int)($request->query['year'] ?? date('Y'));

        $counters = Attendance::dashboardCounters($date);
        // Everything below is this company's data only.
        $c   = Tenant::col();                 // company-level tables
        $own = Tenant::owns('user_id');       // per-user tables

        // ---- extra widget metrics ----
        $counters['total_departments'] = (int)Database::scalar("SELECT COUNT(*) FROM departments WHERE status = 'active' AND {$c}");
        $counters['wfh_today']         = (int)Database::scalar("SELECT COUNT(*) FROM attendance WHERE attendance_date = ? AND status = 'wfh' AND {$own}", [$date]);
        $counters['half_day_today']    = (int)Database::scalar("SELECT COUNT(*) FROM attendance WHERE attendance_date = ? AND status = 'half_day' AND {$own}", [$date]);
        $counters['month_check_ins']   = (int)Database::scalar(
            "SELECT COUNT(*) FROM attendance WHERE YEAR(attendance_date)=? AND MONTH(attendance_date)=? AND check_in_time IS NOT NULL AND {$own}",
            [$year, (int)date('m')]
        );
        $avgMin = Database::scalar("SELECT AVG(working_minutes) FROM attendance WHERE attendance_date = ? AND working_minutes IS NOT NULL AND {$own}", [$date]);
        $counters['avg_work_hours_today'] = $avgMin ? round(((float)$avgMin) / 60, 1) : 0;

        // ---- today's status breakdown (for pie) ----
        $statusRows = Database::fetchAll(
            "SELECT status, COUNT(*) AS cnt FROM attendance WHERE attendance_date = ? AND {$own} GROUP BY status",
            [$date]
        );
        $status = ['present' => 0, 'late' => 0, 'half_day' => 0, 'leave' => 0, 'wfh' => 0, 'absent' => 0];
        foreach ($statusRows as $r) {
            $status[$r['status']] = (int)$r['cnt'];
        }
        // employees with no record today are implicit absentees — but not on a week-off (Sunday/holiday).
        if (PayrollService::isWeekOff($date)) {
            $status['absent'] = 0;
        } else {
            $marked = array_sum($status);
            $status['absent'] = max($status['absent'], $counters['total_employees'] - ($marked - $status['absent']));
        }

        $month = (int)date('m');

        // ---- HR module metrics (recruitment, onboarding, performance, assets, letters) ----
        $stageRows = Database::fetchAll("SELECT stage, COUNT(*) AS n FROM candidates WHERE {$c} GROUP BY stage");
        $pipeline = ['applied' => 0, 'screening' => 0, 'interview' => 0, 'offered' => 0, 'hired' => 0, 'rejected' => 0];
        foreach ($stageRows as $r) { $pipeline[$r['stage']] = (int)$r['n']; }

        $hr = [
            'open_jobs'            => (int)Database::scalar("SELECT COUNT(*) FROM job_openings WHERE status = 'open' AND {$c}"),
            'total_candidates'     => (int)Database::scalar("SELECT COUNT(*) FROM candidates WHERE {$c}"),
            'candidates_interview' => $pipeline['interview'],
            'candidates_offered'   => $pipeline['offered'],
            'candidates_hired'     => $pipeline['hired'],
            'pipeline'             => $pipeline,
            'new_joiners_month'    => (int)Database::scalar(
                "SELECT COUNT(*) FROM users WHERE YEAR(joining_date) = ? AND MONTH(joining_date) = ? AND {$c}", [$year, $month]),
            'onboarding_in_progress' => (int)Database::scalar(
                "SELECT COUNT(*) FROM (SELECT user_id FROM onboarding_tasks WHERE {$own} GROUP BY user_id HAVING SUM(done = 0) > 0) t"),
            'appraisals_pending'   => (int)Database::scalar("SELECT COUNT(*) FROM appraisals WHERE status <> 'finalized' AND {$own}"),
            'appraisals_selfdue'   => (int)Database::scalar("SELECT COUNT(*) FROM appraisals WHERE status = 'self_review' AND {$own}"),
            'assets_total'         => (int)Database::scalar("SELECT COUNT(*) FROM assets WHERE {$c}"),
            'assets_assigned'      => (int)Database::scalar("SELECT COUNT(*) FROM assets WHERE status = 'assigned' AND {$c}"),
            'assets_available'     => (int)Database::scalar("SELECT COUNT(*) FROM assets WHERE status = 'available' AND {$c}"),
            'letters_month'        => (int)Database::scalar(
                "SELECT COUNT(*) FROM hr_letters WHERE YEAR(created_at) = ? AND MONTH(created_at) = ? AND {$own}", [$year, $month]),
            'recent_candidates'    => Database::fetchAll(
                "SELECT c.name, c.stage, c.created_at, j.title AS job_title
                 FROM candidates c LEFT JOIN job_openings j ON j.id = c.job_opening_id
                 WHERE " . Tenant::col('c') . "
                 ORDER BY c.created_at DESC LIMIT 5"),
            'onboarding_list'      => Database::fetchAll(
                "SELECT u.id AS user_id, u.full_name, u.employee_code,
                        COUNT(o.id) AS total, SUM(o.done = 1) AS done
                 FROM onboarding_tasks o JOIN users u ON u.id = o.user_id
                 WHERE " . Tenant::col('u') . "
                 GROUP BY u.id, u.full_name, u.employee_code
                 HAVING SUM(o.done = 0) > 0
                 ORDER BY MAX(o.created_at) DESC LIMIT 5"),
        ];

        // ---- System & finance metrics (Super Admin dashboard) ----
        $system = [
            'active_clients'    => (int)Database::scalar("SELECT COUNT(*) FROM clients WHERE status = 'active' AND {$c}"),
            'total_clients'     => (int)Database::scalar("SELECT COUNT(*) FROM clients WHERE {$c}"),
            'purchases_month'   => (float)Database::scalar(
                "SELECT COALESCE(SUM(total_amount),0) FROM purchases WHERE YEAR(purchase_date) = ? AND MONTH(purchase_date) = ? AND {$c}", [$year, $month]),
            'purchases_count'   => (int)Database::scalar(
                "SELECT COUNT(*) FROM purchases WHERE YEAR(purchase_date) = ? AND MONTH(purchase_date) = ? AND {$c}", [$year, $month]),
            // Admin/HR loads this same endpoint, so the total salary bill is
            // withheld from them — payroll figures are Super Admin only.
            'payroll_month'     => Guard::isSuperAdmin()
                // Same population as the Payroll page, so the KPI and the list agree.
                ? (float)Database::scalar("SELECT COALESCE(SUM(monthly_salary),0) FROM users WHERE role_id <> 1 AND status = 'active' AND {$c}")
                : null,
            'security_today'    => (int)Database::scalar("SELECT COUNT(*) FROM activity_logs WHERE DATE(created_at) = ? AND {$own}", [$date]),
            'activity_week'     => (int)Database::scalar("SELECT COUNT(*) FROM activity_logs WHERE created_at >= DATE_SUB(NOW(), INTERVAL 7 DAY) AND {$own}"),
            'users_by_role'     => Database::fetchAll(
                'SELECT r.name AS role, COUNT(u.id) AS n
                 FROM roles r LEFT JOIN users u ON u.role_id = r.id AND u.status = "active" AND ' . Tenant::col('u') . '
                 WHERE r.id <> 4
                 GROUP BY r.id, r.name ORDER BY r.id'),
            'settings' => [
                'geofence_enabled'      => (int)\App\Support\Settings::get('geofence_enabled', '0'),
            ],
            // Unified approval queue snapshot (mirrors the /approvals centre).
            'approvals' => [
                'change_requests' => (int)Database::scalar("SELECT COUNT(*) FROM change_requests WHERE status = 'pending' AND {$c}"),
                'leaves'          => (int)Database::scalar("SELECT COUNT(*) FROM leaves WHERE status = 'pending' AND {$own}"),
                'permissions'     => (int)Database::scalar("SELECT COUNT(*) FROM attendance_permissions WHERE status = 'pending' AND {$own}"),
                'expenses'        => (int)Database::scalar("SELECT COUNT(*) FROM expense_claims WHERE status = 'pending' AND {$own}"),
                'late_checkins'   => count(Attendance::lateRowsFor((int)\App\Core\Auth::id(), 'pending')),
            ],
            'recent_activity'   => Database::fetchAll(
                "SELECT a.action, a.entity, a.description, a.created_at, a.ip_address, u.full_name
                 FROM activity_logs a JOIN users u ON u.id = a.user_id
                 WHERE " . Tenant::col('u') . "
                 ORDER BY a.created_at DESC LIMIT 5"),
        ];

        Response::success([
            'counters'             => $counters,
            'status_breakdown'     => $status,
            'hr'                   => $hr,
            'system'               => $system,
            'daily_trend'          => Attendance::dailyTrend(7),
            'monthly_trend'        => Attendance::monthlyTrend($year),
            'department_breakdown' => Attendance::departmentBreakdown($date),
            'pending_leaves_count' => (int)Database::scalar("SELECT COUNT(*) FROM leaves WHERE status = 'pending' AND {$own}"),

            // ---- recent activity / lists ----
            'recent_check_ins' => Database::fetchAll(
                'SELECT u.full_name, u.employee_code, a.check_in_time, a.status, a.is_late, a.check_in_selfie
                 FROM attendance a JOIN users u ON u.id = a.user_id
                 WHERE a.check_in_time IS NOT NULL AND ' . Tenant::col('u') . '
                 ORDER BY a.check_in_time DESC LIMIT 8'
            ),
            'pending_leaves' => Database::fetchAll(
                'SELECT l.id, l.user_id, u.role_id, u.full_name, u.employee_code, l.from_date, l.to_date, l.total_days,
                        l.reason, lt.name AS leave_type_name
                 FROM leaves l JOIN users u ON u.id = l.user_id
                 LEFT JOIN leave_types lt ON lt.id = l.leave_type_id
                 WHERE l.status = "pending" AND ' . Tenant::col('u') . ' ORDER BY l.created_at DESC LIMIT 6'
            ),
            'late_today' => Database::fetchAll(
                'SELECT u.full_name, u.employee_code, a.check_in_time
                 FROM attendance a JOIN users u ON u.id = a.user_id
                 WHERE a.attendance_date = ? AND a.is_late = 1 AND ' . Tenant::col('u') . '
                 ORDER BY a.check_in_time DESC LIMIT 8',
                [$date]
            ),

            // ---- upcoming meetings (next 7 days, not cancelled) ----
            'upcoming_meetings' => Database::fetchAll(
                "SELECT m.id, m.title, m.meeting_date, m.duration_minutes, m.location, m.meeting_link, m.status,
                        u.full_name AS organizer
                 FROM meetings m LEFT JOIN users u ON u.id = m.created_by
                 WHERE m.meeting_date >= NOW() AND m.status IN ('scheduled','ongoing') AND " . Tenant::col('m') . "
                 ORDER BY m.meeting_date ASC LIMIT 5"
            ),

            // ---- birthdays this month (upcoming, active employees) ----
            'birthdays' => Database::fetchAll(
                "SELECT full_name, employee_code, profile_photo, date_of_birth,
                        DAY(date_of_birth) AS dob_day,
                        (DAYOFYEAR(date_of_birth) = DAYOFYEAR(CURDATE())) AS is_today
                 FROM users
                 WHERE status = 'active' AND date_of_birth IS NOT NULL AND {$c}
                   AND MONTH(date_of_birth) = MONTH(CURDATE())
                   AND DAY(date_of_birth) >= DAY(CURDATE())
                 ORDER BY DAY(date_of_birth) ASC LIMIT 5"
            ),

            // ---- recent hires (last 30 days) ----
            'recent_hires' => Database::fetchAll(
                "SELECT u.full_name, u.employee_code, u.profile_photo, u.joining_date,
                        g.name AS designation, d.name AS department
                 FROM users u
                 LEFT JOIN designations g ON g.id = u.designation_id
                 LEFT JOIN departments d ON d.id = u.department_id
                 WHERE u.status = 'active' AND u.joining_date >= DATE_SUB(CURDATE(), INTERVAL 30 DAY) AND " . Tenant::col('u') . "
                 ORDER BY u.joining_date DESC LIMIT 5"
            ),
        ]);
    }

    /** GET /dashboard/employee — own summary for the employee dashboard. */
    public function employee(Request $request): void
    {
        $userId = Auth::id();
        $today  = date('Y-m-d');
        $year   = (int)date('Y');
        $month  = (int)date('m');

        $todayRec = Attendance::forUserOnDate($userId, $today);
        $monthly  = Attendance::monthlyStats($userId, $year, $month);

        // This month's attendance-driven payslip preview.
        $userRow = Database::fetch(
            'SELECT id, employee_code, full_name, monthly_salary FROM users WHERE id = ?', [$userId]) ?: [];
        $payroll = PayrollService::forEmployee($userRow, $year, $month);

        Response::success([
            'today'             => [
                'date'         => $today,
                'attendance'   => $todayRec,
                'can_checkin'  => $todayRec === null && \App\Models\Holiday::onDate($today) === null,
                'can_checkout' => $todayRec !== null && empty($todayRec['check_out_time']),
                'checked_out_today' => $todayRec !== null && !empty($todayRec['check_out_time']),
            ],
            'monthly'           => $monthly,
            'payroll'           => $payroll,
            'pending_leaves'    => (int)Database::scalar(
                'SELECT COUNT(*) FROM leaves WHERE user_id = ? AND status = "pending"', [$userId]),
            'open_tasks_count'  => (int)Database::scalar(
                "SELECT COUNT(*) FROM tasks WHERE assigned_to = ? AND status <> 'done'", [$userId]),
            'open_tickets_count' => (int)Database::scalar(
                "SELECT COUNT(*) FROM tickets WHERE user_id = ? AND status IN ('open','in_progress')", [$userId]),
            'my_tasks'          => Database::fetchAll(
                "SELECT id, title, priority, status, due_date FROM tasks
                 WHERE assigned_to = ? AND status <> 'done'
                 ORDER BY FIELD(priority,'high','medium','low'), due_date IS NULL, due_date LIMIT 5", [$userId]),
            'latest_announcement' => Database::fetch(
                "SELECT a.id, a.title, a.body, a.pinned, a.created_at, u.full_name AS author
                 FROM announcements a LEFT JOIN users u ON u.id = a.created_by
                 WHERE " . Tenant::col('a') . "
                 ORDER BY a.pinned DESC, a.created_at DESC LIMIT 1"),
            // Today's declared holiday (everyone is off) + the next 4 holidays.
            // Yearly holidays that already passed this year roll over to next year.
            'today_holiday' => ($th = \App\Models\Holiday::onDate($today)) ? ['name' => $th['name']] : null,
            'upcoming_holidays' => array_slice(array_map(
                fn($h) => ['name' => $h['name'], 'holiday_date' => $h['occurs_on'], 'recurring' => (int)$h['recurring']],
                array_values(array_filter(
                    array_merge(\App\Models\Holiday::forYear($year), \App\Models\Holiday::forYear($year + 1)),
                    fn($h) => $h['occurs_on'] >= $today
                ))
            ), 0, 4),
            'recent_attendance' => Database::fetchAll(
                'SELECT attendance_date, check_in_time, check_out_time, working_minutes, status, is_late
                 FROM attendance WHERE user_id = ? ORDER BY attendance_date DESC LIMIT 7', [$userId]),
        ]);
    }
}
