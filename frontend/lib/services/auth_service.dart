import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/auth_user.dart';
import 'api_client.dart';
import 'captcha_service.dart';
import 'notification_service.dart';
import 'shell_session.dart';

export 'api_client.dart' show ApiException;

/// Sign-in, sign-up, password reset and the stored session, against the
/// backend's `/auth/*` routes.
///
/// The session token, CSRF token and last known profile are kept in secure
/// storage (Android Keystore, iOS Keychain, encrypted storage on web) so
/// the app reopens signed in; [restore] re-checks them with `/auth/me` at
/// startup.
///
/// Persistent login: the backend ends every session after its
/// `SESSION_TIMEOUT_HOURS` and has no refresh-token route, so the sign-in
/// itself is the refresh credential. On native platforms the email and
/// password are kept in secure storage, and when the server answers 401
/// [renewSession] signs in again in the background and the request is
/// retried; the person never sees the timeout. The web build keeps no
/// password (browser storage isn't a keystore), so there a timed-out
/// session still goes back to the login screen.
///
/// So a session ends only when:
/// - the person signs out ([logout]);
/// - the stored sign-in is refused (password reset or changed elsewhere,
///   account or company suspended or removed);
/// - the app's data is cleared or the app is uninstalled.
///
/// Being offline or the server being down never ends it. Clearing the
/// app's *cache* leaves it in place, because secure storage and preferences
/// live in app data, not the cache.
class AuthService {
  AuthService._();
  static final AuthService instance = AuthService._();

  static const _tokenKey = 'auth_token';
  static const _csrfKey = 'auth_csrf';
  static const _userKey = 'auth_user';

  /// The sign-in used to renew a timed-out session; see [renewSession].
  static const _loginEmailKey = 'auth_login_email';
  static const _loginPasswordKey = 'auth_login_password';

  static const _sessionKeys = [
    _tokenKey,
    _csrfKey,
    _userKey,
    _loginEmailKey,
    _loginPasswordKey,
  ];

  /// Whether this platform keeps the password for silent renewal.
  static bool get _keepsLogin => !kIsWeb;

  /// Ties the stored session to this installation; see [_dropIfReinstalled].
  static const _installKey = 'auth_install_id';

