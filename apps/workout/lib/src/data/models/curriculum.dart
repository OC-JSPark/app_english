import 'day_content.dart';
import 'enums.dart';
import 'json.dart';

/// 24주 커리큘럼 (`GET /workout/curriculum` = 서버 `CurriculumOut`)
class Curriculum {
  const Curriculum({this.currentWeekNo, required this.phases});

  factory Curriculum.fromJson(Json json) => Curriculum(
        currentWeekNo: intOrNull(json['current_week_no']),
        phases: jsonList(json['phases'], PhaseSummary.fromJson),
      );

  /// 지금 주차 (모두 끝냈으면 null)
  final int? currentWeekNo;
  final List<PhaseSummary> phases;

  /// 모든 주차 (페이즈 순서대로)
  List<WeekSummary> get weeks => [for (final p in phases) ...p.weeks];

  Json toJson() => {
        'current_week_no': currentWeekNo,
        'phases': [for (final p in phases) p.toJson()],
      };
}

class PhaseSummary {
  const PhaseSummary({
    required this.code,
    required this.title,
    this.description,
    this.targetLevel,
    required this.canDo,
    required this.weekFrom,
    required this.weekTo,
    required this.weeks,
  });

  factory PhaseSummary.fromJson(Json json) => PhaseSummary(
        code: stringOr(json['code']),
        title: stringOr(json['title']),
        description: stringOrNull(json['description']),
        targetLevel: stringOrNull(json['target_level']),
        canDo: stringList(json['can_do']),
        weekFrom: intOr(json['week_from']),
        weekTo: intOr(json['week_to']),
        weeks: jsonList(json['weeks'], WeekSummary.fromJson),
      );

  /// `P1`–`P3`
  final String code;
  final String title;
  final String? description;

  /// 예: `A1→A2`
  final String? targetLevel;

  /// 페이즈 종료 Can-do
  final List<String> canDo;
  final int weekFrom;
  final int weekTo;
  final List<WeekSummary> weeks;

  Json toJson() => {
        'code': code,
        'title': title,
        'description': description,
        'target_level': targetLevel,
        'can_do': canDo,
        'week_from': weekFrom,
        'week_to': weekTo,
        'weeks': [for (final w in weeks) w.toJson()],
      };
}

class WeekSummary {
  const WeekSummary({
    required this.weekNo,
    required this.unitTitle,
    this.tedTitle,
    required this.status,
    required this.progressPct,
    this.assessment = AssessmentKind.none,
    this.isReady = true,
  });

  factory WeekSummary.fromJson(Json json) => WeekSummary(
        weekNo: intOr(json['week_no']),
        unitTitle: stringOr(json['unit_title']),
        tedTitle: stringOrNull(json['ted_title']),
        status: ProgressStatus.fromWire(json['status']),
        progressPct: intOr(json['progress_pct']),
        assessment: AssessmentKind.fromWire(json['assessment']),
        isReady: boolOr(json['is_ready'], true),
      );

  final int weekNo;
  final String unitTitle;
  final String? tedTitle;

  /// locked / in_progress / done
  final ProgressStatus status;

  /// 휴식일 아닌 Day 중 완료 비율 0–100
  final int progressPct;
  final AssessmentKind assessment;

  /// 학습 가능한 Day가 하나라도 있는지 (false면 "준비 중")
  final bool isReady;

  Json toJson() => {
        'week_no': weekNo,
        'unit_title': unitTitle,
        'ted_title': tedTitle,
        'status': status.wire,
        'progress_pct': progressPct,
        'assessment': assessment.wire,
        'is_ready': isReady,
      };
}

/// 주차 상세 (`GET /workout/weeks/{week_no}` = 서버 `WeekOut`)
class WeekDetail {
  const WeekDetail({
    required this.weekNo,
    required this.phaseCode,
    required this.unitTitle,
    this.situationKo,
    required this.canDo,
    this.assessment = AssessmentKind.none,
    required this.status,
    required this.progressPct,
    this.ted,
    required this.days,
    this.dialogue,
    this.weeklyCheck,
  });

  factory WeekDetail.fromJson(Json json) => WeekDetail(
        weekNo: intOr(json['week_no']),
        phaseCode: stringOr(json['phase_code']),
        unitTitle: stringOr(json['unit_title']),
        situationKo: stringOrNull(json['situation_ko']),
        canDo: stringList(json['can_do']),
        assessment: AssessmentKind.fromWire(json['assessment']),
        status: ProgressStatus.fromWire(json['status']),
        progressPct: intOr(json['progress_pct']),
        ted: switch (jsonMapOrNull(json['ted'])) {
          final Json t => TedTalk.fromJson(t),
          null => null,
        },
        days: jsonList(json['days'], DaySummary.fromJson),
        dialogue: switch (jsonMapOrNull(json['dialogue'])) {
          final Json d => WeekDialogue.fromJson(d),
          null => null,
        },
        weeklyCheck: switch (jsonMapOrNull(json['weekly_check'])) {
          final Json w => WeeklyCheckSummary.fromJson(w),
          null => null,
        },
      );

