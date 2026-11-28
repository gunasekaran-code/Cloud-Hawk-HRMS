<?php
/**
 * Phase 14 migration — HR Panel modules.
 *   1. Recruitment   : job_openings, candidates
 *   2. Onboarding    : onboarding_tasks (per-employee checklist)
 *   3. Performance   : appraisals, appraisal_goals
 *   4. HR Letters    : hr_letters
 *   5. Assets        : assets, asset_assignments
 * Idempotent. Run:  php database/phase14.php
 */
declare(strict_types=1);

require dirname(__DIR__) . '/config/bootstrap.php';

use App\Core\Database;

$pdo = Database::connection();
$run = function (string $sql) use ($pdo): void {
    try { $pdo->exec($sql); echo "  OK\n"; }
    catch (\PDOException $e) { echo "  skip/err: " . substr($e->getMessage(), 0, 90) . "\n"; }
};

echo "1) job_openings\n";
$run("CREATE TABLE IF NOT EXISTS `job_openings` (
  `id`              BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `title`           VARCHAR(180) NOT NULL,
  `department_id`   INT UNSIGNED NULL,
  `designation_id`  INT UNSIGNED NULL,
  `employment_type` ENUM('full_time','part_time','contract','intern') NOT NULL DEFAULT 'full_time',
  `location`        VARCHAR(150) NULL,
  `openings`        SMALLINT UNSIGNED NOT NULL DEFAULT 1,
  `description`     TEXT NULL,
  `status`          ENUM('open','on_hold','closed') NOT NULL DEFAULT 'open',
  `created_by`      INT UNSIGNED NULL,
  `created_at`      TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`id`),
  KEY `idx_job_status` (`status`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");

echo "2) candidates\n";
$run("CREATE TABLE IF NOT EXISTS `candidates` (
  `id`             BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `job_opening_id` BIGINT UNSIGNED NULL,
  `name`           VARCHAR(150) NOT NULL,
  `email`          VARCHAR(190) NULL,
  `phone`          VARCHAR(40) NULL,
  `source`         VARCHAR(80) NULL,
  `resume_path`    VARCHAR(255) NULL,
  `stage`          ENUM('applied','screening','interview','offered','hired','rejected') NOT NULL DEFAULT 'applied',
  `rating`         TINYINT NULL,
  `interview_at`   DATETIME NULL,
  `notes`          TEXT NULL,
  `created_at`     TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`id`),
  KEY `idx_cand_stage` (`stage`),
  CONSTRAINT `fk_cand_job` FOREIGN KEY (`job_opening_id`) REFERENCES `job_openings` (`id`) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");

echo "3) onboarding_tasks\n";
$run("CREATE TABLE IF NOT EXISTS `onboarding_tasks` (
  `id`         BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `user_id`    INT UNSIGNED NOT NULL,
  `title`      VARCHAR(200) NOT NULL,
  `category`   VARCHAR(60) NULL,
  `done`       TINYINT(1) NOT NULL DEFAULT 0,
  `done_at`    DATETIME NULL,
  `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`id`),
  KEY `idx_onb_user` (`user_id`),
  CONSTRAINT `fk_onb_user` FOREIGN KEY (`user_id`) REFERENCES `users` (`id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");

echo "4) appraisals\n";
$run("CREATE TABLE IF NOT EXISTS `appraisals` (
  `id`               BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `user_id`          INT UNSIGNED NOT NULL,
  `reviewer_id`      INT UNSIGNED NULL,
  `period`           VARCHAR(40) NOT NULL,
  `status`           ENUM('draft','self_review','manager_review','finalized') NOT NULL DEFAULT 'draft',
  `self_rating`      TINYINT NULL,
  `manager_rating`   TINYINT NULL,
  `overall_rating`   DECIMAL(3,1) NULL,
  `self_comments`    TEXT NULL,
  `strengths`        TEXT NULL,
  `improvements`     TEXT NULL,
  `manager_comments` TEXT NULL,
  `created_by`       INT UNSIGNED NULL,
  `created_at`       TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`id`),
  KEY `idx_appr_user` (`user_id`),
  CONSTRAINT `fk_appr_user` FOREIGN KEY (`user_id`) REFERENCES `users` (`id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");

echo "5) appraisal_goals\n";
$run("CREATE TABLE IF NOT EXISTS `appraisal_goals` (
  `id`           BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `appraisal_id` BIGINT UNSIGNED NOT NULL,
  `title`        VARCHAR(200) NOT NULL,
  `weight`       TINYINT UNSIGNED NULL,
  `progress`     TINYINT UNSIGNED NOT NULL DEFAULT 0,
  `rating`       TINYINT NULL,
  PRIMARY KEY (`id`),
  KEY `idx_goal_appr` (`appraisal_id`),
  CONSTRAINT `fk_goal_appr` FOREIGN KEY (`appraisal_id`) REFERENCES `appraisals` (`id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");

echo "6) hr_letters\n";
$run("CREATE TABLE IF NOT EXISTS `hr_letters` (
  `id`           BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `user_id`      INT UNSIGNED NOT NULL,
  `type`         ENUM('offer','appointment','experience','relieving','salary_certificate','warning','custom') NOT NULL DEFAULT 'custom',
  `reference_no` VARCHAR(60) NULL,
  `subject`      VARCHAR(200) NULL,
  `body`         MEDIUMTEXT NOT NULL,
  `issued_by`    INT UNSIGNED NULL,
  `issued_at`    DATE NULL,
  `created_at`   TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`id`),
  KEY `idx_letter_user` (`user_id`),
  CONSTRAINT `fk_letter_user` FOREIGN KEY (`user_id`) REFERENCES `users` (`id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");

echo "7) assets\n";
$run("CREATE TABLE IF NOT EXISTS `assets` (
  `id`         BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `asset_tag`  VARCHAR(60) NOT NULL,
  `name`       VARCHAR(150) NOT NULL,
  `category`   VARCHAR(60) NULL,
  `serial_no`  VARCHAR(120) NULL,
  `status`     ENUM('available','assigned','maintenance','retired') NOT NULL DEFAULT 'available',
  `notes`      TEXT NULL,
  `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`id`),
  UNIQUE KEY `uniq_asset_tag` (`asset_tag`),
  KEY `idx_asset_status` (`status`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");

echo "8) asset_assignments\n";
$run("CREATE TABLE IF NOT EXISTS `asset_assignments` (
  `id`               BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `asset_id`         BIGINT UNSIGNED NOT NULL,
  `user_id`          INT UNSIGNED NOT NULL,
  `assigned_at`      DATETIME NOT NULL,
  `returned_at`      DATETIME NULL,
  `assign_condition` VARCHAR(120) NULL,
  `notes`            TEXT NULL,
  PRIMARY KEY (`id`),
  KEY `idx_aa_asset` (`asset_id`),
  KEY `idx_aa_user` (`user_id`),
  CONSTRAINT `fk_aa_asset` FOREIGN KEY (`asset_id`) REFERENCES `assets` (`id`) ON DELETE CASCADE,
  CONSTRAINT `fk_aa_user`  FOREIGN KEY (`user_id`)  REFERENCES `users` (`id`)  ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");

echo "Done.\n";
