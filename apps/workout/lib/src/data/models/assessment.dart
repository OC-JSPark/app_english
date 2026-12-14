import 'enums.dart';
import 'home.dart';
import 'json.dart';
import 'quiz.dart';

/// 월간·최종 말하기 평가 (F22, PRD 2.10). 서버 `AssessmentOut` = `GET/POST /workout/weeks/{n}/assessment`.
///
/// 흐름: [status] `not_started` → `POST`(시작: 인터뷰 질문 + 누적 단어 퀴즈 생성, 멱등) → `in_progress`
/// → 녹음(speaking-logs)·퀴즈·루브릭 → `PUT`(저장) → `done`.
class AssessmentDetail {
  const AssessmentDetail({
    required this.weekNo,
    required this.dayCode,
    this.unitTitle = '',
    this.kind = 'monthly',
    this.phaseCode = '',
    this.threshold,
    this.status = 'not_started',
    this.dayCompleted = false,
    this.startedAt,
    this.completedAt,
    this.questions = const [],
    this.quiz,
    this.quizItems = const [],
    this.answeredItemIds = const [],
    this.benchmark,
    this.recorded = const AssessmentRecorded(),
    this.result,
    this.previous,
  });

  factory AssessmentDetail.fromJson(Json json) => AssessmentDetail(
        weekNo: intOr(json['week_no']),
        dayCode: stringOr(json['day_code']),
        unitTitle: stringOr(json['unit_title']),
        kind: stringOr(json['kind'], 'monthly'),
        phaseCode: stringOr(json['phase_code']),
        threshold: doubleOrNull(json['threshold']),
        status: stringOr(json['status'], 'not_started'),
        dayCompleted: boolOr(json['day_completed']),
        startedAt: dateTimeOrNull(json['started_at']),
        completedAt: dateTimeOrNull(json['completed_at']),
        questions: jsonList(json['questions'], InterviewQuestion.fromJson),
        quiz: switch (jsonMapOrNull(json['quiz'])) {
          final Json m => AssessmentQuiz.fromJson(m),
          null => null,
        },
        quizItems: jsonList(json['quiz_items'], QuizItem.fromJson),
        answeredItemIds: stringList(json['answered_item_ids']),
        benchmark: switch (jsonMapOrNull(json['benchmark'])) {
          final Json m => BenchmarkSegment.fromJson(m),
          null => null,
        },
        recorded: AssessmentRecorded.fromJson(jsonMap(json['recorded'])),
        result: switch (jsonMapOrNull(json['result'])) {
          final Json m => AssessmentResult.fromJson(m),
          null => null,
        },
        previous: switch (jsonMapOrNull(json['previous'])) {
          final Json m => PreviousAssessment.fromJson(m),
          null => null,
        },
      );

  final int weekNo;
  final String dayCode;
  final String unitTitle;

  /// `monthly` | `final`
  final String kind;
  final String phaseCode;

  /// 페이즈 루브릭 기준 (P1 2.0 / P2 2.5 / P3 3.0)
  final double? threshold;

  /// `not_started` | `in_progress` | `done`
  final String status;
  final bool dayCompleted;
  final DateTime? startedAt;
  final DateTime? completedAt;

  /// 출제 순서대로 (anchor 3 + phase 2 [+ followup 3])
  final List<InterviewQuestion> questions;
  final AssessmentQuiz? quiz;

  /// 퀴즈를 아직 안 끝냈을 때만 채워진다 (정답 위치 없음)
  final List<QuizItem> quizItems;
  final List<String> answeredItemIds;
  final BenchmarkSegment? benchmark;
  final AssessmentRecorded recorded;
  final AssessmentResult? result;

  /// 이 주 이전의 마지막 완료 회차 (비교용)
  final PreviousAssessment? previous;

  bool get isFinal => kind == 'final';
  bool get isDone => status == 'done';
  bool get isStarted => status != 'not_started';

