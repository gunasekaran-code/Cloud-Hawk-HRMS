<?php

declare(strict_types=1);

namespace App\Models;

use App\Core\Database;

/**
 * Attendance permission — a short, pre-approved exception (late arrival /
 * early departure / step out) that excuses lateness for a time window.
 */
final class Permission extends BaseModel
{
    protected static string $table = 'attendance_permissions';
    protected static array $fillable = [
        'user_id', 'permission_date', 'from_time', 'to_time', 'type',
        'reason', 'status', 'reviewed_by', 'reviewed_at', 'admin_remarks',
    ];
    protected static ?string $ownerColumn = 'user_id';

    /** Paginated list — own (employee) or everyone (admin). */
    public static function listFor(?int $userId, ?string $status, int $page, int $perPage): array
    {
        $where = [\App\Support\Tenant::col('u')];
        $args  = [];
        if ($userId !== null) { $where[] = 'p.user_id = ?'; $args[] = $userId; }
        if ($status)          { $where[] = 'p.status = ?';  $args[] = $status; }
        $sql = 'FROM attendance_permissions p JOIN users u ON u.id = p.user_id';
        if ($where) { $sql .= ' WHERE ' . implode(' AND ', $where); }

        $total  = (int)Database::scalar("SELECT COUNT(*) {$sql}", $args);
        $offset = ($page - 1) * $perPage;
        $rows   = Database::fetchAll(
            "SELECT p.*, u.full_name, u.employee_code {$sql}
             ORDER BY p.permission_date DESC, p.id DESC LIMIT {$perPage} OFFSET {$offset}",
            $args
        );
        return ['data' => $rows, 'meta' => ['page' => $page, 'per_page' => $perPage, 'total' => $total]];
    }

    public static function pendingForDate(int $userId, string $date): bool
    {
        return (int)Database::scalar(
            "SELECT COUNT(*) FROM attendance_permissions
             WHERE user_id = ? AND permission_date = ? AND status = 'pending'",
            [$userId, $date]
        ) > 0;
    }

    /**
     * True if an approved late-arrival / short-leave permission covers a
     * check-in at the given datetime (its time is within/at the permitted window).
     */
    public static function excusesLate(int $userId, string $date, string $checkInDateTime): bool
    {
        $time = date('H:i:s', strtotime($checkInDateTime));
        return (int)Database::scalar(
            "SELECT COUNT(*) FROM attendance_permissions
             WHERE user_id = ? AND permission_date = ? AND status = 'approved'
               AND type IN ('late_arrival', 'short_leave')
               AND ? <= to_time",
            [$userId, $date, $time]
        ) > 0;
    }
}
