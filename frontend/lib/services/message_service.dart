import 'dart:typed_data';
import '../models/message_model.dart';
import 'api_client.dart';
import 'auth_service.dart';

/// Where the Messages page gets chats and sends messages.
///
/// The backend has no push channel, so the page polls: the open chat every
/// few seconds and the chat list less often.
///
/// The app uses [instance]; swap in [DemoMessageService] to work on the UI
/// without the backend.
abstract class MessageService {
  static MessageService instance = ApiMessageService();

  /// The signed-in user's id, to tell their own messages apart.
  int get myUserId;

  /// Colleagues and groups, most recent conversation first.
  Future<ChatInbox> loadInbox();

  /// Opens [contact]'s thread, which also marks it read.
  Future<ChatThread> loadThread(ChatContact contact);

  /// Sends [text] and/or an image to [contact] and returns the message.
  Future<ChatMessage> send(
    ChatContact contact, {
    String text = '',
    Uint8List? attachment,
    String? attachmentName,
  });

  /// Creates a group with the signed-in user and [memberIds]; returns its
  /// chat-list id.
  Future<String> createGroup(String name, List<int> memberIds);
}

/// Backed by `/messages/*`.
class ApiMessageService implements MessageService {
  ApiMessageService({ApiClient? api, int? Function()? userId})
      : _api = api ?? ApiClient.instance,
        _userId = userId ?? (() => AuthService.instance.user.value?.id);

  final ApiClient _api;
  final int? Function() _userId;

  @override
  int get myUserId => _userId() ?? 0;

  @override
  Future<ChatInbox> loadInbox() async {
    final data = _map(await _api.get('/messages/conversations'));
    return ChatInbox(
      contacts: [
        for (final c in _list(data['conversations'])) _contact(c),
      ],
      unreadTotal: _int(data['unread_total']),
    );
  }

  @override
  Future<ChatThread> loadThread(ChatContact contact) async {
    if (contact.isGroup) {
      final data = _map(await _api.get('/messages/groups/${contact.serverId}'));
      return ChatThread(
        messages: [for (final m in _list(data['messages'])) _message(m)],
        members: [
          for (final m in _list(data['members']))
            ChatGroupMember(
              id: _int(m['id']),
              name: '${m['full_name'] ?? ''}',
              avatarUrl: _file(m['profile_photo']),
              isOnline: _bool(m['online']),
            ),
        ],
        unreadTotal: _int(data['unread_total']),
      );
    }

    final data = _map(await _api.get('/messages/${contact.serverId}'));
    final p = _map(data['peer']);
    return ChatThread(
      messages: [for (final m in _list(data['messages'])) _message(m)],
      peer: ChatPeer(
        id: _int(p['id'] ?? contact.serverId),
        name: _text(p['full_name']) ?? contact.name,
        employeeCode: _text(p['employee_code']),
        designation: _text(p['designation']),
        department: _text(p['department']),
        role: _text(p['role_name']),
        phone: _text(p['phone']),
        email: _text(p['email']),
        avatarUrl: _file(p['profile_photo']),
        isOnline: _bool(p['online']),
        lastSeen: _dateTime(p['last_seen_at']),
      ),
      unreadTotal: _int(data['unread_total']),
    );
  }

  @override
  Future<ChatMessage> send(
    ChatContact contact, {
    String text = '',
    Uint8List? attachment,
    String? attachmentName,
  }) async {
    final fields = {
      contact.isGroup ? 'group_id' : 'recipient_id': '${contact.serverId}',
      'body': text.trim(),
    };
    final data = _map(attachment == null
        ? await _api.post('/messages', fields)
        : await _api.postMultipart('/messages', fields: fields, files: {
            'attachment': ApiUpload(attachment, attachmentName ?? 'image.jpg'),
          }));
    return _message(_map(data['message']));
  }

  @override
  Future<String> createGroup(String name, List<int> memberIds) async {
    final data = _map(await _api.post('/messages/groups', {
      'name': name.trim(),
      'members': memberIds,
    }));
    return ChatContact.groupKey(_int(data['id']));
  }

