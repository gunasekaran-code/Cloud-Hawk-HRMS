<?php
/**
 * Phase 31 migration — multi-company (SaaS) support.
 *
 *   companies            : one row per customer company.
 *   users.company_id     : the company a user belongs to (NULL = platform Super Admin).
 *   <table>.company_id   : company-level data (departments, shifts, holidays,
 *                          settings, geofences, leave types, assets, ...).
 *   roles                : 1 Company Admin · 2 HR · 3 Employee · 4 Super Admin (platform).
 *
 * Everything that already exists is moved into company #1 (the current
 * company), so the running install keeps working unchanged.
 *
 * Idempotent. Run:
 *   php database/phase31.php                       (creates platform@geoattend.test)
 *   php database/phase31.php <email> <password>    (platform Super Admin login of your choice)
 */
declare(strict_types=1);

require dirname(__DIR__) . '/config/bootstrap.php';

use App\Core\Database;

$pdo = Database::connection();
$db  = (string)$pdo->query('SELECT DATABASE()')->fetchColumn();

$hasTable = fn(string $t): bool => (int)Database::scalar(
    'SELECT COUNT(*) FROM information_schema.TABLES WHERE TABLE_SCHEMA = ? AND TABLE_NAME = ?', [$db, $t]) > 0;
$hasColumn = fn(string $t, string $c): bool => (int)Database::scalar(
    'SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = ? AND TABLE_NAME = ? AND COLUMN_NAME = ?',
    [$db, $t, $c]) > 0;
$hasIndex = fn(string $t, string $i): bool => (int)Database::scalar(
    'SELECT COUNT(*) FROM information_schema.STATISTICS WHERE TABLE_SCHEMA = ? AND TABLE_NAME = ? AND INDEX_NAME = ?',
    [$db, $t, $i]) > 0;
$hasFk = fn(string $t, string $fk): bool => (int)Database::scalar(
    'SELECT COUNT(*) FROM information_schema.TABLE_CONSTRAINTS
     WHERE TABLE_SCHEMA = ? AND TABLE_NAME = ? AND CONSTRAINT_NAME = ? AND CONSTRAINT_TYPE = "FOREIGN KEY"',
    [$db, $t, $fk]) > 0;

/* ---- 1. companies ---- */
if (!$hasTable('companies')) {
    echo "  + companies table\n";
    $pdo->exec(
        "CREATE TABLE companies (
            id            INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
            name          VARCHAR(150) NOT NULL,
            code          VARCHAR(10)  NOT NULL,
            contact_email VARCHAR(150) NULL,
            phone         VARCHAR(20)  NULL,
            address       VARCHAR(255) NULL,
            max_employees INT UNSIGNED NULL,
            status        ENUM('active','suspended') NOT NULL DEFAULT 'active',
            created_at    TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            updated_at    TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
            UNIQUE KEY uq_companies_code (code)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci"
    );
}
if (!(int)Database::scalar('SELECT COUNT(*) FROM companies')) {
    $name = $hasColumn('settings', 'key_name')
        ? (string)(Database::scalar("SELECT value FROM settings WHERE key_name = 'company_name' LIMIT 1") ?: 'CloudHawk')
        : 'CloudHawk';
    Database::run("INSERT INTO companies (id, name, code, status) VALUES (1, ?, 'CLHK', 'active')", [$name]);
    echo "  + company #1 '{$name}' (code CLHK) for the existing data\n";
}

/* ---- 2. roles ---- */
Database::run("UPDATE roles SET name = 'Company Admin', description = 'Runs one company: HR, employees, settings, approvals' WHERE id = 1");
Database::run("UPDATE roles SET name = 'HR', description = 'Manage employees, attendance, leaves, reports' WHERE id = 2");
Database::run(
    "INSERT INTO roles (id, name, slug, description) VALUES (4, 'Super Admin', 'platform_admin', 'Platform owner: creates and manages every company')
     ON DUPLICATE KEY UPDATE name = VALUES(name), slug = VALUES(slug), description = VALUES(description)"
);
echo "  roles: 1 Company Admin, 2 HR, 3 Employee, 4 Super Admin (platform)\n";

