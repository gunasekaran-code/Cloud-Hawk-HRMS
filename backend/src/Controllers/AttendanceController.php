<?php

declare(strict_types=1);

namespace App\Controllers;

use App\Core\Auth;
use App\Core\Request;
use App\Core\Response;
use App\Core\Validator;
use App\Models\Attendance;
use App\Models\AttendanceEvent;
use App\Models\AttendanceSession;
use App\Services\AttendanceService;
use App\Support\Activity;
use App\Support\Geo;
use App\Support\Guard;
use App\Support\NetworkGuard;
use App\Models\Notification as NotificationHelper;
use App\Support\Uploader;

final class AttendanceController
{
    /** Hides shorter than this are app/tab switches, not real rest. */
    private const MIN_REST_SECONDS = 60;

    /** True if the user has an approved Work-From-Home leave covering the date. */
    private static function isWfhToday(int $userId, string $date): bool
    {
        return (int)\App\Core\Database::scalar(
            'SELECT COUNT(*) FROM leaves l JOIN leave_types lt ON lt.id = l.leave_type_id
             WHERE l.user_id = ? AND l.status = "approved"
               AND lt.name = "Work From Home" AND ? BETWEEN l.from_date AND l.to_date',
            [$userId, $date]
        ) > 0;
    }

    /**
     * Enforce the office geofence unless the employee is WFH today, and return
     * the name of the branch the location matched (any of multiple branches).
     * On office days the location must be inside an active geofence (e.g. 100m);
     * halts with a 422 if outside. Returns 'Work From Home' on WFH days,
     * the matched branch name on office days, or null if geofencing is off.
     */
    private static function enforceLocation(int $userId, string $today, float $lat, float $lng): ?string
    {
        if (self::isWfhToday($userId, $today)) return 'Work From Home'; // any location allowed

        [$allowed, $fence, $distance] = Geo::withinFence($lat, $lng);
        if (!$allowed) {
            $name = $fence['name'] ?? 'office';
            Response::error(
                "You are outside the {$name} location" .
                ($distance ? ' (' . round($distance) . 'm away)' : '') .
                '. Check-in/out is only allowed within an office branch, or on an approved Work-From-Home day.',
                422
            );
        }
        return $fence['name'] ?? null; // matched branch (null if geofencing disabled)
    }

    /**
     * Look up the network verdict for an attendance action.
     * Recorded against the attendance row (IP + proxy flag) for the audit trail
     * only — a VPN or proxy never blocks marking attendance.
     */
    private static function inspectNetwork(?string $clientIp): array
    {
        return NetworkGuard::inspect($clientIp);
    }

    /** POST /attendance/network-check — live VPN/proxy verdict for the Mark Attendance page. */
    public function networkCheck(Request $request): void
    {
        $userId = Auth::id();
        $today  = date('Y-m-d');
        $net = NetworkGuard::inspect((string)$request->input('client_ip') ?: null);
        $net['is_wfh_today'] = self::isWfhToday($userId, $today);
        // Effective block only applies on office days.
        $net['would_block'] = $net['enabled'] && $net['flagged'] && !$net['is_wfh_today'];
        Response::success($net);
    }

    /**
     * Would a check-in at $at be late? Judged on the first check-in of the day
     * against the employee's shift (start + grace; else the global setting).
     * WFH days and an approved late-arrival / short-leave permission excuse it.
     * `late_after` is the cut-off, so the page can switch over live.
     */
    private static function lateInfo(int $userId, string $date, ?array $daily, string $at): array
    {
        $shift = \App\Models\Shift::forUser($userId);
        if ($shift) {
            $cutoff = strtotime($date . ' ' . substr((string)$shift['start_time'], 0, 5)) + (int)$shift['grace_minutes'] * 60;
        } else {
            $cutoff = strtotime($date . ' ' . \App\Support\Settings::get('work_start_time', '09:30'))
                + (int)\App\Support\Settings::get('late_grace_minutes', '15') * 60;
        }
        $late = $daily ? (bool)$daily['is_late'] : AttendanceService::isLateForShift($at, $shift);
        // Excused even after the cut-off: WFH today, or an approved permission.
        $excused = self::isWfhToday($userId, $date)
            || \App\Models\Permission::excusesLate($userId, $date, date('Y-m-d H:i:s', max(strtotime($at), $cutoff + 60)));
        return ['late' => $late && !$excused, 'excused' => $excused, 'late_after' => date('Y-m-d H:i:s', $cutoff)];
    }

