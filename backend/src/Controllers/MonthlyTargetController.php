<?php

declare(strict_types=1);

namespace App\Controllers;

use App\Core\Auth;
use App\Core\Database;
use App\Core\Request;
use App\Core\Response;
use App\Core\Validator;
use App\Support\Activity;
use App\Support\Guard;

/**
 * Monthly office (revenue) targets — e.g. ₹5,00,000 for July 2026.
 * Admin / Super Admin only. One target per year+month. Real-time CRUD.
 */
final class MonthlyTargetController
{
    /** GET /monthly-targets — all targets (newest first) + the current month's target. */
    public function index(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $rows = Database::fetchAll(
            "SELECT t.*, u.full_name AS created_by_name
             FROM monthly_targets t LEFT JOIN users u ON u.id = t.created_by
             WHERE " . \App\Support\Tenant::col('t') . "
             ORDER BY t.year DESC, t.month DESC"
        );
        $current = Database::fetch(
            'SELECT * FROM monthly_targets WHERE year = ? AND month = ? AND ' . \App\Support\Tenant::col(),
            [(int)date('Y'), (int)date('n')]
        );
        Response::success(['targets' => $rows, 'current' => $current]);
    }

    /** POST /monthly-targets — create a target for a year+month (admin). */
    public function store(Request $request): void
    {
        Guard::allow(['super_admin']); // only the Super Admin manages targets
        $v = new Validator($request->body, [
            'year'          => 'required|integer',
            'month'         => 'required|integer',
            'target_amount' => 'required|numeric',
        ]);
        if ($v->fails()) Response::error('Validation failed.', 422, $v->errors());

        $year   = (int)$request->input('year');
        $month  = (int)$request->input('month');
        $amount = (float)$request->input('target_amount');
        if ($month < 1 || $month > 12) Response::error('Month must be 1–12.', 422, ['month' => ['Invalid month.']]);
        if ($year < 2000 || $year > 2100) Response::error('Invalid year.', 422, ['year' => ['Invalid year.']]);
        if ($amount < 0) Response::error('Target cannot be negative.', 422, ['target_amount' => ['Invalid amount.']]);

        if (Database::fetch('SELECT id FROM monthly_targets WHERE year = ? AND month = ? AND ' . \App\Support\Tenant::col(), [$year, $month])) {
            Response::error('A target for that month already exists — edit it instead.', 422);
        }

        $achieved = max(0, (float)$request->input('achieved_amount'));
        $note = trim((string)$request->input('note'));
        $id = Database::insert(
            'INSERT INTO monthly_targets (company_id, year, month, target_amount, achieved_amount, note, created_by) VALUES (?,?,?,?,?,?,?)',
            [
                \App\Support\Tenant::require(),$year, $month, $amount, $achieved, $note !== '' ? mb_substr($note, 0, 200) : null, Auth::id()]
        );
        // Seed the history log with the opening achieved value.
        $this->logUpdate((int)$id, $achieved, $achieved, 'Target created');
        Activity::log(Auth::id(), 'monthly_target.create', 'monthly_targets', (string)$id, "{$year}-{$month}: {$amount}", $request->ip());
        Response::success(Database::fetch('SELECT * FROM monthly_targets WHERE id = ? AND ' . \App\Support\Tenant::col(), [$id]), 'Target added.', 201);
    }

    /** PATCH /monthly-targets/{id} — update the amount/note (admin). */
    public function update(Request $request): void
    {
        Guard::allow(['super_admin']); // only the Super Admin manages targets
        $id = (int)$request->params['id'];
        $existing = Database::fetch('SELECT * FROM monthly_targets WHERE id = ? AND ' . \App\Support\Tenant::col(), [$id]);
        if (!$existing) {
            Response::error('Target not found.', 404);
        }
        $v = new Validator($request->body, ['target_amount' => 'required|numeric']);
        if ($v->fails()) Response::error('Validation failed.', 422, $v->errors());

        $amount = (float)$request->input('target_amount');
        if ($amount < 0) Response::error('Target cannot be negative.', 422);

        // Revenue accumulates: the form sends `add_achieved`, the amount earned
        // since the last update, which is added to the running total rather
        // than replacing it. A negative value is allowed so a mistaken entry
        // can be corrected. `achieved_amount` (an absolute total) is still
        // honoured if sent, so an older cached frontend keeps working.
        $prev = (float)$existing['achieved_amount'];
        if (array_key_exists('add_achieved', $request->body)) {
            $achieved = max(0, $prev + (float)$request->input('add_achieved'));
        } else {
            $achieved = max(0, (float)$request->input('achieved_amount'));
        }
        $note = trim((string)$request->input('note'));
        Database::run(
            'UPDATE monthly_targets SET target_amount = ?, achieved_amount = ?, note = ? WHERE id = ? AND ' . \App\Support\Tenant::col(),
            [$amount, $achieved, $note !== '' ? mb_substr($note, 0, 200) : null, $id]
        );
        // Record a history entry only when the achieved amount actually changed.
        if (abs($achieved - $prev) > 0.001) {
            $delta = $achieved - $prev;
            $up = $request->input('update_note');
            $this->logUpdate($id, $achieved, $delta, is_string($up) ? trim($up) : null);
        }
        Activity::log(Auth::id(), 'monthly_target.update', 'monthly_targets', (string)$id, null, $request->ip());
        Response::success(Database::fetch('SELECT * FROM monthly_targets WHERE id = ? AND ' . \App\Support\Tenant::col(), [$id]), 'Target updated.');
    }

    /** GET /monthly-targets/{id}/history — the achieved-amount update log (newest first). */
    public function history(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $id = (int)$request->params['id'];
        if (!Database::fetch('SELECT id FROM monthly_targets WHERE id = ? AND ' . \App\Support\Tenant::col(), [$id])) {
            Response::error('Target not found.', 404);
        }
        $rows = Database::fetchAll(
            "SELECT h.id, h.achieved_amount, h.delta, h.note, h.created_at,
                    u.full_name AS updated_by_name
             FROM monthly_target_updates h
             LEFT JOIN users u ON u.id = h.updated_by
             WHERE h.target_id = ?
             ORDER BY h.id DESC",
            [$id]
        );
        Response::success(['history' => $rows]);
    }

    /** Append one entry to a target's achieved-update history. */
    private function logUpdate(int $targetId, float $achieved, float $delta, ?string $note): void
    {
        $note = ($note !== null && $note !== '') ? mb_substr($note, 0, 200) : null;
        Database::insert(
            'INSERT INTO monthly_target_updates (target_id, achieved_amount, delta, note, updated_by) VALUES (?,?,?,?,?)',
            [$targetId, $achieved, $delta, $note, Auth::id()]
        );
    }

    /** DELETE /monthly-targets/{id} — remove a target (admin). */
    public function destroy(Request $request): void
    {
        Guard::allow(['super_admin']); // only the Super Admin manages targets
        $id = (int)$request->params['id'];
        if (!Database::fetch('SELECT id FROM monthly_targets WHERE id = ? AND ' . \App\Support\Tenant::col(), [$id])) {
            Response::error('Target not found.', 404);
        }
        Database::run('DELETE FROM monthly_targets WHERE id = ? AND ' . \App\Support\Tenant::col(), [$id]);
        Activity::log(Auth::id(), 'monthly_target.delete', 'monthly_targets', (string)$id, null, $request->ip());
        Response::success(null, 'Target deleted.');
    }
}