/* ---- 3. company_id on users + company-level tables ---- */
$tables = [
    'users', 'departments', 'designations', 'shifts', 'leave_types', 'holidays', 'geofences',
    'settings', 'announcements', 'assets', 'clients', 'purchases', 'job_openings', 'candidates',
    'chat_groups', 'meetings', 'monthly_targets', 'change_requests',
];
foreach ($tables as $t) {
    if (!$hasTable($t)) {
        echo "  ! table {$t} missing — skipped\n";
        continue;
    }
    if (!$hasColumn($t, 'company_id')) {
        $pdo->exec("ALTER TABLE `{$t}` ADD COLUMN company_id INT UNSIGNED NULL AFTER " . ($t === 'settings' ? 'key_name' : 'id'));
        echo "  + {$t}.company_id\n";
    }
    // The platform Super Admin is the only row allowed without a company.
    $pdo->exec("UPDATE `{$t}` SET company_id = 1 WHERE company_id IS NULL"
        . ($t === 'users' ? ' AND role_id <> 4' : ''));
    if ($t !== 'users') {
        $pdo->exec("ALTER TABLE `{$t}` MODIFY company_id INT UNSIGNED NOT NULL");
    }
    if (!$hasIndex($t, "idx_{$t}_company") && $t !== 'settings') {
        $pdo->exec("ALTER TABLE `{$t}` ADD INDEX idx_{$t}_company (company_id)");
    }
    $fk = "fk_{$t}_company";
    if (!$hasFk($t, $fk)) {
        $pdo->exec("ALTER TABLE `{$t}` ADD CONSTRAINT {$fk} FOREIGN KEY (company_id)
                    REFERENCES companies (id) ON DELETE CASCADE ON UPDATE CASCADE");
    }
}

/* ---- 4. uniqueness becomes per company ---- */
$perCompanyUnique = [
    // table => [old index, new index, columns]
    ['users',           'uq_users_empcode',     'uq_users_company_empcode', 'company_id, employee_code'],
    ['departments',     'uq_departments_name',  'uq_departments_company_name', 'company_id, name'],
    ['leave_types',     'uq_leave_types_name',  'uq_leave_types_company_name', 'company_id, name'],
    ['shifts',          'uq_shifts_name',       'uq_shifts_company_name', 'company_id, name'],
    ['holidays',        'uq_holiday_date',      'uq_holidays_company_date', 'company_id, holiday_date'],
    ['assets',          'uniq_asset_tag',       'uq_assets_company_tag', 'company_id, asset_tag'],
    ['monthly_targets', 'uniq_year_month',      'uq_targets_company_month', 'company_id, year, month'],
];
foreach ($perCompanyUnique as [$t, $old, $new, $cols]) {
    if (!$hasTable($t)) continue;
    if (!$hasIndex($t, $new)) {
        $pdo->exec("ALTER TABLE `{$t}` ADD UNIQUE KEY {$new} ({$cols})");
        echo "  + {$t} unique ({$cols})\n";
    }
    if ($hasIndex($t, $old)) {
        $pdo->exec("ALTER TABLE `{$t}` DROP INDEX {$old}");
    }
}
// settings: one value per key per company.
$pk = array_column(Database::fetchAll(
    "SELECT COLUMN_NAME FROM information_schema.KEY_COLUMN_USAGE
     WHERE TABLE_SCHEMA = ? AND TABLE_NAME = 'settings' AND CONSTRAINT_NAME = 'PRIMARY' ORDER BY ORDINAL_POSITION", [$db]),
    'COLUMN_NAME');
if ($pk !== ['company_id', 'key_name']) {
    $pdo->exec('ALTER TABLE settings DROP PRIMARY KEY, ADD PRIMARY KEY (company_id, key_name)');
    echo "  settings primary key -> (company_id, key_name)\n";
}

/* ---- 5. support sessions: the platform Super Admin opening a company as its admin ---- */
if (!$hasColumn('user_sessions', 'impersonated_by')) {
    $pdo->exec('ALTER TABLE user_sessions ADD COLUMN impersonated_by INT UNSIGNED NULL AFTER user_id');
    echo "  + user_sessions.impersonated_by\n";
}

/* ---- 6. platform Super Admin login ---- */
$email = strtolower(trim((string)($argv[1] ?? 'platform@geoattend.test')));
$pass  = (string)($argv[2] ?? '');
$existing = Database::fetch('SELECT id FROM users WHERE role_id = 4 LIMIT 1');
if ($existing) {
    echo "  platform Super Admin already exists (user #{$existing['id']})\n";
} elseif (Database::fetch('SELECT id FROM users WHERE email = ?', [$email])) {
    echo "  ! {$email} is already used by a company user — re-run with another email\n";
} else {
    $generated = $pass === '';
    if ($generated) {
        $pass = 'Super@' . random_int(100000, 999999);
    }
    Database::run(
        "INSERT INTO users (company_id, employee_code, full_name, email, password_hash, role_id, status,
                            must_change_password, qr_token)
         VALUES (NULL, 'PLATFORM-001', 'Platform Super Admin', ?, ?, 4, 'active', ?, ?)",
        [$email, password_hash($pass, PASSWORD_BCRYPT), $generated ? 1 : 0, bin2hex(random_bytes(16))]
    );
    echo "  + platform Super Admin: {$email} / {$pass}" . ($generated ? '  (change it after first login)' : '') . "\n";
}

echo "Phase 31 done.\n";
