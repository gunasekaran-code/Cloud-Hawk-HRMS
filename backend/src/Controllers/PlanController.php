<?php

declare(strict_types=1);

namespace App\Controllers;

use App\Core\Auth;
use App\Core\Database;
use App\Core\Request;
use App\Core\Response;
use App\Core\Validator;
use App\Models\Notification;
use App\Support\Activity;
use App\Support\Guard;
use App\Support\License;
use App\Support\Tenant;

/**
 * Plans (price list) and plan requests.
 *
 *  - Companies see the active plans and "Choose" one → a pending plan request.
 *  - The Super Admin and the owner company's admin (CloudHawk) manage the
 *    price list and answer requests: issuing the licence approves it
 *    (License::issue), or the request is rejected with a note.
 */
final class PlanController
{
    /** GET /plans — active plans for the pricing cards. */
    public function index(Request $request): void
    {
        Response::success(array_map([self::class, 'present'], array_values(array_filter(
            License::plans(), fn($p) => (int)$p['is_active'] === 1
        ))));
    }

    /** GET /plans/manage · /platform/plans — every plan incl. inactive, with usage. */
    public function manage(Request $request): void
    {
        self::guardManage();
        $used = [];
        foreach (Database::fetchAll('SELECT plan, COUNT(*) n FROM companies GROUP BY plan') as $r) {
            $used[$r['plan']] = (int)$r['n'];
        }
        Response::success(array_map(function ($p) use ($used) {
            $out = self::present($p);
            $out['companies'] = $used[$p['plan_key']] ?? 0;
            return $out;
        }, array_values(License::plans())));
    }

    /** POST /plans/manage · /platform/plans */
    public function store(Request $request): void
    {
        self::guardManage();
        $data = self::validated($request);
        $key = self::keyFor($data['name']);
        Database::run(
            'INSERT INTO plans (plan_key, name, duration_days, price, max_employees, features, highlight, is_active, sort_order)
             VALUES (?,?,?,?,?,?,?,?,?)',
            [$key, $data['name'], $data['duration_days'], $data['price'], $data['max_employees'], $data['features'],
             $data['highlight'], $data['is_active'], $data['sort_order']]
        );
        License::flushPlans();
        Activity::log(Auth::id(), 'plan.create', 'plans', $key, $data['name'], $request->ip());
        Response::success(self::present(License::plans()[$key]), 'Plan added.', 201);
    }

    /** PUT /plans/manage/{id} · /platform/plans/{id} */
    public function update(Request $request): void
    {
        self::guardManage();
        $plan = self::find((int)$request->params['id']);
        $data = self::validated($request);
        if ($plan['plan_key'] === 'trial') {
            $data['is_active'] = 1; // sign-ups always start on the trial
            if ($data['duration_days'] === null) {
                Response::error('Validation failed.', 422, ['duration_days' => ['The free trial needs a length in days.']]);
            }
        }
        Database::run(
            'UPDATE plans SET name = ?, duration_days = ?, price = ?, max_employees = ?, features = ?, highlight = ?,
                    is_active = ?, sort_order = ? WHERE id = ?',
            [$data['name'], $data['duration_days'], $data['price'], $data['max_employees'], $data['features'],
             $data['highlight'], $data['is_active'], $data['sort_order'], $plan['id']]
        );
        License::flushPlans();
        Activity::log(Auth::id(), 'plan.update', 'plans', $plan['plan_key'], $data['name'], $request->ip());
        Response::success(self::present(License::plans()[$plan['plan_key']]), 'Plan saved.');
    }

    /** DELETE /plans/manage/{id} · /platform/plans/{id} — only a plan no licence ever used. */
    public function destroy(Request $request): void
    {
        self::guardManage();
        $plan = self::find((int)$request->params['id']);
        if (in_array($plan['plan_key'], ['trial'], true)) {
            Response::error('The free trial plan cannot be deleted.', 422);
        }
        if ((int)Database::scalar('SELECT COUNT(*) FROM licenses WHERE plan = ?', [$plan['plan_key']]) > 0) {
            Response::error('This plan has been used by licences. Turn it off (inactive) instead of deleting it.', 422);
        }
        Database::run('DELETE FROM plans WHERE id = ?', [$plan['id']]);
        License::flushPlans();
        Activity::log(Auth::id(), 'plan.delete', 'plans', $plan['plan_key'], $plan['name'], $request->ip());
        Response::success(null, 'Plan deleted.');
    }

