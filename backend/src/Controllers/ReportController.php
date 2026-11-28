<?php

declare(strict_types=1);

namespace App\Controllers;

use App\Core\Database;
use App\Core\Request;
use App\Core\Response;
use App\Models\Attendance;
use App\Support\Guard;
use App\Support\Tenant;

/**
 * Reports module. Each report endpoint supports ?format=json|csv|html.
 *  - csv  -> Excel-openable download
 *  - html -> print-friendly page (browser "Print -> Save as PDF")
 * /reports/overview feeds the analytics panel on the Reports hub.
 *
 * Population everywhere: every active user except the Super Admin system
 * account (role 1) — Admin/HR clock in like everyone else, so they count.
 */
final class ReportController
{
    private const PRESENT = ['present', 'late', 'wfh'];
    private const LEAVE_STATUSES = ['pending', 'approved', 'rejected', 'cancelled'];

    /** GET /reports/overview?year=&month= — live KPIs + trends for one month. */
    public function overview(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        [$year, $month] = $this->yearMonth($request, true);
        $from  = sprintf('%04d-%02d-01', $year, $month);
        $to    = date('Y-m-t', strtotime($from));
        $today = date('Y-m-d');
        $upTo  = min($to, $today);                 // don't count future days as absences
        $workingDays = $from <= $upTo ? count($this->workingDates($from, $upTo)) : 0;

        $headcount = (int)Database::scalar('SELECT COUNT(*) FROM users WHERE role_id <> 1 AND status = "active" AND ' . Tenant::col());

        $todayRow = Database::fetch(
            'SELECT SUM(a.status IN ("present","late","wfh","half_day")) AS present,
                    SUM(a.is_late = 1) AS late,
                    SUM(a.status = "leave") AS on_leave,
                    SUM(a.check_in_time IS NOT NULL AND a.check_out_time IS NULL) AS checked_in
             FROM attendance a JOIN users u ON u.id = a.user_id
             WHERE a.attendance_date = ? AND u.role_id <> 1 AND ' . Tenant::col('u') . ' AND u.status = "active"',
            [$today]
        ) ?: [];
        $todayWorking = $this->isWorkingDay($today);

        $month_ = Database::fetch(
            'SELECT SUM(a.status IN ("present","late","wfh")) AS present_days,
                    SUM(a.status = "half_day") AS half_days,
                    SUM(a.status = "leave") AS leave_days,
                    SUM(a.is_late = 1) AS late_count,
                    SUM(a.check_in_time IS NOT NULL AND a.check_out_time IS NULL AND a.attendance_date < ?) AS missed_checkouts,
                    COALESCE(SUM(a.working_minutes),0) AS minutes
             FROM attendance a JOIN users u ON u.id = a.user_id
             WHERE a.attendance_date BETWEEN ? AND ? AND u.role_id <> 1 AND ' . Tenant::col('u') . ' AND u.status = "active"',
            [$today, $from, $to]
        ) ?: [];
        $expected = $workingDays * $headcount;
        $presentEq = (float)($month_['present_days'] ?? 0) + 0.5 * (float)($month_['half_days'] ?? 0);

        $leaves = Database::fetch(
            'SELECT SUM(status = "approved") AS approved, SUM(status = "pending") AS pending,
                    COALESCE(SUM(CASE WHEN status = "approved" THEN total_days END),0) AS approved_days
             FROM leaves WHERE from_date <= ? AND to_date >= ? AND ' . Tenant::owns('user_id'),
            [$to, $from]
        ) ?: [];

        // Day-by-day present / late for the month (every day, zero-filled).
        $byDay = [];
        foreach (Database::fetchAll(
            'SELECT a.attendance_date AS d,
                    SUM(a.status IN ("present","late","wfh","half_day")) AS present,
                    SUM(a.is_late = 1) AS late
             FROM attendance a JOIN users u ON u.id = a.user_id
             WHERE a.attendance_date BETWEEN ? AND ? AND u.role_id <> 1 AND ' . Tenant::col('u') . '
             GROUP BY a.attendance_date',
            [$from, $to]
        ) as $r) {
            $byDay[$r['d']] = $r;
        }
        $trend = [];
        for ($d = $from; $d <= $upTo; $d = date('Y-m-d', strtotime($d . ' +1 day'))) {
            $trend[] = [
                'date'    => $d,
                'present' => (int)($byDay[$d]['present'] ?? 0),
                'late'    => (int)($byDay[$d]['late'] ?? 0),
                'working' => $this->isWorkingDay($d),
            ];
        }

        $departments = Database::fetchAll(
            'SELECT COALESCE(d.name, "Unassigned") AS department, COUNT(DISTINCT u.id) AS headcount,
                    COUNT(CASE WHEN a.status IN ("present","late","wfh") THEN 1 END)
                      + 0.5 * COUNT(CASE WHEN a.status = "half_day" THEN 1 END) AS present_eq
             FROM users u
             LEFT JOIN departments d ON d.id = u.department_id
             LEFT JOIN attendance a ON a.user_id = u.id AND a.attendance_date BETWEEN ? AND ?
             WHERE u.role_id <> 1 AND ' . Tenant::col('u') . ' AND u.status = "active"
             GROUP BY d.id, d.name ORDER BY department',
            [$from, $upTo]
        );
        foreach ($departments as &$dep) {
            $exp = $workingDays * (int)$dep['headcount'];
            $dep['attendance_percent'] = $exp > 0 ? round((float)$dep['present_eq'] / $exp * 100, 1) : 0;
        }
        unset($dep);

        $topLate = Database::fetchAll(
            'SELECT u.full_name, u.employee_code, COUNT(*) AS late_count
             FROM attendance a JOIN users u ON u.id = a.user_id
             WHERE a.is_late = 1 AND a.attendance_date BETWEEN ? AND ? AND u.role_id <> 1 AND ' . Tenant::col('u') . '
             GROUP BY u.id ORDER BY late_count DESC, u.full_name LIMIT 5',
            [$from, $to]
        );

        Response::success([
            'year' => $year, 'month' => $month, 'from' => $from, 'to' => $to,
            'working_days' => $workingDays,
            'today' => [
                'date'        => $today,
                'working_day' => $todayWorking,
                'headcount'   => $headcount,
                'present'     => (int)($todayRow['present'] ?? 0),
                'late'        => (int)($todayRow['late'] ?? 0),
                'on_leave'    => (int)($todayRow['on_leave'] ?? 0),
                'checked_in'  => (int)($todayRow['checked_in'] ?? 0),
                'not_marked'  => $todayWorking
                    ? max(0, $headcount - (int)($todayRow['present'] ?? 0) - (int)($todayRow['on_leave'] ?? 0))
                    : 0,
            ],
            'month_stats' => [
                'attendance_percent' => $expected > 0 ? round($presentEq / $expected * 100, 1) : 0,
                'present_days'       => (int)($month_['present_days'] ?? 0),
                'half_days'          => (int)($month_['half_days'] ?? 0),
                'leave_days'         => (int)($month_['leave_days'] ?? 0),
                'late_count'         => (int)($month_['late_count'] ?? 0),
                'missed_checkouts'   => (int)($month_['missed_checkouts'] ?? 0),
                'hours'              => round((int)($month_['minutes'] ?? 0) / 60, 1),
                'leaves_approved'    => (int)($leaves['approved'] ?? 0),
                'leaves_pending'     => (int)($leaves['pending'] ?? 0),
                'leave_days_approved'=> (float)($leaves['approved_days'] ?? 0),
            ],
            'trend'       => $trend,
            'departments' => $departments,
            'top_late'    => $topLate,
        ]);
    }

