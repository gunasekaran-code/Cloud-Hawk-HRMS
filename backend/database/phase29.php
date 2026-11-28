<?php
/**
 * Phase 29 migration — monthly target update history / log.
 *   monthly_target_updates: one row every time the achieved amount is changed
 *   (who, when, new achieved value, delta vs previous, optional note).
 * Idempotent. Run:  php database/phase29.php
 */
declare(strict_types=1);

require dirname(__DIR__) . '/config/bootstrap.php';

use App\Core\Database;

$pdo = Database::connection();
$db  = $pdo->query('SELECT DATABASE()')->fetchColumn();

$hasTable = (int)$pdo->query(
    "SELECT COUNT(*) FROM information_schema.TABLES
     WHERE TABLE_SCHEMA = " . $pdo->quote($db) . " AND TABLE_NAME = 'monthly_target_updates'"
)->fetchColumn();

if ($hasTable) {
    echo "  monthly_target_updates table exists\n";
} else {
    echo "  + monthly_target_updates table\n";
    $pdo->exec(
        "CREATE TABLE monthly_target_updates (
            id              BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
            target_id       BIGINT UNSIGNED NOT NULL,
            achieved_amount DECIMAL(14,2) NOT NULL DEFAULT 0,
            delta           DECIMAL(14,2) NOT NULL DEFAULT 0,
            note            VARCHAR(200) NULL,
            updated_by      INT UNSIGNED NULL,
            created_at      TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            INDEX idx_target (target_id),
            CONSTRAINT fk_mtu_target FOREIGN KEY (target_id)
                REFERENCES monthly_targets(id) ON DELETE CASCADE
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4"
    );
    echo "    OK\n";
}

echo "Phase 29 done.\n";
