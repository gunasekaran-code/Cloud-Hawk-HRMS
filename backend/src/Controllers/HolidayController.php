<?php

declare(strict_types=1);

namespace App\Controllers;

use App\Core\Auth;
use App\Core\Request;
use App\Core\Response;
use App\Core\Validator;
use App\Models\Holiday;
use App\Support\Activity;
use App\Support\Approval;
use App\Support\Guard;

final class HolidayController
{
    /**
     * GET /holidays — every holiday (calendars). With ?year=YYYY: that year's
     * holidays, yearly ones placed on that year (`occurs_on`) — employee list.
     */
    public function index(Request $request): void
    {
        $year = (int)($request->query['year'] ?? 0);
        Response::success($year >= 2000 && $year <= 2100 ? Holiday::forYear($year) : Holiday::upcoming());
    }

    /**
     * GET /holidays/manage?year=YYYY — Holiday Management screen: the year's
     * holidays (recurring ones placed on that year), quick stats and HR
     * requests still awaiting Super Admin approval.
     */
    public function manage(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $year = (int)($request->query['year'] ?? date('Y'));
        if ($year < 2000 || $year > 2100) {
            $year = (int)date('Y');
        }
        $today    = date('Y-m-d');
        $holidays = Holiday::forYear($year);
        $upcoming = array_values(array_filter($holidays, fn($h) => $h['occurs_on'] >= $today));
        $next     = $upcoming[0] ?? null;
        if ($next === null && $year === (int)date('Y')) {
            // Nothing left this year — look at next year's first holiday.
            $next = Holiday::forYear($year + 1)[0] ?? null;
        }

        Response::success([
            'year'     => $year,
            'today'    => $today,
            'holidays' => $holidays,
            'stats'    => [
                'total'     => count($holidays),
                'upcoming'  => count($upcoming),
                'past'      => count($holidays) - count($upcoming),
                'recurring' => count(array_filter($holidays, fn($h) => (int)$h['recurring'] === 1)),
                'next'      => $next ? [
                    'name'      => $next['name'],
                    'date'      => $next['occurs_on'],
                    'days_left' => (int)((strtotime($next['occurs_on']) - strtotime($today)) / 86400),
                ] : null,
            ],
            'pending'  => Holiday::pendingRequests(),
        ]);
    }

    /** POST /holidays */
    public function store(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $data = $this->validated($request, null);
        Approval::intercept('holiday', 'create', null, $data, "Add holiday '{$data['name']}' on {$data['holiday_date']}");
        $id = Holiday::create($data);
        Activity::log(Auth::id(), 'holiday.create', 'holidays', (string)$id, null, $request->ip());
        Holiday::notifyStaff('New holiday declared', Holiday::describe($data) . '. No attendance is needed that day.');
        Response::success(Holiday::find($id), 'Holiday added.', 201);
    }

    /** PUT /holidays/{id} */
    public function update(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $id = (int)$request->params['id'];
        $old = Holiday::find($id);
        if (!$old) {
            Response::error('Holiday not found.', 404);
        }
        $data = $this->validated($request, $id);
        Approval::intercept('holiday', 'update', $id, $data,
            "Change holiday '{$old['name']}' ({$old['holiday_date']}) to '{$data['name']}' on {$data['holiday_date']}");
        Holiday::update($id, $data);
        Activity::log(Auth::id(), 'holiday.update', 'holidays', (string)$id, null, $request->ip());
        Holiday::notifyStaff('Holiday updated', 'Now: ' . Holiday::describe($data) . ' (was ' . Holiday::describe($old) . ').');
        Response::success(Holiday::find($id), 'Holiday updated.');
    }

    /** DELETE /holidays/{id} */
    public function destroy(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $id = (int)$request->params['id'];
        $old = Holiday::find($id);
        if (!$old) {
            Response::error('Holiday not found.', 404);
        }
        Approval::intercept('holiday', 'delete', $id, [], "Remove holiday '{$old['name']}' ({$old['holiday_date']})");
        Holiday::delete($id);
        Activity::log(Auth::id(), 'holiday.delete', 'holidays', (string)$id, null, $request->ip());
        Holiday::notifyStaff('Holiday cancelled', Holiday::describe($old) . ' is no longer a holiday. Normal attendance applies.');
        Response::success(null, 'Holiday removed.');
    }

    /** Validate and return persist-ready data; rejects a date that already has a holiday. */
    private function validated(Request $request, ?int $ignoreId): array
    {
        $v = new Validator($request->body, [
            'name'         => 'required|max:120',
            'holiday_date' => 'required|date',
        ]);
        if ($v->fails()) {
            Response::error('Validation failed.', 422, $v->errors());
        }
        $data = [
            'name'         => trim((string)$request->input('name')),
            'holiday_date' => (string)$request->input('holiday_date'),
            'recurring'    => $request->input('recurring') ? 1 : 0,
        ];
        if ($clash = Holiday::clash($data['holiday_date'], (bool)$data['recurring'], $ignoreId)) {
            Response::error(
                "'{$clash['name']}' is already a holiday on this date.",
                422,
                ['holiday_date' => ["'{$clash['name']}' is already a holiday on this date."]]
            );
        }
        return $data;
    }
}
