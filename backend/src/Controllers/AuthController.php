<?php

declare(strict_types=1);

namespace App\Controllers;

use App\Core\Auth;
use App\Core\Csrf;
use App\Core\Database;
use App\Core\Request;
use App\Core\Response;
use App\Core\Validator;
use App\Models\User;
use App\Support\Activity;
use App\Support\Mailer;

final class AuthController
{
    /** POST /auth/login */
    public function login(Request $request): void
    {
        $v = new Validator($request->body, [
            'email'    => 'required|email',
            'password' => 'required',
        ]);
        if ($v->fails()) {
            Response::error('Validation failed.', 422, $v->errors());
        }

        // Desktop/laptop only — no logins from phones.
        \App\Support\DeviceGuard::enforce($request);

        // reCAPTCHA Enterprise, when configured and the app sent a token.
        \App\Support\Captcha::enforceLogin($request);

        $email = strtolower(trim((string)$request->input('email')));
        $user  = User::findByEmail($email);

        if (!$user || !password_verify((string)$request->input('password'), $user['password_hash'])) {
            Activity::loginFailed($email, $request);
            Response::error('Invalid email or password.', 401);
        }
        if ($user['status'] !== 'active') {
            Response::error('Your account is ' . $user['status'] . '. Contact your administrator.', 403);
        }
        if ($user['company_id'] !== null) {
            $company = Database::fetch('SELECT status FROM companies WHERE id = ?', [$user['company_id']]);
            if (!$company || $company['status'] === 'deleted') {
                Response::error('This company account has been deleted. Contact the CloudHawk support team.', 403);
            }
            if ($company['status'] !== 'active') {
                Response::error('Your company account is suspended. Contact the CloudHawk support team.', 403);
            }
        }
        \App\Support\Tenant::set($user['company_id'] !== null ? (int)$user['company_id'] : null);

        $token = Auth::startSession((int)$user['id'], $request);
        Database::run('UPDATE users SET last_login_at = NOW() WHERE id = ?', [$user['id']]);
        Activity::loginSuccess((int)$user['id'], $email, $request);
        Activity::log((int)$user['id'], 'auth.login', 'users', (string)$user['id'], 'User logged in', $request->ip());

        // Re-fetch with role/department joins so the response carries role info.
        $detailed = User::detailed((int)$user['id']);

        Response::success([
            'token'      => $token,
            'csrf_token' => Csrf::tokenFor($token),
            'user'       => self::publicUser($detailed),
        ], 'Login successful.');
    }

    /** POST /auth/logout */
    public function logout(Request $request): void
    {
        $user = Auth::user();
        if ($user && !empty($user['impersonated_by'])) {
            // Super Admin support session: the company user never logged in,
            // so their own login history is left untouched.
            Activity::log((int)$user['impersonated_by'], 'platform.impersonate.end', 'users', (string)$user['id'],
                'Closed support session', $request->ip());
            Auth::destroy((string)$user['session_id']);
        } elseif ($user) {
            Activity::logout((int)$user['id'], $request);
            Activity::log((int)$user['id'], 'auth.logout', 'users', (string)$user['id'], 'User logged out', $request->ip());
            Auth::destroy((string)$user['session_id']);
        }
        Response::success(null, 'Logged out.');
    }

    /** GET /auth/me */
    public function me(Request $request): void
    {
        $user = Auth::user();
        Response::success([
            'user'       => self::publicUser($user),
            'csrf_token' => Csrf::tokenFor((string)$user['session_id']),
        ]);
    }

