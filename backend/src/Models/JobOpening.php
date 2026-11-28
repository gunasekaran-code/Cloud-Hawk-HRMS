<?php

declare(strict_types=1);

namespace App\Models;

use App\Core\Database;

final class JobOpening extends BaseModel
{
    protected static string $table = 'job_openings';
    protected static array $fillable = [
        'title', 'department_id', 'designation_id', 'employment_type',
        'location', 'openings', 'description', 'status', 'created_by',
    ];
    protected static ?string $tenantColumn = 'company_id';

    /** All openings with department/designation names + candidate count. */
    public static function listAll(?string $status = null): array
    {
        $where = 'WHERE ' . \App\Support\Tenant::col('j') . ($status ? ' AND j.status = ?' : '');
        $args  = $status ? [$status] : [];
        return Database::fetchAll(
            "SELECT j.*, d.name AS department, g.name AS designation,
                    (SELECT COUNT(*) FROM candidates c WHERE c.job_opening_id = j.id) AS candidate_count
             FROM job_openings j
             LEFT JOIN departments d ON d.id = j.department_id
             LEFT JOIN designations g ON g.id = j.designation_id
             {$where}
             ORDER BY j.created_at DESC",
            $args
        );
    }
}
