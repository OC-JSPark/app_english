import 'home.dart';
import 'json.dart';

/// 주간 말하기 점검 제출 (`PUT /workout/weeks/{week_no}/weekly-check` = 서버 `WeeklyCheckIn`).
/// `client_local_date`는 Repository가 붙인다.
///
/// 조건(못 채우면 409 `CHECK_INCOMPLETE`): 암송 녹음(ref_type `dialogue`) 1개 이상,
/// 롤플레이 녹음 A·B 각각, [quizId]는 이 주 weekly 퀴즈를 finish 한 것, [canDoResults]에 Can-do 인덱스 전부.
class WeeklyCheckInput {
  const WeeklyCheckInput({
    required this.recitationRating,
    required this.roleplayRatings,
    required this.quizId,
    required this.canDoResults,
    this.nextGoal,
  });

  factory WeeklyCheckInput.fromJson(Json json) => WeeklyCheckInput(
        recitationRating: stringOr(json['recitation_rating']),
        roleplayRatings: {
          for (final e in jsonMap(json['roleplay_ratings']).entries) e.key: stringOr(e.value),
        },
        quizId: stringOr(json['quiz_id']),
        canDoResults: {
          for (final e in jsonMap(json['can_do_results']).entries)
            if (int.tryParse(e.key) case final int i) i: boolOr(e.value),
        },
        nextGoal: stringOrNull(json['next_goal']),
      );

  /// 대화문 암송 자기 판정: `smooth|some_stops|many_stops`
  final String recitationRating;

  /// 역할별 롤플레이 판정 `success|partial|fail`. **A와 B 둘 다 필수**: `{"A":"success","B":"partial"}`
  final Map<String, String> roleplayRatings;

  /// 이번 주 단어 퀴즈 id (`QuizKind.weekly`로 만들고 finish 한 것)
  final String quizId;

  /// Can-do 인덱스 → 예/아직
  final Map<int, bool> canDoResults;

  /// 다음 주 목표 한 줄
  final String? nextGoal;

  Json toJson() => {
        'recitation_rating': recitationRating,
        'roleplay_ratings': roleplayRatings,
        'quiz_id': quizId,
        'can_do_results': {for (final e in canDoResults.entries) '${e.key}': e.value},
        'next_goal': nextGoal,
      };
}

/// 주간 점검 저장 결과 (서버 `WeeklyCheckResult`). 저장하면 Day 6이 완료되고 스트릭에 체크된다.
class WeeklyCheckResult {
  const WeeklyCheckResult({
    required this.weekNo,
    required this.dayCode,
    this.completedAt,
    this.newlyCompleted = true,
    this.streak = const Streak(current: 0, longest: 0),
  });

  factory WeeklyCheckResult.fromJson(Json json) => WeeklyCheckResult(
        weekNo: intOr(json['week_no']),
        dayCode: stringOr(json['day_code']),
        completedAt: dateTimeOrNull(json['completed_at']),
        newlyCompleted: boolOr(json['newly_completed'], true),
        streak: Streak.fromJson(jsonMap(json['streak'])),
      );

  final int weekNo;
  final String dayCode;
  final DateTime? completedAt;

  /// false면 다시 보낸 것 (내용만 갱신, 완료 날짜 그대로)
  final bool newlyCompleted;
  final Streak streak;

  Json toJson() => {
        'week_no': weekNo,
        'day_code': dayCode,
        'completed_at': dateTimeToJson(completedAt),
        'newly_completed': newlyCompleted,
        'streak': streak.toJson(),
      };
}
