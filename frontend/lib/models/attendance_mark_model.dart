import 'dart:math' as math;
import 'dart:typed_data';

/// Everything the Mark Attendance page shows for today, as one snapshot from
/// the server (`GET /attendance/today` + `GET /work-plan`). Time worked in
/// the open session is worked out at render time.
class AttendanceDay {
  /// Active office branches. Check-ins must fall inside one of them while
  /// [geofenceApplies].
  final List<OfficeGeofence> offices;

  /// The company has switched the office geofence on.
  final bool geofenceEnforced;

  /// Approved Work-From-Home today: any location is accepted.
  final bool isWfhToday;

  /// Name of today's declared holiday; check-in is closed.
  final String? holiday;

  /// Today's sessions, oldest first. At most the last one is open.
  final List<AttendanceSession> sessions;

  /// Today's work plan.
  final List<PlanTask> plan;

  /// The server allows a check-in now (one per day, none on holidays).
  final bool canCheckIn;

  /// A first check-in after this moment counts as late and needs a reason;
  /// null when it can't be late today (WFH, approved permission).
  final DateTime? lateAfter;

  /// Late reason key -> label, e.g. `key_late` -> "Key Late".
  final Map<String, String> lateReasons;

  final int unreadNotifications;
  final int unreadMessages;

  const AttendanceDay({
    this.offices = const [],
    this.geofenceEnforced = false,
    this.isWfhToday = false,
    this.holiday,
    this.sessions = const [],
    this.plan = const [],
    this.canCheckIn = true,
    this.lateAfter,
    this.lateReasons = defaultLateReasons,
    this.unreadNotifications = 0,
    this.unreadMessages = 0,
  });

  static const Map<String, String> defaultLateReasons = {
    'key_late': 'Key Late',
    'prior_permission': 'Prior Permission',
    'others': 'Others',
  };

  /// The reason key that needs the employee's own text.
  static const String otherLateReason = 'others';

  AttendanceDay copyWith({
    List<AttendanceSession>? sessions,
    List<PlanTask>? plan,
  }) {
    return AttendanceDay(
      offices: offices,
      geofenceEnforced: geofenceEnforced,
      isWfhToday: isWfhToday,
      holiday: holiday,
      sessions: sessions ?? this.sessions,
      plan: plan ?? this.plan,
      canCheckIn: canCheckIn,
      lateAfter: lateAfter,
      lateReasons: lateReasons,
      unreadNotifications: unreadNotifications,
      unreadMessages: unreadMessages,
    );
  }

  /// The main branch, shown on the map before a location is captured.
  OfficeGeofence? get office => offices.isEmpty ? null : offices.first;

  /// Check-ins must be inside an office branch: the geofence is on, it's an
  /// office day and there are branches to check against.
  bool get geofenceApplies =>
      geofenceEnforced && !isWfhToday && offices.isNotEmpty;

  /// The branch closest to a point, with its distance in metres.
  (OfficeGeofence, double)? nearestOffice(double latitude, double longitude) {
    (OfficeGeofence, double)? best;
    for (final o in offices) {
      final d = o.distanceTo(latitude, longitude);
      if (best == null || d < best.$2) best = (o, d);
    }
    return best;
  }

  /// The session still running, if any.
  AttendanceSession? get openSession =>
      sessions.isNotEmpty && sessions.last.isOpen ? sessions.last : null;

  bool get isCheckedIn => openSession != null;

  /// Checked out and the next check-in only opens tomorrow.
  bool get isDoneForToday => !isCheckedIn && !canCheckIn;

  /// A check-in at [at] would be late and needs a reason.
  bool isLateAt(DateTime at) =>
      sessions.isEmpty && lateAfter != null && at.isAfter(lateAfter!);

  /// Time worked across all of today's sessions as of [now].
  Duration workedAt(DateTime now) =>
      sessions.fold(Duration.zero, (sum, s) => sum + s.workedAt(now));

  List<PlanTask> get pendingTasks => plan.where((t) => !t.done).toList();

  int get doneCount => plan.length - pendingTasks.length;

  /// Share of the plan ticked off, 0–1.
  double get planProgress => plan.isEmpty ? 0 : doneCount / plan.length;
}

/// A circle around an office branch that check-ins and check-outs must fall
/// in (`geofences` row).
class OfficeGeofence {
  final String name;
  final double latitude;
  final double longitude;
  final double radiusMeters;

  const OfficeGeofence({
    required this.name,
    required this.latitude,
    required this.longitude,
    this.radiusMeters = 100,
  });

  /// Great-circle distance in metres, as the backend's Geo::distanceMeters.
  double distanceTo(double lat, double lng) {
    const earthRadius = 6371000.0;
    double rad(double deg) => deg * math.pi / 180;
    final dLat = rad(lat - latitude);
    final dLng = rad(lng - longitude);
    final a = math.pow(math.sin(dLat / 2), 2) +
        math.cos(rad(latitude)) *
            math.cos(rad(lat)) *
            math.pow(math.sin(dLng / 2), 2);
    return earthRadius * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }
}

/// One check-in to check-out stretch (`attendance_sessions` row).
class AttendanceSession {
  final DateTime checkIn;
  final DateTime? checkOut;

  /// What the employee wrote when checking out.
  final String? summary;

  const AttendanceSession({
    required this.checkIn,
    this.checkOut,
    this.summary,
  });

  bool get isOpen => checkOut == null;

  Duration workedAt(DateTime now) {
    final worked = (checkOut ?? now).difference(checkIn);
    return worked.isNegative ? Duration.zero : worked;
  }
}

/// One task on today's work plan (`daily_plan_items` row).
class PlanTask {
  final String id;
  final String title;
  final bool done;

  const PlanTask({required this.id, required this.title, this.done = false});

  PlanTask copyWith({bool? done}) =>
      PlanTask(id: id, title: title, done: done ?? this.done);
}

/// The proof sent with a check-in or check-out: a fresh selfie and where the
/// phone was when it was taken.
class AttendanceProof {
  /// JPEG (or PNG) bytes from the front camera.
  final Uint8List selfie;
  final double latitude;
  final double longitude;

  /// GPS accuracy radius in metres.
  final double accuracy;

  /// The selfie matched the face enrolled on the Profile page.
  final bool faceVerified;

  const AttendanceProof({
    required this.selfie,
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    this.faceVerified = false,
  });
}

/// How a selfie compared with the face enrolled on the Profile page.
enum FaceCheckResult {
  /// Same person as the enrolled face.
  verified,

  /// A face, but not the enrolled one.
  mismatch,

  /// No face could be found in the selfie.
  noFace,

  /// No face is enrolled yet; the selfie is sent unverified.
  notEnrolled,

  /// The check couldn't run (no connection, unsupported device); the selfie
  /// is sent unverified.
  unavailable,
}

class FaceCheck {
  final FaceCheckResult result;

  /// Distance between the selfie and the enrolled face, when compared.
  final double? distance;

  /// Why the check couldn't run, for [FaceCheckResult.unavailable].
  final String? message;

  const FaceCheck(this.result, {this.distance, this.message});

  bool get isVerified => result == FaceCheckResult.verified;

  /// The selfie may go with the check-in: verified, or the check couldn't
  /// say either way. A mismatch or a missing face needs a retake.
  bool get allowsSubmit =>
      result != FaceCheckResult.mismatch && result != FaceCheckResult.noFace;
}

/// Why a first check-in is late: one of [AttendanceDay.lateReasons], with
/// the employee's own text for "Others".
class LateReason {
  final String key;
  final String? note;

  const LateReason(this.key, {this.note});
}
