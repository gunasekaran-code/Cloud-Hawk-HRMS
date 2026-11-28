<?php

declare(strict_types=1);

namespace App\Support;

use App\Core\Database;
use App\Models\User;

/**
 * Creates a company ready to use on day one: starter settings, a General
 * shift, four leave types, its first Company Admin and its licence.
 * Used by the Super Admin console and by public self-registration.
 */
final class CompanyFactory
{
    private const DEFAULT_LEAVE_TYPES = [
        ['Casual Leave', 12], ['Sick Leave', 10], ['Earned Leave', 12], ['Work From Home', null],
    ];

    /**
     * @param array $c     name, code, contact_email?, phone?, address?, max_employees?, signup_ip?
     * @param array $admin full_name, email, password, phone?, must_change_password (bool)
     * @return array [companyId, adminId]
     */
    public static function create(array $c, array $admin, string $plan = 'trial', ?int $createdBy = null,
                                  ?float $amount = null, ?string $customExpiry = null): array
    {
        $pdo = Database::connection();
        $pdo->beginTransaction();
        try {
            $companyId = Database::insert(
                'INSERT INTO companies (name, code, contact_email, phone, address, max_employees, status, signup_ip)
                 VALUES (?,?,?,?,?,?,"active",?)',
                [
                    $c['name'], $c['code'], $c['contact_email'] ?: null, $c['phone'] ?: null,
                    $c['address'] ?: null, $c['max_employees'] ?? null, $c['signup_ip'] ?? null,
                ]
            );
            foreach (Settings::DEFAULTS as $k => $val) {
                Database::run('INSERT INTO settings (company_id, key_name, value) VALUES (?,?,?)', [$companyId, $k, $val]);
            }
            foreach (self::DEFAULT_LEAVE_TYPES as [$lt, $max]) {
                Database::run('INSERT INTO leave_types (company_id, name, max_days_year, status) VALUES (?,?,?,"active")',
                    [$companyId, $lt, $max]);
            }
            Database::run("INSERT INTO shifts (company_id, name, start_time, end_time, grace_minutes, status)
                           VALUES (?, 'General', '09:30:00', '18:30:00', 15, 'active')", [$companyId]);

            $adminId = User::create([
                'company_id'           => $companyId,
                'employee_code'        => User::nextEmployeeCode(1, $companyId),
                'full_name'            => $admin['full_name'],
                'email'                => $admin['email'],
                'phone'                => $admin['phone'] ?? null,
                'password_hash'        => password_hash($admin['password'], PASSWORD_BCRYPT),
                'role_id'              => 1,
                'status'               => 'active',
                'joining_date'         => date('Y-m-d'),
                'must_change_password' => !empty($admin['must_change_password']) ? 1 : 0,
            ]);

            License::issue($companyId, $plan, $c['max_employees'] ?? null, $amount,
                $plan === 'trial' ? 'Free trial' : null, $createdBy, $customExpiry);
            $pdo->commit();
        } catch (\Throwable $e) {
            $pdo->rollBack();
            throw $e;
        }
        return [$companyId, $adminId];
    }

    /**
     * Delete a company for good: status 'deleted' (login refused for all its
     * users), every session ended. Rows stay so payments/licences remain in
     * the history. The owner company can never be deleted.
     */
    public static function softDelete(int $companyId, int $byUserId): array
    {
        if ($companyId === License::ownerCompanyId()) {
            \App\Core\Response::error('The CloudHawk company itself cannot be deleted.', 422);
        }
        $c = Database::fetch("SELECT * FROM companies WHERE id = ? AND status <> 'deleted'", [$companyId]);
        if (!$c) {
            \App\Core\Response::error('Company not found.', 404);
        }
        Database::run("UPDATE companies SET status = 'deleted', deleted_at = NOW(), deleted_by = ? WHERE id = ?", [$byUserId, $companyId]);
        Database::run('DELETE FROM user_sessions WHERE user_id IN (SELECT id FROM users WHERE company_id = ?)', [$companyId]);
        try {
            Database::run("UPDATE plan_requests SET status = 'cancelled' WHERE company_id = ? AND status = 'pending'", [$companyId]);
        } catch (\Throwable $e) {
            // plan_requests missing on an old install — nothing to cancel.
        }
        return $c;
    }

    /** Free company code from a name: ACME, ACME2, … (2–6 letters/digits). */
    public static function codeFromName(string $name): string
    {
        $words = preg_split('/[^A-Za-z0-9]+/', strtoupper($name), -1, PREG_SPLIT_NO_EMPTY) ?: ['CO'];
        $base = count($words) > 1 ? implode('', array_map(fn($w) => $w[0], $words)) : $words[0];
        $base = substr(preg_replace('/[^A-Z0-9]/', '', $base), 0, 4);
        if (strlen($base) < 2) {
            $base = str_pad($base, 2, 'X');
        }
        $code = $base;
        for ($i = 2; Database::fetch('SELECT id FROM companies WHERE code = ?', [$code]); $i++) {
            $code = substr($base, 0, 6 - strlen((string)$i)) . $i;
        }
        return $code;
    }
}
