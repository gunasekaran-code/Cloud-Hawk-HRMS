<?php

declare(strict_types=1);

namespace App\Controllers;

use App\Core\Auth;
use App\Core\Database;
use App\Core\Request;
use App\Core\Response;
use App\Models\Attendance;
use App\Models\Notification;
use App\Support\Activity;
use App\Support\Guard;
use App\Support\Tenant;

/**
 * Late check-in approval. The Super Admin gives approval permission to chosen
 * people (users.late_approver = 1). Then every late check-in, whoever it is,
 * arrives as "pending" for those approvers only. Approve → the late mark is
 * excused (present); reject → it stays late. No approver chosen → off.
 */
final class LateApprovalController
{
    /** GET /late-approval/users — every active employee with their approver flag. */
    public function users(Request $request): void
    {
        Guard::allow(['super_admin']);
        Attendance::ensureLateColumns();
        Response::success(Database::fetchAll(
            'SELECT u.id, u.full_name, u.employee_code, u.late_approval, u.late_approver, u.role_id, d.name AS department_name
             FROM users u LEFT JOIN departments d ON d.id = u.department_id
             WHERE u.role_id <> 1 AND u.status = "active" AND ' . Tenant::col('u') . '
             ORDER BY u.full_name'
        ));
    }

    /**
     * PUT /late-approval/users {approver_ids: []} — exactly these people approve
     * late check-ins; every late check-in (anyone) goes to them. [] = off.
     */
    public function saveUsers(Request $request): void
    {
        Guard::allow(['super_admin']);
        Attendance::ensureLateColumns();
        // Every late check-in goes to the approvers, so the old per-employee
        // "needs approval" list is no longer used.
        $c = Tenant::col();
        Database::run("UPDATE users SET late_approval = 0 WHERE late_approval = 1 AND {$c}");
        $rawA = $request->input('approver_ids', []);
        $approvers = is_array($rawA) ? array_values(array_unique(array_filter(array_map('intval', $rawA), fn($v) => $v > 0))) : [];
        Database::run("UPDATE users SET late_approver = 0 WHERE late_approver = 1 AND {$c}");
        if ($approvers) {
            $in = implode(',', array_fill(0, count($approvers), '?'));
            Database::run("UPDATE users SET late_approver = 1 WHERE role_id <> 1 AND status = 'active' AND {$c} AND id IN ($in)", $approvers);
        }

        Activity::log(Auth::id(), 'late_approval.users', 'users', null,
            'Late check-in approvers: ' . count($approvers), $request->ip());
        Response::success(['approvers' => count($approvers)], $approvers
            ? 'Saved — every late check-in now goes to ' . count($approvers) . ' approver(s).'
            : 'Late check-in approval turned off. Late check-ins are just recorded.');
    }

    /** PATCH /late-approval/{id}/approve — excuse the late mark. */
    public function approve(Request $request): void
    {
        $this->decide($request, 'approved');
    }

    /** PATCH /late-approval/{id}/reject — keep the day as late. */
    public function reject(Request $request): void
    {
        $this->decide($request, 'rejected');
    }

    private function decide(Request $request, string $decision): void
    {
        Attendance::ensureLateColumns();
        $id = (int)$request->params['id'];
        $row = Attendance::find($id);
        if (!$row || $row['late_status'] === null) {
            Response::error('Late check-in not found.', 404);
        }
        // Only the people given late-approval permission (for this employee) may decide.
        if (!in_array(Auth::id(), Attendance::lateApproversFor((int)$row['user_id']), true)) {
            Response::error('You do not have permission to approve this late check-in.', 403);
        }
        if ($row['late_status'] !== 'pending') {
            Response::error('This late check-in was already ' . $row['late_status'] . '.', 422);
        }
        if ((int)$row['user_id'] === Auth::id()) {
            Response::error('You cannot approve your own late check-in.', 403);
        }

        $note = trim((string)$request->input('review_note', '')) ?: null;
        $update = [
            'late_status'      => $decision,
            'late_reviewed_by' => Auth::id(),
            'late_reviewed_at' => date('Y-m-d H:i:s'),
            'late_review_note' => $note ? mb_substr($note, 0, 255) : null,
        ];
        if ($decision === 'approved') {
            // Excused: no longer counted as late (half-day / WFH stay as they are).
            $update['is_late'] = 0;
            if ($row['status'] === 'late') {
                $update['status'] = 'present';
            }
        }
        Attendance::update($id, $update);

        $when = date('d M Y, h:i A', strtotime((string)$row['check_in_time']));
        Notification::push((int)$row['user_id'], 'late_status',
            $decision === 'approved' ? 'Late check-in approved' : 'Late check-in rejected',
            $when . ($decision === 'approved' ? ' — not counted as late.' : ' — stays marked late.')
            . ($note ? " Note: {$note}" : ''));
        Activity::log(Auth::id(), 'late_approval.' . $decision, 'attendance', (string)$id, null, $request->ip());
        Response::success(null, $decision === 'approved' ? 'Late check-in approved.' : 'Late check-in rejected.');
    }
}