    /** GET /reports/daily?date=YYYY-MM-DD */
    public function daily(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $date = $this->date($request->query['date'] ?? null, date('Y-m-d'));
        $today = date('Y-m-d');
        $dayStatus = $this->isWorkingDay($date) ? null : ((int)date('w', strtotime($date)) === 0 ? 'week_off' : 'holiday');

        $rows = Attendance::dailyReport($date);
        foreach ($rows as &$r) {
            if ($r['status'] === null) {
                // No attendance row: explain why instead of always saying "absent".
                $r['status'] = $dayStatus ?? ($date > $today ? 'upcoming' : ($date === $today ? 'not_marked' : 'absent'));
            }
            $r['hours_label'] = $this->hoursLabel($r['check_in_time'], $r['check_out_time'], $r['working_minutes'], $date);
        }
        unset($r);

        $this->output($request, "Daily Attendance - {$date}", [
            'Employee Code', 'Name', 'Department', 'Check In', 'Check Out', 'Hours', 'Overtime', 'Late', 'Status', 'Work Summary',
        ], array_map(fn($r) => [
            $r['employee_code'], $r['full_name'], $r['department_name'] ?? '-',
            $this->time($r['check_in_time']), $this->time($r['check_out_time']),
            $r['hours_label'], $this->ot($r['overtime_minutes'] ?? 0), $r['is_late'] ? ($r['late_reason_text'] ?? 'Yes') : 'No', $r['status'],
            $r['work_summary'] ?? '-',
        ], $rows), $rows);
    }

