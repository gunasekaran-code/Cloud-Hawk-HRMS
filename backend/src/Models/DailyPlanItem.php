<?php

declare(strict_types=1);

namespace App\Models;

use App\Core\Database;

/**
 * One planned task for a user on a date (the daily work plan / to-do checklist).
 */
final class DailyPlanItem extends BaseModel
{
    protected static string $table = 'daily_plan_items';
    protected static array $fillable = ['user_id', 'plan_date', 'title', 'done', 'done_at'];
    protected static ?string $ownerColumn = 'user_id';

    /** All plan items for a user on a date (oldest first). */
    public static function forUserDate(int $userId, string $date): array
    {
        return Database::fetchAll(
            'SELECT * FROM daily_plan_items WHERE user_id = ? AND plan_date = ? ORDER BY id ASC',
            [$userId, $date]
        );
    }

    /** How many plan items a user has declared for a date. */
    public static function countFor(int $userId, string $date): int
    {
        return (int)Database::scalar(
            'SELECT COUNT(*) FROM daily_plan_items WHERE user_id = ? AND plan_date = ?',
            [$userId, $date]
        );
    }

    /** Progress payload (items + totals/percent) for a user on a date. */
    public static function payload(int $userId, string $date): array
    {
        $items = self::forUserDate($userId, $date);
        $total = count($items);
        $done  = 0;
        foreach ($items as $i) {
            if ((int)$i['done'] === 1) $done++;
        }
        return [
            'date'    => $date,
            'items'   => $items,
            'total'   => $total,
            'done'    => $done,
            'pending' => $total - $done,
            'percent' => $total ? (int)round($done / $total * 100) : 0,
        ];
    }
}