  static ChatContact _contact(Map<String, dynamic> c) {
    final isGroup = c['type'] == 'group';
    final id = _int(c['id']);
    final lastAt = _dateTime(c['last_at']);
    return ChatContact(
      id: isGroup ? ChatContact.groupKey(id) : ChatContact.userKey(id),
      serverId: id,
      name: '${(isGroup ? c['name'] : c['full_name']) ?? ''}',
      isGroup: isGroup,
      role: _text(c['role_name']),
      isOnline: _bool(c['online']),
      lastSeen: _dateTime(c['last_seen_at']),
      avatarUrl: _file(isGroup ? c['photo'] : c['profile_photo']),
      memberCount: _int(c['member_count']),
      isCreator: _bool(c['is_creator']),
      last: lastAt == null
          ? null
          : ChatPreview(
              text: _previewText(c['last_body'], c['last_attachment'],
                  c['last_sticker_id']),
              at: lastAt,
              senderId: _int(c['last_sender_id']),
              senderName: _text(c['last_sender_name']),
            ),
      unread: _int(c['unread']),
    );
  }

  /// The text, else what was sent instead, as the backend words it.
  static String _previewText(Object? body, Object? attachment, Object? sticker) {
    final text = _text(body);
    if (text != null) return text;
    if (sticker != null && _int(sticker) > 0) return '🖼️ Sticker';
    return '📎 ${_text(attachment) ?? 'File'}';
  }

  static ChatMessage _message(Map<String, dynamic> m) {
    final path = _text(m['attachment_path']);
    return ChatMessage(
      id: _int(m['id']),
      senderId: _int(m['sender_id']),
      senderName: _text(m['sender_name']),
      text: '${m['body'] ?? ''}',
      sentAt: _dateTime(m['created_at']) ?? DateTime.now(),
      attachment: path == null
          ? null
          : ChatAttachment(
              url: ApiClient.fileUrl(path),
              name: _text(m['attachment_name']) ?? 'File',
              mime: _text(m['attachment_mime']),
            ),
      stickerUrl: _file(m['sticker_path']),
      isRead: _bool(m['is_read']),
      isPinned: _bool(m['is_pinned']),
      isEdited: m['edited_at'] != null,
    );
  }

  static String? _file(Object? path) {
    final p = _text(path);
    return p == null ? null : ApiClient.fileUrl(p);
  }

  static bool _bool(Object? v) => v == true || v == 1 || v == '1';

  static String? _text(Object? value) {
    final s = value?.toString().trim();
    return s == null || s.isEmpty ? null : s;
  }

  /// "2026-11-03 09:58:00" in the server's time (Asia/Kolkata), read as
  /// local time.
  static DateTime? _dateTime(Object? value) =>
      value == null ? null : DateTime.tryParse('$value'.replaceFirst(' ', 'T'));