    /** GET /attendance/today — current user's attendance summary + sessions for today. */
    public function today(Request $request): void
    {
        $userId = Auth::id();
        $today  = date('Y-m-d');
        $record = Attendance::forUserOnDate($userId, $today);
        $open   = AttendanceSession::openSession($userId, $today);
        $sessions = AttendanceSession::forDate($userId, $today);
        $holiday  = \App\Models\Holiday::onDate($today);
        $late     = self::lateInfo($userId, $today, $record, date('Y-m-d H:i:s'));

        Response::success([
            'date'         => $today,
            // Declared holiday: everyone is off, check-in is closed.
            'holiday'      => $holiday ? ['name' => $holiday['name'], 'recurring' => (int)$holiday['recurring']] : null,
            'attendance'   => $record,
            'sessions'     => $sessions,
            'open_session' => $open,
            // Multiple sessions/day: can check in whenever no session is open;
            // can check out only while a session is open.
            // One check-in / check-out per day: after checking out, the next
            // check-in opens tomorrow.
            'checked_out_today' => $open === null && count($sessions) > 0,
            'can_checkin'  => $open === null && count($sessions) === 0 && $holiday === null,
            'can_checkout' => $open !== null,
            // Late check-in: the page asks for a reason (Key Late / Prior
            // Permission / Others) when checking in now would be late.
            'late_now'     => $sessions ? false : $late['late'],
            'late_after'   => $late['late_after'],
            'late_excused' => $late['excused'],
            'late_reasons' => Attendance::LATE_REASONS,
            // Location rule for the UI: office geofence enforced unless WFH today.
            'is_wfh_today'      => self::isWfhToday($userId, $today),
            'geofence_enforced' => (int)\App\Support\Settings::get('geofence_enabled', '0') === 1,
            'geofences'         => \App\Core\Database::fetchAll(
                'SELECT name, latitude, longitude, radius_m FROM geofences WHERE status = "active" AND ' . \App\Support\Tenant::col()),
        ]);
    }

