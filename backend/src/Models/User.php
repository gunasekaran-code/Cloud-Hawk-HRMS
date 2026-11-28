<?php

declare(strict_types=1);

namespace App\Models;

use App\Core\Database;
use App\Support\Tenant;

final class User extends BaseModel
{
    protected static string $table = 'users';
    protected static ?string $tenantColumn = 'company_id';
    protected static array $fillable = [
        'employee_code', 'full_name', 'email', 'phone', 'password_hash',
        'role_id', 'department_id', 'designation_id', 'shift_id', 'manager_id',
        'address', 'joining_date', 'monthly_salary', 'date_of_birth',
        'profile_photo', 'face_descriptor', 'status', 'must_change_password',
        'qr_token', 'last_seen_at', 'signature_image', 'company_id',
    ];

    /**
     * Every user needs a qr_token — it is the key for their public employee
     * card at /emp/{token}. Generated here rather than at each call site so no
     * creation path (admin form, CSV import, an approved change request) can
     * miss it and leave the QR pointing at /emp/null.
     */
    public static function create(array $data): int
    {
        if (empty($data['qr_token'])) {
            $data['qr_token'] = bin2hex(random_bytes(16));
        }
        return parent::create($data);
    }

    /**
     * Mint card tokens for any users still missing one — accounts created by an
     * older build that did not set qr_token. Idempotent and a no-op once every
     * row has a token, so it is safe to call whenever the employee list loads.
     */
    public static function backfillQrTokens(): void
    {
        $rows = Database::fetchAll("SELECT id FROM users WHERE qr_token IS NULL OR qr_token = ''");
        foreach ($rows as $row) {
            Database::run('UPDATE users SET qr_token = ? WHERE id = ?', [bin2hex(random_bytes(16)), (int)$row['id']]);
        }
    }

    public static function findByEmail(string $email): ?array
    {
        return Database::fetch('SELECT * FROM users WHERE email = ?', [$email]);
    }

    /** Joined view for listings (role/department/designation names), current company only. */
    public static function detailed(int $id): ?array
    {
        $scope = Tenant::id() !== null ? ' AND ' . Tenant::col('u') : '';
        return Database::fetch(
            'SELECT u.*, r.name AS role_name, r.slug AS role_slug, c.name AS company_name,
                    d.name AS department_name, dg.name AS designation_name,
                    s.name AS shift_name, s.start_time AS shift_start, s.end_time AS shift_end,
                    m.full_name AS manager_name,
                    (SELECT COUNT(*) FROM users sub WHERE sub.manager_id = u.id) AS subordinate_count
             FROM users u
             JOIN roles r ON r.id = u.role_id
             LEFT JOIN departments d ON d.id = u.department_id
             LEFT JOIN designations dg ON dg.id = u.designation_id
             LEFT JOIN shifts s ON s.id = u.shift_id
             LEFT JOIN users m ON m.id = u.manager_id
             LEFT JOIN companies c ON c.id = u.company_id
             WHERE u.id = ?' . $scope,
            [$id]
        );
    }

