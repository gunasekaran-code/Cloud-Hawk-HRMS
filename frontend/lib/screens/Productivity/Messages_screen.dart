import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../models/message_model.dart';
import '../../routes/app_routes.dart';
import '../../services/api_client.dart';
import '../../services/message_service.dart';
import '../../services/shell_session.dart';
import '../../theme/app_theme.dart';
import '../../theme/glass_toast.dart';
import '../../utils/responsive.dart';
import '../../widgets/accent_card.dart';
import '../../widgets/app_loader.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/app_upload.dart';
import '../../widgets/user_avatar.dart';

bool _isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

String _formatTime(DateTime t) => DateFormat('H:mm').format(t);

/// "Today", "Yesterday" or "Monday 7 Sep" for the chips between days.
String _formatDay(DateTime t) {
  final now = DateTime.now();
  if (_isSameDay(t, now)) return 'Today';
  if (_isSameDay(t, now.subtract(const Duration(days: 1)))) return 'Yesterday';
  return DateFormat('EEEE d MMM').format(t);
}

/// Time for today's messages, otherwise a short date, for the chat list.
String _formatListDate(DateTime t) {
  final now = DateTime.now();
  if (_isSameDay(t, now)) return _formatTime(t);
  if (_isSameDay(t, now.subtract(const Duration(days: 1)))) return 'Yesterday';
  return DateFormat('d MMM').format(t);
}

/// The brand blue as a soft diagonal, for the user's own bubbles and the
/// send button.
const LinearGradient _inkGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [AppColors.ink500, AppColors.ink600],
);

/// Brand-blue tint behind selected rows and icon chips.
Color _inkTint(BuildContext context) =>
    AppColors.ink500.withValues(alpha: context.isDarkMode ? 0.22 : 0.10);

String _errorText(Object error, String fallback) =>
    error is ApiException ? error.message : fallback;

/// Opens an attachment, phone number or email in the right app.
Future<void> _launch(String url) async {
  final opened =
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  if (!opened) {
    ToastService.show(
        title: "Couldn't open it",
        message: 'Please try again.',
        type: ToastType.error);
  }
}

// ---------------------------------------------------------------------------
// MAIN SCREEN
// ---------------------------------------------------------------------------

class MessagesScreen extends StatefulWidget {
  /// Defaults to [MessageService.instance].
  final MessageService? service;

  const MessagesScreen({super.key, this.service});

