<?php

declare(strict_types=1);

namespace App\Controllers;

use App\Core\Auth;
use App\Core\Request;
use App\Core\Response;
use App\Models\ChangeRequest;
use App\Models\Notification;
use App\Support\Activity;
use App\Support\Approval;
use App\Support\Guard;

/**
 * Super-Admin review queue for HR change requests.
 */
final class ChangeRequestController
{
    /** GET /change-requests?status= — Super Admin sees all; HR sees their own. */
    public function index(Request $request): void
    {
        if (Guard::isSuperAdmin()) {
            $rows = ChangeRequest::listAll($request->query['status'] ?? null);
            Response::success(['requests' => $rows, 'pending_count' => ChangeRequest::pendingCount()]);
        }
        // HR / others: only their own requests.
        Response::success(['requests' => ChangeRequest::forRequester(Auth::id()), 'pending_count' => 0]);
    }

    /** POST /change-requests/{id}/approve — apply the queued change (Super Admin). */
    public function approve(Request $request): void
    {
        Guard::allow(['super_admin']);
        $cr = self::pending($request);

        try {
            Approval::apply($cr);
        } catch (\Throwable $e) {
            Response::error('Could not apply the change: ' . $e->getMessage(), 422);
        }

        ChangeRequest::update((int)$cr['id'], [
            'status'      => 'approved',
            'reviewed_by' => Auth::id(),
            'reviewed_at' => date('Y-m-d H:i:s'),
            'review_note' => $request->input('note') ?: null,
        ]);
        Activity::log(Auth::id(), 'change_request.approve', 'change_requests', (string)$cr['id'], $cr['summary'], $request->ip());
        Notification::push((int)$cr['requester_id'], 'approval', 'Request approved',
            'Your change request was approved & applied: ' . $cr['summary'], true);

        Response::success(null, 'Change request approved and applied.');
    }

    /** POST /change-requests/{id}/reject — decline the change (Super Admin). */
    public function reject(Request $request): void
    {
        Guard::allow(['super_admin']);
        $cr = self::pending($request);

        ChangeRequest::update((int)$cr['id'], [
            'status'      => 'rejected',
            'reviewed_by' => Auth::id(),
            'reviewed_at' => date('Y-m-d H:i:s'),
            'review_note' => $request->input('note') ?: null,
        ]);
        Activity::log(Auth::id(), 'change_request.reject', 'change_requests', (string)$cr['id'], $cr['summary'], $request->ip());
        Notification::push((int)$cr['requester_id'], 'approval', 'Request rejected',
            'Your change request was rejected: ' . $cr['summary'] .
            ($request->input('note') ? ' — ' . $request->input('note') : ''), true);

        Response::success(null, 'Change request rejected.');
    }

    /** Fetch a pending request or halt. */
    private static function pending(Request $request): array
    {
        $cr = ChangeRequest::find((int)$request->params['id']);
        if (!$cr) {
            Response::error('Change request not found.', 404);
        }
        if ($cr['status'] !== 'pending') {
            Response::error('This request has already been ' . $cr['status'] . '.', 409);
        }
        return $cr;
    }
}