    /** POST /attendance/check-in — opens a new session (multiple per day allowed). */
    public function checkIn(Request $request): void
    {
        $userId = Auth::id();
        $today  = date('Y-m-d');

        // Declared holiday: everyone is off — no attendance to mark.
        if ($holiday = \App\Models\Holiday::onDate($today)) {
            Response::error("Today is a holiday ({$holiday['name']}). Attendance is not required.", 422,
                ['holiday' => [$holiday['name']]]);
        }

        // Prevent duplicate: must check out the current session before starting a new one.
        if (AttendanceSession::openSession($userId, $today)) {
            Response::error('You are already checked in. Please check out before checking in again.', 409);
        }
        // One check-in per day: once checked out, the next check-in is tomorrow.
        if (AttendanceSession::forDate($userId, $today)) {
            Response::error('You have already checked out today. You can check in again tomorrow.', 409,
                ['check_in' => ['Already checked out today.']]);
        }

        $v = new Validator($request->body, [
            'latitude'  => 'required|latitude',
            'longitude' => 'required|longitude',
            'selfie'    => 'required',
        ]);
        if ($v->fails()) {
            Response::error('Validation failed.', 422, $v->errors());
        }

        $lat = (float)$request->input('latitude');
        $lng = (float)$request->input('longitude');

        // Must declare today's work plan (at least one planned task) before checking in.
        if (\App\Models\DailyPlanItem::countFor($userId, $today) === 0) {
            Response::error('Add at least one task to today’s work plan before checking in.', 422,
                ['work_plan' => 'Declare what you plan to work on today.']);
        }

        // Office geofence (e.g. 100m) is enforced unless the employee is WFH today.
        // Returns the matched branch (any of multiple branches) for the record.
        $isWfh  = self::isWfhToday($userId, $today);
        $branch = self::enforceLocation($userId, $today, $lat, $lng);

        // Block VPN / proxy / IP-masking extensions; capture the verdict for the record.
        $net = self::inspectNetwork((string)$request->input('client_ip') ?: null);

        $now        = date('Y-m-d H:i:s');

        $daily = Attendance::forUserOnDate($userId, $today);
        // Late only judged on the FIRST check-in of the day, against the
        // employee's assigned shift; WFH / an approved permission excuse it.
        $isLate = self::lateInfo($userId, $today, $daily, $now)['late'];

        // A late first check-in needs a reason: Key Late / Prior Permission /
        // Others (with the employee's own text). Stored on the day's record.
        $lateReason = null;
        $lateNote   = null;
        if ($isLate && !$daily) {
            $lateReason = (string)$request->input('late_reason', '');
            $lateNote   = trim((string)$request->input('late_note', ''));
            if (!isset(Attendance::LATE_REASONS[$lateReason])) {
                Response::error('You are checking in late. Please select a reason for being late.', 422,
                    ['late_reason' => ['Select Key Late, Prior Permission or Others.']]);
            }
            if ($lateReason === 'others' && $lateNote === '') {
                Response::error('Please type the reason for being late.', 422,
                    ['late_note' => ['Type your reason.']]);
            }
            $lateNote = $lateNote !== '' ? mb_substr($lateNote, 0, 255) : null;
            Attendance::ensureLateColumns();
        }
        $needsApproval = $lateReason !== null && Attendance::needsLateApproval($userId);

        $selfiePath = Uploader::fromBase64((string)$request->input('selfie'), 'selfies', 'in_' . $userId);
        $faceOk     = $request->input('face_verified') ? 1 : 0;

        // 1) Create the session row.
        $sessionId = AttendanceSession::create([
            'user_id'         => $userId,
            'attendance_date' => $today,
            'check_in_time'   => $now,
            'check_in_lat'    => $lat,
            'check_in_lng'    => $lng,
            'check_in_selfie' => $selfiePath,
            'ip_address'      => $net['real_ip'],
            'client_ip'       => $net['client_ip'],
            'proxy_flag'      => $net['flagged'] ? 1 : 0,
            'proxy_reason'    => $net['flagged'] ? implode(', ', $net['reasons']) : null,
            'device_info'     => $request->userAgent(),
            'face_verified'   => $faceOk,
            'branch'          => $branch,
        ]);

        // 2) Create or re-open the per-day summary row.
        if (!$daily) {
            Attendance::create([
                'user_id'         => $userId,
                'attendance_date' => $today,
                'check_in_time'   => $now,
                'check_in_lat'    => $lat,
                'check_in_lng'    => $lng,
                'check_in_selfie' => $selfiePath,
                'ip_address'      => $net['real_ip'],
                'client_ip'       => $net['client_ip'],
                'proxy_flag'      => $net['flagged'] ? 1 : 0,
                'device_info'     => $request->userAgent(),
                'is_late'         => $isWfh ? 0 : ($isLate ? 1 : 0),
                'face_verified'   => $faceOk,
                'status'          => $isWfh ? 'wfh' : ($isLate ? 'late' : 'present'),
                'branch'          => $branch,
            ] + ($lateReason ? [
                'late_reason' => $lateReason, 'late_note' => $lateNote,
                // Chosen employees: the late mark waits for admin approval.
                'late_status' => $needsApproval ? 'pending' : null,
            ] : []));
        } else {
            // Re-opening for a new session today: clear the day's checkout marker.
            Attendance::update((int)$daily['id'], ['check_out_time' => null]);
        }

        // Start the work-tracking state machine for this session.
        AttendanceSession::update((int)$sessionId, ['work_status' => 'working']);
        AttendanceEvent::record($userId, (int)$sessionId, 'login', 'Work session started');

        Activity::log($userId, 'attendance.check_in', 'attendance_sessions', (string)$sessionId,
            "Checked in at {$now}" . ($isLate ? ' (late)' : ''), $request->ip());

        if ($isLate && !$daily) {
            $reasonText = Attendance::lateReasonText($lateReason, $lateNote);
            NotificationHelper::push($userId, 'late_alert', 'Late check-in',
                'You checked in late at ' . date('h:i A', strtotime($now)) . " — {$reasonText}."
                . ($needsApproval ? ' Sent for approval.' : ''));
            $name = (string)\App\Core\Database::scalar('SELECT full_name FROM users WHERE id = ?', [$userId]);
            $at   = date('h:i A', strtotime($now)) . " · {$reasonText}";
            if ($needsApproval) {
                // Only the people given approval permission are asked.
                foreach (Attendance::lateApproversFor($userId) as $approver) {
                    NotificationHelper::push($approver, 'late_approval', "Late check-in to approve: {$name}", $at);
                }
            } else {
                // Admin / HR see who was late and why.
                foreach (\App\Core\Database::fetchAll('SELECT id FROM users WHERE role_id IN (1,2) AND status = "active" AND id <> ? AND ' . \App\Support\Tenant::col(), [$userId]) as $admin) {
                    NotificationHelper::push((int)$admin['id'], 'late_checkin', "{$name} checked in late", $at);
                }
            }
        }

        $where = $branch ? " at {$branch}" : '';
        Response::success([
            'session_id'    => $sessionId,
            'check_in_time' => $now,
            'is_late'       => $isLate,
            'branch'        => $branch,
            'selfie'        => $selfiePath,
        ], ($isLate && !$daily
            ? "Checked in{$where} (marked late" . ($needsApproval ? ' — sent for approval' : '') . ').'
            : "Checked in{$where} successfully."), 201);
    }

