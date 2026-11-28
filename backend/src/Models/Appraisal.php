<?php

declare(strict_types=1);

namespace App\Models;

use App\Core\Database;

final class Appraisal extends BaseModel
{
    protected static string $table = 'appraisals';
    protected static array $fillable = [
        'user_id', 'reviewer_id', 'period', 'status',
        'self_rating', 'manager_rating', 'overall_rating',
        'self_comments', 'strengths', 'improvements', 'manager_comments', 'created_by',
    ];
    protected static ?string $ownerColumn = 'user_id';

    /** Appraisals for a user, or all (admin). Employee/reviewer names joined. */
    public static function listAll(?int $userId = null): array
    {
        $where = 'WHERE ' . \App\Support\Tenant::col('u') . ($userId ? ' AND a.user_id = ?' : '');
        $args  = $userId ? [$userId] : [];
        return Database::fetchAll(
            "SELECT a.*, u.full_name AS employee, u.employee_code,
                    r.full_name AS reviewer, g.name AS designation
             FROM appraisals a
             JOIN users u ON u.id = a.user_id
             LEFT JOIN users r ON r.id = a.reviewer_id
             LEFT JOIN designations g ON g.id = u.designation_id
             {$where}
             ORDER BY a.created_at DESC",
            $args
        );
    }

    /** Goals belonging to an appraisal. */
    public static function goals(int $appraisalId): array
    {
        return Database::fetchAll(
            'SELECT * FROM appraisal_goals WHERE appraisal_id = ? ORDER BY id ASC',
            [$appraisalId]
        );
    }
}