  @override
  State<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends State<MessagesScreen> {
  /// How often the chat list checks for new messages.
  static const Duration _inboxPoll = Duration(seconds: 20);

  String? _selectedChatId;
  String _query = '';

  ChatInbox _inbox = ChatInbox.empty;
  bool _loading = true;
  Object? _error;
  Timer? _poll;

  MessageService get _service => widget.service ?? MessageService.instance;

  ChatContact? get _selectedChat =>
      _inbox.contacts.where((c) => c.id == _selectedChatId).firstOrNull;

  /// Chats matching the search, in the server's order: most recent
  /// conversation first.
  List<ChatContact> get _visibleContacts {
    final q = _query.trim().toLowerCase();
    return [
      for (final c in _inbox.contacts)
        if (q.isEmpty || c.name.toLowerCase().contains(q)) c,
    ];
  }

  @override
  void initState() {
    super.initState();
    _loadInbox();
    _poll = Timer.periodic(_inboxPoll, (_) => _loadInbox());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _loadInbox() async {
    try {
      final inbox = await _service.loadInbox();
      if (!mounted) return;
      setState(() {
        _inbox = inbox;
        _error = null;
        _loading = false;
      });
      ShellSession.unreadMessages.value = inbox.unreadTotal;
    } catch (e) {
      if (!mounted) return;
      // A background refresh failing keeps the list already on screen.
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  void _select(ChatContact contact) =>
      setState(() => _selectedChatId = contact.id);

  Future<void> _openNewGroupSheet() async {
    final people = [
      for (final c in _inbox.contacts)
        if (!c.isGroup) c
    ];
    final groupId = await AppBottomSheet.show<String>(
      context: context,
      title: 'New Group',
      subtitle: 'Name the group and pick its members',
      icon: Icons.group_rounded,
      // Full width on phones; a centred, narrower sheet on tablet and web.
      maxWidth: responsiveValue<double>(context,
          mobile: 600, tablet: 560, desktop: 520),
      builder: (_) => _NewGroupBottomSheet(people: people, service: _service),
    );
    if (groupId == null || !mounted) return;
    await _loadInbox();
    if (mounted) setState(() => _selectedChatId = groupId);
  }

  @override
  Widget build(BuildContext context) {
    final gutter = responsiveValue<double>(
      context,
      mobile: 0, // Full bleed on mobile for the chat list
      tablet: 20,
      desktop: 24,
    );
    // An open chat that replaces the list (phones, narrow tablets) takes the
    // whole screen: no app bar or floating nav, the chat header has a back
    // button. Mirrors the `isSplit` check below; the web keeps its sidebar.
    final chatFullScreen = _selectedChat != null &&
        !context.isDesktop &&
        context.screenWidth - gutter * 2 < 800;

    return AppShell(
      currentRoute: AppRoutes.messages,
      title: 'Messages',
      titleWidget: const AppLogo(),
      fullScreen: chatFullScreen,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final contentWidth = constraints.maxWidth - gutter * 2;
          final isSplit = contentWidth >= 800;
          final chat = _selectedChat;

          // Narrow screens show either the list or the open chat, never both.
          if (!isSplit && chat != null) {
            final vertical = gutter == 0 ? 0.0 : 16.0;
            return PopScope(
              canPop: false,
              onPopInvokedWithResult: (didPop, _) {
                if (!didPop) setState(() => _selectedChatId = null);
              },
              child: Padding(
                // No nav bar over an open chat (see `fullScreen` above), so
                // the message box sits at the very bottom.
                padding: EdgeInsets.fromLTRB(gutter, vertical, gutter, vertical),
                child: _buildChatView(
                  chat,
                  framed: gutter > 0,
                  onBack: () => setState(() => _selectedChatId = null),
                ),
              ),
            );
          }

          // List only (phones): the card runs to the bottom of the screen,
          // behind the floating nav bar, and the list itself gets the room to
          // scroll its last person clear of the bar. Split view keeps the
          // whole layout above the bar for the chat's message box.
          final sidebar = _buildSidebar(
            context,
            listBottomInset: isSplit ? 0 : context.navBarClearance + 16,
          );

          return Padding(
            padding: EdgeInsets.fromLTRB(gutter, 16, gutter,
                isSplit ? 28 + context.navBarClearance : 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding:
                      EdgeInsets.symmetric(horizontal: gutter == 0 ? 16 : 0),
                  child: _buildHeader(context),
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: isSplit
                      // Tablet/Web: Split view
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(
                                width: contentWidth < 1100 ? 300 : 340,
                                child: sidebar),
                            const SizedBox(width: 20),
                            Expanded(
                              child: chat == null
                                  ? _buildEmptyChatView(context)
                                  : _buildChatView(chat, framed: true),
                            ),
                          ],
                        )
                      // Mobile Portrait: Just show the chat list
                      : sidebar,
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildChatView(ChatContact chat,
      {required bool framed, VoidCallback? onBack}) {
    return _ChatView(
      key: ValueKey(chat.id),
      contact: chat,
      service: _service,
      framed: framed,
      onBack: onBack,
      // Sending or reading changes the list's previews and unread counts.
      onActivity: _loadInbox,
    );
  }

  Widget _buildHeader(BuildContext context) {
    final isMobile = responsiveValue<bool>(context,
        mobile: true, tablet: false, desktop: false);

    final titleColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Messages',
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
          'Chat with colleagues & groups in real time',
          style: TextStyle(fontSize: 14, color: context.textSubtle),
        ),
      ],
    );

    final newGroupBtn = ElevatedButton.icon(
      onPressed: _openNewGroupSheet,
      style: ElevatedButton.styleFrom(
        backgroundColor:
            AppColors.ink500, // Matches the blue button in the design
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      icon: const Icon(Icons.group_add_rounded, size: 18),
      label: const Text('New Group',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
    );

    if (isMobile) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: titleColumn),
          newGroupBtn,
        ],
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        titleColumn,
        newGroupBtn,
      ],
    );
  }

  /// [listBottomInset] is extra space after the last chat so it can scroll
  /// above anything floating over the bottom of the list.
  Widget _buildSidebar(BuildContext context, {double listBottomInset = 0}) {
    final contacts = _visibleContacts;
    final dark = context.isDarkMode;

    return AccentCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 20, 18, 12),
            child: Row(
              children: [
                Text(
                  'Chats',
                  style: TextStyle(
                    fontFamily: AppTypography.heading,
                    fontSize: context.typography.headingSize(17),
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                    color: context.textStrong,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: _inkTint(context),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    '${_inbox.contacts.length}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: dark ? AppColors.ink200 : AppColors.ink600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            child: TextField(
              onChanged: (value) => setState(() => _query = value),
              style: TextStyle(fontSize: 14, color: context.textStrong),
              decoration: InputDecoration(
                hintText: 'Search people & groups',
                hintStyle: TextStyle(fontSize: 14, color: context.textSubtle),
                prefixIcon: Icon(Icons.search_rounded,
                    size: 20, color: context.textSubtle),
                isDense: true,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                filled: true,
                fillColor: context.subtleFill,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide:
                      const BorderSide(color: AppColors.ink400, width: 1.4),
                ),
              ),
            ),
          ),
          Expanded(
            child: contacts.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: _loading
                          ? const AppLoader(message: 'Loading chats…')
                          : Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _error != null
                                      ? _errorText(
                                          _error!, "Couldn't load your chats.")
                                      : _query.trim().isNotEmpty
                                          ? 'No chats match "$_query"'
                                          : 'No colleagues to chat with yet.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      fontSize: 13, color: context.textSubtle),
                                ),
                                if (_error != null)
                                  TextButton(
                                      onPressed: _loadInbox,
                                      child: const Text('Try again')),
                              ],
                            ),
                    ),
                  )
                : ListView.builder(
                    padding:
                        EdgeInsets.fromLTRB(8, 2, 8, 10 + listBottomInset),
                    itemCount: contacts.length,
                    itemBuilder: (context, index) =>
                        _buildContactTile(context, contacts[index]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildContactTile(BuildContext context, ChatContact contact) {
    final dark = context.isDarkMode;
    final isSelected = _selectedChatId == contact.id;
    final last = contact.last;
    final accent = dark ? AppColors.ink200 : AppColors.ink600;
    final unread = isSelected ? 0 : contact.unread;

    String? preview;
    if (last != null) {
      final sender = last.senderId == _service.myUserId
          ? 'You'
          : contact.isGroup
              ? last.senderName?.split(' ').first
              : null;
      preview = sender == null ? last.text : '$sender: ${last.text}';
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: isSelected ? _inkTint(context) : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: () => _select(contact),
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            child: Row(
              children: [
                _ChatAvatar(contact: contact, radius: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              contact.name,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: isSelected ? accent : context.textStrong,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (last != null)
                            Text(
                              _formatListDate(last.at),
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: isSelected || unread > 0
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: isSelected || unread > 0
                                    ? accent
                                    : context.textSubtle,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Expanded(
                            child: preview != null
                                ? Text(
                                    preview,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: unread > 0
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                      color: unread > 0
                                          ? context.textStrong
                                          : context.textBody,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  )
                                : Text(
                                    contact.isGroup
                                        ? '${contact.memberCount} members'
                                        : contact.role ?? '',
                                    style: TextStyle(
                                        fontSize: 12.5,
                                        fontStyle: FontStyle.italic,
                                        color: context.textSubtle),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                          ),
                          if (unread > 0)
                            Container(
                              margin: const EdgeInsets.only(left: 6),
                              constraints: const BoxConstraints(minWidth: 20),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppColors.ink500,
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(
                                unread > 99 ? '99+' : '$unread',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyChatView(BuildContext context) {
    final dark = context.isDarkMode;

    return AccentCard(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                  color: _inkTint(context), shape: BoxShape.circle),
              child: Icon(
                Icons.forum_outlined,
                size: 40,
                color: dark ? AppColors.ink200 : AppColors.ink500,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'Your messages',
              style: TextStyle(
                  fontFamily: AppTypography.heading,
                  fontSize: context.typography.headingSize(19),
                  fontWeight: FontWeight.w800,
                  color: context.textStrong),
            ),
            const SizedBox(height: 6),
            Text(
              'Pick a chat on the left, or start a group with your team.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: context.textSubtle),
            ),
            const SizedBox(height: 20),
            OutlinedButton.icon(
              onPressed: _openNewGroupSheet,
              style: OutlinedButton.styleFrom(
                foregroundColor: dark ? AppColors.ink200 : AppColors.ink600,
                side: BorderSide(
                    color: dark ? AppColors.ink700 : AppColors.ink200,
                    width: 1.4),
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              icon: const Icon(Icons.group_add_rounded, size: 18),
              label: const Text('Start a group',
                  style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// AVATAR
// ---------------------------------------------------------------------------

/// The group's photo or the company logo for groups, photo or initials for
/// people, with an online/offline dot for people.
class _ChatAvatar extends StatelessWidget {
  final ChatContact contact;
  final double radius;

  const _ChatAvatar({
    required this.contact,
    required this.radius,
  });

  @override
  Widget build(BuildContext context) {
    final dark = context.isDarkMode;
    final dotSize = (radius * 0.5).clamp(10.0, 18.0);

    final avatar = contact.isGroup && contact.avatarUrl == null
        ? Container(
            width: radius * 2,
            height: radius * 2,
            padding: EdgeInsets.all(radius * 0.25),
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: context.hairline),
            ),
            child: Image.asset('assets/images/logo_wordmark.png', fit: BoxFit.contain),
          )
        : UserAvatar(
            name: contact.name,
            avatarUrl: contact.avatarUrl,
            radius: radius,
            backgroundColor: dark ? AppColors.ink700 : AppColors.ink100,
            textStyle: TextStyle(
              fontSize: radius * 0.7,
              fontWeight: FontWeight.w700,
              color: dark ? AppColors.ink100 : AppColors.ink600,
            ),
          );

    if (contact.isGroup) return avatar;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        avatar,
        Positioned(
          right: 0,
          bottom: 0,
          child: Container(
            width: dotSize,
            height: dotSize,
            decoration: BoxDecoration(
              // Green dot for online, grey for offline
              color: contact.isOnline ? AppColors.emerald : AppColors.slate300,
              shape: BoxShape.circle,
              border: Border.all(
                  color: dark ? AppColors.ink900 : Colors.white, width: 2),
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// CHAT VIEW
// ---------------------------------------------------------------------------

const List<String> _emojis = [
  '😀',
  '😂',
  '😊',
  '😍',
  '😎',
  '🤔',
  '😅',
  '😢',
  '😡',
  '😴',
  '👍',
  '👎',
  '👏',
  '🙏',
  '💪',
  '🙌',
  '🤝',
  '👀',
  '🎉',
  '🔥',
  '❤️',
  '💯',
  '✅',
  '❌',
  '⭐',
  '💡',
  '🚀',
  '📌',
  '📎',
  '📅',
  '☕',
  '🍕',
];

/// One open conversation: header, messages grouped by day, and the composer.
///
/// The info panel docks beside the messages when there's room (web and
/// landscape tablets) and opens as an [AppBottomSheet] otherwise.
class _ChatView extends StatefulWidget {
  final ChatContact contact;
  final MessageService service;

  /// Called after sending, and when opening the chat read new messages, so
  /// the chat list can refresh its previews and unread counts.
  final VoidCallback onActivity;

  /// Shows a back arrow; set when the chat replaces the list on narrow screens.
  final VoidCallback? onBack;

  /// Rounded, bordered card; off when the chat runs edge to edge on phones.
  final bool framed;

  const _ChatView({
    super.key,
    required this.contact,
    required this.service,
    required this.onActivity,
    this.onBack,
    this.framed = true,
  });

  @override
  State<_ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<_ChatView> {
  static const double _infoPanelWidth = 300;
  static const double _minWidthForDockedInfo = 760;

  /// How often an open chat checks for new messages.
  static const Duration _threadPoll = Duration(seconds: 5);

  final TextEditingController _messageCtrl = TextEditingController();
  late final FocusNode _messageFocus = FocusNode(onKeyEvent: _handleKey);

  bool _showInfo = false;
  bool _showEmoji = false;
  bool _canDockInfo = false;

  ChatThread? _thread;
  Object? _error;
  bool _sending = false;
  Timer? _poll;

  ChatContact get _contact => widget.contact;
  int get _me => widget.service.myUserId;
  List<ChatMessage> get _messages => _thread?.messages ?? const [];

  List<ChatGroupMember> get _members {
    final members = [...?_thread?.members];
    members
        .sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return members;
  }

  bool get _online =>
      !_contact.isGroup && (_thread?.peer?.isOnline ?? _contact.isOnline);

  String get _subtitle {
    if (_contact.isGroup) {
      if (_thread == null) return '${_contact.memberCount} members';
      final online = _members.where((m) => m.id != _me && m.isOnline).length;
      return '${_members.length} members · $online online';
    }
    final peer = _thread?.peer;
    return presenceLabel(
      online: _online,
      lastSeen: peer?.lastSeen ?? _contact.lastSeen,
    );
  }

  @override
  void initState() {
    super.initState();
    _messageCtrl.addListener(() => setState(() {}));
    _load();
    _poll = Timer.periodic(_threadPoll, (_) => _load());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _messageCtrl.dispose();
    _messageFocus.dispose();
    super.dispose();
  }

  /// Loads the thread; the server marks it read as it answers.
  Future<void> _load() async {
    final previous = _thread;
    try {
      final thread = await widget.service.loadThread(_contact);
      if (!mounted) return;
      setState(() {
        _thread = thread;
        _error = null;
      });
      ShellSession.unreadMessages.value = thread.unreadTotal;
      final openedUnread = previous == null && _contact.unread > 0;
      final gotNew = previous != null &&
          thread.messages.length != previous.messages.length;
      if (openedUnread || gotNew) widget.onActivity();
    } catch (e) {
      // A failed poll keeps the messages already on screen.
      if (mounted) setState(() => _error = e);
    }
  }

  /// Enter sends and Shift+Enter adds a line on hardware keyboards; phone
  /// keyboards keep their return key for new lines and use the send button.
  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    final isEnter = event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter;
    if (event is KeyDownEvent &&
        isEnter &&
        !HardwareKeyboard.instance.isShiftPressed) {
      _send();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _send() async {
    final text = _messageCtrl.text.trim();
    if (text.isEmpty) return;
    await _deliver(text: text);
    _messageFocus.requestFocus();
  }

  /// Sends a photo, with whatever is typed as its caption.
  Future<void> _attach() async {
    if (_sending) return;
    final file = await AppUpload.showImagePickerModal(
      context,
      title: 'Send a photo',
      successMessage: null,
      enableCrop: false,
    );
    if (file == null || !mounted) return;
    final bytes = await file.readAsBytes();
    await _deliver(
      text: _messageCtrl.text.trim(),
      attachment: bytes,
      attachmentName: file.name,
    );
  }

  Future<void> _deliver({
    required String text,
    Uint8List? attachment,
    String? attachmentName,
  }) async {
    if (_sending) return;
    setState(() => _sending = true);
    try {
      final message = await widget.service.send(
        _contact,
        text: text,
        attachment: attachment,
        attachmentName: attachmentName,
      );
      if (!mounted) return;
      _messageCtrl.clear();
      final thread = _thread;
      // A poll may already have brought it in.
      if (!_messages.any((m) => m.id == message.id)) {
        setState(() => _thread = ChatThread(
              messages: [..._messages, message],
              peer: thread?.peer,
              members: thread?.members ?? const [],
              unreadTotal: thread?.unreadTotal ?? 0,
            ));
      }
      widget.onActivity();
    } catch (e) {
      ToastService.show(
        title: "Couldn't send",
        message: _errorText(e, 'Please try again.'),
        type: ToastType.error,
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _insertEmoji(String emoji) {
    final value = _messageCtrl.value;
    final selection = value.selection;
    final start = selection.isValid ? selection.start : value.text.length;
    final end = selection.isValid ? selection.end : value.text.length;
    _messageCtrl.value = TextEditingValue(
      text: value.text.replaceRange(start, end, emoji),
      selection: TextSelection.collapsed(offset: start + emoji.length),
    );
  }

  void _openInfo() {
    if (_canDockInfo) {
      setState(() => _showInfo = !_showInfo);
      return;
    }
    AppBottomSheet.show<void>(
      context: context,
      title: _contact.isGroup ? 'Group info' : 'Contact info',
      icon: _contact.isGroup ? Icons.group_rounded : Icons.person_rounded,
      builder: (_) => _ChatInfo(
        contact: _contact,
        peer: _thread?.peer,
        members: _members,
        subtitle: _subtitle,
        meId: _me,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = context.isDarkMode;

    return LayoutBuilder(
      builder: (context, constraints) {
        _canDockInfo = constraints.maxWidth >= _minWidthForDockedInfo;
        final dockInfo = _showInfo && _canDockInfo;
        final messagesWidth =
            constraints.maxWidth - (dockInfo ? _infoPanelWidth + 1 : 0);

        final chat = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHeader(context),
            Divider(height: 1, color: context.hairline),
            // A faint wash behind the bubbles sets them apart from the
            // header and composer.
            Expanded(
              child: ColoredBox(
                color: context.subtleFill.withValues(alpha: dark ? 0.35 : 0.55),
                child: _buildMessageList(context, messagesWidth),
              ),
            ),
            if (_showEmoji) _buildEmojiPanel(context),
            _buildComposer(context),
          ],
        );

        final content = dockInfo
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: chat),
                  VerticalDivider(width: 1, color: context.hairline),
                  SizedBox(
                      width: _infoPanelWidth, child: _buildInfoPanel(context)),
                ],
              )
            : chat;

        // Card on tablet and web; edge to edge on phones.
        if (widget.framed)
          return AccentCard(padding: EdgeInsets.zero, child: content);
        return ColoredBox(color: context.cardSurface, child: content);
      },
    );
  }

  Widget _buildHeader(BuildContext context) {
    final dark = context.isDarkMode;
    final online = _online;
    final infoActive = _showInfo && _canDockInfo;

    return Padding(
      padding: EdgeInsets.fromLTRB(widget.onBack != null ? 4 : 18, 14, 14, 12),
      child: Row(
        children: [
          if (widget.onBack != null)
            IconButton(
              tooltip: 'Back',
              onPressed: widget.onBack,
              icon: Icon(Icons.arrow_back_rounded, color: context.textStrong),
            ),
          _ChatAvatar(contact: _contact, radius: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _contact.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTypography.heading,
                    fontSize: context.typography.headingSize(16.5),
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                    color: context.textStrong,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    if (online) ...[
                      Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                            color: AppColors.emerald, shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 5),
                    ],
                    Flexible(
                      child: Text(
                        _subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight:
                              online ? FontWeight.w600 : FontWeight.w500,
                          color:
                              online ? AppColors.emerald : context.textSubtle,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: _contact.isGroup ? 'Group info' : 'Contact info',
            onPressed: _openInfo,
            style: IconButton.styleFrom(
              backgroundColor:
                  infoActive ? AppColors.ink500 : _inkTint(context),
              foregroundColor: infoActive
                  ? Colors.white
                  : (dark ? AppColors.ink200 : AppColors.ink600),
            ),
            icon: const Icon(Icons.info_outline_rounded, size: 20),
          ),
        ],
      ),
    );
  }

  Widget _buildMessageList(BuildContext context, double width) {
    final messages = _messages;

    if (messages.isEmpty) {
      final error = _error;
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: _thread == null && error == null
              ? const AppLoader(message: 'Loading messages…')
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _thread == null && error != null
                          ? _errorText(error, "Couldn't load this chat.")
                          : 'No messages yet. Say hi 👋',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 14, color: context.textSubtle),
                    ),
                    if (_thread == null && error != null)
                      TextButton(
                          onPressed: _load, child: const Text('Try again')),
                  ],
                ),
        ),
      );
    }

    final horizontal = width < Breakpoints.tablet ? 12.0 : 24.0;
    final bubbleMaxWidth = math.min((width - horizontal * 2) * 0.78, 560.0);

    final items = <Widget>[];
    for (var i = 0; i < messages.length; i++) {
      final message = messages[i];
      final previous = i > 0 ? messages[i - 1] : null;
      final next = i + 1 < messages.length ? messages[i + 1] : null;
      final newDay =
          previous == null || !_isSameDay(previous.sentAt, message.sentAt);
      if (newDay) items.add(_buildDayChip(context, message.sentAt));

      final mine = message.senderId == _me;
      // Back-to-back messages from one sender on one day read as a group:
      // tighter spacing, and only the last bubble gets the tail.
      final startsGroup = newDay || previous.senderId != message.senderId;
      final endsGroup = next == null ||
          next.senderId != message.senderId ||
          !_isSameDay(next.sentAt, message.sentAt);
      items.add(_buildBubble(
        context,
        message,
        mine: mine,
        // Name the sender in groups whenever someone else starts talking.
        senderName: _contact.isGroup && !mine && startsGroup
            ? message.senderName
            : null,
        maxWidth: bubbleMaxWidth,
        startsGroup: startsGroup,
        endsGroup: endsGroup,
      ));
    }

    // Reversed so the list opens at, and stays pinned to, the newest message.
    return ListView.builder(
      reverse: true,
      padding: EdgeInsets.symmetric(horizontal: horizontal, vertical: 16),
      itemCount: items.length,
      itemBuilder: (context, index) => items[items.length - 1 - index],
    );
  }

  Widget _buildDayChip(BuildContext context, DateTime day) {
    return Center(
      child: Container(
        margin: const EdgeInsets.only(top: 14, bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: context.cardSurface,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: context.hairline),
        ),
        child: Text(
          _formatDay(day),
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.2,
            color: context.textSubtle,
          ),
        ),
      ),
    );
  }

  Widget _buildBubble(
    BuildContext context,
    ChatMessage message, {
    required bool mine,
    required double maxWidth,
    required bool startsGroup,
    required bool endsGroup,
    String? senderName,
  }) {
    final dark = context.isDarkMode;
    const big = Radius.circular(18);
    const tail = Radius.circular(6);

    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Container(
          margin: EdgeInsets.only(top: startsGroup ? 8 : 2),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
          decoration: BoxDecoration(
            gradient: mine ? _inkGradient : null,
            color: mine ? null : (dark ? AppColors.ink800 : Colors.white),
            border: mine ? null : Border.all(color: context.hairline),
            borderRadius: BorderRadius.only(
              topLeft: big,
              topRight: big,
              bottomLeft: !mine && endsGroup ? tail : big,
              bottomRight: mine && endsGroup ? tail : big,
            ),
            boxShadow: [
              BoxShadow(
                color: (mine ? AppColors.ink500 : AppColors.ink900)
                    .withValues(alpha: mine ? 0.22 : (dark ? 0.2 : 0.05)),
                blurRadius: mine ? 12 : 8,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: IntrinsicWidth(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (senderName != null) ...[
                  Text(
                    senderName,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: dark ? AppColors.ink300 : AppColors.ink500,
                    ),
                  ),
                  const SizedBox(height: 3),
                ],
                if (message.stickerUrl != null)
                  Image.network(
                    message.stickerUrl!,
                    height: 120,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const Text('🖼️ Sticker'),
                  ),
                if (message.attachment != null)
                  _buildAttachment(context, message.attachment!, mine: mine),
                if (message.text.isNotEmpty) ...[
                  if (message.attachment != null) const SizedBox(height: 6),
                  Text(
                    message.text,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.35,
                      color: mine ? Colors.white : context.textStrong,
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (message.isEdited)
                      Text(
                        'edited · ',
                        style: TextStyle(
                          fontSize: 11,
                          fontStyle: FontStyle.italic,
                          color: mine
                              ? Colors.white.withValues(alpha: 0.75)
                              : context.textSubtle,
                        ),
                      ),
                    Text(
                      _formatTime(message.sentAt),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: mine
                            ? Colors.white.withValues(alpha: 0.8)
                            : context.textSubtle,
                      ),
                    ),
                    // Direct messages: two ticks once the colleague has read it.
                    if (mine && !_contact.isGroup) ...[
                      const SizedBox(width: 4),
                      Icon(
                        message.isRead
                            ? Icons.done_all_rounded
                            : Icons.done_rounded,
                        size: 14,
                        color: Colors.white.withValues(alpha: 0.85),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// A photo preview, or a file chip; either opens the file.
  Widget _buildAttachment(BuildContext context, ChatAttachment attachment,
      {required bool mine}) {
    final fg = mine ? Colors.white : context.textStrong;
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: mine ? Colors.white.withValues(alpha: 0.16) : context.subtleFill,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            attachment.mime == 'application/pdf'
                ? Icons.picture_as_pdf_outlined
                : Icons.insert_drive_file_outlined,
            size: 18,
            color: fg,
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              attachment.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 13.5, fontWeight: FontWeight.w600, color: fg),
            ),
          ),
        ],
      ),
    );

    return InkWell(
      onTap: () => _launch(attachment.url),
      borderRadius: BorderRadius.circular(10),
      child: attachment.isImage
          ? ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: ConstrainedBox(
                constraints:
                    const BoxConstraints(maxHeight: 220, minWidth: 120),
                child: Image.network(
                  attachment.url,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => chip,
                ),
              ),
            )
          : chip,
    );
  }

  Widget _buildEmojiPanel(BuildContext context) {
    return Container(
      height: 184,
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: context.hairline)),
      ),
      child: GridView.extent(
        maxCrossAxisExtent: 48,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        mainAxisSpacing: 4,
        crossAxisSpacing: 4,
        children: [
          for (final emoji in _emojis)
            InkWell(
              onTap: () => _insertEmoji(emoji),
              borderRadius: BorderRadius.circular(12),
              hoverColor: _inkTint(context),
              child: Center(
                  child: Text(emoji, style: const TextStyle(fontSize: 24))),
            ),
        ],
      ),
    );
  }

  Widget _buildComposer(BuildContext context) {
    final dark = context.isDarkMode;
    final canSend = _messageCtrl.text.trim().isNotEmpty && !_sending;
    final hint = context.isDesktop
        ? 'Type a message… (Enter to send, Shift+Enter for newline)'
        : 'Type a message…';
    final iconColor = context.textSubtle;

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: context.hairline)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            // One rounded field holding the emoji and attach buttons.
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: context.subtleFill,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: _messageFocus.hasFocus
                        ? AppColors.ink400
                        : Colors.transparent,
                    width: 1.4,
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    IconButton(
                      tooltip: _showEmoji ? 'Hide emoji' : 'Emoji',
                      onPressed: () => setState(() => _showEmoji = !_showEmoji),
                      icon: Icon(
                        _showEmoji
                            ? Icons.keyboard_alt_outlined
                            : Icons.emoji_emotions_outlined,
                        color: _showEmoji
                            ? (dark ? AppColors.ink200 : AppColors.ink500)
                            : iconColor,
                      ),
                    ),
                    Expanded(
                      child: Focus(
                        onFocusChange: (_) => setState(() {}),
                        skipTraversal: true,
                        child: TextField(
                          controller: _messageCtrl,
                          focusNode: _messageFocus,
                          minLines: 1,
                          maxLines: 5,
                          keyboardType: TextInputType.multiline,
                          textInputAction: TextInputAction.newline,
                          textCapitalization: TextCapitalization.sentences,
                          style: TextStyle(
                              fontSize: 15, color: context.textStrong),
                          decoration: InputDecoration(
                            hintText: hint,
                            hintMaxLines: 1,
                            hintStyle: TextStyle(
                                fontSize: 14,
                                color: context.textSubtle,
                                overflow: TextOverflow.ellipsis),
                            isDense: true,
                            filled: false,
                            contentPadding:
                                const EdgeInsets.symmetric(vertical: 13),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Send a photo',
                      onPressed: _sending ? null : _attach,
                      icon: Transform.rotate(
                        angle: math.pi / 4,
                        child:
                            Icon(Icons.attach_file_rounded, color: iconColor),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: canSend ? _inkGradient : null,
                color: canSend ? null : context.mutedFill,
                boxShadow: canSend
                    ? [
                        BoxShadow(
                          color: AppColors.ink500.withValues(alpha: 0.3),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ]
                    : null,
              ),
              child: Material(
                type: MaterialType.transparency,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: canSend ? _send : null,
                  child: Tooltip(
                    message: 'Send',
                    child: _sending
                        ? Padding(
                            padding: const EdgeInsets.all(14),
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: context.textSubtle),
                          )
                        : Icon(
                            Icons.send_rounded,
                            size: 20,
                            color: canSend ? Colors.white : context.textSubtle,
                          ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoPanel(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 10, 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _contact.isGroup ? 'Group info' : 'Contact info',
                  style: TextStyle(
                      fontFamily: AppTypography.heading,
                      fontSize: context.typography.headingSize(16.5),
                      fontWeight: FontWeight.w800,
                      color: context.textStrong),
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: () => setState(() => _showInfo = false),
                style:
                    IconButton.styleFrom(backgroundColor: context.subtleFill),
                icon: Icon(Icons.close_rounded,
                    size: 18, color: context.textStrong),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: context.hairline),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: _ChatInfo(
              contact: _contact,
              peer: _thread?.peer,
              members: _members,
              subtitle: _subtitle,
              meId: _me,
            ),
          ),
        ),
      ],
    );
  }
}

/// Avatar, name and presence, then either the member list (groups) or the
/// colleague's contact card (people). Shared by the docked panel and the
/// info bottom sheet.
class _ChatInfo extends StatelessWidget {
  final ChatContact contact;

  /// The colleague's card; null for groups and until the chat has loaded.
  final ChatPeer? peer;
  final List<ChatGroupMember> members;
  final String subtitle;
  final int meId;

  const _ChatInfo({
    required this.contact,
    required this.peer,
    required this.members,
    required this.subtitle,
    required this.meId,
  });

  @override
  Widget build(BuildContext context) {
    final peer = this.peer;
    final avatar = ChatContact(
      id: contact.id,
      serverId: contact.serverId,
      name: peer?.name ?? contact.name,
      isGroup: contact.isGroup,
      isOnline: peer?.isOnline ?? contact.isOnline,
      avatarUrl: peer?.avatarUrl ?? contact.avatarUrl,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(child: _ChatAvatar(contact: avatar, radius: 52)),
        const SizedBox(height: 14),
        Text(
          avatar.name,
          textAlign: TextAlign.center,
          style: TextStyle(
              fontFamily: AppTypography.heading,
              fontSize: context.typography.headingSize(21),
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              color: context.textStrong),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            fontWeight: avatar.isOnline && !contact.isGroup
                ? FontWeight.w600
                : FontWeight.w400,
            color: avatar.isOnline && !contact.isGroup
                ? AppColors.emerald
                : context.textSubtle,
          ),
        ),
        const SizedBox(height: 22),
        if (contact.isGroup)
          ..._buildMembers(context)
        else if (peer == null)
          const Padding(
              padding: EdgeInsets.all(16), child: AppLoader(size: 48))
        else
          ..._buildContactCard(context, peer),
      ],
    );
  }

  /// Employee code, designation, department, phone and email; phone and
  /// email open the dialler and mail app.
  List<Widget> _buildContactCard(BuildContext context, ChatPeer peer) {
    final rows = [
      if (peer.employeeCode != null)
        (Icons.badge_outlined, peer.employeeCode!, null),
      if (peer.designation != null || peer.role != null)
        (Icons.work_outline_rounded, peer.designation ?? peer.role!, null),
      if (peer.department != null)
        (Icons.account_tree_outlined, peer.department!, null),
      if (peer.phone != null)
        (
          Icons.call_outlined,
          peer.phone!,
          'tel:${peer.phone!.replaceAll(' ', '')}'
        ),
      if (peer.email != null)
        (Icons.mail_outline_rounded, peer.email!, 'mailto:${peer.email}'),
    ];
    final iconColor = context.isDarkMode ? AppColors.ink300 : AppColors.ink500;

    return [
      for (final (icon, value, link) in rows) ...[
        InkWell(
          onTap: link == null ? null : () => _launch(link),
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 14),
            child: Row(
              children: [
                Icon(icon, size: 20, color: iconColor),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    value,
                    style: TextStyle(fontSize: 15, color: context.textStrong),
                  ),
                ),
              ],
            ),
          ),
        ),
        Divider(height: 1, color: context.hairline),
      ],
      const SizedBox(height: 14),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.shield_outlined, size: 15, color: context.textSubtle),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              'Only ${peer.firstName} can edit this profile.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: context.textSubtle),
            ),
          ),
        ],
      ),
    ];
  }

  List<Widget> _buildMembers(BuildContext context) {
    final dark = context.isDarkMode;
    return [
      Text(
        'MEMBERS',
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.9,
          color: context.textSubtle,
        ),
      ),
      const SizedBox(height: 8),
      if (members.isEmpty)
        const Padding(
            padding: EdgeInsets.all(16), child: AppLoader(size: 48)),
      for (final member in members)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: member.id == meId
                  ? _inkTint(context)
                  : context.subtleFill.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                _ChatAvatar(
                  contact: ChatContact(
                    id: ChatContact.userKey(member.id),
                    serverId: member.id,
                    name: member.name,
                    isOnline: member.isOnline,
                    avatarUrl: member.avatarUrl,
                  ),
                  radius: 17,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    member.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: context.textStrong),
                  ),
                ),
                if (member.id == meId)
                  Text(
                    'You',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: dark ? AppColors.ink200 : AppColors.ink600,
                    ),
                  ),
              ],
            ),
          ),
        ),
    ];
  }
}

