<?php

declare(strict_types=1);

namespace App\Models;

use App\Core\Database;

/** A queued HR edit awaiting Super-Admin approval. */
final class ChangeRequest extends BaseModel
{
    protected static string $table = 'change_requests';
    protected static array $fillable = [
        'requester_id', 'entity', 'action', 'target_id', 'payload',
        'summary', 'status', 'reviewed_by', 'reviewed_at', 'review_note',
    ];
    protected static ?string $tenantColumn = 'company_id';

    /** Requests (optionally by status) with requester/reviewer names. */
    public static function listAll(?string $status = null): array
    {
        $where = 'WHERE ' . \App\Support\Tenant::col('c') . ($status ? ' AND c.status = ?' : '');
        $args  = $status ? [$status] : [];
        return Database::fetchAll(
            "SELECT c.*, u.full_name AS requester, u.employee_code AS requester_code,
                    r.full_name AS reviewer
             FROM change_requests c
             JOIN users u ON u.id = c.requester_id
             LEFT JOIN users r ON r.id = c.reviewed_by
             {$where}
             ORDER BY c.created_at DESC",
            $args
        );
    }

    /** Requests raised by one user. */
    public static function forRequester(int $userId): array
    {
        return Database::fetchAll(
            'SELECT * FROM change_requests WHERE requester_id = ? ORDER BY created_at DESC',
            [$userId]
        );
    }

    public static function pendingCount(): int
    {
        return (int)Database::scalar("SELECT COUNT(*) FROM change_requests WHERE status = 'pending' AND " . \App\Support\Tenant::col());
    }
}
