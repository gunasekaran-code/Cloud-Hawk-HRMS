import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../models/expense_claim_model.dart';
import '../../routes/app_routes.dart';
import '../../services/api_client.dart';
import '../../services/expense_claim_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/glass_toast.dart';
import '../../utils/formatters.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/app_table.dart';
import '../../widgets/app_upload.dart';
import '../../widgets/dashed_border.dart';
import '../../widgets/kpi_card.dart';
import '../../widgets/responsive_stat_grid.dart';
import '../../widgets/section_card.dart';
import '../../widgets/app_dropdown.dart';
import '../../widgets/app_date&time.dart';
import '../../theme/confirm_dialog.dart';

class MyReimbursementsScreen extends StatefulWidget {
  /// Defaults to [ExpenseClaimService.instance].
  final ExpenseClaimService? service;

  const MyReimbursementsScreen({super.key, this.service});

  @override
  State<MyReimbursementsScreen> createState() => _MyReimbursementsScreenState();
}

class _MyReimbursementsScreenState extends State<MyReimbursementsScreen> {
  static const double _gap = 14;

  // Form State
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();
  
  String? _selectedCategory = 'Travel';
  DateTime _expenseDate = DateTime.now();
  XFile? _receipt;
  Uint8List? _receiptBytes;
  bool _submitting = false;


  final List<String> _categories = [
    'Travel',
    'Food',
    'Office Supplies',
    'Other'
  ];

  // Claims, newest first, filtered on the server
  ExpenseClaimList _list = ExpenseClaimList.empty;
  bool _loading = true;
  Object? _error;
  String _statusFilter = 'All';

  /// Bumped on every reload so an older answer can't replace a newer one
  /// after the filter changes.
  int _request = 0;

  /// Claims being withdrawn, by id.
  final Set<String> _deleting = {};

