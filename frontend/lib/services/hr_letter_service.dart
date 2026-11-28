import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:image/image.dart' as img;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/hr_letter_model.dart';
import 'api_client.dart';
import 'auth_service.dart';

/// Where the HR Letters page gets the signed-in employee's letters. Issuing,
/// approving and deleting letters is for admins, so employees only read.
///
/// The app uses [instance]; swap in [DemoHrLetterService] to work on the UI
/// without the backend.
abstract class HrLetterService {
  static HrLetterService instance = ApiHrLetterService();

  /// The employee's own letters, newest first.
  Future<List<HrLetter>> load();
}

/// Backed by `GET /hr-letters`.
class ApiHrLetterService implements HrLetterService {
  ApiHrLetterService({ApiClient? api}) : _api = api ?? ApiClient.instance;

  final ApiClient _api;

  @override
  Future<List<HrLetter>> load() async {
    // Employees always get their own letters; admins get the whole company's
    // unless asked for one person, so ask for the signed-in user.
    final userId = AuthService.instance.user.value?.id;
    final data = await _api.get(
      '/hr-letters',
      query: {if (userId != null) 'user_id': '$userId'},
    );
    return [
      if (data is List)
        for (final row in data)
          if (row is Map) HrLetter.fromJson(Map<String, dynamic>.from(row)),
    ];
  }
}

/// A few sample letters kept in memory.
class DemoHrLetterService implements HrLetterService {
  static const Duration _latency = Duration(milliseconds: 300);

  @override
  Future<List<HrLetter>> load() async {
    await Future<void>.delayed(_latency);
    return [
      HrLetter(
        id: 3,
        type: HrLetterType.offer,
        referenceNo: 'CLHK/OFF/2026/0117',
        subject: 'Offer of Employment',
        body: 'Date: 04 Nov 2026\nRef: CLHK/OFF/2026/0117\n\nDear Guna,\n\n'
            'We are pleased to offer you the position of Flutter Developer in '
            'the Engineering department at CloudHawk.\n\nWarm regards,\n'
            'HR Department\nCloudHawk',
        status: HrLetterStatus.pending,
        issuedOn: DateTime(2026, 11, 4),
        issuedByName: 'Shunmuga Eswari M',
      ),
      HrLetter(
        id: 2,
        type: HrLetterType.salaryCertificate,
        referenceNo: 'CLHK/SAL/2026/0042',
        subject: 'Salary Certificate',
        body: 'Date: 12 Oct 2026\nRef: CLHK/SAL/2026/0042\n\n'
            'TO WHOMSOEVER IT MAY CONCERN\n\nThis is to certify that Guna is '
            'employed with CloudHawk.\n\nFor CloudHawk,\nHR Department',
        status: HrLetterStatus.approved,
        issuedOn: DateTime(2026, 10, 12),
        approvedAt: DateTime(2026, 10, 12, 15, 20),
        approvedByName: 'GURU MANOJ R',
        approvedByRole: 'Super Admin',
        signature: 'GURU MANOJ R',
        signatureHash: 'A1B2C3D4E5F6',
      ),
      HrLetter(
        id: 1,
        type: HrLetterType.experience,
        referenceNo: 'CLHK/EXP/2026/0009',
        body: 'TO WHOMSOEVER IT MAY CONCERN\n\n[Draft]',
        status: HrLetterStatus.rejected,
        issuedOn: DateTime(2026, 9, 2),
        reviewNote: 'Joining date is wrong; please regenerate.',
      ),
    ];
  }
}

/// Company details printed on the letterhead. The backend keeps only the
/// company's name where employees can read it, so the rest lives here.
class LetterLetterhead {
  /// Shown in the header when there is no [logoAsset].
  final String companyName;

  /// "For …" in the sign-off.
  final String signOffName;

  /// Line under the logo and the sign-off, e.g. the parent company.
  final String? tagline;
  /// Wordmark on a transparent background, cropped to the artwork.
  final String? logoAsset;
  final String? website;
  final String? phone;
  final String? email;

  const LetterLetterhead({
    required this.companyName,
    required this.signOffName,
    this.tagline,
    this.logoAsset,
    this.website,
    this.phone,
    this.email,
  });

