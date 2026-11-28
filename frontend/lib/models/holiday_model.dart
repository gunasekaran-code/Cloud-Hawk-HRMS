enum HolidayType {
  /// Repeats on the same day every year.
  yearly('Yearly'),
  oneTime('One-time');

  const HolidayType(this.label);
  final String label;
}

/// A company holiday as it falls in one year (`holidays` row; a yearly one
/// is placed on that year's date by the server as `occurs_on`).
class CompanyHoliday {
  final String id;
  final String name;

  /// When it falls in the year asked for.
  final DateTime date;
  final HolidayType type;

  const CompanyHoliday({
    required this.id,
    required this.name,
    required this.date,
    required this.type,
  });

  /// Today or later, compared by date only.
  bool isUpcoming(DateTime now) =>
      !date.isBefore(DateTime(now.year, now.month, now.day));
}
