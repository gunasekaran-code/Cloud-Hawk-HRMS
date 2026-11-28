<?php

declare(strict_types=1);

namespace App\Models;

use App\Core\Database;

final class Meeting extends BaseModel
{
    protected static string $table = 'meetings';
    protected static array $fillable = [
        'title', 'agenda', 'meeting_date', 'duration_minutes',
        'location', 'meeting_link', 'status', 'created_by',
    ];
    protected static ?string $tenantColumn = 'company_id';

    public const STATUSES = ['scheduled', 'ongoing', 'completed', 'cancelled'];

    /**
     * Live status, derived from the clock rather than the stored column (which
     * stays "scheduled" forever): before the start → scheduled, between start
     * and start + duration → ongoing, afterwards → completed. Cancelled wins.
     */
    private const LIVE_STATUS = "CASE
            WHEN m.status = 'cancelled' THEN 'cancelled'
            WHEN m.status = 'completed' THEN 'completed'
            WHEN :now1 < m.meeting_date THEN 'scheduled'
            WHEN :now2 < m.meeting_date + INTERVAL m.duration_minutes MINUTE THEN 'ongoing'
            ELSE 'completed' END";

    /**
     * Meetings visible to a user: every meeting ($all, admins) or the ones they
     * are invited to / organised — always with the caller's own response,
     * attendance and organiser flag, plus invitee / accepted / attended counts.
     */
    public static function listFor(int $userId, bool $all, ?string $status): array
    {
        $now = date('Y-m-d H:i:s');
        $params = ['now1' => $now, 'now2' => $now, 'uid1' => $userId, 'uid2' => $userId];
        $where = \App\Support\Tenant::col('m') . ($all ? '' : ' AND (a.id IS NOT NULL OR m.created_by = :uid3)');
        if (!$all) $params['uid3'] = $userId;
        $having = '';
        if ($status !== null && in_array($status, self::STATUSES, true)) {
            $having = ' HAVING status = :status';
            $params['status'] = $status;
        }
        return Database::fetchAll(
            "SELECT m.id, m.title, m.agenda, m.meeting_date, m.duration_minutes, m.location,
                    m.meeting_link, m.created_by, m.created_at,
                    m.meeting_date + INTERVAL m.duration_minutes MINUTE AS end_date,
                    " . self::LIVE_STATUS . " AS status,
                    u.full_name AS organizer,
                    a.response, a.attended, a.attended_at,
                    (m.created_by = :uid1) AS is_organizer,
                    (SELECT COUNT(*) FROM meeting_attendees x WHERE x.meeting_id = m.id) AS invitee_count,
                    (SELECT COUNT(*) FROM meeting_attendees x WHERE x.meeting_id = m.id AND x.response = 'accepted') AS accepted_count,
                    (SELECT COUNT(*) FROM meeting_attendees x WHERE x.meeting_id = m.id AND x.response = 'declined') AS declined_count,
                    (SELECT COUNT(*) FROM meeting_attendees x WHERE x.meeting_id = m.id AND x.attended = 1) AS attended_count
             FROM meetings m
             LEFT JOIN meeting_attendees a ON a.meeting_id = m.id AND a.user_id = :uid2
             LEFT JOIN users u ON u.id = m.created_by
             WHERE {$where}{$having}
             ORDER BY m.meeting_date DESC",
            $params
        );
    }

    /** One meeting with its live status (null if missing). */
    public static function findLive(int $id): ?array
    {
        $now = date('Y-m-d H:i:s');
        $row = Database::fetch(
            "SELECT m.*, m.status AS stored_status, " . self::LIVE_STATUS . " AS status,
                    m.meeting_date + INTERVAL m.duration_minutes MINUTE AS end_date,
                    u.full_name AS organizer
             FROM meetings m LEFT JOIN users u ON u.id = m.created_by
             WHERE m.id = :id AND " . \App\Support\Tenant::col('m'),
            ['now1' => $now, 'now2' => $now, 'id' => $id]
        );
        return $row ?: null;
    }

    /** Is the user invited to the meeting? */
    public static function isInvitee(int $meetingId, int $userId): bool
    {
        return (int)Database::scalar(
            'SELECT COUNT(*) FROM meeting_attendees WHERE meeting_id = ? AND user_id = ?',
            [$meetingId, $userId]
        ) > 0;
    }

    /** User ids invited to a meeting. */
    public static function attendeeIds(int $meetingId): array
    {
        return array_map('intval', array_column(
            Database::fetchAll('SELECT user_id FROM meeting_attendees WHERE meeting_id = ?', [$meetingId]),
            'user_id'
        ));
    }

    /** Attendee roster for one meeting (with names). */
    public static function attendees(int $meetingId): array
    {
        return Database::fetchAll(
            "SELECT a.user_id, a.response, a.attended, a.attended_at,
                    u.full_name, u.employee_code, u.profile_photo
             FROM meeting_attendees a
             JOIN users u ON u.id = a.user_id
             WHERE a.meeting_id = ?
             ORDER BY u.full_name",
            [$meetingId]
        );
    }

    /**
     * Sync the invitee list, keeping existing responses/attendance for people
     * who stay invited. Returns the ids that were newly added.
     */
    public static function setAttendees(int $meetingId, array $userIds): array
    {
        // Only colleagues from the meeting's own company can be invited.
        $want = \App\Support\Tenant::filterUsers($userIds);
        $have = self::attendeeIds($meetingId);
        $remove = array_diff($have, $want);
        if ($remove) {
            $in = implode(',', array_fill(0, count($remove), '?'));
            Database::run("DELETE FROM meeting_attendees WHERE meeting_id = ? AND user_id IN ($in)",
                array_merge([$meetingId], array_values($remove)));
        }
        $added = array_values(array_diff($want, $have));
        foreach ($added as $uid) {
            Database::run('INSERT IGNORE INTO meeting_attendees (meeting_id, user_id) VALUES (?, ?)', [$meetingId, $uid]);
        }
        return $added;
    }
}
