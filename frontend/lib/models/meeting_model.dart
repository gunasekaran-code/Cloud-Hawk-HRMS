/// Where a meeting stands right now; the server works it out from the clock.
enum MeetingStatus {
  scheduled('Upcoming'),
  ongoing('Live'),
  completed('Completed'),
  cancelled('Cancelled');

  const MeetingStatus(this.label);
  final String label;

  static MeetingStatus fromApi(Object? value) => values.firstWhere(
        (s) => s.name == value,
        orElse: () => MeetingStatus.scheduled,
      );

  bool get isOpen => this == scheduled || this == ongoing;
}

/// The signed-in user's answer to an invitation.
enum MeetingResponse {
  pending('Not answered'),
  accepted('Accepted'),
  declined('Declined');

  const MeetingResponse(this.label);
  final String label;

  /// Null when the user organised it without inviting themselves.
  static MeetingResponse? fromApi(Object? value) => switch (value) {
        'accepted' => MeetingResponse.accepted,
        'declined' => MeetingResponse.declined,
        null => null,
        _ => MeetingResponse.pending,
      };
}

/// A meeting the employee organised or was invited to (`meetings` row with
/// the caller's own response and the attendee counts).
class Meeting {
  /// "Join" opens this long before the start, as on the server.
  static const Duration joinEarly = Duration(minutes: 15);

  final String id;
  final String title;
  final String? agenda;
  final DateTime start;
  final Duration duration;
  final String? location;

  /// Video-call link; the server makes one when none is given.
  final String? link;
  final String? organizer;
  final bool isOrganizer;
  final MeetingStatus status;

  /// Null when the user isn't on the invite list.
  final MeetingResponse? myResponse;
  final bool attended;

  final int inviteeCount;
  final int acceptedCount;
  final int declinedCount;
  final int attendedCount;

  const Meeting({
    required this.id,
    required this.title,
    required this.start,
    required this.duration,
    this.agenda,
    this.location,
    this.link,
    this.organizer,
    this.isOrganizer = false,
    this.status = MeetingStatus.scheduled,
    this.myResponse,
    this.attended = false,
    this.inviteeCount = 0,
    this.acceptedCount = 0,
    this.declinedCount = 0,
    this.attendedCount = 0,
  });

  DateTime get end => start.add(duration);

  bool get isInvited => myResponse != null;

  /// Invited, not answered, and still to happen.
  bool get awaitingReply =>
      myResponse == MeetingResponse.pending && status.isOpen;

  bool isToday(DateTime now) =>
      start.year == now.year && start.month == now.month && start.day == now.day;

  /// From [joinEarly] before the start until it ends.
  bool canJoin(DateTime now) =>
      status != MeetingStatus.cancelled &&
      link != null &&
      !now.isBefore(start.subtract(joinEarly)) &&
      now.isBefore(end);
}

/// A colleague who can be invited.
class Colleague {
  final int id;
  final String name;
  final String? code;
  final String? avatarUrl;

  const Colleague({
    required this.id,
    required this.name,
    this.code,
    this.avatarUrl,
  });

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+'))..removeWhere((p) => p.isEmpty);
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }
}

/// What the organiser fills in to schedule a meeting.
class NewMeeting {
  final String title;
  final String? agenda;
  final DateTime start;
  final Duration duration;

  /// Leave empty to have the server create a video-call room.
  final String? link;
  final List<int> attendeeIds;

  const NewMeeting({
    required this.title,
    required this.start,
    required this.duration,
    required this.attendeeIds,
    this.agenda,
    this.link,
  });
}
