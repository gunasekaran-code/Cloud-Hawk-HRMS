import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/hr_letter_model.dart';
import '../../routes/app_routes.dart';
import '../../services/api_client.dart';
import '../../services/auth_service.dart';
import '../../services/hr_letter_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/glass_toast.dart';
import '../../utils/responsive.dart';
import '../../widgets/accent_card.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/app_loader.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/status_badge.dart';

// ---------------------------------------------------------------------------
// MAIN SCREEN
// ---------------------------------------------------------------------------

class HrLettersScreen extends StatefulWidget {
  /// Defaults to [HrLetterService.instance].
  final HrLetterService? service;

  const HrLettersScreen({super.key, this.service});

  @override
  State<HrLettersScreen> createState() => _HrLettersScreenState();
}

class _HrLettersScreenState extends State<HrLettersScreen> {
  static const double _gap = 16;

  List<HrLetter> _letters = [];
  bool _loading = true;
  Object? _error;

  /// Null shows every letter.
  HrLetterStatus? _filter;

  /// Letters whose PDF is being prepared.
  final Set<int> _downloading = {};

  /// Bumped on every reload so an older answer can't replace a newer one.
  int _request = 0;

  HrLetterService get _service => widget.service ?? HrLetterService.instance;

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
      final letters = await _service.load();
      if (!mounted || request != _request) return;
      setState(() {
        _letters = letters;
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

  /// Newest first, narrowed to [_filter].
  List<HrLetter> get _visibleLetters => [
        for (final l in _letters)
          if (_filter == null || l.status == _filter) l,
      ]..sort((a, b) {
          final byDate =
              (b.issuedOn ?? DateTime(0)).compareTo(a.issuedOn ?? DateTime(0));
          return byDate != 0 ? byDate : b.id.compareTo(a.id);
        });

  Future<void> _downloadPdf(HrLetter letter) async {
    if (_downloading.contains(letter.id)) return;
    setState(() => _downloading.add(letter.id));
    try {
      final shared = await HrLetterPdf.share(
        letter,
        companyName: AuthService.instance.user.value?.companyName,
      );
      if (!mounted || !shared) return;
      ToastService.show(
        title: 'Letter ready',
        message: '${letter.type.label} PDF has been prepared for download.',
        type: ToastType.success,
      );
    } catch (error) {
      if (!mounted) return;
      ToastService.show(
        title: 'Couldn’t download letter',
        message: error is ApiException ? error.message : error.toString(),
        type: ToastType.error,
      );
    } finally {
      if (mounted) setState(() => _downloading.remove(letter.id));
    }
  }

  void _view(HrLetter letter) {
    final style = letter.type.style;
    AppBottomSheet.show<void>(
      context: context,
      title: letter.type.label,
      subtitle: letter.referenceNo,
      icon: style.icon,
      maxWidth: 760,
      builder: (sheetContext) => _LetterPreview(
        letter: letter,
        companyName: AuthService.instance.user.value?.companyName,
        onDownload: () {
          Navigator.of(sheetContext).pop();
          _downloadPdf(letter);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final gutter = responsiveValue<double>(
      context,
      mobile: 12,
      tablet: 20,
      desktop: 24,
    );
    final letters = _visibleLetters;
    final error = _error;

    return AppShell(
      currentRoute: AppRoutes.hrLetters,
      title: 'HR Letters',
      titleWidget: const AppLogo(),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
              gutter, 16, gutter, 28 + context.navBarClearance),
          children: [
            const _PageTitle(
              title: 'HR Letters',
              subtitle: 'Your letters & certificates',
            ),
            const SizedBox(height: _gap),
            if (_letters.isNotEmpty) ...[
              _StatusFilter(
                letters: _letters,
                selected: _filter,
                onChanged: (status) => setState(() => _filter = status),
              ),
              const SizedBox(height: _gap - 4),
            ],
            SizedBox(
              height: 2,
              child: _loading && _letters.isNotEmpty
                  ? const LinearProgressIndicator()
                  : null,
            ),
            const SizedBox(height: 6),
            if (_loading && _letters.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 64),
                child: AppLoader(message: 'Loading your letters…'),
              )
            else if (error != null && _letters.isEmpty)
              _EmptyLetters(
                icon: Icons.cloud_off_rounded,
                title: "Couldn't load your letters",
                message: error is ApiException
                    ? error.message
                    : 'Check your connection and try again.',
                onRetry: _load,
              )
            else if (_letters.isEmpty)
              const _EmptyLetters()
            else if (letters.isEmpty)
              _EmptyLetters(
                icon: Icons.filter_alt_off_outlined,
                title: 'No ${_filter!.label.toLowerCase()} letters',
                message: 'Try another filter.',
              )
            else
              _LetterGrid(
                spacing: _gap,
                children: [
                  for (final letter in letters)
                    _LetterCard(
                      letter: letter,
                      downloading: _downloading.contains(letter.id),
                      onView: () => _view(letter),
                      onDownload: () => _downloadPdf(letter),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// STYLES
// ---------------------------------------------------------------------------

/// Icon and accent colour for each kind of letter.
extension HrLetterTypeStyle on HrLetterType {
  ({IconData icon, Color color}) get style => switch (this) {
        HrLetterType.offer => (
            icon: Icons.work_outline_rounded,
            color: AppColors.ink500
          ),
        HrLetterType.appointment => (
            icon: Icons.badge_outlined,
            color: AppColors.sky
          ),
        HrLetterType.experience => (
            icon: Icons.workspace_premium_outlined,
            color: AppColors.violet
          ),
        HrLetterType.relieving => (
            icon: Icons.logout_rounded,
            color: AppColors.slate500
          ),
        HrLetterType.salaryCertificate => (
            icon: Icons.payments_outlined,
            color: AppColors.kSuccess
          ),
        HrLetterType.warning => (
            icon: Icons.report_gmailerrorred_rounded,
            color: AppColors.rose
          ),
        HrLetterType.custom => (
            icon: Icons.description_outlined,
            color: AppColors.gold600
          ),
      };
}

extension HrLetterStatusStyle on HrLetterStatus {
  BadgeTone get tone => switch (this) {
        HrLetterStatus.approved => BadgeTone.success,
        HrLetterStatus.pending => BadgeTone.warning,
        HrLetterStatus.rejected => BadgeTone.danger,
      };

  Color get color => switch (this) {
        HrLetterStatus.approved => AppColors.kSuccess,
        HrLetterStatus.pending => AppColors.kWarning,
        HrLetterStatus.rejected => AppColors.kDanger,
      };
}

final DateFormat _dateFormat = DateFormat('dd MMM yyyy');

// ---------------------------------------------------------------------------
// LETTER CARDS
// ---------------------------------------------------------------------------

/// Cards one across on phones, two on tablets and three on wide screens,
/// each row as tall as its tallest card so the action buttons line up.
class _LetterGrid extends StatelessWidget {
  final List<Widget> children;
  final double spacing;

  const _LetterGrid({required this.children, required this.spacing});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      final columns = width >= 1080 ? 3 : (width >= 640 ? 2 : 1);

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var start = 0; start < children.length; start += columns) ...[
            if (start > 0) SizedBox(height: spacing),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = start; i < start + columns; i++) ...[
                    if (i > start) SizedBox(width: spacing),
                    // An empty slot keeps a short last row's cards the same
                    // width as the rows above.
                    Expanded(
                      child: i < children.length
                          ? children[i]
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      );
    });
  }
}

/// One letter: type, reference and status, the date and who issued it, an
/// approval note, and View / PDF actions along the bottom.
class _LetterCard extends StatelessWidget {
  final HrLetter letter;
  final bool downloading;
  final VoidCallback onView;
  final VoidCallback onDownload;

  const _LetterCard({
    required this.letter,
    required this.downloading,
    required this.onView,
    required this.onDownload,
  });

  @override
  Widget build(BuildContext context) {
    final style = letter.type.style;
    final metaStyle = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w500,
      color: context.textSubtle,
    );
    final showSubject = letter.subject != null &&
        letter.subject!.toLowerCase() != letter.type.label.toLowerCase();

    return AccentCard(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
      onTap: onView,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _TypeIcon(icon: style.icon, color: style.color),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      letter.type.label,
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
                    const SizedBox(height: 3),
                    Text(
                      letter.referenceNo ?? 'No reference',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.2,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: context.textBody,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              StatusBadge(
                label: letter.status.label,
                tone: letter.status.tone,
                solid: true,
              ),
            ],
          ),
          if (showSubject) ...[
            const SizedBox(height: 12),
            Text(
              letter.subject!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: context.textBody,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              if (letter.issuedOn != null)
                _Meta(
                  icon: Icons.event_outlined,
                  text: _dateFormat.format(letter.issuedOn!),
                  style: metaStyle,
                ),
              if (letter.issuedByName != null)
                _Meta(
                  icon: Icons.person_outline_rounded,
                  text: letter.issuedByName!,
                  style: metaStyle,
                ),
            ],
          ),
          const SizedBox(height: 12),
          _StatusNote(letter: letter),
          const Spacer(),
          const SizedBox(height: 14),
          Divider(height: 1, color: context.hairline),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onView,
                  icon: const Icon(Icons.visibility_outlined, size: 18),
                  label: const Text('View'),
                  style: _actionStyle(context, filled: false),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: downloading ? null : onDownload,
                  icon: downloading
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.download, size: 18),
                  label: Text(downloading ? 'Preparing…' : 'PDF'),
                  style: _actionStyle(context, filled: true),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

ButtonStyle _actionStyle(BuildContext context, {required bool filled}) {
  final accent = context.isDarkMode ? AppColors.ink300 : AppColors.ink500;
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  const padding = EdgeInsets.symmetric(horizontal: 12, vertical: 12);
  const text = TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700);

  if (filled) {
    return ElevatedButton.styleFrom(
      backgroundColor: AppColors.ink500,
      foregroundColor: Colors.white,
      disabledBackgroundColor: AppColors.ink500.withValues(alpha: 0.6),
      disabledForegroundColor: Colors.white,
      elevation: 0,
      padding: padding,
      shape: shape,
      textStyle: text,
    );
  }
  return OutlinedButton.styleFrom(
    foregroundColor: accent,
    side: BorderSide(color: accent.withValues(alpha: 0.5)),
    padding: padding,
    shape: shape,
    textStyle: text,
  );
}

/// A tinted strip saying where the letter is in approval.
class _StatusNote extends StatelessWidget {
  final HrLetter letter;
  const _StatusNote({required this.letter});

  @override
  Widget build(BuildContext context) {
    final color = letter.status.color;
    final (IconData icon, String text) = switch (letter.status) {
      HrLetterStatus.approved => (
          Icons.verified_rounded,
          letter.signature == null
              ? 'Approved'
              : 'Signed by ${letter.signature}'
                  '${letter.approvedByRole == null ? '' : ' · ${letter.approvedByRole}'}',
        ),
      HrLetterStatus.pending => (
          Icons.hourglass_top_rounded,
          'Awaiting Company Admin approval',
        ),
      HrLetterStatus.rejected => (
          Icons.cancel_outlined,
          letter.reviewNote == null
              ? 'Rejected'
              : 'Rejected: ${letter.reviewNote}',
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: context.isDarkMode ? 0.18 : 0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: context.isDarkMode
                    ? Color.lerp(color, Colors.white, 0.35)
                    : Color.lerp(color, Colors.black, 0.15),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Meta extends StatelessWidget {
  final IconData icon;
  final String text;
  final TextStyle style;

  const _Meta({required this.icon, required this.text, required this.style});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: style.color),
        const SizedBox(width: 4),
        Flexible(
          child: Text(text,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
        ),
      ],
    );
  }
}

class _TypeIcon extends StatelessWidget {
  final IconData icon;
  final Color color;
  const _TypeIcon({required this.icon, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: color.withValues(alpha: context.isDarkMode ? 0.2 : 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, color: color, size: 22),
    );
  }
}

// ---------------------------------------------------------------------------
// FILTER
// ---------------------------------------------------------------------------

/// All / Approved / Pending / Rejected pills with counts; scrolls sideways
/// on narrow phones.
class _StatusFilter extends StatelessWidget {
  final List<HrLetter> letters;
  final HrLetterStatus? selected;
  final ValueChanged<HrLetterStatus?> onChanged;

  const _StatusFilter({
    required this.letters,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    int count(HrLetterStatus s) => letters.where((l) => l.status == s).length;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _FilterPill(
            label: 'All',
            count: letters.length,
            selected: selected == null,
            onTap: () => onChanged(null),
          ),
          for (final s in HrLetterStatus.values) ...[
            const SizedBox(width: 8),
            _FilterPill(
              label: s.label,
              count: count(s),
              color: s.color,
              selected: selected == s,
              onTap: () => onChanged(s),
            ),
          ],
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  final String label;
  final int count;
  final Color? color;
  final bool selected;
  final VoidCallback onTap;

  const _FilterPill({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final dark = context.isDarkMode;
    final foreground = selected ? Colors.white : context.textBody;

    return Material(
      color: selected
          ? AppColors.ink500
          : (dark ? AppColors.ink800 : Colors.white).withValues(alpha: 0.85),
      shape: StadiumBorder(
        side:
            BorderSide(color: selected ? AppColors.ink500 : context.cardBorder),
      ),
      child: InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (color != null) ...[
                Container(
                  width: 8,
                  height: 8,
                  decoration:
                      BoxDecoration(color: color, shape: BoxShape.circle),
                ),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: foreground,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '$count',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: selected
                      ? Colors.white.withValues(alpha: 0.85)
                      : context.textSubtle,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// LETTER PREVIEW
// ---------------------------------------------------------------------------

/// The letter as an A4 sheet laid out like the PDF — same margins, Inter,
/// indented and justified paragraphs — scaled to fit,
/// with the PDF download under it.
class _LetterPreview extends StatelessWidget {
  final HrLetter letter;
  final String? companyName;
  final VoidCallback onDownload;

  const _LetterPreview({
    required this.letter,
    required this.onDownload,
    this.companyName,
  });

  @override
  Widget build(BuildContext context) {
    final head = LetterLetterhead.forCompany(companyName);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StatusNote(letter: letter),
        const SizedBox(height: 14),
        // A grey desk under the white sheet, as in a PDF viewer.
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: context.mutedFill,
            borderRadius: BorderRadius.circular(14),
          ),
          child: LayoutBuilder(builder: (context, constraints) {
            final scale = constraints.maxWidth / LetterPage.width;
            final sheet = DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: context.hairline),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.ink900.withValues(alpha: 0.14),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: FittedBox(
                fit: BoxFit.fitWidth,
                alignment: Alignment.topCenter,
                child: _A4Page(letter: letter, head: head),
              ),
            );
            // On a phone the page is drawn small, as in a PDF viewer; let
            // people pinch in to read it.
            return scale >= 0.8
                ? sheet
                : InteractiveViewer(minScale: 1, maxScale: 4, child: sheet);
          }),
        ),
        const SizedBox(height: 16),
        ElevatedButton.icon(
          onPressed: onDownload,
          icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
          label: const Text('Download PDF'),
          style: _actionStyle(context, filled: true),
        ),
      ],
    );
  }
}

/// One A4 page at 1 logical pixel per PDF point; [_LetterPreview] scales it.
/// Paper is white with dark ink in light and dark mode alike.
class _A4Page extends StatelessWidget {
  final HrLetter letter;
  final LetterLetterhead head;
  const _A4Page({required this.letter, required this.head});

  static const Color ink = Color(LetterPage.ink);
  static const Color muted = Color(LetterPage.muted);
  static const Color blue = Color(LetterPage.blue);
  static const Color gold = Color(LetterPage.gold);

  static const TextStyle body = TextStyle(
    fontFamily: LetterPage.fontFamily,
    fontSize: LetterPage.bodySize,
    height: LetterPage.lineHeight,
    color: ink,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
  );
  static final TextStyle bold = body.copyWith(fontWeight: FontWeight.w700);

  @override
  Widget build(BuildContext context) {
    final watermark = switch (letter.status) {
      HrLetterStatus.pending => ('DRAFT · AWAITING APPROVAL', gold),
      HrLetterStatus.rejected => ('REJECTED', const Color(LetterPage.red)),
      HrLetterStatus.approved => null,
    };

    return Container(
      width: LetterPage.width,
      constraints: const BoxConstraints(minHeight: LetterPage.height),
      color: Colors.white,
      child: CustomPaint(
        painter: _RibbonPainter(),
        child: DefaultTextStyle(
          style: body,
          child: Stack(
            children: [
              if (watermark != null)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Align(
                      alignment: const Alignment(0.12, -0.18),
                      child:
                          _Watermark(label: watermark.$1, color: watermark.$2),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  LetterPage.marginX,
                  LetterPage.marginTop,
                  LetterPage.marginX,
                  LetterPage.marginBottom,
                ),
                child: SelectionArea(
                  // At least a full sheet tall, with the sign-off at its foot
                  // like the one-page PDF; longer letters just grow.
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: LetterPage.height -
                          LetterPage.marginTop -
                          LetterPage.marginBottom,
                    ),
                    child: IntrinsicHeight(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _PreviewLetterhead(head: head),
                          const SizedBox(height: 18),
                          Text(
                            letter.title.toUpperCase(),
                            textAlign: TextAlign.center,
                            style: bold.copyWith(
                              fontSize: 14,
                              letterSpacing: 1.8,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Center(
                              child:
                                  Container(width: 68, height: 2, color: gold)),
                          const SizedBox(height: 20),
                          for (final block in LetterBlock.parse(letter.body))
                            Padding(
                              padding: const EdgeInsets.only(
                                  bottom: LetterPage.paragraphGap),
                              child: _block(block),
                            ),
                          const Spacer(),
                          const SizedBox(height: 16),
                          _SignOff(letter: letter, head: head),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _block(LetterBlock block) {
    Widget labelled(String line) {
      final (label, value) = LetterBlock.label(line);
      return Text.rich(TextSpan(children: [
        TextSpan(text: label, style: bold),
        TextSpan(text: value),
      ]));
    }

    switch (block.kind) {
      case LetterBlockKind.meta:
        // Ref on the left, date on the right, as on a printed letter.
        bool isDate(String l) => l.toLowerCase().startsWith('date');
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final l in block.lines)
                  if (!isDate(l)) labelled(l)
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final l in block.lines)
                  if (isDate(l)) labelled(l)
              ],
            ),
          ],
        );
      case LetterBlockKind.heading:
        return Text(
          block.text,
          textAlign: TextAlign.center,
          style: bold.copyWith(
            letterSpacing: 0.6,
            decoration: TextDecoration.underline,
            decorationColor: ink,
          ),
        );
      case LetterBlockKind.section:
        return Text(block.text, style: bold.copyWith(color: blue));
      case LetterBlockKind.details:
        const rule = BorderSide(color: Color(LetterPage.rule), width: 0.7);
        final cell = body.copyWith(height: 1.25);
        return DecoratedBox(
          decoration: const BoxDecoration(border: Border.fromBorderSide(rule)),
          child: Column(
            children: [
              for (final (i, line) in block.lines.indexed)
                DecoratedBox(
                  decoration: BoxDecoration(
                    border: i == 0 ? null : const Border(top: rule),
                  ),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          width: LetterPage.detailLabelWidth,
                          color: const Color(LetterPage.shade),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          child: Text(
                            LetterBlock.label(line).$1.replaceAll(':', ''),
                            style: cell.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 5),
                            child: Text(LetterBlock.label(line).$2.trim(),
                                style: cell),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      case LetterBlockKind.list:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, line) in block.lines.indexed)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: LetterPage.listMarkerWidth,
                      child: Text(LetterBlock.listItem(line).$1),
                    ),
                    Expanded(
                      child: Text.rich(
                        TextSpan(children: [
                          TextSpan(
                              text: LetterBlock.listItem(line).$2, style: bold),
                          TextSpan(text: LetterBlock.listItem(line).$3),
                        ]),
                        textAlign: TextAlign.justify,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      case LetterBlockKind.paragraph:
        return Text.rich(
          TextSpan(children: [
            const WidgetSpan(child: SizedBox(width: LetterPage.indent)),
            TextSpan(text: block.text),
          ]),
          textAlign: TextAlign.justify,
        );
      case LetterBlockKind.salutation:
      case LetterBlockKind.lines:
        return Text(block.text);
    }
  }
}

/// Logo and tagline on the left, contact details on the right, over a
/// blue rule.
class _PreviewLetterhead extends StatelessWidget {
  final LetterLetterhead head;
  const _PreviewLetterhead({required this.head});

  @override
  Widget build(BuildContext context) {
    final logo = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (head.logoAsset != null)
          Image.asset(
            head.logoAsset!,
            height: LetterPage.logoHeight,
            fit: BoxFit.contain,
            alignment: Alignment.centerLeft,
            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
          )
        else
          Text(
            head.companyName,
            style: _A4Page.bold
                .copyWith(fontSize: 20, height: 1.2, color: _A4Page.blue),
          ),
        if (head.tagline != null) ...[
          const SizedBox(height: 5),
          Text(
            head.tagline!,
            style: const TextStyle(
              fontSize: 11,
              height: 1.2,
              fontStyle: FontStyle.italic,
              color: _A4Page.muted,
            ),
          ),
        ],
      ],
    );

    Widget contact(IconData icon, String value) => Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 10.5, color: _A4Page.blue),
              const SizedBox(width: 5),
              Text(value, style: const TextStyle(fontSize: 10.5, height: 1.2)),
            ],
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: logo),
            // Clear of the corner ribbon.
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (head.website != null)
                    contact(Icons.language_rounded, head.website!),
                  if (head.phone != null)
                    contact(Icons.call_rounded, head.phone!),
                  if (head.email != null)
                    contact(Icons.mail_rounded, head.email!),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Container(height: 1, color: _A4Page.blue),
      ],
    );
  }
}

/// The company's signatory on the left and, on letters the recipient
/// returns, their acceptance on the right, each over a signature rule; the
/// digital-signature line runs underneath. Matches the PDF.
class _SignOff extends StatelessWidget {
  final HrLetter letter;
  final LetterLetterhead head;
  const _SignOff({required this.letter, required this.head});

  @override
  Widget build(BuildContext context) {
    const muted = TextStyle(fontSize: 10, height: 1.3, color: _A4Page.muted);
    final bold = _A4Page.bold.copyWith(height: 1.3);
    final image = letter.signatureImage;
    final signed = letter.isSigned;

    Widget column({
      required String heading,
      Widget? mark,
      required String name,
      required String caption,
    }) =>
        SizedBox(
          width: LetterPage.signColumnWidth,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(heading, style: bold),
              SizedBox(
                height: LetterPage.signSpace,
                child: mark == null
                    ? null
                    : Align(alignment: Alignment.bottomLeft, child: mark),
              ),
              Container(height: 0.8, color: _A4Page.muted),
              const SizedBox(height: 5),
              Text(name, style: bold),
              const SizedBox(height: 1),
              Text(caption, style: muted),
            ],
          ),
        );

    final company = column(
      heading: 'For ${head.signOffName}',
      mark: signed && image != null
          ? SizedBox(
              height: 38,
              child: Image.network(
                ApiClient.fileUrl(image),
                fit: BoxFit.contain,
                alignment: Alignment.bottomLeft,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            )
          : null,
      name: signed ? letter.signature! : 'Authorized Signatory',
      caption: signed
          ? 'Authorized Signatory'
              '${letter.approvedByRole == null ? '' : ' · ${letter.approvedByRole}'}'
          : head.companyName,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            company,
            if (LetterPage.needsAcceptance(letter.type))
              column(
                heading: 'Accepted by',
                name: letter.employeeName ?? 'Candidate',
                caption: 'Signature & Date',
              ),
          ],
        ),
        if (signed && letter.signatureHash != null) ...[
          const SizedBox(height: 12),
          Text(
            'Digitally signed  ·  Verification code ${letter.signatureHash}',
            style: const TextStyle(
                fontSize: 9, height: 1.2, color: AppColors.kSuccess),
          ),
        ],
      ],
    );
  }
}

/// The faint DRAFT / REJECTED stamp across the page, as on the PDF.
class _Watermark extends StatelessWidget {
  final String label;
  final Color color;
  const _Watermark({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: -0.4,
      child: Opacity(
        opacity: 0.16,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            border: Border.all(color: color, width: 2.5),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            label,
            style: _A4Page.bold.copyWith(
              fontSize: 27,
              height: 1.2,
              letterSpacing: 2,
              color: color,
            ),
          ),
        ),
      ),
    );
  }
}

/// The letter's blue and gold corner ribbon and its gold / blue / red
/// bottom band, at the PDF's sizes.
class _RibbonPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    void shape(int color, List<Offset> points) => canvas.drawPath(
        Path()..addPolygon(points, true), Paint()..color = Color(color));

