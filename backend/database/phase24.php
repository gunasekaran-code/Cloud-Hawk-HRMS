<?php
/**
 * Phase 24 migration — chat stickers.
 *   • stickers               : reusable sticker images (per-user + global).
 *   • messages.sticker_id    : a message that IS a sticker (renders borderless).
 * Idempotent. Run:  php database/phase24.php
 */
declare(strict_types=1);

require dirname(__DIR__) . '/config/bootstrap.php';

use App\Core\Database;

$pdo = Database::connection();
$db  = $pdo->query('SELECT DATABASE()')->fetchColumn();

$hasTable = function (string $t) use ($pdo, $db): bool {
    return (int)$pdo->query(
        "SELECT COUNT(*) FROM information_schema.TABLES
         WHERE TABLE_SCHEMA = " . $pdo->quote($db) . " AND TABLE_NAME = " . $pdo->quote($t)
    )->fetchColumn() > 0;
};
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

// ---- stickers table ----
if ($hasTable('stickers')) {
    echo "  stickers table exists\n";
} else {
    echo "  + stickers table\n";
    $pdo->exec(
        "CREATE TABLE stickers (
            id         BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
            user_id    INT UNSIGNED NULL,
            name       VARCHAR(80) NULL,
            image_path VARCHAR(255) NOT NULL,
            is_global  TINYINT(1) NOT NULL DEFAULT 0,
            created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            INDEX idx_stickers_user (user_id),
            INDEX idx_stickers_global (is_global),
            CONSTRAINT fk_stickers_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4"
    );
    echo "    OK\n";
}

// ---- messages.sticker_id ----
$addCol('messages', 'sticker_id', 'sticker_id BIGINT UNSIGNED NULL AFTER attachment_mime');

echo "Phase 24 done.\n";
