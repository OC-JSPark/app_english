import 'package:factory_core/factory_core.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:test/test.dart';

void main() {
  setUpAll(() => initializeDateFormatting('ko'));

  test('ymd', () {
    expect(Formatters.ymd(DateTime(2026, 12, 1)), '2026-12-01');
  });

  test('ymdWeekday (ko)', () {
    expect(Formatters.ymdWeekday(DateTime(2026, 12, 11)), '2026.12.11 (금)');
  });

  test('number', () {
    expect(Formatters.number(1234567), '1,234,567');
  });

  test('duration', () {
    expect(Formatters.duration(const Duration(seconds: 30)), '30초');
    expect(Formatters.duration(const Duration(minutes: 5, seconds: 30)), '5분 30초');
    expect(Formatters.duration(const Duration(hours: 1, minutes: 5)), '1시간 5분');
    expect(Formatters.duration(const Duration(hours: 2)), '2시간');
  });

  test('dateOnly', () {
    expect(Formatters.dateOnly(DateTime(2026, 12, 11, 23, 59)), DateTime(2026, 12, 11));
  });
}
