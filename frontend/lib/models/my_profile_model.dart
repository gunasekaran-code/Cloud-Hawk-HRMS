import 'dart:convert';

class MyProfile {
  final int id;
  final String fullName;
  final String email;
  final String? employeeCode;
  final String? phone;
  final String? address;
  final String? department;
  final String? designation;
  final DateTime? joiningDate;
  final String? profilePhoto;
  final bool faceEnrolled;
  final List<double>? faceDescriptor;

  const MyProfile({
    required this.id,
    required this.fullName,
    required this.email,
    this.employeeCode,
    this.phone,
    this.address,
    this.department,
    this.designation,
    this.joiningDate,
    this.profilePhoto,
    this.faceEnrolled = false,
    this.faceDescriptor,
  });

  factory MyProfile.fromJson(Map<String, dynamic> json) {
    String? text(String key) {
      final value = json[key]?.toString().trim();
      return value == null || value.isEmpty ? null : value;
    }

    final rawDescriptor = json['face_descriptor'];
    final decodedDescriptor =
        rawDescriptor is String ? jsonDecode(rawDescriptor) : rawDescriptor;
    final descriptor = decodedDescriptor is List
        ? decodedDescriptor
            .whereType<num>()
            .map((value) => value.toDouble())
            .toList()
        : null;
    return MyProfile(
      id: (json['id'] as num?)?.toInt() ?? 0,
      fullName: text('full_name') ?? text('email') ?? 'User',
      email: text('email') ?? '',
      employeeCode: text('employee_code'),
      phone: text('phone'),
      address: text('address'),
      department: text('department_name') ?? text('department'),
      designation: text('designation_name') ?? text('designation'),
      joiningDate: DateTime.tryParse(text('joining_date') ?? ''),
      profilePhoto: text('profile_photo'),
      faceEnrolled: json['face_enrolled'] == true,
      faceDescriptor: descriptor,
    );
  }

  MyProfile copyWith({
    String? fullName,
    String? phone,
    String? address,
    String? profilePhoto,
    bool? faceEnrolled,
    List<double>? faceDescriptor,
  }) =>
      MyProfile(
        id: id,
        fullName: fullName ?? this.fullName,
        email: email,
        employeeCode: employeeCode,
        phone: phone ?? this.phone,
        address: address ?? this.address,
        department: department,
        designation: designation,
        joiningDate: joiningDate,
        profilePhoto: profilePhoto ?? this.profilePhoto,
        faceEnrolled: faceEnrolled ?? this.faceEnrolled,
        faceDescriptor: faceDescriptor ?? this.faceDescriptor,
      );
}
