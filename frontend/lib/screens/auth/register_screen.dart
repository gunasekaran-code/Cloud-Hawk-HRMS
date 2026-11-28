import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../routes/app_routes.dart';
import '../../services/auth_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/responsive.dart';
import 'auth_layout.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();

  final _companyController = TextEditingController();
  final _nameController = TextEditingController();
  final _mobileController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _companyController.dispose();
    _nameController.dispose();
    _mobileController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      // Creates the company with this person as its admin on a 7-day free
      // trial and signs them straight in.
      await AuthService.instance.register(
        companyName: _companyController.text,
        fullName: _nameController.text,
        email: _emailController.text,
        phone: _phoneForApi(),
        password: _passwordController.text,
      );
      if (!mounted) return;
      Navigator.of(context).pushNamedAndRemoveUntil(
        AppRoutes.dashboard,
        (route) => false,
      );
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = 'Something went wrong. Please try again.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Sign-ups are Indian numbers; the backend wants `+<country code>
  /// <number>`, e.g. `+91 9876543210`.
  String _phoneForApi() =>
      '+91 ${_mobileController.text.replaceAll(RegExp(r'\D'), '')}';

  @override
  Widget build(BuildContext context) {
    return AppTheme.withAppleFont(
      context,
      AuthLayout(
        // Wide enough on tablet / web for the paired fields to sit side by side.
        cardMaxWidth: 600,
        child: _buildForm(context),
      ),
    );
  }

  Widget _buildForm(BuildContext context) {
    // Tighter on phones so the whole form fits with less scrolling.
    final gap = context.isMobile ? 12.0 : 16.0;
    final sectionGap = context.isMobile ? 24.0 : 32.0;

    return Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (context.isTablet) ...[
            const Center(child: AuthBrandLogo(size: 72)),
            const SizedBox(height: 20),
          ],
          const AuthHeader(
            title: 'Create your account',
            subtitle: "You'll be the admin of your company.\nFree for 7 days.",
          ),
          SizedBox(height: sectionGap),

          if (_error != null) ...[
            AuthErrorBanner(message: _error!),
            SizedBox(height: gap + 4),
          ],

          // Side by side when there's room (tablet / web), stacked on phones.
          ResponsiveColumns(
            minChildWidth: 240,
            spacing: gap,
            children: [
              AuthTextField(
                controller: _companyController,
                // The long name is cut off on narrow phones.
                hintText: context.isMobile
                    ? 'COMPANY NAME'
                    : 'COMPANY / BUSINESS NAME',
                icon: Icons.business_rounded,
                textInputAction: TextInputAction.next,
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Company name is required'
                    : null,
              ),
              AuthTextField(
                controller: _nameController,
                hintText: 'YOUR FULL NAME',
                icon: Icons.person_outline_rounded,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.name],
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Full name is required'
                    : null,
              ),
            ],
          ),
          SizedBox(height: gap),

          AuthTextField(
            controller: _mobileController,
            hintText: 'MOBILE NUMBER',
            icon: Icons.phone_android_rounded,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.telephoneNumberNational],
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(10),
            ],
            validator: (v) {
              final digits = (v ?? '').replaceAll(RegExp(r'\D'), '');
              if (digits.isEmpty) return 'Mobile number is required';
              if (!RegExp(r'^[6-9]\d{9}$').hasMatch(digits)) {
                return 'Enter a valid 10-digit mobile number';
              }
              return null;
            },
          ),
          SizedBox(height: gap),

          AuthTextField(
            controller: _emailController,
            hintText: 'EMAIL ID',
            icon: Icons.mail_outline_rounded,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.email],
            validator: (v) {
              if (v == null || v.trim().isEmpty) return 'Email is required';
              if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v.trim())) {
                return 'Enter a valid email';
              }
              return null;
            },
          ),
          SizedBox(height: gap),

          ResponsiveColumns(
            minChildWidth: 240,
            spacing: gap,
            children: [
              AuthTextField(
                controller: _passwordController,
                hintText: 'PASSWORD',
                icon: Icons.lock_outline_rounded,
                obscureText: _obscurePassword,
                onToggleVisibility: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
                textInputAction: TextInputAction.next,
                validator: (v) => (v == null || v.length < 8)
                    ? 'Password must be at least 8 characters'
                    : null,
              ),
              AuthTextField(
                controller: _confirmPasswordController,
                hintText: 'CONFIRM PASSWORD',
                icon: Icons.lock_outline_rounded,
                obscureText: _obscureConfirmPassword,
                onToggleVisibility: () => setState(
                    () => _obscureConfirmPassword = !_obscureConfirmPassword),
                textInputAction: TextInputAction.done,
                validator: (v) {
                  if (v == null || v.isEmpty) {
                    return 'Confirm password is required';
                  }
                  if (v != _passwordController.text) {
                    return 'Passwords do not match';
                  }
                  return null;
                },
                onFieldSubmitted: (_) => _loading ? null : _submit(),
              ),
            ],
          ),
          SizedBox(height: sectionGap),

          AuthPrimaryButton(
            label: 'Create account',
            loading: _loading,
            onPressed: _submit,
            letterSpacing: 0.5,
          ),
          SizedBox(height: sectionGap - 4),

          AuthFooterLink(
            prompt: 'Already have an account? ',
            action: 'Sign in',
            onTap: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }
}