  /// If stored values can no longer be decrypted (e.g. the Android Keystore
  /// key was reset), wipe them and start signed out rather than failing on
  /// every read.
  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: true),
  );
  final ApiClient _api = ApiClient.instance;

  /// Runs after a session ends, for app-wide clean-up the auth layer can't
  /// do itself (e.g. dropping cached images). Set once at startup.
  static void Function()? onSessionCleared;

  /// The signed-in account; null while signed out.
  final ValueNotifier<AuthUser?> user = ValueNotifier(null);

  bool get isSignedIn => user.value != null && _api.token != null;

  /// The renewal in flight, shared by every request that hit the timeout.
  Future<bool>? _renewing;

  /// Bumped whenever the session ends, so a renewal that finishes after a
  /// sign-out doesn't sign the person back in.
  int _generation = 0;

  /// Wires [renewSession] into [ApiClient]. Call once at startup.
  void attach() {
    _api.onSessionExpired = renewSession;
  }

  /// Signs in again with the stored email and password after the server
  /// timed the session out. Concurrent callers share one attempt.
  ///
  /// Returns false when there is nothing stored or the sign-in is refused
  /// (the caller then ends the session). Throws [ApiException] when the
  /// server can't be reached or fails, so the session is kept for later.
  Future<bool> renewSession() =>
      _renewing ??= _renew().whenComplete(() => _renewing = null);

  Future<bool> _renew() async {
    if (!_keepsLogin) return false;
    final generation = _generation;
    final String? email;
    final String? password;
    try {
      email = await _storage.read(key: _loginEmailKey);
      password = await _storage.read(key: _loginPasswordKey);
    } catch (_) {
      return false;
    }
    if (email == null || password == null) return false;

    String? captchaToken;
    if (CaptchaService.isAvailable) {
      try {
        captchaToken = await CaptchaService.generateLoginToken();
      } catch (_) {
        // The backend lets a sign-in without a token through.
      }
    }

    final Map<String, dynamic> data;
    try {
      data = await _api.send('POST', '/auth/login',
          body: {
            'email': email,
            'password': password,
            if (captchaToken != null) 'captcha_token': captchaToken,
          },
          authenticated: false) as Map<String, dynamic>;
    } on ApiException catch (e) {
      // Offline, timed out, rate limited or a server fault: try again on a
      // later request instead of signing the person out.
      if (e.statusCode == 0 || e.statusCode == 429 || e.statusCode >= 500) {
        rethrow;
      }
      return false; // Password changed, account suspended, etc.
    }
    if (generation != _generation || _api.token == null) {
      return false; // Signed out meanwhile.
    }
    await _startSession(data, token: data['token'] as String);
    return true;
  }

  /// Reads the stored session. With a cached profile the app opens straight
  /// away (also offline) and `/auth/me` confirms the session in the
  /// background; if the server says it is gone, [ApiClient.onUnauthorized]
  /// sends the app back to the login screen.
  Future<void> restore() async {
    final String? token;
    final String? csrf;
    final String? cachedUser;
    try {
      await _dropIfReinstalled();
    } catch (_) {
      // Preferences unavailable: can't tell, so keep what is stored.
    }
    try {
      token = await _storage.read(key: _tokenKey);
      csrf = await _storage.read(key: _csrfKey);
      cachedUser = await _storage.read(key: _userKey);
    } catch (_) {
      return; // Storage unavailable: start signed out.
    }
    if (token == null) return;

    _api.token = token;
    _api.csrfToken = csrf;
    if (cachedUser != null) {
      try {
        _setUser(AuthUser.fromJson(
            jsonDecode(cachedUser) as Map<String, dynamic>));
      } catch (_) {
        // Corrupt cache; /auth/me below fills it in.
      }
    }

    final check = _verifyStoredSession();
    // Nothing cached to show meanwhile: wait for the answer.
    if (user.value == null) await check;
  }

  Future<void> _verifyStoredSession() async {
    try {
      await refresh();
    } on ApiException catch (e) {
      if (e.statusCode == 403) {
        // Account or company suspended / deleted since the last visit.
        await _clear();
        _api.onUnauthorized?.call();
      } else if (e.isUnauthorized) {
        // The server ended the session (onUnauthorized already ran).
        await _clear();
      } else if (user.value == null) {
        // Offline or the server is down, with no cached profile to open
        // the app with. Show the login screen for now but keep the stored
        // session: the next start tries it again.
        _api.token = null;
        _api.csrfToken = null;
      }
      // Otherwise: offline with a cached profile. Stay signed in; the
      // next request that reaches the server confirms the session.
    }
  }

  /// The iOS Keychain keeps its items after an app is deleted, so a
  /// reinstall would otherwise come back signed in. Preferences are
  /// removed with the app on every platform, so an install id kept in both
  /// places shows whether the stored session belongs to this install.
  ///
  /// - Same id in both: same install, keep the session.
  /// - An id in secure storage but none (or another) in preferences: the
  ///   app was reinstalled or its data cleared, so drop the session.
  /// - No id in secure storage: first start, or the first start after
  ///   updating from a version that didn't write one. Keep any session
  ///   (so updating never signs anyone out) and record the id.
  Future<void> _dropIfReinstalled() async {
    final prefs = await SharedPreferences.getInstance();
    final local = prefs.getString(_installKey);
    final secure = await _storage.read(key: _installKey);

    if (secure != null && secure == local) return;
    if (secure != null) {
      for (final key in _sessionKeys) {
        await _storage.delete(key: key);
      }
    }
    final id = local ?? '${DateTime.now().microsecondsSinceEpoch}';
    await prefs.setString(_installKey, id);
    await _storage.write(key: _installKey, value: id);
  }

  /// `GET /auth/me` — reloads the profile and CSRF token.
  Future<AuthUser> refresh() async {
    final data = await _api.get('/auth/me') as Map<String, dynamic>;
    return _startSession(data, token: _api.token!);
  }

  /// `POST /auth/login`
  Future<AuthUser> login({
    required String email,
    required String password,
    String? captchaToken,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    final data = await _api.send('POST', '/auth/login',
        body: {
          'email': normalizedEmail,
          'password': password,
          // reCAPTCHA Enterprise token (Android); the backend assesses it.
          if (captchaToken != null) 'captcha_token': captchaToken,
        },
        authenticated: false) as Map<String, dynamic>;
    final signedIn = await _startSession(data, token: data['token'] as String);
    await _rememberLogin(normalizedEmail, password);
    return signedIn;
  }

  /// `POST /auth/register` — creates the company with this person as its
  /// admin on a 7-day free trial, and signs them in.
  ///
  /// [phone] must be `+<country code> <number>`, e.g. `+91 9876543210`.
  Future<AuthUser> register({
    required String companyName,
    required String fullName,
    required String email,
    required String phone,
    required String password,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    final data = await _api.send('POST', '/auth/register',
        body: {
          'company_name': companyName.trim(),
          'full_name': fullName.trim(),
          'email': normalizedEmail,
          'phone': phone,
          'password': password,
          'password_confirmation': password,
        },
        authenticated: false) as Map<String, dynamic>;
    final signedIn = await _startSession(data, token: data['token'] as String);
    await _rememberLogin(normalizedEmail, password);
    return signedIn;
  }

  /// Keeps the sign-in for [renewSession]. Best effort: if it can't be
  /// stored, the session still works until the server times it out.
  Future<void> _rememberLogin(String email, String password) async {
    if (!_keepsLogin) return;
    try {
      await _storage.write(key: _loginEmailKey, value: email);
      await _storage.write(key: _loginPasswordKey, value: password);
    } catch (_) {}
  }

  /// `POST /auth/forgot-password` — emails a 6-digit OTP, valid 10 minutes.
  /// Succeeds whether or not the email has an account.
  Future<void> requestPasswordReset(String email) async {
    await _api.post('/auth/forgot-password', {
      'email': email.trim().toLowerCase(),
    });
  }

  /// `POST /auth/verify-otp` — checks the OTP before asking for a new
  /// password. Five wrong tries cancel it.
  Future<void> verifyResetOtp({
    required String email,
    required String otp,
  }) async {
    await _api.post('/auth/verify-otp', {
      'email': email.trim().toLowerCase(),
      'otp': otp.trim(),
    });
  }

  /// `POST /auth/reset-password` — sets the new password and signs the
  /// account out everywhere.
  Future<void> resetPassword({
    required String email,
    required String otp,
    required String password,
  }) async {
    await _api.post('/auth/reset-password', {
      'email': email.trim().toLowerCase(),
      'otp': otp.trim(),
      'password': password,
      'password_confirmation': password,
    });
  }

  /// `POST /auth/logout`, then forgets the session locally even if the
  /// server call fails.
  Future<void> logout() async {
    if (_api.token != null) {
      try {
        // No renewal here: signing in again just to sign out is pointless.
        await _api.send('POST', '/auth/logout', renewSession: false);
      } catch (_) {
        // Already expired or offline; signing out locally is enough.
      }
    }
    await _clear();
  }

  /// Forgets the session without calling the server — for a 401.
  Future<void> clearLocalSession() => _clear();

  Future<AuthUser> _startSession(
    Map<String, dynamic> data, {
    required String token,
  }) async {
    final signedIn =
        AuthUser.fromJson(data['user'] as Map<String, dynamic>);
    _api.token = token;
    _api.csrfToken = data['csrf_token'] as String?;
    _setUser(signedIn);
    try {
      await _storage.write(key: _tokenKey, value: token);
      await _storage.write(key: _csrfKey, value: _api.csrfToken);
      await _storage.write(key: _userKey, value: jsonEncode(signedIn.toJson()));
    } catch (_) {
      // Not persisted: still signed in until the app closes.
    }
    return signedIn;
  }

  void _setUser(AuthUser? next) {
    user.value = next;
    ShellSession.user.value = next == null
        ? null
        : ShellUser(
            name: next.fullName,
            roleLabel: next.designation ?? next.roleName ?? 'Employee',
            email: next.email,
            company: next.companyName,
            // The backend sends a stored file path; UserAvatar loads links.
            avatarUrl: next.profilePhoto == null
                ? null
                : next.profilePhoto!.startsWith('data:')
                    ? next.profilePhoto
                    : ApiClient.fileUrl(next.profilePhoto!),
          );
  }

  Future<void> _clear() async {
    _generation++;
    _api.token = null;
    _api.csrfToken = null;
    _setUser(null);
    // The rest of what the last person left in memory.
    ShellSession.reset();
    NotificationService.instance.reset();
    try {
      onSessionCleared?.call();
    } catch (_) {
      // Clean-up is best effort; signing out must still finish.
    }
    try {
      for (final key in _sessionKeys) {
        await _storage.delete(key: key);
      }
    } catch (_) {}
  }
}
