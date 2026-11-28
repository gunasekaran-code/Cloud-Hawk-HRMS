<?php

declare(strict_types=1);

namespace App\Controllers;

use App\Core\Auth;
use App\Core\Database;
use App\Core\Request;
use App\Core\Response;
use App\Core\Validator;
use App\Models\HrLetter;
use App\Models\Notification;
use App\Support\Activity;
use App\Support\Guard;
use App\Support\Settings;

/**
 * HR letters — offer, appointment, experience, relieving, salary certificate, …
 * Auto-fills a template from employee + payroll data; HR edits and issues.
 */
final class HrLetterController
{
    private const TYPES = ['offer', 'appointment', 'experience', 'relieving', 'salary_certificate', 'warning', 'custom'];

    /** GET /hr-letters?user_id= — own (employee) or all/by-user (admin). */
    public function index(Request $request): void
    {
        $userId = Auth::id();
        if (Guard::isAdmin()) {
            $userId = isset($request->query['user_id']) ? (int)$request->query['user_id'] : null;
        }
        Response::success(HrLetter::listAll($userId));
    }

    /** GET /hr-letters/template?user_id=&type= — generated draft (admin). */
    public function template(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $userId = (int)($request->query['user_id'] ?? 0);
        $type   = (string)($request->query['type'] ?? 'custom');
        $emp    = self::employee($userId);
        if (!$emp) Response::error('Employee not found.', 404);
        Response::success(self::build($type, $emp));
    }

    /** POST /hr-letters — issue/save a letter (admin). */
    public function store(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $v = new Validator($request->body, [
            'user_id' => 'required|integer',
            'type'    => 'required',
            'body'    => 'required',
        ]);
        if ($v->fails()) Response::error('Validation failed.', 422, $v->errors());

        $type = (string)$request->input('type');
        if (!in_array($type, self::TYPES, true)) $type = 'custom';

        // Super Admin issues directly (auto-signed). HR/Admin creates a pending
        // letter that Super Admin must approve & sign.
        $isSuper = Guard::isSuperAdmin();
        \App\Support\Tenant::assertUser((int)$request->input('user_id'));
        $data = [
            'user_id'      => (int)$request->input('user_id'),
            'type'         => $type,
            'reference_no' => $request->input('reference_no') ?: self::refNo($type),
            'subject'      => $request->input('subject') ?: null,
            'body'         => (string)$request->input('body'),
            'issued_by'    => Auth::id(),
            'issued_at'    => $request->input('issued_at') ?: date('Y-m-d'),
            'status'       => $isSuper ? 'approved' : 'pending',
        ];
        $id = HrLetter::create($data);

        if ($isSuper) {
            self::applySignature($id, Auth::id());
            $msg = 'Letter issued & signed.';
        } else {
            // Notify all super admins that a letter needs approval.
            foreach (Database::fetchAll("SELECT id FROM users WHERE role_id = 1 AND status = 'active' AND " . \App\Support\Tenant::col()) as $sa) {
                Notification::push((int)$sa['id'], 'approval', 'HR letter awaiting approval',
                    (Auth::user()['full_name'] ?? 'HR') . ' submitted a ' . str_replace('_', ' ', $type) . ' for approval.');
            }
            $msg = 'Letter submitted for Company Admin approval.';
        }
        Activity::log(Auth::id(), 'hr_letter.issue', 'hr_letters', (string)$id, $type, $request->ip());
        Response::success(HrLetter::detail($id), $msg, 201);
    }

    /** PATCH /hr-letters/{id}/approve — Super Admin approves & digitally signs. */
    public function approve(Request $request): void
    {
        Guard::allow(['super_admin']);
        $id = (int)$request->params['id'];
        $letter = HrLetter::find($id);
        if (!$letter) Response::error('Letter not found.', 404);
        if ($letter['status'] === 'approved') Response::error('Already approved.', 422);

        self::applySignature($id, Auth::id());
        Notification::push((int)$letter['issued_by'], 'approval', 'HR letter approved',
            'Your ' . str_replace('_', ' ', $letter['type']) . ' was approved & signed.');
        Activity::log(Auth::id(), 'hr_letter.approve', 'hr_letters', (string)$id, null, $request->ip());
        Response::success(HrLetter::detail($id), 'Letter approved & signed.');
    }