    /** GET /reports/monthly?year=&month=  (month empty = the whole year) */
    public function monthly(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        [$year, $month] = $this->yearMonth($request, false);
        $from = $month ? sprintf('%04d-%02d-01', $year, $month) : sprintf('%04d-01-01', $year);
        $to   = $month ? date('Y-m-t', strtotime($from)) : sprintf('%04d-12-31', $year);
        $upTo = min($to, date('Y-m-d'));
        $workingDays = $from <= $upTo ? count($this->workingDates($from, $upTo)) : 0;

        $rows = Database::fetchAll(
            'SELECT u.id, u.employee_code, u.full_name, d.name AS department_name,
                    COALESCE(SUM(a.status IN ("present","late","wfh")),0) AS present_days,
                    COALESCE(SUM(a.status = "half_day"),0) AS half_days,
                    COALESCE(SUM(a.status = "leave"),0) AS leave_days,
                    COALESCE(SUM(a.is_late = 1),0) AS late_count,
                    COALESCE(SUM(a.working_minutes),0) AS total_minutes
             FROM users u
             LEFT JOIN attendance a ON a.user_id = u.id AND a.attendance_date BETWEEN ? AND ?
             LEFT JOIN departments d ON d.id = u.department_id
             WHERE u.role_id <> 1 AND ' . Tenant::col('u') . ' AND u.status = "active"
             GROUP BY u.id ORDER BY u.full_name',
            [$from, $to]
        );
        foreach ($rows as &$r) {
            $counted = (int)$r['present_days'] + (int)$r['half_days'] + (int)$r['leave_days'];
            $r['working_days'] = $workingDays;
            $r['absent_days'] = max(0, $workingDays - $counted);
            $r['attendance_percent'] = $workingDays > 0
                ? round(((int)$r['present_days'] + 0.5 * (int)$r['half_days']) / $workingDays * 100, 1) : 0;
        }
        unset($r);

        $label = $month ? date('F Y', strtotime($from)) : "Year {$year}";
        $this->output($request, "Monthly Attendance - {$label}", [
            'Employee Code', 'Name', 'Department', 'Working Days', 'Present', 'Half Days', 'Leave', 'Absent', 'Late', 'Total Hours', 'Attendance %',
        ], array_map(fn($r) => [
            $r['employee_code'], $r['full_name'], $r['department_name'] ?? '-',
            $r['working_days'], $r['present_days'], $r['half_days'], $r['leave_days'], $r['absent_days'],
            $r['late_count'], round($r['total_minutes'] / 60, 2), $r['attendance_percent'] . '%',
        ], $rows), $rows);
    }

