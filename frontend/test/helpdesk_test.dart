import 'package:cloudhawk_hrms/l10n/generated/app_localizations.dart';
import 'package:cloudhawk_hrms/models/helpdesk_ticket_model.dart';
import 'package:cloudhawk_hrms/screens/Productivity/HelpDesk_screen.dart';
import 'package:cloudhawk_hrms/services/api_client.dart';
import 'package:cloudhawk_hrms/services/helpdesk_service.dart';
import 'package:cloudhawk_hrms/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers `/tickets` like the backend's `data` field and records writes.
class _FakeApi implements ApiClient {
  Map<String, String>? lastQuery;
  final List<(String, String, Map<String, dynamic>?)> writes = [];

  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async {
    expect(path, '/tickets');
    lastQuery = query;
    // Shaped like Ticket::listFor.
    return [
      {
        'id': 12,
        'user_id': 42,
        'subject': 'VPN keeps dropping',
        'category': 'IT',
        'description': 'Every 10 minutes.',
        'priority': 'high',
        'status': 'in_progress',
        'assigned_to': 5,
        'admin_remarks': null,
        'created_at': '2026-11-02 09:15:00',
        'full_name': 'Guna Sekaran V',
        'assignee_name': 'GURU MANOJ R',
      },
      {
        'id': 3,
        'subject': 'Payslip',
        'category': '',
        'description': '',
        'priority': 'low',
        'status': 'resolved',
        'admin_remarks': 'Uploaded to Documents.',
        'created_at': '2026-10-20 18:00:00',
        'assignee_name': null,
      },
    ];
  }

  @override
  Future<dynamic> post(String path, [Map<String, dynamic>? body]) async {
    writes.add(('POST', path, body));
    // Ticket::find: the bare row.
    return {'id': 13, ...body!, 'status': 'open', 'created_at': '2026-11-03 11:00:00'};
  }

  @override
  Future<dynamic> patch(String path, [Map<String, dynamic>? body]) async {
    writes.add(('PATCH', path, body));
    return {'id': 12, 'subject': 'VPN keeps dropping', 'priority': 'high', 'status': body!['status']};
  }

  @override
  Future<dynamic> delete(String path) async {
    writes.add(('DELETE', path, null));
    return null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('lists the signed-in user\'s own tickets', () async {
    final api = _FakeApi();
    final tickets = await ApiHelpDeskService(api: api, userId: () => 42)
        .load(status: TicketStatus.inProgress);

    // Admins would otherwise get everyone's tickets.
    expect(api.lastQuery, {'user_id': '42', 'status': 'in_progress'});

    final [vpn, payslip] = tickets;
    expect(vpn.code, 'TKT-0012');
    expect(vpn.priority, TicketPriority.high);
    expect(vpn.status, TicketStatus.inProgress);
    expect(vpn.raisedAt, DateTime(2026, 11, 2, 9, 15));
    expect(vpn.assignee, 'GURU MANOJ R');
    expect(vpn.canClose, isTrue);
    expect(vpn.canReopen, isFalse);

    expect(payslip.category, 'IT');
    expect(payslip.description, isNull);
    expect(payslip.remarks, 'Uploaded to Documents.');
    expect(payslip.canReopen, isTrue);
  });

  test('raises, closes and deletes through the ticket routes', () async {
    final api = _FakeApi();
    final service = ApiHelpDeskService(api: api, userId: () => 42);

    final raised = await service.raise(const NewTicket(
      subject: ' Monitor flickers ',
      category: 'Maintenance',
      priority: TicketPriority.low,
      description: ' Desk 14. ',
    ));
    final vpn = (await service.load()).first;
    final closed = await service.setStatus(vpn, TicketStatus.closed);
    await service.delete(closed);

    expect(api.writes.first.$3, {
      'subject': 'Monitor flickers',
      'category': 'Maintenance',
      'priority': 'low',
      'description': 'Desk 14.',
    });
    expect(raised.code, 'TKT-0013');
    expect(raised.status, TicketStatus.open);

    expect(api.writes.skip(1).map((w) => '${w.$1} ${w.$2}'),
        ['PATCH /tickets/12', 'DELETE /tickets/12']);
    expect(api.writes[1].$3, {'status': 'closed'});
    expect(closed.status, TicketStatus.closed);
    expect(closed.assignee, 'GURU MANOJ R'); // kept from the list
  });

  testWidgets('raises a ticket and closes another', (tester) async {
    // Narrow enough to stack the form above the table, wide enough for
    // the whole table (it scrolls sideways when squeezed).
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: HelpDeskScreen(service: DemoHelpDeskService()),
    ));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Laptop battery drains fast'), findsOneWidget);
    expect(find.text('Reply: Card re-issued at reception.'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextFormField, 'Subject'), 'Mouse broken');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Describe your issue...'), 'Left click sticks.');
    await tester.tap(find.text('Submit Ticket'));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Mouse broken'), findsOneWidget);
    expect(find.text('TKT-0004'), findsOneWidget);

    // Close the in-progress laptop ticket (second row now).
    await tester.tap(find.byTooltip('Ticket actions').at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close ticket'));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('In Progress'), findsNothing);
    expect(find.text('Closed'), findsOneWidget);

    // Let the toasts finish.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}
