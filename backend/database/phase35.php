<?php
/**
 * Phase 35 migration — deleting a subscriber company.
 *   companies.status gains 'deleted' (+ deleted_at, deleted_by): the company
 *   and all its users are locked out for good; its payments / licences stay
 *   in the history.
 * Idempotent. Run:  php database/phase35.php   (after phase34.php)
 */
declare(strict_types=1);

require dirname(__DIR__) . '/config/bootstrap.php';

use App\Core\Database;

$pdo = Database::connection();
$db  = (string)$pdo->query('SELECT DATABASE()')->fetchColumn();
$col = Database::fetch(
    "SELECT COLUMN_TYPE FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = ? AND TABLE_NAME = 'companies' AND COLUMN_NAME = 'status'", [$db]);
if ($col && !str_contains((string)$col['COLUMN_TYPE'], "'deleted'")) {
    $pdo->exec("ALTER TABLE companies MODIFY status ENUM('active','suspended','deleted') NOT NULL DEFAULT 'active'");
    echo "  companies.status + 'deleted'\n";
}
foreach (['deleted_at' => 'DATETIME NULL AFTER status', 'deleted_by' => 'INT UNSIGNED NULL AFTER deleted_at'] as $c => $def) {
    $has = (int)Database::scalar('SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = ? AND TABLE_NAME = ? AND COLUMN_NAME = ?',
        [$db, 'companies', $c]);
    if (!$has) {
        $pdo->exec("ALTER TABLE companies ADD COLUMN {$c} {$def}");
        echo "  + companies.{$c}\n";
    }
}
echo "Phase 35 done.\n";
