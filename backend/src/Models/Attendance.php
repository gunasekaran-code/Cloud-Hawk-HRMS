<?php

declare(strict_types=1);

namespace App\Models;

use App\Core\Database;
use App\Services\PayrollService;
use App\Support\Settings;
use App\Support\Tenant;

final class Attendance extends BaseModel
{
    protected static string $table = 'attendance';
    protected static array $fillable = [
        'user_id', 'attendance_date', 'check_in_time', 'check_out_time',
        'check_in_lat', 'check_in_lng', 'check_out_lat', 'check_out_lng',
        'check_in_selfie', 'check_out_selfie', 'ip_address', 'client_ip', 'proxy_flag', 'device_info',
        'working_minutes', 'rest_seconds', 'is_late', 'status', 'branch', 'remarks',
        'late_reason', 'late_note', 'late_status', 'late_reviewed_by', 'late_reviewed_at', 'late_review_note',
    ];
    protected static ?string $ownerColumn = 'user_id';

    /** Reasons an employee picks when checking in late (key → label). */
    public const LATE_REASONS = [
        'key_late'         => 'Key Late',
        'prior_permission' => 'Prior Permission',
        'others'           => 'Others',
    ];

    /** Human text for a late reason, e.g. "Others: Bus breakdown". */
    public static function lateReasonText(?string $reason, ?string $note): ?string
    {
        if (!$reason) return null;
        $label = self::LATE_REASONS[$reason] ?? $reason;
        return $note ? "{$label}: {$note}" : $label;
    }

    /**
     * Make sure the late check-in columns exist (database/phase30.php adds
     * them; this keeps a server where the migration was not run working):
     *  - attendance.late_reason / late_note: why the employee was late
     *  - attendance.late_status (pending|approved|rejected) + reviewer fields:
     *    set only for employees whose late check-ins need admin approval
     *  - users.late_approval: 1 = this employee's late check-ins need approval
     *  - users.late_approver: 1 = this person approves late check-ins
     */
    public static function ensureLateColumns(): void
    {
        static $done = false;
        if ($done) return;
        $done = true;
        $cols = array_column(Database::fetchAll("SHOW COLUMNS FROM attendance LIKE 'late_%'"), 'Field');
        $add = [
            'late_reason'      => 'VARCHAR(30) NULL AFTER is_late',
            'late_note'        => 'VARCHAR(255) NULL AFTER late_reason',
            'late_status'      => 'VARCHAR(10) NULL AFTER late_note',
            'late_reviewed_by' => 'INT UNSIGNED NULL AFTER late_status',
            'late_reviewed_at' => 'DATETIME NULL AFTER late_reviewed_by',
            'late_review_note' => 'VARCHAR(255) NULL AFTER late_reviewed_at',
        ];
        foreach ($add as $col => $def) {
            if (!in_array($col, $cols, true)) {
                Database::run("ALTER TABLE attendance ADD COLUMN {$col} {$def}");
            }
        }
        if (!Database::fetch("SHOW COLUMNS FROM users LIKE 'late_approval'")) {
            Database::run('ALTER TABLE users ADD COLUMN late_approval TINYINT(1) NOT NULL DEFAULT 0');
        }
        if (!Database::fetch("SHOW COLUMNS FROM users LIKE 'late_approver'")) {
            Database::run('ALTER TABLE users ADD COLUMN late_approver TINYINT(1) NOT NULL DEFAULT 0');
        }
    }

    /** The people the Company Admin gave late check-in approval permission to (this company). */
    public static function chosenLateApprovers(): array
    {
        static $byCompany = [];
        $cid = Tenant::id();
        if ($cid === null) return [];
        if (isset($byCompany[$cid])) return $byCompany[$cid];
        self::ensureLateColumns();
        return $byCompany[$cid] = array_map('intval', array_column(Database::fetchAll(
            'SELECT id FROM users WHERE late_approver = 1 AND status = "active" AND company_id = ?', [$cid]), 'id'));
    }

    /**
     * Late approval is on as soon as an approver is chosen: then EVERY late
     * check-in, whoever it is, goes to the approver(s) for a decision.
     */
    public static function needsLateApproval(int $userId): bool
    {
        return self::chosenLateApprovers() !== [];
    }

    /**
     * Who decides one employee's late check-in: the chosen approvers, never
     * the employee themselves. An approver's own late check-in, with no other
     * approver left, goes to the Super Admin so it is never stuck.
     */
    public static function lateApproversFor(int $requesterId): array
    {
        $ids = array_values(array_diff(self::chosenLateApprovers(), [$requesterId]));
        if (!$ids) {
            $ids = array_values(array_diff(array_map('intval', array_column(Database::fetchAll(
                'SELECT id FROM users WHERE role_id = 1 AND status = "active" AND ' . Tenant::col()), 'id')), [$requesterId]));
        }
        return $ids;
    }

