<?php

declare(strict_types=1);

namespace App\Controllers;

use App\Core\Auth;
use App\Core\Database;
use App\Core\Request;
use App\Core\Response;
use App\Models\Message;
use App\Models\Notification;
use App\Models\User;
use App\Support\Uploader;

/**
 * Internal messaging (Teams-like): 1-to-1 + group chats, presence, read
 * receipts and pinned messages. Everything is scoped to the authenticated user.
 */
final class MessageController
{
    /** GET /messages/conversations — direct colleagues + groups, recent first. */
    public function conversations(Request $request): void
    {
        Response::success([
            'conversations' => Message::conversations(Auth::id()),
            'unread_total'  => Message::unreadTotal(Auth::id()),
        ]);
    }

    /** GET /messages/unread — badge count only. */
    public function unread(Request $request): void
    {
        Response::success(['unread_total' => Message::unreadTotal(Auth::id())]);
    }

    /** GET /messages/{id} — direct thread with a colleague (marks read). */
    public function thread(Request $request): void
    {
        $me = (int)Auth::id();
        $other = (int)$request->params['id'];
        $peer = Database::fetch(
            "SELECT u.id, u.full_name, u.employee_code, u.profile_photo, u.phone, u.email,
                    u.last_seen_at, r.name AS role_name, des.name AS designation, d.name AS department,
                    (u.last_seen_at >= (NOW() - INTERVAL 120 SECOND)) AS online
             FROM users u
             JOIN roles r ON r.id = u.role_id
             LEFT JOIN designations des ON des.id = u.designation_id
             LEFT JOIN departments d ON d.id = u.department_id
             WHERE u.id = ? AND u.status = 'active' AND " . \App\Support\Tenant::col('u'),
            [$other]
        );
        if (!$peer || $other === $me) {
            Response::error('Conversation not found.', 404);
        }
        Message::markRead($me, $other);
        $peer['id'] = (int)$peer['id'];
        $peer['online'] = (int)$peer['online'] === 1;
        Response::success([
            'peer'         => $peer,
            'messages'     => Message::thread($me, $other),
            'unread_total' => Message::unreadTotal($me),
        ]);
    }

