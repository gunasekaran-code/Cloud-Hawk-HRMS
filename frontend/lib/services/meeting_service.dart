import '../models/meeting_model.dart';
import 'api_client.dart';

/// Where the My Meetings page gets meetings and colleagues, schedules
/// meetings and answers invitations.
///
/// The app uses [instance]; swap in [DemoMeetingService] to work on the UI
/// without the backend.
abstract class MeetingService {
  static MeetingService instance = ApiMeetingService();

  /// Meetings the employee organised or was invited to, newest first.
  Future<List<Meeting>> loadMeetings();

  /// Colleagues who can be invited.
  Future<List<Colleague>> loadColleagues();

  /// Schedules the meeting and sends the invitations.
  Future<Meeting> schedule(NewMeeting meeting);

  Future<void> respond(Meeting meeting, MeetingResponse response);

  /// Organiser only; invitees are told.
  Future<void> cancel(Meeting meeting);

  /// Marks the employee present; the page then opens [Meeting.link].
  Future<void> attend(Meeting meeting);
}

/// Backed by `/meetings`. Colleagues come from the chat directory
/// (`/messages/conversations`), the one colleague list every employee can
/// read.
class ApiMeetingService implements MeetingService {
  ApiMeetingService({ApiClient? api}) : _api = api ?? ApiClient.instance;

  final ApiClient _api;

  @override
  Future<List<Meeting>> loadMeetings() async {
    final data = await _api.get('/meetings');
    return [
      if (data is List)
        for (final m in data)
          if (m is Map)
            if (_meeting(Map<String, dynamic>.from(m)) case final meeting?)
              // Admins get every meeting in the company; this page is the
              // employee's own.
              if (meeting.isOrganizer || meeting.isInvited) meeting,
    ];
  }

  @override
  Future<List<Colleague>> loadColleagues() async {
    final data = await _api.get('/messages/conversations');
    final rows = data is Map ? data['conversations'] : null;
    final colleagues = [
      if (rows is List)
        for (final c in rows)
          if (c is Map && c['type'] == 'direct')
            Colleague(
              id: _int(c['id']),
              name: '${c['full_name'] ?? ''}',
              code: _text(c['employee_code']),
              avatarUrl: _text(c['profile_photo']) == null
                  ? null
                  : ApiClient.fileUrl('${c['profile_photo']}'),
            ),
    ];
    return colleagues
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  @override
  Future<Meeting> schedule(NewMeeting meeting) async {
    final saved = await _api.post('/meetings', {
      'title': meeting.title.trim(),
      if (meeting.agenda?.trim().isNotEmpty ?? false) 'agenda': meeting.agenda!.trim(),
      'meeting_date': _dateTime(meeting.start),
      'duration_minutes': meeting.duration.inMinutes,
      if (meeting.link?.trim().isNotEmpty ?? false) 'meeting_link': meeting.link!.trim(),
      'attendees': meeting.attendeeIds,
    });
    final row = saved is Map ? Map<String, dynamic>.from(saved) : <String, dynamic>{};
    return _meeting({...row, 'is_organizer': 1}) ??
        Meeting(
          id: '',
          title: meeting.title.trim(),
          start: meeting.start,
          duration: meeting.duration,
          isOrganizer: true,
        );
  }

  @override
  Future<void> respond(Meeting meeting, MeetingResponse response) async {
    await _api.patch('/meetings/${meeting.id}/respond', {'response': response.name});
  }

  @override
  Future<void> cancel(Meeting meeting) async {
    await _api.patch('/meetings/${meeting.id}/cancel');
  }

  @override
  Future<void> attend(Meeting meeting) async {
    await _api.post('/meetings/${meeting.id}/attend');
  }

  static Meeting? _meeting(Map<String, dynamic> m) {
    final start = _parse(m['meeting_date']);
    if (start == null) return null;
    return Meeting(
      id: '${m['id']}',
      title: '${m['title'] ?? ''}',
      agenda: _text(m['agenda']),
      start: start,
      duration: Duration(minutes: _int(m['duration_minutes'] ?? 30)),
      location: _text(m['location']),
      link: _text(m['meeting_link']),
      organizer: _text(m['organizer']),
      isOrganizer: _bool(m['is_organizer']),
      status: MeetingStatus.fromApi(m['status']),
      myResponse: MeetingResponse.fromApi(m['response']),
      attended: _bool(m['attended']),
      inviteeCount: _int(m['invitee_count']),
      acceptedCount: _int(m['accepted_count']),
      declinedCount: _int(m['declined_count']),
      attendedCount: _int(m['attended_count']),
    );
  }

  /// "2026-11-04 10:30:00" in the server's time (Asia/Kolkata).
  static String _dateTime(DateTime d) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}:00';
  }

  static DateTime? _parse(Object? value) =>
      value == null ? null : DateTime.tryParse('$value'.replaceFirst(' ', 'T'));

  static bool _bool(Object? v) => v == true || v == 1 || v == '1';

  static String? _text(Object? value) {
    final s = value?.toString().trim();
    return s == null || s.isEmpty ? null : s;
  }

  static int _int(Object? value) =>
      (value is num ? value : num.tryParse('${value ?? ''}') ?? 0).round();
}