    /** POST /attendance/check-out — closes the open session, re-aggregates the day. */
    public function checkOut(Request $request): void
    {
        $userId = Auth::id();
        $today  = date('Y-m-d');
        $open   = AttendanceSession::openSession($userId, $today);

        if (!$open) {
            Response::error('You are not checked in. Please check in first.', 409);
        }

        $v = new Validator($request->body, [
            'latitude'  => 'required|latitude',
            'longitude' => 'required|longitude',
            'selfie'    => 'nullable',
        ]);
        if ($v->fails()) {
            Response::error('Validation failed.', 422, $v->errors());
        }

        // A work summary is required before checking out.
        $workNote = trim((string)$request->input('work_note', ''));
        if ($workNote === '') {
            Response::error('Please describe the work you did this session before checking out.', 422,
                ['work_note' => 'Work summary is required.']);
        }
        if (mb_strlen($workNote) > 2000) {
            $workNote = mb_substr($workNote, 0, 2000);
        }

        // Today's work plan stays mandatory: it can't be emptied after check-in.
        if (\App\Models\DailyPlanItem::countFor($userId, $today) === 0) {
            Response::error('Add at least one task to today’s work plan before checking out.', 422,
                ['work_plan' => 'Declare what you worked on today.']);
        }

        // Same office-geofence rule on check-out (skipped for WFH days).
        self::enforceLocation($userId, $today, (float)$request->input('latitude'), (float)$request->input('longitude'));

        // Same VPN/proxy/IP-mask rule on check-out.
        $net = self::inspectNetwork((string)$request->input('client_ip') ?: null);

        $now            = date('Y-m-d H:i:s');
        $sessionMinutes = AttendanceService::workingMinutes($open['check_in_time'], $now);

        $selfiePath = null;
        if ($request->input('selfie')) {
            $selfiePath = Uploader::fromBase64((string)$request->input('selfie'), 'selfies', 'out_' . $userId);
        }

        // Overtime = time this session stayed open past the office end time.
        $overtimeSeconds = AttendanceService::overtimeSeconds($today, (string)$open['check_in_time'], $now);

        // 1) Close this session (with the employee's work summary).
        AttendanceSession::update((int)$open['id'], [
            'check_out_time'   => $now,
            'overtime_seconds' => $overtimeSeconds,
            'work_status'      => 'logged_out',
            'check_out_lat'    => (float)$request->input('latitude'),
            'check_out_lng'    => (float)$request->input('longitude'),
            'check_out_selfie' => $selfiePath,
            'working_minutes'  => $sessionMinutes,
            'work_note'        => $workNote,
            'client_ip'        => $net['client_ip'],
            'proxy_flag'       => $net['flagged'] ? 1 : 0,
            'proxy_reason'     => $net['flagged'] ? implode(', ', $net['reasons']) : null,
        ]);

        // 2) Re-aggregate the per-day summary (sum of all sessions today).
        $daily        = Attendance::forUserOnDate($userId, $today);
        $totalMinutes = AttendanceSession::totalMinutes($userId, $today);
        // Keep WFH days marked as WFH; otherwise derive present/late/half-day.
        $status = ($daily['status'] ?? '') === 'wfh'
            ? 'wfh'
            : AttendanceService::deriveStatus((bool)($daily['is_late'] ?? false), $totalMinutes);

        Attendance::update((int)$daily['id'], [
            'check_out_time'   => $now,
            'check_out_lat'    => (float)$request->input('latitude'),
            'check_out_lng'    => (float)$request->input('longitude'),
            'check_out_selfie' => $selfiePath,
            'working_minutes'  => $totalMinutes,
            'status'           => $status,
        ]);

        Activity::log($userId, 'attendance.check_out', 'attendance_sessions', (string)$open['id'],
            "Checked out at {$now} (session {$sessionMinutes} min, day total {$totalMinutes} min, overtime "
            . intdiv($overtimeSeconds, 60) . ' min)', $request->ip());
        AttendanceEvent::record($userId, (int)$open['id'], 'logout',
            'Checked out' . ($overtimeSeconds > 0 ? ' (overtime ' . intdiv($overtimeSeconds, 60) . 'm)' : ''));

        $sessionCount = count(AttendanceSession::forDate($userId, $today));

        Response::success([
            'check_out_time'    => $now,
            'session_minutes'   => $sessionMinutes,
            'total_minutes'     => $totalMinutes,
            'total_hours'       => round($totalMinutes / 60, 2),
            'overtime_minutes'  => intdiv($overtimeSeconds, 60),
            'sessions_today'    => $sessionCount,
            'status'            => $status,
            'can_checkin_again' => false,
        ], 'Checked out for today. You can check in again tomorrow.');
    }

