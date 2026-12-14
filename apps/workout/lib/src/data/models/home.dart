import 'enums.dart';
import 'json.dart';

/// 홈 화면 요약 (`GET /workout/home` = 서버 `HomeOut`)
class HomeSummary {
  const HomeSummary({
    this.nickname,
    this.onboarded = false,
    this.currentDay,
    required this.weekChecks,
    required this.streak,
    required this.today,
    required this.reviewDueCount,
    this.ted,
    required this.todayWords,
    this.lastTest,
    this.dialogue,
    this.reviewRecommendWeekNo,
  });

  factory HomeSummary.fromJson(Json json) => HomeSummary(
        nickname: stringOrNull(json['nickname']),
        onboarded: boolOr(json['onboarded']),
        currentDay: switch (jsonMapOrNull(json['current_day'])) {
          final Json d => CurrentDay.fromJson(d),
          null => null,
        },
        weekChecks: jsonList(json['week_checks'], WeekCheck.fromJson),
        streak: Streak.fromJson(jsonMap(json['streak'])),
        today: switch (jsonMapOrNull(json['today'])) {
          final Json t => TodayProgress.fromJson(t),
          null => null,
        },
        reviewDueCount: intOr(json['review_due_count']),
        ted: switch (jsonMapOrNull(json['ted'])) {
          final Json t => TedBrief.fromJson(t),
          null => null,
        },
        todayWords: jsonList(json['today_words'], TodayWord.fromJson),
        lastTest: switch (jsonMapOrNull(json['last_test'])) {
          final Json t => LastTest.fromJson(t),
          null => null,
        },
        dialogue: switch (jsonMapOrNull(json['dialogue'])) {
          final Json d => DialogueProgress.fromJson(d),
          null => null,
        },
        reviewRecommendWeekNo: intOrNull(jsonMapOrNull(json['review_recommendation'])?['week_no']),
      );

  final String? nickname;
  final bool onboarded;

  /// 아직 끝내지 않은 첫 Day(휴식일 제외). null이면 모든 Day를 끝냄.
  /// `isReady == false`면 "준비 중"으로 막힌 상태.
  final CurrentDay? currentDay;

  /// 이번 주 7일 체크 (월–일)
  final List<WeekCheck> weekChecks;
  final Streak streak;

  /// 현재 Day가 학습일일 때만 값이 있다(주간 점검 Day면 null → `currentDay.type`으로 버튼 결정)
  final TodayProgress? today;

  /// 오늘 복습할 단어 수
  final int reviewDueCount;
  final TedBrief? ted;
  final List<TodayWord> todayWords;
  final LastTest? lastTest;

  /// 이번 주 대화문 진행 (배운 줄 / 전체 줄)
  final DialogueProgress? dialogue;

  /// 최근 7일 안에 끝낸 월간 평가가 페이즈 기준 미달이면 그 주차(복습 추천 카드). 아니면 null
  final int? reviewRecommendWeekNo;

  Json toJson() => {
        'nickname': nickname,
        'onboarded': onboarded,
        'current_day': currentDay?.toJson(),
        'week_checks': [for (final e in weekChecks) e.toJson()],
        'streak': streak.toJson(),
        'today': today?.toJson(),
        'review_due_count': reviewDueCount,
        'ted': ted?.toJson(),
        'today_words': [for (final e in todayWords) e.toJson()],
        'last_test': lastTest?.toJson(),
        'dialogue': dialogue?.toJson(),
        if (reviewRecommendWeekNo != null) 'review_recommendation': {'week_no': reviewRecommendWeekNo},
      };
}

/// 지금 할 Day
class CurrentDay {
  const CurrentDay({
    required this.code,
    required this.weekNo,
    required this.dayNo,
    required this.type,
    this.isReady = true,
    required this.unitTitle,
    required this.phaseCode,
  });

  factory CurrentDay.fromJson(Json json) => CurrentDay(
        code: stringOr(json['code']),
        weekNo: intOr(json['week_no']),
        dayNo: intOr(json['day_no']),
        type: DayType.fromWire(json['type']),
        isReady: boolOr(json['is_ready'], true),
        unitTitle: stringOr(json['unit_title']),
        phaseCode: stringOr(json['phase_code']),
      );

  /// 예: `W01D1`
  final String code;
  final int weekNo;
  final int dayNo;
  final DayType type;
  final bool isReady;
  final String unitTitle;
  final String phaseCode;

  Json toJson() => {
        'code': code,
        'week_no': weekNo,
        'day_no': dayNo,
        'type': type.wire,
        'is_ready': isReady,
        'unit_title': unitTitle,
        'phase_code': phaseCode,
      };
}

