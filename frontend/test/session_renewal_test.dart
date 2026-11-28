import 'dart:convert';

import 'package:cloudhawk_hrms/services/api_client.dart';
import 'package:cloudhawk_hrms/services/auth_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persistent login: a server-side session timeout (401) is renewed with
/// the stored sign-in and the request retried; only a refused sign-in or a
/// manual sign-out ends the session.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const user = {'id': 7, 'full_name': 'Test User', 'email': 'a@b.com'};
  const storage = FlutterSecureStorage();
  final api = ApiClient.instance;
  final auth = AuthService.instance;

  late int logins;
  late int unauthorized;
  late int nextToken;
  late Set<String> liveTokens;
  late bool loginRefused;
  late bool offline;

  http.Response json(int status, Object body) =>
      http.Response(jsonEncode(body), status,
          headers: {'content-type': 'application/json'});

  /// A fake backend: `/auth/login` issues a new token, everything else
  /// needs one of [liveTokens].
  final server = MockClient((req) async {
    if (offline) throw http.ClientException('offline');
    final path = req.url.path;
    if (path.endsWith('/auth/login')) {
      expect(req.headers['authorization'], isNull);
      logins++;
      if (loginRefused) {
        return json(401, {'success': false, 'message': 'Invalid email or password.'});
      }
      final token = 'tok${nextToken++}';
      liveTokens.add(token);
      return json(200, {
        'success': true,
        'data': {'token': token, 'csrf_token': 'csrf-$token', 'user': user},
      });
    }
    final token = req.headers['authorization']?.replaceFirst('Bearer ', '');
    if (!liveTokens.contains(token)) {
      return json(401, {'success': false, 'message': 'Unauthenticated or session expired.'});
    }
    if (path.endsWith('/auth/logout')) liveTokens.remove(token);
    return json(200, {'success': true, 'data': {'user': user, 'csrf_token': 'c', 'token': token}});
  });

  Future<T> withServer<T>(Future<T> Function() body) =>
      http.runWithClient(body, () => server);

  setUp(() async {
    logins = 0;
    unauthorized = 0;
    nextToken = 1;
    liveTokens = {};
    loginRefused = false;
    offline = false;
    api.token = null;
    api.csrfToken = null;
    auth.user.value = null;
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    auth.attach();
    api.onUnauthorized = () {
      unauthorized++;
      auth.clearLocalSession();
    };
    await withServer(() => auth.login(email: ' A@B.com ', password: 'pw'));
    logins = 0;
  });

  test('sign-in is stored for renewal', () async {
    expect(await storage.read(key: 'auth_login_email'), 'a@b.com');
    expect(await storage.read(key: 'auth_login_password'), 'pw');
  });

  test('a timed-out session is renewed and the request retried', () async {
    liveTokens.clear(); // The server timed the session out.

    final data = await withServer(() => api.get('/auth/me'));

    expect(data, isA<Map>());
    expect(logins, 1);
    expect(unauthorized, 0);
    expect(api.token, 'tok2');
    expect(api.csrfToken, 'csrf-tok2');
    expect(await storage.read(key: 'auth_token'), 'tok2');
    expect(auth.isSignedIn, isTrue);
  });

  test('requests that time out together share one renewal', () async {
    liveTokens.clear();

    await withServer(() => Future.wait([
          api.get('/a'),
          api.post('/b', {'x': 1}),
          api.get('/c'),
        ]));

    expect(logins, 1);
    expect(unauthorized, 0);
  });

  test('a refused sign-in ends the session', () async {
    liveTokens.clear();
    loginRefused = true; // e.g. the password was reset.

    await expectLater(withServer(() => api.get('/auth/me')),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 401)));

    expect(unauthorized, 1);
    expect(auth.isSignedIn, isFalse);
    await pumpEventQueue();
    expect(await storage.read(key: 'auth_login_password'), isNull);
  });

  test('being offline during renewal keeps the session', () async {
    liveTokens.clear();
    // The first request reaches the server; the renewal sign-in doesn't.
    var calls = 0;
    final flaky = MockClient((req) async {
      if (calls++ > 0) throw http.ClientException('offline');
      return server.send(req).then(http.Response.fromStream);
    });

    await expectLater(
        http.runWithClient(() => api.get('/auth/me'), () => flaky),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 0)));

    expect(unauthorized, 0);
    expect(auth.isSignedIn, isTrue);
    expect(await storage.read(key: 'auth_login_password'), 'pw');
  });

  test('signing out forgets the stored sign-in without renewing', () async {
    liveTokens.clear(); // Even with a timed-out session.

    await withServer(() => auth.logout());

    expect(logins, 0);
    expect(unauthorized, 0);
    expect(auth.isSignedIn, isFalse);
    expect(await storage.read(key: 'auth_login_email'), isNull);
    expect(await storage.read(key: 'auth_login_password'), isNull);
    expect(await storage.read(key: 'auth_token'), isNull);
  });

  test('a wrong password at the login screen is not a session timeout',
      () async {
    loginRefused = true;

    await expectLater(
        withServer(() => auth.login(email: 'a@b.com', password: 'bad')),
        throwsA(isA<ApiException>()));

    expect(logins, 1);
    expect(unauthorized, 0);
  });
}