    /** Is this user a late check-in approver (sees the Approvals page for it)? */
    public static function canApproveLate(int $userId): bool
    {
        return in_array($userId, self::chosenLateApprovers(), true);
    }

    /**
     * Late check-in approval rows this user may see (they are that row's
     * approver), newest first. $status '' = all.
     */
    public static function lateRowsFor(int $userId, string $status = ''): array
    {
        self::ensureLateColumns();
        $params = [];
        $where = $status === '' ? '' : ' AND a.late_status = ?';
        if ($status !== '') $params[] = $status;
        $rows = Database::fetchAll(
            "SELECT a.id, a.user_id, a.attendance_date, a.check_in_time, a.late_reason, a.late_note,
                    a.late_status, a.late_review_note, u.full_name, u.employee_code, ru.full_name AS reviewer
             FROM attendance a
             JOIN users u ON u.id = a.user_id
             LEFT JOIN users ru ON ru.id = a.late_reviewed_by
             WHERE a.late_status IS NOT NULL AND " . Tenant::col('u') . "{$where}
             ORDER BY a.check_in_time DESC",
            $params
        );
        $cache = [];
        return array_values(array_filter($rows, function ($r) use ($userId, &$cache) {
            $req = (int)$r['user_id'];
            $cache[$req] ??= self::lateApproversFor($req);
            return in_array($userId, $cache[$req], true);
        }));
    }

    public static function forUserOnDate(int $userId, string $date): ?array
    {
        return Database::fetch(
            'SELECT * FROM attendance WHERE user_id = ? AND attendance_date = ?',
            [$userId, $date]
        );
    }

    /**
     * Attendance history (paginated), newest first, with the employee's name.
     * $userId = null lists every employee (admin view). Filters: from, to, status.
     * Each row also carries live flags (see decorateHistoryRow).
     */
    public static function history(?int $userId, ?string $from, ?string $to, int $page, int $perPage, ?string $status = null): array
    {
        $where = [Tenant::owns('a.user_id')];
        $params = [];
        if ($userId !== null) { $where[] = 'a.user_id = ?'; $params[] = $userId; }
        if ($from)   { $where[] = 'a.attendance_date >= ?'; $params[] = $from; }
        if ($to)     { $where[] = 'a.attendance_date <= ?'; $params[] = $to; }
        if ($status) { $where[] = 'a.status = ?'; $params[] = $status; }
        $whereSql = implode(' AND ', $where);

        $total = (int)Database::scalar("SELECT COUNT(*) FROM attendance a WHERE {$whereSql}", $params);
        $offset = ($page - 1) * $perPage;
        $rows = Database::fetchAll(
            "SELECT a.*, u.full_name, u.employee_code, u.profile_photo, d.name AS department_name
             FROM attendance a
             JOIN users u ON u.id = a.user_id
             LEFT JOIN departments d ON d.id = u.department_id
             WHERE {$whereSql}
             ORDER BY a.attendance_date DESC, u.full_name ASC LIMIT {$perPage} OFFSET {$offset}",
            $params
        );
        $rows = self::attachSessions($rows);
        return [
            'data' => array_map([self::class, 'decorateHistoryRow'], $rows),
            'meta' => ['page' => $page, 'per_page' => $perPage, 'total' => $total,
                       'total_pages' => (int)ceil($total / $perPage)],
        ];
    }

    /**
     * Fill in what the raw row cannot say on its own:
     *  - in_progress: today and still checked in → working_minutes is the LIVE
     *    total (closed sessions + the open one, minus rest), so it keeps growing.
     *  - missed_checkout: a past day that was never checked out; its hours are
     *    unknown rather than zero.
     */
    private static function decorateHistoryRow(array $row): array
    {
        $open = empty($row['check_out_time']);
        $isToday = $row['attendance_date'] === date('Y-m-d');
        $row['in_progress'] = $open && $isToday && $row['check_in_time'] !== null;
        $row['missed_checkout'] = $open && !$isToday && $row['check_in_time'] !== null;

        if ($row['in_progress']) {
            $uid = (int)$row['user_id'];
            $minutes = AttendanceSession::totalMinutes($uid, $row['attendance_date']);
            $session = AttendanceSession::openSession($uid, $row['attendance_date']);
            if ($session) {
                $secs = max(0, time() - strtotime((string)$session['check_in_time'])
                    - AttendanceSession::effectiveRestSeconds($session));
                $minutes += intdiv($secs, 60);
            }
            $row['working_minutes'] = $minutes;
        }
        return $row;
    }