    /** POST /auth/forgot-password */
    public function forgotPassword(Request $request): void
    {
        $v = new Validator($request->body, ['email' => 'required|email']);
        if ($v->fails()) {
            Response::error('Validation failed.', 422, $v->errors());
        }

        $email = strtolower(trim((string)$request->input('email')));
        $user  = User::findByEmail($email);

        // Always respond success to avoid user enumeration.
        if ($user) {
            // 6-digit OTP, valid 10 minutes.
            $otp     = str_pad((string)random_int(0, 999999), 6, '0', STR_PAD_LEFT);
            $expires = date('Y-m-d H:i:s', time() + 10 * 60);

            // Invalidate any previous unused OTPs for this email.
            Database::run('UPDATE password_resets SET used = 1 WHERE email = ? AND used = 0', [$email]);
            Database::run(
                'INSERT INTO password_resets (email, token_hash, expires_at) VALUES (?,?,?)',
                [$email, hash('sha256', $otp), $expires]
            );

            $html = "<div style='font-family:Arial,sans-serif'>
                <h2 style='color:#4f46e5'>GeoAttend Pro — Password Reset</h2>
                <p>Use this One-Time Password (OTP) to reset your password:</p>
                <p style='font-size:30px;font-weight:bold;letter-spacing:6px;color:#1e293b'>{$otp}</p>
                <p>This OTP is valid for <b>10 minutes</b>. If you did not request this, ignore this email.</p></div>";
            Mailer::send($email, 'Your GeoAttend Pro password reset OTP', $html);
            Activity::log((int)$user['id'], 'auth.forgot_password', 'users', (string)$user['id'], 'OTP requested', $request->ip());
        }

        Response::success(null, 'If the email exists, an OTP has been sent to it.');
    }

    /** Wrong OTP entries allowed before the OTP is cancelled. */
    private const OTP_MAX_ATTEMPTS = 5;

    /**
     * Check an OTP against the email's current (latest, unused, unexpired)
     * reset row. A wrong code counts an attempt; after OTP_MAX_ATTEMPTS the
     * OTP is cancelled so the 6 digits cannot be guessed. Returns the row.
     */
    private function checkOtp(string $email, string $code): array
    {
        $row = Database::fetch(
            'SELECT * FROM password_resets
             WHERE email = ? AND used = 0 AND expires_at > NOW()
             ORDER BY id DESC LIMIT 1',
            [$email]
        );
        if (!$row) {
            Response::error('This OTP has expired. Please request a new one.', 422, ['otp' => ['expired']]);
        }
        if ((int)$row['attempts'] >= self::OTP_MAX_ATTEMPTS) {
            Database::run('UPDATE password_resets SET used = 1 WHERE id = ?', [$row['id']]);
            Response::error('Too many wrong attempts. Please request a new OTP.', 429, ['otp' => ['locked']]);
        }
        if (!hash_equals((string)$row['token_hash'], hash('sha256', $code))) {
            Database::run('UPDATE password_resets SET attempts = attempts + 1 WHERE id = ?', [$row['id']]);
            $left = self::OTP_MAX_ATTEMPTS - (int)$row['attempts'] - 1;
            if ($left <= 0) {
                Database::run('UPDATE password_resets SET used = 1 WHERE id = ?', [$row['id']]);
                Response::error('Too many wrong attempts. Please request a new OTP.', 429, ['otp' => ['locked']]);
            }
            Response::error("Incorrect OTP. {$left} attempt(s) left.", 422, ['otp' => ['invalid']]);
        }
        return $row;
    }

    /** POST /auth/verify-otp — step 1: confirm the OTP before asking for a new password. */
    public function verifyOtp(Request $request): void
    {
        $v = new Validator($request->body, ['email' => 'required|email', 'otp' => 'required']);
        if ($v->fails()) {
            Response::error('Validation failed.', 422, $v->errors());
        }
        $email = strtolower(trim((string)$request->input('email')));
        $this->checkOtp($email, trim((string)$request->input('otp')));
        Response::success(null, 'OTP verified. Set your new password.');
    }