// ---------------------------------------------------------------------------
// NEW GROUP BOTTOM SHEET
// ---------------------------------------------------------------------------

/// Body of the "New Group" [AppBottomSheet]; the sheet supplies the
/// header, close button and scrolling.
class _NewGroupBottomSheet extends StatefulWidget {
  /// Colleagues who can be added.
  final List<ChatContact> people;
  final MessageService service;

  const _NewGroupBottomSheet({required this.people, required this.service});

  @override
  State<_NewGroupBottomSheet> createState() => _NewGroupBottomSheetState();
}

class _NewGroupBottomSheetState extends State<_NewGroupBottomSheet> {
  final TextEditingController _groupNameCtrl = TextEditingController();

  /// Selected colleagues' user ids.
  final Set<int> _selectedMembers = {};
  bool _creating = false;

  int get _selectedCount => _selectedMembers.length;

  bool get _canCreate =>
      !_creating && _selectedCount > 0 && _groupNameCtrl.text.trim().isNotEmpty;

  @override
  void dispose() {
    _groupNameCtrl.dispose();
    super.dispose();
  }

  void _toggleMember(int id, bool selected) {
    setState(() {
      if (selected) {
        _selectedMembers.add(id);
      } else {
        _selectedMembers.remove(id);
      }
    });
  }

