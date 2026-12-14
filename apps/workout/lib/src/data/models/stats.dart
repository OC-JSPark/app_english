import 'json.dart';

/// 기록 탭 통계 (`GET /workout/stats`)
class WorkoutStats {
  const WorkoutStats({
    required this.streakCurrent,
    required this.streakLongest,
    required this.totalActiveSec,
    required this.totalSpeakingSec,
    required this.masteredWords,
    required this.learnedWords,
    this.masteredExpressions = 0,
    this.learnedExpressions = 0,
    this.totalWords = 800,
    this.totalExpressions = 0,
    required this.overlearnTotal,
    this.dialoguesMemorized = 0,
    this.completedDays = 0,
    this.testAvg,
    this.testPassRate,
    required this.completedDates,
    required this.recentTests,
  });

  factory WorkoutStats.fromJson(Json json) => WorkoutStats(
        streakCurrent: intOr(json['streak_current']),
        streakLongest: intOr(json['streak_longest']),
        totalActiveSec: intOr(json['total_active_sec']),
        totalSpeakingSec: intOr(json['total_speaking_sec']),
        masteredWords: intOr(json['mastered_words']),
        learnedWords: intOr(json['learned_words']),
        masteredExpressions: intOr(json['mastered_expressions']),
        learnedExpressions: intOr(json['learned_expressions']),
        totalWords: intOr(json['total_words'], 800),
        totalExpressions: intOr(json['total_expressions']),
        overlearnTotal: intOr(json['overlearn_total']),
        dialoguesMemorized: intOr(json['dialogues_memorized']),
        completedDays: intOr(json['completed_days']),
        testAvg: doubleOrNull(json['test_avg']),
        testPassRate: doubleOrNull(json['test_pass_rate']),
        completedDates: stringList(json['completed_dates']),
        recentTests: jsonList(json['recent_tests'], RecentTest.fromJson),
      );

  final int streakCurrent;
  final int streakLongest;

  /// 총 학습 시간(초)
  final int totalActiveSec;

  /// 총 말하기(녹음) 시간(초)
  final int totalSpeakingSec;

  /// box ≥ 3 단어 수 ('익힘')
  final int masteredWords;

  /// 배운 단어 수
  final int learnedWords;

  /// box ≥ 3 표현 수 / 배운 표현 수 (표현은 13주차부터)
  final int masteredExpressions;
  final int learnedExpressions;

  /// 콘텐츠 전체 단어·표현 수(분모). 단어는 공식 800개
  final int totalWords;
  final int totalExpressions;

  /// 패턴 과잉훈련 누적 횟수
  final int overlearnTotal;

  /// Day 5(완성 모드)를 끝낸 주 수 = 외운 대화문 수
  final int dialoguesMemorized;

  /// 완료한 Day 수
  final int completedDays;

  /// 종합 테스트 평균 점수 (없으면 null)
  final double? testAvg;

  /// 통과율 0–1 (없으면 null)
  final double? testPassRate;

  /// 학습 완료 날짜 `YYYY-MM-DD` 목록 (달력 표시)
  final List<String> completedDates;

  /// 최근 10개 Day의 최고 점수 (오래된 것부터)
  final List<RecentTest> recentTests;

  Duration get totalActive => Duration(seconds: totalActiveSec);
  Duration get totalSpeaking => Duration(seconds: totalSpeakingSec);

  Json toJson() => {
        'streak_current': streakCurrent,
        'streak_longest': streakLongest,
        'total_active_sec': totalActiveSec,
        'total_speaking_sec': totalSpeakingSec,
        'mastered_words': masteredWords,
        'learned_words': learnedWords,
        'mastered_expressions': masteredExpressions,
        'learned_expressions': learnedExpressions,
        'total_words': totalWords,
        'total_expressions': totalExpressions,
        'overlearn_total': overlearnTotal,
        'dialogues_memorized': dialoguesMemorized,
        'completed_days': completedDays,
        'test_avg': testAvg,
        'test_pass_rate': testPassRate,
        'completed_dates': completedDates,
        'recent_tests': [for (final e in recentTests) e.toJson()],
      };
}

class RecentTest {
  const RecentTest({required this.dayCode, required this.score});

  factory RecentTest.fromJson(Json json) =>
      RecentTest(dayCode: stringOr(json['day_code']), score: intOr(json['score']));

  final String dayCode;
  final int score;

  Json toJson() => {'day_code': dayCode, 'score': score};
}