  /// 이어 풀 문항만 담은 퀴즈 (없으면 null)
  Quiz? get remainingQuiz {
    final q = quiz;
    if (q == null || q.finished) return null;
    final answered = answeredItemIds.toSet();
    return Quiz(
      quizId: q.quizId,
      kind: QuizKind.monthly,
      total: q.total,
      items: [for (final i in quizItems) if (!answered.contains(i.id)) i],
    );
  }
}

/// 인터뷰 질문 (서버 `InterviewQuestion`)
class InterviewQuestion {
  const InterviewQuestion({
    required this.id,
    this.seq = 0,
    this.code = '',
    this.kind = 'phase',
    required this.textEn,
    this.textKo = '',
    this.answerSec,
    this.previousDayCode,
  });

  factory InterviewQuestion.fromJson(Json json) => InterviewQuestion(
        id: stringOr(json['id']),
        seq: intOr(json['seq']),
        code: stringOr(json['code']),
        kind: stringOr(json['kind'], 'phase'),
        textEn: stringOr(json['text_en']),
        textKo: stringOr(json['text_ko']),
        answerSec: doubleOrNull(json['answer_sec']),
        previousDayCode: stringOrNull(json['previous_day_code']),
      );

  final String id;
  final int seq;
  final String code;

  /// `anchor`(모든 회차 고정) | `phase` | `followup`(최종 자유 대화)
  final String kind;

  /// TTS로 읽어 준다. 인터뷰 중 화면에는 보이지 않는다.
  final String textEn;
  final String textKo;

  /// 이 질문에 남긴 가장 긴 답변 녹음(초). 20초 이상이어야 인정된다.
  final double? answerSec;

  /// 같은 질문이 나온 지난 회차 Day (비교 재생용, 기기에 녹음이 있을 때)
  final String? previousDayCode;

  bool get answered => (answerSec ?? 0) >= 20;
}

class AssessmentQuiz {
  const AssessmentQuiz({
    required this.quizId,
    this.total = 0,
    this.answered = 0,
    this.finished = false,
    this.correct,
    this.score,
  });

  factory AssessmentQuiz.fromJson(Json json) => AssessmentQuiz(
        quizId: stringOr(json['quiz_id']),
        total: intOr(json['total']),
        answered: intOr(json['answered']),
        finished: boolOr(json['finished']),
        correct: intOrNull(json['correct']),
        score: intOrNull(json['score']),
      );

  final String quizId;
  final int total;
  final int answered;
  final bool finished;
  final int? correct;
  final int? score;
}

/// 기준 문장 (1주차 TED `is_benchmark` 구간)
class BenchmarkSegment {
  const BenchmarkSegment({
    required this.segmentId,
    this.seq = 0,
    this.startMs = 0,
    this.endMs = 0,
    this.hintKo = '',
    this.talkTitle = '',
    this.speaker = '',
    this.youtubeId,
  });

  factory BenchmarkSegment.fromJson(Json json) => BenchmarkSegment(
        segmentId: stringOr(json['segment_id']),
        seq: intOr(json['seq']),
        startMs: intOr(json['start_ms']),
        endMs: intOr(json['end_ms']),
        hintKo: stringOr(json['hint_ko']),
        talkTitle: stringOr(json['talk_title']),
        speaker: stringOr(json['speaker']),
        youtubeId: stringOrNull(json['youtube_id']),
      );

  final String segmentId;
  final int seq;
  final int startMs;
  final int endMs;
  final String hintKo;
  final String talkTitle;
  final String speaker;
  final String? youtubeId;
}

/// 서버에 기록된 녹음 여부
class AssessmentRecorded {
  const AssessmentRecorded({
    this.recitation = false,
    this.roleplayA = false,
    this.roleplayB = false,
    this.benchmark = false,
  });

  factory AssessmentRecorded.fromJson(Json json) => AssessmentRecorded(
        recitation: boolOr(json['recitation']),
        roleplayA: boolOr(json['roleplay_a']),
        roleplayB: boolOr(json['roleplay_b']),
        benchmark: boolOr(json['benchmark']),
      );

  final bool recitation;
  final bool roleplayA;
  final bool roleplayB;
  final bool benchmark;
}

