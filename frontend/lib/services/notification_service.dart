import 'package:flutter/material.dart';
import '../routes/app_routes.dart';
import 'api_client.dart';
import 'shell_session.dart';

/// The app bar's notifications, against the backend's
/// `GET /notifications` and `PATCH /notifications/read`.
///
/// Read state lives on the server, so "Mark all read" and opening a
/// notification survive a refresh, a restart and other devices. The panel
/// updates at once; the server call follows, and if it fails the list is
/// reloaded so the badge never shows something the server doesn't hold.
class NotificationService {
  NotificationService({ApiClient? api}) : _api = api ?? ApiClient.instance;

  static final NotificationService instance = NotificationService();

  final ApiClient _api;

  /// Rows to fetch; the server's unread total covers older ones too.
  static const int pageSize = 30;

  /// How long a load stays fresh for [refresh] without `force`.
  static const Duration _fresh = Duration(seconds: 30);

  DateTime? _loadedAt;
  Future<void>? _loading;

  /// Bumped by every change made here, so a load that started before a
  /// "mark read" can't bring back the old unread rows.
  int _version = 0;

  /// Loads the latest notifications into [ShellSession]. Without [force],
  /// skips the call when the last load is under 30 seconds old (every page
  /// builds its own app bar). Never throws: on failure the current list
  /// stays.
  Future<void> refresh({bool force = false}) {
    final loadedAt = _loadedAt;
    if (!force &&
        loadedAt != null &&
        DateTime.now().difference(loadedAt) < _fresh) {
      return Future.value();
    }
    return _loading ??= _load().whenComplete(() => _loading = null);
  }

  Future<void> _load() async {
    final version = _version;
    try {
      final data = await _api.get('/notifications',
          query: {'limit': '$pageSize'}) as Map<String, dynamic>;
      if (version != _version) return; // Changed meanwhile; reload later.
      final items = [
        for (final raw in (data['items'] as List? ?? const []))
          if (raw is Map) fromApi(Map<String, dynamic>.from(raw)),
      ];
      ShellSession.setNotifications(items, _int(data['unread_count']));
      _loadedAt = DateTime.now();
    } catch (_) {
      // Offline or signed out: keep what is shown.
    }
  }

  /// Marks one notification read, here and on the server.
  Future<void> markRead(String id) async {
    final numericId = int.tryParse(id);
    if (numericId == null) return;
    _version++;
    ShellSession.markNotificationRead(id);
    try {
      final data =
          await _api.patch('/notifications/read', {'id': numericId}) as Map?;
      _applyUnread(data);
    } catch (_) {
      await refresh(force: true);
    }
  }

  /// Marks every notification read, here and on the server, so the badge
  /// stays at 0 after a refresh or restart.
  Future<void> markAllRead() async {
    _version++;
    ShellSession.markAllNotificationsRead();
    try {
      // No id: the backend marks all of this person's notifications read.
      final data = await _api.patch('/notifications/read') as Map?;
      _applyUnread(data);
    } catch (_) {
      await refresh(force: true);
    }
  }

  /// Forgets the freshness so the next [refresh] loads (after sign-out).
  void reset() {
    _version++;
    _loadedAt = null;
  }

  /// The server's unread total after a change, e.g. one that arrived
  /// between loading the list and marking all read.
  void _applyUnread(Map? data) {
    final unread = data?['unread_count'];
    if (unread == null) return;
    ShellSession.setNotifications(
        ShellSession.notifications.value, _int(unread));
  }

  /// One `notifications` row as a panel row.
  static ShellNotification fromApi(Map<String, dynamic> row) {
    final type = '${row['type'] ?? ''}';
    final title = '${row['title'] ?? ''}'.trim();
    final message = '${row['message'] ?? ''}'.trim();
    final (icon, route) = _look(type);
    return ShellNotification(
      id: '${row['id']}',
      title: title.isEmpty ? 'Notification' : title,
      message: message,
      createdAt: _date(row['created_at']) ?? DateTime.now(),
      icon: icon,
      route: route,
      tone: _tone(type, '$title $message'),
      read: _int(row['is_read']) == 1 || row['is_read'] == true,
    );
  }

  static (IconData, String) _look(String type) {
    if (type.startsWith('late')) {
      return (Icons.more_time_rounded, AppRoutes.attendanceHistory);
    }
    if (type.startsWith('leave')) {
      return (Icons.beach_access_outlined, AppRoutes.myLeave);
    }
    if (type.startsWith('permission')) {
      return (Icons.verified_outlined, AppRoutes.attendancePermissions);
    }
    if (type.startsWith('regularization') || type == 'attendance_reminder') {
      return (Icons.fact_check_outlined, AppRoutes.attendanceHistory);
    }
    if (type.startsWith('expense')) {
      return (Icons.receipt_long_outlined, AppRoutes.myReimbursements);
    }
    if (type.startsWith('ticket')) {
      return (Icons.support_agent_rounded, AppRoutes.helpDesk);
    }
    if (type.startsWith('task')) {
      return (Icons.task_alt_rounded, AppRoutes.myTasks);
    }
    if (type == 'message') {
      return (Icons.chat_bubble_outline_rounded, AppRoutes.messages);
    }
    if (type == 'holiday') {
      return (Icons.celebration_outlined, AppRoutes.holidays);
    }
    if (type == 'birthday' || type.contains('anniversary')) {
      return (Icons.cake_outlined, AppRoutes.dashboard);
    }
    return (Icons.notifications_none_rounded, AppRoutes.dashboard);
  }

  static ShellNotificationTone _tone(String type, String text) {
    final t = text.toLowerCase();
    if (t.contains('rejected') || t.contains('declined')) {
      return ShellNotificationTone.rejected;
    }
    if (t.contains('approved')) return ShellNotificationTone.approved;
    if (type.endsWith('_request') || t.contains('pending') ||
        t.contains('for approval')) {
      return ShellNotificationTone.pending;
    }
    return ShellNotificationTone.info;
  }

  static int _int(Object? v) =>
      v is int ? v : v is num ? v.toInt() : int.tryParse('$v') ?? 0;

  /// The backend sends `YYYY-MM-DD HH:MM:SS` in its own (local) time.
  static DateTime? _date(Object? v) =>
      v == null ? null : DateTime.tryParse('$v'.replaceFirst(' ', 'T'));
}
