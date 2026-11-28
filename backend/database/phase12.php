<?php
/**
 * Phase 12 migration — Network Guard (anti VPN / proxy / IP-mask).
 *
 * Stores, per session, the real connection IP, the browser-detected public IP,
 * and whether a VPN/proxy/IP-masking extension was detected. Adds two settings
 * (master toggle + optional office IP allow-list). Idempotent.
 * Run:  php database/phase12.php
 */
declare(strict_types=1);

require dirname(__DIR__) . '/config/bootstrap.php';

use App\Core\Database;

$pdo = Database::connection();
$run = function (string $sql) use ($pdo): void {
    try { $pdo->exec($sql); echo "  OK\n"; }
    catch (\PDOException $e) { echo "  skip/err: " . substr($e->getMessage(), 0, 90) . "\n"; }
};

/** Add a column only if it does not already exist (portable across MySQL versions). */
$addColumn = function (string $table, string $column, string $definition) use ($pdo, $run): void {
    $exists = (int)Database::scalar(
        'SELECT COUNT(*) FROM information_schema.COLUMNS
         WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ? AND COLUMN_NAME = ?',
        [$table, $column]
    );
    if ($exists) { echo "  $table.$column exists — skip\n"; return; }
    echo "  + $table.$column\n";
    $run("ALTER TABLE `$table` ADD COLUMN $definition");
};

echo "1) attendance_sessions network columns\n";
$addColumn('attendance_sessions', 'client_ip',    '`client_ip` VARCHAR(45) NULL AFTER `ip_address`');
$addColumn('attendance_sessions', 'proxy_flag',   '`proxy_flag` TINYINT(1) NOT NULL DEFAULT 0 AFTER `client_ip`');
$addColumn('attendance_sessions', 'proxy_reason', '`proxy_reason` VARCHAR(255) NULL AFTER `proxy_flag`');

echo "2) attendance (daily) network columns\n";
$addColumn('attendance', 'client_ip',  '`client_ip` VARCHAR(45) NULL AFTER `ip_address`');
$addColumn('attendance', 'proxy_flag', '`proxy_flag` TINYINT(1) NOT NULL DEFAULT 0 AFTER `client_ip`');

echo "3) default settings\n";
$pdo->prepare(
    'INSERT IGNORE INTO settings (key_name, value) VALUES (?,?)'
)->execute(['network_guard_enabled', '0']);
echo "  network_guard_enabled\n";
$pdo->prepare(
    'INSERT IGNORE INTO settings (key_name, value) VALUES (?,?)'
)->execute(['ip_allowlist', '']);
echo "  ip_allowlist\n";
$pdo->prepare(
    'INSERT IGNORE INTO settings (key_name, value) VALUES (?,?)'
)->execute(['trusted_proxies', '']);
echo "  trusted_proxies\n";

echo "Done.\n";