    /** POST /auth/reset-password — step 2: re-check the OTP and set a new password. */
    public function resetPassword(Request $request): void
    {
        // Accept either `otp` (new flow) or `token` (legacy link) under the same field.
        $code = (string)($request->input('otp') ?? $request->input('token') ?? '');
        $request->body['otp'] = $code;

        $v = new Validator($request->body, [
            'email'    => 'required|email',
            'otp'      => 'required',
            'password' => 'required|min:8|confirmed',
        ]);
        if ($v->fails()) {
            Response::error('Validation failed.', 422, $v->errors());
        }

        $email = strtolower(trim((string)$request->input('email')));
        $row = $this->checkOtp($email, trim($code));

        $user = User::findByEmail($email);
        if (!$user) {
            Response::error('Account not found.', 404);
        }

        Database::run('UPDATE users SET password_hash = ?, must_change_password = 0 WHERE id = ?',
            [password_hash((string)$request->input('password'), PASSWORD_BCRYPT), $user['id']]);
        Database::run('UPDATE password_resets SET used = 1 WHERE id = ?', [$row['id']]);
        // Invalidate all existing sessions on password change
        Database::run('DELETE FROM user_sessions WHERE user_id = ?', [$user['id']]);
        Activity::log((int)$user['id'], 'auth.reset_password', 'users', (string)$user['id'], 'Password reset completed', $request->ip());

        Response::success(null, 'Password updated. Please log in.');
    }

    /** POST /auth/change-password  (authenticated) */
    public function changePassword(Request $request): void
    {
        $user = Auth::user();
        $v = new Validator($request->body, [
            'current_password' => 'required',
            'password'         => 'required|min:8|confirmed',
        ]);
        if ($v->fails()) {
            Response::error('Validation failed.', 422, $v->errors());
        }
        if (!password_verify((string)$request->input('current_password'), $user['password_hash'])) {
            Response::error('Current password is incorrect.', 422);
        }
        Database::run('UPDATE users SET password_hash = ?, must_change_password = 0 WHERE id = ?',
            [password_hash((string)$request->input('password'), PASSWORD_BCRYPT), $user['id']]);
        Activity::log((int)$user['id'], 'auth.change_password', 'users', (string)$user['id'], 'Password changed', $request->ip());
        Response::success(null, 'Password changed successfully.');
    }

    public static function publicUser(array $user): array
    {
        return [
            'id'              => (int)$user['id'],
            'employee_code'   => $user['employee_code'],
            'full_name'       => $user['full_name'],
            'email'           => $user['email'],
            'phone'           => $user['phone'] ?? null,
            'role'            => $user['role_slug'] ?? null,
            'role_name'       => $user['role_name'] ?? null,
            'department'      => $user['department_name'] ?? null,
            'designation'     => $user['designation_name'] ?? null,
            'profile_photo'   => $user['profile_photo'] ?? null,
            'joining_date'    => $user['joining_date'] ?? null,
            'shift_name'      => $user['shift_name'] ?? null,
            'manager_name'    => $user['manager_name'] ?? null,
            'subordinate_count' => (int)($user['subordinate_count'] ?? 0),
            'is_manager'      => (int)($user['subordinate_count'] ?? 0) > 0,
            'must_change_password' => (bool)($user['must_change_password'] ?? false),
            // Given permission to approve late check-ins (Approvals page).
            'late_approver'   => \App\Models\Attendance::canApproveLate((int)$user['id']),
            // Multi-company: which company this account works in (null = platform Super Admin).
            'company_id'      => isset($user['company_id']) ? (int)$user['company_id'] : null,
            'company_name'    => $user['company_name'] ?? null,
            // Set when the platform Super Admin opened this session to support the company.
            'impersonated'    => !empty($user['impersonated_by']),
            // Current trial / licence (plan, expires_at, days_left, expired) — null for the Super Admin.
            'license'         => !empty($user['company_id']) ? \App\Support\License::forCompany((int)$user['company_id']) : null,
        ];
    }

