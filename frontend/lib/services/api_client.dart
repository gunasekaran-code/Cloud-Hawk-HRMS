import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';

/// A failed API call, carrying the backend's message.
///
/// The backend answers every error as
/// `{ "success": false, "message": "...", "errors": { field: [..] } }`.
class ApiException implements Exception {
  final String message;

  /// HTTP status; 0 when the server could not be reached.
  final int statusCode;

  /// Field name -> messages, from a 422 "Validation failed." response.
  final Map<String, List<String>> errors;

  const ApiException(
    this.message, {
    this.statusCode = 0,
    this.errors = const {},
  });

  bool get isUnauthorized => statusCode == 401;

  /// The first field message for [field], if the server sent one.
  String? errorFor(String field) {
    final list = errors[field];
    return list == null || list.isEmpty ? null : list.first;
  }

  @override
  String toString() => message;
}

/// A file to upload with [ApiClient.postMultipart].
class ApiUpload {
  final List<int> bytes;
  final String filename;

  const ApiUpload(this.bytes, this.filename);
}

/// Talks JSON to the HRMS backend and unwraps its `{ success, data }`
/// envelope. [AuthService] keeps [token] and [csrfToken] current.
class ApiClient {
  ApiClient._();
  static final ApiClient instance = ApiClient._();

  static const Duration _timeout = Duration(seconds: 20);

  /// Session token, sent as `Authorization: Bearer`.
  String? token;

  /// Required by the backend on every authenticated POST/PUT/PATCH/DELETE.
  String? csrfToken;

  /// Renews the session when an authenticated request comes back 401
  /// because the server's session timed out. Returns true when a new
  /// [token] is in place (the request is then retried once), false when
  /// the session can't be renewed. Throws an [ApiException] when the server
  /// can't be reached, which leaves the session in place.
  Future<bool> Function()? onSessionExpired;

  /// Called when an authenticated request comes back 401 and the session
  /// could not be renewed (revoked, password changed, account removed), so
  /// the app can return to the login screen.
  void Function()? onUnauthorized;

  Future<dynamic> get(String path, {Map<String, String>? query}) =>
      send('GET', path, query: query);

  Future<dynamic> post(String path, [Map<String, dynamic>? body]) =>
      send('POST', path, body: body);

  /// Sent as POST with `X-HTTP-Method-Override` on hosts that block PUT.
  Future<dynamic> put(String path, [Map<String, dynamic>? body]) =>
      send('PUT', path, body: body);

  /// Sent as POST: the production host (LiteSpeed + mod_security) can turn
  /// PATCH/PUT/DELETE away before PHP runs, so the backend reads the real
  /// verb from `X-HTTP-Method-Override`.
  Future<dynamic> patch(String path, [Map<String, dynamic>? body]) =>
      send('PATCH', path, body: body);

  /// Sent as POST with `X-HTTP-Method-Override`, like [patch].
  Future<dynamic> delete(String path) => send('DELETE', path);

  /// A multipart POST, for uploads. [files] maps a field name to the file.
  Future<dynamic> postMultipart(
    String path, {
    Map<String, String> fields = const {},
    Map<String, ApiUpload> files = const {},
  }) {
    // Built fresh for each attempt: a request can only be sent once.
    return _sendRequest(() => http.MultipartRequest('POST', _uri(path))
      ..fields.addAll(fields)
      ..files.addAll([
        for (final e in files.entries)
          http.MultipartFile.fromBytes(e.key, e.value.bytes,
              filename: e.value.filename),
      ]));
  }

  /// The full link to a file the backend stored, e.g.
  /// `/storage/uploads/receipts/x.jpg`. Absolute links pass through.
  static String fileUrl(String path) => path.startsWith('http')
      ? path
      : '${ApiConfig.normalizedBaseUrl}/${path.replaceFirst(RegExp(r'^/+'), '')}';

  Uri _uri(String path, [Map<String, String>? query]) =>
      Uri.parse('${ApiConfig.normalizedBaseUrl}$path')
          .replace(queryParameters: query);