    /**
     * POST /license/request (multipart) — a company pays for a plan:
     * plan, payer_name, payer_phone, transaction_id, proof (screenshot), note?
     * The plan is NOT active yet: CloudHawk verifies the payment and approves.
     */
    public function requestPlan(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $cid = Tenant::require();
        $key = (string)$request->input('plan');
        $plan = License::plans()[$key] ?? null;
        if (!$plan || (int)$plan['is_active'] !== 1 || $key === 'trial') {
            Response::error('Validation failed.', 422, ['plan' => ['Choose an available plan.']]);
        }
        // Same rules as the payment form (PaymentModal.jsx).
        $errors = [];
        $name  = trim(preg_replace('/\s+/', ' ', (string)$request->input('payer_name', '')));
        $phone = trim((string)$request->input('payer_phone', ''));
        $txn   = trim((string)$request->input('transaction_id', ''));
        $note  = trim((string)$request->input('note', ''));
        if ($name === '') {
            $errors['payer_name'] = ['Enter the payer’s name.'];
        } elseif (mb_strlen($name) < 2 || mb_strlen($name) > 100 || !preg_match("/^[\\p{L} .'-]+$/u", $name)) {
            $errors['payer_name'] = ['Use 2–100 letters (spaces, dot, apostrophe and hyphen allowed).'];
        }
        if ($phone === '') {
            $errors['payer_phone'] = ['Enter the payer’s mobile number.'];
        } elseif (!preg_match('/^[6-9]\d{9}$/', $phone)) {
            $errors['payer_phone'] = ['Phone must be exactly 10 digits (numbers only) starting with 6–9.'];
        }
        if ($txn === '') {
            $errors['transaction_id'] = ['Enter the 12-digit UTR from your UPI app.'];
        } elseif (!preg_match('/^\d{12}$/', $txn)) {
            $errors['transaction_id'] = ['The UTR must be exactly 12 digits (numbers only).'];
        }
        if (mb_strlen($note) > 255) {
            $errors['note'] = ['Note can be at most 255 characters.'];
        }
        $request->body['payer_name'] = $name;
        $request->body['payer_phone'] = $phone;
        if ($txn !== '' && !isset($errors['transaction_id']) && (int)Database::scalar(
            "SELECT COUNT(*) FROM plan_requests WHERE transaction_id = ? AND status IN ('pending','approved')", [$txn]) > 0) {
            $errors['transaction_id'] = ['This transaction ID was already submitted.'];
        }
        $file = $request->files['proof'] ?? null;
        if (!$file || ($file['error'] ?? UPLOAD_ERR_NO_FILE) !== UPLOAD_ERR_OK) {
            $errors['proof'] = [($file['error'] ?? null) === UPLOAD_ERR_INI_SIZE ? 'The screenshot must be under 5 MB.' : 'Upload the payment screenshot.'];
        } elseif (($file['size'] ?? 0) > 5 * 1024 * 1024) {
            $errors['proof'] = ['The screenshot must be under 5 MB.'];
        } elseif (!in_array(mime_content_type($file['tmp_name']) ?: '', ['image/jpeg', 'image/png', 'image/webp', 'application/pdf'], true)) {
            $errors['proof'] = ['Upload a JPG, PNG or WEBP image, or a PDF.'];
        }
        if ($errors) {
            Response::error('Validation failed.', 422, $errors);
        }
        try {
            [$proofUrl] = \App\Support\Uploader::fromDocument($file, 'payments', 'pay_' . $cid);
        } catch (\Throwable $e) {
            Response::error('Validation failed.', 422, ['proof' => ['Upload a JPG, PNG, WEBP image or a PDF.']]);
        }

        $note = mb_substr(trim((string)$request->input('note', '')), 0, 255) ?: null;
        Database::run("UPDATE plan_requests SET status = 'cancelled' WHERE company_id = ? AND status = 'pending'", [$cid]);
        $id = Database::insert(
            'INSERT INTO plan_requests (company_id, plan_key, requested_by, note, payer_name, payer_phone, transaction_id, proof_path, amount)
             VALUES (?,?,?,?,?,?,?,?,?)',
            [$cid, $key, Auth::id(), $note, trim((string)$request->input('payer_name')), (string)$request->input('payer_phone'),
             $txn, $proofUrl, (float)$plan['price']]
        );

        $company = Tenant::company();
        $amount = '₹' . number_format((float)$plan['price'], 2);
        $msg = "{$company['name']} paid {$amount} for the {$plan['name']} plan (Txn {$txn}). Verify and approve.";

        // Everyone who can approve it — the platform Super Admin(s) and CloudHawk's own
        // Company Admins — gets an in-app notification + email; plus the payments inbox.
        $ownerAdmins = Database::fetchAll(
            "SELECT u.id, u.email FROM users u JOIN roles r ON r.id = u.role_id
             WHERE u.status = 'active' AND (r.slug = 'platform_admin' OR (u.company_id = ? AND u.role_id = 1))",
            [License::ownerCompanyId()]);
        foreach ($ownerAdmins as $u) {
            Notification::create(['user_id' => (int)$u['id'], 'type' => 'plan_request', 'title' => 'New plan payment', 'message' => $msg]);
        }
        $to = array_unique(array_filter(array_map('strtolower', array_merge(array_column($ownerAdmins, 'email'), [self::setting('payment_notify_email')]))));
        $proofLink = rtrim((string)env('APP_URL', ''), '/') . $proofUrl;
        $me = Auth::user();
        $lic = License::forCompany($cid);
        $html = self::mailBody('New plan payment to verify', [
            'Paid by'          => (string)$request->input('payer_name'),
            'Payer phone'      => (string)$request->input('payer_phone'),
            'Submitted by'     => ($me['full_name'] ?? '') . ' · ' . ($me['email'] ?? ''),
            'Company'          => $company['name'] . ' (' . $company['code'] . ')',
            'Company phone'    => $company['phone'] ?: '—',
            'Plan'             => $plan['name'] . ($plan['duration_days'] ? " · {$plan['duration_days']} days" : ' · lifetime'),
            'Amount'           => $amount,
            'Transaction ID'   => $txn,
            'Paid on'          => date('d M Y, h:i A'),
            'Current licence'  => ($lic['plan_label'] ?? '—') . ($lic && $lic['expires_at'] ? ' · ends ' . date('d M Y', strtotime($lic['expires_at'])) : ''),
            'Note'             => $note ?? '—',
        ], '<a href="' . htmlspecialchars($proofLink) . '" style="display:inline-block;background:#4f46e5;color:#fff;padding:8px 14px;border-radius:6px;text-decoration:none">View payment screenshot</a>'
           . '<br><br>Approve or reject it in <b>Super Admin → Licence Management → Payment history</b>'
           . ' (or CloudHawk <b>Subscription → Payment history</b>).');
        foreach ($to as $email) {
            \App\Support\Mailer::send($email, "Plan payment: {$company['name']} — {$plan['name']} ({$amount})", $html);
        }
        // The customer: in-app + email receipt that the payment is under verification.
        Notification::create(['user_id' => (int)Auth::id(), 'type' => 'plan_request', 'title' => 'Payment submitted',
            'message' => "{$plan['name']} plan · {$amount} (Txn {$txn}) is being verified."]);
        \App\Support\Mailer::send($me['email'], "We received your payment — {$plan['name']} plan", self::mailBody(
            'Payment received — under verification', [
                'Company' => $company['name'], 'Plan' => $plan['name'], 'Amount' => $amount, 'Transaction ID' => $txn,
            ], 'Your plan is activated as soon as the CloudHawk team verifies the payment. You will get an email then.'));

        Activity::log(Auth::id(), 'plan.request', 'plan_requests', (string)$id, $msg, $request->ip());
        Response::success(self::pendingFor($cid), 'Payment submitted. Your plan is activated once CloudHawk verifies it.', 201);
    }

