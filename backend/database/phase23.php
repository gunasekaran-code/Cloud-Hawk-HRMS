<?php
/**
 * Phase 23 migration — real signatures.
 *   • users.signature_image  : an approver's saved signature (drawn or uploaded).
 *   • hr_letters.signature_image : snapshot of the signature used at approval.
 * Idempotent. Run:  php database/phase23.php
 */
declare(strict_types=1);

require dirname(__DIR__) . '/config/bootstrap.php';

use App\Core\Database;

$pdo = Database::connection();
$db = $pdo->query('SELECT DATABASE()')->fetchColumn();
$addCol = function (string $table, string $col, string $def) use ($pdo, $db): void {
    $exists = (int)$pdo->query(
        "SELECT COUNT(*) FROM information_schema.COLUMNS
         WHERE TABLE_SCHEMA = " . $pdo->quote($db) . " AND TABLE_NAME = " . $pdo->quote($table) . "
           AND COLUMN_NAME = " . $pdo->quote($col)
    )->fetchColumn();
    if ($exists) { echo "  $table.$col exists\n"; return; }
    echo "  + $table.$col\n";
    try { $pdo->exec("ALTER TABLE `$table` ADD COLUMN $def"); echo "    OK\n"; }
    catch (\PDOException $e) { echo "    err: " . substr($e->getMessage(), 0, 90) . "\n"; }
};

$addCol('users', 'signature_image', "`signature_image` VARCHAR(255) NULL AFTER `profile_photo`");
$addCol('hr_letters', 'signature_image', "`signature_image` VARCHAR(255) NULL AFTER `signature`");
echo "Done.\n";
