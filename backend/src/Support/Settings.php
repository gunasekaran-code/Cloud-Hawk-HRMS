<?php

declare(strict_types=1);

namespace App\Support;

use App\Core\Database;

/**
 * Cached access to the `settings` key/value table. Settings are per company
 * (settings.company_id); with no company in context nothing is loaded and
 * every get() falls back to its default.
 */
final class Settings
{
    /** Defaults a new company starts with (see PlatformController::store). */
    public const DEFAULTS = [
        'full_day_minutes'       => '480',
        'half_day_minutes'       => '240',
        'geofence_enabled'       => '0',
        'ip_allowlist'           => '',
        'late_grace_minutes'     => '15',
        'lates_per_deduction'    => '3',
        'network_guard_enabled'  => '0',
        'overtime_min_minutes'   => '30',
        'overtime_rate_per_hour' => '0',
        'session_timeout_hours'  => '5',
        'trusted_proxies'        => '',
        'work_end_time'          => '18:30',
        'work_start_time'        => '09:30',
    ];

    private static ?array $cache = null;
    private static ?int $cacheFor = null;

    private static function load(): array
    {
        $cid = Tenant::id();
        if (self::$cache === null || self::$cacheFor !== $cid) {
            self::$cache = [];
            self::$cacheFor = $cid;
            if ($cid !== null) {
                foreach (Database::fetchAll('SELECT key_name, value FROM settings WHERE company_id = ?', [$cid]) as $row) {
                    self::$cache[$row['key_name']] = $row['value'];
                }
            }
        }
        return self::$cache;
    }

    /** Drop the cache (the company in context changed). */
    public static function flush(): void
    {
        self::$cache = null;
        self::$cacheFor = null;
    }

    public static function get(string $key, ?string $default = null): ?string
    {
        return self::load()[$key] ?? $default;
    }

    public static function all(): array
    {
        return self::load();
    }

    public static function set(string $key, string $value): void
    {
        $cid = Tenant::require();
        Database::run(
            'INSERT INTO settings (company_id, key_name, value) VALUES (?,?,?)
             ON DUPLICATE KEY UPDATE value = VALUES(value)',
            [$cid, $key, $value]
        );
        self::load();
        self::$cache[$key] = $value;
    }
}