    /**
     * Add each row's sessions for that day — check-in/out, the employee's
     * Work Summary (written at check-out) and overtime — plus day totals
     * `work_summary` (all notes) and `overtime_minutes`. One query per page.
     */
    public static function attachSessions(array $rows): array
    {
        $pairs = array_filter($rows, fn($r) => !empty($r['user_id']) && !empty($r['attendance_date']));
        if (!$pairs) {
            return $rows;
        }
        $userIds = array_values(array_unique(array_map(fn($r) => (int)$r['user_id'], $pairs)));
        $dates   = array_values(array_unique(array_map(fn($r) => $r['attendance_date'], $pairs)));
        $sessions = Database::fetchAll(
            'SELECT user_id, attendance_date, check_in_time, check_out_time, working_minutes, work_note
             FROM attendance_sessions
             WHERE user_id IN (' . implode(',', array_fill(0, count($userIds), '?')) . ')
               AND attendance_date IN (' . implode(',', array_fill(0, count($dates), '?')) . ')
             ORDER BY check_in_time',
            [...$userIds, ...$dates]
        );
        $by = [];
        foreach ($sessions as $s) {
            $s['overtime_minutes'] = intdiv(\App\Services\AttendanceService::overtimeSeconds(
                $s['attendance_date'], (string)$s['check_in_time'], $s['check_out_time']), 60);
            $by[$s['user_id'] . '|' . $s['attendance_date']][] = $s;
        }
        foreach ($rows as &$r) {
            $list = $by[($r['user_id'] ?? '') . '|' . ($r['attendance_date'] ?? '')] ?? [];
            $r['sessions'] = $list;
            $r['overtime_minutes'] = array_sum(array_column($list, 'overtime_minutes'));
            $notes = array_values(array_filter(array_map(fn($s) => trim((string)$s['work_note']), $list)));
            $r['work_summary'] = $notes ? implode("\n", $notes) : null;
            // Why the employee was late (picked at check-in), e.g. "Others: Bus delay".
            $r['late_reason_text'] = self::lateReasonText($r['late_reason'] ?? null, $r['late_note'] ?? null);
        }
        unset($r);
        return $rows;
    }

    /** Today's attendance for all employees (admin daily report). */
    public static function dailyReport(string $date): array
    {
        self::ensureLateColumns();
        $rows = Database::fetchAll(
            'SELECT u.id AS user_id, u.employee_code, u.full_name,
                    d.name AS department_name,
                    a.check_in_time, a.check_out_time, a.working_minutes,
                    a.is_late, a.late_reason, a.late_note, a.late_status, a.status, a.check_in_lat, a.check_in_lng, a.check_in_selfie
             FROM users u
             LEFT JOIN attendance a ON a.user_id = u.id AND a.attendance_date = ?
             LEFT JOIN departments d ON d.id = u.department_id
             WHERE u.role_id <> 1 AND u.status = "active" AND ' . Tenant::col('u') . '
             ORDER BY u.full_name',
            [$date]
        );
        foreach ($rows as &$r) {
            $r['attendance_date'] = $date;
        }
        unset($r);
        return self::attachSessions($rows);
    }

    /** Monthly attendance % for one user. */
    public static function monthlyStats(int $userId, int $year, int $month): array
    {
        $rows = Database::fetchAll(
            'SELECT status, COUNT(*) AS cnt, COALESCE(SUM(working_minutes),0) AS minutes
             FROM attendance
             WHERE user_id = ? AND YEAR(attendance_date) = ? AND MONTH(attendance_date) = ?
             GROUP BY status',
            [$userId, $year, $month]
        );
        $counts = ['present' => 0, 'late' => 0, 'half_day' => 0, 'absent' => 0, 'leave' => 0, 'wfh' => 0];
        $minutes = 0;
        foreach ($rows as $r) {
            $counts[$r['status']] = (int)$r['cnt'];
            $minutes += (int)$r['minutes'];
        }
        // Working days exclude Sundays (company week-off) and holidays.
        $workingDays = PayrollService::workingDays($year, $month);
        $presentEquiv = $counts['present'] + $counts['late'] + $counts['wfh'] + ($counts['half_day'] * 0.5);
        $percentage = $workingDays > 0 ? round(($presentEquiv / $workingDays) * 100, 2) : 0;

        // Required (expected) hours for the month = working days × full-day hours.
        $fullDayMinutes  = (int)Settings::get('full_day_minutes', '480'); // 8h/day default
        $requiredMinutes = $workingDays * $fullDayMinutes;
        $requiredHours   = round($requiredMinutes / 60, 2);
        $workedHours     = round($minutes / 60, 2);
        $hoursPercent    = $requiredMinutes > 0 ? round(($minutes / $requiredMinutes) * 100, 2) : 0;
        $remainingHours  = round(max(0, $requiredMinutes - $minutes) / 60, 2);

        return [
            'counts'              => $counts,
            'total_work_minutes'  => $minutes,
            'total_work_hours'    => $workedHours,
            'attendance_percent'  => $percentage,
            'days_in_month'       => $workingDays,
            // Required vs worked hours (monthly target).
            'full_day_hours'      => round($fullDayMinutes / 60, 2),
            'required_hours'      => $requiredHours,
            'worked_hours'        => $workedHours,
            'remaining_hours'     => $remainingHours,
            'hours_percent'       => $hoursPercent,
        ];
    }