    /** GET /reports/employee?user_id=&from=&to= */
    public function employee(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $userId = (int)($request->query['user_id'] ?? 0);
        [$from, $to] = $this->range($request);
        $emp = Database::fetch('SELECT full_name, employee_code FROM users WHERE id = ? AND ' . Tenant::col(), [$userId]);
        if (!$emp) {
            Response::error('Select an employee.', 422, ['user_id' => ['Select an employee.']]);
        }
        $rows = Attendance::attachSessions(Database::fetchAll(
            'SELECT user_id, attendance_date, check_in_time, check_out_time, working_minutes, is_late, status
             FROM attendance WHERE user_id = ? AND attendance_date BETWEEN ? AND ?
             ORDER BY attendance_date',
            [$userId, $from, $to]
        ));
        foreach ($rows as &$r) {
            $r['hours_label'] = $this->hoursLabel($r['check_in_time'], $r['check_out_time'], $r['working_minutes'], $r['attendance_date']);
        }
        unset($r);
        $title = "Employee Report - {$emp['full_name']} ({$emp['employee_code']}), {$from} to {$to}";
        $this->output($request, $title, [
            'Date', 'Day', 'Check In', 'Check Out', 'Hours', 'Overtime', 'Late', 'Status', 'Work Summary',
        ], array_map(fn($r) => [
            $r['attendance_date'], date('D', strtotime($r['attendance_date'])),
            $this->time($r['check_in_time']), $this->time($r['check_out_time']),
            $r['hours_label'], $this->ot($r['overtime_minutes'] ?? 0), $r['is_late'] ? ($r['late_reason_text'] ?? 'Yes') : 'No', $r['status'],
            $r['work_summary'] ?? '-',
        ], $rows), $rows);
    }

    /** GET /reports/department?date= */
    public function department(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $date = $this->date($request->query['date'] ?? null, date('Y-m-d'));
        $rows = Attendance::departmentBreakdown($date);
        $this->output($request, "Department-wise Attendance - {$date}", [
            'Department', 'Total', 'Present', 'Absent', 'Attendance %',
        ], array_map(fn($r) => [
            $r['department'] ?? 'Unassigned', $r['total'], $r['present'],
            (int)$r['total'] - (int)$r['present'],
            $r['total'] > 0 ? round(($r['present'] / $r['total']) * 100, 1) . '%' : '0%',
        ], $rows), $rows);
    }

    /** GET /reports/late?from=&to= */
    public function late(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        [$from, $to] = $this->range($request);
        $rows = Database::fetchAll(
            'SELECT u.employee_code, u.full_name, d.name AS department_name, a.attendance_date, a.check_in_time
             FROM attendance a JOIN users u ON u.id = a.user_id
             LEFT JOIN departments d ON d.id = u.department_id
             WHERE a.is_late = 1 AND a.attendance_date BETWEEN ? AND ? AND ' . Tenant::col('u') . '
             ORDER BY a.attendance_date DESC, u.full_name',
            [$from, $to]
        );
        $this->output($request, "Late Attendance Report ({$from} to {$to})", [
            'Employee Code', 'Name', 'Department', 'Date', 'Check In',
        ], array_map(fn($r) => [
            $r['employee_code'], $r['full_name'], $r['department_name'] ?? '-',
            $r['attendance_date'], $this->time($r['check_in_time']),
        ], $rows), $rows);
    }