  final int weekNo;
  final String phaseCode;
  final String unitTitle;
  final String? situationKo;

  /// 이번 주 Can-do 2–3개 (주간 점검 `can_do_results`의 인덱스 기준)
  final List<String> canDo;
  final AssessmentKind assessment;
  final ProgressStatus status;
  final int progressPct;
  final TedTalk? ted;
  final List<DaySummary> days;
  final WeekDialogue? dialogue;

  /// 주간 점검을 마쳤으면 결과
  final WeeklyCheckSummary? weeklyCheck;

  Json toJson() => {
        'week_no': weekNo,
        'phase_code': phaseCode,
        'unit_title': unitTitle,
        'situation_ko': situationKo,
        'can_do': canDo,
        'assessment': assessment.wire,
        'status': status.wire,
        'progress_pct': progressPct,
        'ted': ted?.toJson(),
        'days': [for (final d in days) d.toJson()],
        'dialogue': dialogue?.toJson(),
        'weekly_check': weeklyCheck?.toJson(),
      };
}

/// 주차 상세 안의 Day 한 개
class DaySummary {
  const DaySummary({
    required this.code,
    required this.dayNo,
    required this.type,
    required this.status,
    required this.isReady,
    required this.stepsDone,
    this.testScore,
    this.completedAt,
  });

  factory DaySummary.fromJson(Json json) => DaySummary(
        code: stringOr(json['code']),
        dayNo: intOr(json['day_no']),
        type: DayType.fromWire(json['type']),
        status: ProgressStatus.fromWire(json['status']),
        isReady: boolOr(json['is_ready'], true),
        stepsDone: intOr(json['steps_done']),
        testScore: intOrNull(json['test_score']),
        completedAt: dateTimeOrNull(json['completed_at']),
      );

  final String code;
  final int dayNo;
  final DayType type;

  /// done / current / locked / rest
  final ProgressStatus status;

  /// false면 "준비 중"
  final bool isReady;
  final int stepsDone;

  /// 종합 테스트 최고 점수 (없으면 null)
  final int? testScore;
  final DateTime? completedAt;

  Json toJson() => {
        'code': code,
        'day_no': dayNo,
        'type': type.wire,
        'status': status.wire,
        'is_ready': isReady,
        'steps_done': stepsDone,
        'test_score': testScore,
        'completed_at': dateTimeToJson(completedAt),
      };
}

/// 주차 상세의 대화문 (완료한 Day에서 배운 줄만)
class WeekDialogue {
  const WeekDialogue({
    required this.title,
    this.situationKo,
    required this.totalLines,
    required this.revealedLines,
  });

  factory WeekDialogue.fromJson(Json json) => WeekDialogue(
        title: stringOr(json['title']),
        situationKo: stringOrNull(json['situation_ko']),
        totalLines: intOr(json['total_lines']),
        revealedLines: jsonList(json['revealed_lines'], LineText.fromJson),
      );

  final String title;
  final String? situationKo;
  final int totalLines;
  final List<LineText> revealedLines;

  Json toJson() => {
        'title': title,
        'situation_ko': situationKo,
        'total_lines': totalLines,
        'revealed_lines': [for (final l in revealedLines) l.toJson()],
      };
}

/// 주간 점검 결과 요약 (주차 상세의 `weekly_check`)
class WeeklyCheckSummary {
  const WeeklyCheckSummary({
    required this.completedAt,
    required this.recitationRating,
    required this.roleplayRatings,
    required this.canDoResults,
    this.nextGoal,
  });

  factory WeeklyCheckSummary.fromJson(Json json) => WeeklyCheckSummary(
        completedAt: dateTimeOrNull(json['completed_at']),
        recitationRating: stringOr(json['recitation_rating']),
        roleplayRatings: {
          for (final e in jsonMap(json['roleplay_ratings']).entries) e.key: stringOr(e.value),
        },
        canDoResults: {
          for (final e in jsonMap(json['can_do_results']).entries)
            if (int.tryParse(e.key) case final int i) i: boolOr(e.value),
        },
        nextGoal: stringOrNull(json['next_goal']),
      );

  final DateTime? completedAt;
  final String recitationRating;
  final Map<String, String> roleplayRatings;

  /// Can-do 인덱스 → 예/아직
  final Map<int, bool> canDoResults;
  final String? nextGoal;

  Json toJson() => {
        'completed_at': dateTimeToJson(completedAt),
        'recitation_rating': recitationRating,
        'roleplay_ratings': roleplayRatings,
        'can_do_results': {for (final e in canDoResults.entries) '${e.key}': e.value},
        'next_goal': nextGoal,
      };
}
