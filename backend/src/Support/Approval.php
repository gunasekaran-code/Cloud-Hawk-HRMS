<?php

declare(strict_types=1);

namespace App\Support;

use App\Core\Auth;
use App\Core\Database;
use App\Core\Response;
use App\Models\ChangeRequest;
use App\Models\Notification;

/**
 * Super-Admin approval workflow for org/master data.
 *
 * A Super Admin edits directly. An HR (admin role) edit is intercepted and
 * queued as a pending change request; the exact persist-ready data is stored
 * and replayed verbatim when the Super Admin approves.
 */
final class Approval
{
    /** entity slug => model class used to replay the change on approval. */
    private const MODELS = [
        'employee'    => \App\Models\User::class,
        'department'  => \App\Models\Department::class,
        'designation' => \App\Models\Designation::class,
        'shift'       => \App\Models\Shift::class,
        'holiday'     => \App\Models\Holiday::class,
        'leave_type'  => \App\Models\LeaveType::class,
    ];

    /**
     * Gate a write. Super Admins pass through (returns, controller applies
     * directly). For HR the change is queued and this HALTS with a 202 so the
     * controller's own persist never runs.
     *
     * @param array $data persist-ready data (exactly what the model will store)
     */
    public static function intercept(string $entity, string $action, ?int $targetId, array $data, string $summary): void
    {
        if (Guard::isSuperAdmin()) {
            return; // full edit rights — apply directly
        }

        $id = ChangeRequest::create([
            'requester_id' => Auth::id(),
            'entity'       => $entity,
            'action'       => $action,
            'target_id'    => $targetId,
            'payload'      => json_encode($data, JSON_UNESCAPED_UNICODE),
            'summary'      => mb_substr($summary, 0, 255),
            'status'       => 'pending',
        ]);

        Activity::log(Auth::id(), 'change_request.create', 'change_requests', (string)$id, $summary);

        // Notify every admin of this company.
        foreach (Database::fetchAll('SELECT id FROM users WHERE role_id = 1 AND status = "active" AND ' . Tenant::col()) as $sa) {
            Notification::push((int)$sa['id'], 'approval', 'New change request',
                (Auth::user()['full_name'] ?? 'HR') . ' requested: ' . $summary);
        }

        Response::success(
            ['change_request_id' => $id, 'status' => 'pending'],
            'Change request submitted for Company Admin approval.',
            202
        );
    }

    /** Replay an approved change request against its target model. */
    public static function apply(array $cr): void
    {
        $model = self::MODELS[$cr['entity']] ?? null;
        if ($model === null) {
            throw new \RuntimeException('Unknown change-request entity: ' . $cr['entity']);
        }
        $data = json_decode((string)($cr['payload'] ?? '[]'), true) ?: [];
        $id   = $cr['target_id'] !== null ? (int)$cr['target_id'] : null;
        $before = ($cr['entity'] === 'holiday' && $id) ? \App\Models\Holiday::find($id) : null;

        switch ($cr['action']) {
            case 'create':
                $model::create($data);
                break;
            case 'update':
                if ($id) $model::update($id, $data);
                break;
            case 'delete':
                if ($id) $model::delete($id);
                break;
        }

        // Holidays affect everyone's attendance — tell staff once it is live.
        if ($cr['entity'] === 'holiday') {
            $H = \App\Models\Holiday::class;
            match ($cr['action']) {
                'create' => $H::notifyStaff('New holiday declared', $H::describe($data) . '. No attendance is needed that day.'),
                'update' => $H::notifyStaff('Holiday updated', 'Now: ' . $H::describe($data) . ($before ? ' (was ' . $H::describe($before) . ').' : '.')),
                'delete' => $before ? $H::notifyStaff('Holiday cancelled', $H::describe($before) . ' is no longer a holiday. Normal attendance applies.') : null,
                default  => null,
            };
        }
    }
}
