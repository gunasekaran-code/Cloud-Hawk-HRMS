import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'app_loader.dart';
import 'app_dropdown.dart';

/// The app's list table: a light-blue header row that always shows, rows
/// divided by hairlines, and a centred [emptyMessage] under the header when
/// there's nothing to list. While [loading] with no rows yet, the
/// [AppLoader] shows there instead.
///
/// Below [minWidth] the table scrolls sideways instead of squeezing its
/// columns; the empty message stays centred on screen.
///
/// ```dart
/// AppTable(
///   headers: const ['DATE', 'TYPE', 'STATUS'],
///   emptyMessage: 'No requests.',
///   rows: [
///     for (final r in requests)
///       [Text(formatDate(r.date), style: AppTable.valueStyle(context)), ...],
///   ],
/// )
/// ```
class AppTable extends StatelessWidget {
  final List<String> headers;

  /// One list of cells per row, in [headers] order.
  final List<List<Widget>> rows;
  final String emptyMessage;

  /// The first page is loading: shows [AppLoader] in place of
  /// [emptyMessage]. Ignored once there are rows.
  final bool loading;

  /// Flex widths by column index; columns left out share equally.
  final Map<int, TableColumnWidth>? columnWidths;
  final double minWidth;

  const AppTable({
    super.key,
    required this.headers,
    required this.rows,
    required this.emptyMessage,
    this.loading = false,
    this.columnWidths,
    this.minWidth = 640,
  });

  /// Text style for plain cell values.
  static TextStyle valueStyle(BuildContext context) => TextStyle(
        fontSize: 13.5,
        fontWeight: FontWeight.w500,
        color: context.textStrong,
      );

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(builder: (context, constraints) {
          final table = _buildTable(context);
          if (constraints.maxWidth >= minWidth) return table;
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(width: minWidth, child: table),
          );
        }),
        // Outside the scroll view, so it stays centred on a phone.
        if (rows.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 34),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: context.hairline)),
            ),
            alignment: Alignment.center,
            child: loading
                ? const AppLoader(message: 'Loading…')
                : Text(
                    emptyMessage,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 15.5, color: context.textBody),
                  ),
          ),
      ],
    );
  }

  Widget _buildTable(BuildContext context) {
    Widget cell(Widget child, {double vertical = 14}) => Padding(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: vertical),
          child: Align(alignment: Alignment.centerLeft, child: child),
        );

    final headerStyle = TextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.6,
      color: context.textSubtle,
    );

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
      child: Table(
        columnWidths: columnWidths,
        defaultColumnWidth: const FlexColumnWidth(),
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          TableRow(
            decoration: BoxDecoration(
              color: context.isDarkMode ? AppColors.ink800 : AppColors.ink50,
              border: Border(bottom: BorderSide(color: context.hairline)),
            ),
            children: [
              for (final h in headers)
                // One line always; a long heading in a narrow column
                // shrinks a little instead of breaking mid-word.
                cell(
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(h,
                        maxLines: 1, softWrap: false, style: headerStyle),
                  ),
                  vertical: 18,
                ),
            ],
          ),
          for (final row in rows)
            TableRow(
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: context.hairline)),
              ),
              children: [for (final c in row) cell(c)],
            ),
        ],
      ),
    );
  }
}

/// The outlined dropdown used to filter a table, e.g. by status. Sits in a
/// [SectionCard]'s `trailing` slot.
class AppTableFilter extends StatelessWidget {
  final String value;
  final List<String> options;
  final ValueChanged<String> onChanged;
  final double width;

  const AppTableFilter({
    super.key,
    required this.value,
    required this.onChanged,
    this.options = const ['All', 'Pending', 'Approved', 'Rejected'],
    this.width = 160,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: AppDropdown<String>(
        dense: true,
        value: value,
        items: [
          for (final s in options) DropdownMenuItem(value: s, child: Text(s)),
        ],
        onChanged: (val) {
          if (val != null) onChanged(val);
        },
      ),
    );
  }
}
