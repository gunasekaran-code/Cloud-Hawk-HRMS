<?php
/**
 * Phase 15 migration — Change Requests (Super-Admin approval workflow).
 * HR (admin role) edits to org/master data (employees, departments,
 * designations, shifts, leave types, holidays) are queued here as pending
 * requests; only a Super Admin can approve (apply) or reject them.
 * Idempotent. Run:  php database/phase15.php
 */
declare(strict_types=1);

require dirname(__DIR__) . '/config/bootstrap.php';

use App\Core\Database;

$pdo = Database::connection();
$run = function (string $sql) use ($pdo): void {
    try { $pdo->exec($sql); echo "  OK\n"; }
    catch (\PDOException $e) { echo "  skip/err: " . substr($e->getMessage(), 0, 90) . "\n"; }
};

echo "1) change_requests\n";
$run("CREATE TABLE IF NOT EXISTS `change_requests` (
  `id`           BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `requester_id` INT UNSIGNED NOT NULL,
  `entity`       VARCHAR(40) NOT NULL,
  `action`       ENUM('create','update','delete') NOT NULL,
  `target_id`    BIGINT UNSIGNED NULL,
  `payload`      JSON NULL,
  `summary`      VARCHAR(255) NULL,
  `status`       ENUM('pending','approved','rejected') NOT NULL DEFAULT 'pending',
  `reviewed_by`  INT UNSIGNED NULL,
  `reviewed_at`  DATETIME NULL,
  `review_note`  VARCHAR(255) NULL,
  `created_at`   TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`id`),
  KEY `idx_cr_status` (`status`),
  KEY `idx_cr_requester` (`requester_id`),
  CONSTRAINT `fk_cr_requester` FOREIGN KEY (`requester_id`) REFERENCES `users` (`id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");

echo "Done.\n";
