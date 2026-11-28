<?php

declare(strict_types=1);

namespace App\Controllers;

use App\Core\Auth;
use App\Core\Database;
use App\Core\Request;
use App\Core\Response;
use App\Support\Guard;
use App\Support\Tenant;

/**
 * Unified approval queue. Instead of scattering pending items across the
 * Leaves / Permissions / Regularization / Expenses / Change-request pages,
 * this endpoint gathers everything an approver may act on into one live list.
 *
 * Super Admin sees every kind (incl. org/master change requests).
 * HR/Admin sees the people-ops kinds they can action, plus the status of
 * their own submitted change requests (read-only — only Super Admin applies).
 */
final class ApprovalCenterController
{
    private const ENTITY_LABEL = [
        'employee' => 'Employee', 'department' => 'Department', 'designation' => 'Designation',
        'shift' => 'Shift', 'leave_type' => 'Leave Type', 'holiday' => 'Holiday',
    ];
    private const PERMISSION_LABEL = [
        'late_arrival' => 'Late arrival', 'early_departure' => 'Early departure', 'short_leave' => 'Step out / short',
    ];
    private const HIDE_KEYS = ['password_hash', 'face_descriptor'];

    /** GET /approvals?status=pending|approved|rejected|'' */
    public function index(Request $request): void
    {
        $isSuper = Guard::isSuperAdmin();
        $uid = (int)Auth::id();
        $lateApprover = \App\Models\Attendance::canApproveLate($uid) || $isSuper;
        $status = (string)($request->query['status'] ?? 'pending');
        $status = in_array($status, ['pending', 'approved', 'rejected'], true) ? $status : '';

        // An employee given late-approval permission sees only those items.
        if (!Guard::isAdmin()) {
            if (!$lateApprover) {
                Response::error('Forbidden.', 403);
            }
            $items = $this->lateCheckIns($status, $uid);
            usort($items, static fn ($a, $b) => strcmp($b['created_at'], $a['created_at']));
            Response::success(['items' => $items, 'pending_count' => $this->latePending($uid)]);
        }

        $items = array_merge(
            $this->changeRequests($status, $isSuper, $uid),
            $this->leaves($status),
            $this->permissions($status),
            $this->regularizations($status),
            $this->expenses($status),
            $this->hrLetters($status, $isSuper),
            $lateApprover ? $this->lateCheckIns($status, $uid) : [],
        );

        // Newest first across every kind.
        usort($items, static fn ($a, $b) => strcmp($b['created_at'], $a['created_at']));

        Response::success([
            'items'         => $items,
            'pending_count' => $this->pendingCount($isSuper, $uid),
        ]);
    }

    /** Total pending items the current user can act on (drives the badge). */
    private function pendingCount(bool $isSuper, int $uid): int
    {
        $n = 0;
        $mine = Tenant::owns('user_id');
        foreach (['leaves', 'attendance_permissions', 'regularizations', 'expense_claims'] as $t) {
            $n += (int)Database::scalar("SELECT COUNT(*) FROM {$t} WHERE status = 'pending' AND {$mine}");
        }
        $n += $this->latePending($uid);
        if ($isSuper) {
            $n += (int)Database::scalar("SELECT COUNT(*) FROM change_requests WHERE status = 'pending' AND " . Tenant::col());
            $n += (int)Database::scalar("SELECT COUNT(*) FROM hr_letters WHERE status = 'pending' AND {$mine}");
        }
        return $n;
    }

    private function hrLetters(string $status, bool $isSuper): array
    {
        // Only Super Admin approves letters. HR sees their own submissions' status.
        $params = [];
        $where = $this->statusClause('l', $status, $params);
        $sql = "SELECT l.id, l.type, l.subject, l.reference_no, l.status, l.review_note, l.created_at,
                       u.full_name AS requester, u.employee_code AS requester_code,
                       emp.full_name AS subject_employee, ru.full_name AS reviewer
                FROM hr_letters l
                JOIN users u ON u.id = l.issued_by
                LEFT JOIN users emp ON emp.id = l.user_id
                LEFT JOIN users ru ON ru.id = l.approved_by
                WHERE " . Tenant::col('u') . "{$where}
                ORDER BY l.created_at DESC";

        $out = [];
        foreach (Database::fetchAll($sql, $params) as $r) {
            $out[] = $this->row('hr_letter', 'HR Letter', 'envelope-paper', 'primary', $r, [
                'title'    => ucwords(str_replace('_', ' ', (string)$r['type'])),
                'subtitle' => ($r['subject'] ?: 'Letter') . '  ·  for ' . ($r['subject_employee'] ?? '—'),
                'details'  => $r['reference_no'],
                'endpoint' => '/hr-letters/' . $r['id'],
                'method'   => 'patch',
                'note_key' => 'review_note',
                'can_act'  => $isSuper && $r['status'] === 'pending',
            ]);
        }
        return $out;
    }

    /** Append ` AND col.status = ?` when a specific status is requested. */
    private function statusClause(string $col, string $status, array &$params): string
    {
        if ($status === '') {
            return '';
        }
        $params[] = $status;
        return " AND {$col}.status = ?";
    }

