<?php
/**
 * Phase 27 migration — monthly office (revenue) targets.
 *   monthly_targets: one target amount per year+month, managed by admins.
 * Idempotent. Run:  php database/phase27.php
 */
declare(strict_types=1);

require dirname(__DIR__) . '/config/bootstrap.php';

use App\Core\Database;

$pdo = Database::connection();
$db  = $pdo->query('SELECT DATABASE()')->fetchColumn();

$hasTable = (int)$pdo->query(
    "SELECT COUNT(*) FROM information_schema.TABLES
     WHERE TABLE_SCHEMA = " . $pdo->quote($db) . " AND TABLE_NAME = 'monthly_targets'"
)->fetchColumn();

if ($hasTable) {
    echo "  monthly_targets table exists\n";
} else {
    echo "  + monthly_targets table\n";
    $pdo->exec(
        "CREATE TABLE monthly_targets (
            id            BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
            year          SMALLINT UNSIGNED NOT NULL,
            month         TINYINT UNSIGNED NOT NULL,
            target_amount DECIMAL(14,2) NOT NULL DEFAULT 0,
            note          VARCHAR(200) NULL,
            created_by    INT UNSIGNED NULL,
            created_at    TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            updated_at    TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
            UNIQUE KEY uniq_year_month (year, month)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4"
    );
    echo "    OK\n";
}

echo "Phase 27 done.\n";
