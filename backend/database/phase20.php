<?php
/**
 * Phase 20 migration — group chat photo/avatar.
 * Idempotent. Run:  php database/phase20.php
 */
declare(strict_types=1);

require dirname(__DIR__) . '/config/bootstrap.php';

use App\Core\Database;

$pdo = Database::connection();
$db = $pdo->query('SELECT DATABASE()')->fetchColumn();
$exists = (int)$pdo->query(
    "SELECT COUNT(*) FROM information_schema.COLUMNS
     WHERE TABLE_SCHEMA = " . $pdo->quote($db) . " AND TABLE_NAME = 'chat_groups' AND COLUMN_NAME = 'photo'"
)->fetchColumn();

if ($exists) {
    echo "chat_groups.photo already exists\n";
} else {
    echo "+ chat_groups.photo\n";
    try { $pdo->exec("ALTER TABLE `chat_groups` ADD COLUMN `photo` VARCHAR(255) NULL AFTER `name`"); echo "  OK\n"; }
    catch (\PDOException $e) { echo "  err: " . substr($e->getMessage(), 0, 90) . "\n"; }
}
echo "Done.\n";