  static const LetterLetterhead cloudHawk = LetterLetterhead(
    companyName: 'CloudHawk',
    signOffName: 'CLOUD HAWK',
    tagline: 'By Suraj Industries',
    logoAsset: 'assets/images/logo_wordmark.png',
    website: 'www.cloudhawk.in',
    phone: '+91 78457 30882',
    email: 'info@cloudhawk.in',
  );

  /// CloudHawk's letterhead for CloudHawk (and when the name is unknown);
  /// other companies on the platform get their name only, never CloudHawk's
  /// logo or contact details.
  static LetterLetterhead forCompany(String? name) {
    final key = (name ?? '').toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
    if (key.isEmpty || key.contains('cloudhawk')) return cloudHawk;
    return LetterLetterhead(companyName: name!, signOffName: name.toUpperCase());
  }
}

/// One A4 sheet, in PDF points (1/72 inch). The PDF and the on-screen
/// preview both lay the letter out with these numbers, so they match.
class LetterPage {
  LetterPage._();

  static const double width = 595.28;
  static const double height = 841.89;

  /// One-inch side margins, as in a typed business letter.
  static const double marginX = 72;
  static const double marginTop = 40;
  static const double marginBottom = 64;

  /// Tinos is drawn to Times New Roman's metrics; see pubspec.yaml.
  static const String fontFamily = 'Tinos';
  static const String regularAsset = 'assets/fonts/Tinos-Regular.ttf';
  static const String boldAsset = 'assets/fonts/Tinos-Bold.ttf';
  static const String italicAsset = 'assets/fonts/Tinos-Italic.ttf';

  static const double bodySize = 11.5;

  /// Line height as a multiple of [bodySize].
  static const double lineHeight = 1.45;

  /// Half-inch first-line indent for body paragraphs.
  static const double indent = 36;
  static const double paragraphGap = 11;
  static const double logoHeight = 46;

  /// Width of the label column in a details table.
  static const double detailLabelWidth = 150;

  /// Room for "1." before a numbered term.
  static const double listMarkerWidth = 22;

  /// Width of each signature column in the sign-off.
  static const double signColumnWidth = 200;

  /// Space left to sign by hand above a signature rule.
  static const double signSpace = 42;

  static const int ink = 0xFF1A1A1A;
  static const int muted = 0xFF5B5B5B;
  static const int blue = 0xFF3D86C6;
  static const int gold = 0xFFE8A93C;
  static const int red = 0xFFDC4B4B;

  /// Table rules and the shaded label column.
  static const int rule = 0xFFD5DCE6;
  static const int shade = 0xFFF3F6FA;

  /// Letters the recipient signs and returns.
  static bool needsAcceptance(HrLetterType type) =>
      type == HrLetterType.offer || type == HrLetterType.appointment;
}

enum LetterBlockKind {
  /// "Date: …" / "Ref: …" lines.
  meta,

  /// A short all-capitals line such as "TO WHOMSOEVER IT MAY CONCERN".
  heading,

  /// "Dear …,".
  salutation,

  /// Running text: justified, first line indented.
  paragraph,

  /// Lines kept as written, e.g. "Warm regards, / HR Department".
  lines,

  /// A short line ending in ":", e.g. "Terms and Conditions:".
  section,

  /// "Label: value" lines, set as a two-column table.
  details,

  /// "1. …" or "- …" lines, set as a list with hanging indents.
  list,
}

/// A letter body split at its blank lines, each block tagged with how to
/// set it. Bodies are plain text from the backend's templates or HR.
class LetterBlock {
  final LetterBlockKind kind;
  final List<String> lines;

  const LetterBlock(this.kind, this.lines);

  String get text => lines.join('\n');

  static final RegExp _meta = RegExp(
    r'^(date|dated|ref|ref\.|ref no\.?|reference(\s+no\.?)?)\s*[:.\-]',
    caseSensitive: false,
  );
  static final RegExp _salutation = RegExp(
    r'^(dear|respected|sir|madam)\b',
    caseSensitive: false,
  );
  static final RegExp _listItem = RegExp(r'^(\d{1,2}[.)]|[-•*])\s+(.+)$');
  static final RegExp _detail = RegExp(r'^[^:]{2,32}:\s*\S');
  static final RegExp _closing = RegExp(
    r'^((warm|best|kind|with)\s+regards|regards|sincerely|yours|thank|thanks|for\s)',
    caseSensitive: false,
  );