/// 루브릭 4항목 (각 1–4점)
const rubricKeys = ['fluency', 'accuracy', 'pronunciation', 'interaction'];

Map<String, int> _rubric(Object? v) => {
      for (final e in jsonMap(v).entries)
        if (intOrNull(e.value) case final int n) e.key: n,
    };

class AssessmentResult {
  const AssessmentResult({
    this.recitationRating,
    this.roleplayRatings = const {},
    this.rubric = const {},
    this.rubricAvg,
    this.threshold,
    this.meetsThreshold,
    this.avgAnswerSec,
    this.benchmarkRecorded = false,
    this.wentWell,
    this.toChange,
    this.nextGoal,
  });

  factory AssessmentResult.fromJson(Json json) => AssessmentResult(
        recitationRating: stringOrNull(json['recitation_rating']),
        roleplayRatings: {
          for (final e in jsonMap(json['roleplay_ratings']).entries) e.key: stringOr(e.value),
        },
        rubric: _rubric(json['rubric']),
        rubricAvg: doubleOrNull(json['rubric_avg']),
        threshold: doubleOrNull(json['threshold']),
        meetsThreshold: json['meets_threshold'] is bool ? json['meets_threshold'] as bool : null,
        avgAnswerSec: doubleOrNull(json['avg_answer_sec']),
        benchmarkRecorded: boolOr(json['benchmark_recorded']),
        wentWell: stringOrNull(json['went_well']),
        toChange: stringOrNull(json['to_change']),
        nextGoal: stringOrNull(json['next_goal']),
      );

  final String? recitationRating;
  final Map<String, String> roleplayRatings;
  final Map<String, int> rubric;
  final double? rubricAvg;
  final double? threshold;
  final bool? meetsThreshold;
  final double? avgAnswerSec;
  final bool benchmarkRecorded;
  final String? wentWell;
  final String? toChange;
  final String? nextGoal;
}

class PreviousAssessment {
  const PreviousAssessment({
    required this.weekNo,
    required this.dayCode,
    this.kind = 'monthly',
    this.rubric = const {},
    this.rubricAvg,
    this.meetsThreshold,
    this.completedAt,
  });

  factory PreviousAssessment.fromJson(Json json) => PreviousAssessment(
        weekNo: intOr(json['week_no']),
        dayCode: stringOr(json['day_code']),
        kind: stringOr(json['kind'], 'monthly'),
        rubric: _rubric(json['rubric']),
        rubricAvg: doubleOrNull(json['rubric_avg']),
        meetsThreshold: json['meets_threshold'] is bool ? json['meets_threshold'] as bool : null,
        completedAt: dateTimeOrNull(json['completed_at']),
      );

  final int weekNo;
  final String dayCode;
  final String kind;
  final Map<String, int> rubric;
  final double? rubricAvg;
  final bool? meetsThreshold;
  final DateTime? completedAt;
}

/// 평가 저장 (`PUT /workout/weeks/{n}/assessment` = 서버 `AssessmentIn`). `client_local_date`는 Repository가 붙인다.
///
/// 조건(못 채우면 409 `CHECK_INCOMPLETE`, message에 빠진 항목): 암송 녹음(ref_type `dialogue`),
/// 롤플레이 A·B 녹음, 누적 퀴즈 finish, 질문마다 20초 이상 답변 녹음(ref_type `question`, ref_id = 질문 id),
/// 기준 문장 녹음(ref_type `segment`, ref_id = [BenchmarkSegment.segmentId]).
class AssessmentInput {
  const AssessmentInput({
    required this.recitationRating,
    required this.roleplayRatings,
    required this.rubric,
    this.wentWell,
    this.toChange,
    this.nextGoal,
  });

  final String recitationRating;
  final Map<String, String> roleplayRatings;

  /// [rubricKeys] 4개 모두 1–4
  final Map<String, int> rubric;
  final String? wentWell;
  final String? toChange;
  final String? nextGoal;

