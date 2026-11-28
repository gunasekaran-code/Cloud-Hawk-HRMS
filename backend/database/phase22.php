<?php
/**
 * Phase 22 migration — HR letter approval + digital signature.
 * HR-issued letters start 'pending' and need Super Admin approval; on approval
 * the approver's digital signature (name + verification hash) is stamped.
 * Idempotent. Run:  php database/phase22.php
 */
declare(strict_types=1);

require dirname(__DIR__) . '/config/bootstrap.php';

use App\Core\Database;

$pdo = Database::connection();
$db = $pdo->query('SELECT DATABASE()')->fetchColumn();
$addCol = function (string $col, string $def) use ($pdo, $db): void {
    $exists = (int)$pdo->query(
        "SELECT COUNT(*) FROM information_schema.COLUMNS
         WHERE TABLE_SCHEMA = " . $pdo->quote($db) . " AND TABLE_NAME = 'hr_letters' AND COLUMN_NAME = " . $pdo->quote($col)
    )->fetchColumn();
    if ($exists) { echo "  hr_letters.$col exists\n"; return; }
    echo "  + hr_letters.$col\n";
    try { $pdo->exec("ALTER TABLE `hr_letters` ADD COLUMN $def"); echo "    OK\n"; }
    catch (\PDOException $e) { echo "    err: " . substr($e->getMessage(), 0, 90) . "\n"; }
};

echo "hr_letters approval + signature columns\n";
$addCol('status',         "`status` ENUM('pending','approved','rejected') NOT NULL DEFAULT 'pending' AFTER `body`");
$addCol('approved_by',    "`approved_by` INT UNSIGNED NULL AFTER `status`");
$addCol('approved_at',    "`approved_at` DATETIME NULL AFTER `approved_by`");
$addCol('signature',      "`signature` VARCHAR(180) NULL AFTER `approved_at`");
$addCol('signature_hash', "`signature_hash` VARCHAR(64) NULL AFTER `signature`");
$addCol('review_note',    "`review_note` VARCHAR(255) NULL AFTER `signature_hash`");

// Existing letters are considered already approved (legacy) so nothing breaks.
Database::run("UPDATE hr_letters SET status = 'approved' WHERE status = 'pending' AND approved_by IS NULL AND created_at < NOW()");
echo "Done.\n";
