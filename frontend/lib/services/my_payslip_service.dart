import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/my_payslip_model.dart';
import 'api_client.dart';
import 'auth_service.dart';

/// Loads the signed-in employee's payslip from `GET /payroll`.
class MyPayslipService {
  MyPayslipService({ApiClient? api}) : _api = api ?? ApiClient.instance;

  final ApiClient _api;

  Future<MyPayslip> load(DateTime month) async {
    final period = '${month.year.toString().padLeft(4, '0')}-'
        '${month.month.toString().padLeft(2, '0')}';
    final currentUserId = AuthService.instance.user.value?.id;
    final payload = _map(await _api.get(
      '/payroll',
      query: {
        'month': period,
        if (currentUserId != null) 'user_id': '$currentUserId',
      },
    ));
    final rows = _list(payload['payroll']);

    final Map<String, dynamic>? row;
    if (currentUserId != null) {
      final matches =
          rows.where((item) => _int(item['user_id']) == currentUserId);
      row = matches.isEmpty ? null : matches.first;
    } else {
      row = rows.length == 1 ? rows.single : null;
    }

    if (row == null) {
      throw const ApiException(
        'No payslip was returned for your account and the selected month.',
        statusCode: 404,
      );
    }
    return MyPayslip.fromJson(row);
  }

  /// Fetches the selected payroll month and downloads/shares it as a PDF.
  ///
  /// The backend exposes payslips as JSON, not as a PDF file. The document is
  /// generated here from the latest payroll response without backend changes.
  Future<Uint8List> generatePdf(DateTime month) async {
    final payslip = await load(month);
    final document = pw.Document();
    final monthLabel = DateFormat('MMMM yyyy').format(payslip.month);

    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (_) => [
          pw.Text(
            'PAYSLIP',
            style: pw.TextStyle(
              fontSize: 24,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.blueGrey900,
            ),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            'Pay period: $monthLabel',
            style: const pw.TextStyle(fontSize: 12),
          ),
          pw.SizedBox(height: 18),
          _pdfSection('Employee details', [
            ('Employee', payslip.employeeName ?? '-'),
            ('Employee code', payslip.employeeCode ?? '-'),
            ('Department', payslip.department ?? '-'),
            ('Designation', payslip.designation ?? '-'),
            (
              'Joined',
              payslip.joiningDate == null
                  ? '-'
                  : DateFormat('dd MMM yyyy').format(payslip.joiningDate!),
            ),
          ]),
          if (payslip.isProvisional) ...[
            pw.SizedBox(height: 12),
            pw.Container(
              padding: const pw.EdgeInsets.all(10),
              color: PdfColors.amber50,
              child: pw.Text(
                'PROVISIONAL - Attendance counted through '
                '${payslip.countedUpTo == null ? '-' : DateFormat('dd MMM yyyy').format(payslip.countedUpTo!)}. '
                '${payslip.remainingDays} working days remain.',
                style: const pw.TextStyle(fontSize: 10),
              ),
            ),
          ],
          pw.SizedBox(height: 16),
          _pdfSection('Attendance summary', [
            ('Working days', '${payslip.workingDays}'),
            ('Paid days', _days(payslip.paidDays)),
            ('Present', '${payslip.present}'),
            ('Half days', _days(payslip.halfDays)),
            ('Paid leave', _days(payslip.paidLeave)),
            ('Absent (LOP)', '${payslip.absent}'),
            ('Late', '${payslip.late}'),
            ('Overtime', '${_days(payslip.overtimeHours)} hours'),
          ]),
          pw.SizedBox(height: 16),
          _pdfSection('Earnings', [
            ('Monthly salary', _amount(payslip.monthlySalary)),
            ('Additional earnings', _amount(payslip.additionalEarnings)),
            ('Overtime incentive', _amount(payslip.overtimeIncentive)),
            ('Total earnings', _amount(payslip.totalEarnings)),
          ]),
          pw.SizedBox(height: 16),
          _pdfSection('Deductions', [
            ('LOP days', _days(payslip.lopDays)),
            ('Loss of pay', _amount(payslip.lopDeductions)),
            ('Other deductions', _amount(payslip.otherDeductions)),
            ('Total deductions', _amount(payslip.deductions)),
          ]),
          pw.SizedBox(height: 18),
          pw.Container(
            padding: const pw.EdgeInsets.all(14),
            color: PdfColors.green50,
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'NET PAY',
                  style: pw.TextStyle(
                    fontSize: 16,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.green900,
                  ),
                ),
                pw.Text(
                  _amount(payslip.netPay),
                  style: pw.TextStyle(
                    fontSize: 16,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.green900,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return document.save();
  }

  Future<bool> downloadPdf(DateTime month) async {
    final bytes = await generatePdf(month);
    final period = '${month.year}-'
        '${month.month.toString().padLeft(2, '0')}';
    return Printing.sharePdf(
      bytes: bytes,
      filename: 'payslip-$period.pdf',
      subject: 'Payslip - ${DateFormat('MMMM yyyy').format(month)}',
    );
  }

  static pw.Widget _pdfSection(String title, List<(String, String)> rows) =>
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            title,
            style: pw.TextStyle(
              fontSize: 13,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.blueGrey800,
            ),
          ),
          pw.SizedBox(height: 6),
          pw.Table(
            border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
            columnWidths: const {
              0: pw.FlexColumnWidth(2),
              1: pw.FlexColumnWidth(1),
            },
            children: [
              for (final (label, value) in rows)
                pw.TableRow(
                  children: [
                    _pdfCell(label),
                    _pdfCell(value, align: pw.TextAlign.right),
                  ],
                ),
            ],
          ),
        ],
      );

  static pw.Widget _pdfCell(String value, {pw.TextAlign? align}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: pw.Text(value,
            textAlign: align, style: const pw.TextStyle(fontSize: 10)),
      );

  static String _amount(double value) =>
      'INR ${NumberFormat('#,##0.00', 'en_IN').format(value)}';

  static String _days(double value) => value == value.roundToDouble()
      ? '${value.toInt()}'
      : value.toStringAsFixed(1);

  static Map<String, dynamic> _map(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : const {};

  static List<Map<String, dynamic>> _list(Object? value) => value is List
      ? [
          for (final item in value)
            if (item is Map) Map<String, dynamic>.from(item)
        ]
      : const [];

  static int _int(Object? value) =>
      (value is num ? value : num.tryParse('$value') ?? 0).round();
}