    /** GET /reports/leave?from=&to=&status= */
    public function leave(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        [$from, $to] = $this->range($request);
        $where = ['l.from_date <= ?', 'l.to_date >= ?', Tenant::col('u')];
        $params = [$to, $from];
        $status = (string)($request->query['status'] ?? '');
        if (in_array($status, self::LEAVE_STATUSES, true)) {
            $where[] = 'l.status = ?';
            $params[] = $status;
        }
        $rows = Database::fetchAll(
            'SELECT u.employee_code, u.full_name, lt.name AS leave_type,
                    l.from_date, l.to_date, l.total_days, l.status
             FROM leaves l JOIN users u ON u.id = l.user_id
             LEFT JOIN leave_types lt ON lt.id = l.leave_type_id
             WHERE ' . implode(' AND ', $where) . ' ORDER BY l.from_date DESC',
            $params
        );
        $this->output($request, "Leave Report ({$from} to {$to})", [
            'Employee Code', 'Name', 'Type', 'From', 'To', 'Days', 'Status',
        ], array_map(fn($r) => [
            $r['employee_code'], $r['full_name'], $r['leave_type'] ?? '-',
            $r['from_date'], $r['to_date'], $r['total_days'], $r['status'],
        ], $rows), $rows);
    }

    // ------------------------------------------------------------ helpers

    /** [year, month]; month 0 = whole year (only when $requireMonth is false). */
    private function yearMonth(Request $request, bool $requireMonth): array
    {
        $year = (int)($request->query['year'] ?? 0);
        if ($year < 2000 || $year > 2100) {
            $year = (int)date('Y');
        }
        $raw = $request->query['month'] ?? null;
        if (!$requireMonth && ($raw === '' || $raw === 'all')) {
            return [$year, 0];
        }
        $month = (int)$raw;
        if ($month < 1 || $month > 12) {
            $month = (int)date('n');
        }
        return [$year, $month];
    }

    /** from/to (defaults: current month); swapped if given backwards. */
    private function range(Request $request): array
    {
        $from = $this->date($request->query['from'] ?? null, date('Y-m-01'));
        $to   = $this->date($request->query['to'] ?? null, date('Y-m-t'));
        return $from <= $to ? [$from, $to] : [$to, $from];
    }

    private function date(?string $value, string $default): string
    {
        return $value && preg_match('/^\d{4}-\d{2}-\d{2}$/', $value) && strtotime($value) ? $value : $default;
    }

    private function time(?string $dt): string
    {
        return $dt ? date('h:i A', strtotime($dt)) : '-';
    }

    /** Overtime cell, e.g. "1h 15m" or "-". */
    private function ot(int $minutes): string
    {
        return $minutes > 0 ? (intdiv($minutes, 60) ? intdiv($minutes, 60) . 'h ' : '') . ($minutes % 60) . 'm' : '-';
    }

    /** Hours cell: recorded hours, or why there are none. */
    private function hoursLabel(?string $in, ?string $out, $minutes, string $date): string
    {
        if (!$in) {
            return '-';
        }
        if (!$out) {
            return $date === date('Y-m-d') ? 'In progress' : 'Missed check-out';
        }
        return $minutes !== null ? (string)round((int)$minutes / 60, 2) : '-';
    }

    /** Working days (not Sunday, not a holiday) between two dates, inclusive. */
    private function workingDates(string $from, string $to): array
    {
        $holidays = Database::fetchAll('SELECT holiday_date, recurring FROM holidays WHERE ' . Tenant::col());
        $out = [];
        for ($d = $from; $d <= $to; $d = date('Y-m-d', strtotime($d . ' +1 day'))) {
            if ($this->isWorkingDay($d, $holidays)) {
                $out[] = $d;
            }
        }
        return $out;
    }

    private function isWorkingDay(string $date, ?array $holidays = null): bool
    {
        if ((int)date('w', strtotime($date)) === 0) {
            return false; // Sunday = company week-off
        }
        static $cache = null;
        $holidays ??= $cache ??= Database::fetchAll('SELECT holiday_date, recurring FROM holidays WHERE ' . Tenant::col());
        foreach ($holidays as $h) {
            if ($h['holiday_date'] === $date
                || ((int)$h['recurring'] === 1 && substr($h['holiday_date'], 5) === substr($date, 5))) {
                return false;
            }
        }
        return true;
    }

