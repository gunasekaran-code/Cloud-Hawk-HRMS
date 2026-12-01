import 'package:flutter/material.dart';
import '../../models/helpdesk_ticket_model.dart';
import '../../routes/app_routes.dart';
import '../../services/api_client.dart';
import '../../services/helpdesk_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/glass_toast.dart';
import '../../utils/formatters.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/app_table.dart';
import '../../widgets/section_card.dart';
import '../../widgets/app_dropdown.dart';
import '../../theme/confirm_dialog.dart';

// ---------------------------------------------------------------------------
// MAIN SCREEN
// ---------------------------------------------------------------------------

class HelpDeskScreen extends StatefulWidget {
  /// Defaults to [HelpDeskService.instance].
  final HelpDeskService? service;

  const HelpDeskScreen({super.key, this.service});

  @override
  State<HelpDeskScreen> createState() => _HelpDeskScreenState();
}

class _HelpDeskScreenState extends State<HelpDeskScreen> {
  static const double _gap = 16;

  // Form State
  final _formKey = GlobalKey<FormState>();
  final _subjectCtrl = TextEditingController();
  final _descCtrl = TextEditingController();

  String _selectedCategory = HelpDeskTicket.categories.first;
  TicketPriority _selectedPriority = TicketPriority.medium;
  bool _submitting = false;

  // Table State
  String _statusFilter = 'All';

  List<HelpDeskTicket> _tickets = [];
  bool _loading = true;
  Object? _error;

  /// Bumped on every reload so an older answer can't replace a newer one
  /// after the filter changes.
  int _request = 0;

  /// Tickets being closed, reopened or deleted, by id.
  final Set<String> _saving = {};