/// A few colleagues and meetings kept in memory.
class DemoMeetingService implements MeetingService {
  DemoMeetingService({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  static const Duration _latency = Duration(milliseconds: 300);

  static const _colleagues = [
    Colleague(id: 3, name: 'Anantha Kumar G', code: 'CLHK002'),
    Colleague(id: 5, name: 'GURU MANOJ R', code: 'CLHK-ADM001'),
    Colleague(id: 7, name: 'Shunmuga Eswari M', code: 'CLHK001'),
  ];

  late final List<Meeting> _meetings = () {
    final now = _clock();
    return [
      Meeting(
        id: '2',
        title: 'Sprint planning',
        agenda: 'Pick the next two screens to connect.',
        start: now.add(const Duration(days: 1)),
        duration: const Duration(minutes: 45),
        link: 'https://meet.jit.si/CloudHawk-abc-defg-hij',
        organizer: 'GURU MANOJ R',
        myResponse: MeetingResponse.pending,
        inviteeCount: 4,
        acceptedCount: 2,
      ),
      Meeting(
        id: '1',
        title: 'Payroll review',
        start: now.subtract(const Duration(days: 2)),
        duration: const Duration(minutes: 30),
        link: 'https://meet.jit.si/CloudHawk-xyz-abcd-efg',
        organizer: 'You',
        isOrganizer: true,
        status: MeetingStatus.completed,
        inviteeCount: 2,
        acceptedCount: 2,
        attendedCount: 2,
      ),
    ];
  }();

  @override
  Future<List<Meeting>> loadMeetings() async {
    await Future<void>.delayed(_latency);
    return [..._meetings];
  }

  @override
  Future<List<Colleague>> loadColleagues() async {
    await Future<void>.delayed(_latency);
    return _colleagues;
  }

  @override
  Future<Meeting> schedule(NewMeeting meeting) async {
    await Future<void>.delayed(_latency);
    final saved = Meeting(
      id: '${10 + _meetings.length}',
      title: meeting.title.trim(),
      agenda: meeting.agenda,
      start: meeting.start,
      duration: meeting.duration,
      link: meeting.link ?? 'https://meet.jit.si/CloudHawk-new-room-abc',
      organizer: 'You',
      isOrganizer: true,
      inviteeCount: meeting.attendeeIds.length,
    );
    _meetings.insert(0, saved);
    return saved;
  }

  @override
  Future<void> respond(Meeting meeting, MeetingResponse response) =>
      _replace(meeting, (m) => _copy(m, myResponse: response));

  @override
  Future<void> cancel(Meeting meeting) =>
      _replace(meeting, (m) => _copy(m, status: MeetingStatus.cancelled));

  @override
  Future<void> attend(Meeting meeting) =>
      _replace(meeting, (m) => _copy(m, attended: true));

  Future<void> _replace(Meeting meeting, Meeting Function(Meeting) change) async {
    await Future<void>.delayed(_latency);
    final i = _meetings.indexWhere((m) => m.id == meeting.id);
    if (i >= 0) _meetings[i] = change(_meetings[i]);
  }

  static Meeting _copy(
    Meeting m, {
    MeetingStatus? status,
    MeetingResponse? myResponse,
    bool? attended,
  }) =>
      Meeting(
        id: m.id,
        title: m.title,
        agenda: m.agenda,
        start: m.start,
        duration: m.duration,
        location: m.location,
        link: m.link,
        organizer: m.organizer,
        isOrganizer: m.isOrganizer,
        status: status ?? m.status,
        myResponse: myResponse ?? m.myResponse,
        attended: attended ?? m.attended,
        inviteeCount: m.inviteeCount,
        acceptedCount: m.acceptedCount,
        declinedCount: m.declinedCount,
        attendedCount: m.attendedCount,
      );
}
