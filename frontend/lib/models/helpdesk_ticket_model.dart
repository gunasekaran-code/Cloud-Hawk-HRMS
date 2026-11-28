/// Where a ticket stands. HR / IT move it along; the employee can close
/// their own ticket or reopen it.
enum TicketStatus {
  open('open', 'Open'),
  inProgress('in_progress', 'In Progress'),
  resolved('resolved', 'Resolved'),
  closed('closed', 'Closed');

  const TicketStatus(this.apiValue, this.label);
  final String apiValue;
  final String label;

  static TicketStatus fromApi(Object? value) => values.firstWhere(
        (s) => s.apiValue == value,
        orElse: () => TicketStatus.open,
      );

  /// The filter label ("All", "Open" …) as a status; null for "All".
  static TicketStatus? fromLabel(String label) {
    for (final s in values) {
      if (s.label == label) return s;
    }
    return null;
  }
}

enum TicketPriority {
  low('Low'),
  medium('Medium'),
  high('High');

  const TicketPriority(this.label);
  final String label;

  static TicketPriority fromApi(Object? value) => values.firstWhere(
        (p) => p.name == value,
        orElse: () => TicketPriority.medium,
      );
}

/// A help desk request the employee raised (`tickets` row).
class HelpDeskTicket {
  /// The teams a ticket can go to. The server stores any short text and
  /// defaults to IT.
  static const List<String> categories = ['IT', 'HR', 'Admin', 'Maintenance'];

  final String id;
  final String subject;
  final String category;
  final String? description;
  final TicketPriority priority;
  final TicketStatus status;
  final DateTime? raisedAt;

  /// Who is handling it, once someone is assigned.
  final String? assignee;

  /// HR / IT's reply.
  final String? remarks;

  const HelpDeskTicket({
    required this.id,
    required this.subject,
    this.category = 'IT',
    this.description,
    this.priority = TicketPriority.medium,
    this.status = TicketStatus.open,
    this.raisedAt,
    this.assignee,
    this.remarks,
  });

  /// "TKT-0012".
  String get code => 'TKT-${id.padLeft(4, '0')}';

  /// The employee may close it until it's closed…
  bool get canClose => status != TicketStatus.closed;

  /// …and reopen it once it's resolved or closed.
  bool get canReopen =>
      status == TicketStatus.resolved || status == TicketStatus.closed;

  HelpDeskTicket copyWith({TicketStatus? status}) => HelpDeskTicket(
        id: id,
        subject: subject,
        category: category,
        description: description,
        priority: priority,
        status: status ?? this.status,
        raisedAt: raisedAt,
        assignee: assignee,
        remarks: remarks,
      );
}

/// What the employee fills in to raise a ticket.
class NewTicket {
  final String subject;
  final String category;
  final TicketPriority priority;
  final String description;

  const NewTicket({
    required this.subject,
    required this.category,
    required this.priority,
    required this.description,
  });
}
