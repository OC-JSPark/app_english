import 'package:intl/intl.dart';

/// 날짜·숫자 포맷 함수 모음. 한국어(ko) 기본.
abstract final class Formatters {
  /// 2026-12-11
  static String ymd(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

  /// 2026.12.11 (목)
  static String ymdWeekday(DateTime d, {String locale = 'ko'}) =>
      DateFormat('yyyy.MM.dd (E)', locale).format(d);

  /// 1,234,567
  static String number(num n, {String locale = 'ko'}) =>
      NumberFormat.decimalPattern(locale).format(n);

  /// 초 → "1시간 5분" / "5분 30초" / "30초"
  static String duration(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    final s = d.inSeconds.remainder(60);
    if (h > 0) return m > 0 ? '$h시간 $m분' : '$h시간';
    if (m > 0) return s > 0 ? '$m분 $s초' : '$m분';
    return '$s초';
  }

  /// 사용자 로컬 날짜(시간 제외). 스트릭 등 "하루" 단위 계산에 쓴다.
  static DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  /// 사용자 기기 기준 오늘 날짜 문자열 `YYYY-MM-DD`.
  /// 서버에 보내는 `client_local_date` 값으로 쓴다. [now]는 테스트용.
  static String localYmd([DateTime? now]) => ymd(dateOnly(now ?? DateTime.now()));
}
