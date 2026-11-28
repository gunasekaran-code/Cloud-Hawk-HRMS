<?php

declare(strict_types=1);

namespace App\Controllers;

use App\Core\Auth;
use App\Core\Database;
use App\Core\Request;
use App\Core\Response;
use App\Core\Validator;
use App\Models\OnboardingTask;
use App\Support\Activity;
use App\Support\Guard;
use App\Models\Notification;

/**
 * Onboarding — a per-employee joining checklist (documents, IT setup, HR, …).
 */
final class OnboardingController
{
    /** GET /onboarding?user_id= — own checklist, or a chosen employee's (admin). */
    public function index(Request $request): void
    {
        $userId = Auth::id();
        if ($request->query['user_id'] ?? null) {
            Guard::allow(['super_admin', 'admin']);
            $userId = (int)$request->query['user_id'];
            \App\Support\Tenant::assertUser($userId);
        }
        Response::success(OnboardingTask::payload($userId));
    }

    /** GET /onboarding/overview — every employee with onboarding tasks + progress (admin). */
    public function overview(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        Response::success(Database::fetchAll(
            "SELECT u.id AS user_id, u.full_name, u.employee_code, u.joining_date,
                    COUNT(o.id) AS total,
                    SUM(o.done = 1) AS done
             FROM onboarding_tasks o
             JOIN users u ON u.id = o.user_id
             WHERE " . \App\Support\Tenant::col('u') . "
             GROUP BY u.id, u.full_name, u.employee_code, u.joining_date
             ORDER BY u.joining_date DESC"
        ));
    }

    /** POST /onboarding — admin adds a checklist item for an employee. */
    public function store(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $v = new Validator($request->body, [
            'user_id' => 'required|integer',
            'title'   => 'required|max:200',
        ]);
        if ($v->fails()) Response::error('Validation failed.', 422, $v->errors());

        $userId = (int)$request->input('user_id');
        \App\Support\Tenant::assertUser($userId);
        $id = OnboardingTask::create([
            'user_id'  => $userId,
            'title'    => trim((string)$request->input('title')),
            'category' => $request->input('category') ?: null,
        ]);
        Activity::log(Auth::id(), 'onboarding.add', 'onboarding_tasks', (string)$id, null, $request->ip());
        Notification::push($userId, 'onboarding', 'Onboarding task added',
            'A new onboarding task was added: ' . trim((string)$request->input('title')));
        Response::success(OnboardingTask::payload($userId), 'Task added.', 201);
    }

    /** PATCH /onboarding/{id} — tick/untick (employee own or admin). */
    public function toggle(Request $request): void
    {
        $item = OnboardingTask::find((int)$request->params['id']);
        if (!$item) Response::error('Task not found.', 404);
        if ((int)$item['user_id'] !== Auth::id() && !Guard::isAdmin()) {
            Response::error('Forbidden.', 403);
        }
        $done = $request->input('done');
        $done = $done === null ? ((int)$item['done'] === 0) : (bool)$done;
        OnboardingTask::update((int)$item['id'], [
            'done'    => $done ? 1 : 0,
            'done_at' => $done ? date('Y-m-d H:i:s') : null,
        ]);
        Response::success(OnboardingTask::payload((int)$item['user_id']));
    }

    /** DELETE /onboarding/{id} — admin removes a checklist item. */
    public function destroy(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $item = OnboardingTask::find((int)$request->params['id']);
        if (!$item) Response::error('Task not found.', 404);
        OnboardingTask::delete((int)$item['id']);
        Response::success(OnboardingTask::payload((int)$item['user_id']), 'Task removed.');
    }
}
