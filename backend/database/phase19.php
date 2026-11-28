<?php
/**
 * Phase 19 migration — message attachments (documents / images).
 * Idempotent. Run:  php database/phase19.php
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

echo "messages: attachment columns\n";
$addCol('messages', 'attachment_path', "`attachment_path` VARCHAR(255) NULL AFTER `body`");
$addCol('messages', 'attachment_name', "`attachment_name` VARCHAR(255) NULL AFTER `attachment_path`");
$addCol('messages', 'attachment_mime', "`attachment_mime` VARCHAR(100) NULL AFTER `attachment_name`");

echo "Done.\n";
