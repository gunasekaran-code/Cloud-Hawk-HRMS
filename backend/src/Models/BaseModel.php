<?php

declare(strict_types=1);

namespace App\Models;

use App\Core\Auth;
use App\Core\Database;
use App\Support\Tenant;

/**
 * Generic active-record-lite base. Subclasses set $table and $fillable.
 *
 * Company scoping: a model sets ONE of
 *   $tenantColumn = 'company_id'  — the row belongs to a company directly;
 *   $ownerColumn  = 'user_id'     — the row belongs to a user of a company.
 * find/all/update/delete then only see the current company's rows, and
 * create() stamps company_id, so one company can never read or change
 * another's data by guessing an id.
 */
abstract class BaseModel
{
    protected static string $table = '';
    protected static string $primaryKey = 'id';
    /** @var string[] columns allowed for mass create/update */
    protected static array $fillable = [];
    protected static ?string $tenantColumn = null;
    protected static ?string $ownerColumn = null;

    /**
     * Condition (no leading AND) limiting rows to the current company, or ''
     * when the model is not company-scoped. Override for child tables.
     */
    protected static function scope(): string
    {
        if (static::$tenantColumn === null && static::$ownerColumn === null) {
            return '';
        }
        if (Tenant::id() === null) {
            // Cron (before Tenant::set) and the platform Super Admin work across
            // companies; any other caller without a company sees nothing.
            return (PHP_SAPI === 'cli' || Auth::role() === 'platform_admin') ? '' : '1 = 0';
        }
        return static::$tenantColumn !== null
            ? Tenant::col()
            : Tenant::owns(static::$ownerColumn);
    }

    private static function andScope(): string
    {
        $s = static::scope();
        return $s === '' ? '' : " AND ({$s})";
    }

    public static function find(int|string $id): ?array
    {
        return Database::fetch(
            'SELECT * FROM ' . static::$table . ' WHERE ' . static::$primaryKey . ' = ?' . self::andScope(),
            [$id]
        );
    }

    public static function all(string $orderBy = 'id DESC'): array
    {
        $s = static::scope();
        return Database::fetchAll('SELECT * FROM ' . static::$table
            . ($s === '' ? '' : " WHERE {$s}") . " ORDER BY {$orderBy}");
    }

    public static function create(array $data): int
    {
        $data = static::filterFillable($data);
        if (static::$tenantColumn !== null && !isset($data[static::$tenantColumn]) && Tenant::id() !== null) {
            $data[static::$tenantColumn] = Tenant::id();
        }
        $cols = array_keys($data);
        $place = implode(',', array_fill(0, count($cols), '?'));
        $sql = 'INSERT INTO ' . static::$table . ' (' . implode(',', $cols) . ") VALUES ({$place})";
        return Database::insert($sql, array_values($data));
    }

    public static function update(int|string $id, array $data): void
    {
        $data = static::filterFillable($data);
        unset($data['company_id']); // a row never moves between companies here
        if ($data === []) {
            return;
        }
        $set = implode(',', array_map(fn($c) => "$c = ?", array_keys($data)));
        $sql = 'UPDATE ' . static::$table . " SET {$set} WHERE " . static::$primaryKey . ' = ?' . self::andScope();
        Database::run($sql, [...array_values($data), $id]);
    }

    public static function delete(int|string $id): void
    {
        Database::run(
            'DELETE FROM ' . static::$table . ' WHERE ' . static::$primaryKey . ' = ?' . self::andScope(),
            [$id]
        );
    }

    protected static function filterFillable(array $data): array
    {
        if (static::$fillable === []) {
            return $data;
        }
        $cols = static::$fillable;
        if (static::$tenantColumn !== null) {
            $cols[] = static::$tenantColumn;
        }
        return array_intersect_key($data, array_flip($cols));
    }
}
