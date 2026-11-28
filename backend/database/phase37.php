<?php
/**
 * Phase 37 migration — saved per-month payroll adjustments.
 * Company Admins can override a payslip without changing permanent salary.
 * Idempotent. Run: php database/phase37.php
 */
declare(strict_types=1);

require dirname(__DIR__) . '/config/bootstrap.php';

use App\Core\Database;

$pdo = Database::connection();
$db = (string)$pdo->query('SELECT DATABASE()')->fetchColumn();
$exists = (int)Database::scalar(
    'SELECT COUNT(*) FROM information_schema.TABLES WHERE TABLE_SCHEMA = ? AND TABLE_NAME = ?',
    [$db, 'payroll_overrides']
);
if (!$exists) {
    $pdo->exec('CREATE TABLE payroll_overrides (
        id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
        company_id INT UNSIGNED NOT NULL, user_id INT UNSIGNED NOT NULL, pay_period CHAR(7) NOT NULL,
        salary_override DECIMAL(12,2) NULL, additional_earnings DECIMAL(12,2) NOT NULL DEFAULT 0.00,
        other_deductions DECIMAL(12,2) NOT NULL DEFAULT 0.00, note VARCHAR(500) NULL,
        updated_by INT UNSIGNED NULL, created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
        updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        PRIMARY KEY (id), UNIQUE KEY uq_payroll_override (company_id, user_id, pay_period),
        KEY idx_payroll_override_user (user_id),
        CONSTRAINT fk_payroll_override_company FOREIGN KEY (company_id) REFERENCES companies(id) ON DELETE CASCADE,
        CONSTRAINT fk_payroll_override_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
        CONSTRAINT fk_payroll_override_editor FOREIGN KEY (updated_by) REFERENCES users(id) ON DELETE SET NULL
    ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci');
    echo "  + payroll_overrides\n";
}
echo "Phase 37 done.\n";
