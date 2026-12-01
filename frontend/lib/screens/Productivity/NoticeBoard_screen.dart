import 'package:flutter/material.dart';
import '../../models/notice_model.dart';
import '../../routes/app_routes.dart';
import '../../services/api_client.dart';
import '../../services/notice_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/formatters.dart';
import '../../utils/responsive.dart';
import '../../widgets/accent_card.dart';
import '../../widgets/app_loader.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/app_shell.dart';

// ---------------------------------------------------------------------------
// MAIN SCREEN
// ---------------------------------------------------------------------------

class NoticeBoardScreen extends StatefulWidget {
  /// Defaults to [NoticeService.instance].
  final NoticeService? service;

  const NoticeBoardScreen({super.key, this.service});

  @override
  State<NoticeBoardScreen> createState() => _NoticeBoardScreenState();
}

class _NoticeBoardScreenState extends State<NoticeBoardScreen> {
  static const double _gap = 16;

  List<CompanyNotice> _notices = [];
  bool _loading = true;
  Object? _error;

  /// Bumped on every reload so an older answer can't replace a newer one.
  int _request = 0;

  NoticeService get _service => widget.service ?? NoticeService.instance;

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
      final notices = await _service.load();
      if (!mounted || request != _request) return;
      setState(() {
        _notices = notices;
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

  /// Pinned notices first, then newest first.
  List<CompanyNotice> get _sortedNotices => [..._notices]
    ..sort((a, b) {
      if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
      return b.date.compareTo(a.date);
    });

  @override
  Widget build(BuildContext context) {
    final gutter = responsiveValue<double>(
      context,
      mobile: 12,
      tablet: 20,
      desktop: 24,
    );
    final notices = _sortedNotices;
    final error = _error;

    return AppShell(
      currentRoute: AppRoutes.noticeBoard,
      title: 'Notice Board',
      titleWidget: const AppLogo(),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 28 + context.navBarClearance),
          children: [
            const _PageTitle(
              title: 'Notice Board',
              subtitle: 'Latest company announcements',
            ),
            const SizedBox(height: _gap + 8),
            SizedBox(
              height: 2,
              child: _loading && notices.isNotEmpty
                  ? const LinearProgressIndicator()
                  : null,
            ),
            if (_loading && notices.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 64),
                child: AppLoader(message: 'Loading notices…'),
              )
            else if (error != null && notices.isEmpty)
              _EmptyNotices(
                icon: Icons.cloud_off_rounded,
                title: "Couldn't load announcements",
                message: error is ApiException
                    ? error.message
                    : 'Check your connection and try again.',
                onRetry: _load,
              )
            else if (notices.isEmpty)
              const _EmptyNotices()
            else
              for (var i = 0; i < notices.length; i++) ...[
                if (i > 0) const SizedBox(height: _gap),
                _NoticeCard(notice: notices[i]),
              ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// NOTICE CARD WIDGET
// ---------------------------------------------------------------------------

/// One announcement on an [AccentCard]; pinned notices get a gold outline
/// and a pin before the title.
class _NoticeCard extends StatelessWidget {
  final CompanyNotice notice;

  const _NoticeCard({required this.notice});

  @override
  Widget build(BuildContext context) {
    final padding = responsiveValue<EdgeInsets>(
      context,
      mobile: const EdgeInsets.fromLTRB(16, 18, 16, 16),
      tablet: const EdgeInsets.fromLTRB(20, 20, 20, 18),
      desktop: const EdgeInsets.fromLTRB(24, 22, 24, 20),
    );
    final metaStyle = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w500,
      color: context.textSubtle,
    );

    return AccentCard(
      padding: padding,
      borderColor: notice.isPinned ? AppColors.gold400 : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(children: [
              if (notice.isPinned)
                const WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Padding(
                    padding: EdgeInsets.only(right: 6),
                    child: Icon(Icons.push_pin_rounded, size: 18, color: AppColors.gold500),
                  ),
                ),
              TextSpan(text: notice.title),
            ]),
            style: TextStyle(
              fontFamily: AppTypography.heading,
              fontSize: context.typography.headingSize(17),
              fontWeight: FontWeight.w800,
              letterSpacing: -0.2,
              color: context.textStrong,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            notice.content,
            style: TextStyle(fontSize: 15, height: 1.45, color: context.textBody),
          ),
          const SizedBox(height: 14),
          // Wraps under itself on phones when the author's name is long.
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            runSpacing: 4,
            children: [
              if (notice.author != null) ...[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.person_outline_rounded, size: 15, color: context.textSubtle),
                    const SizedBox(width: 4),
                    Text(notice.author!, style: metaStyle),
                  ],
                ),
                Text('·', style: metaStyle),
              ],
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.access_time_rounded, size: 14, color: context.textSubtle),
                  const SizedBox(width: 4),
                  Text(formatDate(notice.date), style: metaStyle),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EmptyNotices extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final VoidCallback? onRetry;

  const _EmptyNotices({
    this.icon = Icons.campaign_outlined,
    this.title = 'No announcements yet',
    this.message = 'Company notices will show up here.',
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 64, horizontal: 24),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: context.subtleFill, shape: BoxShape.circle),
            child: Icon(icon, size: 32, color: context.textSubtle),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: context.textStrong),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: context.textSubtle),
          ),
          if (onRetry != null) ...[
            const SizedBox(height: 8),
            TextButton(onPressed: onRetry, child: const Text('Try again')),
          ],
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