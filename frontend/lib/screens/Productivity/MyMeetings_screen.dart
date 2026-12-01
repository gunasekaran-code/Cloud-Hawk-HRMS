import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../models/meeting_model.dart';
import '../../routes/app_routes.dart';
import '../../services/api_client.dart';
import '../../services/meeting_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/glass_toast.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/app_loader.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/accent_card.dart';
import '../../widgets/kpi_card.dart';
import '../../widgets/responsive_stat_grid.dart';
import '../../widgets/section_card.dart';
import '../../widgets/user_avatar.dart';
import '../../widgets/app_dropdown.dart';
import '../../widgets/app_date&time.dart';
import '../../theme/confirm_dialog.dart';

// ---------------------------------------------------------------------------
// MAIN SCREEN
// ---------------------------------------------------------------------------

/// The meeting list's tabs.
enum _MeetingTab {
  upcoming('Upcoming', Icons.event_note_outlined),
  past('Past', Icons.history_rounded),
  cancelled('Cancelled', Icons.cancel_outlined),
  all('All', Icons.format_list_bulleted_rounded);

  const _MeetingTab(this.label, this.icon);
  final String label;
  final IconData icon;

  bool includes(Meeting m) => switch (this) {
        _MeetingTab.upcoming => m.status.isOpen,
        _MeetingTab.past => m.status == MeetingStatus.completed,
        _MeetingTab.cancelled => m.status == MeetingStatus.cancelled,
        _MeetingTab.all => true,
      };
}

class MyMeetingsScreen extends StatefulWidget {
  /// Defaults to [MeetingService.instance].
  final MeetingService? service;

  const MyMeetingsScreen({super.key, this.service});

  @override
  State<MyMeetingsScreen> createState() => _MyMeetingsScreenState();
}

class _MyMeetingsScreenState extends State<MyMeetingsScreen> {
  static const double _gap = 16;

  /// Statuses move with the clock (upcoming → live → completed), so the
  /// list is refreshed this often.
  static const Duration _refreshEvery = Duration(minutes: 1);

  // Form State
  final _formKey = GlobalKey<FormState>();
  final _titleCtrl = TextEditingController();
  final _agendaCtrl = TextEditingController();
  final _linkCtrl = TextEditingController();
  final _searchCtrl = TextEditingController();
  final _meetingSearchCtrl = TextEditingController();

  DateTime _selectedDateTime = _nextHalfHour(DateTime.now().add(const Duration(days: 1)));
  int _selectedDuration = 30;
  static const List<int> _durations = [15, 30, 45, 60, 90, 120];

  // Tabs State
  _MeetingTab _activeTab = _MeetingTab.upcoming;

  // Live Timer State
  late Timer _timer;
  DateTime _lastUpdated = DateTime.now();
  bool _submitting = false;

  // Data
  List<Meeting> _meetings = [];
  bool _loading = true;
  Object? _error;
  List<Colleague> _colleagues = [];
  bool _colleaguesLoading = true;
  final Set<int> _selected = {};

  /// Meetings with an action in flight, by id.
  final Set<String> _busy = {};

  MeetingService get _service => widget.service ?? MeetingService.instance;

  static DateTime _nextHalfHour(DateTime t) {
    final rounded = DateTime(t.year, t.month, t.day, t.hour, t.minute < 30 ? 30 : 0);
    return t.minute < 30 ? rounded : rounded.add(const Duration(hours: 1));
  }

