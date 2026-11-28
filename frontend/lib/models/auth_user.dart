/// The signed-in account, as the backend's `/auth/login` and `/auth/me`
/// return it (`AuthController::publicUser`).
class AuthUser {
  final int id;
  final String? employeeCode;
  final String fullName;
  final String email;
  final String? phone;

  /// Role slug: `admin`, `hr`, `employee`, `platform_admin` …
  final String? role;
  final String? roleName;
  final String? department;
  final String? designation;
  final String? profilePhoto;
  final int? companyId;
  final String? companyName;
  final bool isManager;
  final bool mustChangePassword;

  /// The full JSON as received, so it can be cached and read back unchanged.
  final Map<String, dynamic> raw;

  const AuthUser({
    required this.id,
    required this.fullName,
    required this.email,
    this.employeeCode,
    this.phone,
    this.role,
    this.roleName,
    this.department,
    this.designation,
    this.profilePhoto,
    this.companyId,
    this.companyName,
    this.isManager = false,
    this.mustChangePassword = false,
    this.raw = const {},
  });

  factory AuthUser.fromJson(Map<String, dynamic> json) {
    String? str(String key) {
      final v = json[key];
      return v == null || '$v'.trim().isEmpty ? null : '$v';
    }

    return AuthUser(
      id: (json['id'] as num?)?.toInt() ?? 0,
      employeeCode: str('employee_code'),
      fullName: str('full_name') ?? str('email') ?? 'User',
      email: str('email') ?? '',
      phone: str('phone'),
      role: str('role'),
      roleName: str('role_name'),
      department: str('department'),
      designation: str('designation'),
      profilePhoto: str('profile_photo'),
      companyId: (json['company_id'] as num?)?.toInt(),
      companyName: str('company_name'),
      isManager: json['is_manager'] == true,
      mustChangePassword: json['must_change_password'] == true,
      raw: json,
    );
  }

  Map<String, dynamic> toJson() => raw;
}