    /** Paginated + filtered employee listing. */
    public static function paginate(array $filters, int $page, int $perPage): array
    {
        $where  = [Tenant::col('u')];
        $params = [];

        if (!empty($filters['search'])) {
            $where[] = '(u.full_name LIKE ? OR u.email LIKE ? OR u.employee_code LIKE ? OR u.phone LIKE ?)';
            $like = '%' . $filters['search'] . '%';
            array_push($params, $like, $like, $like, $like);
        }
        if (!empty($filters['department_id'])) {
            $where[] = 'u.department_id = ?';
            $params[] = $filters['department_id'];
        }
        if (!empty($filters['designation_id'])) {
            $where[] = 'u.designation_id = ?';
            $params[] = $filters['designation_id'];
        }
        if (!empty($filters['role_id'])) {
            $where[] = 'u.role_id = ?';
            $params[] = $filters['role_id'];
        }
        if (!empty($filters['status'])) {
            $where[] = 'u.status = ?';
            $params[] = $filters['status'];
        }

        $whereSql = implode(' AND ', $where);
        $total = (int)Database::scalar("SELECT COUNT(*) FROM users u WHERE {$whereSql}", $params);

        $offset = ($page - 1) * $perPage;
        $rows = Database::fetchAll(
            "SELECT u.id, u.employee_code, u.qr_token, u.full_name, u.email, u.phone,
                    u.status, u.joining_date, u.profile_photo,
                    r.name AS role_name, d.name AS department_name, dg.name AS designation_name
             FROM users u
             JOIN roles r ON r.id = u.role_id
             LEFT JOIN departments d ON d.id = u.department_id
             LEFT JOIN designations dg ON dg.id = u.designation_id
             WHERE {$whereSql}
             ORDER BY u.id DESC
             LIMIT {$perPage} OFFSET {$offset}",
            $params
        );

        return [
            'data' => $rows,
            'meta' => [
                'page'        => $page,
                'per_page'    => $perPage,
                'total'       => $total,
                'total_pages' => (int)ceil($total / $perPage),
            ],
        ];
    }

    /** Direct reports of a manager, with today's attendance status. */
    public static function team(int $managerId, string $date): array
    {
        return Database::fetchAll(
            'SELECT u.id, u.employee_code, u.full_name, u.email, u.profile_photo, u.status,
                    d.name AS department_name, dg.name AS designation_name, s.name AS shift_name,
                    a.check_in_time, a.check_out_time, a.status AS attendance_status,
                    a.is_late, a.working_minutes
             FROM users u
             LEFT JOIN departments d ON d.id = u.department_id
             LEFT JOIN designations dg ON dg.id = u.designation_id
             LEFT JOIN shifts s ON s.id = u.shift_id
             LEFT JOIN attendance a ON a.user_id = u.id AND a.attendance_date = ?
             WHERE u.manager_id = ? AND ' . Tenant::col('u') . '
             ORDER BY u.full_name',
            [$date, $managerId]
        );
    }

    /** Candidate managers for assignment dropdowns (admins + HR + anyone already managing). */
    public static function managerOptions(): array
    {
        return Database::fetchAll(
            "SELECT id, full_name, employee_code FROM users
             WHERE status = 'active' AND " . Tenant::col() . " ORDER BY full_name"
        );
    }

    /**
     * Next sequential employee code within a company, using the company's
     * code as the prefix (CloudHawk = CLHK):
     *   • Company Admin (role 1)        → CLHK-ADM001, CLHK-ADM002, …
     *   • HR (2) & staff (3, …)         → CLHK001, CLHK002, …
     * The ADM series is reserved for company admins; HR and employees share
     * one series that always starts at 001. Codes are unique per company.
     */
    public static function nextEmployeeCode(int $roleId = 3, ?int $companyId = null): string
    {
        $companyId ??= Tenant::require();
        $prefix = (string)(Database::scalar('SELECT code FROM companies WHERE id = ?', [$companyId]) ?: 'EMP');
        $len = strlen($prefix);
        if ($roleId === 1) {
            $max = (int)Database::scalar(
                'SELECT MAX(CAST(SUBSTRING(employee_code, ?) AS UNSIGNED)) FROM users
                 WHERE company_id = ? AND employee_code LIKE ?',
                [$len + 5, $companyId, $prefix . '-ADM%']
            );
            return $prefix . '-ADM' . str_pad((string)($max + 1), 3, '0', STR_PAD_LEFT);
        }
        $max = (int)Database::scalar(
            'SELECT MAX(CAST(SUBSTRING(employee_code, ?) AS UNSIGNED)) FROM users
             WHERE company_id = ? AND employee_code LIKE ? AND employee_code NOT LIKE ?',
            [$len + 1, $companyId, $prefix . '%', $prefix . '-%']
        );
        return $prefix . str_pad((string)($max + 1), 3, '0', STR_PAD_LEFT);
    }
}