  Json toJson() => {
        'recitation_rating': recitationRating,
        'roleplay_ratings': roleplayRatings,
        'rubric': rubric,
        'went_well': wentWell,
        'to_change': toChange,
        'next_goal': nextGoal,
      };
}

/// 평가 저장 결과 (서버 `AssessmentSaveResult`)
class AssessmentSaveResult {
  const AssessmentSaveResult({
    required this.weekNo,
    required this.dayCode,
    this.kind = 'monthly',
    this.completedAt,
    this.newlyCompleted = true,
    required this.rubricAvg,
    this.threshold,
    required this.meetsThreshold,
    this.avgAnswerSec,
    this.graduated = false,
    this.streak = const Streak(current: 0, longest: 0),
  });

  factory AssessmentSaveResult.fromJson(Json json) => AssessmentSaveResult(
        weekNo: intOr(json['week_no']),
        dayCode: stringOr(json['day_code']),
        kind: stringOr(json['kind'], 'monthly'),
        completedAt: dateTimeOrNull(json['completed_at']),
        newlyCompleted: boolOr(json['newly_completed'], true),
        rubricAvg: doubleOr(json['rubric_avg']),
        threshold: doubleOrNull(json['threshold']),
        meetsThreshold: boolOr(json['meets_threshold'], true),
        avgAnswerSec: doubleOrNull(json['avg_answer_sec']),
        graduated: boolOr(json['graduated']),
        streak: Streak.fromJson(jsonMap(json['streak'])),
      );

  final int weekNo;
  final String dayCode;
  final String kind;
  final DateTime? completedAt;
  final bool newlyCompleted;
  final double rubricAvg;
  final double? threshold;
  final bool meetsThreshold;
  final double? avgAnswerSec;

  /// 최종 평가를 마쳤으면 true (수료)
  final bool graduated;
  final Streak streak;
}

/// 평가 회차 목록 (`GET /workout/assessments`)
class AssessmentList {
  const AssessmentList({this.items = const [], this.graduatedAt, this.reviewRecommended = false});

  factory AssessmentList.fromJson(Json json) => AssessmentList(
        items: jsonList(json['items'], AssessmentListItem.fromJson),
        graduatedAt: dateTimeOrNull(json['graduated_at']),
        reviewRecommended: boolOr(json['review_recommended']),
      );

  final List<AssessmentListItem> items;
  final DateTime? graduatedAt;

  /// 최근 7일 안에 끝낸 회차가 기준 미달이면 true
  final bool reviewRecommended;
}

class AssessmentListItem {
  const AssessmentListItem({
    required this.weekNo,
    required this.dayCode,
    this.kind = 'monthly',
    this.phaseCode = '',
    this.unitTitle = '',
    this.startedAt,
    this.completedAt,
    this.rubric = const {},
    this.rubricAvg,
    this.threshold,
    this.meetsThreshold,
    this.avgAnswerSec,
    this.quizScore,
  });

  factory AssessmentListItem.fromJson(Json json) => AssessmentListItem(
        weekNo: intOr(json['week_no']),
        dayCode: stringOr(json['day_code']),
        kind: stringOr(json['kind'], 'monthly'),
        phaseCode: stringOr(json['phase_code']),
        unitTitle: stringOr(json['unit_title']),
        startedAt: dateTimeOrNull(json['started_at']),
        completedAt: dateTimeOrNull(json['completed_at']),
        rubric: _rubric(json['rubric']),
        rubricAvg: doubleOrNull(json['rubric_avg']),
        threshold: doubleOrNull(json['threshold']),
        meetsThreshold: json['meets_threshold'] is bool ? json['meets_threshold'] as bool : null,
        avgAnswerSec: doubleOrNull(json['avg_answer_sec']),
        quizScore: intOrNull(json['quiz_score']),
      );

  final int weekNo;
  final String dayCode;
  final String kind;
  final String phaseCode;
  final String unitTitle;
  final DateTime? startedAt;
  final DateTime? completedAt;
  final Map<String, int> rubric;
  final double? rubricAvg;
  final double? threshold;
  final bool? meetsThreshold;
  final double? avgAnswerSec;
  final int? quizScore;
}
