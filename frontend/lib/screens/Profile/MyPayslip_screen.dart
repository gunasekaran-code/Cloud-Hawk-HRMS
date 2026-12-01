import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/my_payslip_model.dart';
import '../../routes/app_routes.dart';
import '../../services/api_client.dart';
import '../../services/my_payslip_service.dart';
import '../../services/shell_session.dart';
import '../../theme/app_theme.dart';
import '../../theme/glass_toast.dart';
import '../../utils/formatters.dart';
import '../../utils/responsive.dart';
import '../../widgets/accent_card.dart';
import '../../widgets/app_loader.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/kpi_card.dart';
import '../../widgets/responsive_stat_grid.dart';

/// "Fifteen Thousand Rupees Only", in the Indian system (lakh, crore).
String _rupeesInWords(double amount) {
  const ones = [
    '',
    'One',
    'Two',
    'Three',
    'Four',
    'Five',
    'Six',
    'Seven',
    'Eight',
    'Nine',
    'Ten',
    'Eleven',
    'Twelve',
    'Thirteen',
    'Fourteen',
    'Fifteen',
    'Sixteen',
    'Seventeen',
    'Eighteen',
    'Nineteen',
  ];
  const tens = [
    '',
    '',
    'Twenty',
    'Thirty',
    'Forty',
    'Fifty',
    'Sixty',
    'Seventy',
    'Eighty',
    'Ninety'
  ];

  String belowHundred(int n) => n < 20
      ? ones[n]
      : [tens[n ~/ 10], ones[n % 10]].where((w) => w.isNotEmpty).join(' ');

  String belowThousand(int n) {
    final parts = <String>[
      if (n >= 100) '${ones[n ~/ 100]} Hundred',
      if (n % 100 > 0) belowHundred(n % 100),
    ];
    return parts.join(' ');
  }

  var n = amount.round();
  if (n == 0) return 'Zero Rupees Only';

  final parts = <String>[];
  for (final (size, name) in [
    (10000000, 'Crore'),
    (100000, 'Lakh'),
    (1000, 'Thousand')
  ]) {
    if (n >= size) {
      parts.add('${belowThousand(n ~/ size)} $name');
      n %= size;
    }
  }
  if (n > 0) parts.add(belowThousand(n));
  return '${parts.join(' ')} Rupees Only';
}

// ---------------------------------------------------------------------------
// MAIN SCREEN
// ---------------------------------------------------------------------------

class MyPayslipScreen extends StatefulWidget {
  const MyPayslipScreen({super.key});

  @override
  State<MyPayslipScreen> createState() => _MyPayslipScreenState();
}

class _MyPayslipScreenState extends State<MyPayslipScreen> {
  static const double _gap = 16;
  final MyPayslipService _service = MyPayslipService();

  late DateTime _currentMonth;
  MyPayslip? _payslip;
  ApiException? _loadError;
  bool _loading = true;
  bool _downloadingPdf = false;
  int _loadRequest = 0;

  DateTime get _thisMonth =>
      DateTime(DateTime.now().year, DateTime.now().month);
  DateTime get _joinMonth {
    final joined = _payslip?.joiningDate;
    return joined == null ? _currentMonth : DateTime(joined.year, joined.month);
  }

  bool get _canGoBack => _currentMonth.isAfter(_joinMonth);
  bool get _canGoForward => _currentMonth.isBefore(_thisMonth);

  @override
  void initState() {
    super.initState();
    _currentMonth = _thisMonth;
    _loadPayslip();
  }

