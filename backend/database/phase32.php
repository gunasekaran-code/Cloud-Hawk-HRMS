<?php
/**
 * Phase 32 migration — licences + free trial.
 *   companies.plan / license_starts_at / license_expires_at : the current licence
 *   companies.signup_ip : set for self-registered companies (signup rate limit)
 *   licenses            : history of every licence issued (key, period, users, amount)
 *
 * Companies that existed before licensing (the original company) get a
 * Lifetime licence, so nothing that already works is locked.
 * Idempotent. Run:  php database/phase32.php   (after phase31.php)
 */
declare(strict_types=1);

require dirname(__DIR__) . '/config/bootstrap.php';

use App\Core\Database;
use App\Support\License;

$pdo = Database::connection();
$db  = (string)$pdo->query('SELECT DATABASE()')->fetchColumn();
$hasColumn = fn(string $t, string $c): bool => (int)Database::scalar(
    'SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = ? AND TABLE_NAME = ? AND COLUMN_NAME = ?',
    [$db, $t, $c]) > 0;
$hasTable = fn(string $t): bool => (int)Database::scalar(
    'SELECT COUNT(*) FROM information_schema.TABLES WHERE TABLE_SCHEMA = ? AND TABLE_NAME = ?', [$db, $t]) > 0;

$cols = [
    'plan'               => "VARCHAR(20) NOT NULL DEFAULT 'lifetime' AFTER max_employees",
    'license_starts_at'  => 'DATETIME NULL AFTER plan',
    'license_expires_at' => 'DATETIME NULL AFTER license_starts_at',
    'signup_ip'          => 'VARCHAR(45) NULL AFTER status',
];
foreach ($cols as $c => $def) {
    if (!$hasColumn('companies', $c)) {
        $pdo->exec("ALTER TABLE companies ADD COLUMN {$c} {$def}");
        echo "  + companies.{$c}\n";
    }
}

if (!$hasTable('licenses')) {
    $pdo->exec(
        "CREATE TABLE licenses (
            id            INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
            company_id    INT UNSIGNED NOT NULL,
            plan          VARCHAR(20)  NOT NULL,
            license_key   VARCHAR(40)  NOT NULL,
            starts_at     DATETIME     NOT NULL,
            expires_at    DATETIME     NULL,
            max_employees INT UNSIGNED NULL,
            amount        DECIMAL(12,2) NULL,
            note          VARCHAR(255) NULL,
            created_by    INT UNSIGNED NULL,
            created_at    TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            UNIQUE KEY uq_licenses_key (license_key),
            KEY idx_licenses_company (company_id),
            CONSTRAINT fk_licenses_company FOREIGN KEY (company_id) REFERENCES companies (id) ON DELETE CASCADE
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci"
    );
    echo "  + licenses table\n";
}

// Every company without a licence record gets one matching its current plan:
// existing companies keep working (Lifetime).
foreach (Database::fetchAll('SELECT c.* FROM companies c WHERE NOT EXISTS (SELECT 1 FROM licenses l WHERE l.company_id = c.id)') as $c) {
    $starts = $c['license_starts_at'] ?: $c['created_at'];
    Database::run(
        'INSERT INTO licenses (company_id, plan, license_key, starts_at, expires_at, max_employees, note)
         VALUES (?,?,?,?,?,?,?)',
        [$c['id'], $c['plan'], License::newKey(), $starts, $c['license_expires_at'], $c['max_employees'],
         'Licence on record when licensing was introduced']
    );
    Database::run('UPDATE companies SET license_starts_at = ? WHERE id = ?', [$starts, $c['id']]);
    echo "  + licence record for company #{$c['id']} ({$c['plan']})\n";
}

echo "Phase 32 done.\n";
