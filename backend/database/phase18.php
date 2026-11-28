<?php
/**
 * Phase 18 migration — Messaging upgrades:
 *   • Presence (users.last_seen_at) for online/offline.
 *   • Group chats (chat_groups, chat_group_members, chat_group_reads).
 *   • Group + pin support on messages (group_id, is_pinned, pinned_at, pinned_by).
 * Idempotent. Run:  php database/phase18.php
 */
declare(strict_types=1);

require dirname(__DIR__) . '/config/bootstrap.php';

use App\Core\Database;

$pdo = Database::connection();
$run = function (string $sql) use ($pdo): void {
    try { $pdo->exec($sql); echo "  OK\n"; }
    catch (\PDOException $e) { echo "  skip/err: " . substr($e->getMessage(), 0, 90) . "\n"; }
};
$db = $pdo->query('SELECT DATABASE()')->fetchColumn();
$addCol = function (string $table, string $col, string $def) use ($pdo, $db, $run): void {
    $exists = (int)$pdo->query(
        "SELECT COUNT(*) FROM information_schema.COLUMNS
         WHERE TABLE_SCHEMA = " . $pdo->quote($db) . " AND TABLE_NAME = " . $pdo->quote($table) . "
           AND COLUMN_NAME = " . $pdo->quote($col)
    )->fetchColumn();
    if ($exists) { echo "  $table.$col exists\n"; return; }
    echo "  + $table.$col\n";
    $run("ALTER TABLE `$table` ADD COLUMN $def");
};

echo "1) users.last_seen_at (presence)\n";
$addCol('users', 'last_seen_at', '`last_seen_at` DATETIME NULL AFTER `last_login_at`');

echo "2) messages: group_id + pin columns\n";
$addCol('messages', 'group_id', '`group_id` INT UNSIGNED NULL AFTER `recipient_id`');
$addCol('messages', 'is_pinned', '`is_pinned` TINYINT(1) NOT NULL DEFAULT 0 AFTER `read_at`');
$addCol('messages', 'pinned_at', '`pinned_at` DATETIME NULL AFTER `is_pinned`');
$addCol('messages', 'pinned_by', '`pinned_by` INT UNSIGNED NULL AFTER `pinned_at`');
echo "   make recipient_id nullable (group messages have no single recipient)\n";
$run('ALTER TABLE `messages` MODIFY `recipient_id` INT UNSIGNED NULL');
$run('ALTER TABLE `messages` ADD KEY `idx_msg_group` (`group_id`, `id`)');

echo "3) chat_groups\n";
$run("CREATE TABLE IF NOT EXISTS `chat_groups` (
  `id`         INT UNSIGNED NOT NULL AUTO_INCREMENT,
  `name`       VARCHAR(120) NOT NULL,
  `created_by` INT UNSIGNED NOT NULL,
  `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`id`),
  KEY `idx_group_creator` (`created_by`),
  CONSTRAINT `fk_group_creator` FOREIGN KEY (`created_by`) REFERENCES `users` (`id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");

echo "4) chat_group_members\n";
$run("CREATE TABLE IF NOT EXISTS `chat_group_members` (
  `group_id` INT UNSIGNED NOT NULL,
  `user_id`  INT UNSIGNED NOT NULL,
  `joined_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`group_id`, `user_id`),
  KEY `idx_gm_user` (`user_id`),
  CONSTRAINT `fk_gm_group` FOREIGN KEY (`group_id`) REFERENCES `chat_groups` (`id`) ON DELETE CASCADE,
  CONSTRAINT `fk_gm_user` FOREIGN KEY (`user_id`) REFERENCES `users` (`id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");

echo "5) chat_group_reads (per-member read pointer)\n";
$run("CREATE TABLE IF NOT EXISTS `chat_group_reads` (
  `group_id`             INT UNSIGNED NOT NULL,
  `user_id`              INT UNSIGNED NOT NULL,
  `last_read_message_id` BIGINT UNSIGNED NOT NULL DEFAULT 0,
  PRIMARY KEY (`group_id`, `user_id`),
  CONSTRAINT `fk_gr_group` FOREIGN KEY (`group_id`) REFERENCES `chat_groups` (`id`) ON DELETE CASCADE,
  CONSTRAINT `fk_gr_user` FOREIGN KEY (`user_id`) REFERENCES `users` (`id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");

echo "Done.\n";