    /**
     * Build the live work snapshot for one user today (status + timeline + totals).
     * Used by the employee heartbeat and the admin live board.
     */
    public static function snapshot(int $userId, string $today): array
    {
        $open  = AttendanceSession::openSession($userId, $today);
        $status = $open ? AttendanceSession::liveStatus($open) : 'logged_out';

        // Gross (login) minutes = closed sessions + the live open session.
        $sessionMinutes = $open ? AttendanceService::workingMinutes($open['check_in_time'], date('Y-m-d H:i:s')) : 0;
        $completed      = AttendanceSession::totalMinutes($userId, $today);

        // Rest = stored rest of every session + any in-progress rest on the open one.
        $restSeconds = (int)\App\Core\Database::scalar(
            'SELECT COALESCE(SUM(rest_seconds),0) FROM attendance_sessions WHERE user_id = ? AND attendance_date = ?',
            [$userId, $today]
        );
        if ($open) $restSeconds = max($restSeconds, AttendanceSession::effectiveRestSeconds($open)
            + (int)\App\Core\Database::scalar(
                'SELECT COALESCE(SUM(rest_seconds),0) FROM attendance_sessions WHERE user_id = ? AND attendance_date = ? AND id <> ?',
                [$userId, $today, $open['id']]));

        // Overtime = time each session stayed open past the office end time
        // (automatic; the live open session counts up to now).
        $overtimeSeconds = 0;
        foreach (AttendanceSession::forDate($userId, $today) as $s) {
            $overtimeSeconds += AttendanceService::overtimeSeconds($today, (string)$s['check_in_time'], $s['check_out_time']);
        }

        $grossMinutes  = $completed + $sessionMinutes;
        $restMinutes   = (int)round($restSeconds / 60);
        $activeMinutes = max(0, $grossMinutes - $restMinutes);

        // First login of the day (first session check-in).
        $firstIn = \App\Core\Database::scalar(
            'SELECT MIN(check_in_time) FROM attendance_sessions WHERE user_id = ? AND attendance_date = ?',
            [$userId, $today]
        );

        return [
            'has_open_session'  => $open !== null,
            'status'            => $status,
            'work_end_time'     => \App\Support\Settings::get('work_end_time', '18:30'),
            'login_time'        => $firstIn,
            'check_in_time'     => $open['check_in_time'] ?? null,
            'rest_started_at'   => $open['rest_started_at'] ?? null,
            // When overtime starts counting for the open session (office end time or later check-in).
            'overtime_started_at' => $open
                ? date('Y-m-d H:i:s', max(strtotime((string)$open['check_in_time']), AttendanceService::workEndTs($today)))
                : null,
            'overtime_min_minutes' => (int)\App\Support\Settings::get('overtime_min_minutes', '0'),
            'gross_minutes'     => $grossMinutes,
            'rest_minutes'      => $restMinutes,
            'rest_seconds'      => $restSeconds,
            'active_minutes'    => $activeMinutes,
            'overtime_minutes'  => (int)round($overtimeSeconds / 60),
            'overtime_seconds'  => $overtimeSeconds,
        ];
    }

