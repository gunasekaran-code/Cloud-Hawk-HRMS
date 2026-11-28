/// Kind of letter, as the backend's `hr_letters.type` enum.
enum HrLetterType {
  offer('Offer Letter'),
  appointment('Appointment Letter'),
  experience('Experience Certificate'),
  relieving('Relieving Letter'),
  salaryCertificate('Salary Certificate'),
  warning('Warning Letter'),
  custom('HR Letter');

  const HrLetterType(this.label);
  final String label;

  /// The backend's value, e.g. `salary_certificate`; unknown values read as
  /// [custom].
  static HrLetterType fromApi(Object? value) => switch (value) {
        'offer' => HrLetterType.offer,
        'appointment' => HrLetterType.appointment,
        'experience' => HrLetterType.experience,
        'relieving' => HrLetterType.relieving,
        'salary_certificate' => HrLetterType.salaryCertificate,
        'warning' => HrLetterType.warning,
        _ => HrLetterType.custom,
      };
}

/// Where a letter is in approval. HR/Admin letters start [pending] until a
/// Company Admin approves and signs them; Company Admins issue [approved]
/// letters directly.
enum HrLetterStatus {
  pending('Pending'),
  approved('Approved'),
  rejected('Rejected');

  const HrLetterStatus(this.label);
  final String label;

  static HrLetterStatus fromApi(Object? value) => switch (value) {
        'approved' => HrLetterStatus.approved,
        'rejected' => HrLetterStatus.rejected,
        _ => HrLetterStatus.pending,
      };
}

/// One `hr_letters` row from `GET /hr-letters`, with the employee, issuer
/// and approver names the backend joins in.
class HrLetter {
  final int id;
  final HrLetterType type;
  final String? referenceNo;
  final String? subject;

  /// Plain text with `\n` line breaks, as HR wrote or generated it.
  final String body;
  final HrLetterStatus status;

  /// The letter's date (`issued_at`), else when it was created.
  final DateTime? issuedOn;
  final DateTime? createdAt;

  final String? employeeName;
  final String? employeeCode;
  final String? issuedByName;

  final DateTime? approvedAt;
  final String? approvedByName;
  final String? approvedByRole;

  /// Signer's name stamped at approval.
  final String? signature;

  /// Stored path of the signer's signature image, e.g.
  /// `/storage/uploads/signatures/x.png`.
  final String? signatureImage;

  /// Tamper-evident verification code stamped at approval.
  final String? signatureHash;

  /// Why a Company Admin rejected it.
  final String? reviewNote;

  const HrLetter({
    required this.id,
    required this.type,
    required this.body,
    required this.status,
    this.referenceNo,
    this.subject,
    this.issuedOn,
    this.createdAt,
    this.employeeName,
    this.employeeCode,
    this.issuedByName,
    this.approvedAt,
    this.approvedByName,
    this.approvedByRole,
    this.signature,
    this.signatureImage,
    this.signatureHash,
    this.reviewNote,
  });

  /// The subject when HR gave one, else the type's name.
  String get title => subject ?? type.label;

  bool get isSigned => status == HrLetterStatus.approved && signature != null;

  factory HrLetter.fromJson(Map<String, dynamic> json) {
    return HrLetter(
      id: _int(json['id']),
      type: HrLetterType.fromApi(json['type']),
      referenceNo: _text(json['reference_no']),
      subject: _text(json['subject']),
      body: '${json['body'] ?? ''}'.replaceAll('\r\n', '\n').trim(),
      status: HrLetterStatus.fromApi(json['status']),
      issuedOn: _date(json['issued_at']) ?? _date(json['created_at']),
      createdAt: _date(json['created_at']),
      employeeName: _text(json['employee']),
      employeeCode: _text(json['employee_code']),
      issuedByName: _text(json['issued_by_name']),
      approvedAt: _date(json['approved_at']),
      approvedByName: _text(json['approved_by_name']),
      approvedByRole: _text(json['approved_by_role']),
      signature: _text(json['signature']),
      signatureImage: _text(json['signature_image']),
      signatureHash: _text(json['signature_hash']),
      reviewNote: _text(json['review_note']),
    );
  }

  static int _int(Object? value) =>
      (value is num ? value : num.tryParse('$value') ?? 0).round();

  static String? _text(Object? value) {
    final text = value?.toString().trim();
    return text == null || text.isEmpty ? null : text;
  }

  /// "2026-11-04" or "2026-11-04 10:00:00", in the server's time.
  static DateTime? _date(Object? value) {
    final text = _text(value);
    if (text == null) return null;
    return DateTime.tryParse(text.replaceFirst(' ', 'T'));
  }
}
