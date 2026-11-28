<?php

declare(strict_types=1);

namespace App\Models;

use App\Core\Database;

final class Candidate extends BaseModel
{
    protected static string $table = 'candidates';
    protected static array $fillable = [
        'job_opening_id', 'name', 'email', 'phone', 'source',
        'resume_path', 'stage', 'rating', 'interview_at', 'notes',
    ];
    protected static ?string $tenantColumn = 'company_id';

    /** Candidates (optionally by job / stage) with the job title joined. */
    public static function listAll(?int $jobId = null, ?string $stage = null): array
    {
        $w = [\App\Support\Tenant::col('c')];
        $a = [];
        if ($jobId)  { $w[] = 'c.job_opening_id = ?'; $a[] = $jobId; }
        if ($stage)  { $w[] = 'c.stage = ?';          $a[] = $stage; }
        $where = $w ? ('WHERE ' . implode(' AND ', $w)) : '';
        return Database::fetchAll(
            "SELECT c.*, j.title AS job_title
             FROM candidates c
             LEFT JOIN job_openings j ON j.id = c.job_opening_id
             {$where}
             ORDER BY c.created_at DESC",
            $a
        );
    }

    /** Count of candidates grouped by stage (for the pipeline summary). */
    public static function stageCounts(): array
    {
        $rows = Database::fetchAll('SELECT stage, COUNT(*) AS n FROM candidates WHERE ' . \App\Support\Tenant::col() . ' GROUP BY stage');
        $out = [];
        foreach ($rows as $r) { $out[$r['stage']] = (int)$r['n']; }
        return $out;
    }
}