  static Map<String, dynamic> _map(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : const {};

  static List<Map<String, dynamic>> _list(Object? value) => value is List
      ? [for (final v in value) if (v is Map) Map<String, dynamic>.from(v)]
      : const [];

  static int _int(Object? value) =>
      (value is num ? value : num.tryParse('${value ?? ''}') ?? 0).round();
}

/// A few colleagues, one group and some messages, kept in memory.
class DemoMessageService implements MessageService {
  DemoMessageService({DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  static const Duration _latency = Duration(milliseconds: 250);

  @override
  int get myUserId => 100;

  static const _people = [
    ChatPeer(id: 1, name: 'Yuvanthika M', employeeCode: 'CLHK001', designation: 'HR Executive', department: 'Human Resources', role: 'Employee', phone: '9876500001', email: 'yuvanthika@example.com'),
    ChatPeer(id: 3, name: 'Anantha Kumar G', employeeCode: 'CLHK002', designation: 'Software Engineer', department: 'Information Technology (IT)', role: 'Employee', phone: '9876500002', email: 'anantha@example.com'),
    ChatPeer(id: 5, name: 'GURU MANOJ R', employeeCode: 'CLHK003', designation: 'Director', department: 'Management', role: 'Company Admin', phone: '9876500003', email: 'guru@example.com', isOnline: true),
  ];

  late final Map<String, List<ChatMessage>> _messages = () {
    final today = _clock();
    DateTime at(int daysAgo, int h, int m) =>
        DateTime(today.year, today.month, today.day - daysAgo, h, m);
    return {
      'u1': [
        ChatMessage(id: 1, senderId: 1, text: 'Hi, is the attendance fix live?', sentAt: at(1, 10, 2), isRead: true),
        ChatMessage(id: 2, senderId: myUserId, text: 'Yes, pushed it this morning', sentAt: at(1, 10, 5), isRead: true),
      ],
      'u3': [
        ChatMessage(id: 3, senderId: myUserId, text: 'Hi bro', sentAt: at(0, 9, 10), isRead: true),
        ChatMessage(id: 4, senderId: 3, text: 'Vanakkam bro', sentAt: at(0, 9, 12)),
      ],
      'g2': [
        ChatMessage(id: 5, senderId: 5, senderName: 'GURU MANOJ R', text: 'hello team', sentAt: at(2, 10, 34)),
      ],
    };
  }();
  final List<(String, String, List<int>)> _groups = [
    ('g2', 'CloudHawk', [1, 3, 5]),
  ];

  @override
  Future<ChatInbox> loadInbox() async {
    await Future<void>.delayed(_latency);
    ChatPreview? preview(String key) {
      final last = _messages[key]?.lastOrNull;
      return last == null
          ? null
          : ChatPreview(
              text: last.text,
              at: last.sentAt,
              senderId: last.senderId,
              senderName: last.senderName,
            );
    }

    final contacts = [
      for (final p in _people)
        ChatContact(
          id: ChatContact.userKey(p.id),
          serverId: p.id,
          name: p.name,
          role: p.role,
          isOnline: p.isOnline,
          last: preview(ChatContact.userKey(p.id)),
        ),
      for (final (key, name, members) in _groups)
        ChatContact(
          id: key,
          serverId: int.parse(key.substring(1)),
          name: name,
          isGroup: true,
          memberCount: members.length + 1,
          isCreator: true,
          last: preview(key),
        ),
    ]..sort((a, b) {
        final at = a.last?.at, bt = b.last?.at;
        if (at == null || bt == null) return at == null ? (bt == null ? 0 : 1) : -1;
        return bt.compareTo(at);
      });
    return ChatInbox(contacts: contacts);
  }

  @override
  Future<ChatThread> loadThread(ChatContact contact) async {
    await Future<void>.delayed(_latency);
    final messages = [...?_messages[contact.id]];
    if (!contact.isGroup) {
      return ChatThread(
        messages: messages,
        peer: _people.firstWhere((p) => p.id == contact.serverId),
      );
    }
    final members = _groups.firstWhere((g) => g.$1 == contact.id).$3;
    return ChatThread(
      messages: messages,
      members: [
        const ChatGroupMember(id: 100, name: 'You', isOnline: true),
        for (final p in _people)
          if (members.contains(p.id))
            ChatGroupMember(id: p.id, name: p.name, isOnline: p.isOnline),
      ],
    );
  }

  @override
  Future<ChatMessage> send(
    ChatContact contact, {
    String text = '',
    Uint8List? attachment,
    String? attachmentName,
  }) async {
    await Future<void>.delayed(_latency);
    final list = _messages.putIfAbsent(contact.id, () => []);
    final message = ChatMessage(
      id: 1000 + list.length,
      senderId: myUserId,
      text: text.trim(),
      sentAt: _clock(),
    );
    list.add(message);
    return message;
  }

  @override
  Future<String> createGroup(String name, List<int> memberIds) async {
    await Future<void>.delayed(_latency);
    final key = ChatContact.groupKey(10 + _groups.length);
    _groups.add((key, name.trim(), memberIds));
    return key;
  }
}
