import 'dart:convert';

import 'package:cloudhawk_hrms/routes/app_routes.dart';
import 'package:cloudhawk_hrms/services/api_client.dart';
import 'package:cloudhawk_hrms/services/notification_service.dart';
import 'package:cloudhawk_hrms/services/shell_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// "Mark all read" is saved on the server, so the badge stays at 0 after a
/// refresh or restart instead of the notifications coming back unread.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final api = ApiClient.instance;
  late List<Map<String, dynamic>> rows;
  late List<http.Request> calls;
  late bool offline;

  int unread() => rows.where((r) => r['is_read'] == 0).length;

  http.Response ok(Object data) => http.Response(
      jsonEncode({'success': true, 'data': data}), 200,
      headers: {'content-type': 'application/json'});

  /// A fake backend holding [rows], like the `notifications` table.
  final server = MockClient((req) async {
    if (offline) throw http.ClientException('offline');
    calls.add(req);
    if (req.url.path.endsWith('/notifications') && req.method == 'GET') {
      return ok({'items': rows, 'unread_count': unread()});
    }
    if (req.url.path.endsWith('/notifications/read') &&
        req.headers['x-http-method-override'] == 'PATCH') {
      final body = req.body.isEmpty ? {} : jsonDecode(req.body) as Map;
      for (final r in rows) {
        if (body['id'] == null || body['id'] == r['id']) r['is_read'] = 1;
      }
      return ok({'unread_count': unread()});
    }
    return http.Response('{}', 404);
  });

  Future<T> withServer<T>(Future<T> Function() body) =>
      http.runWithClient(body, () => server);

  setUp(() {
    offline = false;
    calls = [];
    rows = [
      for (var i = 1; i <= 13; i++)
        {
          'id': i,
          'type': i.isEven ? 'leave_status' : 'late_status',
          'title': i.isEven ? 'Leave approved' : 'Late check-in rejected',
          'message': 'Row $i',
          'is_read': 0,
          'created_at': '2026-11-0${i % 9 + 1} 10:00:00',
        },
    ];
    api.token = 'tok';
    api.csrfToken = 'csrf';
    ShellSession.setNotifications(const [], 0);
    NotificationService.instance.reset();
  });

  test('loads notifications and the unread count from the server', () async {
    await withServer(() => NotificationService.instance.refresh());

    expect(ShellSession.notifications.value, hasLength(13));
    expect(ShellSession.unreadNotifications, 13);
    final first = ShellSession.notifications.value.first;
    expect(first.title, 'Late check-in rejected');
    expect(first.tone, ShellNotificationTone.rejected);
    expect(first.route, AppRoutes.attendanceHistory);
  });

  test('mark all read is saved and survives a reload', () async {
    await withServer(() => NotificationService.instance.refresh());

    await withServer(() => NotificationService.instance.markAllRead());

    expect(ShellSession.unreadNotifications, 0);
    final patch = calls.last;
    expect(patch.method, 'POST');
    expect(patch.headers['x-http-method-override'], 'PATCH');
    expect(patch.headers['x-csrf-token'], 'csrf');
    expect(unread(), 0); // Stored on the server.

    // A refresh / restart: start empty and load again.
    ShellSession.setNotifications(const [], 0);
    NotificationService.instance.reset();
    await withServer(() => NotificationService.instance.refresh());

    expect(ShellSession.notifications.value, hasLength(13));
    expect(ShellSession.unreadNotifications, 0);
    expect(ShellSession.notifications.value.every((n) => n.read), isTrue);
  });

  test('opening one notification marks only that one read', () async {
    await withServer(() => NotificationService.instance.refresh());

    await withServer(() => NotificationService.instance.markRead('3'));

    expect(ShellSession.unreadNotifications, 12);
    expect(rows.firstWhere((r) => r['id'] == 3)['is_read'], 1);
    expect(jsonDecode(calls.last.body), {'id': 3});
  });

  test('a failed mark-all puts the server state back', () async {
    await withServer(() => NotificationService.instance.refresh());
    offline = true;

    await withServer(() => NotificationService.instance.markAllRead());
    offline = false;
    await withServer(
        () => NotificationService.instance.refresh(force: true));

    // Nothing was saved, so the badge shows the truth again.
    expect(ShellSession.unreadNotifications, 13);
  });

  test('the badge counts unread rows beyond the latest page', () async {
    rows.add({
      'id': 99,
      'type': 'holiday',
      'title': 'Holiday declared',
      'message': '',
      'is_read': 1,
      'created_at': '2026-11-10 09:00:00',
    });
    final paged = MockClient((req) async => ok({
          'items': rows.take(2).toList(),
          'unread_count': 40,
        }));

    await http.runWithClient(
        () => NotificationService.instance.refresh(), () => paged);

    expect(ShellSession.notifications.value, hasLength(2));
    expect(ShellSession.unreadNotifications, 40);
  });
}
