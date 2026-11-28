import 'package:flutter/foundation.dart';
import 'package:recaptcha_enterprise_flutter/recaptcha_enterprise_flutter.dart';
import '../config/captcha_config.dart';

/// reCAPTCHA Enterprise for the login screen. It runs invisibly (a score,
/// no puzzle), and only on Android: the plugin has no web or desktop
/// implementation, and there's no iOS site key yet.
class CaptchaService {
  static RecaptchaClient? _client;

  /// Whether this platform can produce tokens at all.
  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Ready to produce tokens.
  static bool get isAvailable => _client != null;

  /// Called once at startup. Never throws: if reCAPTCHA can't start, the app
  /// still opens and login goes ahead without a token.
  static Future<void> initialize() async {
    if (!isSupported) return;
    try {
      _client = await Recaptcha.fetchClient(CaptchaConfig.androidSiteKey);
    } catch (e) {
      debugPrint('CAPTCHA init failed: $e');
    }
  }

  static Future<String> generateLoginToken() async {
    if (_client == null) {
      throw Exception('CAPTCHA is not initialized');
    }

    return await _client!.execute(
      RecaptchaAction.LOGIN(),
    );
  }
}
