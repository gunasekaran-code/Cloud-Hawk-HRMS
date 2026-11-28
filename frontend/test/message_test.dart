import 'dart:typed_data';

import 'package:cloudhawk_hrms/config/api_config.dart';
import 'package:cloudhawk_hrms/l10n/generated/app_localizations.dart';
import 'package:cloudhawk_hrms/models/message_model.dart';
import 'package:cloudhawk_hrms/screens/Productivity/Messages_screen.dart';
import 'package:cloudhawk_hrms/services/api_client.dart';
import 'package:cloudhawk_hrms/services/message_service.dart';
import 'package:cloudhawk_hrms/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers `/messages*` like the backend's `data` field and records writes.
class _FakeApi implements ApiClient {
  final List<(String, Map<String, dynamic>?)> posts = [];
  Map<String, String>? multipartFields;
  Map<String, ApiUpload>? multipartFiles;

  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async =>
      switch (path) {
        // Shaped like Message::conversations.
        '/messages/conversations' => {
            'conversations': [
              {
                'type': 'direct',
                'id': 3,
                'full_name': 'Anantha Kumar G',
                'profile_photo': '/storage/uploads/profiles/a.jpg',
                'role_name': 'Employee',
                'online': false,
                'last_seen_at': '2026-11-03 10:00:00',
                'last_body': null,
                'last_attachment': 'plan.pdf',
                'last_sticker_id': null,
                'last_at': '2026-11-03 09:12:00',
                'last_sender_id': 3,
                'unread': '2',
              },
              {
                'type': 'group',
                'id': 7,
                'name': 'CloudHawk',
                'photo': null,
                'is_creator': true,
                'member_count': 4,
                'last_body': 'hello team',
                'last_at': '2026-11-02 10:34:00',
                'last_sender_id': 5,
                'last_sender_name': 'GURU MANOJ R',
                'unread': 0,
              },
              {
                'type': 'direct',
                'id': 9,
                'full_name': 'New Joiner',
                'online': true,
                'last_at': null,
                'unread': 0,
              },
            ],
            'unread_total': 2,
          },
        // Shaped like MessageController::thread.
        '/messages/3' => {
            'peer': {
              'id': 3,
              'full_name': 'Anantha Kumar G',
              'employee_code': 'CLHK002',
              'profile_photo': '/storage/uploads/profiles/a.jpg',
              'phone': '9894717941',
              'email': 'anantha@example.com',
              'last_seen_at': '2026-11-03 10:00:00',
              'role_name': 'Employee',
              'designation': 'Software Engineer',
              'department': 'Information Technology (IT)',
              'online': false,
            },
            'messages': [
              {
                'id': 11,
                'sender_id': 3,
                'recipient_id': 42,
                'body': '',
                'attachment_path': '/storage/uploads/chat/plan.pdf',
                'attachment_name': 'plan.pdf',
                'attachment_mime': 'application/pdf',
                'sticker_id': null,
                'is_read': 1,
                'is_pinned': 0,
                'edited_at': null,
                'created_at': '2026-11-03 09:12:00',
              },
            ],
            'unread_total': 0,
          },
        // Shaped like MessageController::groupThread.
        '/messages/groups/7' => {
            'group': {'id': 7, 'name': 'CloudHawk', 'photo': null, 'is_creator': true},
            'members': [
              {'id': 42, 'full_name': 'Guna Sekaran V', 'profile_photo': null, 'online': '1'},
              {'id': 5, 'full_name': 'GURU MANOJ R', 'profile_photo': null, 'online': 0},
            ],
            'messages': [
              {
                'id': 20,
                'sender_id': 5,
                'group_id': 7,
                'body': 'hello team',
                'edited_at': '2026-11-02 10:40:00',
                'created_at': '2026-11-02 10:34:00',
                'sender_name': 'GURU MANOJ R',
              },
            ],
            'unread_total': 0,
          },
        _ => throw const ApiException('Not found', statusCode: 404),
      };

  @override
  Future<dynamic> post(String path, [Map<String, dynamic>? body]) async {
    posts.add((path, body));
    return path == '/messages/groups'
        ? {'id': 12}
        : {
            'message': {
              'id': 30,
              'sender_id': 42,
              'body': body!['body'],
              'created_at': '2026-11-03 11:00:00',
              'is_read': 0,
            },
          };
  }

