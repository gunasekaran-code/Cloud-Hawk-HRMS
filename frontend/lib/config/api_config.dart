class ApiConfig {
  /// The API front controller lives in backend/public; backend/ itself
  /// answers 403 to everything.
  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://cloudgroups.in/backend/public/',
    // defaultValue: 'http://localhost:8888/backend/public/',
  );
  static String get normalizedBaseUrl => baseUrl.replaceAll(RegExp(r'/+$'), '');
}