    /** POST /attendance/activity — lightweight heartbeat; returns the live snapshot. */
    public function activity(Request $request): void
    {
        Response::success(self::snapshot(Auth::id(), date('Y-m-d')));
    }

    /** GET /attendance/live — the caller's own live work snapshot + timeline. */
    public function live(Request $request): void
    {
        $userId = Auth::id();
        $today  = date('Y-m-d');
        $snap = self::snapshot($userId, $today);
        $snap['timeline'] = AttendanceEvent::timeline($userId, $today);
        Response::success($snap);
    }

    /** POST /attendance/rest-start — device screen off / locked / sleeping. */
    public function restStart(Request $request): void
    {
        $userId = Auth::id();
        $today  = date('Y-m-d');
        $open   = AttendanceSession::openSession($userId, $today);
        if (!$open) { Response::success(self::snapshot($userId, $today)); }

        // Idempotent: only open a rest window if one isn't already open.
        if (empty($open['rest_started_at'])) {
            $now = date('Y-m-d H:i:s');
            AttendanceSession::update((int)$open['id'], [
                'rest_started_at' => $now,
                'work_status'     => 'rest',
            ]);
            AttendanceEvent::record($userId, (int)$open['id'], 'rest_start', 'Screen off / locked / sleep');
        }
        Response::success(self::snapshot($userId, $today));
    }

    /** POST /attendance/rest-end — screen back on; finalise the rest window. */
    public function restEnd(Request $request): void
    {
        $userId = Auth::id();
        $today  = date('Y-m-d');
        $open   = AttendanceSession::openSession($userId, $today);
        if (!$open) { Response::success(self::snapshot($userId, $today)); }

        $restWasOpen = !empty($open['rest_started_at']);
        if ($restWasOpen) {
            $delta = max(0, time() - strtotime((string)$open['rest_started_at']));
        } else {
            // Fallback (device slept before rest-start landed): trust client seconds.
            $delta = max(0, (int)$request->input('seconds', 0));
        }
        if ($delta > 86400) $delta = 86400; // clamp clock jumps

        // Back from rest: working, or overtime if it is past the office end time.
        $resume = AttendanceSession::liveStatus(['rest_started_at' => null] + $open);

        // Ignore sub-threshold hides that slipped through (brief app switches).
        if (!$restWasOpen && $delta < self::MIN_REST_SECONDS) {
            AttendanceSession::update((int)$open['id'], ['work_status' => $resume]);
            Response::success(self::snapshot($userId, $today));
        }

        AttendanceSession::update((int)$open['id'], [
            'rest_seconds'    => (int)$open['rest_seconds'] + $delta,
            'rest_started_at' => null,
            'work_status'     => $resume,
        ]);
        // For the sleep case (no live rest window) add the matching rest_start so
        // the timeline shows a clean pair rather than a lone rest_end.
        if (!$restWasOpen) {
            AttendanceEvent::record($userId, (int)$open['id'], 'rest_start',
                'Screen off / sleep', date('Y-m-d H:i:s', time() - $delta));
        }
        AttendanceEvent::record($userId, (int)$open['id'], 'rest_end', 'Rest ' . round($delta / 60) . 'm');
        self::syncDailyRest($userId, $today);

        Response::success(self::snapshot($userId, $today));
    }

