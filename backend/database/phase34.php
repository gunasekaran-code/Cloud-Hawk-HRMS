<?php
/**
 * Phase 34 migration — plan payments.
 *   plan_requests: payer_name, payer_phone, transaction_id, proof_path, amount
 *                  (the payment a company submits when it chooses a plan)
 *   platform_settings: CloudHawk-wide key/values (payment QR, UPI id, payee …)
 * Idempotent. Run:  php database/phase34.php   (after phase33.php)
 */
declare(strict_types=1);

require dirname(__DIR__) . '/config/bootstrap.php';

use App\Core\Database;

$pdo = Database::connection();
$db  = (string)$pdo->query('SELECT DATABASE()')->fetchColumn();
$hasColumn = fn(string $t, string $c): bool => (int)Database::scalar(
    'SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = ? AND TABLE_NAME = ? AND COLUMN_NAME = ?',
    [$db, $t, $c]) > 0;
$hasTable = fn(string $t): bool => (int)Database::scalar(
    'SELECT COUNT(*) FROM information_schema.TABLES WHERE TABLE_SCHEMA = ? AND TABLE_NAME = ?', [$db, $t]) > 0;

$cols = [
    'payer_name'     => 'VARCHAR(150) NULL AFTER note',
    'payer_phone'    => 'VARCHAR(20) NULL AFTER payer_name',
    'transaction_id' => 'VARCHAR(80) NULL AFTER payer_phone',
    'proof_path'     => 'VARCHAR(255) NULL AFTER transaction_id',
    'amount'         => 'DECIMAL(12,2) NULL AFTER proof_path',
];
foreach ($cols as $c => $def) {
    if (!$hasColumn('plan_requests', $c)) {
        $pdo->exec("ALTER TABLE plan_requests ADD COLUMN {$c} {$def}");
        echo "  + plan_requests.{$c}\n";
    }
}

if (!$hasTable('platform_settings')) {
    $pdo->exec(
        "CREATE TABLE platform_settings (
            key_name   VARCHAR(60) NOT NULL PRIMARY KEY,
            value      TEXT NULL,
            updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci"
    );
    foreach ([
        'payment_payee_name'   => 'CloudHawk',
        'payment_upi_id'       => '',
        'payment_qr'           => '',
        'payment_instructions' => 'Scan the QR with any UPI app (GPay, PhonePe, Paytm), pay the plan amount, then enter the transaction ID and upload the payment screenshot.',
        'payment_notify_email' => (string)env('MAIL_FROM', ''),
    ] as $k => $v) {
        Database::run('INSERT INTO platform_settings (key_name, value) VALUES (?,?)', [$k, $v]);
    }
    echo "  + platform_settings (upload the payment QR in Subscription → Plans & pricing)\n";
}

echo "Phase 34 done.\n";