    /** PATCH /hr-letters/{id}/reject — Super Admin rejects with a note. */
    public function reject(Request $request): void
    {
        Guard::allow(['super_admin']);
        $id = (int)$request->params['id'];
        $letter = HrLetter::find($id);
        if (!$letter) Response::error('Letter not found.', 404);

        HrLetter::update($id, [
            'status'      => 'rejected',
            'approved_by' => Auth::id(),
            'approved_at' => date('Y-m-d H:i:s'),
            'review_note' => $request->input('review_note') ?: $request->input('admin_remarks') ?: null,
        ]);
        Notification::push((int)$letter['issued_by'], 'approval', 'HR letter rejected',
            'Your ' . str_replace('_', ' ', $letter['type']) . ' was rejected.');
        Activity::log(Auth::id(), 'hr_letter.reject', 'hr_letters', (string)$id, null, $request->ip());
        Response::success(HrLetter::detail($id), 'Letter rejected.');
    }

    /**
     * Stamp a letter with the approver's digital signature: their name plus a
     * tamper-evident verification hash derived from the letter + signer + time.
     */
    private static function applySignature(int $letterId, int $approverId): void
    {
        $signer = \App\Models\User::find($approverId);
        $when = date('Y-m-d H:i:s');
        $hash = strtoupper(substr(hash('sha256', $letterId . '|' . $approverId . '|' . $when . '|' . (\App\Support\Tenant::company()['name'] ?? 'CloudHawk')), 0, 12));
        HrLetter::update($letterId, [
            'status'          => 'approved',
            'approved_by'     => $approverId,
            'approved_at'     => $when,
            'signature'       => $signer['full_name'] ?? 'Authorized Signatory',
            'signature_image' => $signer['signature_image'] ?? null, // snapshot the real signature
            'signature_hash'  => $hash,
            'review_note'     => null,
        ]);
    }

    /** DELETE /hr-letters/{id} — admin. */
    public function destroy(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $id = (int)$request->params['id'];
        if (!HrLetter::find($id)) Response::error('Letter not found.', 404);
        HrLetter::delete($id);
        Response::success(null, 'Letter deleted.');
    }

    // ---- template engine ---------------------------------------------------

    /** Employee row with designation/department names + salary. */
    private static function employee(int $userId): ?array
    {
        return Database::fetch(
            "SELECT u.id, u.full_name, u.employee_code, u.email, u.joining_date, u.monthly_salary,
                    g.name AS designation, d.name AS department
             FROM users u
             LEFT JOIN designations g ON g.id = u.designation_id
             LEFT JOIN departments d ON d.id = u.department_id
             WHERE u.id = ? AND " . \App\Support\Tenant::col('u'),
            [$userId]
        );
    }

    private static function refNo(string $type): string
    {
        $prefix = strtoupper(substr(preg_replace('/[^a-z]/i', '', $type) ?: 'HR', 0, 3));
        return (\App\Support\Tenant::company()['code'] ?? 'CLHK') . '/' . $prefix . '/' . date('Y') . '/' . str_pad((string)random_int(1, 9999), 4, '0', STR_PAD_LEFT);
    }