    private function changeRequests(string $status, bool $isSuper, int $uid): array
    {
        $params = [];
        $where = '';
        // Super Admin approves every change request; HR only tracks their own.
        if (!$isSuper) {
            $where = ' AND cr.requester_id = ?';
            $params[] = $uid;
        }
        $where .= $this->statusClause('cr', $status, $params);

        $sql = "SELECT cr.id, cr.entity, cr.action, cr.payload, cr.summary, cr.status,
                       cr.review_note, cr.created_at,
                       u.full_name AS requester, u.employee_code AS requester_code,
                       ru.full_name AS reviewer
                FROM change_requests cr
                JOIN users u ON u.id = cr.requester_id
                LEFT JOIN users ru ON ru.id = cr.reviewed_by
                WHERE " . Tenant::col('cr') . "{$where}
                ORDER BY cr.created_at DESC";

        $out = [];
        foreach (Database::fetchAll($sql, $params) as $r) {
            $label = self::ENTITY_LABEL[$r['entity']] ?? ucfirst((string)$r['entity']);
            $out[] = $this->row('change', 'Change Request', 'diagram-3', 'primary', $r, [
                'title'    => ucfirst((string)$r['action']) . ' ' . $label,
                'subtitle' => $r['summary'],
                'details'  => $this->prettyPayload($r['payload']),
                'endpoint' => '/change-requests/' . $r['id'],
                'method'   => 'post',
                'note_key' => 'note',
                'can_act'  => $isSuper && $r['status'] === 'pending',
            ]);
        }
        return $out;
    }

    private function leaves(string $status): array
    {
        $params = [];
        $where = $this->statusClause('l', $status, $params);
        $sql = "SELECT l.id, l.user_id, l.from_date, l.to_date, l.total_days, l.reason, l.status,
                       l.admin_remarks AS review_note, l.created_at, lt.name AS leave_type,
                       u.full_name AS requester, u.employee_code AS requester_code,
                       ru.full_name AS reviewer
                FROM leaves l
                JOIN users u ON u.id = l.user_id
                LEFT JOIN leave_types lt ON lt.id = l.leave_type_id
                LEFT JOIN users ru ON ru.id = l.approved_by
                WHERE " . Tenant::col('u') . "{$where}
                ORDER BY l.created_at DESC";

        $out = [];
        foreach (Database::fetchAll($sql, $params) as $r) {
            $span = $r['from_date'] === $r['to_date']
                ? $this->d($r['from_date'])
                : $this->d($r['from_date']) . ' → ' . $this->d($r['to_date']);
            $out[] = $this->row('leave', 'Leave', 'calendar-check', 'warning', $r, [
                'title'    => $r['leave_type'] ?: 'Leave',
                'subtitle' => $span . '  ·  ' . rtrim(rtrim((string)$r['total_days'], '0'), '.') . ' day(s)',
                'details'  => $r['reason'],
                'endpoint' => '/leaves/' . $r['id'],
                'method'   => 'patch',
                'note_key' => 'admin_remarks',
                // HR cannot decide their own leave — only the Super Admin can.
                'can_act'  => $r['status'] === 'pending'
                    && (Guard::isSuperAdmin() || (int)$r['user_id'] !== (int)Auth::id()),
            ]);
        }
        return $out;
    }

    private function permissions(string $status): array
    {
        $params = [];
        $where = $this->statusClause('p', $status, $params);
        $sql = "SELECT p.id, p.permission_date, p.from_time, p.to_time, p.type, p.reason, p.status,
                       p.admin_remarks AS review_note, p.created_at,
                       u.full_name AS requester, u.employee_code AS requester_code,
                       ru.full_name AS reviewer
                FROM attendance_permissions p
                JOIN users u ON u.id = p.user_id
                LEFT JOIN users ru ON ru.id = p.reviewed_by
                WHERE " . Tenant::col('u') . "{$where}
                ORDER BY p.created_at DESC";

        $out = [];
        foreach (Database::fetchAll($sql, $params) as $r) {
            $out[] = $this->row('permission', 'Permission', 'hourglass-split', 'info', $r, [
                'title'    => self::PERMISSION_LABEL[$r['type']] ?? (string)$r['type'],
                'subtitle' => $this->d($r['permission_date']) . '  ·  ' . $this->t($r['from_time']) . ' – ' . $this->t($r['to_time']),
                'details'  => $r['reason'],
                'endpoint' => '/permissions/' . $r['id'],
                'method'   => 'patch',
                'note_key' => 'admin_remarks',
                'can_act'  => $r['status'] === 'pending',
            ]);
        }
        return $out;
    }

