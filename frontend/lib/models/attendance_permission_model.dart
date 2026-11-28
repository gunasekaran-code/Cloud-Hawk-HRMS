import 'package:flutter/material.dart' show TimeOfDay;

/// What the permission is for. Late arrival and step-out excuse a late
/// check-in once approved.
enum PermissionType {
  lateArrival('late_arrival', 'Late arrival'),
  earlyDeparture('early_departure', 'Early departure'),

  /// "Short leave" on the backend.
  stepOut('short_leave', 'Step out');

  const PermissionType(this.apiValue, this.label);
  final String apiValue;
  final String label;

  static PermissionType fromApi(Object? value) => values.firstWhere(
        (t) => t.apiValue == value,
        orElse: () => PermissionType.stepOut,
      );
}

enum PermissionStatus {
  pending('Pending'),
  approved('Approved'),
  rejected('Rejected');

  const PermissionStatus(this.label);
  final String label;

  String get apiValue => name;

  static PermissionStatus fromApi(Object? value) => values.firstWhere(
        (s) => s.name == value,
        orElse: () => PermissionStatus.pending,
      );

  /// The filter label ("All", "Pending" …) as a status; null for "All".
  static PermissionStatus? fromLabel(String label) {
    for (final s in values) {
      if (s.label == label) return s;
    }
    return null;
  }
}

/// One permission request (`attendance_permissions` row).
class PermissionRequest {
  final String id;
  final DateTime date;
  final PermissionType type;
  final TimeOfDay from;
  final TimeOfDay to;
  final String reason;
  final PermissionStatus status;

  /// The reviewer's note on an approval or rejection.
  final String? adminRemarks;

  const PermissionRequest({
    required this.id,
    required this.date,
    required this.type,
    required this.from,
    required this.to,
    required this.reason,
    this.status = PermissionStatus.pending,
    this.adminRemarks,
  });
}

/// What the employee fills in to ask for a permission.
class NewPermission {
  final DateTime date;
  final PermissionType type;
  final TimeOfDay from;
  final TimeOfDay to;
  final String reason;

  const NewPermission({
    required this.date,
    required this.type,
    required this.from,
    required this.to,
    required this.reason,
  });

  /// The server rejects a window that doesn't move forward.
  bool get isValidWindow =>
      to.hour * 60 + to.minute > from.hour * 60 + from.minute;
}

/// The newest requests first, and how many there are in all.
class PermissionPage {
  final List<PermissionRequest> requests;
  final int total;

  const PermissionPage({required this.requests, required this.total});

  bool get hasMore => requests.length < total;
}
