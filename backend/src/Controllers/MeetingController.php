<?php

declare(strict_types=1);

namespace App\Controllers;

use App\Core\Auth;
use App\Core\Database;
use App\Core\Request;
use App\Core\Response;
use App\Core\Validator;
use App\Models\Meeting;
use App\Models\Notification;
use App\Support\Activity;
use App\Support\Guard;

final class MeetingController
{
    /** Minutes before the start that "Join" opens. */
    private const JOIN_EARLY_MINUTES = 15;

    /** GET /meetings[?status=] — all (admin) or the caller's meetings, with live status. */
    public function index(Request $request): void
    {
        $status = $request->query['status'] ?? null;
        $status = is_string($status) && $status !== '' ? $status : null;
        Response::success(Meeting::listFor(Auth::id(), Guard::isAdmin(), $status));
    }

    /** GET /meetings/{id} — meeting detail + attendee roster (admin, organiser or invitee). */
    public function show(Request $request): void
    {
        $id = (int)$request->params['id'];
        $meeting = Meeting::findLive($id);
        if (!$meeting) {
            Response::error('Meeting not found.', 404);
        }
        if (!$this->canManage($meeting) && !Meeting::isInvitee($id, Auth::id())) {
            Response::error('Forbidden.', 403);
        }
        $meeting['attendees'] = Meeting::attendees($id);
        Response::success($meeting);
    }

    /** POST /meetings — any employee schedules a meeting and invites colleagues. */
    public function store(Request $request): void
    {
        $data = $this->validated($request, Auth::id());
        $id = Meeting::create($data['meeting'] + ['status' => 'scheduled', 'created_by' => Auth::id()]);
        Meeting::setAttendees($id, $data['attendees']);

        $this->notify($data['attendees'], 'meeting_invite', 'Meeting invitation',
            $data['meeting']['title'] . ' · ' . $this->when($data['meeting']['meeting_date']));
        Activity::log(Auth::id(), 'meeting.create', 'meetings', (string)$id, null, $request->ip());
        Response::success(Meeting::findLive($id), 'Meeting scheduled.', 201);
    }

    /** PUT /meetings/{id} — admin or organiser edits a meeting and its invitees. */
    public function update(Request $request): void
    {
        $id = (int)$request->params['id'];
        $meeting = $this->managed($id);
        if (in_array($meeting['status'], ['completed', 'cancelled'], true)) {
            Response::error('A ' . $meeting['status'] . ' meeting can no longer be edited.', 422);
        }

        $data = $this->validated($request, (int)$meeting['created_by']);
        Meeting::update($id, $data['meeting']);
        $before = Meeting::attendeeIds($id);
        $added = Meeting::setAttendees($id, $data['attendees']);

        $title = $data['meeting']['title'];
        $this->notify($added, 'meeting_invite', 'Meeting invitation',
            $title . ' · ' . $this->when($data['meeting']['meeting_date']));
        $moved = $meeting['meeting_date'] !== $data['meeting']['meeting_date'];
        $this->notify(array_values(array_intersect($before, $data['attendees'])), 'meeting_update',
            $moved ? 'Meeting rescheduled' : 'Meeting updated',
            $title . ' · ' . $this->when($data['meeting']['meeting_date']));

        Activity::log(Auth::id(), 'meeting.update', 'meetings', (string)$id, null, $request->ip());
        Response::success(Meeting::findLive($id), 'Meeting updated.');
    }

    /** PATCH /meetings/{id}/cancel — admin or organiser cancels; invitees are told. */
    public function cancel(Request $request): void
    {
        $id = (int)$request->params['id'];
        $meeting = $this->managed($id);
        if (in_array($meeting['status'], ['completed', 'cancelled'], true)) {
            Response::error('This meeting is already ' . $meeting['status'] . '.', 422);
        }
        Meeting::update($id, ['status' => 'cancelled']);
        $this->notify(Meeting::attendeeIds($id), 'meeting_cancelled', 'Meeting cancelled',
            $meeting['title'] . ' · ' . $this->when($meeting['meeting_date']));
        Activity::log(Auth::id(), 'meeting.cancel', 'meetings', (string)$id, null, $request->ip());
        Response::success(Meeting::findLive($id), 'Meeting cancelled.');
    }