    /**
     * POST /auth/register — a new company signs itself up: creates the company
     * and its Company Admin on a 7-day free trial, then logs the admin in.
     * Body: company_name, full_name, email, phone, password, password_confirmation
     */
    public function register(Request $request): void
    {
        $v = new Validator($request->body, [
            'company_name' => 'required|max:150',
            'full_name'    => 'required|max:150',
            'email'        => 'required|email',
            'phone'        => 'required|digits_between:7,15',
            'password'     => 'required|min:8|confirmed',
        ]);
        if ($v->fails()) {
            Response::error('Validation failed.', 422, $v->errors());
        }
        // Phone must carry a country code: "+<code> <number>".
        if (!preg_match('/^\+\d{1,4} \d{6,12}$/', (string)$request->input('phone'))) {
            Response::error('Validation failed.', 422, ['phone' => ['Enter a valid phone number with country code.']]);
        }
        \App\Support\DeviceGuard::enforce($request);

        $email = strtolower(trim((string)$request->input('email')));
        if (User::findByEmail($email)) {
            Response::error('Validation failed.', 422, ['email' => ['This email already has an account. Sign in instead.']]);
        }
        // Light abuse guard: a few sign-ups per network per day.
        $recent = (int)Database::scalar(
            'SELECT COUNT(*) FROM companies WHERE signup_ip = ? AND created_at >= NOW() - INTERVAL 1 DAY', [$request->ip()]);
        if ($recent >= 3) {
            Response::error('Too many sign-ups from this network today. Please try again tomorrow or contact CloudHawk.', 429);
        }

        $companyName = trim((string)$request->input('company_name'));
        [$companyId, $adminId] = \App\Support\CompanyFactory::create(
            [
                'name' => $companyName, 'code' => \App\Support\CompanyFactory::codeFromName($companyName),
                'contact_email' => $email, 'phone' => $request->input('phone') ?: null, 'address' => null,
                'signup_ip' => $request->ip(),
            ],
            [
                'full_name' => trim((string)$request->input('full_name')), 'email' => $email,
                'phone' => $request->input('phone') ?: null, 'password' => (string)$request->input('password'),
                'must_change_password' => false,
            ],
            'trial'
        );

        \App\Support\Tenant::set($companyId);
        $token = Auth::startSession($adminId, $request);
        Database::run('UPDATE users SET last_login_at = NOW() WHERE id = ?', [$adminId]);
        Activity::loginSuccess($adminId, $email, $request);
        Activity::log($adminId, 'auth.register', 'companies', (string)$companyId,
            "Registered {$companyName} (7-day free trial)", $request->ip());

        Response::success([
            'token'      => $token,
            'csrf_token' => Csrf::tokenFor($token),
            'user'       => self::publicUser(User::detailed($adminId)),
        ], 'Welcome! Your 7-day free trial has started.', 201);
    }

