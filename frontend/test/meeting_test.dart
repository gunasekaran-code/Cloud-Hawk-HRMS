import 'package:cloudhawk_hrms/models/meeting_model.dart';
import 'package:cloudhawk_hrms/screens/Productivity/MyMeetings_screen.dart';
import 'package:cloudhawk_hrms/services/api_client.dart';
import 'package:cloudhawk_hrms/services/meeting_service.dart';
import 'package:cloudhawk_hrms/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers like the backend's `data` field and records writes.
class _FakeApi implements ApiClient {
  final List<(String, String, Map<String, dynamic>?)> writes = [];

  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async =>
      switch (path) {
        // Shaped like Meeting::listFor (an admin sees every meeting).
        '/meetings' => [
            {
              'id': 2,
              'title': 'Sprint planning',
              'agenda': '',
              'meeting_date': '2026-11-04 10:30:00',
              'duration_minutes': '45',
              'location': null,
              'meeting_link': 'https://meet.jit.si/CloudHawk-abc',
              'created_by': 5,
              'status': 'scheduled',
              'organizer': 'GURU MANOJ R',
              'response': 'pending',
              'attended': null,
              'is_organizer': 0,
              'invitee_count': '4',
              'accepted_count': 2,
              'declined_count': 0,
              'attended_count': 0,
            },
            {
              'id': 1,
              'title': 'Payroll review',
              'meeting_date': '2026-11-01 15:00:00',
              'duration_minutes': 30,
              'meeting_link': 'https://meet.jit.si/CloudHawk-xyz',
              'status': 'completed',
              'organizer': 'Guna Sekaran V',
              'response': null,
              'attended': null,
              'is_organizer': '1',
              'invitee_count': 2,
              'attended_count': 2,
            },
            {
              // Someone else's meeting the admin isn't part of.
              'id': 3,
              'title': 'HR only',
              'meeting_date': '2026-11-05 09:00:00',
              'status': 'scheduled',
              'response': null,
              'is_organizer': 0,
            },
          ],
        // The chat directory: colleagues plus groups.
        '/messages/conversations' => {
            'conversations': [
              {'type': 'direct', 'id': 7, 'full_name': 'Shunmuga Eswari M', 'employee_code': 'CLHK001', 'profile_photo': null},
              {'type': 'group', 'id': 9, 'name': 'CloudHawk'},
              {'type': 'direct', 'id': 3, 'full_name': 'Anantha Kumar G', 'employee_code': 'CLHK002', 'profile_photo': '/storage/a.jpg'},
            ],
          },
        _ => throw const ApiException('Not found', statusCode: 404),
      };

  @override
  Future<dynamic> post(String path, [Map<String, dynamic>? body]) async {
    writes.add(('POST', path, body));
    return path == '/meetings'
        ? {
            'id': 12,
            ...body!,
            'status': 'scheduled',
            'meeting_link': 'https://meet.jit.si/CloudHawk-new',
          }
        : null;
  }

  @override
  Future<dynamic> patch(String path, [Map<String, dynamic>? body]) async {
    writes.add(('PATCH', path, body));
    return null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('keeps only meetings the user organised or was invited to', () async {
    final meetings = await ApiMeetingService(api: _FakeApi()).loadMeetings();

    expect(meetings.map((m) => m.title), ['Sprint planning', 'Payroll review']);
    final [sprint, payroll] = meetings;

    expect(sprint.start, DateTime(2026, 11, 4, 10, 30));
    expect(sprint.duration, const Duration(minutes: 45));
    expect(sprint.end, DateTime(2026, 11, 4, 11, 15));
    expect(sprint.agenda, isNull);
    expect(sprint.myResponse, MeetingResponse.pending);
    expect(sprint.awaitingReply, isTrue);
    expect(sprint.inviteeCount, 4);

    expect(payroll.isOrganizer, isTrue);
    expect(payroll.isInvited, isFalse);
    expect(payroll.status, MeetingStatus.completed);
  });

  test('Join opens 15 minutes early and closes at the end', () {
    final m = Meeting(
      id: '1',
      title: 'x',
      start: DateTime(2026, 11, 4, 10),
      duration: const Duration(minutes: 30),
      link: 'https://meet.example/x',
    );
    expect(m.canJoin(DateTime(2026, 11, 4, 9, 44)), isFalse);
    expect(m.canJoin(DateTime(2026, 11, 4, 9, 45)), isTrue);
    expect(m.canJoin(DateTime(2026, 11, 4, 10, 29)), isTrue);
    expect(m.canJoin(DateTime(2026, 11, 4, 10, 30)), isFalse);
  });

  test('colleagues come from the chat directory, people only', () async {
    final colleagues = await ApiMeetingService(api: _FakeApi()).loadColleagues();

    expect(colleagues.map((c) => (c.id, c.code)), [(3, 'CLHK002'), (7, 'CLHK001')]);
    expect(colleagues.first.avatarUrl, endsWith('/storage/a.jpg'));
    expect(colleagues.last.initials, 'SM');
  });

  test('schedules, answers, cancels and attends through the meeting routes',
      () async {
    final api = _FakeApi();
    final service = ApiMeetingService(api: api);

    final saved = await service.schedule(NewMeeting(
      title: ' Design review ',
      agenda: '  ',
      start: DateTime(2026, 11, 6, 14, 5),
      duration: const Duration(minutes: 60),
      link: '',
      attendeeIds: [3, 7],
    ));
    await service.respond(saved, MeetingResponse.accepted);
    await service.cancel(saved);
    await service.attend(saved);

    expect(api.writes.first.$3, {
      'title': 'Design review',
      'meeting_date': '2026-11-06 14:05:00',
      'duration_minutes': 60,
      'attendees': [3, 7],
    });
    expect(saved.id, '12');
    expect(saved.isOrganizer, isTrue);
    expect(saved.link, 'https://meet.jit.si/CloudHawk-new');

    expect(api.writes.skip(1).map((w) => '${w.$1} ${w.$2}'), [
      'PATCH /meetings/12/respond',
      'PATCH /meetings/12/cancel',
      'POST /meetings/12/attend',
    ]);
    expect(api.writes[1].$3, {'response': 'accepted'});
  });

  testWidgets('shows meetings and answers an invitation', (tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: MyMeetingsScreen(service: DemoMeetingService()),
    ));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Sprint planning'), findsOneWidget);
    expect(find.text('Anantha Kumar G'), findsOneWidget); // attendee picker
    expect(find.text('Organised by GURU MANOJ R'), findsOneWidget);

    await tester.tap(find.text('Accept'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Accept'), findsNothing);
    expect(find.text('Decline'), findsOneWidget);

    await tester.tap(find.text('Past'));
    await tester.pump();
    expect(find.text('Payroll review'), findsOneWidget);
    expect(find.text('Organised by you'), findsOneWidget);

    // Stop the refresh timer and let the toast finish.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}