  /// Creates the group, then closes the sheet with its chat-list id.
  Future<void> _createGroup() async {
    final name = _groupNameCtrl.text.trim();
    setState(() => _creating = true);
    try {
      final id =
          await widget.service.createGroup(name, _selectedMembers.toList());
      if (!mounted) return;
      Navigator.pop(context, id);
      ToastService.show(
        title: 'Group Created',
        message: '"$name" has been created with $_selectedCount members.',
        type: ToastType.success,
      );
    } catch (e) {
      ToastService.show(
        title: "Couldn't create the group",
        message: _errorText(e, 'Please try again.'),
        type: ToastType.error,
      );
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = context.isDarkMode;
    // Phones get roomier tap targets; tablets and web stay compact.
    final rowPadding = responsiveValue<EdgeInsets>(
      context,
      mobile: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      tablet: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _groupNameCtrl,
          textInputAction: TextInputAction.done,
          textCapitalization: TextCapitalization.words,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: 'Group name',
            prefixIcon:
                Icon(Icons.edit_rounded, size: 18, color: context.textSubtle),
            filled: true,
            fillColor: dark ? AppColors.ink950 : Colors.white,
          ),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: Text(
                'Members ($_selectedCount selected)',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: context.textStrong,
                ),
              ),
            ),
            if (_selectedCount > 0)
              TextButton(
                onPressed: () => setState(_selectedMembers.clear),
                child: const Text('Clear'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: dark
                ? AppColors.ink800
                : AppColors.ink50.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: context.hairline),
          ),
          child: Column(
            children: [
              if (widget.people.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text('No colleagues to add yet.',
                      style: TextStyle(color: context.textSubtle)),
                ),
              for (var i = 0; i < widget.people.length; i++) ...[
                if (i > 0) Divider(height: 1, color: context.hairline),
                _buildMemberTile(context, widget.people[i], rowPadding),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),
        _buildCreateButton(context),
      ],
    );
  }

  Widget _buildMemberTile(
      BuildContext context, ChatContact contact, EdgeInsets padding) {
    return CheckboxListTile(
      value: _selectedMembers.contains(contact.serverId),
      title: Text(
        contact.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 14, color: context.textStrong),
      ),
      activeColor: AppColors.ink500,
      contentPadding: padding,
      dense: true,
      visualDensity: VisualDensity.compact,
      controlAffinity: ListTileControlAffinity.leading,
      secondary: Tooltip(
        message: contact.isOnline ? 'Online' : 'Offline',
        child: Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            // Match the green/grey dots in the design
            color: contact.isOnline
                ? AppColors.emerald
                : context.textSubtle.withValues(alpha: 0.5),
            shape: BoxShape.circle,
          ),
        ),
      ),
      onChanged: (val) => _toggleMember(contact.serverId, val ?? false),
    );
  }

  Widget _buildCreateButton(BuildContext context) {
    return SizedBox(
      height: 50,
      child: ElevatedButton.icon(
        onPressed: _canCreate ? _createGroup : null,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.ink500,
          foregroundColor: Colors.white,
          disabledBackgroundColor: context.subtleFill,
          disabledForegroundColor: context.textSubtle,
          elevation: 0,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        icon: _creating
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.group_add_rounded, size: 18),
        label: const Text(
          'Create Group',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}
