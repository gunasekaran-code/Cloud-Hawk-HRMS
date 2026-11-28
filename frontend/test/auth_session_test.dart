import 'dart:convert';

import 'package:cloudhawk_hrms/services/api_client.dart';
import 'package:cloudhawk_hrms/services/auth_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How a stored session survives restarts, updates and reinstalls.
///
/// HTTP calls in widget-test mode answer 400, so `/auth/me` "fails" like a
/// server that is down: the stored session must be kept, never dropped.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final cachedUser = jsonEncode({
    'id': 7,
    'full_name': 'Guna Sekaran V',
    'email': 'guna@example.com',
  });

  Future<FlutterSecureStorage> start({
    required Map<String, String> secure,
    required Map<String, Object> prefs,
  }) async {
    // Forget the previous test's in-memory session.
    ApiClient.instance.token = null;
    ApiClient.instance.csrfToken = null;
    AuthService.instance.user.value = null;

    FlutterSecureStorage.setMockInitialValues(Map.of(secure));
    SharedPreferences.setMockInitialValues(Map.of(prefs));
    await AuthService.instance.restore();
    return const FlutterSecureStorage();
  }

  test('updating the app keeps people signed in', () async {
    // A session stored by a version that never wrote an install id.
    final storage = await start(
      secure: {'auth_token': 'tok', 'auth_user': cachedUser},
      prefs: {},
    );

    expect(AuthService.instance.isSignedIn, isTrue);
    expect(await storage.read(key: 'auth_token'), 'tok');
    final prefs = await SharedPreferences.getInstance();
    expect(await storage.read(key: 'auth_install_id'),
        prefs.getString('auth_install_id'));
  });

  test('an ordinary restart stays signed in', () async {
    final storage = await start(
      secure: {
        'auth_token': 'tok',
        'auth_user': cachedUser,
        'auth_install_id': 'install-1',
      },
      prefs: {'auth_install_id': 'install-1'},
    );

    expect(AuthService.instance.isSignedIn, isTrue);
    expect(await storage.read(key: 'auth_token'), 'tok');
  });

  test('a reinstall does not come back signed in', () async {
    // iOS Keychain kept the old install's items; preferences are new.
    final storage = await start(
      secure: {
        'auth_token': 'tok',
        'auth_user': cachedUser,
        'auth_install_id': 'install-1',
      },
      prefs: {},
    );

    expect(AuthService.instance.isSignedIn, isFalse);
    expect(await storage.read(key: 'auth_token'), isNull);
    expect(await storage.read(key: 'auth_user'), isNull);
  });

  test('starting offline without a cached profile keeps the session',
      () async {
    final storage = await start(
      secure: {'auth_token': 'tok', 'auth_install_id': 'install-1'},
      prefs: {'auth_install_id': 'install-1'},
    );

    // Nothing to show yet, so the login screen appears for now ...
    expect(AuthService.instance.isSignedIn, isFalse);
    // ... but the session is kept for the next start.
    expect(await storage.read(key: 'auth_token'), 'tok');
  });
}
