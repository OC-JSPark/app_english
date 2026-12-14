import 'json.dart';

/// 하루 세션의 14스텝 (PRD 2.5). [wire]가 서버 값.
enum StepKey {
  wordSound('word_sound', 1, 1),
  exampleSpeak('example_speak', 2, 1),
  dialogueMimmem('dialogue_mimmem', 3, 1),
  patternDrill('pattern_drill', 4, 1),
  tedShadow('ted_shadow', 5, 1),
  dialogueRoleplay('dialogue_roleplay', 6, 2),
  retell('retell', 7, 2),
  fiveSentences('five_sentences', 8, 2),
  impromptu('impromptu', 9, 2),
  writing('writing', 10, 2),
  wordSets('word_sets', 11, 3),
  patternOverlearn('pattern_overlearn', 12, 3),
  tedRecall('ted_recall', 13, 3),
  finalTest('final_test', 14, 3);

  const StepKey(this.wire, this.number, this.stage);

  /// 서버 값 (예: `word_sound`)
  final String wire;

  /// S1–S14의 숫자
  final int number;

  /// 단계 1–3
  final int stage;

  static StepKey? fromWire(Object? wire) {
    for (final s in values) {
      if (s.wire == wire) return s;
    }
    return null;
  }

  /// 다음 스텝 (마지막이면 null)
  StepKey? get next => number < values.length ? values[number] : null;
}

/// Day 종류
enum DayType {
  study('study'),
  weeklyCheck('weekly_check'),
  monthlyAssessment('monthly_assessment'),
  finalAssessment('final_assessment'),
  rest('rest'),
  unknown('unknown');

  const DayType(this.wire);
  final String wire;

  static DayType fromWire(Object? v) => enumByWire(values, v, (e) => e.wire, unknown);
}

/// 주차·Day 진행 상태. 서버가 다른 값을 주면 [unknown].
/// - 주차(`WeekStatus`): locked / in_progress / done
/// - Day(`DayStatus`): done / current / locked / rest
enum ProgressStatus {
  locked('locked'),
  inProgress('in_progress'),
  current('current'),
  done('done'),
  rest('rest'),
  unknown('unknown');

  const ProgressStatus(this.wire);
  final String wire;

  static ProgressStatus fromWire(Object? v) => enumByWire(values, v, (e) => e.wire, unknown);
}

/// 주차 평가 종류
enum AssessmentKind {
  none('none'),
  monthly('monthly'),
  finalExam('final');

  const AssessmentKind(this.wire);
  final String wire;

  static AssessmentKind fromWire(Object? v) => enumByWire(values, v, (e) => e.wire, none);
}

/// 자막 설정
enum SubtitlePref {
  auto('auto'),
  ko('ko'),
  en('en'),
  off('off');

  const SubtitlePref(this.wire);
  final String wire;

  static SubtitlePref fromWire(Object? v) => enumByWire(values, v, (e) => e.wire, auto);
}

/// 회상 자기 판정 (S2/S3/S11/S13)
enum RecallResult {
  correct('correct'),
  close('close'),
  wrong('wrong');

  const RecallResult(this.wire);
  final String wire;

  static RecallResult fromWire(Object? v) => enumByWire(values, v, (e) => e.wire, wrong);
}

/// 단어 종류
enum LexemeKind {
  word('word'),
  expression('expression');

  const LexemeKind(this.wire);
  final String wire;

  static LexemeKind fromWire(Object? v) => enumByWire(values, v, (e) => e.wire, word);
}

/// 단어장 목록 필터 (`?status=`)
enum LexemeStatus {
  /// 아직 안 배움
  newWord('new'),

  /// box가 정해진 단어
  learned('learned'),

  /// 모름 표시
  unknown('unknown'),

  /// box ≥ 3 (익힘)
  mastered('mastered'),

  /// 오늘 복습
  due('due');

  const LexemeStatus(this.wire);
  final String wire;

  static LexemeStatus? fromWire(Object? v) {
    for (final s in values) {
      if (s.wire == v) return s;
    }
    return null;
  }
}

/// 단어 한 개의 학습 단계 (목록 항목의 `status`)
enum LexemeProgress {
  /// 아직 안 배움
  newWord('new'),

  /// box 0–2
  learning('learning'),

  /// box ≥ 3
  mastered('mastered');

  const LexemeProgress(this.wire);
  final String wire;

  static LexemeProgress fromWire(Object? v) => enumByWire(values, v, (e) => e.wire, newWord);
}

/// 단어 자기 표시 (앎/모름)
enum SelfMark {
  known('known'),
  unknown('unknown');

  const SelfMark(this.wire);
  final String wire;

  static SelfMark? fromWire(Object? v) {
    for (final s in values) {
      if (s.wire == v) return s;
    }
    return null;
  }
}

/// 퀴즈 종류. `POST /quizzes`로는 srs/weekly만 만든다(S14 daily_final은 `POST /days/{code}/final-test`).
enum QuizKind {
  dailyFinal('daily_final'),
  srs('srs'),
  weekly('weekly'),

  /// 월간·최종 평가의 누적 단어 퀴즈 (평가 시작 때 서버가 만든다)
  monthly('monthly');

  const QuizKind(this.wire);
  final String wire;

  static QuizKind fromWire(Object? v) => enumByWire(values, v, (e) => e.wire, dailyFinal);
}

/// 녹음 맥락
enum RecordingContext {
  step('step'),
  weeklyCheck('weekly_check'),
  assessment('assessment');

  const RecordingContext(this.wire);
  final String wire;

  static RecordingContext fromWire(Object? v) => enumByWire(values, v, (e) => e.wire, step);
}

/// 녹음이 가리키는 대상 종류
enum SpeakingRefType {
  lexeme('lexeme'),
  pattern('pattern'),
  segment('segment'),
  dialogue('dialogue'),
  dialogueRole('dialogue_role'),
  question('question'),
  none('none');

  const SpeakingRefType(this.wire);
  final String wire;

  static SpeakingRefType? fromWire(Object? v) {
    for (final s in values) {
      if (s.wire == v) return s;
    }
    return null;
  }
}
