import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../theme/app_theme.dart';

/// A six-week month grid starting on Sunday, marking today, week-offs and
/// [highlighted] dates (holidays, leave). Days outside [month] are faded.
class MonthCalendar extends StatelessWidget {
  /// Any date in the month to show.
  final DateTime month;
  final DateTime today;

  /// Dates drawn in the highlight colour; only the date part is compared.
  final Set<DateTime> highlighted;
  final Color highlightColor;

  /// Which days are week-offs. Defaults to Sundays.
  final bool Function(DateTime day) isWeekOff;

  final ValueChanged<DateTime>? onDayTap;

  const MonthCalendar({
    super.key,
    required this.month,
    required this.today,
    this.highlighted = const {},
    this.highlightColor = AppColors.emerald,
    this.isWeekOff = _isSunday,
    this.onDayTap,
  });

  static bool _isSunday(DateTime day) => day.weekday == DateTime.sunday;

  static DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  @override
  Widget build(BuildContext context) {
    final first = DateTime(month.year, month.month, 1);
    // DateTime.weekday is 1 (Mon)–7 (Sun); Sunday starts the week here.
    final gridStart = first.subtract(Duration(days: first.weekday % 7));
    final todayDate = dateOnly(today);
    final marked = highlighted.map(dateOnly).toSet();
    // A Sunday-first week, labelled in the app's language.
    final weekdays = [
      for (var i = 0; i < 7; i++)
        DateFormat.E().format(gridStart.add(Duration(days: i))),
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            for (final d in weekdays)
              Expanded(
                child: Center(
                  child: Text(
                    d,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: context.textSubtle.withValues(alpha: 0.8),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        for (var week = 0; week < 6; week++) ...[
          if (week > 0) const SizedBox(height: 6),
          Row(
            children: [
              for (var i = 0; i < 7; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: _buildDay(
                    context,
                    // Calendar arithmetic, not 24h steps, so DST can't skew it.
                    DateTime(gridStart.year, gridStart.month,
                        gridStart.day + week * 7 + i),
                    todayDate,
                    marked,
                  ),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildDay(
    BuildContext context,
    DateTime day,
    DateTime today,
    Set<DateTime> marked,
  ) {
    final inMonth = day.month == month.month;
    final isToday = day == today;
    final isHighlighted = inMonth && marked.contains(day);
    final weekOff = isWeekOff(day);

    Color? fill;
    Color text = context.textBody;
    final todayColor = context.isDarkMode ? AppColors.ink300 : AppColors.ink500;
    if (isToday) {
      fill = context.cardSurface;
      text = todayColor;
    } else if (isHighlighted) {
      fill = highlightColor.withValues(alpha: 0.16);
      text = highlightColor;
    } else if (weekOff) {
      fill = context.mutedFill;
      text = context.textSubtle;
    } else if (inMonth) {
      fill = context.subtleFill;
    }
    if (!inMonth) text = context.textSubtle.withValues(alpha: 0.45);

    return AspectRatio(
      aspectRatio: 1.2,
      child: Material(
        color: fill ?? Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: isToday
              ? BorderSide(color: todayColor, width: 2)
              : BorderSide.none,
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onDayTap == null ? null : () => onDayTap!(day),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '${day.day}',
                style: TextStyle(
                  fontFamily: AppTypography.heading,
                  fontSize: 14,
                  fontWeight:
                      isToday || isHighlighted ? FontWeight.w800 : FontWeight.w500,
                  color: text,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Square swatch + label, for a calendar's legend.
class CalendarLegendItem extends StatelessWidget {
  final String label;
  final Color fill;
  final Color border;

  const CalendarLegendItem({
    super.key,
    required this.label,
    required this.fill,
    required this.border,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 13,
          height: 13,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(3),
            border: Border.all(color: border, width: 1.4),
          ),
        ),
        const SizedBox(width: 6),
        Text(label, style: TextStyle(fontSize: 12.5, color: context.textSubtle)),
      ],
    );
  }
}
