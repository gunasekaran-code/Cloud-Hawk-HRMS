import '../models/holiday_model.dart';
import 'api_client.dart';

/// Where the Holidays page gets the company's holidays.
///
/// The app uses [instance]; swap in [DemoHolidayService] to work on the UI
/// without the backend.
abstract class HolidayService {
  static HolidayService instance = ApiHolidayService();

  /// The holidays falling in [year], soonest first.
  Future<List<CompanyHoliday>> load(int year);
}

/// Backed by `GET /holidays?year=YYYY`, which places yearly holidays on
/// that year's date.
class ApiHolidayService implements HolidayService {
  ApiHolidayService({ApiClient? api}) : _api = api ?? ApiClient.instance;

  final ApiClient _api;

  @override
  Future<List<CompanyHoliday>> load(int year) async {
    final data = await _api.get('/holidays', query: {'year': '$year'});
    final holidays = [
      if (data is List)
        for (final h in data)
          if (h is Map)
            if (_date(h['occurs_on'] ?? h['holiday_date']) case final date?)
              CompanyHoliday(
                id: '${h['id']}',
                name: '${h['name'] ?? 'Holiday'}',
                date: date,
                type: '${h['recurring']}' == '1' || h['recurring'] == true
                    ? HolidayType.yearly
                    : HolidayType.oneTime,
              ),
    ];
    return holidays..sort((a, b) => a.date.compareTo(b.date));
  }

  static DateTime? _date(Object? value) {
    final d = DateTime.tryParse('${value ?? ''}');
    return d == null ? null : DateTime(d.year, d.month, d.day);
  }
}

/// Sample holidays: three yearly ones every year, plus two one-off ones in
/// the current year.
class DemoHolidayService implements HolidayService {
  DemoHolidayService({DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  static const Duration _latency = Duration(milliseconds: 350);

  @override
  Future<List<CompanyHoliday>> load(int year) async {
    await Future<void>.delayed(_latency);
    CompanyHoliday yearly(String id, String name, int month, int day) =>
        CompanyHoliday(
          id: id,
          name: name,
          date: DateTime(year, month, day),
          type: HolidayType.yearly,
        );

    return [
      yearly('1', 'Republic Day', 1, 26),
      yearly('2', 'Independence Day', 8, 15),
      if (year == _clock().year) ...[
        CompanyHoliday(
          id: '3',
          name: 'Saraswathi Pooja',
          date: DateTime(year, 10, 19),
          type: HolidayType.oneTime,
        ),
        CompanyHoliday(
          id: '4',
          name: 'Vijayadasami',
          date: DateTime(year, 10, 20),
          type: HolidayType.oneTime,
        ),
      ],
      yearly('5', 'Christmas', 12, 25),
    ];
  }
}