/// 날짜 하나의 학습 여부. [date]는 `YYYY-MM-DD`(사용자 로컬 날짜).
class WeekCheck {
  const WeekCheck({required this.date, required this.done});

  factory WeekCheck.fromJson(Json json) =>
      WeekCheck(date: stringOr(json['date']), done: boolOr(json['done']));

  final String date;
  final bool done;

  Json toJson() => {'date': date, 'done': done};
}

/// 연속 학습일
class Streak {
  const Streak({required this.current, required this.longest});

  factory Streak.fromJson(Json json) =>
      Streak(current: intOr(json['current']), longest: intOr(json['longest']));

  final int current;
  final int longest;

  Json toJson() => {'current': current, 'longest': longest};
}

/// 오늘 세션 진행
class TodayProgress {
  const TodayProgress({
    this.dayCode = '',
    required this.stepsDone,
    this.stepsTotal = 14,
    this.nextStep,
    this.stages = const [],
  });

  factory TodayProgress.fromJson(Json json) => TodayProgress(
        dayCode: stringOr(json['day_code']),
        stepsDone: intOr(json['steps_done']),
        stepsTotal: intOr(json['steps_total'], 14),
        nextStep: StepKey.fromWire(json['next_step']),
        stages: jsonList(json['stages'], StageProgress.fromJson),
      );

  final String dayCode;
  final int stepsDone;
  final int stepsTotal;

  /// 다음에 할 스텝. 다 끝났으면 null.
  final StepKey? nextStep;

  /// 단계(1–3)별 완료 수
  final List<StageProgress> stages;

  Json toJson() => {
        'day_code': dayCode,
        'steps_done': stepsDone,
        'steps_total': stepsTotal,
        'next_step': nextStep?.wire,
        'stages': [for (final s in stages) s.toJson()],
      };
}

/// 단계 하나의 진행 (예: 1단계 5개 중 5개)
class StageProgress {
  const StageProgress({required this.stage, required this.done, required this.total});

  factory StageProgress.fromJson(Json json) => StageProgress(
        stage: intOr(json['stage']),
        done: intOr(json['done']),
        total: intOr(json['total']),
      );

  final int stage;
  final int done;
  final int total;

  Json toJson() => {'stage': stage, 'done': done, 'total': total};
}

/// 이번 주 대화문 진행
class DialogueProgress {
  const DialogueProgress({required this.weekNo, required this.learnedLines, required this.totalLines});

  factory DialogueProgress.fromJson(Json json) => DialogueProgress(
        weekNo: intOr(json['week_no']),
        learnedLines: intOr(json['learned_lines']),
        totalLines: intOr(json['total_lines']),
      );

  final int weekNo;

  /// 이번 주 완료한 Day까지 배운 줄 수
  final int learnedLines;
  final int totalLines;

  Json toJson() => {'week_no': weekNo, 'learned_lines': learnedLines, 'total_lines': totalLines};
}

/// 이번 주 TED 강연 요약
class TedBrief {
  const TedBrief({required this.title, required this.speaker, this.youtubeId});

  factory TedBrief.fromJson(Json json) => TedBrief(
        title: stringOr(json['title']),
        speaker: stringOr(json['speaker']),
        youtubeId: stringOrNull(json['youtube_id']),
      );

  final String title;
  final String speaker;

  /// 확인 못 한 영상이면 null
  final String? youtubeId;

  Json toJson() => {'title': title, 'speaker': speaker, 'youtube_id': youtubeId};
}

/// 오늘의 단어 미리보기
class TodayWord {
  const TodayWord({required this.id, required this.text, required this.meaningKo});

  factory TodayWord.fromJson(Json json) => TodayWord(
        id: stringOr(json['id']),
        text: stringOr(json['text']),
        meaningKo: stringOr(json['meaning_ko']),
      );

  final String id;
  final String text;
  final String meaningKo;

  Json toJson() => {'id': id, 'text': text, 'meaning_ko': meaningKo};
}

/// 최근 종합 테스트
class LastTest {
  const LastTest({required this.dayCode, required this.score, required this.passed});

  factory LastTest.fromJson(Json json) => LastTest(
        dayCode: stringOr(json['day_code']),
        score: intOr(json['score']),
        passed: boolOr(json['passed']),
      );

  final String dayCode;

  /// 0–100
  final int score;
  final bool passed;

  Json toJson() => {'day_code': dayCode, 'score': score, 'passed': passed};
}
