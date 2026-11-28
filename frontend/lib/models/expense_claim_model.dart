import 'dart:typed_data';

enum ClaimStatus {
  pending('Pending'),
  approved('Approved'),
  rejected('Rejected');

  const ClaimStatus(this.label);
  final String label;

  String get apiValue => name;

  static ClaimStatus fromApi(Object? value) => values.firstWhere(
        (s) => s.name == value,
        orElse: () => ClaimStatus.pending,
      );

  /// The filter label ("All", "Pending" …) as a status; null for "All".
  static ClaimStatus? fromLabel(String label) {
    for (final s in values) {
      if (s.label == label) return s;
    }
    return null;
  }
}

/// One reimbursement claim (`expense_claims` row).
class ExpenseClaim {
  final String id;
  final String title;
  final String category;
  final double amount;
  final DateTime date;

  /// Full link to the uploaded receipt (image or PDF), if any.
  final String? receiptUrl;
  final String? notes;
  final ClaimStatus status;

  /// The reviewer's note on an approval or rejection.
  final String? adminRemarks;

  const ExpenseClaim({
    required this.id,
    required this.title,
    required this.category,
    required this.amount,
    required this.date,
    this.receiptUrl,
    this.notes,
    this.status = ClaimStatus.pending,
    this.adminRemarks,
  });

  /// Only pending claims can be withdrawn.
  bool get canDelete => status == ClaimStatus.pending;

  bool get receiptIsPdf =>
      receiptUrl?.toLowerCase().endsWith('.pdf') ?? false;
}

/// The employee's claims, newest first, with the amounts the server summed.
class ExpenseClaimList {
  final List<ExpenseClaim> claims;

  /// Every claim in the current filter.
  final double totalClaimed;
  final double totalApproved;
  final double totalPending;

  const ExpenseClaimList({
    required this.claims,
    this.totalClaimed = 0,
    this.totalApproved = 0,
    this.totalPending = 0,
  });

  static const empty = ExpenseClaimList(claims: []);
}

/// What the employee fills in for a new claim.
class NewExpenseClaim {
  final String title;
  final String category;
  final double amount;
  final DateTime date;
  final String? notes;

  /// The receipt file's bytes and name, if one was attached.
  final Uint8List? receipt;
  final String? receiptName;

  const NewExpenseClaim({
    required this.title,
    required this.category,
    required this.amount,
    required this.date,
    this.notes,
    this.receipt,
    this.receiptName,
  });
}