    /** DELETE /meetings/{id} — admin or organiser removes a meeting. */
    public function destroy(Request $request): void
    {
        $id = (int)$request->params['id'];
        $meeting = $this->managed($id);
        // Deleting a meeting that has not happened yet is effectively a cancellation.
        if (in_array($meeting['status'], ['scheduled', 'ongoing'], true)) {
            $this->notify(Meeting::attendeeIds($id), 'meeting_cancelled', 'Meeting cancelled',
                $meeting['title'] . ' · ' . $this->when($meeting['meeting_date']));
        }
        Meeting::delete($id); // attendees cascade
        Activity::log(Auth::id(), 'meeting.delete', 'meetings', (string)$id, null, $request->ip());
        Response::success(null, 'Meeting deleted.');
    }

    /** PATCH /meetings/{id}/respond — invitee accepts / declines (until it ends). */
    public function respond(Request $request): void
    {
        $id = (int)$request->params['id'];
        $v = new Validator($request->body, ['response' => 'required|in:accepted,declined']);
        if ($v->fails()) {
            Response::error('Validation failed.', 422, $v->errors());
        }
        $meeting = Meeting::findLive($id);
        if (!$meeting) {
            Response::error('Meeting not found.', 404);
        }
        if (!Meeting::isInvitee($id, Auth::id())) {
            Response::error('You are not invited to this meeting.', 403);
        }
        if (in_array($meeting['status'], ['completed', 'cancelled'], true)) {
            Response::error('This meeting is ' . $meeting['status'] . '.', 422);
        }
        $response = (string)$request->input('response');
        Database::run('UPDATE meeting_attendees SET response = ? WHERE meeting_id = ? AND user_id = ?',
            [$response, $id, Auth::id()]);

        // Let the organiser know (not when they answer their own invite).
        if ((int)$meeting['created_by'] !== Auth::id()) {
            $name = (string)Database::scalar('SELECT full_name FROM users WHERE id = ?', [Auth::id()]);
            $this->notify([(int)$meeting['created_by']], 'meeting_update',
                $name . ' ' . $response . ' your meeting', $meeting['title'] . ' · ' . $this->when($meeting['meeting_date']));
        }
        Response::success(null, 'Response saved.');
    }

    /** POST /meetings/{id}/attend — invitee marks themselves present (joins). */
    public function attend(Request $request): void
    {
        $id = (int)$request->params['id'];
        $meeting = Meeting::findLive($id);
        if (!$meeting) {
            Response::error('Meeting not found.', 404);
        }
        if (!Meeting::isInvitee($id, Auth::id())) {
            Response::error('You are not invited to this meeting.', 403);
        }
        if ($meeting['status'] === 'cancelled') {
            Response::error('This meeting was cancelled.', 422);
        }
        if (strtotime($meeting['meeting_date']) - time() > self::JOIN_EARLY_MINUTES * 60) {
            Response::error('You can join from ' . self::JOIN_EARLY_MINUTES . ' minutes before the start.', 422);
        }
        Database::run(
            "UPDATE meeting_attendees
             SET attended = 1, attended_at = COALESCE(attended_at, NOW()),
                 response = IF(response = 'declined', 'accepted', response)
             WHERE meeting_id = ? AND user_id = ?",
            [$id, Auth::id()]
        );
        Activity::log(Auth::id(), 'meeting.attend', 'meetings', (string)$id, null, $request->ip());
        Response::success(null, 'Attendance marked.');
    }

