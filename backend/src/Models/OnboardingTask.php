<?php

declare(strict_types=1);

namespace App\Models;

use App\Core\Database;

final class OnboardingTask extends BaseModel
{
    protected static string $table = 'onboarding_tasks';
    protected static array $fillable = ['user_id', 'title', 'category', 'done', 'done_at'];
    protected static ?string $ownerColumn = 'user_id';

    /** Onboarding checklist for one employee. */
    public static function forUser(int $userId): array
    {
        return Database::fetchAll(
            'SELECT * FROM onboarding_tasks WHERE user_id = ? ORDER BY id ASC',
            [$userId]
        );
    }

    /** Progress payload (items + totals/percent) for one employee. */
    public static function payload(int $userId): array
    {
        $items = self::forUser($userId);
        $total = count($items);
        $done  = 0;
        foreach ($items as $i) { if ((int)$i['done'] === 1) $done++; }
        return [
            'items'   => $items,
            'total'   => $total,
            'done'    => $done,
            'pending' => $total - $done,
            'percent' => $total ? (int)round($done / $total * 100) : 0,
        ];
    }
}
