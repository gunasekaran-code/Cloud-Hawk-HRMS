import '../models/helpdesk_ticket_model.dart';
import 'api_client.dart';
import 'auth_service.dart';

/// Where the Help Desk page gets the employee's tickets, raises new ones
/// and closes, reopens or deletes them.
///
/// The app uses [instance]; swap in [DemoHelpDeskService] to work on the UI
/// without the backend.
abstract class HelpDeskService {
  static HelpDeskService instance = ApiHelpDeskService();

  /// The employee's tickets: open ones first, then by priority and newest.
  /// A null [status] means every status.
  Future<List<HelpDeskTicket>> load({TicketStatus? status});

  /// Raises the ticket (HR / IT are notified) and returns it as saved.
  Future<HelpDeskTicket> raise(NewTicket ticket);

  /// The employee may only close or reopen their own ticket.
  Future<HelpDeskTicket> setStatus(HelpDeskTicket ticket, TicketStatus status);

  Future<void> delete(HelpDeskTicket ticket);
}

/// Backed by `/tickets`.
class ApiHelpDeskService implements HelpDeskService {
  ApiHelpDeskService({ApiClient? api, int? Function()? userId})
      : _api = api ?? ApiClient.instance,
        _userId = userId ?? (() => AuthService.instance.user.value?.id);

  final ApiClient _api;
  final int? Function() _userId;

  @override
  Future<List<HelpDeskTicket>> load({TicketStatus? status}) async {
    final me = _userId();
    final data = await _api.get('/tickets', query: {
      // Admins get everyone's tickets unless asked for one person; this is
      // the employee's own page. Employees always get their own.
      if (me != null) 'user_id': '$me',
      if (status != null) 'status': status.apiValue,
    });
    return [
      if (data is List)
        for (final t in data)
          if (t is Map) _ticket(Map<String, dynamic>.from(t)),
    ];
  }

  @override
  Future<HelpDeskTicket> raise(NewTicket ticket) async {
    final saved = await _api.post('/tickets', {
      'subject': ticket.subject.trim(),
      'category': ticket.category,
      'priority': ticket.priority.name,
      'description': ticket.description.trim(),
    });
    return saved is Map
        ? _ticket(Map<String, dynamic>.from(saved))
        : HelpDeskTicket(
            id: '',
            subject: ticket.subject.trim(),
            category: ticket.category,
            description: ticket.description.trim(),
            priority: ticket.priority,
            raisedAt: DateTime.now(),
          );
  }

  @override
  Future<HelpDeskTicket> setStatus(
      HelpDeskTicket ticket, TicketStatus status) async {
    final saved = await _api.patch('/tickets/${ticket.id}', {
      'status': status.apiValue,
    });
    // The saved row has no assignee name; keep the one already shown.
    return saved is Map
        ? _ticket({
            ...Map<String, dynamic>.from(saved),
            'assignee_name': ticket.assignee,
          })
        : ticket.copyWith(status: status);
  }

  @override
  Future<void> delete(HelpDeskTicket ticket) async {
    await _api.delete('/tickets/${ticket.id}');
  }

  static HelpDeskTicket _ticket(Map<String, dynamic> t) => HelpDeskTicket(
        id: '${t['id']}',
        subject: '${t['subject'] ?? ''}',
        category: _text(t['category']) ?? 'IT',
        description: _text(t['description']),
        priority: TicketPriority.fromApi(t['priority']),
        status: TicketStatus.fromApi(t['status']),
        raisedAt: t['created_at'] == null
            ? null
            : DateTime.tryParse('${t['created_at']}'.replaceFirst(' ', 'T')),
        assignee: _text(t['assignee_name']),
        remarks: _text(t['admin_remarks']),
      );

  static String? _text(Object? value) {
    final s = value?.toString().trim();
    return s == null || s.isEmpty ? null : s;
  }
}

/// A few sample tickets kept in memory.
class DemoHelpDeskService implements HelpDeskService {
  DemoHelpDeskService({DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  static const Duration _latency = Duration(milliseconds: 300);

  late final List<HelpDeskTicket> _tickets = () {
    final now = _clock();
    return [
      HelpDeskTicket(id: '3', subject: 'Laptop battery drains fast', category: 'IT', description: 'Lasts under two hours since the update.', priority: TicketPriority.high, status: TicketStatus.inProgress, raisedAt: now.subtract(const Duration(days: 1)), assignee: 'GURU MANOJ R'),
      HelpDeskTicket(id: '2', subject: 'Payslip for October missing', category: 'HR', description: 'Not in the documents section.', raisedAt: now.subtract(const Duration(days: 3))),
      HelpDeskTicket(id: '1', subject: 'Access card not working', category: 'Admin', description: 'Main door rejects it.', priority: TicketPriority.low, status: TicketStatus.resolved, raisedAt: now.subtract(const Duration(days: 9)), remarks: 'Card re-issued at reception.'),
    ];
  }();

  @override
  Future<List<HelpDeskTicket>> load({TicketStatus? status}) async {
    await Future<void>.delayed(_latency);
    return [for (final t in _tickets) if (status == null || t.status == status) t];
  }

  @override
  Future<HelpDeskTicket> raise(NewTicket ticket) async {
    await Future<void>.delayed(_latency);
    final saved = HelpDeskTicket(
      id: '${_tickets.length + 1}',
      subject: ticket.subject.trim(),
      category: ticket.category,
      description: ticket.description.trim(),
      priority: ticket.priority,
      raisedAt: _clock(),
    );
    _tickets.insert(0, saved);
    return saved;
  }

  @override
  Future<HelpDeskTicket> setStatus(
      HelpDeskTicket ticket, TicketStatus status) async {
    await Future<void>.delayed(_latency);
    final saved = ticket.copyWith(status: status);
    final i = _tickets.indexWhere((t) => t.id == ticket.id);
    if (i >= 0) _tickets[i] = saved;
    return saved;
  }

  @override
  Future<void> delete(HelpDeskTicket ticket) async {
    await Future<void>.delayed(_latency);
    _tickets.removeWhere((t) => t.id == ticket.id);
  }
}
