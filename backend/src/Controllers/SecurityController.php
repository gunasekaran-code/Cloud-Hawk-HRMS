<?php

declare(strict_types=1);

namespace App\Controllers;

use App\Core\Auth;
use App\Core\Database;
use App\Core\Request;
use App\Core\Response;
use App\Support\Activity;
use App\Support\Guard;
use App\Support\Tenant;

/**
 * Security module endpoints: login history, activity logs, active sessions.
 * Admin / Super Admin only. Supports date-range filtering and (Super Admin) purge.
 */
final class SecurityController
{
    public function loginHistory(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        [$page, $perPage, $offset] = self::paging($request);
        [$whereSql, $params] = self::dateWhere($request, 'lh.login_at', 'lh.user_id');

        $total = (int)Database::scalar("SELECT COUNT(*) FROM login_history lh $whereSql", $params);
        $rows  = Database::fetchAll(
            "SELECT lh.*, u.full_name, u.employee_code
             FROM login_history lh
             LEFT JOIN users u ON u.id = lh.user_id
             $whereSql
             ORDER BY lh.id DESC LIMIT ? OFFSET ?",
            array_merge($params, [$perPage, $offset])
        );
        Response::success(['data' => $rows, 'meta' => self::meta($page, $perPage, $total)]);
    }

    public function activityLogs(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        [$page, $perPage, $offset] = self::paging($request);
        [$whereSql, $params] = self::dateWhere($request, 'al.created_at', 'al.user_id');

        $total = (int)Database::scalar("SELECT COUNT(*) FROM activity_logs al $whereSql", $params);
        $rows  = Database::fetchAll(
            "SELECT al.*, u.full_name, u.employee_code
             FROM activity_logs al
             LEFT JOIN users u ON u.id = al.user_id
             $whereSql
             ORDER BY al.id DESC LIMIT ? OFFSET ?",
            array_merge($params, [$perPage, $offset])
        );
        Response::success(['data' => $rows, 'meta' => self::meta($page, $perPage, $total)]);
    }

    /** DELETE /security/login-history — Super Admin purges login history (optionally a date range). */
    public function deleteLoginHistory(Request $request): void
    {
        Guard::allow(['super_admin']);
        [$whereSql, $params] = self::dateWhere($request, 'login_at', 'user_id');
        $count = (int)Database::scalar("SELECT COUNT(*) FROM login_history $whereSql", $params);
        Database::run("DELETE FROM login_history $whereSql", $params);
        Activity::log(Auth::id(), 'security.purge_login_history', 'login_history', null,
            self::rangeNote($request) . " ({$count} rows)", $request->ip());
        Response::success(['deleted' => $count], "Deleted {$count} login record(s).");
    }

    /** DELETE /security/activity-logs — Super Admin purges activity logs (optionally a date range). */
    public function deleteActivityLogs(Request $request): void
    {
        Guard::allow(['super_admin']);
        [$whereSql, $params] = self::dateWhere($request, 'created_at', 'user_id');
        $count = (int)Database::scalar("SELECT COUNT(*) FROM activity_logs $whereSql", $params);
        Database::run("DELETE FROM activity_logs $whereSql", $params);
        // Log the purge itself AFTER deleting so it survives as the first new entry.
        Activity::log(Auth::id(), 'security.purge_activity_logs', 'activity_logs', null,
            self::rangeNote($request) . " ({$count} rows)", $request->ip());
        Response::success(['deleted' => $count], "Deleted {$count} activity record(s).");
    }

    public function activeSessions(Request $request): void
    {
        Guard::allow(['super_admin']);
        $rows = Database::fetchAll(
            'SELECT s.id, s.ip_address, s.user_agent, s.last_activity, s.expires_at,
                    u.full_name, u.email
             FROM user_sessions s JOIN users u ON u.id = s.user_id
             WHERE ' . Tenant::col('u') . ' AND s.impersonated_by IS NULL
             ORDER BY s.last_activity DESC'
        );
        Response::success($rows);
    }

    // ---- helpers -----------------------------------------------------------

    private static function paging(Request $request): array
    {
        $page    = max(1, (int)($request->query['page'] ?? 1));
        $perPage = min(200, max(5, (int)($request->query['per_page'] ?? 20)));
        return [$page, $perPage, ($page - 1) * $perPage];
    }

    private static function meta(int $page, int $perPage, int $total): array
    {
        return ['page' => $page, 'per_page' => $perPage, 'total' => $total, 'total_pages' => (int)ceil($total / max(1, $perPage))];
    }

    /**
     * Build "WHERE <user in this company> AND DATE(col) BETWEEN from AND to"
     * from query params. Logs are always limited to the current company.
     */
    private static function dateWhere(Request $request, string $col, string $userCol): array
    {
        $from = self::param($request, 'from');
        $to   = self::param($request, 'to');
        $where = [Tenant::owns($userCol)]; $params = [];
        if ($from) { $where[] = "DATE($col) >= ?"; $params[] = $from; }
        if ($to)   { $where[] = "DATE($col) <= ?"; $params[] = $to; }
        return [$where ? 'WHERE ' . implode(' AND ', $where) : '', $params];
    }

    private static function param(Request $request, string $key): ?string
    {
        $v = $request->query[$key] ?? $request->input($key);
        $v = is_string($v) ? trim($v) : null;
        return $v !== '' ? $v : null;
    }

    private static function rangeNote(Request $request): string
    {
        $from = self::param($request, 'from');
        $to   = self::param($request, 'to');
        if ($from || $to) return 'range ' . ($from ?: 'start') . ' → ' . ($to ?: 'now');
        return 'all records';
    }
}