    /** Validate + normalise the create/update payload. */
    private function validated(Request $request, int $organizerId): array
    {
        $v = new Validator($request->body, [
            'title'        => 'required|max:180',
            'meeting_date' => 'required',
            'attendees'    => 'required',
        ]);
        if ($v->fails()) {
            Response::error('Validation failed.', 422, $v->errors());
        }
        $ts = strtotime((string)$request->input('meeting_date'));
        if ($ts === false) {
            Response::error('Enter a valid date and time.', 422, ['meeting_date' => ['Enter a valid date and time.']]);
        }
        // Small grace so "now" typed a minute ago still passes.
        if ($ts < time() - 5 * 60) {
            Response::error('The meeting time is in the past.', 422, ['meeting_date' => ['Pick a future date and time.']]);
        }
        $duration = (int)$request->input('duration_minutes', 30);
        if ($duration < 5 || $duration > 480) {
            Response::error('Duration must be between 5 minutes and 8 hours.', 422, ['duration_minutes' => ['Between 5 and 480 minutes.']]);
        }

        // Invitees: active users only, never the organiser themselves.
        $ids = array_values(array_diff($this->normalizeAttendees($request->input('attendees')), [$organizerId]));
        $ids = $ids ? array_map('intval', array_column(Database::fetchAll(
            'SELECT id FROM users WHERE status = "active" AND ' . \App\Support\Tenant::col() . ' AND id IN (' . implode(',', array_fill(0, count($ids), '?')) . ')',
            $ids
        ), 'id')) : [];
        if ($ids === []) {
            Response::error('Select at least one attendee.', 422, ['attendees' => ['Select at least one attendee.']]);
        }

        return [
            'meeting' => [
                'title'            => trim((string)$request->input('title')),
                'agenda'           => trim((string)$request->input('agenda', '')) ?: null,
                'meeting_date'     => date('Y-m-d H:i:s', $ts),
                'duration_minutes' => $duration,
                'location'         => trim((string)$request->input('location', '')) ?: null,
                'meeting_link'     => $this->resolveLink($request->input('meeting_link')),
            ],
            'attendees' => $ids,
        ];
    }

    /** Load a meeting the caller may manage, or stop with 404/403. */
    private function managed(int $id): array
    {
        $meeting = Meeting::findLive($id);
        if (!$meeting) {
            Response::error('Meeting not found.', 404);
        }
        if (!$this->canManage($meeting)) {
            Response::error('Only the organiser or an admin can change this meeting.', 403);
        }
        return $meeting;
    }

    private function notify(array $userIds, string $type, string $title, string $message): void
    {
        foreach (array_unique($userIds) as $uid) {
            if ((int)$uid !== Auth::id()) {
                Notification::push((int)$uid, $type, $title, $message);
            }
        }
    }

    private function when(string $datetime): string
    {
        return date('d M Y, h:i A', strtotime($datetime));
    }

    /**
     * Use the supplied link, or auto-generate an instant video-call room.
     * Real Google Meet links need the Google Calendar API + OAuth/Workspace, so
     * we generate a Jitsi Meet room instead: visiting the URL creates/joins the
     * room immediately with no API key. Format mirrors Meet's `xxx-xxxx-xxx` code.
     */
    private function resolveLink(mixed $link): string
    {
        $link = is_string($link) ? trim($link) : '';
        if ($link !== '') {
            if (!preg_match('~^https?://~i', $link)) {
                $link = 'https://' . $link;
            }
            return $link;
        }
        $code = $this->randCode(3) . '-' . $this->randCode(4) . '-' . $this->randCode(3);
        return 'https://meet.jit.si/CloudHawk-' . $code;
    }

    private function randCode(int $len): string
    {
        $s = '';
        for ($i = 0; $i < $len; $i++) {
            $s .= chr(random_int(97, 122)); // a-z
        }
        return $s;
    }

    /** Admins manage any meeting; everyone else only the ones they organised. */
    private function canManage(array $meeting): bool
    {
        return Guard::isAdmin() || (int)($meeting['created_by'] ?? 0) === Auth::id();
    }

    /** Accept attendees as an array, JSON string, or CSV. */
    private function normalizeAttendees(mixed $raw): array
    {
        if (is_string($raw)) {
            $decoded = json_decode($raw, true);
            $raw = is_array($decoded) ? $decoded : explode(',', $raw);
        }
        if (!is_array($raw)) {
            return [];
        }
        return array_values(array_unique(array_filter(array_map('intval', $raw), fn($v) => $v > 0)));
    }
}
