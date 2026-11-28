/// A company announcement on the notice board (`announcements` row).
class CompanyNotice {
  final String id;
  final String title;
  final String content;

  /// Who posted it; null once that account is gone.
  final String? author;
  final DateTime date;
  final bool isPinned;

  const CompanyNotice({
    required this.id,
    required this.title,
    required this.content,
    required this.date,
    this.author,
    this.isPinned = false,
  });
}