  /// Sends one JSON request.
  ///
  /// - [authenticated]: false sends no session token, for the sign-in
  ///   routes (a wrong password there is a 401 that must not be read as an
  ///   expired session).
  /// - [renewSession]: false returns a 401 to the caller as is, without
  ///   renewing the session or signing out (used by sign-out itself).
  Future<dynamic> send(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, dynamic>? body,
    bool authenticated = true,
    bool renewSession = true,
  }) {
    final tunnelled = const {'PATCH', 'PUT', 'DELETE'}.contains(method);
    http.BaseRequest build() {
      final request =
          http.Request(tunnelled ? 'POST' : method, _uri(path, query))
            ..headers.addAll({
              if (body != null) 'Content-Type': 'application/json',
              if (tunnelled) 'X-HTTP-Method-Override': method,
            });
      if (body != null) request.body = jsonEncode(body);
      return request;
    }

    return _sendRequest(build,
        authenticated: authenticated, renewSession: renewSession);
  }

  /// Sends the request [build] makes. If the session has timed out on the
  /// server (401), renews it through [onSessionExpired] and sends a fresh
  /// copy once more. The server checks the token before doing anything, so
  /// repeating a rejected POST is safe.
  Future<dynamic> _sendRequest(
    http.BaseRequest Function() build, {
    bool authenticated = true,
    bool renewSession = true,
  }) async {
    var retried = false;
    while (true) {
      final request = build();
      final sentToken = authenticated ? token : null;
      request.headers.addAll({
        'Accept': 'application/json',
        if (sentToken != null) 'Authorization': 'Bearer $sentToken',
        if (sentToken != null && request.method != 'GET' && csrfToken != null)
          'X-CSRF-Token': csrfToken!,
      });

      final res = await _transmit(request);

      Map<String, dynamic>? json;
      try {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map<String, dynamic>) json = decoded;
      } catch (_) {
        // Not JSON (a proxy or PHP error page); handled below.
      }

      if (res.statusCode >= 200 &&
          res.statusCode < 300 &&
          json?['success'] == true) {
        return json!['data'];
      }

      final error = _errorFrom(res.statusCode, json);
      if (!error.isUnauthorized || sentToken == null || !renewSession) {
        throw error;
      }
      // Signed out while this request was on its way: nothing to renew.
      if (token == null) throw error;

      if (!retried) {
        retried = true;
        // Another request already renewed the session: just send again.
        if (token != sentToken) continue;
        final renew = onSessionExpired;
        // Throws (and keeps the session) when the server can't be reached.
        if (renew != null && await renew()) continue;
      }
      onUnauthorized?.call();
      throw error;
    }
  }

  Future<http.Response> _transmit(http.BaseRequest request) async {
    try {
      return await http.Response.fromStream(await request.send())
          .timeout(_timeout);
    } on TimeoutException {
      throw const ApiException(
          'The server is taking too long to respond. Please try again.');
    } catch (_) {
      throw const ApiException(
          'Could not reach the server. Check your internet connection.');
    }
  }

  static ApiException _errorFrom(int status, Map<String, dynamic>? json) {
    final errors = <String, List<String>>{};
    final raw = json?['errors'];
    if (raw is Map) {
      raw.forEach((key, value) {
        final list = value is List ? value : [value];
        errors['$key'] = [for (final v in list) '$v'];
      });
    }

    var message = (json?['message'] as String?)?.trim() ?? '';
    // "Validation failed." says nothing useful on its own; show the first
    // field message instead.
    if ((message.isEmpty || message == 'Validation failed.') &&
        errors.isNotEmpty &&
        errors.values.first.isNotEmpty) {
      message = errors.values.first.first;
    }
    if (message.isEmpty && json == null && status >= 200 && status < 300) {
      message = 'The server sent a response the app could not read.';
    }
    if (message.isEmpty) {
      message = status >= 500
          ? 'The server ran into a problem. Please try again later.'
          : 'Something went wrong (error $status). Please try again.';
    }
    return ApiException(message, statusCode: status, errors: errors);
  }
}