  List<Colleague> get _filteredColleagues {
    final query = _searchCtrl.text.trim().toLowerCase();
    if (query.isEmpty) return _colleagues;
    return [
      for (final c in _colleagues)
        if (c.name.toLowerCase().contains(query) ||
            (c.code?.toLowerCase().contains(query) ?? false))
          c,
    ];
  }

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(() => setState(() {}));
    _meetingSearchCtrl.addListener(() => setState(() {}));
    _loadMeetings();
    _loadColleagues();
    _timer = Timer.periodic(_refreshEvery, (_) {
      if (mounted) _loadMeetings();
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    _titleCtrl.dispose();
    _agendaCtrl.dispose();
    _linkCtrl.dispose();
    _searchCtrl.dispose();
    _meetingSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadMeetings() async {
    try {
      final meetings = await _service.loadMeetings();
      if (!mounted) return;
      setState(() {
        _meetings = meetings;
        _error = null;
        _loading = false;
        _lastUpdated = DateTime.now();
      });
    } catch (e) {
      if (!mounted) return;
      // A failed background refresh keeps the list already on screen.
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _loadColleagues() async {
    try {
      final colleagues = await _service.loadColleagues();
      if (!mounted) return;
      setState(() {
        _colleagues = colleagues;
        _colleaguesLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _colleaguesLoading = false);
      _showError("Couldn't load colleagues", e);
    }
  }

  void _showError(String title, Object error) {
    ToastService.show(
      title: title,
      message: error is ApiException ? error.message : 'Please try again.',
      type: ToastType.error,
    );
  }

  void _toggleSelectAll() {
    setState(() {
      final visible = _filteredColleagues.map((c) => c.id);
      final allSelected = visible.every(_selected.contains);
      if (allSelected) {
        _selected.removeAll(visible);
      } else {
        _selected.addAll(visible);
      }
    });
  }

  Future<void> _scheduleMeeting() async {
    if (!_formKey.currentState!.validate()) return;

    if (_selected.isEmpty) {
      ToastService.show(title: 'No attendees', message: 'Please select at least one attendee.', type: ToastType.error);
      return;
    }
    if (_selectedDateTime.isBefore(DateTime.now())) {
      ToastService.show(title: 'Pick a future time', message: 'The meeting time is in the past.', type: ToastType.error);
      return;
    }

    setState(() => _submitting = true);
    try {
      final count = _selected.length;
      await _service.schedule(NewMeeting(
        title: _titleCtrl.text,
        agenda: _agendaCtrl.text,
        start: _selectedDateTime,
        duration: Duration(minutes: _selectedDuration),
        link: _linkCtrl.text,
        attendeeIds: _selected.toList(),
      ));
      if (!mounted) return;
      setState(() {
        _titleCtrl.clear();
        _agendaCtrl.clear();
        _linkCtrl.clear();
        _selected.clear();
        _activeTab = _MeetingTab.upcoming;
      });
      ToastService.show(
        title: 'Meeting Scheduled',
        message: 'Invites have been sent to $count ${count == 1 ? 'colleague' : 'colleagues'}.',
        type: ToastType.success,
      );
      await _loadMeetings();
    } catch (e) {
      _showError("Couldn't schedule", e);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// Runs a meeting action, then reloads so counts and statuses are fresh.
  Future<void> _act(Meeting meeting, Future<void> Function() action, String done) async {
    setState(() => _busy.add(meeting.id));
    try {
      await action();
      ToastService.show(title: done, message: meeting.title, type: ToastType.success);
      await _loadMeetings();
    } catch (e) {
      _showError("Couldn't update the meeting", e);
    } finally {
      if (mounted) setState(() => _busy.remove(meeting.id));
    }
  }

  Future<void> _join(Meeting meeting) async {
    setState(() => _busy.add(meeting.id));
    try {
      // Marks attendance; organisers who aren't on the invite list just join.
      if (meeting.isInvited) await _service.attend(meeting);
      final opened = await launchUrl(Uri.parse(meeting.link!), mode: LaunchMode.externalApplication);
      if (!opened) {
        ToastService.show(title: "Couldn't open the call", message: meeting.link!, type: ToastType.error);
      }
      _loadMeetings();
    } catch (e) {
      _showError("Couldn't join", e);
    } finally {
      if (mounted) setState(() => _busy.remove(meeting.id));
    }
  }

  Future<void> _cancel(Meeting meeting) async {
    final confirm = await AppConfirmDialog.show(
      context: context,
      title: 'Cancel this meeting?',
      message: '“${meeting.title}” — everyone invited will be told.',
      cancelLabel: 'Keep it',
      confirmLabel: 'Cancel meeting',
    );
    if (confirm != true || !mounted) return;
    await _act(meeting, () => _service.cancel(meeting), 'Meeting cancelled');
  }

  Future<void> _refresh() async {
    await _loadMeetings();
    if (!mounted) return;
    if (_error == null) {
      ToastService.show(title: 'Synced', message: 'Meetings are up to date.', type: ToastType.success);
    } else {
      _showError("Couldn't refresh", _error!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final gutter = responsiveValue<double>(context, mobile: 12, tablet: 20, desktop: 24);

    return AppShell(
      currentRoute: AppRoutes.myMeetings,
      title: 'My Meetings',
      titleWidget: const AppLogo(),
      body: RefreshIndicator(
        onRefresh: _loadMeetings,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 28 + context.navBarClearance),
          children: [
            _buildHeader(context),
            const SizedBox(height: _gap),
            _buildStatsRow(context),
            const SizedBox(height: _gap),
            LayoutBuilder(builder: (context, constraints) {
              final form = _buildScheduleForm(context);
              final list = _buildMeetingsList(context);

              if (constraints.maxWidth < 900) {
                // Mobile / Portrait Tablet
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [form, const SizedBox(height: _gap), list],
                );
              }
              // Web / Desktop Landscape
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 4, child: form),
                  const SizedBox(width: _gap),
                  Expanded(flex: 7, child: list),
                ],
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final titleCol = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'My Meetings',
          style: TextStyle(fontFamily: AppTypography.heading, fontSize: context.typography.headingSize(24), fontWeight: FontWeight.w800, letterSpacing: -0.4, color: context.textStrong),
        ),
        const SizedBox(height: 2),
        Text(
          'Schedule meetings, invite colleagues & track attendance',
          style: TextStyle(fontSize: 14, color: context.textSubtle),
        ),
      ],
    );

    final liveInd = _LiveIndicator(lastUpdated: _lastUpdated, onRefresh: _refresh);

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [Expanded(child: titleCol), liveInd],
    );
  }

  Widget _buildStatsRow(BuildContext context) {
    final now = DateTime.now();
    int count(bool Function(Meeting) test) => _meetings.where(test).length;

    // 4 across on tablet and web, 2 x 2 on phones.
    return ResponsiveStatGrid(
      spacing: _gap,
      minTileWidth: 150,
      children: [
        KpiCard(compact: true, label: 'Upcoming', value: '${count((m) => m.status == MeetingStatus.scheduled)}', icon: Icons.event_note_rounded, accent: AppColors.ink500),
        KpiCard(compact: true, label: 'Today', value: '${count((m) => m.isToday(now) && m.status != MeetingStatus.cancelled)}', icon: Icons.today_rounded, accent: AppColors.sky),
        KpiCard(compact: true, label: 'Live now', value: '${count((m) => m.status == MeetingStatus.ongoing)}', icon: Icons.sensors_rounded, accent: AppColors.emerald),
        KpiCard(compact: true, label: 'Awaiting your reply', value: '${count((m) => m.awaitingReply)}', icon: Icons.mark_email_unread_outlined, accent: AppColors.gold500),
      ],
    );
  }

  /// "1 hr 30 min", "2 hours", "45 min".
  static String _durationLabel(int minutes) {
    final h = minutes ~/ 60;
    final m = minutes % 60;
    if (h == 0) return '$m min';
    final hours = h == 1 ? '1 hour' : '$h hours';
    if (m == 0) return hours;
    return '${h == 1 ? '1 hr' : '$h hrs'} $m min';
  }

  /// Date & time and Duration, shown in full (never cut off with "…"):
  /// stacked when the form is narrow (phones, and the side panel on web),
  /// side by side when there is room (tablets).
  Widget _buildWhenFields(BuildContext context) {
    Widget label(String text) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        );

    final dateTime = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        label('Date & time'),
        AppDateTimeField(
          value: _selectedDateTime,
          firstDate: DateTime.now(),
          lastDate: DateTime.now().add(const Duration(days: 365)),
          format: DateFormat('EEE, d MMM yyyy · hh:mm a'),
          onChanged: (picked) => setState(() => _selectedDateTime = picked),
        ),
      ],
    );
    final duration = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        label('Duration'),
        AppDropdown<int>(
          value: _selectedDuration,
          items: [
            for (final d in _durations)
              DropdownMenuItem(value: d, child: Text(_durationLabel(d))),
          ],
          onChanged: (val) => setState(() => _selectedDuration = val!),
        ),
      ],
    );

    return LayoutBuilder(builder: (context, constraints) {
      // Below this the two fields can't show their full text side by side.
      if (constraints.maxWidth < 540) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [dateTime, const SizedBox(height: 14), duration],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 3, child: dateTime),
          const SizedBox(width: 12),
          Expanded(flex: 2, child: duration),
        ],
      );
    });
  }

  Widget _buildScheduleForm(BuildContext context) {
    final colleagues = _filteredColleagues;

    return SectionCard(
      title: 'Schedule Meeting',
      icon: Icons.event_available_outlined,
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Title', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            TextFormField(
              controller: _titleCtrl,
              decoration: const InputDecoration(hintText: 'e.g. Weekly sync'),
              validator: (v) => v == null || v.trim().isEmpty ? 'Required' : null,
            ),
            const SizedBox(height: 14),

            const Text('Agenda (optional)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            TextFormField(
              controller: _agendaCtrl,
              maxLines: 2,
              decoration: const InputDecoration(hintText: 'What will you discuss?'),
            ),
            const SizedBox(height: 14),

            _buildWhenFields(context),
            const SizedBox(height: 14),

            const Text('Meeting link (optional)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            TextFormField(
              controller: _linkCtrl,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(hintText: 'https://... (Zoom, Meet, Teams)'),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(Icons.auto_awesome_rounded, size: 12, color: context.textSubtle),
                const SizedBox(width: 4),
                Expanded(
                  child: Text('Leave empty to auto-generate a video call.', style: TextStyle(fontSize: 11, color: context.textSubtle)),
                ),
              ],
            ),
            const SizedBox(height: 20),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _selected.isEmpty ? 'Attendees' : 'Attendees (${_selected.length} selected)',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                TextButton(
                  onPressed: colleagues.isEmpty ? null : _toggleSelectAll,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    foregroundColor: AppColors.ink500,
                  ),
                  child: Text(
                    colleagues.isNotEmpty && colleagues.every((c) => _selected.contains(c.id))
                        ? 'Clear all'
                        : 'Select all',
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),

            // Search Attendees
            TextFormField(
              controller: _searchCtrl,
              decoration: InputDecoration(
                hintText: 'Search name or code',
                prefixIcon: const Icon(Icons.search_rounded, size: 18),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                filled: true,
                fillColor: context.isDarkMode ? AppColors.ink950 : Colors.white,
              ),
            ),
            const SizedBox(height: 8),

            // Attendees List (Bounded height)
            Container(
              height: 220,
              decoration: BoxDecoration(
                border: Border.all(color: context.hairline),
                borderRadius: BorderRadius.circular(10),
              ),
              child: _colleaguesLoading
                  ? const AppLoader(size: 56)
                  : colleagues.isEmpty
                      ? Center(child: Text('No attendees found.', style: TextStyle(color: context.textSubtle)))
                      : ListView.builder(
                          itemCount: colleagues.length,
                          itemBuilder: (context, index) {
                            final colleague = colleagues[index];
                            return CheckboxListTile(
                              value: _selected.contains(colleague.id),
                              onChanged: (val) => setState(() {
                                if (val == true) {
                                  _selected.add(colleague.id);
                                } else {
                                  _selected.remove(colleague.id);
                                }
                              }),
                              activeColor: AppColors.ink500,
                              controlAffinity: ListTileControlAffinity.leading,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                              dense: true,
                              visualDensity: VisualDensity.compact,
                              title: Row(
                                children: [
                                  UserAvatar(
                                    name: colleague.name,
                                    avatarUrl: colleague.avatarUrl,
                                    radius: 12,
                                    backgroundColor: AppColors.ink100,
                                    textStyle: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: AppColors.ink600),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(colleague.name, style: TextStyle(fontSize: 13, color: context.textStrong, fontWeight: FontWeight.w500)),
                                  ),
                                  if (colleague.code != null)
                                    Text(colleague.code!, style: TextStyle(fontSize: 11, color: context.textSubtle)),
                                ],
                              ),
                            );
                          },
                        ),
            ),
            const SizedBox(height: 20),

            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                onPressed: _submitting ? null : _scheduleMeeting,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.ink500,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: AppColors.ink500.withValues(alpha: 0.5),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  elevation: 0,
                ),
                icon: _submitting
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.send_rounded, size: 18),
                label: Text(_submitting ? 'Scheduling...' : 'Schedule & invite', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Meeting> get _visibleMeetings {
    final query = _meetingSearchCtrl.text.trim().toLowerCase();
    final list = [
      for (final m in _meetings)
        if (_activeTab.includes(m) &&
            (query.isEmpty ||
                m.title.toLowerCase().contains(query) ||
                (m.agenda?.toLowerCase().contains(query) ?? false) ||
                (m.organizer?.toLowerCase().contains(query) ?? false)))
          m,
    ];
    // Upcoming reads soonest first; the rest newest first, as sent.
    if (_activeTab == _MeetingTab.upcoming) {
      list.sort((a, b) => a.start.compareTo(b.start));
    }
    return list;
  }

  Widget _buildMeetingsList(BuildContext context) {
    final tabs = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final tab in _MeetingTab.values)
            _buildTab(tab, _meetings.where(tab.includes).length),
        ],
      ),
    );
    final search = TextField(
      controller: _meetingSearchCtrl,
      decoration: const InputDecoration(
        hintText: 'Search meetings',
        prefixIcon: Icon(Icons.search_rounded, size: 18),
        contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      ),
    );
    final meetings = _visibleMeetings;

    // Plain AccentCard: the tabs row below is this card's header.
    return AccentCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Tabs Header: search beside the tabs when there's room, under them on phones.
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
            child: LayoutBuilder(builder: (context, constraints) {
              if (constraints.maxWidth < 560) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [tabs, const SizedBox(height: 10), search],
                );
              }
              return Row(
                children: [
                  Expanded(child: tabs),
                  const SizedBox(width: 12),
                  SizedBox(width: 220, child: search),
                ],
              );
            }),
          ),
          Divider(height: 1, color: context.hairline),
          if (meetings.isEmpty)
            _buildEmptyState(context)
          else
            for (var i = 0; i < meetings.length; i++) ...[
              if (i > 0) Divider(height: 1, color: context.hairline),
              _MeetingTile(
                meeting: meetings[i],
                busy: _busy.contains(meetings[i].id),
                onJoin: () => _join(meetings[i]),
                onAccept: () => _act(meetings[i],
                    () => _service.respond(meetings[i], MeetingResponse.accepted), 'Invitation accepted'),
                onDecline: () => _act(meetings[i],
                    () => _service.respond(meetings[i], MeetingResponse.declined), 'Invitation declined'),
                onCancel: () => _cancel(meetings[i]),
              ),
            ],
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final error = _error;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: 24,
        vertical: responsiveValue<double>(context, mobile: 48, tablet: 72, desktop: 120),
      ),
      child: _loading
          ? const AppLoader(message: 'Loading meetings…')
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: context.subtleFill,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.event_busy_outlined, size: 32, color: context.textSubtle.withValues(alpha: 0.6)),
                ),
                const SizedBox(height: 16),
                Text(
                  error != null
                      ? "Couldn't load your meetings"
                      : 'No ${_activeTab.label.toLowerCase()} meetings',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: context.textStrong),
                ),
                const SizedBox(height: 6),
                Text(
                  error != null
                      ? (error is ApiException ? error.message : 'Check your connection and try again.')
                      : 'Use the form to schedule one and invite colleagues.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, color: context.textSubtle),
                ),
                if (error != null)
                  TextButton(onPressed: _loadMeetings, child: const Text('Try again')),
              ],
            ),
    );
  }

  Widget _buildTab(_MeetingTab tab, int count) {
    final isSelected = _activeTab == tab;
    final color = isSelected ? AppColors.ink600 : context.textSubtle;
    final bgColor = isSelected ? AppColors.ink50 : Colors.transparent;

    return InkWell(
      onTap: () => setState(() => _activeTab = tab),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        margin: const EdgeInsets.only(right: 8),
        decoration: BoxDecoration(
          color: context.isDarkMode && isSelected ? AppColors.ink800 : bgColor,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Icon(tab.icon, size: 16, color: color),
            const SizedBox(width: 6),
            Text(tab.label, style: TextStyle(fontSize: 13, fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500, color: color)),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: isSelected ? AppColors.ink500 : context.mutedFill,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '$count',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: isSelected ? Colors.white : context.textStrong),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// MEETING TILE
// ---------------------------------------------------------------------------

/// One meeting: when, who and the actions that make sense right now —
/// Join near the start, Accept/Decline for invitees, Cancel for organisers.
class _MeetingTile extends StatelessWidget {
  final Meeting meeting;
  final bool busy;
  final VoidCallback onJoin;
  final VoidCallback onAccept;
  final VoidCallback onDecline;
  final VoidCallback onCancel;

  const _MeetingTile({
    required this.meeting,
    required this.busy,
    required this.onJoin,
    required this.onAccept,
    required this.onDecline,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final m = meeting;
    final now = DateTime.now();
    final when = '${DateFormat('EEE d MMM, hh:mm a').format(m.start)} · ${m.duration.inMinutes} min';
    final counts = [
      '${m.inviteeCount} invited',
      if (m.acceptedCount > 0) '${m.acceptedCount} accepted',
      if (m.declinedCount > 0) '${m.declinedCount} declined',
      if (m.attendedCount > 0) '${m.attendedCount} attended',
    ].join(' · ');
    final canAnswer = m.isInvited && m.status.isOpen;
    final cancellable = m.isOrganizer && m.status.isOpen;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  m.title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: context.textStrong,
                    decoration: m.status == MeetingStatus.cancelled ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _StatusChip(status: m.status),
            ],
          ),
          const SizedBox(height: 6),
          _line(context, Icons.schedule_rounded, when),
          _line(context, Icons.person_outline_rounded,
              m.isOrganizer ? 'Organised by you' : 'Organised by ${m.organizer ?? '—'}'),
          _line(context, Icons.group_outlined, counts),
          if (m.location != null) _line(context, Icons.place_outlined, m.location!),
          if (m.agenda != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                m.agenda!,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: context.textBody),
              ),
            ),
          if (m.myResponse != null && !canAnswer || m.attended)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                m.attended ? 'You attended' : 'You ${m.myResponse!.label.toLowerCase()}',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: context.textSubtle),
              ),
            ),
          if (busy)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else if (m.canJoin(now) || canAnswer || cancellable)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (m.canJoin(now))
                    FilledButton.icon(
                      onPressed: onJoin,
                      style: FilledButton.styleFrom(backgroundColor: AppColors.emerald),
                      icon: const Icon(Icons.videocam_rounded, size: 18),
                      label: const Text('Join'),
                    ),
                  if (canAnswer && m.myResponse != MeetingResponse.accepted)
                    OutlinedButton.icon(
                      onPressed: onAccept,
                      icon: const Icon(Icons.check_rounded, size: 18),
                      label: const Text('Accept'),
                    ),
                  if (canAnswer && m.myResponse != MeetingResponse.declined)
                    OutlinedButton.icon(
                      onPressed: onDecline,
                      icon: const Icon(Icons.close_rounded, size: 18),
                      label: const Text('Decline'),
                    ),
                  if (cancellable)
                    TextButton(
                      onPressed: onCancel,
                      style: TextButton.styleFrom(foregroundColor: AppColors.kDanger),
                      child: const Text('Cancel meeting'),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _line(BuildContext context, IconData icon, String text) => Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Row(
          children: [
            Icon(icon, size: 14, color: context.textSubtle),
            const SizedBox(width: 6),
            Expanded(
              child: Text(text, style: TextStyle(fontSize: 12.5, color: context.textSubtle)),
            ),
          ],
        ),
      );
}

class _StatusChip extends StatelessWidget {
  final MeetingStatus status;
  const _StatusChip({required this.status});

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      MeetingStatus.scheduled => AppColors.ink500,
      MeetingStatus.ongoing => AppColors.emerald,
      MeetingStatus.completed => AppColors.slate500,
      MeetingStatus.cancelled => AppColors.kDanger,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: context.isDarkMode ? 0.3 : 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        status.label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: context.isDarkMode ? Colors.white : color,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// SHARED WIDGETS
// ---------------------------------------------------------------------------

class _LiveIndicator extends StatelessWidget {
  final DateTime lastUpdated;
  final VoidCallback onRefresh;

  const _LiveIndicator({required this.lastUpdated, required this.onRefresh});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: const BoxDecoration(color: Colors.green, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          'Live · updated ${DateFormat('hh:mm a').format(lastUpdated).toLowerCase()}',
          style: TextStyle(fontSize: 12, color: context.textSubtle),
        ),
        const SizedBox(width: 8),
        InkWell(
          onTap: onRefresh,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Icon(Icons.refresh_rounded, size: 14, color: context.textSubtle),
          ),
        ),
      ],
    );
  }
}
