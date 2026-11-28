<?php

declare(strict_types=1);

namespace App\Models;

use App\Core\Database;
use App\Support\Tenant;

final class Holiday extends BaseModel
{
    protected static string $table = 'holidays';
    protected static array $fillable = ['name', 'holiday_date', 'recurring'];
    protected static ?string $tenantColumn = 'company_id';

    public static function upcoming(): array
    {
        return Database::fetchAll('SELECT * FROM holidays WHERE ' . Tenant::col() . ' ORDER BY holiday_date');
    }

    /**
     * Holidays falling in one calendar year. A recurring holiday is placed on
     * the same month/day of that year (`occurs_on`); a one-off holiday only
     * appears in its own year. Sorted by the date it occurs.
     */
    public static function forYear(int $year): array
    {
        $rows = Database::fetchAll(
            'SELECT * FROM holidays WHERE ' . Tenant::col() . ' AND (recurring = 1 OR YEAR(holiday_date) = ?)',
            [$year]
        );
        $out = [];
        foreach ($rows as $r) {
            $occurs = $r['holiday_date'];
            if ((int)$r['recurring'] === 1) {
                [, $m, $d] = explode('-', $r['holiday_date']);
                // 29 Feb in a non-leap year falls back to 28 Feb.
                $occurs = checkdate((int)$m, (int)$d, $year)
                    ? sprintf('%04d-%s-%s', $year, $m, $d)
                    : sprintf('%04d-02-28', $year);
            }
            $r['occurs_on'] = $occurs;
            $out[] = $r;
        }
        usort($out, fn($a, $b) => strcmp($a['occurs_on'], $b['occurs_on']) ?: strcmp($a['name'], $b['name']));
        return $out;
    }

    /**
     * Another holiday already on this date — same exact date, or a yearly
     * holiday on the same month/day. $ignoreId excludes the one being edited.
     */
    public static function clash(string $date, bool $recurring, ?int $ignoreId = null): ?array
    {
        $sql = 'SELECT * FROM holidays
                WHERE ' . Tenant::col() . ' AND (holiday_date = ?
                   OR (recurring = 1 AND DATE_FORMAT(holiday_date, "%m-%d") = DATE_FORMAT(?, "%m-%d"))'
             . ($recurring ? ' OR DATE_FORMAT(holiday_date, "%m-%d") = DATE_FORMAT(?, "%m-%d")' : '')
             . ')' . ($ignoreId ? ' AND id <> ?' : '') . ' LIMIT 1';
        $params = $recurring ? [$date, $date, $date] : [$date, $date];
        if ($ignoreId) {
            $params[] = $ignoreId;
        }
        return Database::fetch($sql, $params);
    }

    /** Holiday change requests from HR still waiting for Super Admin approval. */
    public static function pendingRequests(): array
    {
        return Database::fetchAll(
            "SELECT cr.id, cr.action, cr.target_id, cr.payload, cr.summary, cr.created_at, u.full_name AS requested_by
             FROM change_requests cr LEFT JOIN users u ON u.id = cr.requester_id
             WHERE cr.entity = 'holiday' AND cr.status = 'pending' AND " . Tenant::col('cr') . "
             ORDER BY cr.created_at DESC"
        );
    }

    /** The holiday on a date (exact date or a yearly one on that month/day), or null. */
    public static function onDate(string $date): ?array
    {
        return Database::fetch(
            'SELECT * FROM holidays
             WHERE ' . Tenant::col() . ' AND (holiday_date = ?
                OR (recurring = 1 AND DATE_FORMAT(holiday_date, "%m-%d") = DATE_FORMAT(?, "%m-%d")))
             ORDER BY holiday_date = ? DESC LIMIT 1',
            [$date, $date, $date]
        );
    }

    /** Working days in a range: skips Sundays (week-off) and holidays. */
    public static function workingDaysBetween(string $from, string $to): int
    {
        $rows = Database::fetchAll('SELECT holiday_date, recurring FROM holidays WHERE ' . Tenant::col());
        $count = 0;
        for ($d = $from; $d <= $to; $d = date('Y-m-d', strtotime($d . ' +1 day'))) {
            if ((int)date('w', strtotime($d)) === 0) {
                continue;
            }
            foreach ($rows as $h) {
                if ($h['holiday_date'] === $d
                    || ((int)$h['recurring'] === 1 && substr($h['holiday_date'], 5) === substr($d, 5))) {
                    continue 2;
                }
            }
            $count++;
        }
        return $count;
    }

    /** Tell every active staff member of the company (not the Company Admin) about a holiday change. */
    public static function notifyStaff(string $title, string $message): void
    {
        foreach (Database::fetchAll('SELECT id FROM users WHERE role_id <> 1 AND status = "active" AND ' . Tenant::col()) as $u) {
            Notification::push((int)$u['id'], 'holiday', $title, $message);
        }
    }

    /** Human text for a holiday, e.g. "Diwali on Sun, 08 Nov 2026 (every year)". */
    public static function describe(array $h): string
    {
        return $h['name'] . ' on ' . date('D, d M Y', strtotime($h['holiday_date']))
            . ((int)($h['recurring'] ?? 0) === 1 ? ' (every year)' : '');
    }

    /** Is the given date a holiday? (matches exact date or a recurring month/day). */
    public static function isHoliday(string $date): bool
    {
        return (int)Database::scalar(
            'SELECT COUNT(*) FROM holidays
             WHERE ' . Tenant::col() . ' AND (holiday_date = ?
                OR (recurring = 1 AND DATE_FORMAT(holiday_date, "%m-%d") = DATE_FORMAT(?, "%m-%d")))',
            [$date, $date]
        ) > 0;
    }
}
