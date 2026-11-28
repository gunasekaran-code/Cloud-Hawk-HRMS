<?php

declare(strict_types=1);

namespace App\Controllers;

use App\Core\Auth;
use App\Core\Request;
use App\Core\Response;
use App\Core\Validator;
use App\Models\Appraisal;
use App\Models\AppraisalGoal;
use App\Support\Activity;
use App\Support\Guard;
use App\Models\Notification;

/**
 * Performance management — appraisal cycles with goals (KRA/KPI),
 * employee self-review, and manager/HR review.
 */
final class AppraisalController
{
    /** GET /appraisals?user_id= — own (employee) or all/by-user (admin), goals attached. */
    public function index(Request $request): void
    {
        $userId = null;
        if (Guard::isAdmin()) {
            $userId = isset($request->query['user_id']) ? (int)$request->query['user_id'] : null;
        } else {
            $userId = Auth::id();
        }
        $rows = Appraisal::listAll($userId);
        foreach ($rows as &$r) {
            $r['goals'] = Appraisal::goals((int)$r['id']);
        }
        Response::success($rows);
    }

    /** POST /appraisals — admin opens a cycle for an employee (with goals). */
    public function store(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $v = new Validator($request->body, [
            'user_id' => 'required|integer',
            'period'  => 'required|max:40',
        ]);
        if ($v->fails()) Response::error('Validation failed.', 422, $v->errors());

        $userId = (int)$request->input('user_id');
        \App\Support\Tenant::assertUser($userId);
        \App\Support\Tenant::assertUser($request->input('reviewer_id') ?: null);
        $id = Appraisal::create([
            'user_id'     => $userId,
            'reviewer_id' => $request->input('reviewer_id') ?: null,
            'period'      => trim((string)$request->input('period')),
            'status'      => 'self_review',
            'created_by'  => Auth::id(),
        ]);

        foreach ((array)$request->input('goals', []) as $g) {
            $title = trim((string)($g['title'] ?? ''));
            if ($title === '') continue;
            AppraisalGoal::create([
                'appraisal_id' => $id,
                'title'        => $title,
                'weight'       => isset($g['weight']) ? (int)$g['weight'] : null,
            ]);
        }
        Activity::log(Auth::id(), 'appraisal.create', 'appraisals', (string)$id, null, $request->ip());
        Notification::push($userId, 'appraisal', 'Appraisal opened',
            'Your ' . trim((string)$request->input('period')) . ' self-review is ready. Please complete it.');
        Response::success(self::detail($id), 'Appraisal cycle created.', 201);
    }

    /** PATCH /appraisals/{id}/self — employee submits the self-review. */
    public function selfReview(Request $request): void
    {
        $a = Appraisal::find((int)$request->params['id']);
        if (!$a) Response::error('Appraisal not found.', 404);
        if ((int)$a['user_id'] !== Auth::id()) Response::error('This is not your appraisal.', 403);

        Appraisal::update((int)$a['id'], [
            'self_rating'   => $request->input('self_rating') !== null ? (int)$request->input('self_rating') : null,
            'self_comments' => $request->input('self_comments') ?: null,
            'strengths'     => $request->input('strengths') ?: null,
            'improvements'  => $request->input('improvements') ?: null,
            'status'        => 'manager_review',
        ]);
        self::saveGoals($request, 'progress');
        if ($a['reviewer_id']) {
            Notification::push((int)$a['reviewer_id'], 'appraisal', 'Self-review submitted',
                'An employee submitted their self-review for ' . $a['period'] . '.');
        }
        Response::success(self::detail((int)$a['id']), 'Self-review submitted.');
    }

    /** PATCH /appraisals/{id}/review — manager/HR finalises the review. */
    public function review(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $a = Appraisal::find((int)$request->params['id']);
        if (!$a) Response::error('Appraisal not found.', 404);

        $finalize = (bool)$request->input('finalize', true);
        Appraisal::update((int)$a['id'], [
            'manager_rating'   => $request->input('manager_rating') !== null ? (int)$request->input('manager_rating') : null,
            'overall_rating'   => $request->input('overall_rating') !== null ? (float)$request->input('overall_rating') : null,
            'manager_comments' => $request->input('manager_comments') ?: null,
            'reviewer_id'      => ($request->input('reviewer_id') && \App\Support\Tenant::hasUser((int)$request->input('reviewer_id')))
                ? $request->input('reviewer_id') : ($a['reviewer_id'] ?: Auth::id()),
            'status'           => $finalize ? 'finalized' : 'manager_review',
        ]);
        self::saveGoals($request, 'rating');
        Activity::log(Auth::id(), 'appraisal.review', 'appraisals', (string)$a['id'], $finalize ? 'finalized' : 'reviewed', $request->ip());
        if ($finalize) {
            Notification::push((int)$a['user_id'], 'appraisal', 'Appraisal finalised',
                'Your ' . $a['period'] . ' appraisal has been finalised. View your rating & feedback.');
        }
        Response::success(self::detail((int)$a['id']), $finalize ? 'Appraisal finalised.' : 'Review saved.');
    }

    /** DELETE /appraisals/{id} — admin removes a cycle. */
    public function destroy(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $a = Appraisal::find((int)$request->params['id']);
        if (!$a) Response::error('Appraisal not found.', 404);
        Appraisal::delete((int)$a['id']);
        Response::success(null, 'Appraisal deleted.');
    }

    // ---- helpers -----------------------------------------------------------

    /** Update goal rows from request payload (goals:[{id, progress|rating}]). */
    private static function saveGoals(Request $request, string $field): void
    {
        foreach ((array)$request->input('goals', []) as $g) {
            $gid = (int)($g['id'] ?? 0);
            if (!$gid || !isset($g[$field])) continue;
            AppraisalGoal::update($gid, [$field => (int)$g[$field]]);
        }
    }

    /** One appraisal with its goals attached. */
    private static function detail(int $id): array
    {
        $a = Appraisal::find($id) ?? [];
        $a['goals'] = Appraisal::goals($id);
        return $a;
    }
}
