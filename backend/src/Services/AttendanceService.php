<?php

declare(strict_types=1);

namespace App\Services;

use App\Support\Settings;

/**
 * Encapsulates attendance business rules:
 *  - late detection (work_start_time + grace)
 *  - working-hours calculation
 *  - status derivation (present / late / half_day)
 */
final class AttendanceService
{
    /** Determine if a check-in time is "late" relative to configured start + grace. */
    public static function isLate(string $checkInDateTime): bool
    {
        $start = Settings::get('work_start_time', '09:30');
        $grace = (int)Settings::get('late_grace_minutes', '15');

        $date      = substr($checkInDateTime, 0, 10);
        $threshold = strtotime("{$date} {$start}") + $grace * 60;
        return strtotime($checkInDateTime) > $threshold;
    }

    /**
     * Shift-aware late detection. If the employee has an assigned shift, its
     * start_time + grace_minutes win; otherwise fall back to the global setting.
     */
    public static function isLateForShift(string $checkInDateTime, ?array $shift): bool
    {
        if (!$shift) {
            return self::isLate($checkInDateTime);
        }
        $start = substr((string)$shift['start_time'], 0, 5);
        $grace = (int)$shift['grace_minutes'];
        $date  = substr($checkInDateTime, 0, 10);
        $threshold = strtotime("{$date} {$start}") + $grace * 60;
        return strtotime($checkInDateTime) > $threshold;
    }

    /** The office end time on a date as a timestamp (Settings → work_end_time, default 18:30). */
    public static function workEndTs(string $date): int
    {
        $end = (string)Settings::get('work_end_time', '18:30');
        if (!preg_match('/^\d{1,2}:\d{2}$/', $end)) {
            $end = '18:30';
        }
        return (int)strtotime("{$date} {$end}");
    }

    /**
     * Overtime seconds for one session = time it stayed open after the office
     * end time. Automatic: no "Continue Working" click needed. Checking out at
     * or before the end time gives 0. $checkOut null = still open (counts to now).
     */
    public static function overtimeSeconds(string $date, string $checkIn, ?string $checkOut): int
    {
        $from = max(strtotime($checkIn), self::workEndTs($date));
        $to   = $checkOut !== null ? strtotime($checkOut) : time();
        return max(0, $to - $from);
    }

    /** Working minutes between check-in and check-out. */
    public static function workingMinutes(string $checkIn, string $checkOut): int
    {
        return max(0, (int)round((strtotime($checkOut) - strtotime($checkIn)) / 60));
    }

    /**
     * Derive final attendance status at check-out time.
     * half_day if worked < half_day_minutes; otherwise late|present.
     */
    public static function deriveStatus(bool $isLate, int $workingMinutes): string
    {
        $halfDay = (int)Settings::get('half_day_minutes', '240');
        if ($workingMinutes > 0 && $workingMinutes < $halfDay) {
            return 'half_day';
        }
        return $isLate ? 'late' : 'present';
    }
}