    /**
     * POST /attendance/overtime-start — legacy ("Continue Working" popup).
     * Overtime is now counted automatically past the office end time; this
     * only marks the moment for the timeline and never changes the amount.
     */
    public function overtimeStart(Request $request): void
    {
        $userId = Auth::id();
        $today  = date('Y-m-d');
        $open   = AttendanceSession::openSession($userId, $today);
        if (!$open) { Response::success(self::snapshot($userId, $today)); }

        if (empty($open['overtime_started_at'])) {
            $now = date('Y-m-d H:i:s');
            AttendanceSession::update((int)$open['id'], [
                'overtime_started_at' => $now,
                'work_status'         => 'overtime',
            ]);
            AttendanceEvent::record($userId, (int)$open['id'], 'overtime_start', 'Continued working past standard hours');
        }
        Response::success(self::snapshot($userId, $today));
    }

    /**
     * POST /attendance/logout — finalise the open session (popup "Logout" / end of day).
     * Records logout time, total working/rest/overtime, no selfie required.
     */
    public function logout(Request $request): void
    {
        $userId = Auth::id();
        $today  = date('Y-m-d');
        $open   = AttendanceSession::openSession($userId, $today);
        if (!$open) {
            Response::success(self::snapshot($userId, $today), 'Already logged out.');
        }

        $now = date('Y-m-d H:i:s');

        // Close any in-progress rest first.
        $restSeconds = (int)$open['rest_seconds'];
        if (!empty($open['rest_started_at'])) {
            $restSeconds += max(0, time() - strtotime((string)$open['rest_started_at']));
            AttendanceEvent::record($userId, (int)$open['id'], 'rest_end', 'Auto-closed at logout');
        }

        // Overtime = time this session stayed open past the office end time.
        $overtimeSeconds = AttendanceService::overtimeSeconds($today, (string)$open['check_in_time'], $now);

        $sessionMinutes = AttendanceService::workingMinutes($open['check_in_time'], $now);

        AttendanceSession::update((int)$open['id'], [
            'check_out_time'   => $now,
            'working_minutes'  => $sessionMinutes,
            'rest_seconds'     => $restSeconds,
            'rest_started_at'  => null,
            'overtime_seconds' => $overtimeSeconds,
            'work_status'      => 'logged_out',
        ]);

        // Re-aggregate the per-day summary.
        $daily        = Attendance::forUserOnDate($userId, $today);
        $totalMinutes = AttendanceSession::totalMinutes($userId, $today);
        if ($daily) {
            Attendance::update((int)$daily['id'], [
                'check_out_time'  => $now,
                'working_minutes' => $totalMinutes,
                'rest_seconds'    => AttendanceSession::totalRestSeconds($userId, $today),
                'status'          => AttendanceService::deriveStatus((bool)$daily['is_late'], $totalMinutes),
            ]);
        }

        AttendanceEvent::record($userId, (int)$open['id'], 'logout',
            "Logged out (work {$sessionMinutes}m, overtime " . round($overtimeSeconds / 60) . "m)");
        Activity::log($userId, 'attendance.logout', 'attendance_sessions', (string)$open['id'],
            "Logged out at {$now}", $request->ip());

        Response::success(self::snapshot($userId, $today), 'Logged out. Attendance finalised.');
    }