    /**
     * POST /license/requests/{id}/approve · /platform/plan-requests/{id}/approve
     * Payment verified → issue the plan's licence (price + user limit of the plan).
     */
    public function approveRequest(Request $request): void
    {
        self::guardManage();
        $req = Database::fetch("SELECT * FROM plan_requests WHERE id = ? AND status = 'pending'", [(int)$request->params['id']]);
        if (!$req) {
            Response::error('Request not found or already answered.', 404);
        }
        $plan = License::plans()[$req['plan_key']] ?? null;
        if (!$plan) {
            Response::error('That plan no longer exists — issue a licence manually.', 422);
        }
        $lic = License::issue((int)$req['company_id'], $req['plan_key'],
            $plan['max_employees'] !== null ? (int)$plan['max_employees'] : null,
            $req['amount'] !== null ? (float)$req['amount'] : (float)$plan['price'],
            $req['transaction_id'] ? 'Txn ' . $req['transaction_id'] : null, (int)Auth::id());
        $company = Database::fetch('SELECT * FROM companies WHERE id = ?', [$req['company_id']]);
        $exp = $lic['expires_at'] ? date('d M Y', strtotime($lic['expires_at'])) : 'never (lifetime)';
        if ($req['requested_by']) {
            Notification::create(['user_id' => (int)$req['requested_by'], 'type' => 'plan_request', 'title' => 'Plan activated',
                'message' => "{$plan['name']} plan is active — valid until {$exp}."]);
        }
        self::mailRequester($req, "Your {$plan['name']} plan is active", self::mailBody('Payment approved — plan activated', [
            'Company' => $company['name'], 'Plan' => $plan['name'], 'Licence key' => $lic['license_key'], 'Valid until' => $exp,
        ], 'Thank you! You can keep using CloudHawk without interruption.'));
        Activity::log(Auth::id(), 'plan.request.approve', 'plan_requests', (string)$req['id'],
            "Approved {$plan['name']} for {$company['code']} ({$lic['license_key']})", $request->ip());
        Response::success(['license' => $lic, 'company' => $company], 'Payment approved — plan activated.');
    }

