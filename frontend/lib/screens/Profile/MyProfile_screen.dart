import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../models/my_profile_model.dart';
import '../../routes/app_routes.dart';
import '../../services/api_client.dart';
import '../../services/auth_service.dart';
import '../../services/face_engine.dart';
import '../../services/my_profile_service.dart';
import '../../services/shell_session.dart';
import '../../theme/app_theme.dart';
import '../../theme/confirm_dialog.dart';
import '../../theme/glass_toast.dart';
import '../../utils/formatters.dart';
import '../../utils/responsive.dart';
import '../../widgets/accent_card.dart';
import '../../widgets/app_loader.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/app_upload.dart';
import '../../widgets/face_enrollment_sheet.dart';
import '../../widgets/section_card.dart';
import '../../widgets/status_badge.dart';
import '../../widgets/user_avatar.dart';

// ---------------------------------------------------------------------------
// MAIN SCREEN
// ---------------------------------------------------------------------------

class MyProfileScreen extends StatefulWidget {
  const MyProfileScreen({super.key});

  @override
  State<MyProfileScreen> createState() => _MyProfileScreenState();
}

class _MyProfileScreenState extends State<MyProfileScreen> {
  static const double _gap = 16;
  final MyProfileService _profileService = MyProfileService();

  // Edit Profile Form State
  final _profileFormKey = GlobalKey<FormState>();
  late TextEditingController _nameCtrl;
  late TextEditingController _phoneCtrl;
  late TextEditingController _addressCtrl;
  XFile? _selectedPhoto;

  /// The picked photo as a data URI, shown in the avatar before saving.
  String? _selectedPhotoUri;
  bool _savingProfile = false;
  bool _faceWorking = false;
  MyProfile? _profile;
  bool _loadingProfile = true;

  // Password Form State
  final _passwordFormKey = GlobalKey<FormState>();
  final _currentPwdCtrl = TextEditingController();
  final _newPwdCtrl = TextEditingController();
  final _confirmPwdCtrl = TextEditingController();
  final bool _updatingPassword = false;

  // Password Visibility
  bool _showCurrentPwd = false;
  bool _showNewPwd = false;
  bool _showConfirmPwd = false;

  String get _displayName {
    final typed = _nameCtrl.text.trim();
    return typed.isNotEmpty
        ? typed
        : (_profile?.fullName ?? ShellSession.user.value?.name ?? 'User');
  }