    /** Build {subject, body, reference_no} for a letter type from employee data. */
    private static function build(string $type, array $e): array
    {
        $company = \App\Support\Tenant::company()['name'] ?? 'CloudHawk';
        $today   = date('d M Y');
        $name    = $e['full_name'];
        $desig   = $e['designation'] ?: 'Employee';
        $dept    = $e['department'] ?: '—';
        $doj     = $e['joining_date'] ? date('d M Y', strtotime((string)$e['joining_date'])) : '—';
        $code    = $e['employee_code'];
        $salary  = $e['monthly_salary'] !== null ? '₹' . number_format((float)$e['monthly_salary'], 2) : '—';
        $annual  = $e['monthly_salary'] !== null ? '₹' . number_format((float)$e['monthly_salary'] * 12, 2) : '—';
        $ref     = self::refNo($type);

        $subjects = [
            'offer'              => 'Offer of Employment',
            'appointment'        => 'Letter of Appointment',
            'experience'         => 'Experience Certificate',
            'relieving'          => 'Relieving Letter',
            'salary_certificate' => 'Salary Certificate',
            'warning'            => 'Warning Letter',
            'custom'             => '',
        ];
        $subject = $subjects[$type] ?? '';

        switch ($type) {
            case 'offer':
                // Blocks the app lays out specially: "Label: value" lines become
                // a details table, a short line ending in ":" a section heading,
                // and "1. …" lines a numbered list. The app prints the sign-off
                // ("For …", signatory, candidate acceptance) under the body.
                $body = "Date: {$today}\nRef: {$ref}\n\nDear {$name},\n\n"
                    . "Further to your application and the subsequent discussions, we are delighted to offer you "
                    . "employment with {$company} on the terms set out below. We were impressed with your skills and "
                    . "experience, and we are confident that you will be a valuable addition to our team.\n\n"
                    . "Position: {$desig}\n"
                    . "Department: {$dept}\n"
                    . "Date of Joining: {$doj}\n"
                    . "Gross Salary: {$salary} per month\n"
                    . "Annual CTC: {$annual}\n\n"
                    . "Terms and Conditions:\n\n"
                    . "1. Probation: You will be on probation as per company policy, after which your employment will be confirmed subject to satisfactory performance.\n"
                    . "2. Compensation: Your salary will be paid monthly and is subject to statutory deductions as applicable.\n"
                    . "3. Confidentiality: You shall keep all company and client information strictly confidential, during and after your employment.\n"
                    . "4. Verification: This offer is subject to satisfactory verification of your documents and references.\n\n"
                    . "Please sign and return a copy of this letter as a token of your acceptance. "
                    . "We look forward to welcoming you to {$company}.";
                break;
            case 'appointment':
                $body = "Date: {$today}\nRef: {$ref}\n\nDear {$name},\n\n"
                    . "With reference to your application and subsequent interview, we are pleased to appoint you as {$desig} "
                    . "in the {$dept} department at {$company}, effective {$doj}. Your employee code is {$code}.\n\n"
                    . "Your monthly remuneration is {$salary}. You will be governed by the company's policies and terms of employment.\n\n"
                    . "We welcome you aboard and wish you a long and successful career with us.\n\n"
                    . "For {$company},\nHR Department";
                break;
            case 'experience':
                $body = "Date: {$today}\nRef: {$ref}\n\nTO WHOMSOEVER IT MAY CONCERN\n\n"
                    . "This is to certify that {$name} (Employee Code: {$code}) was employed with {$company} as {$desig} "
                    . "in the {$dept} department from {$doj}.\n\n"
                    . "During the tenure, we found {$name} to be sincere, hardworking and professional in conduct.\n\n"
                    . "We wish them success in all future endeavours.\n\n"
                    . "For {$company},\nHR Department";
                break;
            case 'relieving':
                $body = "Date: {$today}\nRef: {$ref}\n\nDear {$name},\n\n"
                    . "This is to confirm that you have been relieved from your duties as {$desig} ({$dept}) at {$company}, "
                    . "and that your employment stands concluded as per company policy.\n\n"
                    . "We confirm that all company dues and responsibilities have been settled. We thank you for your contributions "
                    . "and wish you the very best.\n\n"
                    . "For {$company},\nHR Department";
                break;
            case 'salary_certificate':
                $body = "Date: {$today}\nRef: {$ref}\n\nTO WHOMSOEVER IT MAY CONCERN\n\n"
                    . "This is to certify that {$name} (Employee Code: {$code}) is employed with {$company} as {$desig} "
                    . "in the {$dept} department since {$doj}.\n\n"
                    . "Their current gross salary is {$salary} per month ({$annual} per annum).\n\n"
                    . "This certificate is issued on request for official purposes.\n\n"
                    . "For {$company},\nHR Department";
                break;
            case 'warning':
                $body = "Date: {$today}\nRef: {$ref}\n\nDear {$name},\n\n"
                    . "This letter serves as a formal warning regarding [state the issue]. You are advised to correct the said "
                    . "conduct with immediate effect, failing which the company may take further disciplinary action.\n\n"
                    . "For {$company},\nHR Department";
                break;
            default:
                $body = "Date: {$today}\nRef: {$ref}\n\nDear {$name},\n\n[Write the letter content here.]\n\n"
                    . "For {$company},\nHR Department";
        }

        return ['subject' => $subject, 'body' => $body, 'reference_no' => $ref];
    }
}
