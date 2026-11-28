<?php

declare(strict_types=1);

namespace App\Models;

final class AppraisalGoal extends BaseModel
{
    protected static string $table = 'appraisal_goals';
    protected static array $fillable = ['appraisal_id', 'title', 'weight', 'progress', 'rating'];

    protected static function scope(): string
    {
        return \App\Support\Tenant::id() === null ? parent::scope()
            : 'appraisal_id IN (SELECT id FROM appraisals WHERE ' . \App\Support\Tenant::owns('user_id') . ')';
    }
}