    /** DELETE /license/request — withdraw the open plan request. */
    public function cancelRequest(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        Database::run("UPDATE plan_requests SET status = 'cancelled' WHERE company_id = ? AND status = 'pending'", [Tenant::require()]);
        Response::success(null, 'Plan request withdrawn.');
    }

    /** POST /license/requests/{id}/reject · /platform/plan-requests/{id}/reject {note?} */
    public function rejectRequest(Request $request): void
    {
        self::guardManage();
        $req = Database::fetch("SELECT * FROM plan_requests WHERE id = ? AND status = 'pending'", [(int)$request->params['id']]);
        if (!$req) {
            Response::error('Request not found or already answered.', 404);
        }
        $note = mb_substr(trim((string)$request->input('note', '')), 0, 255) ?: null;
        Database::run("UPDATE plan_requests SET status = 'rejected', reviewed_by = ?, reviewed_at = NOW(), review_note = ? WHERE id = ?",
            [Auth::id(), $note, $req['id']]);
        if ($req['requested_by']) {
            Notification::create(['user_id' => (int)$req['requested_by'], 'type' => 'plan_request', 'title' => 'Plan payment rejected',
                'message' => License::label($req['plan_key']) . ' plan was not activated' . ($note ? ": {$note}" : '.')]);
        }
        self::mailRequester($req, License::label($req['plan_key']) . ' plan payment was rejected', self::mailBody('Payment rejected', [
            'Plan' => License::label($req['plan_key']), 'Transaction ID' => $req['transaction_id'] ?? '—', 'Reason' => $note ?? '—',
        ], 'The plan was not activated. Please check the payment and submit it again, or reply to this email.'));
        Activity::log(Auth::id(), 'plan.request.reject', 'plan_requests', (string)$req['id'], $note, $request->ip());
        Response::success(null, 'Request declined.');
    }

    /** GET /payment-settings · /platform/payment-settings — the QR + UPI details shown on the payment screen. */
    public function paymentSettings(Request $request): void
    {
        Response::success(self::payment());
    }

