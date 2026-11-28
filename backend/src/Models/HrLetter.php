<?php

declare(strict_types=1);

namespace App\Models;

use App\Core\Database;

final class HrLetter extends BaseModel
{
    protected static string $table = 'hr_letters';
    protected static array $fillable = [
        'user_id', 'type', 'reference_no', 'subject', 'body', 'issued_by', 'issued_at',
        'status', 'approved_by', 'approved_at', 'signature', 'signature_image', 'signature_hash', 'review_note',
    ];
    protected static ?string $ownerColumn = 'user_id';

    /** Single letter with employee/issuer/approver names joined. */
    public static function detail(int $id): ?array
    {
        return Database::fetch(
            "SELECT l.*, u.full_name AS employee, u.employee_code,
                    b.full_name AS issued_by_name,
                    ap.full_name AS approved_by_name, ar.name AS approved_by_role
             FROM hr_letters l
             JOIN users u ON u.id = l.user_id
             LEFT JOIN users b ON b.id = l.issued_by
             LEFT JOIN users ap ON ap.id = l.approved_by
             LEFT JOIN roles ar ON ar.id = ap.role_id
             WHERE l.id = ? AND " . \App\Support\Tenant::col('u'),
            [$id]
        );
    }

    /** Letters for a user, or all (admin). Employee + issuer names joined. */
    public static function listAll(?int $userId = null): array
    {
        $where = 'WHERE ' . \App\Support\Tenant::col('u') . ($userId ? ' AND l.user_id = ?' : '');
        $args  = $userId ? [$userId] : [];
        return Database::fetchAll(
            "SELECT l.*, u.full_name AS employee, u.employee_code,
                    b.full_name AS issued_by_name,
                    ap.full_name AS approved_by_name, ar.name AS approved_by_role
             FROM hr_letters l
             JOIN users u ON u.id = l.user_id
             LEFT JOIN users b ON b.id = l.issued_by
             LEFT JOIN users ap ON ap.id = l.approved_by
             LEFT JOIN roles ar ON ar.id = ap.role_id
             {$where}
             ORDER BY l.created_at DESC",
            $args
        );
    }
}
