import 'package:flutter/material.dart';
import '../../routes/app_routes.dart';
import '../../services/auth_service.dart';
import '../../services/captcha_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/responsive.dart';
import 'auth_layout.dart';
import 'register_screen.dart';
import 'forgot_password_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _passwordController = TextEditingController();
  final _emailController = TextEditingController();
  bool _obscure = true;
  bool _loading = false;
  String? _error;

  // reCAPTCHA (Android only), run from the check under the password.
  _CaptchaState _captcha = _CaptchaState.idle;
  String? _captchaToken;

  @override
  void dispose() {
    _passwordController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (CaptchaService.isAvailable && _captcha != _CaptchaState.verified) {
      setState(() => _error = 'Please confirm you\'re not a robot.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    // Tokens are single-use and expire after two minutes, so every attempt
    // gets a fresh one (a retry after a wrong password, or a late tap).
    if (CaptchaService.isAvailable && !await _verifyCaptcha()) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = "Couldn't verify you're not a robot. Please try again.";
        });
      }
      return;
    }
    try {
      await AuthService.instance.login(
        email: _emailController.text,
        password: _passwordController.text,
        captchaToken: _captchaToken,
      );
      if (!mounted) return;
      Navigator.of(context).pushNamedAndRemoveUntil(
        AppRoutes.dashboard,
        (route) => false,
      );
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } catch (_) {
      setState(() => _error = 'Something went wrong. Please try again.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Gets a reCAPTCHA token for this sign-in and shows the result in the
  /// check under the password. Returns whether it worked.
  Future<bool> _verifyCaptcha() async {
    setState(() => _captcha = _CaptchaState.checking);
    try {
      final token = await CaptchaService.generateLoginToken();

      debugPrint('CAPTCHA token generated successfully');
      if (mounted) {
        setState(() {
          _captcha = _CaptchaState.verified;
          _captchaToken = token;
          if (_error == 'Please confirm you\'re not a robot.') _error = null;
        });
      }
      return true;
    } catch (e) {
      debugPrint('CAPTCHA error: $e');
      if (mounted) setState(() => _captcha = _CaptchaState.failed);
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    // Login reads like a native iPhone screen on iOS/macOS — San Francisco
    // instead of the app's usual brand font. No-op on every other platform.
    return AppTheme.withAppleFont(
      context,
      AuthLayout(
        cardMaxWidth: 440,
        child: AutofillGroup(child: _buildForm(context)),
      ),
    );
  }

  Widget _buildForm(BuildContext context) {
    return Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The desktop brand panel already shows the logo.
          if (!context.isDesktop) ...[
            const Center(child: AuthBrandLogo()),
            const SizedBox(height: 20),
          ],
          const AuthHeader(
            title: 'Welcome Back',
            subtitle: 'Sign in to continue',
          ),
          const SizedBox(height: 32),

          if (_error != null) ...[
            AuthErrorBanner(message: _error!),
            const SizedBox(height: 20),
          ],

          AuthTextField(
            controller: _emailController,
            hintText: 'Email',
            icon: Icons.mail_outline_rounded,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.email],
            validator: (v) {
              final value = (v ?? '').trim();
              if (value.isEmpty) return 'Email is required';
              if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value)) {
                return 'Enter a valid email';
              }
              return null;
            },
          ),
          const SizedBox(height: 16),

          AuthTextField(
            controller: _passwordController,
            hintText: 'Password',
            icon: Icons.lock_outline_rounded,
            obscureText: _obscure,
            onToggleVisibility: () => setState(() => _obscure = !_obscure),
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.password],
            validator: (v) =>
                (v == null || v.isEmpty) ? 'Password is required' : null,
            onFieldSubmitted: (_) => _loading ? null : _submit(),
          ),
          if (CaptchaService.isAvailable) ...[
            const SizedBox(height: 16),
            _CaptchaCheck(
              state: _captcha,
              onTap: _loading ||
                      _captcha == _CaptchaState.checking ||
                      _captcha == _CaptchaState.verified
                  ? null
                  : _verifyCaptcha,
            ),
          ],
          const SizedBox(height: 12),

          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _loading
                  ? null
                  : () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const ForgotPasswordScreen(),
                        ),
                      ),
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text(
                'Forgot password?',
                style: TextStyle(
                  color: AppColors.ink700,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          const SizedBox(height: 28),

          AuthPrimaryButton(
            label: 'LOGIN',
            loading: _loading,
            onPressed: _submit,
          ),
          const SizedBox(height: 24),

          AuthFooterLink(
            prompt: "Don't have an account? ",
            action: 'Register',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const RegisterScreen()),
            ),
          ),
        ],
      ),
    );
  }
}

enum _CaptchaState { idle, checking, verified, failed }

/// "I'm not a robot" row under the password, shaped like the fields above
/// it. Tapping runs the invisible reCAPTCHA Enterprise check; the "Protected
/// by reCAPTCHA" notice Google asks for sits on the right.
class _CaptchaCheck extends StatelessWidget {
  const _CaptchaCheck({required this.state, required this.onTap});

  final _CaptchaState state;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final failed = state == _CaptchaState.failed;
    final label = switch (state) {
      _CaptchaState.idle => "I'm not a robot",
      _CaptchaState.checking => 'Verifying…',
      _CaptchaState.verified => 'Verified',
      _CaptchaState.failed => "Couldn't verify. Tap to retry",
    };
    final box = switch (state) {
      _CaptchaState.checking => const SizedBox(
          width: 22,
          height: 22,
          child: Padding(
            padding: EdgeInsets.all(2),
            child: CircularProgressIndicator(
              strokeWidth: 2.2,
              color: AppColors.ink600,
            ),
          ),
        ),
      _CaptchaState.verified => const Icon(
          Icons.check_circle_rounded,
          color: AppColors.kSuccess,
          size: 24,
        ),
      _ => Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: failed ? AppColors.kDanger : AppColors.ink300,
              width: 1.6,
            ),
          ),
        ),
    };

    return Semantics(
      button: onTap != null,
      checked: state == _CaptchaState.verified,
      label: label,
      child: Material(
        color: Colors.white.withValues(alpha: 0.85),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: failed
                ? AppColors.kDanger
                : Colors.black.withValues(alpha: 0.04),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Row(
              children: [
                SizedBox(width: 24, child: Center(child: box)),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 2,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: failed ? AppColors.kDanger : AppColors.kTextDark,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.verified_user_outlined,
                      size: 20,
                      color: AppColors.ink600.withValues(alpha: 0.85),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'reCAPTCHA',
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.kTextMuted.withValues(alpha: 0.85),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
