<?php

declare(strict_types=1);

namespace App\Services;

use App\Core\Database;
use App\Support\Settings;
use App\Support\Tenant;

/**
 * Monthly payroll calculation driven by attendance.
 *
 * Rules:
 *  - Working days  = calendar days in the month minus Sundays minus holidays.
 *  - present/late/wfh = fully paid;  leave = paid;  half_day = 0.5 day.
 *  - Loss-of-pay (LOP) days = recorded absences + 0.5 × half-days.
 *  - per_day = monthly_salary / working_days;  net = salary − per_day × LOP.
 */
final class PayrollService
{
    /** Cached because this is checked once per request before calculating rows. */
    private static ?bool $overridesReady = null;

    /**
     * Older installations can receive the application files before phase 37
     * runs. In that short window payroll must keep working without overrides.
     */
    public static function overridesReady(): bool
    {
        if (self::$overridesReady !== null) return self::$overridesReady;
        $db = (string)Database::scalar('SELECT DATABASE()');
        return self::$overridesReady = (int)Database::scalar(
            'SELECT COUNT(*) FROM information_schema.TABLES WHERE TABLE_SCHEMA = ? AND TABLE_NAME = ?',
            [$db, 'payroll_overrides']
        ) > 0;
    }

    /** Number of working days in a month (excludes Sundays + holidays). */
    public static function workingDays(int $year, int $month): int
    {
        $daysInMonth = (int)date('t', mktime(0, 0, 0, $month, 1, $year));

        // Holidays in this month (explicit dates + recurring month/day), de-duplicated.
        $holidayRows = Database::fetchAll(
            'SELECT DAY(holiday_date) AS d FROM holidays
              WHERE ' . Tenant::col() . ' AND YEAR(holiday_date) = ? AND MONTH(holiday_date) = ?
             UNION
             SELECT DAY(holiday_date) AS d FROM holidays
              WHERE ' . Tenant::col() . ' AND recurring = 1 AND MONTH(holiday_date) = ?',
            [$year, $month, $month]
        );
        $holidayDays = array_unique(array_map(static fn($r) => (int)$r['d'], $holidayRows));

        $count = 0;
        for ($d = 1; $d <= $daysInMonth; $d++) {
            $dow = (int)date('w', mktime(0, 0, 0, $month, $d, $year)); // 0 = Sunday
            if ($dow === 0) continue;
            if (in_array($d, $holidayDays, true)) continue;
            $count++;
        }
        return max($count, 1);
    }

    /** Is the given date a company week-off? (Sunday or a holiday.) */
    public static function isWeekOff(string $date): bool
    {
        $ts = strtotime($date);
        if ($ts === false) return false;
        if ((int)date('w', $ts) === 0) return true; // Sunday

        $month = (int)date('n', $ts);
        $day   = (int)date('j', $ts);
        $hit = Database::scalar(
            'SELECT COUNT(*) FROM holidays
              WHERE ' . Tenant::col() . ' AND (holiday_date = ?
                 OR (recurring = 1 AND MONTH(holiday_date) = ? AND DAY(holiday_date) = ?))',
            [$date, $month, $day]
        );
        return (int)$hit > 0;
    }