  HelpDeskService get _service => widget.service ?? HelpDeskService.instance;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _subjectCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final request = ++_request;
    if (!_loading) setState(() => _loading = true);
    try {
      final tickets =
          await _service.load(status: TicketStatus.fromLabel(_statusFilter));
      if (!mounted || request != _request) return;
      setState(() {
        _tickets = tickets;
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

  Future<void> _submitTicket() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _submitting = true);
    try {
      final saved = await _service.raise(NewTicket(
        subject: _subjectCtrl.text,
        category: _selectedCategory,
        priority: _selectedPriority,
        description: _descCtrl.text,
      ));
      if (!mounted) return;

      final filter = TicketStatus.fromLabel(_statusFilter);
      setState(() {
        if (filter == null || filter == saved.status) {
          _tickets = [saved, ..._tickets];
        }

        // Reset form
        _subjectCtrl.clear();
        _descCtrl.clear();
        _selectedCategory = HelpDeskTicket.categories.first;
        _selectedPriority = TicketPriority.medium;
      });

      ToastService.show(
        title: 'Ticket Raised',
        message: 'Your help desk request has been submitted successfully.',
        type: ToastType.success,
      );
    } catch (e) {
      ToastService.show(
        title: "Couldn't raise the ticket",
        message: e is ApiException ? e.message : 'Please try again.',
        type: ToastType.error,
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _setStatus(HelpDeskTicket ticket, TicketStatus status) async {
    setState(() => _saving.add(ticket.id));
    try {
      final saved = await _service.setStatus(ticket, status);
      if (!mounted) return;
      setState(() {
        final filter = TicketStatus.fromLabel(_statusFilter);
        _tickets = [
          for (final t in _tickets)
            if (t.id != ticket.id)
              t
            else if (filter == null || saved.status == filter)
              saved,
        ];
      });
      ToastService.show(
        title: status == TicketStatus.closed ? 'Ticket closed' : 'Ticket reopened',
        message: '${ticket.code} is now ${status.label.toLowerCase()}.',
        type: ToastType.success,
      );
    } catch (e) {
      ToastService.show(
        title: "Couldn't update the ticket",
        message: e is ApiException ? e.message : 'Please try again.',
        type: ToastType.error,
      );
    } finally {
      if (mounted) setState(() => _saving.remove(ticket.id));
    }
  }

  Future<void> _delete(HelpDeskTicket ticket) async {
    final confirmed = await AppConfirmDialog.show(
      context: context,
      title: 'Delete ticket?',
      message: '${ticket.code} “${ticket.subject}” will be removed for good.',
      cancelLabel: 'Keep',
      confirmLabel: 'Delete',
    );
    if (confirmed != true || !mounted) return;

    setState(() => _saving.add(ticket.id));
    try {
      await _service.delete(ticket);
      if (!mounted) return;
      setState(() => _tickets = [for (final t in _tickets) if (t.id != ticket.id) t]);
      ToastService.show(
        title: 'Ticket deleted',
        message: '${ticket.code} has been removed.',
        type: ToastType.success,
      );
    } catch (e) {
      ToastService.show(
        title: "Couldn't delete the ticket",
        message: e is ApiException ? e.message : 'Please try again.',
        type: ToastType.error,
      );
    } finally {
      if (mounted) setState(() => _saving.remove(ticket.id));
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
      currentRoute: AppRoutes.helpDesk,
      title: 'Help Desk',
      titleWidget: const AppLogo(),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 28 + context.navBarClearance),
          children: [
            const _PageTitle(
              title: 'Help Desk',
              subtitle: 'Raise & track IT / HR requests',
            ),
            const SizedBox(height: _gap + 8),

            LayoutBuilder(builder: (context, constraints) {
              final raiseForm = _buildRaiseTicketForm(context);
              final ticketsTable = _buildTicketsTable(context);

              if (constraints.maxWidth < 900) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    raiseForm,
                    const SizedBox(height: _gap),
                    ticketsTable,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: raiseForm),
                  const SizedBox(width: _gap),
                  Expanded(flex: 5, child: ticketsTable),
                ],
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildRaiseTicketForm(BuildContext context) {
    return SectionCard(
      title: 'Raise a Ticket',
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              controller: _subjectCtrl,
              decoration: const InputDecoration(
                hintText: 'Subject',
                counterText: '',
                contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              ),
              maxLength: 180,
              validator: (val) => val == null || val.trim().isEmpty ? 'Required' : null,
            ),
            const SizedBox(height: 12),
            
            // Category & Priority Row updated with AppDropdown
            Row(
              children: [
                Expanded(
                  child: AppDropdown<String>(
                    value: _selectedCategory,
                    items: HelpDeskTicket.categories
                        .map((c) => DropdownMenuItem(
                              value: c,
                              child: Text(c, overflow: TextOverflow.ellipsis),
                            ))
                        .toList(),
                    onChanged: (val) => setState(() => _selectedCategory = val!),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: AppDropdown<TicketPriority>(
                    value: _selectedPriority,
                    items: TicketPriority.values
                        .map((p) => DropdownMenuItem(
                              value: p,
                              child: Text(p.label, overflow: TextOverflow.ellipsis),
                            ))
                        .toList(),
                    onChanged: (val) => setState(() => _selectedPriority = val!),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            TextFormField(
              controller: _descCtrl,
              maxLines: 4,
              maxLength: 2000,
              decoration: const InputDecoration(
                hintText: 'Describe your issue...',
                counterText: '',
                contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              ),
              validator: (val) => val == null || val.trim().isEmpty ? 'Required' : null,
            ),
            const SizedBox(height: 16),

            SizedBox(
              height: 48,
              child: ElevatedButton(
                onPressed: _submitting ? null : _submitTicket,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.ink600,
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
                        child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                      )
                    : const Text(
                        'Submit Ticket',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTicketsTable(BuildContext context) {
    final valueStyle = AppTable.valueStyle(context);
    final error = _error;

    return SectionCard(
      title: 'Tickets',
      trailing: AppTableFilter(
        value: _statusFilter,
        options: ['All', for (final s in TicketStatus.values) s.label],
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
            child: _loading && _tickets.isNotEmpty
                ? const LinearProgressIndicator()
                : null,
          ),
          AppTable(
            headers: const ['TICKET ID', 'SUBJECT', 'CATEGORY', 'PRIORITY', 'STATUS', ''],
            minWidth: 680,
            columnWidths: const {
              0: FlexColumnWidth(1.4), 
              1: FlexColumnWidth(2.6), 
              2: FlexColumnWidth(1.5), 
              3: FlexColumnWidth(1.5), 
              4: FlexColumnWidth(1.5), 
              5: FixedColumnWidth(56), 
            },
            loading: _loading,
            emptyMessage: error != null
                ? (error is ApiException
                    ? error.message
                    : "Couldn't load your tickets.")
                : _statusFilter == 'All'
                    ? 'No tickets.'
                    : 'No ${_statusFilter.toLowerCase()} tickets.',
            rows: [
              for (final ticket in _tickets)
                [
                  Text(ticket.code, style: valueStyle.copyWith(color: AppColors.ink500, fontWeight: FontWeight.w600)),
                  _TicketSummary(ticket: ticket),
                  Text(ticket.category, style: valueStyle),
                  _PriorityBadge(priority: ticket.priority.label),
                  _StatusBadge(status: ticket.status.label),
                  _TicketActions(
                    ticket: ticket,
                    saving: _saving.contains(ticket.id),
                    onStatus: (status) => _setStatus(ticket, status),
                    onDelete: () => _delete(ticket),
                  ),
                ],
            ],
          ),
          if (error != null && !_loading && _tickets.isEmpty)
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

class _TicketSummary extends StatelessWidget {
  final HelpDeskTicket ticket;

  const _TicketSummary({required this.ticket});

  @override
  Widget build(BuildContext context) {
    final small = TextStyle(fontSize: 11.5, color: context.textSubtle);
    final raised = ticket.raisedAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          ticket.subject,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppTable.valueStyle(context),
        ),
        if (ticket.description != null)
          Text(
            ticket.description!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: context.textBody),
          ),
        if (raised != null || ticket.assignee != null)
          Text(
            [
              if (raised != null) 'Raised ${formatDate(raised)}',
              if (ticket.assignee != null) 'With ${ticket.assignee}',
            ].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: small,
          ),
        if (ticket.remarks != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Reply: ${ticket.remarks}',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: small.copyWith(
                color: AppColors.ink500,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
    );
  }
}

enum _TicketAction { close, reopen, delete }

class _TicketActions extends StatelessWidget {
  final HelpDeskTicket ticket;
  final bool saving;
  final ValueChanged<TicketStatus> onStatus;
  final VoidCallback onDelete;

  const _TicketActions({
    required this.ticket,
    required this.saving,
    required this.onStatus,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    if (saving) {
      return const SizedBox(
        width: 16,
        height: 16,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }
    return PopupMenuButton<_TicketAction>(
      tooltip: 'Ticket actions',
      icon: Icon(Icons.more_vert_rounded, size: 20, color: context.textSubtle),
      onSelected: (action) => switch (action) {
        _TicketAction.close => onStatus(TicketStatus.closed),
        _TicketAction.reopen => onStatus(TicketStatus.open),
        _TicketAction.delete => onDelete(),
      },
      itemBuilder: (context) => [
        if (ticket.canClose)
          const PopupMenuItem(
            value: _TicketAction.close,
            child: Text('Close ticket'),
          ),
        if (ticket.canReopen)
          const PopupMenuItem(
            value: _TicketAction.reopen,
            child: Text('Reopen'),
          ),
        const PopupMenuItem(
          value: _TicketAction.delete,
          child: Text('Delete', style: TextStyle(color: AppColors.kDanger)),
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
      case 'resolved':
        bg = AppColors.emerald.withValues(alpha: 0.15);
        fg = AppColors.kSuccess;
        break;
      case 'closed':
        bg = AppColors.slate500.withValues(alpha: 0.15);
        fg = AppColors.slate600;
        break;
      case 'in progress':
        bg = AppColors.ink500.withValues(alpha: 0.15);
        fg = AppColors.ink600;
        break;
      default: // Open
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
          color: context.isDarkMode ? context.textStrong : fg,
        ),
      ),
    );
  }
}

class _PriorityBadge extends StatelessWidget {
  final String priority;

  const _PriorityBadge({required this.priority});

  @override
  Widget build(BuildContext context) {
    Color color;

    switch (priority.toLowerCase()) {
      case 'high':
        color = AppColors.rose;
        break;
      case 'medium':
        color = AppColors.gold600;
        break;
      default: // Low
        color = AppColors.emerald;
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.flag_rounded, size: 14, color: color),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            priority,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: context.textStrong,
            ),
          ),
        ),
      ],
    );
  }
}