  /// Splits "Ref: CLHK/1" into ("Ref:", " CLHK/1") for a bold label.
  static (String, String) label(String line) {
    final i = line.indexOf(':');
    return i < 0 ? ('', line) : (line.substring(0, i + 1), line.substring(i + 1));
  }

  /// Splits a list line into its marker ("1." or "•"), an optional bold
  /// lead-in such as "Probation:", and the rest.
  static (String, String, String) listItem(String line) {
    final m = _listItem.firstMatch(line);
    if (m == null) return ('•', '', line);
    final raw = m.group(1)!;
    final marker = RegExp(r'\d').hasMatch(raw)
        ? '${raw.replaceAll(RegExp(r'[.)]'), '')}.'
        : '•';
    final text = m.group(2)!;
    final colon = text.indexOf(':');
    if (colon > 0 &&
        colon <= 32 &&
        text.substring(0, colon).trim().split(RegExp(r'\s+')).length <= 4) {
      return (marker, text.substring(0, colon + 1), text.substring(colon + 1));
    }
    return (marker, '', text);
  }

  static List<LetterBlock> parse(String body) {
    final blocks = <LetterBlock>[];
    for (final raw in body.replaceAll('\r\n', '\n').split(RegExp(r'\n\s*\n'))) {
      final lines = [
        for (final line in raw.split('\n'))
          if (line.trim().isNotEmpty) line.trim(),
      ];
      if (lines.isEmpty) continue;
      final first = lines.first;
      final single = lines.length == 1;

      final LetterBlockKind kind;
      if (lines.every(_meta.hasMatch)) {
        kind = LetterBlockKind.meta;
      } else if (single && _isHeading(first)) {
        kind = LetterBlockKind.heading;
      } else if (single && _isSection(first)) {
        kind = LetterBlockKind.section;
      } else if (single && first.length < 80 && _salutation.hasMatch(first)) {
        kind = LetterBlockKind.salutation;
      } else if (lines.every(_listItem.hasMatch)) {
        kind = LetterBlockKind.list;
      } else if (!single && lines.every(_detail.hasMatch)) {
        kind = LetterBlockKind.details;
      } else if (!single || (first.length < 60 && _closing.hasMatch(first))) {
        kind = LetterBlockKind.lines;
      } else {
        kind = LetterBlockKind.paragraph;
      }
      blocks.add(LetterBlock(kind, lines));
    }
    return blocks;
  }

  static bool _isSection(String s) =>
      s.length <= 50 &&
      s.endsWith(':') &&
      s.trim().split(RegExp(r'\s+')).length <= 5;

  static bool _isHeading(String s) =>
      s.length <= 60 &&
      s == s.toUpperCase() &&
      RegExp(r'[A-Z]').hasMatch(s) &&
      !s.endsWith('.');
}

/// Builds a letter as an A4 PDF, generated on the device: the backend keeps
/// letters as text and has no PDF endpoint.
///
/// Letterhead with logo and contact details, a blue rule, the subject in
/// spaced capitals over a gold bar, then the letter in Times-style serif
/// (Tinos) at 12 pt with 1.5 spacing, one-inch margins and indented,
/// justified paragraphs, and a "For … / Authorized Signatory" sign-off;
/// blue and gold ribbons in the top-right corner and along the bottom edge.
/// Letters not yet approved carry a diagonal DRAFT (or REJECTED) watermark.
class HrLetterPdf {
  HrLetterPdf._();

  static final DateFormat _dateTime = DateFormat('dd MMM yyyy, hh:mm a');

  static const PdfColor _text = PdfColor.fromInt(LetterPage.ink);
  static const PdfColor _muted = PdfColor.fromInt(LetterPage.muted);
  static const PdfColor _blue = PdfColor.fromInt(LetterPage.blue);
  static const PdfColor _gold = PdfColor.fromInt(LetterPage.gold);
  static const PdfColor _red = PdfColor.fromInt(LetterPage.red);
  static const PdfColor _rule = PdfColor.fromInt(LetterPage.rule);
  static const PdfColor _shade = PdfColor.fromInt(LetterPage.shade);

