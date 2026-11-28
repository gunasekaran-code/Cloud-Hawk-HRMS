import 'dart:typed_data';

import 'package:cloudhawk_hrms/config/api_config.dart';
import 'package:cloudhawk_hrms/l10n/generated/app_localizations.dart';
import 'package:cloudhawk_hrms/models/expense_claim_model.dart';
import 'package:cloudhawk_hrms/screens/Requests/my_reimbursements_screen.dart';
import 'package:cloudhawk_hrms/services/api_client.dart';
import 'package:cloudhawk_hrms/services/expense_claim_service.dart';
import 'package:cloudhawk_hrms/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers `/expenses` like the backend's `data` field and records writes.
class _FakeApi implements ApiClient {
  Map<String, String>? lastQuery;
  Map<String, String>? lastFields;
  Map<String, ApiUpload>? lastFiles;
  String? deleted;

  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async {
    expect(path, '/expenses');
    lastQuery = query;
    // Shaped like ExpenseClaim::listFor.
    return {
      'data': [
        {
          'id': 5,
          'title': 'Client visit cab',
          'category': 'Travel',
          'amount': '1250.50',
          'expense_date': '2026-11-02',
          'receipt_path': '/storage/uploads/receipts/rcpt_1.pdf',
          'notes': null,
          'status': 'pending',
          'admin_remarks': null,
        },
        {
          'id': 4,
          'title': 'Team lunch',
          'category': 'Food',
          'amount': 800,
          'expense_date': '2026-10-20',
          'receipt_path': null,
          'status': 'rejected',
          'admin_remarks': 'Not a work expense',
        },
      ],
      'summary': {'total': 2050.5, 'approved': 0, 'pending': '1250.5'},
    };
  }

  @override
  Future<dynamic> postMultipart(
    String path, {
    Map<String, String> fields = const {},
    Map<String, ApiUpload> files = const {},
  }) async {
    expect(path, '/expenses');
    lastFields = fields;
    lastFiles = files;
    return {
      'id': 6,
      ...fields,
      'receipt_path': files.isEmpty ? null : '/storage/uploads/receipts/r.jpg',
      'status': 'pending',
    };
  }

  @override
  Future<dynamic> delete(String path) async => deleted = path;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('lists the signed-in user\'s own claims with the server\'s totals',
      () async {
    final api = _FakeApi();
    final list = await ApiExpenseClaimService(api: api, userId: () => 42)
        .load(status: ClaimStatus.pending);

    // Admins would otherwise get everyone's claims.
    expect(api.lastQuery, {'user_id': '42', 'status': 'pending'});
    expect(list.totalClaimed, 2050.5);
    expect(list.totalApproved, 0);
    expect(list.totalPending, 1250.5);

    final [cab, lunch] = list.claims;
    expect(cab.amount, 1250.5);
    expect(cab.date, DateTime(2026, 11, 2));
    expect(cab.receiptUrl,
        '${ApiConfig.normalizedBaseUrl}/storage/uploads/receipts/rcpt_1.pdf');
    expect(cab.receiptIsPdf, isTrue);
    expect(cab.canDelete, isTrue);

    expect(lunch.receiptUrl, isNull);
    expect(lunch.status, ClaimStatus.rejected);
    expect(lunch.adminRemarks, 'Not a work expense');
    expect(lunch.canDelete, isFalse);
  });

  test('submits as multipart with the receipt, and withdraws', () async {
    final api = _FakeApi();
    final service = ApiExpenseClaimService(api: api, userId: () => 42);

    final saved = await service.submit(NewExpenseClaim(
      title: ' Cab ',
      category: 'Travel',
      amount: 450,
      date: DateTime(2026, 11, 3),
      notes: '  ',
      receipt: Uint8List.fromList([1, 2, 3]),
      receiptName: 'cab.jpg',
    ));
    await service.delete(saved);

    expect(api.lastFields, {
      'title': 'Cab',
      'category': 'Travel',
      'amount': '450.00',
      'expense_date': '2026-11-03',
    });
    expect(api.lastFiles!['receipt']!.filename, 'cab.jpg');
    expect(api.lastFiles!['receipt']!.bytes, [1, 2, 3]);
    expect(saved.id, '6');
    expect(saved.receiptUrl, endsWith('/storage/uploads/receipts/r.jpg'));
    expect(api.deleted, '/expenses/6');
  });

  test('stored file paths become full links', () {
    expect(ApiClient.fileUrl('/storage/a.png'),
        '${ApiConfig.normalizedBaseUrl}/storage/a.png');
    expect(ApiClient.fileUrl('https://x.test/a.png'), 'https://x.test/a.png');
  });

  testWidgets('shows claims and totals, and withdraws a pending one',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final service = DemoExpenseClaimService();
    // Real time: the demo's latency would never pass on the test's fake
    // clock before the first pump.
    await tester.runAsync(() => service.submit(NewExpenseClaim(
          title: 'Client visit cab',
          category: 'Travel',
          amount: 1250,
          date: DateTime(2026, 11, 2),
        )));

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      // The desktop sidebar needs the app's strings.
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MyReimbursementsScreen(service: service),
    ));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Client visit cab'), findsOneWidget);
    expect(find.text('₹1250.00'), findsNWidgets(3)); // total, pending, row

    await tester.tap(find.text('Withdraw'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Withdraw'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Client visit cab'), findsNothing);
    expect(find.text('No claims.'), findsOneWidget);

    // Let the confirmation toast finish.
    await tester.pump(const Duration(seconds: 5));
  });
}
