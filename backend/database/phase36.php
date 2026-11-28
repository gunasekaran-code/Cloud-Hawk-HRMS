<?php
/**
 * Phase 36 migration — two-step password reset (verify OTP, then set password).
 *   password_resets.attempts counts wrong OTP entries; after 5 the OTP is dead
 *   and a new one must be requested, so the 6-digit code cannot be guessed.
 * Idempotent. Run:  php database/phase36.php   (after phase35.php)
 */
declare(strict_types=1);

require dirname(__DIR__) . '/config/bootstrap.php';

use App\Core\Database;

$pdo = Database::connection();
$db  = (string)$pdo->query('SELECT DATABASE()')->fetchColumn();
$has = (int)Database::scalar('SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = ? AND TABLE_NAME = ? AND COLUMN_NAME = ?',
    [$db, 'password_resets', 'attempts']);
if (!$has) {
    $pdo->exec('ALTER TABLE password_resets ADD COLUMN attempts TINYINT UNSIGNED NOT NULL DEFAULT 0 AFTER used');
    echo "  + password_resets.attempts\n";
}
echo "Phase 36 done.\n";
