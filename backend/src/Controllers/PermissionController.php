<?php

declare(strict_types=1);

namespace App\Controllers;

use App\Core\Auth;
use App\Core\Database;
use App\Core\Request;
use App\Core\Response;
use App\Core\Validator;
use App\Models\Attendance;
use App\Models\Notification;
use App\Models\Permission;
use App\Support\Activity;
use App\Support\Guard;

/**
 * Attendance permissions — short pre-approved late-in / early-out / step-out.
 * An approved permission excuses the lateness for that day.
 */
final class PermissionController
{
    /** GET /permissions — own (employee) or all (admin, ?user_id & ?status). */
    public function index(Request $request): void
    {
        $page    = max(1, (int)($request->query['page'] ?? 1));
        $perPage = min(100, max(5, (int)($request->query['per_page'] ?? 10)));
        $status  = $request->query['status'] ?? null;

        if (Guard::isAdmin()) {
            $userId = isset($request->query['user_id']) ? (int)$request->query['user_id'] : null;
        } else {
            $userId = Auth::id();
        }
        Response::success(Permission::listFor($userId, $status, $page, $perPage));
    }

    /** POST /permissions — employee requests a permission. */
    public function store(Request $request): void
    {
        $v = new Validator($request->body, [
            'permission_date' => 'required|date',
            'from_time'       => 'required',
            'to_time'         => 'required',
            'reason'          => 'required|max:500',
        ]);
        if ($v->fails()) {
            Response::error('Validation failed.', 422, $v->errors());
        }

        $date = (string)$request->input('permission_date');
        $from = self::time((string)$request->input('from_time'));
        $to   = self::time((string)$request->input('to_time'));
        if ($from === null || $to === null) {
            Response::error('Enter a valid time window.', 422, ['from_time' => ['Invalid time.']]);
        }
        if ($to <= $from) {
            Response::error('“To” time must be after the “From” time.', 422, ['to_time' => ['Invalid range.']]);
        }

        $type = (string)$request->input('type', 'short_leave');
        if (!in_array($type, ['late_arrival', 'early_departure', 'short_leave'], true)) {
            $type = 'short_leave';
        }

        $userId = Auth::id();
        if (Permission::pendingForDate($userId, $date)) {
            Response::error('You already have a pending permission for this date.', 409);
        }

        $id = Permission::create([
            'user_id'         => $userId,
            'permission_date' => $date,
            'from_time'       => $from,
            'to_time'         => $to,
            'type'            => $type,
            'reason'          => $request->input('reason'),
            'status'          => 'pending',
        ]);
        Activity::log($userId, 'permission.apply', 'attendance_permissions', (string)$id,
            "Permission for {$date} {$from}-{$to}", $request->ip());

        foreach (Database::fetchAll('SELECT id FROM users WHERE role_id IN (1,2) AND status = "active" AND ' . \App\Support\Tenant::col()) as $admin) {
            Notification::push((int)$admin['id'], 'permission_request', 'Permission request',
                Auth::user()['full_name'] . " requested permission on {$date} ({$from}–{$to}).");
        }

        Response::success(Permission::find($id), 'Permission request submitted.', 201);
    }

    /** PATCH /permissions/{id}/approve */
    public function approve(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $this->decide($request, 'approved');
    }

    /** PATCH /permissions/{id}/reject */
    public function reject(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $this->decide($request, 'rejected');
    }

    private function decide(Request $request, string $decision): void
    {
        $id = (int)$request->params['id'];
        $p  = Permission::find($id);
        if (!$p) {
            Response::error('Permission not found.', 404);
        }
        if ($p['status'] !== 'pending') {
            Response::error('This request has already been ' . $p['status'] . '.', 409);
        }

        Permission::update($id, [
            'status'        => $decision,
            'reviewed_by'   => Auth::id(),
            'reviewed_at'   => date('Y-m-d H:i:s'),
            'admin_remarks' => $request->input('admin_remarks'),
        ]);

        // On approval, excuse an already-recorded late arrival for that day.
        if ($decision === 'approved') {
            self::applyToAttendance($p);
        }

        Activity::log(Auth::id(), 'permission.' . $decision, 'attendance_permissions', (string)$id, null, $request->ip());
        Notification::push((int)$p['user_id'], 'permission_status', 'Permission ' . $decision,
            "Your permission for {$p['permission_date']} was {$decision}.", true);

        Response::success(Permission::find($id), 'Permission ' . $decision . '.');
    }

    /** Clear a late flag if the employee already checked in late that day. */
    private static function applyToAttendance(array $p): void
    {
        if (!in_array($p['type'], ['late_arrival', 'short_leave'], true)) {
            return;
        }
        $existing = Attendance::forUserOnDate((int)$p['user_id'], (string)$p['permission_date']);
        if (!$existing || (int)$existing['is_late'] !== 1) {
            return;
        }
        Attendance::update((int)$existing['id'], [
            'is_late' => 0,
            'status'  => $existing['status'] === 'late' ? 'present' : $existing['status'],
            'remarks' => 'Permission approved',
        ]);
    }

    /** Normalise "HH:MM" / "HH:MM:SS" to "HH:MM:SS", or null. */
    private static function time(string $val): ?string
    {
        $val = trim($val);
        if (preg_match('/^\d{2}:\d{2}$/', $val)) return $val . ':00';
        if (preg_match('/^\d{2}:\d{2}:\d{2}$/', $val)) return $val;
        return null;
    }
}