    /** POST /plans/payment-settings · /platform/payment-settings (multipart: qr?, payment_* fields) */
    public function savePaymentSettings(Request $request): void
    {
        self::guardManage();
        foreach (['payment_payee_name', 'payment_upi_id', 'payment_instructions', 'payment_notify_email'] as $k) {
            if (array_key_exists($k, $request->body)) {
                self::setSetting($k, mb_substr(trim((string)$request->input($k)), 0, 1000));
            }
        }
        $qr = $request->files['qr'] ?? null;
        if ($qr && ($qr['error'] ?? UPLOAD_ERR_NO_FILE) === UPLOAD_ERR_OK) {
            try {
                self::setSetting('payment_qr', \App\Support\Uploader::fromUpload($qr, 'payments', 'qr'));
            } catch (\Throwable $e) {
                Response::error('Validation failed.', 422, ['qr' => ['Upload the QR as a JPG, PNG or WEBP image.']]);
            }
        }
        if ($request->input('remove_qr')) {
            self::setSetting('payment_qr', '');
        }
        Activity::log(Auth::id(), 'payment.settings', 'platform_settings', null, null, $request->ip());
        Response::success(self::payment(), 'Payment details saved.');
    }

    /** POST /plans/payment-settings/test-email · /platform/payment-settings/test-email {to?} — check the mail setup. */
    public function testEmail(Request $request): void
    {
        self::guardManage();
        $to = trim((string)$request->input('to', '')) ?: (self::setting('payment_notify_email') ?: (Auth::user()['email'] ?? ''));
        if (!filter_var($to, FILTER_VALIDATE_EMAIL)) {
            Response::error('Validation failed.', 422, ['to' => ['Enter a valid email address.']]);
        }
        if (!env('MAIL_HOST')) {
            Response::error('Email is not configured: MAIL_HOST is empty in backend/.env, so mails are only written to storage/logs/mail.log.', 422);
        }
        $ok = \App\Support\Mailer::send($to, 'CloudHawk test email', self::mailBody('Test email', [
            'Sent to' => $to, 'Sent at' => date('d M Y, h:i A'),
        ], 'If you can read this, payment alerts will reach this inbox.'));
        if (!$ok) {
            $err = (string)\App\Support\Mailer::$lastError;
            $hint = str_contains($err, '535') || str_contains($err, 'Username and Password')
                ? ' Gmail rejected the login: create a Gmail App Password (Google Account → Security → 2-Step Verification → App passwords) and put it in MAIL_PASS in backend/.env.'
                : '';
            Response::error('Email could not be sent: ' . $err . '.' . $hint, 502);
        }
        Response::success(['to' => $to], "Test email sent to {$to}. Check the inbox (and spam).");
    }

    // ---- shared ------------------------------------------------------------

    /** Payment details for the pay screen. */
    public static function payment(): array
    {
        return [
            'payee_name'   => self::setting('payment_payee_name', 'CloudHawk'),
            'upi_id'       => self::setting('payment_upi_id', ''),
            'qr'           => self::setting('payment_qr', ''),
            'instructions' => self::setting('payment_instructions', ''),
            'notify_email' => License::isOwnerAdmin() || Auth::role() === 'platform_admin' ? self::setting('payment_notify_email', '') : null,
        ];
    }

    private static function setting(string $key, string $default = ''): string
    {
        try {
            $v = Database::scalar('SELECT value FROM platform_settings WHERE key_name = ?', [$key]);
        } catch (\Throwable $e) {
            return $default;
        }
        return $v === false || $v === null ? $default : (string)$v;
    }

    private static function setSetting(string $key, string $value): void
    {
        Database::run('INSERT INTO platform_settings (key_name, value) VALUES (?,?) ON DUPLICATE KEY UPDATE value = VALUES(value)', [$key, $value]);
    }

    /** Email the person who submitted the request (falls back to the company's admins). */
    private static function mailRequester(array $req, string $subject, string $html): void
    {
        $to = $req['requested_by'] ? Database::fetchAll('SELECT email FROM users WHERE id = ?', [$req['requested_by']]) : [];
        if (!$to) {
            $to = Database::fetchAll("SELECT email FROM users WHERE company_id = ? AND role_id = 1 AND status = 'active'", [$req['company_id']]);
        }
        foreach (array_column($to, 'email') as $email) {
            \App\Support\Mailer::send($email, $subject, $html);
        }
    }