  /// Extra space between lines on top of Tinos's own line height
  /// (1.107 × size), making 1.5 spacing like the preview.
  static double _gap(double size) => size * (LetterPage.lineHeight - 1.107);

  static Future<Uint8List> generate(HrLetter letter, {String? companyName}) async {
    final head = LetterLetterhead.forCompany(companyName);
    final (fonts, extras, logo, signature) = await (
      _fonts(),
      _extras(),
      _logo(head.logoAsset),
      _signatureImage(letter),
    ).wait;
    // Tinos has no rupee sign; without the downloaded fallback, spell it.
    String text(String s) => extras.rupee == null ? s.replaceAll('₹', 'Rs.') : s;

    final theme = pw.ThemeData.withFont(
      base: fonts.regular,
      bold: fonts.bold,
      italic: fonts.italic,
      icons: extras.icons,
      fontFallback: [if (extras.rupee != null) extras.rupee!],
    );

    final watermark = switch (letter.status) {
      HrLetterStatus.pending => ('DRAFT · AWAITING APPROVAL', _gold),
      HrLetterStatus.rejected => ('REJECTED', _red),
      HrLetterStatus.approved => null,
    };

    final body = pw.TextStyle(
      font: fonts.regular,
      fontBold: fonts.bold,
      fontSize: LetterPage.bodySize,
      lineSpacing: _gap(LetterPage.bodySize),
      color: _text,
    );
    final bodyBold = body.copyWith(fontWeight: pw.FontWeight.bold);

    final pageTheme = pw.PageTheme(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(
        LetterPage.marginX,
        LetterPage.marginTop,
        LetterPage.marginX,
        LetterPage.marginBottom,
      ),
      buildBackground: (_) => pw.FullPage(
        ignoreMargins: true,
        child: pw.Stack(
          children: [
            pw.Positioned.fill(child: pw.CustomPaint(painter: _paintRibbons)),
            if (watermark != null)
              pw.Align(
                alignment: const pw.Alignment(0.12, 0.18),
                child: _watermark(watermark.$1, watermark.$2, fonts.bold),
              ),
          ],
        ),
      ),
    );

    pw.Widget letterhead() => _letterhead(head, logo, fonts, extras.icons != null);
    List<pw.Widget> content() => [
          pw.SizedBox(height: 18),
          pw.Center(
            child: pw.Text(
              text(letter.title).toUpperCase(),
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(
                font: fonts.bold,
                fontSize: 14,
                letterSpacing: 1.8,
                color: _text,
              ),
            ),
          ),
          pw.SizedBox(height: 8),
          pw.Center(child: pw.Container(width: 68, height: 2, color: _gold)),
          pw.SizedBox(height: 20),
          for (final block in LetterBlock.parse(text(letter.body)))
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: LetterPage.paragraphGap),
              child: _block(block, body, bodyBold),
            ),
        ];
    pw.Widget signOff() => _signOff(letter, head, signature, fonts, text);

    pw.MultiPage multiPage() => pw.MultiPage(
          pageTheme: pageTheme,
          header: (context) =>
              context.pageNumber == 1 ? letterhead() : pw.SizedBox(),
          footer: (context) => context.pagesCount < 2
              ? pw.SizedBox()
              : pw.Align(
                  alignment: pw.Alignment.centerRight,
                  child: pw.Text(
                    'Page ${context.pageNumber} of ${context.pagesCount}',
                    style: pw.TextStyle(font: fonts.regular, fontSize: 9, color: _muted),
                  ),
                ),
          build: (_) => [...content(), pw.SizedBox(height: 16), signOff()],
        );

    // Pages are laid out as they are added, so a trial run tells whether the
    // letter fits on one sheet. If it does, set it as a single page with the
    // sign-off at the foot, so the letter fills the sheet; if not, let it
    // flow over as many pages as it needs.
    final trial = pw.Document(theme: theme)..addPage(multiPage());
    final fitsOnePage = trial.document.pdfPageList.pages.length == 1;

    final document = pw.Document(
      title: '${letter.title} ${letter.referenceNo ?? ''}'.trim(),
      author: head.companyName,
      theme: theme,
    );
    document.addPage(
      fitsOnePage
          ? pw.Page(
              pageTheme: pageTheme,
              build: (_) => pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  letterhead(),
                  ...content(),
                  pw.Spacer(),
                  pw.SizedBox(height: 16),
                  signOff(),
                ],
              ),
            )
          : multiPage(),
    );

    return document.save();
  }

  static pw.Widget _block(LetterBlock block, pw.TextStyle body, pw.TextStyle bold) {
    pw.Widget labelled(String line) {
      final (label, value) = LetterBlock.label(line);
      return pw.RichText(
        text: pw.TextSpan(style: body, children: [
          pw.TextSpan(text: label, style: bold),
          pw.TextSpan(text: value),
        ]),
      );
    }

    switch (block.kind) {
      case LetterBlockKind.meta:
        // Ref on the left, date on the right, as on a printed letter.
        final ref = block.lines.where((l) => !l.toLowerCase().startsWith('date'));
        final date = block.lines.where((l) => l.toLowerCase().startsWith('date'));
        return pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [for (final l in ref) labelled(l)],
            ),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [for (final l in date) labelled(l)],
            ),
          ],
        );
      case LetterBlockKind.heading:
        return pw.Center(
          child: pw.Text(
            block.text,
            style: bold.copyWith(
              letterSpacing: 0.6,
              decoration: pw.TextDecoration.underline,
            ),
          ),
        );
      case LetterBlockKind.section:
        return pw.Text(block.text, style: bold.copyWith(color: _blue));
      case LetterBlockKind.details:
        final cell = body.copyWith(lineSpacing: 0);
        const pad = pw.EdgeInsets.symmetric(horizontal: 10, vertical: 5);
        return pw.Table(
          border: pw.TableBorder.all(color: _rule, width: 0.7),
          columnWidths: const {
            0: pw.FixedColumnWidth(LetterPage.detailLabelWidth),
            1: pw.FlexColumnWidth(),
          },
          defaultVerticalAlignment: pw.TableCellVerticalAlignment.full,
          children: [
            for (final line in block.lines)
              pw.TableRow(children: [
                pw.Container(
                  color: _shade,
                  padding: pad,
                  child: pw.Text(
                    LetterBlock.label(line).$1.replaceAll(':', ''),
                    style: cell.copyWith(fontWeight: pw.FontWeight.bold),
                  ),
                ),
                pw.Padding(
                  padding: pad,
                  child: pw.Text(LetterBlock.label(line).$2.trim(), style: cell),
                ),
              ]),
          ],
        );
      case LetterBlockKind.list:
        return pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            for (final (i, line) in block.lines.indexed)
              pw.Padding(
                padding: pw.EdgeInsets.only(top: i == 0 ? 0 : 4),
                child: pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.SizedBox(
                      width: LetterPage.listMarkerWidth,
                      child: pw.Text(LetterBlock.listItem(line).$1, style: body),
                    ),
                    pw.Expanded(
                      child: pw.RichText(
                        textAlign: pw.TextAlign.justify,
                        text: pw.TextSpan(style: body, children: [
                          pw.TextSpan(text: LetterBlock.listItem(line).$2, style: bold),
                          pw.TextSpan(text: LetterBlock.listItem(line).$3),
                        ]),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      case LetterBlockKind.paragraph:
        return pw.RichText(
          textAlign: pw.TextAlign.justify,
          text: pw.TextSpan(style: body, children: [
            pw.WidgetSpan(child: pw.SizedBox(width: LetterPage.indent)),
            pw.TextSpan(text: block.text),
          ]),
        );
      case LetterBlockKind.salutation:
      case LetterBlockKind.lines:
        return pw.Text(block.text, style: body);
    }
  }

  /// Opens the share / save sheet (a download on the web). False when the
  /// person dismissed it.
  static Future<bool> share(HrLetter letter, {String? companyName}) async {
    final bytes = await generate(letter, companyName: companyName);
    final ref = (letter.referenceNo ?? 'letter-${letter.id}')
        .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-');
    return Printing.sharePdf(
      bytes: bytes,
      filename: '${letter.type.name}-$ref.pdf',
      subject: letter.title,
    );
  }

  static pw.Widget _letterhead(
    LetterLetterhead head,
    pw.ImageProvider? logo,
    _LetterFonts fonts,
    bool hasIcons,
  ) {
    pw.Widget contact(int icon, String value) => pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 4),
          child: pw.Row(
            mainAxisSize: pw.MainAxisSize.min,
            children: [
              if (hasIcons) ...[
                pw.Icon(pw.IconData(icon), size: 10.5, color: _blue),
                pw.SizedBox(width: 5),
              ],
              pw.Text(
                value,
                style: pw.TextStyle(font: fonts.regular, fontSize: 10.5, color: _text),
              ),
            ],
          ),
        );

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  if (logo != null)
                    pw.SizedBox(
                      height: LetterPage.logoHeight,
                      child: pw.Image(logo, fit: pw.BoxFit.contain),
                    )
                  else
                    pw.Text(
                      head.companyName,
                      style: pw.TextStyle(font: fonts.bold, fontSize: 20, color: _blue),
                    ),
                  if (head.tagline != null) ...[
                    pw.SizedBox(height: 5),
                    pw.Text(
                      head.tagline!,
                      style: pw.TextStyle(font: fonts.italic, fontSize: 11, color: _muted),
                    ),
                  ],
                ],
              ),
            ),
            // Clear of the corner ribbon.
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 4),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  if (head.website != null) contact(0xe894, head.website!), // language
                  if (head.phone != null) contact(0xe0b0, head.phone!), // call
                  if (head.email != null) contact(0xe0be, head.email!), // email
                ],
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 10),
        pw.Container(height: 1, color: _blue),
      ],
    );
  }

  /// The company's signatory on the left and, on letters the recipient
  /// returns, their acceptance on the right, each over a signature rule;
  /// the digital-signature line runs underneath.
  static pw.Widget _signOff(
    HrLetter letter,
    LetterLetterhead head,
    pw.ImageProvider? signature,
    _LetterFonts fonts,
    String Function(String) text,
  ) {
    final bold = pw.TextStyle(font: fonts.bold, fontSize: LetterPage.bodySize, color: _text);
    final muted = pw.TextStyle(font: fonts.regular, fontSize: 10, color: _muted);

    pw.Widget column({
      required String heading,
      pw.Widget? mark,
      required String name,
      required String caption,
    }) =>
        pw.SizedBox(
          width: LetterPage.signColumnWidth,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(heading, style: bold),
              pw.SizedBox(
                height: LetterPage.signSpace,
                child: mark == null
                    ? null
                    : pw.Align(alignment: pw.Alignment.bottomLeft, child: mark),
              ),
              pw.Container(height: 0.8, color: _muted),
              pw.SizedBox(height: 5),
              pw.Text(name, style: bold),
              pw.SizedBox(height: 1),
              pw.Text(caption, style: muted),
            ],
          ),
        );

    final signed = letter.isSigned;
    final company = column(
      heading: 'For ${head.signOffName}',
      mark: signed && signature != null
          ? pw.SizedBox(height: 38, child: pw.Image(signature, fit: pw.BoxFit.contain))
          : null,
      name: signed ? text(letter.signature!) : 'Authorized Signatory',
      caption: signed
          ? 'Authorized Signatory'
              '${letter.approvedByRole == null ? '' : ' · ${text(letter.approvedByRole!)}'}'
          : head.companyName,
    );

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            company,
            if (LetterPage.needsAcceptance(letter.type))
              column(
                heading: 'Accepted by',
                name: text(letter.employeeName ?? 'Candidate'),
                caption: 'Signature & Date',
              ),
          ],
        ),
        if (signed) ...[
          pw.SizedBox(height: 12),
          pw.Text(
            'Digitally signed'
            '${letter.approvedAt == null ? '' : ' on ${_dateTime.format(letter.approvedAt!)}'}'
            '${letter.signatureHash == null ? '' : '  ·  Verification code ${letter.signatureHash}'}',
            style: pw.TextStyle(font: fonts.regular, fontSize: 9, color: PdfColors.green800),
          ),
        ],
        if (letter.status == HrLetterStatus.rejected && letter.reviewNote != null) ...[
          pw.SizedBox(height: 10),
          pw.Text(
            'Rejected: ${text(letter.reviewNote!)}',
            style: pw.TextStyle(font: fonts.regular, fontSize: 10, color: _red),
          ),
        ],
      ],
    );
  }

  /// A faint stamp across the middle of the page.
  static pw.Widget _watermark(String label, PdfColor color, pw.Font font) {
    return pw.Transform.rotate(
      angle: 0.4,
      child: pw.Opacity(
        opacity: 0.16,
        child: pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: color, width: 2.5),
            borderRadius: pw.BorderRadius.circular(8),
          ),
          child: pw.Text(
            label,
            style: pw.TextStyle(font: font, fontSize: 27, letterSpacing: 2, color: color),
          ),
        ),
      ),
    );
  }

  /// Corner ribbon top-right and the gold / blue / red band along the
  /// bottom. PDF coordinates start at the bottom-left.
  static void _paintRibbons(PdfGraphics canvas, PdfPoint size) {
    final w = size.x, h = size.y;
    void shape(PdfColor color, List<(double, double)> points) {
      canvas.setFillColor(color);
      canvas.moveTo(points.first.$1, points.first.$2);
      for (final p in points.skip(1)) {
        canvas.lineTo(p.$1, p.$2);
      }
      canvas.closePath();
      canvas.fillPath();
    }

    // Top-right: a blue band with gold in the corner beyond it.
    shape(_blue, [(w - 72, h), (w - 34, h), (w, h - 58), (w, h - 122)]);
    shape(_gold, [(w - 34, h), (w, h), (w, h - 58)]);

    // Bottom edge: blue band, gold wedge on the left, red on the right.
    shape(_blue, [(0, 0), (w, 0), (w, 9), (0, 9)]);
    shape(_gold, [(0, 0), (110, 0), (96, 9), (0, 20)]);
    shape(_red, [(w - 120, 0), (w, 0), (w, 18), (w - 104, 9)]);
  }

  static _LetterFonts? _fontCache;

  /// Tinos, bundled with the app, so the letter is set the same offline.
  static Future<_LetterFonts> _fonts() async {
    return _fontCache ??= await () async {
      final (regular, bold, italic) = await (
        rootBundle.load(LetterPage.regularAsset),
        rootBundle.load(LetterPage.boldAsset),
        rootBundle.load(LetterPage.italicAsset),
      ).wait;
      return _LetterFonts(pw.Font.ttf(regular), pw.Font.ttf(bold), pw.Font.ttf(italic));
    }();
  }

  /// Downloaded extras: a serif with the rupee sign, and Material icons for
  /// the letterhead. Offline, the PDF spells "Rs." and drops the icons.
  static Future<({pw.Font? rupee, pw.Font? icons})> _extras() async {
    const limit = Duration(seconds: 8);
    Future<pw.Font?> get(Future<pw.Font> Function() load) async {
      try {
        final font = await load().timeout(limit);
        // A failed download comes back as built-in Helvetica, not an error.
        return font is pw.TtfFont ? font : null;
      } catch (_) {
        return null;
      }
    }

    final (rupee, icons) = await (
      get(PdfGoogleFonts.notoSerifRegular),
      get(PdfGoogleFonts.materialIcons),
    ).wait;
    return (rupee: rupee, icons: icons);
  }

  static Uint8List? _logoCache;

  /// The logo with its square canvas's white margins cropped away.
  static Future<pw.ImageProvider?> _logo(String? asset) async {
    if (asset == null) return null;
    try {
      if (_logoCache == null) {
        final data = await rootBundle.load(asset);
        final source = img.decodeImage(data.buffer.asUint8List());
        if (source == null) return null;
        final trimmed = img.trim(source, mode: img.TrimMode.bottomRightColor);
        _logoCache = img.encodePng(trimmed);
      }
      return pw.MemoryImage(_logoCache!);
    } catch (_) {
      return null;
    }
  }

  /// The signer's saved signature, if the letter has one and it loads; the
  /// PDF shows the signer's name either way.
  static Future<pw.ImageProvider?> _signatureImage(HrLetter letter) async {
    final path = letter.signatureImage;
    if (!letter.isSigned || path == null) return null;
    try {
      return await networkImage(ApiClient.fileUrl(path))
          .timeout(const Duration(seconds: 8));
    } catch (_) {
      return null;
    }
  }
}

class _LetterFonts {
  final pw.Font regular;
  final pw.Font bold;
  final pw.Font italic;

  const _LetterFonts(this.regular, this.bold, this.italic);
}