    /** Admin dashboard counters for a given date. */
    public static function dashboardCounters(string $date): array
    {
        // Headcount and the day's counts must cover the SAME population, or the
        // percentage goes past 100%. Everyone except the Super Admin system
        // account counts — Admin/HR clock in like anyone else. The attendance
        // counts previously had no role filter while the headcount was
        // employees-only, so one HR check-in produced 5/4 = 125%.
        $staffFilter = 'u.role_id <> 1 AND u.status = "active" AND ' . Tenant::col('u');

        $totalEmployees = (int)Database::scalar(
            "SELECT COUNT(*) FROM users u WHERE {$staffFilter}"
        );
        $present = (int)Database::scalar(
            "SELECT COUNT(*) FROM attendance a JOIN users u ON u.id = a.user_id
             WHERE a.attendance_date = ? AND a.status IN (\"present\",\"late\",\"wfh\",\"half_day\") AND {$staffFilter}",
            [$date]
        );
        $late = (int)Database::scalar(
            "SELECT COUNT(*) FROM attendance a JOIN users u ON u.id = a.user_id
             WHERE a.attendance_date = ? AND a.is_late = 1 AND {$staffFilter}",
            [$date]
        );
        $onLeave = (int)Database::scalar(
            "SELECT COUNT(*) FROM attendance a JOIN users u ON u.id = a.user_id
             WHERE a.attendance_date = ? AND a.status = \"leave\" AND {$staffFilter}",
            [$date]
        );
        $checkIns = (int)Database::scalar(
            "SELECT COUNT(*) FROM attendance a JOIN users u ON u.id = a.user_id
             WHERE a.attendance_date = ? AND a.check_in_time IS NOT NULL AND {$staffFilter}",
            [$date]
        );
        // On a company week-off (Sunday/holiday) nobody is "absent".
        $weekOff = PayrollService::isWeekOff($date);
        $absent = $weekOff ? 0 : max(0, $totalEmployees - $present - $onLeave);
        $percent = $totalEmployees > 0 ? round(($present / $totalEmployees) * 100, 2) : 0;

        return [
            'total_employees'    => $totalEmployees,
            'present_today'      => $present,
            'absent_today'       => $absent,
            'late_today'         => $late,
            'on_leave_today'     => $onLeave,
            'total_check_ins'    => $checkIns,
            'attendance_percent' => $percent,
        ];
    }

    /** Last N days present-count trend (daily attendance chart). */
    public static function dailyTrend(int $days = 7): array
    {
        return Database::fetchAll(
            'SELECT attendance_date AS date,
                    SUM(status IN ("present","late","wfh","half_day")) AS present,
                    SUM(is_late = 1) AS late
             FROM attendance
             WHERE attendance_date >= DATE_SUB(CURDATE(), INTERVAL ? DAY) AND ' . Tenant::owns('user_id') . '
             GROUP BY attendance_date ORDER BY attendance_date',
            [$days]
        );
    }

    /** Per-department present counts for a date (department chart). */
    public static function departmentBreakdown(string $date): array
    {
        return Database::fetchAll(
            'SELECT d.name AS department,
                    COUNT(DISTINCT u.id) AS total,
                    COUNT(DISTINCT CASE WHEN a.status IN ("present","late","wfh","half_day") THEN a.user_id END) AS present
             FROM users u
             LEFT JOIN departments d ON d.id = u.department_id
             LEFT JOIN attendance a ON a.user_id = u.id AND a.attendance_date = ?
             WHERE u.role_id <> 1 AND u.status = "active" AND ' . Tenant::col('u') . '
             GROUP BY d.id, d.name ORDER BY d.name',
            [$date]
        );
    }

    /** Monthly present trend for the whole company (12 months). */
    public static function monthlyTrend(int $year): array
    {
        return Database::fetchAll(
            'SELECT MONTH(attendance_date) AS month,
                    SUM(status IN ("present","late","wfh","half_day")) AS present,
                    SUM(status = "absent") AS absent
             FROM attendance
             WHERE YEAR(attendance_date) = ? AND ' . Tenant::owns('user_id') . '
             GROUP BY MONTH(attendance_date) ORDER BY month',
            [$year]
        );
    }
}
