import 'enums.dart';
import 'json.dart';

/// 지난 학습 기록 한 개 (`GET /workout/history?page`의 items, 최근 완료 순·페이지당 20개)
class HistoryItem {
  const HistoryItem({
    required this.dayCode,
    required this.weekNo,
    required this.dayNo,
    this.type = DayType.study,
    required this.unitTitle,
    this.completedAt,
    required this.completedLocalDate,
    required this.activeSec,
    this.testScore,
    this.journalFirstLine,
  });

  factory HistoryItem.fromJson(Json json) => HistoryItem(
        dayCode: stringOr(json['day_code']),
        weekNo: intOr(json['week_no']),
        dayNo: intOr(json['day_no']),
        type: DayType.fromWire(json['type']),
        unitTitle: stringOr(json['unit_title']),
        completedAt: dateTimeOrNull(json['completed_at']),
        completedLocalDate: stringOr(json['completed_local_date']),
        activeSec: intOr(json['active_sec']),
        testScore: intOrNull(json['test_score']),
        journalFirstLine: stringOrNull(json['journal_first_line']),
      );

  final String dayCode;
  final int weekNo;
  final int dayNo;

  /// study 또는 weekly_check (주간 점검은 testScore가 null)
  final DayType type;
  final String unitTitle;
  final DateTime? completedAt;

  /// 완료한 날 `YYYY-MM-DD`
  final String completedLocalDate;

  /// 그날 학습 시간(초)
  final int activeSec;
  final int? testScore;

  /// 학습일지 첫 줄 (미리보기)
  final String? journalFirstLine;

  Json toJson() => {
        'day_code': dayCode,
        'week_no': weekNo,
        'day_no': dayNo,
        'type': type.wire,
        'unit_title': unitTitle,
        'completed_at': dateTimeToJson(completedAt),
        'completed_local_date': completedLocalDate,
        'active_sec': activeSec,
        'test_score': testScore,
        'journal_first_line': journalFirstLine,
      };
}