  String get _roleLabel =>
      _profile?.designation ?? ShellSession.user.value?.roleLabel ?? 'Employee';
  String? get _avatarUri =>
      _selectedPhotoUri ??
      (_profile?.profilePhoto == null
          ? ShellSession.user.value?.avatarUrl
          : ApiClient.fileUrl(_profile!.profilePhoto!));
  bool get _faceEnrolled => _profile?.faceEnrolled ?? false;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController();
    _phoneCtrl = TextEditingController();
    _addressCtrl = TextEditingController();
    _loadProfile();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    _currentPwdCtrl.dispose();
    _newPwdCtrl.dispose();
    _confirmPwdCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    try {
      final profile = await _profileService.load();
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _nameCtrl.text = profile.fullName;
        _phoneCtrl.text = profile.phone ?? '';
        _addressCtrl.text = profile.address ?? '';
        _loadingProfile = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _loadingProfile = false);
      ToastService.show(
          title: 'Couldn’t load profile',
          message: error.message,
          type: ToastType.error);
    } catch (_) {
      if (mounted) setState(() => _loadingProfile = false);
    }
  }

  Future<void> _pickProfilePhoto() async {
    final file = await AppUpload.showImagePickerModal(
      context,
      title: 'Update Profile Picture',
      successMessage: null,
      circleCrop: true, // Use circular crop for profile photo
    );
    if (file == null) return;

    final bytes = await file.readAsBytes();
    if (!mounted) return;
    setState(() {
      _selectedPhoto = file;
      _selectedPhotoUri =
          'data:${file.mimeType ?? 'image/png'};base64,${base64Encode(bytes)}';
    });
  }

  void _clearPhoto() {
    setState(() {
      _selectedPhoto = null;
      _selectedPhotoUri = null;
    });
  }

  Future<void> _saveProfile() async {
    if (!_profileFormKey.currentState!.validate()) return;
    setState(() => _savingProfile = true);
    try {
      final photo =
          _selectedPhoto == null ? null : await _selectedPhoto!.readAsBytes();
      final profile = await _profileService.update(
        fullName: _nameCtrl.text,
        phone: _phoneCtrl.text,
        address: _addressCtrl.text,
        profilePhoto: photo,
        imageMimeType: _selectedPhoto?.mimeType ?? 'image/jpeg',
      );
      // Keep the app bar and drawer in sync with the server-backed profile.
      await AuthService.instance.refresh();
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _selectedPhoto = null;
        _selectedPhotoUri = null;
      });
      ToastService.show(
          title: 'Profile Updated',
          message: 'Your details have been saved.',
          type: ToastType.success);
    } on ApiException catch (error) {
      if (mounted) {
        ToastService.show(
            title: 'Couldn’t save profile',
            message: error.message,
            type: ToastType.error);
      }
    } finally {
      if (mounted) setState(() => _savingProfile = false);
    }
  }

  Future<void> _updatePassword() async {
    if (!_passwordFormKey.currentState!.validate()) return;
    ToastService.show(
      title: 'Password update unavailable',
      message:
          'The current API does not provide a profile password-update endpoint.',
      type: ToastType.info,
    );
  }

  Future<void> _removeFace() async {
    final confirm = await AppConfirmDialog.show(
      context: context,
      title: 'Remove face data?',
      message:
          'You will need to enroll again before your next selfie check-in.',
      confirmLabel: 'Remove',
    );
    if (confirm != true || !mounted) return;

    setState(() => _faceWorking = true);
    try {
      await _profileService.removeFace();
      if (!mounted) return;
      setState(() => _profile = _profile?.copyWith(faceEnrolled: false));
      ToastService.show(
          title: 'Face Removed',
          message: 'Your face enrollment was deleted.',
          type: ToastType.success);
    } on ApiException catch (error) {
      if (mounted) {
        ToastService.show(
            title: 'Couldn’t remove face',
            message: error.message,
            type: ToastType.error);
      }
    } on Exception catch (error) {
      if (mounted) {
        ToastService.show(
          title: 'Couldn’t remove face',
          message: error.toString(),
          type: ToastType.error,
        );
      }
    } finally {
      if (mounted) setState(() => _faceWorking = false);
    }
  }

  /// Works out the face descriptor from the photo on this device (the
  /// same face-api.js model the attendance check uses) and saves it with
  /// `POST /profile/face`. Check-in selfies are compared against it.
  Future<void> _enrollFace() async {
    final capture = await FaceEnrollmentSheet.show(context);
    if (capture == null || !mounted) return;

    setState(() => _faceWorking = true);
    try {
      final descriptor = await FaceEngine.instance.describe(capture.bytes);
      if (descriptor == null) {
        ToastService.show(
          title: 'No face found',
          message: 'Look straight at the camera in good light and try again.',
          type: ToastType.error,
        );
        return;
      }
      await _profileService.enrollFace(descriptor);
      if (!mounted) return;
      setState(() => _profile = _profile?.copyWith(
            faceEnrolled: true,
            faceDescriptor: descriptor,
          ));
      ToastService.show(
        title: 'Face Enrolled',
        message: 'Your face will be verified at each check-in.',
        type: ToastType.success,
      );
    } on ApiException catch (error) {
      ToastService.show(
        title: 'Couldn’t enroll face',
        message: error.message,
        type: ToastType.error,
      );
    } on FaceEngineException catch (error) {
      ToastService.show(
        title: 'Couldn’t enroll face',
        message: error.message,
        type: ToastType.error,
      );
    } finally {
      if (mounted) setState(() => _faceWorking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final gutter =
        responsiveValue<double>(context, mobile: 12, tablet: 20, desktop: 24);

    return AppShell(
      currentRoute: AppRoutes.profile,
      title: 'My Profile',
      titleWidget: const AppLogo(),
      body: _loadingProfile
          ? const AppLoader(message: 'Loading your profile…')
          : ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 28 + context.navBarClearance),
              children: [
                const _PageTitle(
                    title: 'My Profile', subtitle: 'Your account & security'),
                const SizedBox(height: _gap + 8),
                LayoutBuilder(builder: (context, constraints) {
                  final leftColumn = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildProfileInfoCard(context),
                      const SizedBox(height: _gap),
                      _buildFaceVerificationCard(context),
                    ],
                  );

                  final rightColumn = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildEditProfileCard(context),
                      const SizedBox(height: _gap),
                      _buildChangePasswordCard(context),
                    ],
                  );

                  if (constraints.maxWidth < 900) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        leftColumn,
                        const SizedBox(height: _gap),
                        rightColumn
                      ],
                    );
                  }

                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 4, child: leftColumn),
                      const SizedBox(width: _gap),
                      Expanded(flex: 7, child: rightColumn),
                    ],
                  );
                }),
              ],
            ),
    );
  }

  // ---------------------------------------------------------------------------
  // LEFT COLUMN WIDGETS
  // ---------------------------------------------------------------------------

  Widget _buildProfileInfoCard(BuildContext context) {
    final dark = context.isDarkMode;

    return AccentCard(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Avatar & Name
          Center(
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                UserAvatar(
                  name: _displayName,
                  avatarUrl: _avatarUri,
                  radius: 44,
                  backgroundColor: dark ? AppColors.ink700 : AppColors.ink100,
                  textStyle: TextStyle(
                    fontFamily: AppTypography.heading,
                    fontSize: context.typography.headingSize(28),
                    fontWeight: FontWeight.w800,
                    color: dark ? AppColors.ink100 : AppColors.ink600,
                  ),
                ),
                if (_faceEnrolled)
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Tooltip(
                      message: 'Face verified',
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: AppColors.emerald,
                          shape: BoxShape.circle,
                          border: Border.all(
                              color: dark ? AppColors.ink900 : Colors.white,
                              width: 2),
                        ),
                        child: const Icon(Icons.check_rounded,
                            size: 14, color: Colors.white),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            _displayName,
            textAlign: TextAlign.center,
            style: TextStyle(
                fontFamily: AppTypography.heading,
                fontSize: context.typography.headingSize(18),
                fontWeight: FontWeight.w800,
                color: context.textStrong),
          ),
          const SizedBox(height: 2),
          Text(
            _roleLabel,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: context.textSubtle),
          ),
          const SizedBox(height: 16),
          Divider(height: 1, color: context.hairline),
          const SizedBox(height: 8),

          // Details
          _buildDetailRow(context, Icons.badge_outlined, 'Employee ID',
              _profile?.employeeCode ?? '—'),
          _buildDetailRow(context, Icons.mail_outline_rounded, 'Email',
              _profile?.email ?? '—'),
          _buildDetailRow(context, Icons.apartment_rounded, 'Department',
              _profile?.department ?? '—'),
          _buildDetailRow(context, Icons.work_outline_rounded, 'Designation',
              _profile?.designation ?? '—'),
          _buildDetailRow(
              context,
              Icons.event_outlined,
              'Joined',
              _profile?.joiningDate == null
                  ? '—'
                  : formatDate(_profile!.joiningDate!)),
        ],
      ),
    );
  }

  Widget _buildDetailRow(
      BuildContext context, IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: context.textSubtle),
          const SizedBox(width: 10),
          SizedBox(
            width: 96,
            child: Text(label,
                style: TextStyle(fontSize: 13, color: context.textSubtle)),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: context.textStrong),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFaceVerificationCard(BuildContext context) {
    return SectionCard(
      title: 'Face Verification',
      icon: Icons.face_retouching_natural_rounded,
      trailing: StatusBadge(
        label: _faceEnrolled ? 'Enrolled' : 'Not enrolled',
        tone: _faceEnrolled ? BadgeTone.success : BadgeTone.warning,
        solid: true,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _faceEnrolled
                ? 'Enroll your face once. At check-in, your live selfie is matched against it.'
                : 'Enroll your face once to use it for attendance verification.',
            style:
                TextStyle(fontSize: 13, color: context.textSubtle, height: 1.4),
          ),
          if (_faceEnrolled) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.emerald.withValues(alpha: 0.14),
                border: Border.all(
                  color: AppColors.emerald.withValues(alpha: 0.35),
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('', style: TextStyle(fontSize: 20)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Face enrolled successfully! Your face will be verified at each check-in.',
                      style: TextStyle(
                        color: context.textStrong,
                        fontSize: 15,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              OutlinedButton.icon(
                onPressed: _faceWorking ? null : _enrollFace,
                style: _outlineBtnStyle(context),
                icon: const Icon(Icons.camera_alt_outlined, size: 16),
                label: Text(_faceEnrolled ? 'Re-enroll Face' : 'Enroll Face'),
              ),
              if (_faceEnrolled)
                OutlinedButton.icon(
                  onPressed: _faceWorking ? null : _removeFace,
                  style: _outlineBtnStyle(context, color: AppColors.rose),
                  icon: const Icon(Icons.delete_outline_rounded, size: 16),
                  label: const Text('Remove'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // RIGHT COLUMN WIDGETS
  // ---------------------------------------------------------------------------

  Widget _buildEditProfileCard(BuildContext context) {
    final dark = context.isDarkMode;
    final outline = dark ? AppColors.ink700 : AppColors.ink300;

    return SectionCard(
      title: 'Edit Profile',
      icon: Icons.edit_outlined,
      child: Form(
        key: _profileFormKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Name & Phone side by side when there's room
            LayoutBuilder(builder: (context, constraints) {
              final nameField = _buildField(
                'Full Name',
                _nameCtrl,
                onChanged: (_) => setState(() {}),
              );
              final phoneField = _buildField(
                'Phone',
                _phoneCtrl,
                isPhone: true,
                validator: (v) {
                  final digits = (v ?? '').replaceAll(RegExp(r'\D'), '');
                  if (digits.isEmpty) return 'Required';
                  if (digits.length != 10) return 'Enter a 10-digit number';
                  return null;
                },
              );

              if (constraints.maxWidth < 420) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [nameField, const SizedBox(height: 12), phoneField],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: nameField),
                  const SizedBox(width: 12),
                  Expanded(child: phoneField),
                ],
              );
            }),
            const SizedBox(height: 12),

            // Address
            _buildField('Address', _addressCtrl, maxLines: 2),
            const SizedBox(height: 12),

            // Profile Photo Upload
            _fieldLabel(context, 'Profile Photo'),
            const SizedBox(height: 6),
            Material(
              color: Colors.transparent,
              shape: RoundedRectangleBorder(
                side: BorderSide(color: outline),
                borderRadius: BorderRadius.circular(10),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: _pickProfilePhoto,
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: dark ? AppColors.ink800 : AppColors.ink50,
                        border: Border(right: BorderSide(color: outline)),
                      ),
                      child: Text(
                        'Choose file',
                        style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: context.textStrong),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Text(
                          _selectedPhoto?.name ?? 'No file chosen',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            color: _selectedPhoto != null
                                ? context.textStrong
                                : context.textSubtle,
                          ),
                        ),
                      ),
                    ),
                    if (_selectedPhoto != null)
                      IconButton(
                        tooltip: 'Remove photo',
                        icon: const Icon(Icons.close_rounded, size: 18),
                        color: context.textSubtle,
                        onPressed: _clearPhoto,
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),

            // Save Button: full width on phones
            Align(
              alignment: Alignment.centerLeft,
              child: SizedBox(
                width: context.isMobile ? double.infinity : null,
                height: 46,
                child: ElevatedButton.icon(
                  onPressed: _savingProfile ? null : _saveProfile,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.ink600,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor:
                        AppColors.ink600.withValues(alpha: 0.5),
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                    elevation: 0,
                  ),
                  icon: _savingProfile
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.save_outlined, size: 18),
                  label: Text(
                    _savingProfile ? 'Saving...' : 'Save Profile',
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChangePasswordCard(BuildContext context) {
    return SectionCard(
      title: 'Change Password',
      icon: Icons.lock_outline_rounded,
      child: Form(
        key: _passwordFormKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Three across when there's room, stacked on phones
            LayoutBuilder(builder: (context, constraints) {
              final currentFld = _buildPasswordField(
                'Current',
                _currentPwdCtrl,
                _showCurrentPwd,
                (v) => setState(() => _showCurrentPwd = v),
              );
              final newFld = _buildPasswordField(
                'New',
                _newPwdCtrl,
                _showNewPwd,
                (v) => setState(() => _showNewPwd = v),
                validator: (v) {
                  if (v == null || v.isEmpty) return 'Required';
                  if (v.length < 8) return 'At least 8 characters';
                  if (v == _currentPwdCtrl.text) {
                    return 'Must differ from current';
                  }
                  return null;
                },
              );
              final confirmFld = _buildPasswordField(
                'Confirm',
                _confirmPwdCtrl,
                _showConfirmPwd,
                (v) => setState(() => _showConfirmPwd = v),
                validator: (v) {
                  if (v == null || v.isEmpty) return 'Required';
                  if (v != _newPwdCtrl.text) return 'Passwords don\'t match';
                  return null;
                },
              );

              if (constraints.maxWidth < 600) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    currentFld,
                    const SizedBox(height: 12),
                    newFld,
                    const SizedBox(height: 12),
                    confirmFld
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: currentFld),
                  const SizedBox(width: 12),
                  Expanded(child: newFld),
                  const SizedBox(width: 12),
                  Expanded(child: confirmFld),
                ],
              );
            }),
            const SizedBox(height: 20),

            Align(
              alignment: Alignment.centerLeft,
              child: SizedBox(
                width: context.isMobile ? double.infinity : null,
                height: 46,
                child: OutlinedButton.icon(
                  onPressed: _updatingPassword ? null : _updatePassword,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: context.textStrong,
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    side: BorderSide(
                        color: context.isDarkMode
                            ? AppColors.ink700
                            : AppColors.ink200,
                        width: 1.5),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: _updatingPassword
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.key_rounded, size: 18),
                  label: Text(
                    _updatingPassword ? 'Updating...' : 'Update Password',
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // HELPERS
  // ---------------------------------------------------------------------------

  Widget _fieldLabel(BuildContext context, String label) => Text(
        label,
        style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: context.textStrong),
      );

  Widget _buildField(
    String label,
    TextEditingController controller, {
    bool isPhone = false,
    int maxLines = 1,
    FormFieldValidator<String>? validator,
    ValueChanged<String>? onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _fieldLabel(context, label),
        const SizedBox(height: 6),
        TextFormField(
          controller: controller,
          maxLines: maxLines,
          onChanged: onChanged,
          keyboardType: isPhone
              ? TextInputType.phone
              : (maxLines > 1 ? TextInputType.multiline : TextInputType.text),
          textCapitalization:
              isPhone ? TextCapitalization.none : TextCapitalization.words,
          decoration: const InputDecoration(
            contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          ),
          validator: validator ??
              (v) => v == null || v.trim().isEmpty ? 'Required' : null,
        ),
      ],
    );
  }

  Widget _buildPasswordField(
    String label,
    TextEditingController controller,
    bool isVisible,
    ValueChanged<bool> onVisibilityChanged, {
    FormFieldValidator<String>? validator,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _fieldLabel(context, label),
        const SizedBox(height: 6),
        TextFormField(
          controller: controller,
          obscureText: !isVisible,
          enableSuggestions: false,
          autocorrect: false,
          decoration: InputDecoration(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            suffixIcon: IconButton(
              tooltip: isVisible ? 'Hide password' : 'Show password',
              icon: Icon(
                  isVisible
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 18),
              onPressed: () => onVisibilityChanged(!isVisible),
              color: context.textSubtle,
            ),
          ),
          validator:
              validator ?? (v) => v == null || v.isEmpty ? 'Required' : null,
        ),
      ],
    );
  }

  ButtonStyle _outlineBtnStyle(BuildContext context, {Color? color}) {
    final activeColor = color ?? context.textStrong;
    return OutlinedButton.styleFrom(
      foregroundColor: activeColor,
      side: BorderSide(
          color: context.isDarkMode ? AppColors.ink700 : AppColors.ink200,
          width: 1.2),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
    );
  }
}

// ---------------------------------------------------------------------------
// SHARED WIDGETS
// ---------------------------------------------------------------------------

class _PageTitle extends StatelessWidget {
  final String title;
  final String subtitle;
  const _PageTitle({required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontFamily: AppTypography.heading,
            fontSize: context.typography.headingSize(24),
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
            color: context.textStrong,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          subtitle,
          style: TextStyle(fontSize: 14, color: context.textSubtle),
        ),
      ],
    );
  }
}
