import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../theme/confirm_dialog.dart';

/// The signed-in person as the app chrome shows them: the app-bar profile
/// menu and the drawer footer.
class ShellUser {
  final String name;
  final String roleLabel;

  /// A base64 data URI or raw base64 image, as [UserAvatar] expects.
  final String? avatarUrl;

  /// Shown under the name in the profile menu; falls back to [roleLabel].
  final String? email;

  /// Shown after the role in the app bar: "Employee · CloudHawk".
  final String? company;

  const ShellUser({
    required this.name,
    required this.roleLabel,
    this.avatarUrl,
    this.email,
    this.company,
  });

  ShellUser copyWith({String? name, String? roleLabel, String? avatarUrl, String? email, String? company}) {
    return ShellUser(
      name: name ?? this.name,
      roleLabel: roleLabel ?? this.roleLabel,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      email: email ?? this.email,
      company: company ?? this.company,
    );
  }
}

/// Decides the icon tile's colours in the notifications panel.
enum ShellNotificationTone { pending, approved, rejected, info }

/// One row in the app bar's notifications panel.
class ShellNotification {
  final String id;
  final String title;
  final String message;
  final DateTime createdAt;
  final IconData icon;
  final ShellNotificationTone tone;

  /// Page opened when the notification is tapped.
  final String route;
  final bool read;

  const ShellNotification({
    required this.id,
    required this.title,
    required this.message,
    required this.createdAt,
    required this.icon,
    required this.route,
    this.tone = ShellNotificationTone.info,
    this.read = false,
  });

  ShellNotification markedRead() => ShellNotification(
        id: id,
        title: title,
        message: message,
        createdAt: createdAt,
        icon: icon,
        route: route,
        tone: tone,
        read: true,
      );
}

/// What [AppShell] and [AppDrawer] need from the auth layer, without
/// depending on it. Set [user] after sign-in and [onSignOut] at startup; until
/// [user] is set the profile menu and drawer footer stay hidden.
class ShellSession {
  ShellSession._();

  static final ValueNotifier<ShellUser?> user = ValueNotifier(null);

  /// Badge on the app bar's Messages button.
  static final ValueNotifier<int> unreadMessages = ValueNotifier(0);

  /// Latest notifications, newest first, as loaded by
  /// [NotificationService]. Empty until the first load.
  static final ValueNotifier<List<ShellNotification>> notifications =
      ValueNotifier(const []);

  /// The server's unread total. It can be larger than the unread rows in
  /// [notifications], which holds only the latest page.
  static int _unreadTotal = 0;

  /// Badge on the app bar's Notifications button.
  static int get unreadNotifications => _unreadTotal;

  /// Replaces the list and the unread total with what the server sent.
  static void setNotifications(List<ShellNotification> items, int unreadTotal) {
    _unreadTotal = unreadTotal < 0 ? 0 : unreadTotal;
    notifications.value = List.unmodifiable(items);
  }

  /// Marks one row read here; [NotificationService.markRead] also tells
  /// the server.
  static void markNotificationRead(String id) {
    if (!notifications.value.any((n) => n.id == id && !n.read)) return;
    _unreadTotal = _unreadTotal > 0 ? _unreadTotal - 1 : 0;
    notifications.value = List.unmodifiable([
      for (final n in notifications.value) n.id == id ? n.markedRead() : n,
    ]);
  }

  /// Marks everything read here; [NotificationService.markAllRead] also
  /// tells the server.
  static void markAllNotificationsRead() {
    _unreadTotal = 0;
    notifications.value =
        List.unmodifiable([for (final n in notifications.value) n.markedRead()]);
  }

  /// Forgets the signed-in person's shell state (profile, badges,
  /// notifications) when the session ends, so the next person to sign in on
  /// this device never sees it.
  static void reset() {
    user.value = null;
    unreadMessages.value = 0;
    setNotifications(const [], 0);
  }

  /// Runs once the user confirms Sign Out — clear the session and navigate
  /// to the login screen here. No Sign Out button is shown while null.
  static Future<void> Function(BuildContext context)? onSignOut;

  /// Asks for confirmation, then runs [onSignOut].
  static Future<void> confirmSignOut(BuildContext context) async {
    final signOut = onSignOut;
    if (signOut == null) return;
    final confirm = await AppConfirmDialog.show(
      context: context,
      title: 'Confirm Logout',
      message: 'Are you sure you want to sign out?',
      confirmLabel: 'Sign Out',
      confirmButtonColor: AppColors.kDanger,
    );
    if (confirm == true && context.mounted) await signOut(context);
  }
}