    shape(LetterPage.blue,
        [Offset(w - 72, 0), Offset(w - 34, 0), Offset(w, 58), Offset(w, 122)]);
    shape(LetterPage.gold, [Offset(w - 34, 0), Offset(w, 0), Offset(w, 58)]);

    shape(LetterPage.blue,
        [Offset(0, h - 9), Offset(w, h - 9), Offset(w, h), Offset(0, h)]);
    shape(LetterPage.gold,
        [Offset(0, h - 20), Offset(96, h - 9), Offset(110, h), Offset(0, h)]);
    shape(LetterPage.red, [
      Offset(w - 104, h - 9),
      Offset(w, h - 18),
      Offset(w, h),
      Offset(w - 120, h)
    ]);
  }

  @override
  bool shouldRepaint(_RibbonPainter oldDelegate) => false;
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

class _EmptyLetters extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final VoidCallback? onRetry;

  const _EmptyLetters({
    this.icon = Icons.mark_email_unread_outlined,
    this.title = 'No letters yet',
    this.message =
        'Letters and certificates HR issues to you will show up here.',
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
            decoration: BoxDecoration(
                color: context.subtleFill, shape: BoxShape.circle),
            child: Icon(icon, size: 32, color: context.textSubtle),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: context.textStrong),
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
