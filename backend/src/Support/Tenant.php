<?php

declare(strict_types=1);

namespace App\Support;

use App\Core\Auth;
use App\Core\Database;
use App\Core\Response;

/**
 * Multi-company (tenant) context.
 *
 * Every company's admin, HR and employees live in one database; rows are kept
 * apart by `company_id` (company-level tables) or by their owning user
 * (per-user tables, scoped through users.company_id).
 *
 * The current company is the logged-in user's company. The platform Super
 * Admin has none (company_id NULL) and only works through /platform routes.
 * CLI jobs (cron) pick a company explicitly with Tenant::set().
 */
final class Tenant
{
    private static ?int $forced = null;
    private static bool $isForced = false;

    /** Current company id, or null (platform admin / not logged in / CLI before set()). */
    public static function id(): ?int
    {
        if (self::$isForced) {
            return self::$forced;
        }
        $cid = Auth::user()['company_id'] ?? null;
        return $cid !== null ? (int)$cid : null;
    }

    /** Pin the company for this process (cron loops, login, platform tooling). */
    public static function set(?int $companyId): void
    {
        self::$forced = $companyId;
        self::$isForced = true;
        Settings::flush();
    }

    /** The current company id, or halt — company data needs a company. */
    public static function require(): int
    {
        $id = self::id();
        if ($id === null) {
            Response::error('No company selected for this request.', 403);
        }
        return $id;
    }

    /**
     * SQL condition "<alias>.company_id = N" for the current company.
     * N is an int, so the fragment is safe to inline into a query string.
     */
    public static function col(string $alias = ''): string
    {
        return ($alias !== '' ? $alias . '.' : '') . 'company_id = ' . self::require();
    }

    /** SQL condition: the user id in $column belongs to the current company. */
    public static function owns(string $column): string
    {
        return "{$column} IN (SELECT id FROM users WHERE company_id = " . self::require() . ')';
    }

    /** True when the user id belongs to the current company. */
    public static function hasUser(int $userId): bool
    {
        return (int)Database::scalar(
            'SELECT COUNT(*) FROM users WHERE id = ? AND company_id = ?',
            [$userId, self::require()]
        ) > 0;
    }

    /** Halt with 404 unless the user id belongs to the current company. */
    public static function assertUser(int|string|null $userId): void
    {
        if ($userId === null || $userId === '') {
            return;
        }
        if (!self::hasUser((int)$userId)) {
            Response::error('Employee not found.', 404);
        }
    }

    /** Keep only the user ids that belong to the current company. */
    public static function filterUsers(array $ids): array
    {
        $ids = array_values(array_unique(array_filter(array_map('intval', $ids), fn($v) => $v > 0)));
        if ($ids === []) {
            return [];
        }
        $in = implode(',', array_fill(0, count($ids), '?'));
        return array_map('intval', array_column(Database::fetchAll(
            "SELECT id FROM users WHERE company_id = ? AND id IN ({$in})",
            [self::require(), ...$ids]
        ), 'id'));
    }

    /** The current company row (null when there is none). */
    public static function company(): ?array
    {
        $id = self::id();
        return $id === null ? null : Database::fetch('SELECT * FROM companies WHERE id = ?', [$id]);
    }
}
