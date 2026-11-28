<?php
/**
 * Phase 26 migration — role-based employee codes.
 *   • Super Admin (role 1)        → CLHK-ADM001, CLHK-ADM002, …
 *   • HR/Admin (2) & staff (3, …) → CLHK001, CLHK002, …  (starts at 001)
 * The ADM prefix is for the Super Admin only; HR + employees share one CLHK
 * series. Renumbers existing users in id order. Safe to re-run.
 * Run:  php database/phase26.php
 */
declare(strict_types=1);

require dirname(__DIR__) . '/config/bootstrap.php';

use App\Core\Database;

$admins = Database::fetchAll('SELECT id, employee_code FROM users WHERE role_id = 1 ORDER BY id');
$staff  = Database::fetchAll('SELECT id, employee_code FROM users WHERE role_id <> 1 ORDER BY id');

// 1) Park everyone on a unique temp code so the final renumber can't collide
//    with a code still held by another row.
foreach (array_merge($admins, $staff) as $u) {
    Database::run('UPDATE users SET employee_code = ? WHERE id = ?', ['TMP_' . $u['id'], (int)$u['id']]);
}

// 2) Assign the admin series.
$i = 1;
foreach ($admins as $u) {
    $code = 'CLHK-ADM' . str_pad((string)$i, 3, '0', STR_PAD_LEFT);
    Database::run('UPDATE users SET employee_code = ? WHERE id = ?', [$code, (int)$u['id']]);
    echo "  #{$u['id']}: {$u['employee_code']} -> {$code}\n";
    $i++;
}

// 3) Assign the staff series (starts at CLHK001).
$j = 1;
foreach ($staff as $u) {
    $code = 'CLHK' . str_pad((string)$j, 3, '0', STR_PAD_LEFT);
    Database::run('UPDATE users SET employee_code = ? WHERE id = ?', [$code, (int)$u['id']]);
    echo "  #{$u['id']}: {$u['employee_code']} -> {$code}\n";
    $j++;
}

echo "Phase 26 done. Admins: " . count($admins) . ", staff: " . count($staff) . "\n";
