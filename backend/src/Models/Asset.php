<?php

declare(strict_types=1);

namespace App\Models;

use App\Core\Database;

final class Asset extends BaseModel
{
    protected static string $table = 'assets';
    protected static array $fillable = ['asset_tag', 'name', 'category', 'serial_no', 'status', 'notes'];
    protected static ?string $tenantColumn = 'company_id';

    /** All assets with the current holder (if assigned). */
    public static function listAll(?string $status = null): array
    {
        $where = 'WHERE ' . \App\Support\Tenant::col('a') . ($status ? ' AND a.status = ?' : '');
        $args  = $status ? [$status] : [];
        return Database::fetchAll(
            "SELECT a.*, asg.user_id AS holder_id, u.full_name AS holder,
                    u.employee_code AS holder_code, asg.assigned_at
             FROM assets a
             LEFT JOIN asset_assignments asg ON asg.asset_id = a.id AND asg.returned_at IS NULL
             LEFT JOIN users u ON u.id = asg.user_id
             {$where}
             ORDER BY a.created_at DESC",
            $args
        );
    }

    /** Assignment history for an asset. */
    public static function history(int $assetId): array
    {
        return Database::fetchAll(
            "SELECT asg.*, u.full_name AS employee, u.employee_code
             FROM asset_assignments asg
             JOIN users u ON u.id = asg.user_id
             WHERE asg.asset_id = ? AND " . \App\Support\Tenant::col('u') . "
             ORDER BY asg.assigned_at DESC",
            [$assetId]
        );
    }

    /** Assets currently held by a user (their issued equipment). */
    public static function forUser(int $userId): array
    {
        return Database::fetchAll(
            "SELECT a.*, asg.assigned_at, asg.assign_condition
             FROM asset_assignments asg
             JOIN assets a ON a.id = asg.asset_id
             WHERE asg.user_id = ? AND asg.returned_at IS NULL
             ORDER BY asg.assigned_at DESC",
            [$userId]
        );
    }
}
