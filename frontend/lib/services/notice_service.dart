import '../models/notice_model.dart';
import 'api_client.dart';

/// Where the Notice Board page gets company announcements. Posting is for
/// admins, so employees only read.
///
/// The app uses [instance]; swap in [DemoNoticeService] to work on the UI
/// without the backend.
abstract class NoticeService {
  static NoticeService instance = ApiNoticeService();

  /// The latest announcements, pinned first, then newest first.
  Future<List<CompanyNotice>> load();
}

/// Backed by `GET /announcements`.
class ApiNoticeService implements NoticeService {
  ApiNoticeService({ApiClient? api}) : _api = api ?? ApiClient.instance;

  final ApiClient _api;

  @override
  Future<List<CompanyNotice>> load() async {
    final data = await _api.get('/announcements');
    return [
      if (data is List)
        for (final n in data)
          if (n is Map)
            if (_notice(Map<String, dynamic>.from(n)) case final notice?) notice,
    ];
  }

  static CompanyNotice? _notice(Map<String, dynamic> n) {
    // "2026-06-24 10:00:00" in the server's time (Asia/Kolkata).
    final date = DateTime.tryParse('${n['created_at'] ?? ''}'.replaceFirst(' ', 'T'));
    if (date == null) return null;
    return CompanyNotice(
      id: '${n['id']}',
      title: '${n['title'] ?? ''}'.trim(),
      content: '${n['body'] ?? ''}'.trim(),
      author: _text(n['author']),
      date: date,
      isPinned: n['pinned'] == true || n['pinned'] == 1 || n['pinned'] == '1',
    );
  }

  static String? _text(Object? value) {
    final s = value?.toString().trim();
    return s == null || s.isEmpty ? null : s;
  }
}

/// A couple of sample notices kept in memory.
class DemoNoticeService implements NoticeService {
  static const Duration _latency = Duration(milliseconds: 300);

  @override
  Future<List<CompanyNotice>> load() async {
    await Future<void>.delayed(_latency);
    return [
      CompanyNotice(
        id: '1',
        title: 'Diwali Holiday',
        content: 'Office closed Nov 1.',
        author: 'GURU MANOJ R',
        date: DateTime(2026, 6, 24, 10, 0),
        isPinned: true,
      ),
      CompanyNotice(
        id: '2',
        title: 'Q3 Townhall Meeting',
        content: 'Join us for the Q3 virtual townhall this Friday at 4 PM to discuss company updates and upcoming project milestones.',
        author: 'Shunmuga Eswari M',
        date: DateTime(2026, 6, 20, 14, 30),
      ),
    ];
  }
}