    /** Simple branded email: heading + key/value table + footer line. */
    private static function mailBody(string $title, array $rows, string $footer): string
    {
        $tr = '';
        foreach ($rows as $k => $v) {
            $tr .= '<tr><td style="padding:6px 12px;color:#64748b">' . htmlspecialchars((string)$k) . '</td>'
                 . '<td style="padding:6px 12px;font-weight:600">' . htmlspecialchars((string)$v) . '</td></tr>';
        }
        return "<div style='font-family:Arial,sans-serif;max-width:560px'>
            <h2 style='color:#4f46e5;margin-bottom:8px'>" . htmlspecialchars($title) . "</h2>
            <table style='border-collapse:collapse;background:#f8fafc;border-radius:8px'>{$tr}</table>
            <p style='color:#334155'>{$footer}</p>
            <p style='color:#94a3b8;font-size:12px'>CloudHawk · GeoAttend Pro</p></div>";
    }

    /** The company's open plan request (plan name + payment details), or null. */
    public static function pendingFor(int $companyId): ?array
    {
        try {
            $r = Database::fetch("SELECT id, plan_key, note, payer_name, payer_phone, transaction_id, proof_path, amount, created_at
                                  FROM plan_requests WHERE company_id = ? AND status = 'pending' ORDER BY id DESC LIMIT 1", [$companyId]);
        } catch (\Throwable $e) {
            return null;
        }
        if ($r) {
            $r['plan_label'] = License::label($r['plan_key']);
        }
        return $r ?: null;
    }

    /**
     * GET /license/payments · /platform/payments — every plan payment submitted
     * (all companies, incl. deleted ones) + totals. ?status=&q=
     */
    public function payments(Request $request): void
    {
        self::guardManage();
        $where = ["r.status <> 'cancelled' OR r.transaction_id IS NOT NULL"];
        $args = [];
        $status = (string)($request->query['status'] ?? '');
        if (in_array($status, ['pending', 'approved', 'rejected', 'cancelled'], true)) {
            $where = ['r.status = ?'];
            $args[] = $status;
        }
        $q = trim((string)($request->query['q'] ?? ''));
        if ($q !== '') {
            $where[] = '(c.name LIKE ? OR c.code LIKE ? OR r.transaction_id LIKE ? OR r.payer_name LIKE ? OR r.payer_phone LIKE ?)';
            array_push($args, ...array_fill(0, 5, '%' . $q . '%'));
        }
        $rows = Database::fetchAll(
            'SELECT r.*, c.name AS company_name, c.code AS company_code, c.status AS company_status,
                    rb.full_name AS requested_by_name, rv.full_name AS reviewed_by_name
             FROM plan_requests r
             JOIN companies c ON c.id = r.company_id
             LEFT JOIN users rb ON rb.id = r.requested_by
             LEFT JOIN users rv ON rv.id = r.reviewed_by
             WHERE (' . implode(') AND (', $where) . ')
             ORDER BY r.id DESC LIMIT 500',
            $args
        );
        foreach ($rows as &$r) {
            $r['plan_label'] = License::label($r['plan_key']);
        }
        unset($r);
        $sum = Database::fetch(
            "SELECT COALESCE(SUM(CASE WHEN status = 'approved' THEN amount END),0) AS received,
                    COALESCE(SUM(CASE WHEN status = 'approved' AND created_at >= DATE_FORMAT(NOW(), '%Y-%m-01') THEN amount END),0) AS received_month,
                    COALESCE(SUM(CASE WHEN status = 'pending' THEN amount END),0) AS pending_amount,
                    SUM(status = 'pending') AS pending, SUM(status = 'approved') AS approved, SUM(status = 'rejected') AS rejected
             FROM plan_requests WHERE transaction_id IS NOT NULL"
        ) ?: [];
        Response::success([
            'payments' => $rows,
            'summary'  => [
                'received'       => (float)($sum['received'] ?? 0),
                'received_month' => (float)($sum['received_month'] ?? 0),
                'pending_amount' => (float)($sum['pending_amount'] ?? 0),
                'pending'        => (int)($sum['pending'] ?? 0),
                'approved'       => (int)($sum['approved'] ?? 0),
                'rejected'       => (int)($sum['rejected'] ?? 0),
            ],
        ]);
    }

    /** One company's own payment history (newest first). */
    public static function paymentsFor(int $companyId): array
    {
        try {
            $rows = Database::fetchAll(
                "SELECT id, plan_key, amount, payer_name, transaction_id, proof_path, status, review_note, created_at, reviewed_at
                 FROM plan_requests WHERE company_id = ? AND transaction_id IS NOT NULL ORDER BY id DESC LIMIT 100", [$companyId]);
        } catch (\Throwable $e) {
            return [];
        }
        foreach ($rows as &$r) {
            $r['plan_label'] = License::label($r['plan_key']);
        }
        unset($r);
        return $rows;
    }

    /** The company's most recent answered request (to show "approved"/"rejected: reason"), or null. */
    public static function lastAnsweredFor(int $companyId): ?array
    {
        try {
            $r = Database::fetch("SELECT id, plan_key, status, review_note, transaction_id, reviewed_at FROM plan_requests
                                  WHERE company_id = ? AND status IN ('approved','rejected') ORDER BY id DESC LIMIT 1", [$companyId]);
        } catch (\Throwable $e) {
            return null;
        }
        if ($r) {
            $r['plan_label'] = License::label($r['plan_key']);
        }
        return $r ?: null;
    }

    /** API shape of a plan row: numbers typed, features as a list. */
    public static function present(array $p): array
    {
        return [
            'id'            => isset($p['id']) ? (int)$p['id'] : null,
            'key'           => $p['plan_key'],
            'name'          => $p['name'],
            'duration_days' => $p['duration_days'] !== null ? (int)$p['duration_days'] : null,
            'price'         => (float)$p['price'],
            'max_employees' => $p['max_employees'] !== null ? (int)$p['max_employees'] : null,
            'features'      => array_values(array_filter(array_map('trim', preg_split('/\r?\n/', (string)($p['features'] ?? ''))))),
            'highlight'     => (int)($p['highlight'] ?? 0) === 1,
            'is_active'     => (int)($p['is_active'] ?? 1) === 1,
            'sort_order'    => (int)($p['sort_order'] ?? 0),
        ];
    }

    private static function guardManage(): void
    {
        if (!(Auth::role() === 'platform_admin' || License::isOwnerAdmin())) {
            Response::error('You do not have permission to perform this action.', 403);
        }
    }

    private static function find(int $id): array
    {
        $p = Database::fetch('SELECT * FROM plans WHERE id = ?', [$id]);
        if (!$p) {
            Response::error('Plan not found.', 404);
        }
        return $p;
    }

    private static function validated(Request $request): array
    {
        $v = new Validator($request->body, ['name' => 'required|max:60']);
        if ($v->fails()) {
            Response::error('Validation failed.', 422, $v->errors());
        }
        $days = $request->input('duration_days');
        $max  = $request->input('max_employees');
        $features = $request->input('features', '');
        if (is_array($features)) {
            $features = implode("\n", $features);
        }
        return [
            'name'          => trim((string)$request->input('name')),
            'duration_days' => ($days === null || $days === '' || (int)$days <= 0) ? null : min(3650, (int)$days),
            'price'         => round(max(0, (float)$request->input('price', 0)), 2),
            'max_employees' => ($max === null || $max === '' || (int)$max <= 0) ? null : (int)$max,
            'features'      => mb_substr(trim((string)$features), 0, 2000),
            'highlight'     => $request->input('highlight') ? 1 : 0,
            'is_active'     => $request->input('is_active', 1) ? 1 : 0,
            'sort_order'    => (int)$request->input('sort_order', 0),
        ];
    }

    /** A new, unused key from the plan name, e.g. "Gold Plus" → gold_plus. */
    private static function keyFor(string $name): string
    {
        $base = substr(trim(preg_replace('/[^a-z0-9]+/', '_', strtolower($name)), '_'), 0, 16) ?: 'plan';
        $key = $base;
        for ($i = 2; License::exists($key); $i++) {
            $key = substr($base, 0, 16) . '_' . $i;
        }
        return $key;
    }
}
