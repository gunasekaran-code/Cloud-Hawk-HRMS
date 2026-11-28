/// One row in the chat list: a colleague or a group
/// (`GET /messages/conversations`).
class ChatContact {
  /// Unique across people and groups: `u12` for user 12, `g5` for group 5.
  final String id;

  /// The user or group id on the server.
  final int serverId;
  final String name;
  final bool isGroup;

  /// Role for people ("Employee", "HR" …).
  final String? role;
  final bool isOnline;
  final DateTime? lastSeen;

  /// Full link to the photo; initials (or the logo for groups) without one.
  final String? avatarUrl;

  final int memberCount;

  /// Groups: the signed-in user created it.
  final bool isCreator;

  /// The latest message, for the preview line; null when none yet.
  final ChatPreview? last;
  final int unread;

  const ChatContact({
    required this.id,
    required this.serverId,
    required this.name,
    this.isGroup = false,
    this.role,
    this.isOnline = false,
    this.lastSeen,
    this.avatarUrl,
    this.memberCount = 0,
    this.isCreator = false,
    this.last,
    this.unread = 0,
  });

  static String userKey(int id) => 'u$id';
  static String groupKey(int id) => 'g$id';
}

/// The latest message in a conversation, as the chat list shows it.
class ChatPreview {
  final String text;
  final DateTime at;
  final int senderId;

  /// Groups: who sent it.
  final String? senderName;

  const ChatPreview({
    required this.text,
    required this.at,
    required this.senderId,
    this.senderName,
  });
}

/// A file sent in a message.
class ChatAttachment {
  final String url;
  final String name;
  final String? mime;

  const ChatAttachment({required this.url, required this.name, this.mime});

  bool get isImage => mime?.startsWith('image/') ?? false;
}

class ChatMessage {
  final int id;
  final int senderId;

  /// Groups: the sender's name.
  final String? senderName;
  final String text;
  final DateTime sentAt;
  final ChatAttachment? attachment;

  /// Full link to a sticker image.
  final String? stickerUrl;

  /// Direct messages: the recipient has opened the chat.
  final bool isRead;
  final bool isPinned;
  final bool isEdited;

  const ChatMessage({
    required this.id,
    required this.senderId,
    required this.text,
    required this.sentAt,
    this.senderName,
    this.attachment,
    this.stickerUrl,
    this.isRead = false,
    this.isPinned = false,
    this.isEdited = false,
  });
}

/// A colleague's contact card, shown in the chat's info panel.
class ChatPeer {
  final int id;
  final String name;
  final String? employeeCode;
  final String? designation;
  final String? department;
  final String? role;
  final String? phone;
  final String? email;
  final String? avatarUrl;
  final bool isOnline;
  final DateTime? lastSeen;

  const ChatPeer({
    required this.id,
    required this.name,
    this.employeeCode,
    this.designation,
    this.department,
    this.role,
    this.phone,
    this.email,
    this.avatarUrl,
    this.isOnline = false,
    this.lastSeen,
  });

  String get firstName => name.trim().split(RegExp(r'\s+')).first;
}

class ChatGroupMember {
  final int id;
  final String name;
  final String? avatarUrl;
  final bool isOnline;

  const ChatGroupMember({
    required this.id,
    required this.name,
    this.avatarUrl,
    this.isOnline = false,
  });
}

/// An open conversation: its messages, plus the colleague's card (direct)
/// or the members (group).
class ChatThread {
  final List<ChatMessage> messages;
  final ChatPeer? peer;
  final List<ChatGroupMember> members;

  /// Unread messages across every chat, for the app bar badge.
  final int unreadTotal;

  const ChatThread({
    required this.messages,
    this.peer,
    this.members = const [],
    this.unreadTotal = 0,
  });
}

/// The chat list and the app-wide unread count.
class ChatInbox {
  final List<ChatContact> contacts;
  final int unreadTotal;

  const ChatInbox({required this.contacts, this.unreadTotal = 0});

  static const empty = ChatInbox(contacts: []);
}

/// "Online", "Last seen 5m ago", "Last seen 2h ago", "Last seen 3 Nov".
String presenceLabel({required bool online, DateTime? lastSeen, DateTime? now}) {
  if (online) return 'Online';
  if (lastSeen == null) return 'Offline';
  final ago = (now ?? DateTime.now()).difference(lastSeen);
  if (ago.inMinutes < 1) return 'Last seen just now';
  if (ago.inMinutes < 60) return 'Last seen ${ago.inMinutes}m ago';
  if (ago.inHours < 24) return 'Last seen ${ago.inHours}h ago';
  if (ago.inDays < 7) return 'Last seen ${ago.inDays}d ago';
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return 'Last seen ${lastSeen.day} ${months[lastSeen.month - 1]}';
}