  ExpenseClaimService get _service =>
      widget.service ?? ExpenseClaimService.instance;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    // Already true on the first load, which runs before the first build.
    if (!_loading) setState(() => _loading = true);
    try {
      final list =
          await _service.load(status: ClaimStatus.fromLabel(_statusFilter));
      if (!mounted || request != _request) return;
      setState(() {
        _list = list;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || request != _request) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _delete(ExpenseClaim claim) async {
    final confirm = await AppConfirmDialog.show(
      context: context,
      title: 'Withdraw this claim?',
      message: '${claim.title} · ₹${claim.amount.toStringAsFixed(2)}. '
          'This cannot be undone.',
      cancelLabel: 'Keep it',
      confirmLabel: 'Withdraw',
    );
    if (confirm != true || !mounted) return;

    setState(() => _deleting.add(claim.id));
    try {
      await _service.delete(claim);
      ToastService.show(
        title: 'Claim withdrawn',
        message: '“${claim.title}” has been removed.',
        type: ToastType.success,
      );
      await _load();
    } catch (e) {
      _showError("Couldn't withdraw", e);
      // It may have been approved or rejected meanwhile.
      if (e is ApiException && e.statusCode == 409) _load();
    } finally {
      if (mounted) setState(() => _deleting.remove(claim.id));
    }
  }

  /// Opens an uploaded receipt (image or PDF) in the browser or a viewer.
  Future<void> _openReceipt(String url) async {
    final opened = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
    if (!opened) {
      ToastService.show(
        title: "Couldn't open the receipt",
        message: 'Please try again.',
        type: ToastType.error,
      );
    }
  }

  void _showError(String title, Object error) {
    ToastService.show(
      title: title,
      message: error is ApiException ? error.message : 'Please try again.',
      type: ToastType.error,
    );
  }

  @override
  void dispose() {
    _titleController.dispose();
    _amountController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _selectDate(BuildContext context) async {
    final picked = await AppDateTimePicker.show(
      context: context,
      mode: AppDateTimeMode.date,
      initial: _expenseDate,
      firstDate: DateTime(DateTime.now().year - 1),
      lastDate: DateTime.now(),
    );

    if (picked != null) {
      setState(() => _expenseDate = picked);
    }
  }

  /// Camera or gallery through the shared upload sheet, then the crop screen
  /// so the receipt can be trimmed to the paper.
  Future<void> _pickReceipt() async {
    final file = await AppUpload.showImagePickerModal(
      context,
      title: 'Upload Receipt',
      successMessage: 'Receipt attached.',
    );
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (!mounted) return;
    setState(() {
      _receipt = file;
      _receiptBytes = bytes;
    });
  }

  void _removeReceipt() => setState(() {
        _receipt = null;
        _receiptBytes = null;
      });

  Future<void> _submitClaim() async {
    if (!_formKey.currentState!.validate()) return;

    final amount = double.tryParse(_amountController.text.trim()) ?? 0.0;
    if (amount <= 0) {
      ToastService.show(
        title: 'Invalid amount',
        message: 'Please enter a valid expense amount.',
        type: ToastType.error,
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      await _service.submit(NewExpenseClaim(
        title: _titleController.text,
        category: _selectedCategory ?? 'Other',
        amount: amount,
        date: _expenseDate,
        notes: _notesController.text,
        receipt: _receiptBytes,
        receiptName: _receipt?.name,
      ));
      if (!mounted) return;
      setState(() {
        // Reset form
        _titleController.clear();
        _amountController.clear();
        _notesController.clear();
        _selectedCategory = 'Travel';
        _expenseDate = DateTime.now();
        _receipt = null;
        _receiptBytes = null;
      });
      ToastService.show(
        title: 'Claim Submitted',
        message: 'Your reimbursement claim has been sent for approval.',
        type: ToastType.success,
      );
      _load();
    } catch (e) {
      _showError("Couldn't submit", e);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final gutter = responsiveValue<double>(
      context,
      mobile: 12,
      tablet: 20,
      desktop: 24,
    );

    return AppShell(
      currentRoute: AppRoutes.myReimbursements, // Assuming you add this to AppRoutes
      title: 'My Reimbursements',
      titleWidget: const AppLogo(),
      body: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 28 + context.navBarClearance),
        children: [
          const _PageTitle(
            title: 'My Reimbursements',
            subtitle: 'Submit travel, food & other claims',
          ),
          const SizedBox(height: _gap + 6),

          // KPIs Top Row
          _buildKpisGrid(context),
          const SizedBox(height: _gap),

          // Main Content Layout
          LayoutBuilder(builder: (context, constraints) {
            final applyForm = _buildClaimForm(context);
            final claimsTable = _buildClaimsTable(context);

            if (constraints.maxWidth < 900) {
              // Mobile / Tablet Portrait: Stack vertically
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  applyForm,
                  const SizedBox(height: _gap),
                  claimsTable,
                ],
              );
            }
            // Web / Desktop: Form on left (smaller), Table on right (larger)
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: applyForm),
                const SizedBox(width: _gap),
                Expanded(flex: 5, child: claimsTable),
              ],
            );
          }),
        ],
      ),
    );
  }

  Widget _buildKpisGrid(BuildContext context) {
    return ResponsiveStatGrid(
      spacing: _gap,
      minTileWidth: 200,
      children: [
        KpiCard(
          compact: true,
          label: 'Total Claimed',
          value: '₹${_list.totalClaimed.toStringAsFixed(2)}',
          icon: Icons.account_balance_wallet_outlined,
          accent: AppColors.ink600,
        ),
        KpiCard(
          compact: true,
          label: 'Approved',
          value: '₹${_list.totalApproved.toStringAsFixed(2)}',
          icon: Icons.check_circle_outline_rounded,
          accent: Colors.green[600] ?? AppColors.ink500, // Matches image_5b8a43.jpg green tint
        ),
        KpiCard(
          compact: true,
          label: 'Pending',
          value: '₹${_list.totalPending.toStringAsFixed(2)}',
          icon: Icons.hourglass_bottom_rounded,
          accent: AppColors.gold500,
        ),
      ],
    );
  }

  Widget _buildClaimForm(BuildContext context) {
    return SectionCard(
      title: 'New Claim',
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              controller: _titleController,
              decoration: const InputDecoration(
                hintText: 'Title (e.g. Client visit cab)',
                contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              ),
              validator: (val) =>
                  val == null || val.trim().isEmpty ? 'Please enter a title' : null,
            ),
            const SizedBox(height: 12),
            
            // Category & Amount Row
            Row(
              children: [
                Expanded(
                  child: AppDropdown<String>(
                    value: _selectedCategory,
                    items: _categories
                        .map((c) => DropdownMenuItem(
                              value: c,
                              child: Text(c, overflow: TextOverflow.ellipsis),
                            ))
                        .toList(),
                    onChanged: (val) => setState(() => _selectedCategory = val),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextFormField(
                    controller: _amountController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      hintText: 'Amount ₹',
                      contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    ),
                    validator: (val) =>
                        val == null || val.trim().isEmpty ? 'Required' : null,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            const Text('Expense date',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            InkWell(
              onTap: () => _selectDate(context),
              child: InputDecorator(
                decoration: const InputDecoration(
                  contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  suffixIcon: Icon(Icons.calendar_today_outlined, size: 18),
                ),
                child: Text(
                  formatDate(_expenseDate),
                  style: TextStyle(color: context.textStrong),
                ),
              ),
            ),
            const SizedBox(height: 12),

            const Text('Receipt (optional)',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            _ReceiptField(
              bytes: _receiptBytes,
              name: _receipt?.name,
              onPick: _submitting ? null : _pickReceipt,
              onRemove: _removeReceipt,
            ),
            const SizedBox(height: 12),

            TextFormField(
              controller: _notesController,
              maxLines: 2,
              decoration: const InputDecoration(
                hintText: 'Notes',
                contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              ),
            ),
            const SizedBox(height: 16),

            SizedBox(
              height: 48,
              child: ElevatedButton(
                onPressed: _submitting ? null : _submitClaim,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.ink600, // Matches standard blue button
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: AppColors.ink600.withValues(alpha: 0.45),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  elevation: 0,
                ),
                child: _submitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2.5, color: Colors.white),
                      )
                    : const Text(
                        'Submit Claim',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildClaimsTable(BuildContext context) {
    final filteredClaims = _list.claims;
    final valueStyle = AppTable.valueStyle(context);
    final error = _error;

    return SectionCard(
      title: 'Claims',
      trailing: AppTableFilter(
        value: _statusFilter,
        onChanged: (val) {
          setState(() => _statusFilter = val);
          _load();
        },
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 2,
            child: _loading && filteredClaims.isNotEmpty
                ? const LinearProgressIndicator()
                : null,
          ),
          AppTable(
            headers: const ['TITLE', 'CATEGORY', 'AMOUNT', 'DATE', 'RECEIPT', 'STATUS'],
            columnWidths: const {
              0: FlexColumnWidth(1.8),
              1: FlexColumnWidth(1.8),
              2: FlexColumnWidth(1.5),
              3: FlexColumnWidth(1.3),
              4: FlexColumnWidth(1.5),
              5: FlexColumnWidth(1.5),
            },
            loading: _loading,
            emptyMessage: error != null
                ? (error is ApiException
                    ? error.message
                    : "Couldn't load your claims.")
                : _statusFilter == 'All'
                    ? 'No claims.'
                    : 'No ${_statusFilter.toLowerCase()} claims.',
            rows: [
              for (final claim in filteredClaims)
                [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        claim.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: valueStyle,
                      ),
                      // The reviewer's note, e.g. why it was rejected.
                      if (claim.adminRemarks != null)
                        Text(
                          claim.adminRemarks!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style:
                              TextStyle(fontSize: 11.5, color: context.textSubtle),
                        ),
                    ],
                  ),
                  Text(claim.category, style: valueStyle),
                  Text('₹${claim.amount.toStringAsFixed(2)}', style: valueStyle),
                  Text(formatDate(claim.date), style: valueStyle),
                  claim.receiptUrl != null
                      ? InkWell(
                          onTap: () => _openReceipt(claim.receiptUrl!),
                          child: Row(
                            children: [
                              Icon(
                                  claim.receiptIsPdf
                                      ? Icons.picture_as_pdf_outlined
                                      : Icons.attachment_rounded,
                                  size: 14,
                                  color: AppColors.ink600),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  'Attached',
                                  style: valueStyle.copyWith(
                                      color: AppColors.ink600,
                                      decoration: TextDecoration.underline),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        )
                      : Text('—', style: valueStyle),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _StatusBadge(status: claim.status.label),
                      if (claim.canDelete)
                        _deleting.contains(claim.id)
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : InkWell(
                                onTap: () => _delete(claim),
                                borderRadius: BorderRadius.circular(4),
                                child: const Padding(
                                  padding: EdgeInsets.all(2),
                                  child: Text(
                                    'Withdraw',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.kDanger,
                                    ),
                                  ),
                                ),
                              ),
                    ],
                  ),
                ],
            ],
          ),
          if (error != null && !_loading && filteredClaims.isEmpty)
            Center(
              child: TextButton(
                onPressed: _load,
                child: const Text('Try again'),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// SHARED PIECES
// ---------------------------------------------------------------------------

/// Opens a receipt full screen, pinch to zoom.
void _showReceipt(BuildContext context, Uint8List bytes) {
  showDialog<void>(
    context: context,
    barrierColor: AppColors.ink950.withValues(alpha: 0.85),
    builder: (context) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(16),
      child: Stack(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: InteractiveViewer(
              maxScale: 5,
              child: Image.memory(bytes, fit: BoxFit.contain),
            ),
          ),
          Positioned(
            top: 8,
            right: 8,
            child: IconButton.filled(
              tooltip: 'Close',
              onPressed: () => Navigator.of(context).pop(),
              style: IconButton.styleFrom(
                backgroundColor: AppColors.ink950.withValues(alpha: 0.6),
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.close_rounded),
            ),
          ),
        ],
      ),
    ),
  );
}

/// The receipt input: a dashed drop-zone that opens the shared upload sheet,
/// or, once picked, a thumbnail with Replace and Remove.
class _ReceiptField extends StatelessWidget {
  final Uint8List? bytes;
  final String? name;
  final VoidCallback? onPick;
  final VoidCallback onRemove;

  const _ReceiptField({
    required this.bytes,
    required this.name,
    required this.onPick,
    required this.onRemove,
  });

  static String _size(int length) => length < 1024 * 1024
      ? '${(length / 1024).round()} KB'
      : '${(length / (1024 * 1024)).toStringAsFixed(1)} MB';

  @override
  Widget build(BuildContext context) {
    final image = bytes;
    final dark = context.isDarkMode;
    final accent = dark ? AppColors.ink300 : AppColors.ink600;

    if (image == null) {
      return CustomPaint(
        painter: DashedBorderPainter(
          color: dark ? AppColors.ink600 : AppColors.ink300,
          radius: 12,
        ),
        child: Material(
          color: (dark ? AppColors.ink800 : AppColors.ink50)
              .withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            onTap: onPick,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: AppColors.ink500.withValues(alpha: dark ? 0.25 : 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(Icons.receipt_long_outlined, color: accent),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Upload receipt',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: context.textStrong,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Take a photo or choose from gallery',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: context.textSubtle,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.upload_rounded, color: accent),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: dark ? AppColors.ink800 : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: dark ? AppColors.ink700 : AppColors.ink200),
      ),
      child: Row(
        children: [
          Tooltip(
            message: 'View receipt',
            child: InkWell(
              onTap: () => _showReceipt(context, image),
              borderRadius: BorderRadius.circular(8),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.memory(
                  image,
                  width: 56,
                  height: 56,
                  fit: BoxFit.cover,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name ?? 'Receipt',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: context.textStrong,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _size(image.length),
                  style: TextStyle(fontSize: 12, color: context.textSubtle),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: onPick,
            style: TextButton.styleFrom(
              foregroundColor: AppColors.gold600,
              textStyle: const TextStyle(fontWeight: FontWeight.w700),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(0, 36),
            ),
            child: const Text('Replace'),
          ),
          IconButton(
            tooltip: 'Remove receipt',
            onPressed: onRemove,
            icon: const Icon(Icons.close_rounded, size: 20),
            color: context.textSubtle,
          ),
        ],
      ),
    );
  }
}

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

class _StatusBadge extends StatelessWidget {
  final String status;

  const _StatusBadge({required this.status});

  @override
  Widget build(BuildContext context) {
    Color bg, fg;

    switch (status.toLowerCase()) {
      case 'approved':
        bg = Colors.green.withValues(alpha: 0.15);
        fg = Colors.green[700]!;
        break;
      case 'rejected':
        bg = Colors.red.withValues(alpha: 0.15);
        fg = Colors.red[700]!;
        break;
      default: // Pending
        bg = AppColors.gold500.withValues(alpha: 0.15);
        fg = AppColors.gold700;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: context.isDarkMode ? bg.withValues(alpha: 0.3) : bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        status,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: context.isDarkMode ? Colors.white : fg,
        ),
      ),
    );
  }
}