    /** Keep the daily summary's rest_seconds in sync with its sessions. */
    private static function syncDailyRest(int $userId, string $today): void
    {
        $daily = Attendance::forUserOnDate($userId, $today);
        if ($daily) {
            Attendance::update((int)$daily['id'], [
                'rest_seconds' => AttendanceSession::totalRestSeconds($userId, $today),
            ]);
        }
    }

    /** GET /attendance/calendar?month=YYYY-MM&user_id= — month grid data. */
    public function calendar(Request $request): void
    {
        $userId = Auth::id();
        if ($request->query['user_id'] ?? null) {
            Guard::allow(['super_admin', 'admin']);
            $userId = (int)$request->query['user_id'];
            \App\Support\Tenant::assertUser($userId);
        }
        $month = (string)($request->query['month'] ?? date('Y-m'));
        if (!preg_match('/^\d{4}-\d{2}$/', $month)) {
            $month = date('Y-m');
        }
        $start = $month . '-01';
        $end   = date('Y-m-t', strtotime($start));

        $rows = \App\Core\Database::fetchAll(
            'SELECT attendance_date, status, check_in_time, check_out_time, working_minutes, is_late, face_verified
             FROM attendance WHERE user_id = ? AND attendance_date BETWEEN ? AND ?',
            [$userId, $start, $end]
        );
        $days = [];
        $counts = ['present' => 0, 'late' => 0, 'absent' => 0, 'leave' => 0, 'half_day' => 0, 'wfh' => 0];
        foreach ($rows as $r) {
            $days[$r['attendance_date']] = $r;
            if (isset($counts[$r['status']])) {
                $counts[$r['status']]++;
            }
        }

        // Holidays that fall in this month (explicit date or recurring month/day).
        $holidays = \App\Core\Database::fetchAll(
            'SELECT name, holiday_date,
                    CASE WHEN recurring = 1
                         THEN DATE_FORMAT(?, CONCAT("%Y-", DATE_FORMAT(holiday_date, "%m-%d")))
                         ELSE holiday_date END AS resolved_date
             FROM holidays
             WHERE ' . \App\Support\Tenant::col() . ' AND ((holiday_date BETWEEN ? AND ?)
                OR (recurring = 1 AND DATE_FORMAT(holiday_date, "%m") = ?))',
            [$start, $start, $end, substr($month, 5, 2)]
        );
        $holidayMap = [];
        foreach ($holidays as $h) {
            $holidayMap[$h['resolved_date']] = $h['name'];
        }

        Response::success([
            'month'    => $month,
            'days'     => $days,
            'holidays' => $holidayMap,
            'counts'   => $counts,
        ]);
    }

    /** GET /attendance/history — own history (employees) or any user (admin via ?user_id). */
    public function history(Request $request): void
    {
        // Default: the caller's own history. Admins may pass user_id=<id> for
        // one employee or user_id=all for everyone (Super Admin never clocks
        // in, so "own history" is always empty for that account).
        $userId = Auth::id();
        $target = (string)($request->query['user_id'] ?? '');
        if ($target !== '' && $target !== (string)Auth::id()) {
            Guard::allow(['super_admin', 'admin']);
            $userId = $target === 'all' ? null : (int)$target;
            if ($userId !== null) {
                \App\Support\Tenant::assertUser($userId);
            }
        }
        $status = (string)($request->query['status'] ?? '');
        $allowedStatus = ['present', 'late', 'half_day', 'absent', 'leave', 'wfh'];
        $page    = max(1, (int)($request->query['page'] ?? 1));
        $perPage = min(100, max(5, (int)($request->query['per_page'] ?? 15)));
        $result  = Attendance::history(
            $userId,
            ($request->query['from'] ?? null) ?: null,
            ($request->query['to'] ?? null) ?: null,
            $page,
            $perPage,
            in_array($status, $allowedStatus, true) ? $status : null
        );
        Response::success($result);
    }
}