    /** POST /messages — send to a colleague (recipient_id) or group (group_id).
     *  Optional `attachment` (multipart) — a document/image up to 10MB. */
    public function store(Request $request): void
    {
        $me = (int)Auth::id();
        $body = trim((string)$request->input('body'));
        $groupId = (int)$request->input('group_id');
        $recipient = (int)$request->input('recipient_id');

        // Optional attachment.
        $att = ['attachment_path' => null, 'attachment_name' => null, 'attachment_mime' => null, 'sticker_id' => null];
        if (!empty($request->files['attachment']) && ($request->files['attachment']['error'] ?? 4) === UPLOAD_ERR_OK) {
            [$url, $mime] = Uploader::fromDocument($request->files['attachment'], 'chat', 'msg_' . $me);
            $att = [
                'attachment_path' => $url,
                'attachment_name' => (string)($request->files['attachment']['name'] ?? 'file'),
                'attachment_mime' => $mime,
                'sticker_id'      => null,
            ];
        }

        // Optional sticker (sent by reference).
        $sticker = null;
        $stickerId = (int)$request->input('sticker_id');
        if ($stickerId > 0) {
            $sticker = \App\Models\Sticker::usableBy($stickerId, $me);
            if (!$sticker) {
                Response::error('Sticker not found.', 404);
            }
            $att['sticker_id'] = $stickerId;
        }

        if ($body === '' && !$att['attachment_path'] && !$att['sticker_id']) {
            Response::error('Message cannot be empty.', 422, ['body' => ['Type a message, attach a file, or pick a sticker.']]);
        }
        if (mb_strlen($body) > 4000) { $body = mb_substr($body, 0, 4000); }

        $sender = Auth::user();
        $senderName = $sender['full_name'] ?? 'a colleague';
        $preview = $body !== ''
            ? (mb_strlen($body) > 90 ? mb_substr($body, 0, 90) . '…' : $body)
            : ($att['sticker_id'] ? '🖼️ Sticker' : '📎 ' . $att['attachment_name']);

        if ($groupId > 0) {
            if (!Message::isGroupMember($groupId, $me)) {
                Response::error('You are not a member of this group.', 403);
            }
            $id = Message::create(array_merge(['sender_id' => $me, 'group_id' => $groupId, 'body' => $body, 'is_read' => 0], $att));
            $group = Database::fetch('SELECT name FROM chat_groups WHERE id = ? AND ' . \App\Support\Tenant::col(), [$groupId]);
            foreach (Database::fetchAll('SELECT user_id FROM chat_group_members WHERE group_id = ? AND user_id <> ?', [$groupId, $me]) as $m) {
                Notification::push((int)$m['user_id'], 'message', $senderName . ' in ' . ($group['name'] ?? 'group'), $preview);
            }
            Message::markGroupRead($groupId, $me);
        } else {
            if ($recipient <= 0 || $recipient === $me) {
                Response::error('Invalid recipient.', 422);
            }
            $peer = User::find($recipient);
            if (!$peer || $peer['status'] !== 'active') {
                Response::error('Recipient not found.', 404);
            }
            $id = Message::create(array_merge(['sender_id' => $me, 'recipient_id' => $recipient, 'body' => $body, 'is_read' => 0], $att));
            Notification::push($recipient, 'message', 'New message from ' . $senderName, $preview);
        }

        Response::success([
            'message' => Database::fetch(
                'SELECT m.id, m.sender_id, m.recipient_id, m.group_id, m.body,
                        m.attachment_path, m.attachment_name, m.attachment_mime,
                        m.sticker_id, s.image_path AS sticker_path, m.is_read, m.created_at
                 FROM messages m LEFT JOIN stickers s ON s.id = m.sticker_id
                 WHERE m.id = ? AND ' . \App\Support\Tenant::owns('m.sender_id'), [$id]),
        ], 'Sent.', 201);
    }

    /** PATCH /messages/{id} — the sender edits their own message text. */
    public function update(Request $request): void
    {
        $me = (int)Auth::id();
        $msgId = (int)$request->params['id'];
        $msg = Database::fetch('SELECT id, sender_id, sticker_id, attachment_path FROM messages WHERE id = ? AND ' . \App\Support\Tenant::owns('sender_id'), [$msgId]);
        if (!$msg) { Response::error('Message not found.', 404); }
        if ((int)$msg['sender_id'] !== $me) {
            Response::error('You can only edit your own messages.', 403);
        }
        if ($msg['sticker_id']) {
            Response::error('Stickers cannot be edited.', 422);
        }
        $body = trim((string)$request->input('body'));
        if ($body === '' && !$msg['attachment_path']) {
            Response::error('Message cannot be empty.', 422, ['body' => ['Type a message.']]);
        }
        if (mb_strlen($body) > 4000) { $body = mb_substr($body, 0, 4000); }

        Message::update($msgId, ['body' => $body, 'edited_at' => date('Y-m-d H:i:s')]);
        Response::success([
            'message' => Database::fetch(
                'SELECT id, sender_id, recipient_id, group_id, body, edited_at, created_at FROM messages WHERE id = ? AND ' . \App\Support\Tenant::owns('sender_id'), [$msgId]),
        ], 'Message updated.');
    }

    /** PATCH /messages/{id}/read — mark a colleague's direct messages read. */
    public function markRead(Request $request): void
    {
        $me = (int)Auth::id();
        Message::markRead($me, (int)$request->params['id']);
        Response::success(['unread_total' => Message::unreadTotal($me)]);
    }

    /** PATCH /messages/{id}/pin — toggle a pinned message (participants only). */
    public function pin(Request $request): void
    {
        $me = (int)Auth::id();
        $msgId = (int)$request->params['id'];
        $msg = Database::fetch('SELECT sender_id, recipient_id, group_id FROM messages WHERE id = ? AND ' . \App\Support\Tenant::owns('sender_id'), [$msgId]);
        if (!$msg) { Response::error('Message not found.', 404); }
        $allowed = $msg['group_id']
            ? Message::isGroupMember((int)$msg['group_id'], $me)
            : ((int)$msg['sender_id'] === $me || (int)$msg['recipient_id'] === $me);
        if (!$allowed) { Response::error('Not allowed.', 403); }
        $pinned = Message::togglePin($msgId, $me);
        Response::success(['pinned' => $pinned], $pinned ? 'Pinned.' : 'Unpinned.');
    }

    // ------------------------------------------------------------- groups

    /** POST /messages/groups — create a group with the given members. */
    public function createGroup(Request $request): void
    {
        $me = (int)Auth::id();
        $name = trim((string)$request->input('name'));
        $members = $request->input('members');
        if ($name === '') {
            Response::error('Group name is required.', 422, ['name' => ['Group name is required.']]);
        }
        if (is_string($members)) { $members = json_decode($members, true) ?: []; }
        $ids = array_values(array_unique(array_filter(array_map('intval', (array)$members), fn ($v) => $v > 0 && $v !== $me)));
        if (count($ids) === 0) {
            Response::error('Add at least one member.', 422, ['members' => ['Add at least one member.']]);
        }

        Database::run('INSERT INTO chat_groups (company_id, name, created_by) VALUES (?, ?, ?)', [\App\Support\Tenant::require(), $name, $me]);
        $groupId = (int)Database::connection()->lastInsertId();

        // Creator + selected members join. Guard against non-active/bad ids
        // and colleagues from other companies.
        $valid = Database::fetchAll(
            'SELECT id FROM users WHERE status = "active" AND ' . \App\Support\Tenant::col() . ' AND id IN (' . implode(',', array_fill(0, count($ids), '?')) . ')',
            $ids
        );
        $memberIds = array_merge([$me], array_column($valid, 'id'));
        foreach (array_unique(array_map('intval', $memberIds)) as $uid) {
            Database::run('INSERT IGNORE INTO chat_group_members (group_id, user_id) VALUES (?, ?)', [$groupId, $uid]);
        }
        foreach ($ids as $uid) {
            Notification::push($uid, 'message', 'Added to group “' . $name . '”', 'You were added to a group chat.');
        }
        Response::success(['id' => $groupId], 'Group created.', 201);
    }

    /** GET /messages/groups/{id} — group thread + members (marks read). */
    public function groupThread(Request $request): void
    {
        $me = (int)Auth::id();
        $groupId = (int)$request->params['id'];
        if (!Message::isGroupMember($groupId, $me)) {
            Response::error('Group not found.', 404);
        }
        $group = Database::fetch('SELECT id, name, photo, created_by FROM chat_groups WHERE id = ? AND ' . \App\Support\Tenant::col(), [$groupId]);
        if (!$group) {
            Response::error('Group not found.', 404);
        }
        Message::markGroupRead($groupId, $me);
        Response::success([
            'group' => [
                'id' => (int)$group['id'], 'name' => $group['name'], 'photo' => $group['photo'] ?? null,
                'is_creator' => (int)$group['created_by'] === $me,
            ],
            'members'      => Message::groupMembers($groupId),
            'messages'     => Message::groupThread($groupId),
            'unread_total' => Message::unreadTotal($me),
        ]);
    }

    /** DELETE /messages/groups/{id} — creator deletes the group (+ its messages). */
    public function deleteGroup(Request $request): void
    {
        $me = (int)Auth::id();
        $groupId = (int)$request->params['id'];
        $group = Database::fetch('SELECT created_by FROM chat_groups WHERE id = ? AND ' . \App\Support\Tenant::col(), [$groupId]);
        if (!$group) { Response::error('Group not found.', 404); }
        if ((int)$group['created_by'] !== $me) {
            Response::error('Only the group creator can delete it.', 403);
        }
        Database::run('DELETE FROM messages WHERE group_id = ?', [$groupId]);
        Database::run('DELETE FROM chat_groups WHERE id = ?', [$groupId]); // cascades members/reads
        Response::success([], 'Group deleted.');
    }

    /** PATCH /messages/groups/{id} — rename &/or add/remove members (creator only). */
    public function updateGroup(Request $request): void
    {
        $me = (int)Auth::id();
        $groupId = (int)$request->params['id'];
        $group = Database::fetch('SELECT id, name, created_by FROM chat_groups WHERE id = ? AND ' . \App\Support\Tenant::col(), [$groupId]);
        if (!$group) { Response::error('Group not found.', 404); }
        if ((int)$group['created_by'] !== $me) {
            Response::error('Only the group creator can edit it.', 403);
        }

        $name = $request->input('name');
        if ($name !== null && trim((string)$name) !== '') {
            Database::run('UPDATE chat_groups SET name = ? WHERE id = ?', [trim((string)$name), $groupId]);
        }

        $normalize = function ($v) {
            if (is_string($v)) { $v = json_decode($v, true) ?: []; }
            return array_values(array_unique(array_filter(array_map('intval', (array)$v), fn ($x) => $x > 0)));
        };

        foreach ($normalize($request->input('add_members')) as $uid) {
            if ($uid === $group['created_by']) { continue; }
            $ok = (int)Database::scalar('SELECT COUNT(*) FROM users WHERE id = ? AND status = "active" AND ' . \App\Support\Tenant::col(), [$uid]);
            if (!$ok) { continue; }
            Database::run('INSERT IGNORE INTO chat_group_members (group_id, user_id) VALUES (?, ?)', [$groupId, $uid]);
            Notification::push($uid, 'message', 'Added to group “' . ($name ?: $group['name']) . '”', 'You were added to a group chat.');
        }
        foreach ($normalize($request->input('remove_members')) as $uid) {
            if ($uid === (int)$group['created_by']) { continue; } // creator can't be removed
            Database::run('DELETE FROM chat_group_members WHERE group_id = ? AND user_id = ?', [$groupId, $uid]);
        }

        Response::success([], 'Group updated.');
    }

    /** POST /messages/groups/{id}/photo — upload a group avatar (creator only). */
    public function groupPhoto(Request $request): void
    {
        $me = (int)Auth::id();
        $groupId = (int)$request->params['id'];
        $group = Database::fetch('SELECT created_by FROM chat_groups WHERE id = ? AND ' . \App\Support\Tenant::col(), [$groupId]);
        if (!$group) { Response::error('Group not found.', 404); }
        if ((int)$group['created_by'] !== $me) {
            Response::error('Only the group creator can change the photo.', 403);
        }
        if (empty($request->files['photo']) || ($request->files['photo']['error'] ?? 4) !== UPLOAD_ERR_OK) {
            Response::error('No image uploaded.', 422);
        }
        $url = Uploader::fromUpload($request->files['photo'], 'chat', 'grp_' . $groupId);
        Database::run('UPDATE chat_groups SET photo = ? WHERE id = ?', [$url, $groupId]);
        Response::success(['photo' => $url], 'Group photo updated.');
    }
}
