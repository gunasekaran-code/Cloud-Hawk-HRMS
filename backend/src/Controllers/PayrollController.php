<?php

declare(strict_types=1);

namespace App\Controllers;

use App\Core\Auth;
use App\Core\Database;
use App\Core\Request;
use App\Core\Response;
use App\Core\Validator;
use App\Models\User;
use App\Services\PayrollService;
use App\Support\Activity;
use App\Support\Guard;
use App\Support\Tenant;

final class PayrollController
{
    /** GET /payroll?month=YYYY-MM[&user_id=] — payroll for all (admin) or one employee. */
    public function index(Request $request): void
    {
        $month = (string)($request->query['month'] ?? date('Y-m'));
        if (!preg_match('/^(\d{4})-(\d{2})$/', $month, $m)) {
            $month = date('Y-m');
            preg_match('/^(\d{4})-(\d{2})$/', $month, $m);
        }
        $year = (int)$m[1];
        $mon  = (int)$m[2];

        // Salary data is Super Admin only. Everyone else — employees AND
        // Admin/HR — may see nothing but their own payslip. Enforced here
        // rather than in the UI so it cannot be bypassed by calling the API
        // directly with a ?user_id= of someone else.
        if (!Guard::isSuperAdmin()) {
            $user = User::detailed(Auth::id());
            Response::success([
                'month'   => $month,
                'payroll' => [PayrollService::forEmployee($user, $year, $mon)],
            ]);
        }

        // Super Admin: one employee, or the whole active workforce.
        if ($request->query['user_id'] ?? null) {
            $user = User::detailed((int)$request->query['user_id']);
            if (!$user) {
                Response::error('Employee not found.', 404);
            }
            Response::success([
                'month'   => $month,
                'payroll' => [PayrollService::forEmployee($user, $year, $mon)],
            ]);
        }

        // Everyone on the payroll: employees AND Admin/HR staff. Only the Super
        // Admin (role 1) is left out, being the system owner account rather
        // than a salaried person.
        $employees = Database::fetchAll(
            'SELECT u.id, u.employee_code, u.full_name, u.monthly_salary, u.joining_date,
                    d.name AS department_name, dg.name AS designation_name
             FROM users u LEFT JOIN departments d ON d.id = u.department_id
             LEFT JOIN designations dg ON dg.id = u.designation_id
             WHERE u.role_id <> 1 AND u.status = "active" AND ' . \App\Support\Tenant::col('u') . ' ORDER BY u.full_name'
        );

        $rows = array_map(
            static fn($u) => PayrollService::forEmployee($u, $year, $mon),
            $employees
        );

        $totals = [
            'gross' => round(array_sum(array_map(static fn($row) => (float)$row['monthly_salary'] + (float)$row['additional_earnings'] + (float)$row['overtime_incentive'], $rows)), 2),
            'net'   => round(array_sum(array_column($rows, 'net_pay')), 2),
            'deductions' => round(array_sum(array_column($rows, 'deductions')), 2),
            'overtime'   => round(array_sum(array_column($rows, 'overtime_incentive')), 2),
            'count' => count($rows),
        ];

        Response::success(['month' => $month, 'payroll' => $rows, 'totals' => $totals]);
    }

    /** Save a Company Admin's employee/month-specific payslip adjustment. */
    public function saveOverride(Request $request): void
    {
        Guard::allow(['super_admin']);
        if (!PayrollService::overridesReady()) {
            Response::error('Payslip editing needs database migration phase 37. Run it once, then try again.', 503);
        }
        $userId = (int)($request->params['user_id'] ?? 0);
        Tenant::assertUser($userId);
        $period = trim((string)$request->input('pay_period'));
        if (!preg_match('/^\d{4}-(0[1-9]|1[0-2])$/', $period)) {
            Response::error('Choose a valid pay period.', 422, ['pay_period' => ['Choose a valid pay period.']]);
        }

        $v = new Validator($request->body, [
            'monthly_salary' => 'nullable|numeric', 'additional_earnings' => 'nullable|numeric',
            'other_deductions' => 'nullable|numeric', 'note' => 'nullable|max:500',
        ]);
        if ($v->fails()) Response::error('Validation failed.', 422, $v->errors());

        $number = static function (string $key, bool $nullable = false) use ($request): ?float {
            $value = $request->input($key);
            if ($nullable && ($value === null || $value === '')) return null;
            $amount = (float)($value ?? 0);
            if ($amount < 0 || $amount > 10000000) {
                Response::error('Amounts must be between 0 and 10,000,000.', 422, [$key => ['Enter a valid non-negative amount.']]);
            }
            return round($amount, 2);
        };
        $salary = $number('monthly_salary', true);
        $earnings = $number('additional_earnings') ?? 0.0;
        $deductions = $number('other_deductions') ?? 0.0;
        $note = trim((string)$request->input('note', ''));
        $companyId = Tenant::require();

        if ($salary === null && $earnings == 0.0 && $deductions == 0.0 && $note === '') {
            Database::run('DELETE FROM payroll_overrides WHERE company_id = ? AND user_id = ? AND pay_period = ?', [$companyId, $userId, $period]);
            $message = 'Payslip reset to the attendance-based calculation.';
        } else {
            Database::run(
                'INSERT INTO payroll_overrides (company_id, user_id, pay_period, salary_override, additional_earnings, other_deductions, note, updated_by)
                 VALUES (?,?,?,?,?,?,?,?) ON DUPLICATE KEY UPDATE salary_override = VALUES(salary_override),
                 additional_earnings = VALUES(additional_earnings), other_deductions = VALUES(other_deductions),
                 note = VALUES(note), updated_by = VALUES(updated_by)',
                [$companyId, $userId, $period, $salary, $earnings, $deductions, $note ?: null, Auth::id()]
            );
            $message = 'Payslip adjustment saved.';
        }
        Activity::log(Auth::id(), 'payroll.adjust', 'users', (string)$userId, "Updated payslip adjustment for {$period}", $request->ip());
        Response::success(null, $message);
    }
}
