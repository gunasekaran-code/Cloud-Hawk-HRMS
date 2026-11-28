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
use App\Support\Guard;
use App\Support\Mailer;
use App\Support\Tenant;

/**
 * Platform Super Admin console (the SaaS owner).
 *
 *  - Create a company for a new customer together with its first Company Admin.
 *  - See every company with its admin / HR / employee counts.
 *  - Fix things: edit or suspend a company, reset a user's password,
 *    (de)activate a user, add another admin, or "Open as admin" to work
 *    inside the company exactly as its admin would (a 2-hour support session).
 *
 * Every route here is platform_admin only; company users never reach it and
 * the platform admin never reaches company routes (see AuthMiddleware).
 */
final class PlatformController
{
    /** GET /platform/overview — headline numbers across all companies + licences needing attention. */
    public function overview(Request $request): void
    {
        self::guard();
        $expiring = Database::fetchAll(
            "SELECT id, name, code, plan, license_expires_at, contact_email FROM companies
             WHERE status <> 'deleted' AND license_expires_at IS NOT NULL AND license_expires_at <= NOW() + INTERVAL 7 DAY
             ORDER BY license_expires_at"
        );
        foreach ($expiring as &$c) {
            $c['license'] = \App\Support\License::status($c);
        }
        unset($c);
        Response::success([
            'companies'        => (int)Database::scalar('SELECT COUNT(*) FROM companies WHERE status <> "deleted"'),
            'active_companies' => (int)Database::scalar("SELECT COUNT(*) FROM companies WHERE status <> 'deleted' AND status = 'active'"),
            'trials'           => (int)Database::scalar("SELECT COUNT(*) FROM companies WHERE status <> 'deleted' AND plan = 'trial' AND license_expires_at > NOW()"),
            'paid'             => (int)Database::scalar("SELECT COUNT(*) FROM companies WHERE status <> 'deleted' AND plan <> 'trial' AND (license_expires_at IS NULL OR license_expires_at > NOW())"),
            'expired'          => (int)Database::scalar('SELECT COUNT(*) FROM companies WHERE status <> "deleted" AND license_expires_at <= NOW()'),
            'self_signups_30d' => (int)Database::scalar('SELECT COUNT(*) FROM companies WHERE status <> "deleted" AND signup_ip IS NOT NULL AND created_at >= NOW() - INTERVAL 30 DAY'),
            'revenue_30d'      => (float)Database::scalar('SELECT COALESCE(SUM(amount),0) FROM licenses WHERE created_at >= NOW() - INTERVAL 30 DAY'),
            // People of deleted companies are locked out for good — not counted.
            'users'            => (int)Database::scalar(
                "SELECT COUNT(*) FROM users u JOIN companies c ON c.id = u.company_id
                 WHERE u.status = 'active' AND c.status <> 'deleted'"),
            'checked_in_today' => (int)Database::scalar(
                "SELECT COUNT(DISTINCT a.user_id) FROM attendance a
                 JOIN users u ON u.id = a.user_id JOIN companies c ON c.id = u.company_id
                 WHERE a.attendance_date = CURDATE() AND a.check_in_time IS NOT NULL AND c.status <> 'deleted'"),
            'expiring'         => $expiring,
            'recent_companies' => Database::fetchAll(
                'SELECT id, name, code, plan, license_expires_at, created_at, (signup_ip IS NOT NULL) AS self_signup
                 FROM companies WHERE status <> "deleted" ORDER BY created_at DESC, id DESC LIMIT 5'),
        ]);
    }

    /** GET /platform/licenses — every licence issued, newest first, + plan catalogue. */
    public function licenses(Request $request): void
    {
        self::guard();
        $rows = Database::fetchAll(
            'SELECT l.*, c.name AS company_name, c.code AS company_code, c.status AS company_status,
                    (c.license_starts_at = l.starts_at AND c.plan = l.plan) AS is_current,
                    u.full_name AS issued_by
             FROM licenses l
             JOIN companies c ON c.id = l.company_id
             LEFT JOIN users u ON u.id = l.created_by
             ORDER BY l.id DESC'
        );
        foreach ($rows as &$r) {
            $r['plan_label'] = \App\Support\License::label($r['plan']);
            $r['is_current'] = (int)$r['is_current'] === 1;
        }
        unset($r);
        $plans = [];
        foreach (\App\Support\License::plans() as $k => $p) {
            $plans[] = ['key' => $k, 'label' => $p['name'], 'days' => $p['duration_days'] !== null ? (int)$p['duration_days'] : null];
        }
        Response::success(['licenses' => $rows, 'plans' => $plans]);
    }

    /**
     * POST /platform/companies/{id}/license — issue / renew / extend a licence.
     * Body: plan, max_employees?, amount?, note?, expires_on? (Y-m-d, overrides the plan length)
     */
    public function issueLicense(Request $request): void
    {
        self::guard();
        $company = self::company((int)$request->params['id']);
        $plan = self::plan($request->input('plan'));
        $max = array_key_exists('max_employees', $request->body)
            ? self::maxEmployees($request->input('max_employees'))
            : ($company['max_employees'] !== null ? (int)$company['max_employees'] : null);
        $lic = \App\Support\License::issue((int)$company['id'], $plan, $max, self::amount($request->input('amount')),
            trim((string)$request->input('note', '')) ?: null, (int)Auth::id(), self::expiry($request->input('expires_on')));
        // A renewed company that was suspended for non-payment stays as it is;
        // the Super Admin activates it explicitly.
        Activity::log(Auth::id(), 'platform.license.issue', 'companies', (string)$company['id'],
            "Issued {$plan} licence {$lic['license_key']} to {$company['code']}", $request->ip());
        Response::success(['license' => $lic, 'company' => self::company((int)$company['id'])], 'Licence issued.', 201);
    }

    /** GET /platform/companies — every company with user counts per role. */
    public function index(Request $request): void
    {
        self::guard();
        $rows = Database::fetchAll(
            "SELECT c.*,
                    SUM(u.role_id = 1 AND u.status = 'active') AS admins,
                    SUM(u.role_id = 2 AND u.status = 'active') AS hr,
                    SUM(u.role_id = 3 AND u.status = 'active') AS employees,
                    SUM(u.status = 'active')                   AS active_users,
                    COUNT(u.id)                                AS total_users,
                    MAX(u.last_login_at)                       AS last_login_at,
                    (SELECT COUNT(DISTINCT a.user_id) FROM attendance a JOIN users au ON au.id = a.user_id
                      WHERE au.company_id = c.id AND a.attendance_date = CURDATE() AND a.check_in_time IS NOT NULL) AS checked_in_today
             FROM companies c
             LEFT JOIN users u ON u.company_id = c.id
             WHERE c.status <> 'deleted'
             GROUP BY c.id
             ORDER BY c.created_at DESC, c.id DESC"
        );
        foreach ($rows as &$r) {
            $r['license'] = \App\Support\License::status($r);
            $r['pending_request'] = PlanController::pendingFor((int)$r['id']);
            $r['self_signup'] = $r['signup_ip'] !== null;
            unset($r['signup_ip']);
        }
        unset($r);
        Response::success($rows);
    }

    /** GET /platform/companies/{id} — company + all its users. */
    public function show(Request $request): void
    {
        self::guard();
        $company = self::company((int)$request->params['id']);
        $users = Database::fetchAll(
            'SELECT u.id, u.employee_code, u.full_name, u.email, u.phone, u.status, u.role_id,
                    r.name AS role_name, u.last_login_at, u.created_at, u.must_change_password
             FROM users u JOIN roles r ON r.id = u.role_id
             WHERE u.company_id = ?
             ORDER BY u.role_id, u.full_name',
            [$company['id']]
        );
        $company['license'] = \App\Support\License::status($company);
        $history = Database::fetchAll('SELECT * FROM licenses WHERE company_id = ? ORDER BY id DESC', [$company['id']]);
        foreach ($history as &$h) {
            $h['plan_label'] = \App\Support\License::label($h['plan']);
        }
        unset($h);
        Response::success(['company' => $company, 'users' => $users, 'licenses' => $history]);
    }

    /**
     * POST /platform/companies — create a company and its first Company Admin.
     * Body: name, code, contact_email?, phone?, address?, max_employees?,
     *       admin_name, admin_email, admin_password?
     */
    public function store(Request $request): void
    {
        self::guard();
        $v = new Validator($request->body, [
            'name'          => 'required|max:150',
            'code'          => 'required|max:6',
            'contact_email' => 'nullable|email',
            'admin_name'    => 'required|max:150',
            'admin_email'   => 'required|email',
        ]);
        if ($v->fails()) {
            Response::error('Validation failed.', 422, $v->errors());
        }
        $code = self::cleanCode((string)$request->input('code'));
        if (Database::fetch('SELECT id FROM companies WHERE code = ?', [$code])) {
            Response::error('Validation failed.', 422, ['code' => ['This company code is already used.']]);
        }
        $adminEmail = strtolower(trim((string)$request->input('admin_email')));
        if (User::findByEmail($adminEmail)) {
            Response::error('Validation failed.', 422, ['admin_email' => ['This email already has an account.']]);
        }
        [$password, $generated] = self::password($request->input('admin_password'));
        $plan = self::plan($request->input('plan', 'trial'));

        // Settings, General shift, leave types, the admin and the licence in one go.
        [$companyId, $adminId] = \App\Support\CompanyFactory::create(
            [
                'name' => trim((string)$request->input('name')), 'code' => $code,
                'contact_email' => $request->input('contact_email') ?: null,
                'phone' => $request->input('phone') ?: null,
                'address' => $request->input('address') ?: null,
                'max_employees' => self::maxEmployees($request->input('max_employees')),
            ],
            [
                'full_name' => trim((string)$request->input('admin_name')), 'email' => $adminEmail,
                'password' => $password, 'must_change_password' => true,
            ],
            $plan,
            (int)Auth::id(),
            self::amount($request->input('amount')),
            self::expiry($request->input('expires_on'))
        );

        Activity::log(Auth::id(), 'platform.company.create', 'companies', (string)$companyId,
            "Created company {$code} ({$plan}) with admin {$adminEmail}", $request->ip());

        Response::success([
            'company' => self::company($companyId),
            'admin'   => [
                'id' => $adminId, 'email' => $adminEmail,
                // Shown once so the Super Admin can hand it over; the admin must change it at first login.
                'password' => $password, 'generated' => $generated,
            ],
        ], 'Company created.', 201);
    }

    /** PUT /platform/companies/{id} — edit details / plan limit / status (suspend locks everyone out). */
    public function update(Request $request): void
    {
        self::guard();
        $company = self::company((int)$request->params['id']);
        $v = new Validator($request->body, [
            'name'          => 'nullable|max:150',
            'contact_email' => 'nullable|email',
            'status'        => 'nullable|in:active,suspended',
        ]);
        if ($v->fails()) {
            Response::error('Validation failed.', 422, $v->errors());
        }

        $set = [];
        $args = [];
        foreach (['name', 'contact_email', 'phone', 'address', 'status'] as $f) {
            if (array_key_exists($f, $request->body)) {
                $val = trim((string)$request->input($f));
                if ($f === 'name' && $val === '') continue;
                $set[] = "{$f} = ?";
                $args[] = $val === '' ? null : $val;
            }
        }
        if (array_key_exists('max_employees', $request->body)) {
            $set[] = 'max_employees = ?';
            $args[] = self::maxEmployees($request->input('max_employees'));
        }
        if (array_key_exists('code', $request->body)) {
            $code = self::cleanCode((string)$request->input('code'));
            if (Database::fetch('SELECT id FROM companies WHERE code = ? AND id <> ?', [$code, $company['id']])) {
                Response::error('Validation failed.', 422, ['code' => ['This company code is already used.']]);
            }
            // Existing employee codes keep their old prefix; new ones use this code.
            $set[] = 'code = ?';
            $args[] = $code;
        }
        if ($set) {
            Database::run('UPDATE companies SET ' . implode(', ', $set) . ' WHERE id = ?', [...$args, $company['id']]);
        }
        if (($request->input('status') ?? null) === 'suspended') {
            Database::run('DELETE FROM user_sessions WHERE user_id IN (SELECT id FROM users WHERE company_id = ?)', [$company['id']]);
        }
        Activity::log(Auth::id(), 'platform.company.update', 'companies', (string)$company['id'],
            'Updated company ' . $company['code'] . ($request->input('status') ? ' (status: ' . $request->input('status') . ')' : ''),
            $request->ip());
        Response::success(self::company((int)$company['id']), 'Company updated.');
    }

    /** DELETE /platform/companies/{id} — delete a company: none of its users can log in again. */
    public function destroy(Request $request): void
    {
        self::guard();
        $company = \App\Support\CompanyFactory::softDelete((int)$request->params['id'], (int)Auth::id());
        Activity::log(Auth::id(), 'platform.company.delete', 'companies', (string)$company['id'],
            "Deleted company {$company['code']}", $request->ip());
        Response::success(null, "{$company['name']} deleted. Its users can no longer log in.");
    }

    /** POST /platform/companies/{id}/admins — add another Company Admin. */
    public function addAdmin(Request $request): void
    {
        self::guard();
        $company = self::company((int)$request->params['id']);
        $v = new Validator($request->body, ['full_name' => 'required|max:150', 'email' => 'required|email']);
        if ($v->fails()) {
            Response::error('Validation failed.', 422, $v->errors());
        }
        $email = strtolower(trim((string)$request->input('email')));
        if (User::findByEmail($email)) {
            Response::error('Validation failed.', 422, ['email' => ['This email already has an account.']]);
        }
        [$password, $generated] = self::password($request->input('password'));
        $id = self::createAdmin((int)$company['id'], trim((string)$request->input('full_name')), $email, $password);
        Activity::log(Auth::id(), 'platform.admin.create', 'users', (string)$id,
            "Added admin {$email} to {$company['code']}", $request->ip());
        Response::success(['id' => $id, 'email' => $email, 'password' => $password, 'generated' => $generated],
            'Company admin created.', 201);
    }

    /**
     * POST /platform/users/{id}/reset-password — new password (given or generated).
     * `force_change` (default true) makes the user pick their own at next login;
     * `send_email` (default true) mails the new login details to the user.
     */
    public function resetPassword(Request $request): void
    {
        self::guard();
        $user = self::companyUser((int)$request->params['id']);
        [$password, $generated] = self::password($request->input('password'));
        $force = filter_var($request->input('force_change', true), FILTER_VALIDATE_BOOLEAN);
        $sendEmail = filter_var($request->input('send_email', true), FILTER_VALIDATE_BOOLEAN);
        Database::run('UPDATE users SET password_hash = ?, must_change_password = ? WHERE id = ?',
            [password_hash($password, PASSWORD_BCRYPT), $force ? 1 : 0, $user['id']]);
        Database::run('DELETE FROM user_sessions WHERE user_id = ?', [$user['id']]);

        $emailed = false;
        $emailError = null;
        if ($sendEmail) {
            $emailed = Mailer::send($user['email'], 'Your CloudHawk password has been changed',
                self::passwordMail($user, $password, $force));
            if (!$emailed) {
                $emailError = Mailer::$lastError ?: 'Unknown mail error.';
            } elseif (!env('MAIL_HOST')) {
                $emailed = false;
                $emailError = 'Email is not configured (MAIL_HOST is empty) — the mail was only written to storage/logs/mail.log.';
            }
        }

        Activity::log(Auth::id(), 'platform.user.reset_password', 'users', (string)$user['id'],
            "Reset password for {$user['email']}" . ($emailed ? ' (emailed)' : ''), $request->ip());
        Response::success(['email' => $user['email'], 'password' => $password, 'generated' => $generated,
            'force_change' => $force, 'emailed' => $emailed, 'email_error' => $emailError], 'Password reset.');
    }

    /** The "your password was changed" email with the new login details. */
    private static function passwordMail(array $user, string $password, bool $force): string
    {
        $e = static fn(string $s): string => htmlspecialchars($s, ENT_QUOTES, 'UTF-8');
        $login = rtrim((string)env('FRONTEND_URL', ''), '/') . '/login';
        $next = $force
            ? 'For your security you will be asked to set your own password when you log in.'
            : 'You can log in with this password right away.';
        return "<div style='font-family:Arial,sans-serif;max-width:560px'>
            <h2 style='color:#4f46e5;margin-bottom:8px'>Your password has been changed</h2>
            <p>Hi {$e((string)$user['full_name'])},</p>
            <p>The CloudHawk administrator has set a new password for your account. You have been logged out of all devices.</p>
            <table style='border-collapse:collapse;background:#f8fafc;border-radius:8px'>
              <tr><td style='padding:6px 12px;color:#64748b'>Login</td><td style='padding:6px 12px;font-weight:600'><a href='{$e($login)}'>{$e($login)}</a></td></tr>
              <tr><td style='padding:6px 12px;color:#64748b'>Email</td><td style='padding:6px 12px;font-weight:600'>{$e((string)$user['email'])}</td></tr>
              <tr><td style='padding:6px 12px;color:#64748b'>New password</td><td style='padding:6px 12px;font-weight:600;font-family:monospace'>{$e($password)}</td></tr>
            </table>
            <p style='color:#334155'>{$next}</p>
            <p style='color:#94a3b8;font-size:12px'>If you did not expect this change, contact your administrator.</p></div>";
    }

    /** PATCH /platform/users/{id}/status — activate / deactivate any company user. */
    public function setUserStatus(Request $request): void
    {
        self::guard();
        $user = self::companyUser((int)$request->params['id']);
        $v = new Validator($request->body, ['status' => 'required|in:active,inactive,suspended']);
        if ($v->fails()) {
            Response::error('Validation failed.', 422, $v->errors());
        }
        $status = (string)$request->input('status');
        Database::run('UPDATE users SET status = ? WHERE id = ?', [$status, $user['id']]);
        if ($status !== 'active') {
            Database::run('DELETE FROM user_sessions WHERE user_id = ?', [$user['id']]);
        }
        Activity::log(Auth::id(), 'platform.user.status', 'users', (string)$user['id'],
            "Set {$user['email']} to {$status}", $request->ip());
        Response::success(null, 'User status updated.');
    }

    /**
     * POST /platform/companies/{id}/impersonate — "Open as admin": a 2-hour
     * session as the company's admin (or the given user_id), to check and fix
     * data from inside. The caller keeps its own Super Admin session.
     */
    public function impersonate(Request $request): void
    {
        self::guard();
        $company = self::company((int)$request->params['id']);
        if ($company['status'] !== 'active') {
            Response::error('Activate the company first — a suspended company cannot be opened.', 422);
        }
        $userId = (int)$request->input('user_id', 0);
        $target = $userId
            ? Database::fetch("SELECT * FROM users WHERE id = ? AND company_id = ? AND status = 'active'", [$userId, $company['id']])
            : Database::fetch("SELECT * FROM users WHERE company_id = ? AND role_id = 1 AND status = 'active' ORDER BY id LIMIT 1", [$company['id']]);
        if (!$target) {
            Response::error('No active admin in this company. Add one first.', 422);
        }

        $token = Auth::startSession((int)$target['id'], $request, (int)Auth::id());
        Activity::log(Auth::id(), 'platform.impersonate', 'users', (string)$target['id'],
            "Opened {$company['code']} as {$target['email']}", $request->ip());
        Tenant::set((int)$company['id']);
        $detailed = User::detailed((int)$target['id']);
        $detailed['impersonated_by'] = Auth::id();
        Response::success([
            'token'      => $token,
            'csrf_token' => Csrf::tokenFor($token),
            'user'       => AuthController::publicUser($detailed),
        ], 'Opened ' . $company['name'] . ' as ' . $target['full_name'] . '.');
    }

    /**
     * PUT /platform/account {full_name?, email?, current_password} — the Super
     * Admin updates its own name / login email (password confirmed first).
     */
    public function updateAccount(Request $request): void
    {
        self::guard();
        $me = Database::fetch('SELECT * FROM users WHERE id = ?', [Auth::id()]);
        $v = new Validator($request->body, [
            'full_name'        => 'required|max:150',
            'email'            => 'required|email',
            'current_password' => 'required',
        ]);
        if ($v->fails()) {
            Response::error('Validation failed.', 422, $v->errors());
        }
        if (!password_verify((string)$request->input('current_password'), $me['password_hash'])) {
            Response::error('Validation failed.', 422, ['current_password' => ['Current password is incorrect.']]);
        }
        $email = strtolower(trim((string)$request->input('email')));
        $other = Database::fetch('SELECT id FROM users WHERE email = ? AND id <> ?', [$email, $me['id']]);
        if ($other) {
            Response::error('Validation failed.', 422, ['email' => ['This email is already used by another account.']]);
        }
        $name = trim((string)$request->input('full_name'));
        Database::run('UPDATE users SET full_name = ?, email = ? WHERE id = ?', [$name, $email, $me['id']]);
        if ($email !== $me['email']) {
            Activity::log((int)$me['id'], 'platform.account.email', 'users', (string)$me['id'],
                "Login email changed from {$me['email']} to {$email}", $request->ip());
        }
        Response::success(['full_name' => $name, 'email' => $email],
            $email !== $me['email'] ? "Saved. Log in with {$email} from now on." : 'Account saved.');
    }

    /**
     * POST /platform/account/photo — set ({profile_photo: data-URI}) or remove
     * ({remove: true}) the Super Admin's own photo shown in the header.
     */
    public function updateAccountPhoto(Request $request): void
    {
        self::guard();
        $id = (int)Auth::id();
        if ($request->input('remove')) {
            Database::run('UPDATE users SET profile_photo = NULL WHERE id = ?', [$id]);
            Response::success(['profile_photo' => null], 'Photo removed.');
        }
        $data = (string)$request->input('profile_photo', '');
        if ($data === '') {
            Response::error('Validation failed.', 422, ['profile_photo' => ['Choose a photo.']]);
        }
        $photo = \App\Support\Uploader::fromBase64($data, 'profiles', 'me');
        Database::run('UPDATE users SET profile_photo = ? WHERE id = ?', [$photo, $id]);
        Activity::log($id, 'platform.account.photo', 'users', (string)$id, 'Profile photo updated', $request->ip());
        Response::success(['profile_photo' => $photo], 'Photo updated.');
    }

    // ---- helpers -----------------------------------------------------------

    private static function guard(): void
    {
        Guard::allow(['platform_admin']);
    }

    private static function company(int $id): array
    {
        $c = Database::fetch('SELECT * FROM companies WHERE id = ?', [$id]);
        if (!$c) {
            Response::error('Company not found.', 404);
        }
        return $c;
    }

    /** A user that belongs to some company (never the platform account itself). */
    private static function companyUser(int $id): array
    {
        $u = Database::fetch('SELECT id, email, full_name, company_id FROM users WHERE id = ? AND company_id IS NOT NULL', [$id]);
        if (!$u) {
            Response::error('User not found.', 404);
        }
        return $u;
    }

    private static function createAdmin(int $companyId, string $name, string $email, string $password): int
    {
        return User::create([
            'company_id'           => $companyId,
            'employee_code'        => User::nextEmployeeCode(1, $companyId),
            'full_name'            => $name,
            'email'                => $email,
            'password_hash'        => password_hash($password, PASSWORD_BCRYPT),
            'role_id'              => 1,
            'status'               => 'active',
            'joining_date'         => date('Y-m-d'),
            'must_change_password' => 1,
        ]);
    }

    /** Company code = employee-code prefix: 2–6 letters/digits, upper case. */
    private static function cleanCode(string $code): string
    {
        $code = strtoupper(preg_replace('/[^A-Za-z0-9]/', '', $code));
        if (strlen($code) < 2 || strlen($code) > 6) {
            Response::error('Validation failed.', 422, ['code' => ['Use 2–6 letters or digits, e.g. ACME.']]);
        }
        return $code;
    }

    private static function plan(mixed $v): string
    {
        $plan = (string)$v;
        if (!\App\Support\License::isActive($plan)) {
            Response::error('Validation failed.', 422, ['plan' => ['Choose an active plan (turn it on in Plans & pricing).']]);
        }
        return $plan;
    }

    private static function amount(mixed $v): ?float
    {
        return ($v === null || $v === '') ? null : round(max(0, (float)$v), 2);
    }

    /** Optional custom end date (Y-m-d), must be in the future. */
    private static function expiry(mixed $v): ?string
    {
        $v = trim((string)($v ?? ''));
        if ($v === '') {
            return null;
        }
        $ts = strtotime($v);
        if ($ts === false || $ts < strtotime('today')) {
            Response::error('Validation failed.', 422, ['expires_on' => ['Pick today or a future date.']]);
        }
        return date('Y-m-d', $ts);
    }

    private static function maxEmployees(mixed $v): ?int
    {
        return ($v === null || $v === '' || (int)$v <= 0) ? null : (int)$v;
    }

    /** [password, wasGenerated] — a given one must be 8+ chars. */
    private static function password(mixed $given): array
    {
        $given = trim((string)($given ?? ''));
        if ($given === '') {
            return ['Welcome@' . random_int(100000, 999999), true];
        }
        if (strlen($given) < 8) {
            Response::error('Validation failed.', 422, ['password' => ['At least 8 characters.']]);
        }
        return [$given, false];
    }
}
