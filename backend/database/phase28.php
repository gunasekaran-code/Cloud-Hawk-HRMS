<?php
/**
 * Phase 28 migration — achieved amount on monthly targets.
 *   monthly_targets.achieved_amount : revenue achieved so far (admin updates it).
 * Idempotent. Run:  php database/phase28.php
 */
declare(strict_types=1);

require dirname(__DIR__) . '/config/bootstrap.php';

use App\Core\Database;

$pdo = Database::connection();
$db  = $pdo->query('SELECT DATABASE()')->fetchColumn();

$exists = (int)$pdo->query(
    "SELECT COUNT(*) FROM information_schema.COLUMNS
     WHERE TABLE_SCHEMA = " . $pdo->quote($db) . " AND TABLE_NAME = 'monthly_targets'
       AND COLUMN_NAME = 'achieved_amount'"
)->fetchColumn();

if ($exists) {
    echo "  monthly_targets.achieved_amount exists\n";
} else {
    echo "  + monthly_targets.achieved_amount\n";
    $pdo->exec("ALTER TABLE monthly_targets ADD COLUMN achieved_amount DECIMAL(14,2) NOT NULL DEFAULT 0 AFTER target_amount");
    echo "    OK\n";
}

echo "Phase 28 done.\n";