    /** GET /license — the company's current licence + history (Company Admin / HR). */
    public function license(Request $request): void
    {
        \App\Support\Guard::allow(['super_admin', 'admin']);
        $cid = \App\Support\Tenant::require();
        $history = Database::fetchAll(
            'SELECT plan, license_key, starts_at, expires_at, max_employees, created_at FROM licenses
             WHERE company_id = ? ORDER BY id DESC', [$cid]);
        foreach ($history as &$h) {
            $h['plan_label'] = \App\Support\License::label($h['plan']);
        }
        unset($h);
        Response::success([
            'company'  => \App\Support\Tenant::company(),
            'license'  => \App\Support\License::forCompany($cid),
            'active_users' => (int)Database::scalar("SELECT COUNT(*) FROM users WHERE status = 'active' AND company_id = ?", [$cid]),
            'history'  => $history,
            // Price list for "View plan" + this company's open plan request.
            'plans'    => array_map([PlanController::class, 'present'], array_values(array_filter(
                \App\Support\License::plans(), fn($p) => (int)$p['is_active'] === 1 && $p['plan_key'] !== 'trial'))),
            'pending_request' => PlanController::pendingFor($cid),
            'payments'        => PlanController::paymentsFor($cid),
            'last_request'    => PlanController::lastAnsweredFor($cid),
            'payment'         => PlanController::payment(),
            // The owner company (CloudHawk) also sees every company that subscribed and manages plans.
            'subscribers' => self::isOwnerAdmin() ? self::subscribers() : null,
            'can_manage_plans' => self::isOwnerAdmin(),
        ]);
    }

    /**
     * POST /license/subscribers/{id} — the owner company's admin issues /
     * renews a subscriber's licence (same rules as the Super Admin console).
     */
    public function renewSubscriber(Request $request): void
    {
        if (!self::isOwnerAdmin()) {
            Response::error('You do not have permission to perform this action.', 403);
        }
        $id = (int)$request->params['id'];
        $company = Database::fetch('SELECT * FROM companies WHERE id = ? AND id <> ?', [$id, self::ownerCompanyId()]);
        if (!$company) {
            Response::error('Company not found.', 404);
        }
        $plan = (string)$request->input('plan');
        if (!\App\Support\License::isActive($plan)) {
            Response::error('Validation failed.', 422, ['plan' => ['Choose an active plan (turn it on in Plans & pricing).']]);
        }
        $max = $request->input('max_employees');
        $max = ($max === null || $max === '' || (int)$max <= 0) ? null : (int)$max;
        $amount = $request->input('amount');
        $amount = ($amount === null || $amount === '') ? null : round(max(0, (float)$amount), 2);
        $expiry = trim((string)$request->input('expires_on', ''));
        if ($expiry !== '' && (strtotime($expiry) === false || strtotime($expiry) < strtotime('today'))) {
            Response::error('Validation failed.', 422, ['expires_on' => ['Pick today or a future date.']]);
        }
        $lic = \App\Support\License::issue($id, $plan, $max, $amount,
            trim((string)$request->input('note', '')) ?: null, Auth::id(), $expiry !== '' ? date('Y-m-d', strtotime($expiry)) : null);
        Activity::log(Auth::id(), 'license.issue', 'companies', (string)$id,
            "Issued {$plan} licence {$lic['license_key']} to {$company['code']}", $request->ip());
        Response::success([
            'license' => $lic,
            'company' => Database::fetch('SELECT * FROM companies WHERE id = ?', [$id]),
        ], 'Licence issued.', 201);
    }

    /**
     * DELETE /license/subscribers/{id} — the owner company's admin deletes a
     * subscriber: the company and every one of its users can never log in again.
     */
    public function deleteSubscriber(Request $request): void
    {
        if (!self::isOwnerAdmin()) {
            Response::error('You do not have permission to perform this action.', 403);
        }
        $company = \App\Support\CompanyFactory::softDelete((int)$request->params['id'], (int)Auth::id());
        Activity::log(Auth::id(), 'company.delete', 'companies', (string)$company['id'],
            "Deleted subscriber {$company['name']} ({$company['code']})", $request->ip());
        Response::success(null, "{$company['name']} deleted. Its users can no longer log in.");
    }

    /** The company that runs the platform (CloudHawk) — OWNER_COMPANY_ID in .env, default 1. */
    private static function ownerCompanyId(): int
    {
        return \App\Support\License::ownerCompanyId();
    }

    private static function isOwnerAdmin(): bool
    {
        return \App\Support\License::isOwnerAdmin();
    }

    /** Every other company with its licence, admin contact and usage (newest first). */
    private static function subscribers(): array
    {
        $rows = Database::fetchAll(
            "SELECT c.id, c.name, c.code, c.status, c.plan, c.license_expires_at, c.max_employees, c.created_at,
                    (c.signup_ip IS NOT NULL) AS self_signup,
                    a.full_name AS admin_name, a.email AS admin_email, a.phone AS admin_phone,
                    (SELECT COUNT(*) FROM users u WHERE u.company_id = c.id AND u.status = 'active') AS active_users,
                    (SELECT MAX(u.last_login_at) FROM users u WHERE u.company_id = c.id) AS last_login_at
             FROM companies c
             LEFT JOIN users a ON a.id = (SELECT MIN(x.id) FROM users x WHERE x.company_id = c.id AND x.role_id = 1)
             WHERE c.id <> ? AND c.status <> 'deleted'
             ORDER BY c.created_at DESC, c.id DESC",
            [self::ownerCompanyId()]
        );
        foreach ($rows as &$r) {
            $r['license'] = \App\Support\License::status($r);
            $r['self_signup'] = (int)$r['self_signup'] === 1;
            $r['pending_request'] = PlanController::pendingFor((int)$r['id']);
        }
        unset($r);
        // Companies waiting for a plan first.
        usort($rows, fn($a, $b) => (int)($b['pending_request'] !== null) <=> (int)($a['pending_request'] !== null));
        return $rows;
    }
}