    /**
     * Classify the month's working days for one employee:
     *  - elapsed:   working days that have fully ended (up to yesterday)
     *  - remaining: working days from today to month end (never LOP)
     *  - before_joining: elapsed working days before the joining date (LOP)
     *  - absent:    elapsed working days (on/after joining) with no attendance
     *               record and no approved leave, plus explicit "absent" rows
     *  - leave_without_record: approved-leave working days that have no
     *               attendance row (paid leave not yet written to attendance)
     */
    public static function dayBreakdown(array $user, int $year, int $month): array
    {
        $first = sprintf('%04d-%02d-01', $year, $month);
        $last  = date('Y-m-t', strtotime($first));
        $today = date('Y-m-d');
        $join  = !empty($user['joining_date']) ? (string)$user['joining_date'] : null;

        $holidays = Database::fetchAll('SELECT holiday_date, recurring FROM holidays WHERE ' . Tenant::col());
        $isOff = static function (string $d) use ($holidays): bool {
            if ((int)date('w', strtotime($d)) === 0) return true;
            foreach ($holidays as $h) {
                if ($h['holiday_date'] === $d || ((int)$h['recurring'] === 1 && substr($h['holiday_date'], 5) === substr($d, 5))) {
                    return true;
                }
            }
            return false;
        };

        $records = [];
        foreach (Database::fetchAll(
            'SELECT attendance_date, status FROM attendance WHERE user_id = ? AND attendance_date BETWEEN ? AND ?',
            [$user['id'], $first, $last]
        ) as $r) {
            $records[$r['attendance_date']] = $r['status'];
        }
        $leaves = Database::fetchAll(
            'SELECT from_date, to_date FROM leaves WHERE user_id = ? AND status = "approved" AND from_date <= ? AND to_date >= ?',
            [$user['id'], $last, $first]
        );
        $onLeave = static function (string $d) use ($leaves): bool {
            foreach ($leaves as $l) {
                if ($l['from_date'] <= $d && $l['to_date'] >= $d) return true;
            }
            return false;
        };

        $out = ['elapsed' => 0, 'remaining' => 0, 'before_joining' => 0, 'absent' => 0, 'leave_without_record' => 0];
        for ($d = $first; $d <= $last; $d = date('Y-m-d', strtotime($d . ' +1 day'))) {
            if ($isOff($d)) continue;
            if ($d >= $today) { $out['remaining']++; continue; }
            $out['elapsed']++;
            $status = $records[$d] ?? null;
            if ($join !== null && $d < $join && $status === null) { $out['before_joining']++; continue; }
            if ($status === 'absent') { $out['absent']++; continue; }
            if ($status !== null) continue;                         // present/late/half/leave/wfh
            if ($onLeave($d)) { $out['leave_without_record']++; continue; }
            $out['absent']++;
        }
        $out['provisional'] = $last >= $today;
        $out['as_of'] = $out['provisional'] ? date('Y-m-d', strtotime($today . ' -1 day')) : $last;
        return $out;
    }

    /** Compute the payroll breakdown for one employee for a given month. */
    public static function forEmployee(array $user, int $year, int $month): array
    {
        $baseSalary  = (float)($user['monthly_salary'] ?? 0);
        $period      = sprintf('%04d-%02d', $year, $month);
        $adjustment = self::overridesReady() ? (Database::fetch(
            'SELECT salary_override, additional_earnings, other_deductions, note
             FROM payroll_overrides WHERE company_id = ? AND user_id = ? AND pay_period = ?',
            [Tenant::require(), $user['id'], $period]
        ) ?: []) : [];
        $salary = isset($adjustment['salary_override']) && $adjustment['salary_override'] !== null
            ? (float)$adjustment['salary_override'] : $baseSalary;
        $extraEarnings = (float)($adjustment['additional_earnings'] ?? 0);
        $otherDeductions = (float)($adjustment['other_deductions'] ?? 0);
        $workingDays = self::workingDays($year, $month);
        $perDay      = $workingDays > 0 ? $salary / $workingDays : 0.0;

        $row = Database::fetch(
            'SELECT
                SUM(status IN ("present","late","wfh")) AS present_days,
                SUM(status = "half_day")                AS half_days,
                SUM(status = "leave")                   AS leave_days,
                SUM(status = "absent")                  AS absent_days,
                SUM(is_late = 1)                        AS late_count
             FROM attendance
             WHERE user_id = ? AND YEAR(attendance_date) = ? AND MONTH(attendance_date) = ?',
            [$user['id'], $year, $month]
        ) ?: [];

        $present = (int)($row['present_days'] ?? 0);
        $half    = (int)($row['half_days'] ?? 0);
        $leave   = (int)($row['leave_days'] ?? 0);
        $late    = (int)($row['late_count'] ?? 0);

        // Absent days are derived, not just read from "absent" rows (those only
        // exist if the nightly cron ran): every working day that has already
        // ended (Sundays/holidays excluded) with no attendance record and no
        // approved leave is an absence. Today and future days are never LOP, so
        // the current month is a provisional, to-date payslip.
        $days = self::dayBreakdown($user, $year, $month);
        $absent      = $days['absent'];
        $leave      += $days['leave_without_record'];
        $preJoining  = $days['before_joining'];

        // Loss-of-pay = full days absent + half of half-days + working days
        // before the joining date. Lateness is tracked for reporting only and
        // never costs the employee any salary.
        $lopDays    = $absent + 0.5 * $half + $preJoining;
        $paidDays   = $present + $leave + 0.5 * $half;   // late days are still "present" pay
        $lopDeductions = round($perDay * $lopDays, 2);
        $deductions = round($lopDeductions + $otherDeductions, 2);

        // Overtime incentive: minutes worked past the office end time, per day,
        // counted only when the day's overtime exceeds the minimum threshold.
        $endTime = Settings::get('work_end_time', '18:30');
        $otRate  = (float)Settings::get('overtime_rate_per_hour', '0');
        $otMin   = (int)Settings::get('overtime_min_minutes', '0');
        // Per session: time it stayed open past the end time (the same rule as
        // the live board), summed per day; a day counts only from $otMin up.
        $ot = Database::fetch(
            'SELECT COALESCE(SUM(ot),0) AS ot_minutes, COUNT(*) AS ot_days FROM (
                SELECT attendance_date,
                       SUM(GREATEST(0, TIMESTAMPDIFF(MINUTE,
                           GREATEST(check_in_time, CONCAT(attendance_date, " ", ?)), check_out_time))) AS ot
                FROM attendance_sessions
                WHERE user_id = ? AND YEAR(attendance_date) = ? AND MONTH(attendance_date) = ?
                  AND check_out_time IS NOT NULL
                GROUP BY attendance_date
             ) t WHERE t.ot >= ?',
            [$endTime, $user['id'], $year, $month, max(1, $otMin)]
        ) ?: [];
        $overtimeMinutes   = (int)($ot['ot_minutes'] ?? 0);
        $overtimeDays      = (int)($ot['ot_days'] ?? 0);
        $overtimeHours     = round($overtimeMinutes / 60, 2);
        $overtimeIncentive = round($overtimeHours * $otRate, 2);

