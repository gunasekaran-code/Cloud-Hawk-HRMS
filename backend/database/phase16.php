<?php
/**
 * Phase 16 migration — Attendance Permissions (short pre-approved exception).
 * An employee requests a short permission (late arrival / early departure /
 * step out) for a time window on a date. Once approved it excuses the
 * lateness at check-in (and clears a late flag if approved afterwards).
 * Idempotent. Run:  php database/phase16.php
 */
declare(strict_types=1);

require dirname(__DIR__) . '/config/bootstrap.php';

use App\Core\Database;

$pdo = Database::connection();
$run = function (string $sql) use ($pdo): void {
    try { $pdo->exec($sql); echo "  OK\n"; }
    catch (\PDOException $e) { echo "  skip/err: " . substr($e->getMessage(), 0, 90) . "\n"; }
};

echo "1) attendance_permissions\n";
$run("CREATE TABLE IF NOT EXISTS `attendance_permissions` (
  `id`              BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `user_id`         INT UNSIGNED NOT NULL,
  `permission_date` DATE NOT NULL,
  `from_time`       TIME NOT NULL,
  `to_time`         TIME NOT NULL,
  `type`            ENUM('late_arrival','early_departure','short_leave') NOT NULL DEFAULT 'short_leave',
  `reason`          VARCHAR(500) NULL,
  `status`          ENUM('pending','approved','rejected') NOT NULL DEFAULT 'pending',
  `reviewed_by`     INT UNSIGNED NULL,
  `reviewed_at`     DATETIME NULL,
  `admin_remarks`   VARCHAR(255) NULL,
  `created_at`      TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`id`),
  KEY `idx_perm_user_date` (`user_id`, `permission_date`),
  KEY `idx_perm_status` (`status`),
  CONSTRAINT `fk_perm_user` FOREIGN KEY (`user_id`) REFERENCES `users` (`id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");

echo "Done.\n";
