<?php

declare(strict_types=1);

namespace App\Models;

use App\Core\Database;

final class Message extends BaseModel
{
    protected static string $table = 'messages';
    protected static array $fillable = ['sender_id', 'recipient_id', 'group_id', 'body', 'is_read', 'read_at',
        'attachment_path', 'attachment_name', 'attachment_mime', 'sticker_id', 'edited_at'];
    protected static ?string $ownerColumn = 'sender_id';

    /** Seconds since last_seen_at within which a user counts as "online". */
    private const ONLINE_WINDOW = 120;

    // ---------------------------------------------------------------- direct

    /** Direct thread between two users, oldest first. */
    public static function thread(int $a, int $b, int $limit = 300): array
    {
        return Database::fetchAll(
            "SELECT m.id, m.sender_id, m.recipient_id, m.body,
                    m.attachment_path, m.attachment_name, m.attachment_mime,
                    m.sticker_id, s.image_path AS sticker_path,
                    m.is_read, m.read_at, m.is_pinned, m.pinned_at, m.edited_at, m.created_at
             FROM messages m
             LEFT JOIN stickers s ON s.id = m.sticker_id
             WHERE m.group_id IS NULL
               AND ((m.sender_id = ? AND m.recipient_id = ?) OR (m.sender_id = ? AND m.recipient_id = ?))
             ORDER BY m.id ASC LIMIT ?",
            [$a, $b, $b, $a, $limit]
        );
    }

    /** Mark every direct message from $sender to $me as read. */
    public static function markRead(int $me, int $sender): int
    {
        return Database::run(
            "UPDATE messages SET is_read = 1, read_at = NOW()
             WHERE group_id IS NULL AND recipient_id = ? AND sender_id = ? AND is_read = 0",
            [$me, $sender]
        )->rowCount();
    }

    // ---------------------------------------------------------------- groups

    public static function isGroupMember(int $groupId, int $userId): bool
    {
        return (int)Database::scalar(
            'SELECT COUNT(*) FROM chat_group_members WHERE group_id = ? AND user_id = ?',
            [$groupId, $userId]
        ) > 0;
    }

    public static function groupMembers(int $groupId): array
    {
        return Database::fetchAll(
            "SELECT u.id, u.full_name, u.employee_code, u.profile_photo,
                    (u.last_seen_at >= (NOW() - INTERVAL " . self::ONLINE_WINDOW . " SECOND)) AS online
             FROM chat_group_members m JOIN users u ON u.id = m.user_id
             WHERE m.group_id = ? ORDER BY u.full_name",
            [$groupId]
        );
    }

    /** Group thread with sender names, oldest first. */
    public static function groupThread(int $groupId, int $limit = 300): array
    {
        return Database::fetchAll(
            "SELECT m.id, m.sender_id, m.group_id, m.body,
                    m.attachment_path, m.attachment_name, m.attachment_mime,
                    m.sticker_id, s.image_path AS sticker_path,
                    m.is_pinned, m.pinned_at, m.edited_at, m.created_at, u.full_name AS sender_name
             FROM messages m
             JOIN users u ON u.id = m.sender_id
             LEFT JOIN stickers s ON s.id = m.sticker_id
             WHERE m.group_id = ? ORDER BY m.id ASC LIMIT ?",
            [$groupId, $limit]
        );
    }

    /** Advance this member's read pointer to the latest message in the group. */
    public static function markGroupRead(int $groupId, int $me): void
    {
        $maxId = (int)Database::scalar('SELECT COALESCE(MAX(id), 0) FROM messages WHERE group_id = ?', [$groupId]);
        Database::run(
            "INSERT INTO chat_group_reads (group_id, user_id, last_read_message_id) VALUES (?, ?, ?)
             ON DUPLICATE KEY UPDATE last_read_message_id = GREATEST(last_read_message_id, VALUES(last_read_message_id))",
            [$groupId, $me, $maxId]
        );
    }

    // ---------------------------------------------------------------- pin

    public static function togglePin(int $messageId, int $userId): bool
    {
        $row = self::find($messageId);
        if (!$row) return false;
        $next = $row['is_pinned'] ? 0 : 1;
        Database::run(
            'UPDATE messages SET is_pinned = ?, pinned_at = ?, pinned_by = ? WHERE id = ?',
            [$next, $next ? date('Y-m-d H:i:s') : null, $next ? $userId : null, $messageId]
        );
        return (bool)$next;
    }

    // ------------------------------------------------------------ overview

