<?php
/**
 * Phase 33 migration — managed plans + plan requests.
 *   plans         : the price list (name, length, price, user limit, features) —
 *                   edited by the Super Admin / CloudHawk admin.
 *   plan_requests : a company asks for a plan ("Choose plan"); CloudHawk
 *                   approves it by issuing the licence.
 * Idempotent. Run:  php database/phase33.php   (after phase32.php)
 */
declare(strict_types=1);

require dirname(__DIR__) . '/config/bootstrap.php';

use App\Core\Database;

$pdo = Database::connection();
$db  = (string)$pdo->query('SELECT DATABASE()')->fetchColumn();
$hasTable = fn(string $t): bool => (int)Database::scalar(
    'SELECT COUNT(*) FROM information_schema.TABLES WHERE TABLE_SCHEMA = ? AND TABLE_NAME = ?', [$db, $t]) > 0;

if (!$hasTable('plans')) {
    $pdo->exec(
        "CREATE TABLE plans (
            id            INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
            plan_key      VARCHAR(20)  NOT NULL,
            name          VARCHAR(60)  NOT NULL,
            duration_days INT UNSIGNED NULL,
            price         DECIMAL(12,2) NOT NULL DEFAULT 0,
            max_employees INT UNSIGNED NULL,
            features      TEXT NULL,
            highlight     TINYINT(1) NOT NULL DEFAULT 0,
            is_active     TINYINT(1) NOT NULL DEFAULT 1,
            sort_order    INT NOT NULL DEFAULT 0,
            created_at    TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            updated_at    TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
            UNIQUE KEY uq_plans_key (plan_key)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci"
    );
    echo "  + plans table\n";
    $f = "GPS + selfie attendance\nLeave, holidays & payroll\nReports & approvals";
    $seed = [
        ['trial', 'Free Trial', 7, 0, null, "All features for 7 days\nNo card needed", 0, 0],
        ['monthly', 'Monthly', 30, 999, 25, $f, 0, 1],
        ['quarterly', 'Quarterly', 90, 2699, 50, $f, 0, 2],
        ['half_yearly', 'Half-yearly', 180, 4999, 100, $f, 0, 3],
        ['yearly', 'Yearly', 365, 8999, null, $f . "\nUnlimited users\nPriority support", 1, 4],
        ['lifetime', 'Lifetime', null, 49999, null, $f . "\nUnlimited users\nOne-time payment", 0, 5],
    ];
    foreach ($seed as [$k, $n, $d, $p, $m, $feat, $hl, $so]) {
        Database::run('INSERT INTO plans (plan_key, name, duration_days, price, max_employees, features, highlight, sort_order)
                       VALUES (?,?,?,?,?,?,?,?)', [$k, $n, $d, $p, $m, $feat, $hl, $so]);
    }
    echo "  + 6 starter plans (edit prices in Licence Management → Plans)\n";
}

if (!$hasTable('plan_requests')) {
    $pdo->exec(
        "CREATE TABLE plan_requests (
            id           INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
            company_id   INT UNSIGNED NOT NULL,
            plan_key     VARCHAR(20)  NOT NULL,
            requested_by INT UNSIGNED NULL,
            note         VARCHAR(255) NULL,
            status       ENUM('pending','approved','rejected','cancelled') NOT NULL DEFAULT 'pending',
            reviewed_by  INT UNSIGNED NULL,
            reviewed_at  DATETIME NULL,
            review_note  VARCHAR(255) NULL,
            created_at   TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            KEY idx_plan_requests_company (company_id, status),
            CONSTRAINT fk_plan_requests_company FOREIGN KEY (company_id) REFERENCES companies (id) ON DELETE CASCADE
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci"
    );
    echo "  + plan_requests table\n";
}

echo "Phase 33 done.\n";