  @override
  Future<dynamic> postMultipart(
    String path, {
    Map<String, String> fields = const {},
    Map<String, ApiUpload> files = const {},
  }) async {
    multipartFields = fields;
    multipartFiles = files;
    return {
      'message': {
        'id': 31,
        'sender_id': 42,
        'body': fields['body'],
        'attachment_path': '/storage/uploads/chat/p.jpg',
        'attachment_name': 'p.jpg',
        'attachment_mime': 'image/jpeg',
        'created_at': '2026-11-03 11:01:00',
      },
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final base = ApiConfig.normalizedBaseUrl;

  test('maps the chat list: people, groups and previews', () async {
    final inbox = await ApiMessageService(api: _FakeApi(), userId: () => 42).loadInbox();

    expect(inbox.unreadTotal, 2);
    final [anantha, group, newJoiner] = inbox.contacts;

    expect(anantha.id, 'u3');
    expect(anantha.serverId, 3);
    expect(anantha.avatarUrl, '$base/storage/uploads/profiles/a.jpg');
    expect(anantha.unread, 2);
    expect(anantha.last!.text, '📎 plan.pdf'); // no text: the file instead
    expect(anantha.lastSeen, DateTime(2026, 11, 3, 10));

    expect(group.id, 'g7');
    expect(group.isGroup, isTrue);
    expect(group.memberCount, 4);
    expect(group.isCreator, isTrue);
    expect(group.last!.senderName, 'GURU MANOJ R');

    expect(newJoiner.last, isNull);
    expect(newJoiner.isOnline, isTrue);
  });

  test('a direct thread carries the colleague\'s contact card', () async {
    final service = ApiMessageService(api: _FakeApi(), userId: () => 42);
    final thread = await service.loadThread(
        const ChatContact(id: 'u3', serverId: 3, name: 'Anantha Kumar G'));

    final peer = thread.peer!;
    expect(peer.employeeCode, 'CLHK002');
    expect(peer.designation, 'Software Engineer');
    expect(peer.department, 'Information Technology (IT)');
    expect(peer.phone, '9894717941');
    expect(peer.email, 'anantha@example.com');
    expect(peer.avatarUrl, '$base/storage/uploads/profiles/a.jpg');
    expect(peer.firstName, 'Anantha');

    final message = thread.messages.single;
    expect(message.text, '');
    expect(message.attachment!.url, '$base/storage/uploads/chat/plan.pdf');
    expect(message.attachment!.isImage, isFalse);
    expect(message.isRead, isTrue);
  });

  test('a group thread carries its members', () async {
    final service = ApiMessageService(api: _FakeApi(), userId: () => 42);
    final thread = await service.loadThread(
        const ChatContact(id: 'g7', serverId: 7, name: 'CloudHawk', isGroup: true));

    expect(thread.peer, isNull);
    expect(thread.members.map((m) => (m.id, m.isOnline)), [(42, true), (5, false)]);
    expect(thread.messages.single.senderName, 'GURU MANOJ R');
    expect(thread.messages.single.isEdited, isTrue);
  });

  test('sends text as JSON, photos as multipart, and creates groups', () async {
    final api = _FakeApi();
    final service = ApiMessageService(api: api, userId: () => 42);
    const anantha = ChatContact(id: 'u3', serverId: 3, name: 'Anantha');
    const group = ChatContact(id: 'g7', serverId: 7, name: 'CloudHawk', isGroup: true);

    final text = await service.send(anantha, text: ' Hi ');
    final photo = await service.send(group,
        text: 'Look', attachment: Uint8List.fromList([1, 2]), attachmentName: 'p.jpg');
    final groupId = await service.createGroup(' Design ', [3, 5]);

    expect(api.posts.first.$1, '/messages');
    expect(api.posts.first.$2, {'recipient_id': '3', 'body': 'Hi'});
    expect(text.id, 30);
    expect(text.senderId, 42);

    expect(api.multipartFields, {'group_id': '7', 'body': 'Look'});
    expect(api.multipartFiles!['attachment']!.filename, 'p.jpg');
    expect(photo.attachment!.isImage, isTrue);

    expect(api.posts.last.$1, '/messages/groups');
    expect(api.posts.last.$2, {'name': 'Design', 'members': [3, 5]});
    expect(groupId, 'g12');
  });

  test('presence reads like the design', () {
    final now = DateTime(2026, 11, 3, 12);
    expect(presenceLabel(online: true, now: now), 'Online');
    expect(presenceLabel(online: false, now: now), 'Offline');
    expect(presenceLabel(online: false, lastSeen: DateTime(2026, 11, 3, 10), now: now),
        'Last seen 2h ago');
    expect(presenceLabel(online: false, lastSeen: DateTime(2026, 11, 3, 11, 55), now: now),
        'Last seen 5m ago');
    expect(presenceLabel(online: false, lastSeen: DateTime(2026, 10, 1), now: now),
        'Last seen 1 Oct');
  });

  testWidgets('opens a chat, shows the contact info and sends', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      // The desktop sidebar needs the app's strings.
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MessagesScreen(service: DemoMessageService()),
    ));
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.text('Anantha Kumar G'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Vanakkam bro'), findsOneWidget);

    await tester.tap(find.byTooltip('Contact info'));
    await tester.pump(const Duration(seconds: 1));
    for (final value in [
      'CLHK002',
      'Software Engineer',
      'Information Technology (IT)',
      '9876500002',
      'anantha@example.com',
      'Only Anantha can edit this profile.',
    ]) {
      expect(find.text(value), findsOneWidget, reason: value);
    }

    await tester.enterText(find.byType(TextField).last, 'See you at 3');
    await tester.tap(find.byTooltip('Send'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('See you at 3'), findsOneWidget);

    // Stop the polling timers before the test ends.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  });
}