  Future<void> _loadPayslip() async {
    final request = ++_loadRequest;
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final payslip = await _service.load(_currentMonth);
      if (!mounted || request != _loadRequest) return;
      setState(() {
        _payslip = payslip;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (!mounted || request != _loadRequest) return;
      setState(() {
        _loadError = error;
        _loading = false;
      });
    } on FormatException catch (error) {
      if (!mounted || request != _loadRequest) return;
      setState(() {
        _loadError =
            ApiException('The payslip response was invalid: ${error.message}');
        _loading = false;
      });
    } on Exception catch (error) {
      if (!mounted || request != _loadRequest) return;
      setState(() {
        _loadError = ApiException('Couldn’t load your payslip: $error');
        _loading = false;
      });
    }
  }

  void _changeMonth(int offset) {
    setState(() {
      _currentMonth =
          DateTime(_currentMonth.year, _currentMonth.month + offset);
    });
    _loadPayslip();
  }

  Future<void> _downloadPdf() async {
    setState(() => _downloadingPdf = true);
    try {
      final downloaded = await _service.downloadPdf(_currentMonth);
      if (!mounted || !downloaded) return;
      ToastService.show(
        title: 'Payslip ready',
        message: 'Your payslip PDF has been prepared for download.',
        type: ToastType.success,
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      ToastService.show(
        title: 'Couldn’t download payslip',
        message: error.message,
        type: ToastType.error,
      );
    } on Exception catch (error) {
      if (!mounted) return;
      ToastService.show(
        title: 'Couldn’t download payslip',
        message: error.toString(),
        type: ToastType.error,
      );
    } finally {
      if (mounted) setState(() => _downloadingPdf = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final gutter =
        responsiveValue<double>(context, mobile: 12, tablet: 20, desktop: 24);

    return AppShell(
      currentRoute: AppRoutes.payslip,
      title: 'My Payslip',
      titleWidget: const AppLogo(),
      body: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 28 + context.navBarClearance),
        children: [
          _buildHeaderAndControls(context),
          const SizedBox(height: _gap + 8),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(48),
              child: AppLoader(message: 'Loading payslip…'),
            )
          else if (_loadError != null)
            _buildLoadError(context)
          else if (_payslip != null)
            _buildPayslipCard(context, _payslip!),
        ],
      ),
    );
  }

  Widget _buildLoadError(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Icon(Icons.receipt_long_outlined,
                  size: 36, color: context.textSubtle),
              const SizedBox(height: 12),
              Text(
                _loadError?.message ?? 'Couldn’t load your payslip.',
                textAlign: TextAlign.center,
                style: TextStyle(color: context.textBody),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _loadPayslip,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Try again'),
              ),
            ],
          ),
        ),
      );

  Widget _buildHeaderAndControls(BuildContext context) {
    final monthStr = DateFormat('MMMM yyyy').format(_currentMonth);
    final subtitleStyle = TextStyle(fontSize: 13, color: context.textSubtle);

    final titleColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'My Payslip',
          style: TextStyle(
            fontFamily: AppTypography.heading,
            fontSize: context.typography.headingSize(24),
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
            color: context.textStrong,
          ),
        ),
        const SizedBox(height: 4),
        // Wraps onto a second line on phones instead of overflowing.
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            Text('Attendance-based salary for $monthStr', style: subtitleStyle),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: const BoxDecoration(
                      color: AppColors.emerald, shape: BoxShape.circle),
                ),
                const SizedBox(width: 4),
                Text(
                  'From payroll',
                  style: subtitleStyle,
                ),
              ],
            ),
          ],
        ),
      ],
    );

    final navControls = Container(
      height: 40,
      decoration: BoxDecoration(
        border: Border.all(color: context.hairline),
        borderRadius: BorderRadius.circular(10),
        color: context.isDarkMode ? AppColors.ink900 : Colors.white,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Previous month',
            icon: const Icon(Icons.chevron_left_rounded, size: 20),
            onPressed: _canGoBack ? () => _changeMonth(-1) : null,
            color: context.textStrong,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 38),
          ),
          SizedBox(
            width: 128,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                monthStr,
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: context.textStrong),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Next month',
            icon: const Icon(Icons.chevron_right_rounded, size: 20),
            onPressed: _canGoForward ? () => _changeMonth(1) : null,
            color: context.textStrong,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 38),
          ),
        ],
      ),
    );

    if (context.isMobile) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          titleColumn,
          const SizedBox(height: 14),
          Align(alignment: Alignment.centerLeft, child: navControls),
        ],
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: titleColumn),
        const SizedBox(width: 16),
        navControls,
      ],
    );
  }

  Widget _buildPayslipCard(BuildContext context, MyPayslip payslip) {
    final monthStr = DateFormat('MMMM yyyy').format(payslip.month);
    final padding = responsiveValue<EdgeInsets>(
      context,
      mobile: const EdgeInsets.fromLTRB(16, 20, 16, 16),
      tablet: const EdgeInsets.fromLTRB(22, 24, 22, 22),
      desktop: const EdgeInsets.fromLTRB(28, 26, 28, 26),
    );

    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Payslip · $monthStr',
          style: TextStyle(
              fontFamily: AppTypography.heading,
              fontSize: context.typography.headingSize(18),
              fontWeight: FontWeight.w800,
              color: context.textStrong),
        ),
        const SizedBox(height: 2),
        Text('CloudHawk',
            style: TextStyle(fontSize: 13, color: context.textSubtle)),
      ],
    );

    final downloadBtn = ElevatedButton.icon(
      onPressed: _downloadingPdf ? null : _downloadPdf,
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.rose,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        elevation: 0,
      ),
      icon: _downloadingPdf
          ? const SizedBox(
              height: 18,
              width: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
          : const Icon(Icons.picture_as_pdf_outlined, size: 18),
      label: Text(
        _downloadingPdf ? 'Preparing…' : 'Download PDF',
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      ),
    );

    return AccentCard(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header: button beside the heading, or under it on phones.
          if (context.isMobile) ...[
            heading,
            const SizedBox(height: 12),
            downloadBtn,
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: heading),
                const SizedBox(width: 12),
                downloadBtn,
              ],
            ),
          if (payslip.isProvisional) ...[
            const SizedBox(height: 16),
            _buildProvisionalBanner(context, payslip),
          ],
          const SizedBox(height: 24),
          _buildEmployeeDetails(context, payslip),
          const SizedBox(height: 20),
          _buildStatsGrid(context, payslip),
          const SizedBox(height: 28),
          LayoutBuilder(builder: (context, constraints) {
            final earnings = _buildEarnings(context, payslip);
            final deductions = _buildDeductions(context, payslip);

            if (constraints.maxWidth < 600) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [earnings, const SizedBox(height: 24), deductions],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: earnings),
                const SizedBox(width: 48),
                Expanded(child: deductions),
              ],
            );
          }),
          const SizedBox(height: 28),
          _buildNetPayBanner(context, payslip),
        ],
      ),
    );
  }

  Widget _buildProvisionalBanner(BuildContext context, MyPayslip payslip) {
    final dark = context.isDarkMode;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.gold500.withValues(alpha: dark ? 0.18 : 0.14),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(Icons.hourglass_bottom_rounded,
                size: 16, color: dark ? AppColors.gold300 : AppColors.gold700),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                const TextSpan(
                    text: 'Provisional — ',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                TextSpan(
                  text: 'month in progress. Attendance counted up to '
                      '${payslip.countedUpTo == null ? '—' : DateFormat('dd MMM yyyy').format(payslip.countedUpTo!)} '
                      '(${payslip.countedDays} working days); the remaining '
                      '${payslip.remainingDays} working days are not deducted yet.',
                ),
              ]),
              style: TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  color: dark ? AppColors.gold100 : AppColors.gold900),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmployeeDetails(BuildContext context, MyPayslip payslip) {
    final employeeName =
        payslip.employeeName ?? ShellSession.user.value?.name ?? '—';

    Widget detailRow(String label, String value) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 100,
              child: Text(label,
                  style: TextStyle(fontSize: 13, color: context.textSubtle)),
            ),
            Expanded(
              child: Text(
                value,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: context.textStrong),
              ),
            ),
          ],
        ),
      );
    }

    return LayoutBuilder(builder: (context, constraints) {
      final col1 = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          detailRow('Employee:', employeeName),
          detailRow('Department:', payslip.department ?? '—'),
          detailRow(
            'Joined:',
            payslip.joiningDate == null
                ? '—'
                : DateFormat('dd MMM yyyy').format(payslip.joiningDate!),
          ),
        ],
      );

      final col2 = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          detailRow('Code:', payslip.employeeCode ?? '—'),
          detailRow('Designation:', payslip.designation ?? '—'),
          detailRow(
              'Pay period:', DateFormat('MMMM yyyy').format(payslip.month)),
        ],
      );

      if (constraints.maxWidth < 600) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [col1, col2],
        );
      }

      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: col1),
          const SizedBox(width: 24),
          Expanded(child: col2),
        ],
      );
    });
  }

  Widget _buildStatsGrid(BuildContext context, MyPayslip payslip) {
    String days(num n) =>
        n == n.roundToDouble() ? '${n.toInt()}' : n.toStringAsFixed(1);

    // 4 across on tablet and web, 2 across on phones.
    return ResponsiveStatGrid(
      spacing: 12,
      minTileWidth: 150,
      children: [
        KpiCard(
          compact: true,
          label: 'Working days',
          value: days(payslip.workingDays),
          icon: Icons.calendar_month_rounded,
          accent: AppColors.ink500,
        ),
        KpiCard(
          compact: true,
          label: 'Paid days',
          value: days(payslip.paidDays),
          icon: Icons.payments_outlined,
          accent: AppColors.emerald,
        ),
        KpiCard(
          compact: true,
          label: 'Present',
          value: days(payslip.present),
          icon: Icons.how_to_reg_rounded,
          accent: AppColors.sky,
        ),
        KpiCard(
          compact: true,
          label: 'Half days',
          value: days(payslip.halfDays),
          icon: Icons.timelapse_rounded,
          accent: AppColors.violet,
        ),
        KpiCard(
          compact: true,
          label: 'Paid leave',
          value: days(payslip.paidLeave),
          icon: Icons.beach_access_outlined,
          accent: AppColors.cyan,
        ),
        KpiCard(
          compact: true,
          label: 'Absent (LOP)',
          value: days(payslip.absent),
          icon: Icons.event_busy_outlined,
          accent: AppColors.rose,
        ),
        KpiCard(
          compact: true,
          label: 'Late',
          value: days(payslip.late),
          icon: Icons.schedule_rounded,
          accent: AppColors.amber,
        ),
        KpiCard(
          compact: true,
          label: 'Overtime',
          value: '${days(payslip.overtimeHours)}h',
          icon: Icons.more_time_rounded,
          accent: AppColors.kGold,
        ),
      ],
    );
  }

  Widget _buildLine(BuildContext context, String label, String amount,
      {bool total = false, Color? amountColor}) {
    final size = total ? 14.0 : 13.5;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontFamily: AppTypography.heading,
              fontSize: size,
              fontWeight: total ? FontWeight.w700 : FontWeight.w500,
              color: total ? context.textStrong : context.textBody,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Text(
          amount,
          style: TextStyle(
            fontFamily: AppTypography.heading,
            fontSize: size,
            fontWeight: total ? FontWeight.w800 : FontWeight.w600,
            color: amountColor ?? context.textStrong,
          ),
        ),
      ],
    );
  }

  Widget _buildEarnings(BuildContext context, MyPayslip payslip) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Earnings',
          style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: AppColors.emerald),
        ),
        const SizedBox(height: 12),
        _buildLine(
          context,
          'Monthly Salary (Gross)',
          formatRupees(payslip.monthlySalary),
        ),
        if (payslip.additionalEarnings > 0) ...[
          const SizedBox(height: 12),
          _buildLine(
            context,
            'Additional earnings',
            formatRupees(payslip.additionalEarnings),
          ),
        ],
        if (payslip.overtimeIncentive > 0) ...[
          const SizedBox(height: 12),
          _buildLine(
            context,
            'Overtime incentive',
            formatRupees(payslip.overtimeIncentive),
          ),
        ],
        const SizedBox(height: 12),
        Divider(height: 1, color: context.hairline),
        const SizedBox(height: 12),
        _buildLine(
          context,
          'Total Earnings',
          formatRupees(payslip.totalEarnings),
          total: true,
        ),
      ],
    );
  }

  Widget _buildDeductions(BuildContext context, MyPayslip payslip) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text.rich(
          TextSpan(children: [
            const TextSpan(
              text: 'Deductions ',
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.rose),
            ),
            TextSpan(
              text: '· per-day rate ${formatRupees(payslip.perDayRate)}',
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: context.textSubtle),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        if (payslip.lopDeductions == 0 && payslip.otherDeductions == 0)
          Text('No deductions',
              style: TextStyle(fontSize: 13.5, color: context.textSubtle))
        else ...[
          if (payslip.lopDeductions > 0)
            _buildLine(
              context,
              'Loss of pay (${payslip.lopDays} days)',
              '- ${formatRupees(payslip.lopDeductions)}',
              amountColor: AppColors.rose,
            ),
          if (payslip.lopDeductions > 0 && payslip.otherDeductions > 0)
            const SizedBox(height: 12),
          if (payslip.otherDeductions > 0)
            _buildLine(
              context,
              'Other deductions',
              '- ${formatRupees(payslip.otherDeductions)}',
              amountColor: AppColors.rose,
            ),
        ],
        const SizedBox(height: 12),
        Divider(height: 1, color: context.hairline),
        const SizedBox(height: 12),
        _buildLine(
          context,
          'Total deductions',
          '- ${formatRupees(payslip.deductions)}',
          total: true,
          amountColor: AppColors.rose,
        ),
      ],
    );
  }

  Widget _buildNetPayBanner(BuildContext context, MyPayslip payslip) {
    final dark = context.isDarkMode;

    final label = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Net Pay',
          style: TextStyle(
              fontFamily: AppTypography.heading,
              fontSize: context.typography.headingSize(16),
              fontWeight: FontWeight.w800,
              color: context.textStrong),
        ),
        const SizedBox(height: 4),
        Text(
          _rupeesInWords(payslip.netPay),
          style: TextStyle(
              fontSize: 13,
              fontStyle: FontStyle.italic,
              color: context.textBody),
        ),
      ],
    );
    final amount = Text(
      formatRupees(payslip.netPay),
      style: TextStyle(
        fontFamily: AppTypography.heading,
        fontSize: responsiveValue<double>(context,
            mobile: 24, tablet: 26, desktop: 28),
        fontWeight: FontWeight.w800,
        color: AppColors.emerald,
      ),
    );

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.emerald.withValues(alpha: dark ? 0.16 : 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.emerald.withValues(alpha: 0.3)),
      ),
      child: context.isMobile
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [label, const SizedBox(height: 10), amount],
            )
          : Row(
              children: [
                Expanded(child: label),
                const SizedBox(width: 16),
                amount,
              ],
            ),
    );
  }
}