        $netPay = round(max(0, $salary + $extraEarnings + $overtimeIncentive - $deductions), 2);

        return [
            'user_id'        => (int)$user['id'],
            'employee_code'  => $user['employee_code'] ?? null,
            'full_name'      => $user['full_name'] ?? null,
            'department_name'=> $user['department_name'] ?? null,
            'designation_name' => $user['designation_name'] ?? null,
            'joining_date'   => $user['joining_date'] ?? null,
            'pay_period'     => $period,
            // Month still running → figures are "to date" and can change.
            'provisional'    => $days['provisional'],
            'as_of'          => $days['as_of'],
            'days_elapsed'   => $days['elapsed'],
            'days_remaining' => $days['remaining'],
            'before_joining_days'      => $preJoining,
            'before_joining_deduction' => round($perDay * $preJoining, 2),
            'generated_at'   => date('Y-m-d H:i:s'),
            'base_monthly_salary' => round($baseSalary, 2),
            'monthly_salary' => round($salary, 2),
            'salary_override' => isset($adjustment['salary_override']) && $adjustment['salary_override'] !== null ? round((float)$adjustment['salary_override'], 2) : null,
            'additional_earnings' => round($extraEarnings, 2),
            'other_deductions' => round($otherDeductions, 2),
            'adjustment_note' => $adjustment['note'] ?? null,
            'working_days'   => $workingDays,
            'per_day_rate'   => round($perDay, 2),
            'present_days'   => $present,
            'half_days'      => $half,
            'leave_days'     => $leave,
            'absent_days'    => $absent,
            'late_count'     => $late,
            'paid_days'      => $paidDays,
            'lop_days'       => $lopDays,
            // Per-reason deduction breakdown (shown on the payslip).
            'absent_deduction'   => round($perDay * $absent, 2),
            'half_day_deduction' => round($perDay * 0.5 * $half, 2),
            'lop_deductions'     => $lopDeductions,
            'deductions'     => $deductions,
            // Overtime incentive (added on top of salary).
            'work_end_time'         => $endTime,
            'overtime_rate_per_hour'=> $otRate,
            'overtime_minutes'      => $overtimeMinutes,
            'overtime_hours'        => $overtimeHours,
            'overtime_days'         => $overtimeDays,
            'overtime_incentive'    => $overtimeIncentive,
            'net_pay'        => $netPay,
        ];
    }
}
