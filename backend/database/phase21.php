<?php
/**
 * Phase 21 migration — per-employee QR token (public ID-card link).
 * A random opaque token identifies each employee's public card page, so the
 * numeric id is never exposed and cards can't be enumerated.
 * Idempotent. Run:  php database/phase21.php
 */
declare(strict_types=1);

require dirname(__DIR__) . '/config/bootstrap.php';

use App\Core\Database;

$pdo = Database::connection();
$db = $pdo->query('SELECT DATABASE()')->fetchColumn();
$exists = (int)$pdo->query(
    "SELECT COUNT(*) FROM information_schema.COLUMNS
     WHERE TABLE_SCHEMA = " . $pdo->quote($db) . " AND TABLE_NAME = 'users' AND COLUMN_NAME = 'qr_token'"
)->fetchColumn();

if ($exists) {
    echo "users.qr_token already exists\n";
} else {
    echo "+ users.qr_token\n";
    $pdo->exec("ALTER TABLE `users` ADD COLUMN `qr_token` VARCHAR(40) NULL UNIQUE AFTER `employee_code`");
    echo "  OK\n";
}

// Backfill any employee without a token.
$rows = Database::fetchAll('SELECT id FROM users WHERE qr_token IS NULL OR qr_token = ""');
foreach ($rows as $r) {
    Database::run('UPDATE users SET qr_token = ? WHERE id = ?', [bin2hex(random_bytes(16)), $r['id']]);
}
echo 'Backfilled ' . count($rows) . " token(s).\n";
echo "Done.\n";
