<?php

declare(strict_types=1);

namespace App\Controllers;

use App\Core\Auth;
use App\Core\Request;
use App\Core\Response;
use App\Models\DailyPlanItem;
use App\Support\Activity;
use App\Support\Guard;

/**
 * Daily work plan — the per-day task checklist tied to attendance.
 * Employees declare planned tasks at check-in, tick them through the day
 * (real-time), and unfinished ones surface as "pending" at check-out.
 */
final class WorkPlanController
{
    /** Resolve a YYYY-MM-DD from ?date=, defaulting to today. */
    private static function date(Request $request): string
    {
        $d = (string)($request->query['date'] ?? $request->input('date', ''));
        return preg_match('/^\d{4}-\d{2}-\d{2}$/', $d) ? $d : date('Y-m-d');
    }

    /** GET /work-plan — own plan (or any user's for admins via ?user_id). */
    public function index(Request $request): void
    {
        $userId = Auth::id();
        if ($request->query['user_id'] ?? null) {
            Guard::allow(['super_admin', 'admin']);
            $userId = (int)$request->query['user_id'];
            \App\Support\Tenant::assertUser($userId);
        }
        Response::success(DailyPlanItem::payload($userId, self::date($request)));
    }

    /** POST /work-plan — add a planned task for today. */
    public function store(Request $request): void
    {
        $userId = Auth::id();
        $today  = date('Y-m-d');
        $title  = trim((string)$request->input('title', ''));

        if ($title === '') {
            Response::error('Task description is required.', 422, ['title' => 'Required.']);
        }
        if (mb_strlen($title) > 255) {
            $title = mb_substr($title, 0, 255);
        }

        $id = DailyPlanItem::create([
            'user_id'   => $userId,
            'plan_date' => $today,
            'title'     => $title,
        ]);
        Activity::log($userId, 'work_plan.add', 'daily_plan_items', (string)$id, $title, $request->ip());

        Response::success(DailyPlanItem::payload($userId, $today), 'Task added to today’s plan.', 201);
    }

    /** PATCH /work-plan/{id} — toggle a task done/undone. */
    public function toggle(Request $request): void
    {
        $userId = Auth::id();
        $item   = self::ownItem($request);

        $done = $request->input('done');
        $done = $done === null ? ((int)$item['done'] === 0) : (bool)$done; // toggle if not specified

        DailyPlanItem::update((int)$item['id'], [
            'done'    => $done ? 1 : 0,
            'done_at' => $done ? date('Y-m-d H:i:s') : null,
        ]);

        Response::success(DailyPlanItem::payload($userId, (string)$item['plan_date']));
    }

    /** DELETE /work-plan/{id} — remove a planned task. */
    public function destroy(Request $request): void
    {
        $userId = Auth::id();
        $item   = self::ownItem($request);
        DailyPlanItem::delete((int)$item['id']);
        Response::success(DailyPlanItem::payload($userId, (string)$item['plan_date']), 'Task removed.');
    }

    /** Fetch the item and ensure it belongs to the caller; 404/403 otherwise. */
    private static function ownItem(Request $request): array
    {
        $item = DailyPlanItem::find((int)$request->params['id']);
        if (!$item) {
            Response::error('Task not found.', 404);
        }
        if ((int)$item['user_id'] !== Auth::id()) {
            Response::error('You can only change your own work plan.', 403);
        }
        return $item;
    }
}
