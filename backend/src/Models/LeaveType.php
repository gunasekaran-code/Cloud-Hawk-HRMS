<?php

declare(strict_types=1);

namespace App\Models;

/** Leave type master (used by the change-request apply dispatcher & CRUD). */
final class LeaveType extends BaseModel
{
    protected static string $table = 'leave_types';
    protected static array $fillable = ['name', 'max_days_year', 'status'];
    protected static ?string $tenantColumn = 'company_id';
}
