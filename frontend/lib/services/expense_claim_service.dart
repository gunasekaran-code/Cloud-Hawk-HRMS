import '../models/expense_claim_model.dart';
import 'api_client.dart';
import 'auth_service.dart';

/// Where the My Reimbursements page lists claims, submits new ones and
/// withdraws pending ones.
///
/// The app uses [instance]; swap in [DemoExpenseClaimService] to work on the
/// UI without the backend.
abstract class ExpenseClaimService {
  static ExpenseClaimService instance = ApiExpenseClaimService();

  /// The employee's own claims, newest first. A null [status] means every
  /// status.
  Future<ExpenseClaimList> load({ClaimStatus? status});

  /// Sends the claim (and its receipt) for approval.
  Future<ExpenseClaim> submit(NewExpenseClaim claim);

  /// Withdraws a pending claim.
  Future<void> delete(ExpenseClaim claim);
}

/// Backed by `/expenses`. New claims go as multipart so a receipt (image,
/// PDF, Word or Excel, up to 10 MB) can ride along.
class ApiExpenseClaimService implements ExpenseClaimService {
  ApiExpenseClaimService({ApiClient? api, int? Function()? userId})
      : _api = api ?? ApiClient.instance,
        _userId = userId ?? (() => AuthService.instance.user.value?.id);

  final ApiClient _api;
  final int? Function() _userId;

  @override
  Future<ExpenseClaimList> load({ClaimStatus? status}) async {
    final me = _userId();
    final data = _map(await _api.get('/expenses', query: {
      // Admins get everyone's claims unless asked for one person; this is
      // the employee's own page. Employees always get their own.
      if (me != null) 'user_id': '$me',
      if (status != null) 'status': status.apiValue,
    }));
    final summary = _map(data['summary']);
    return ExpenseClaimList(
      claims: [
        for (final c in _list(data['data']))
          if (_claim(c) case final claim?) claim,
      ],
      totalClaimed: _num(summary['total']),
      totalApproved: _num(summary['approved']),
      totalPending: _num(summary['pending']),
    );
  }

  @override
  Future<ExpenseClaim> submit(NewExpenseClaim claim) async {
    final receipt = claim.receipt;
    final notes = claim.notes?.trim() ?? '';
    final saved = _map(await _api.postMultipart(
      '/expenses',
      fields: {
        'title': claim.title.trim(),
        'category': claim.category,
        'amount': claim.amount.toStringAsFixed(2),
        'expense_date': _ymd(claim.date),
        if (notes.isNotEmpty) 'notes': notes,
      },
      files: {
        if (receipt != null)
          'receipt': ApiUpload(receipt, claim.receiptName ?? 'receipt.jpg'),
      },
    ));
    return _claim(saved) ??
        ExpenseClaim(
          id: '',
          title: claim.title.trim(),
          category: claim.category,
          amount: claim.amount,
          date: claim.date,
          notes: notes.isEmpty ? null : notes,
        );
  }

  @override
  Future<void> delete(ExpenseClaim claim) async {
    await _api.delete('/expenses/${claim.id}');
  }

  static ExpenseClaim? _claim(Map<String, dynamic> c) {
    final date = DateTime.tryParse('${c['expense_date'] ?? c['created_at'] ?? ''}');
    if (date == null) return null;
    final receipt = _text(c['receipt_path']);
    return ExpenseClaim(
      id: '${c['id']}',
      title: '${c['title'] ?? ''}',
      category: '${c['category'] ?? 'Other'}',
      amount: _num(c['amount']),
      date: DateTime(date.year, date.month, date.day),
      receiptUrl: receipt == null ? null : ApiClient.fileUrl(receipt),
      notes: _text(c['notes']),
      status: ClaimStatus.fromApi(c['status']),
      adminRemarks: _text(c['admin_remarks']),
    );
  }

  static String _ymd(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static String? _text(Object? value) {
    final s = value?.toString().trim();
    return s == null || s.isEmpty ? null : s;
  }

  static Map<String, dynamic> _map(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : const {};

  static List<Map<String, dynamic>> _list(Object? value) => value is List
      ? [for (final v in value) if (v is Map) Map<String, dynamic>.from(v)]
      : const [];

  /// MySQL decimals arrive as strings ("1250.00").
  static double _num(Object? value) =>
      (value is num ? value : num.tryParse('${value ?? ''}') ?? 0).toDouble();
}

/// Claims kept in memory, totalled like the server does.
class DemoExpenseClaimService implements ExpenseClaimService {
  static const Duration _latency = Duration(milliseconds: 350);

  final List<ExpenseClaim> _claims = [];

  @override
  Future<ExpenseClaimList> load({ClaimStatus? status}) async {
    await Future<void>.delayed(_latency);
    final matching =
        _claims.where((c) => status == null || c.status == status).toList();
    double sum(bool Function(ExpenseClaim) test) =>
        matching.where(test).fold(0, (total, c) => total + c.amount);
    return ExpenseClaimList(
      claims: matching,
      totalClaimed: sum((_) => true),
      totalApproved: sum((c) => c.status == ClaimStatus.approved),
      totalPending: sum((c) => c.status == ClaimStatus.pending),
    );
  }

  @override
  Future<ExpenseClaim> submit(NewExpenseClaim claim) async {
    await Future<void>.delayed(_latency);
    final saved = ExpenseClaim(
      id: 'demo-${_claims.length + 1}',
      title: claim.title.trim(),
      category: claim.category,
      amount: claim.amount,
      date: claim.date,
      notes: claim.notes,
    );
    _claims.insert(0, saved);
    return saved;
  }

  @override
  Future<void> delete(ExpenseClaim claim) async {
    await Future<void>.delayed(_latency);
    _claims.removeWhere((c) => c.id == claim.id);
  }
}