    private function regularizations(string $status): array
    {
        $params = [];
        $where = $this->statusClause('rg', $status, $params);
        $sql = "SELECT rg.id, rg.attendance_date, rg.requested_check_in, rg.requested_check_out,
                       rg.reason, rg.status, rg.admin_remarks AS review_note, rg.created_at,
                       u.full_name AS requester, u.employee_code AS requester_code,
                       ru.full_name AS reviewer
                FROM regularizations rg
                JOIN users u ON u.id = rg.user_id
                LEFT JOIN users ru ON ru.id = rg.reviewed_by
                WHERE " . Tenant::col('u') . "{$where}
                ORDER BY rg.created_at DESC";

        $out = [];
        foreach (Database::fetchAll($sql, $params) as $r) {
            $out[] = $this->row('regularization', 'Regularization', 'pencil-square', 'secondary', $r, [
                'title'    => 'Attendance ' . $this->d($r['attendance_date']),
                'subtitle' => 'In ' . $this->t($r['requested_check_in']) . '  ·  Out ' . $this->t($r['requested_check_out']),
                'details'  => $r['reason'],
                'endpoint' => '/regularizations/' . $r['id'],
                'method'   => 'patch',
                'note_key' => 'admin_remarks',
                'can_act'  => $r['status'] === 'pending',
            ]);
        }
        return $out;
    }

    private function expenses(string $status): array
    {
        $params = [];
        $where = $this->statusClause('e', $status, $params);
        $sql = "SELECT e.id, e.title, e.category, e.amount, e.notes, e.status,
                       e.admin_remarks AS review_note, e.created_at,
                       u.full_name AS requester, u.employee_code AS requester_code,
                       ru.full_name AS reviewer
                FROM expense_claims e
                JOIN users u ON u.id = e.user_id
                LEFT JOIN users ru ON ru.id = e.reviewed_by
                WHERE " . Tenant::col('u') . "{$where}
                ORDER BY e.created_at DESC";

        $out = [];
        foreach (Database::fetchAll($sql, $params) as $r) {
            $out[] = $this->row('expense', 'Expense', 'receipt', 'success', $r, [
                'title'    => $r['title'],
                'subtitle' => ($r['category'] ?: 'Expense') . '  ·  ₹' . number_format((float)$r['amount'], 2),
                'details'  => $r['notes'],
                'endpoint' => '/expenses/' . $r['id'],
                'method'   => 'patch',
                'note_key' => 'admin_remarks',
                'can_act'  => $r['status'] === 'pending',
            ]);
        }
        return $out;
    }

    /** Pending late check-ins this user may decide (0 unless they are an approver). */
    private function latePending(int $uid): int
    {
        return count(\App\Models\Attendance::lateRowsFor($uid, 'pending'));
    }

    /** Late check-ins this user approves (they are that employee's approver). */
    private function lateCheckIns(string $status, int $uid): array
    {
        $out = [];
        foreach (\App\Models\Attendance::lateRowsFor($uid, $status) as $r) {
            $row = [
                'id' => $r['id'], 'status' => $r['late_status'], 'review_note' => $r['late_review_note'],
                'created_at' => $r['check_in_time'], 'requester' => $r['full_name'],
                'requester_code' => $r['employee_code'], 'reviewer' => $r['reviewer'],
            ];
            $out[] = $this->row('late', 'Late Check-in', 'alarm', 'warning', $row, [
                'title'    => 'Late on ' . $this->d($r['attendance_date']),
                'subtitle' => 'Checked in at ' . $this->t($r['check_in_time']),
                'details'  => \App\Models\Attendance::lateReasonText($r['late_reason'], $r['late_note']),
                'endpoint' => '/late-approval/' . $r['id'],
                'method'   => 'patch',
                'note_key' => 'review_note',
                'can_act'  => $r['late_status'] === 'pending',
            ]);
        }
        return $out;
    }

    /** Fold a DB row + kind-specific extras into the shared shape the UI renders. */
    private function row(string $kind, string $kindLabel, string $icon, string $color, array $r, array $extra): array
    {
        return array_merge([
            'key'            => $kind . '-' . $r['id'],
            'kind'           => $kind,
            'kind_label'     => $kindLabel,
            'icon'           => $icon,
            'color'          => $color,
            'id'             => (int)$r['id'],
            'requester'      => $r['requester'],
            'requester_code' => $r['requester_code'],
            'status'         => $r['status'],
            'review_note'    => $r['review_note'] ?? null,
            'reviewer'       => $r['reviewer'] ?? null,
            'created_at'     => $r['created_at'],
        ], $extra);
    }

    private function prettyPayload(?string $raw): ?string
    {
        if (!$raw) {
            return null;
        }
        $obj = json_decode($raw, true);
        if (!is_array($obj)) {
            return null;
        }
        $parts = [];
        foreach ($obj as $k => $v) {
            if (in_array($k, self::HIDE_KEYS, true) || $v === null || $v === '') {
                continue;
            }
            $parts[] = $k . ': ' . (is_scalar($v) ? $v : json_encode($v));
        }
        return $parts ? implode('  ·  ', $parts) : null;
    }

    private function d(?string $date): string
    {
        return $date ? date('d M Y', strtotime($date)) : '—';
    }

    private function t(?string $time): string
    {
        return $time ? date('g:i A', strtotime($time)) : '—';
    }
}
