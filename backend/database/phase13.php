<?php
/**
 * Phase 13 migration — Daily Work Plan.
 * At check-in an employee declares the tasks they plan to do today; they tick
 * them off through the day (progress bar) and any unfinished ones show as
 * "pending" at check-out. One row = one planned task for a user on a date.
 * Idempotent. Run:  php database/phase13.php
 */
declare(strict_types=1);

require dirname(__DIR__) . '/config/bootstrap.php';

use App\Core\Database;

$pdo = Database::connection();
$run = function (string $sql) use ($pdo): void {
    try { $pdo->exec($sql); echo "  OK\n"; }
    catch (\PDOException $e) { echo "  skip/err: " . substr($e->getMessage(), 0, 90) . "\n"; }
};

echo "1) daily_plan_items\n";
$run("CREATE TABLE IF NOT EXISTS `daily_plan_items` (
  `id`         BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `user_id`    INT UNSIGNED NOT NULL,
  `plan_date`  DATE NOT NULL,
  `title`      VARCHAR(255) NOT NULL,
  `done`       TINYINT(1) NOT NULL DEFAULT 0,
  `done_at`    DATETIME NULL,
  `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`id`),
  KEY `idx_plan_user_date` (`user_id`, `plan_date`),
  CONSTRAINT `fk_plan_user` FOREIGN KEY (`user_id`) REFERENCES `users` (`id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");

echo "Done.\n";