    /** Total unread = direct messages + unseen group messages. */
    public static function unreadTotal(int $me): int
    {
        $direct = (int)Database::scalar(
            'SELECT COUNT(*) FROM messages WHERE group_id IS NULL AND recipient_id = ? AND is_read = 0',
            [$me]
        );
        $group = (int)Database::scalar(
            "SELECT COUNT(*) FROM messages m
             JOIN chat_group_members gm ON gm.group_id = m.group_id AND gm.user_id = ?
             LEFT JOIN chat_group_reads gr ON gr.group_id = m.group_id AND gr.user_id = ?
             WHERE m.group_id IS NOT NULL AND m.sender_id <> ?
               AND m.id > COALESCE(gr.last_read_message_id, 0)",
            [$me, $me, $me]
        );
        return $direct + $group;
    }

    /** Unified conversation list: direct colleagues + groups, recent first. */
    public static function conversations(int $me): array
    {
        $direct = Database::fetchAll(
            "SELECT u.id, u.full_name, u.employee_code, u.profile_photo,
                    r.name AS role_name,
                    (u.last_seen_at >= (NOW() - INTERVAL " . self::ONLINE_WINDOW . " SECOND)) AS online,
                    u.last_seen_at,
                    lm.body AS last_body, lm.attachment_name AS last_attachment, lm.sticker_id AS last_sticker_id,
                    lm.created_at AS last_at, lm.sender_id AS last_sender_id,
                    COALESCE(uc.unread, 0) AS unread
             FROM users u
             JOIN roles r ON r.id = u.role_id
             LEFT JOIN (
                 SELECT other_id, body, attachment_name, sticker_id, created_at, sender_id FROM (
                     SELECT IF(sender_id = ?, recipient_id, sender_id) AS other_id, body, attachment_name, sticker_id, created_at, sender_id,
                            ROW_NUMBER() OVER (PARTITION BY IF(sender_id = ?, recipient_id, sender_id) ORDER BY id DESC) AS rn
                     FROM messages WHERE group_id IS NULL AND (sender_id = ? OR recipient_id = ?)
                 ) t WHERE rn = 1
             ) lm ON lm.other_id = u.id
             LEFT JOIN (
                 SELECT sender_id, COUNT(*) AS unread FROM messages
                 WHERE group_id IS NULL AND recipient_id = ? AND is_read = 0 GROUP BY sender_id
             ) uc ON uc.sender_id = u.id
             WHERE u.id <> ? AND u.status = 'active' AND " . \App\Support\Tenant::col('u'),
            [$me, $me, $me, $me, $me, $me]
        );
        foreach ($direct as &$d) {
            $d['type'] = 'direct';
            $d['online'] = (int)$d['online'] === 1;
            $d['unread'] = (int)$d['unread'];
        }
        unset($d);

        $groups = Database::fetchAll(
            "SELECT g.id, g.name, g.photo, g.created_by,
                    (g.created_by = ?) AS is_creator,
                    (SELECT COUNT(*) FROM chat_group_members x WHERE x.group_id = g.id) AS member_count,
                    lm.body AS last_body, lm.attachment_name AS last_attachment, lm.sticker_id AS last_sticker_id,
                    lm.created_at AS last_at, lm.sender_id AS last_sender_id,
                    su.full_name AS last_sender_name,
                    (SELECT COUNT(*) FROM messages m2
                       WHERE m2.group_id = g.id AND m2.sender_id <> ?
                         AND m2.id > COALESCE(gr.last_read_message_id, 0)) AS unread
             FROM chat_groups g
             JOIN chat_group_members me ON me.group_id = g.id AND me.user_id = ?
             LEFT JOIN chat_group_reads gr ON gr.group_id = g.id AND gr.user_id = ?
             LEFT JOIN (
                 SELECT group_id, body, attachment_name, sticker_id, created_at, sender_id FROM (
                     SELECT group_id, body, attachment_name, sticker_id, created_at, sender_id,
                            ROW_NUMBER() OVER (PARTITION BY group_id ORDER BY id DESC) AS rn
                     FROM messages WHERE group_id IS NOT NULL
                 ) t WHERE rn = 1
             ) lm ON lm.group_id = g.id
             LEFT JOIN users su ON su.id = lm.sender_id",
            [$me, $me, $me, $me]
        );
        foreach ($groups as &$gr) {
            $gr['type'] = 'group';
            $gr['is_creator'] = (int)$gr['is_creator'] === 1;
            $gr['member_count'] = (int)$gr['member_count'];
            $gr['unread'] = (int)$gr['unread'];
        }
        unset($gr);

        $all = array_merge($direct, $groups);
        usort($all, static function ($a, $b) {
            $ax = $a['last_at'] ?? ''; $bx = $b['last_at'] ?? '';
            if ($ax === $bx) return strcmp((string)($a['full_name'] ?? $a['name']), (string)($b['full_name'] ?? $b['name']));
            return strcmp($bx, $ax); // recent first, empties sink
        });
        return $all;
    }
}