    /**
     * Render output in the requested format.
     * @param array<int,string>        $headers
     * @param array<int,array<int,mixed>> $matrix  table rows for csv/html
     * @param array                    $raw      raw rows for json
     */
    private function output(Request $request, string $title, array $headers, array $matrix, array $raw): never
    {
        $format = strtolower((string)($request->query['format'] ?? 'json'));

        if ($format === 'csv') {
            $this->csv($title, $headers, $matrix);
        }
        if ($format === 'html' || $format === 'print') {
            $this->html($title, $headers, $matrix);
        }
        // `matrix` = display-ordered rows aligned to `headers` (used by PDF/UI);
        // `rows` = raw records for any richer client rendering.
        Response::success([
            'title' => $title, 'headers' => $headers, 'matrix' => $matrix, 'rows' => $raw,
            'generated_at' => date('Y-m-d H:i:s'),
        ]);
    }

    private function csv(string $title, array $headers, array $matrix): never
    {
        $filename = preg_replace('/[^A-Za-z0-9_-]+/', '_', $title) . '.csv';
        header('Content-Type: text/csv; charset=utf-8');
        header("Content-Disposition: attachment; filename=\"{$filename}\"");
        $out = fopen('php://output', 'w');
        fwrite($out, "\xEF\xBB\xBF"); // UTF-8 BOM so Excel shows Tamil/₹ text correctly
        fputcsv($out, $headers);
        foreach ($matrix as $row) {
            // Neutralise spreadsheet formulas in user-entered text (CSV injection).
            fputcsv($out, array_map(fn($c) => is_string($c) && preg_match('/^[=+\-@\t\r]/', $c) && !is_numeric($c) ? "'" . $c : $c, $row));
        }
        fclose($out);
        exit;
    }

    private function html(string $title, array $headers, array $matrix): never
    {
        $esc = fn($v) => htmlspecialchars((string)$v, ENT_QUOTES, 'UTF-8');
        $th = implode('', array_map(fn($h) => '<th>' . $esc($h) . '</th>', $headers));
        $rowsHtml = '';
        foreach ($matrix as $row) {
            $rowsHtml .= '<tr>' . implode('', array_map(fn($c) => '<td>' . $esc($c) . '</td>', $row)) . '</tr>';
        }
        if ($rowsHtml === '') {
            $rowsHtml = '<tr><td colspan="' . count($headers) . '" style="text-align:center;color:#888">No records</td></tr>';
        }
        $titleEsc = $esc($title);
        $generated = $esc(date('d M Y, h:i A'));
        $count = count($matrix);
        $companyName = $esc(Tenant::company()["name"] ?? "CloudHawk");
        header('Content-Type: text/html; charset=utf-8');
        echo <<<HTML
<!doctype html><html><head><meta charset="utf-8"><title>{$titleEsc}</title>
<style>
 body{font-family:Arial,Helvetica,sans-serif;margin:24px;color:#222}
 h1{font-size:18px;margin-bottom:4px}.meta{color:#666;font-size:12px;margin-bottom:16px}
 table{border-collapse:collapse;width:100%;font-size:12px}
 th,td{border:1px solid #ccc;padding:6px 8px;text-align:left}
 th{background:#5568c4;color:#fff}tr:nth-child(even){background:#f5f7fa}
 @media print{.noprint{display:none}}
 .noprint{margin-bottom:16px}button{padding:8px 14px;cursor:pointer}
</style></head><body>
<div class="noprint"><button onclick="window.print()">Print / Save as PDF</button></div>
<h1>{$titleEsc}</h1>
<div class="meta">{$companyName} &middot; {$count} records &middot; Generated {$generated}</div>
<table><thead><tr>{$th}</tr></thead><tbody>{$rowsHtml}</tbody></table>
</body></html>
HTML;
        exit;
    }
}
