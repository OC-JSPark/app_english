import 'enums.dart';
import 'home.dart';
import 'json.dart';

/// 스텝 저장 결과 (`PUT /workout/days/{code}/steps/{step}`). 완료 판정은 서버가 한다.
class StepSaveResult {
  const StepSaveResult({
    required this.step,
    required this.completed,
    this.completedAt,
    this.state = const {},
    this.activeSec = 0,
    this.unmet = const [],
  });

  factory StepSaveResult.fromJson(Json json) => StepSaveResult(
        step: StepKey.fromWire(json['step']) ?? StepKey.wordSound,
        completed: boolOr(json['completed']),
        completedAt: dateTimeOrNull(json['completed_at']),
        state: jsonMap(json['state']),
        activeSec: intOr(json['active_sec']),
        unmet: stringList(json['unmet']),
      );

  final StepKey step;
  final bool completed;
  final DateTime? completedAt;

  /// 서버가 저장한 state
  final Map<String, dynamic> state;

  /// 누적 체류 시간(초)
  final int activeSec;

  /// 아직 못 채운 완료 조건 (안내·디버그용. 예: `card:<lexeme_id>`, `recording`)
  final List<String> unmet;

  Json toJson() => {
        'step': step.wire,
        'completed': completed,
        'completed_at': dateTimeToJson(completedAt),
        'state': state,
        'active_sec': activeSec,
        'unmet': unmet,
      };
}

/// 녹음 메타데이터 (`POST /workout/days/{code}/speaking-logs`). [id]는 기기 녹음 id(멱등 키).
///
/// 오디오 파일은 서버로 보내지 않는다. 같은 id를 다시 보내면 self_rating/self_scores/text_en/meta만 갱신된다.
/// 주간 점검 Day(W01D6) 녹음은 [step]을 null로 둔다(태그 규칙: `docs/workout-api.md` 4절).
class SpeakingLog {
  const SpeakingLog({
    required this.id,
    this.step,
    this.refType,
    this.refId,
    this.meta,
    required this.durationMs,
    this.selfRating,
    this.selfScores,
    this.textEn,
    this.recordedAt,
  });

  factory SpeakingLog.fromJson(Json json) => SpeakingLog(
        id: stringOr(json['id']),
        step: StepKey.fromWire(json['step']),
        refType: SpeakingRefType.fromWire(json['ref_type']),
        refId: stringOrNull(json['ref_id']),
        meta: jsonMapOrNull(json['meta']),
        durationMs: intOr(json['duration_ms']),
        selfRating: stringOrNull(json['self_rating']),
        selfScores: switch (jsonMapOrNull(json['self_scores'])) {
          final Json m => {for (final e in m.entries) e.key: intOr(e.value)},
          null => null,
        },
        textEn: stringOrNull(json['text_en']),
        recordedAt: dateTimeOrNull(json['recorded_at']),
      );

  /// uuid. 기기 `recordings.id`와 같은 값
  final String id;
  final StepKey? step;
  final SpeakingRefType? refType;

  /// 대상 id (lexeme/pattern/segment/dialogue/question). dialogue_role이면 대화문 id
  final String? refId;

  /// 예: `{"role":"A","text_mode":"off","attempt":2}`
  final Map<String, dynamic>? meta;
  final int durationMs;

  /// `smooth|some_stops|many_stops` 또는 `success|partial|fail`
  final String? selfRating;

  /// 예: `{"intonation":2,"speed":3,"pronunciation":2}`
  final Map<String, int>? selfScores;

  /// 말한 문장(선택, 최대 2000자)
  final String? textEn;
  final DateTime? recordedAt;

  /// 요청 본문 (서버 `SpeakingLogIn`)
  Json toJson() => {
        'id': id,
        'step': step?.wire,
        'ref_type': refType?.wire,
        'ref_id': refId,
        'meta': meta,
        'duration_ms': durationMs,
        'self_rating': selfRating,
        'self_scores': selfScores,
        'text_en': textEn,
        'recorded_at': dateTimeToJson(recordedAt),
      };

  /// `GET /days/{code}`의 `speaking_logs` 항목 모양 (서버 `SpeakingLogOut`)
  Json toOutJson() => {
        'id': id,
        'step': step?.wire,
        'ref_type': refType?.wire,
        'ref_id': refId,
        'meta': meta,
        'duration_ms': durationMs,
        'self_rating': selfRating,
        'recorded_at': dateTimeToJson(recordedAt),
      };

  SpeakingLog copyWith({String? selfRating, Map<String, int>? selfScores, String? textEn}) =>
      SpeakingLog(
        id: id,
        step: step,
        refType: refType,
        refId: refId,
        meta: meta,
        durationMs: durationMs,
        selfRating: selfRating ?? this.selfRating,
        selfScores: selfScores ?? this.selfScores,
        textEn: textEn ?? this.textEn,
        recordedAt: recordedAt,
      );
}

/// 회상 판정 한 개 (`PUT /workout/days/{code}/recall`의 items)
class RecallItem {
  const RecallItem({
    required this.step,
    required this.refId,
    this.setNo = 1,
    required this.result,
  });

  factory RecallItem.fromJson(Json json) => RecallItem(
        step: StepKey.fromWire(json['step']) ?? StepKey.exampleSpeak,
        refId: stringOr(json['ref_id']),
        setNo: intOr(json['set_no'], 1),
        result: RecallResult.fromWire(json['result']),
      );

  final StepKey step;
  final String refId;

  /// 서버가 받는 step: example_speak / dialogue_mimmem / word_sets / ted_recall
  /// (ref_id: 단어 id / 오늘 대화문 줄 id / 단어 id / segment id)
  ///
  /// S11은 1–3, 나머지는 1
  final int setNo;
  final RecallResult result;

  Json toJson() => {
        'step': step.wire,
        'ref_id': refId,
        'set_no': setNo,
        'result': result.wire,
      };
}

/// 학습일지 입력 (`PUT /workout/days/{code}/journal`)
class JournalInput {
  const JournalInput({required this.bodyEn, this.unknownNotes, this.tedNotes});

  factory JournalInput.fromJson(Json json) => JournalInput(
        bodyEn: stringOr(json['body_en']),
        unknownNotes: stringOrNull(json['unknown_notes']),
        tedNotes: stringOrNull(json['ted_notes']),
      );

  final String bodyEn;

  /// 모르는 단어·표현 메모
  final String? unknownNotes;
  final String? tedNotes;

  Json toJson() => {
        'body_en': bodyEn,
        'unknown_notes': unknownNotes,
        'ted_notes': tedNotes,
      };
}

/// 학습일지 저장 결과
class JournalSaveResult {
  const JournalSaveResult({required this.sentenceCount, required this.usedLexemeIds});

  factory JournalSaveResult.fromJson(Json json) => JournalSaveResult(
        sentenceCount: intOr(json['sentence_count']),
        usedLexemeIds: stringList(json['used_lexeme_ids']),
      );

  final int sentenceCount;

  /// 글에 쓴 오늘의 단어 id
  final List<String> usedLexemeIds;

  Json toJson() => {'sentence_count': sentenceCount, 'used_lexeme_ids': usedLexemeIds};
}

/// 저장된 학습일지 (`GET /days/{code}`의 `journal`)
class Journal {
  const Journal({
    required this.bodyEn,
    this.unknownNotes,
    this.tedNotes,
    required this.sentenceCount,
    required this.usedLexemeIds,
    this.updatedAt,
  });

  factory Journal.fromJson(Json json) => Journal(
        bodyEn: stringOr(json['body_en']),
        unknownNotes: stringOrNull(json['unknown_notes']),
        tedNotes: stringOrNull(json['ted_notes']),
        sentenceCount: intOr(json['sentence_count']),
        usedLexemeIds: stringList(json['used_lexeme_ids']),
        updatedAt: dateTimeOrNull(json['updated_at']),
      );

  final String bodyEn;
  final String? unknownNotes;
  final String? tedNotes;
  final int sentenceCount;
  final List<String> usedLexemeIds;
  final DateTime? updatedAt;

  Json toJson() => {
        'body_en': bodyEn,
        'unknown_notes': unknownNotes,
        'ted_notes': tedNotes,
        'sentence_count': sentenceCount,
        'used_lexeme_ids': usedLexemeIds,
        'updated_at': dateTimeToJson(updatedAt),
      };
}

/// Day 시작 결과 (`POST /days/{code}/start`, 멱등)
class DayStartResult {
  const DayStartResult({required this.dayCode, this.startedAt, this.completedAt});

  factory DayStartResult.fromJson(Json json) => DayStartResult(
        dayCode: stringOr(json['day_code']),
        startedAt: dateTimeOrNull(json['started_at']),
        completedAt: dateTimeOrNull(json['completed_at']),
      );

  final String dayCode;
  final DateTime? startedAt;
  final DateTime? completedAt;

  Json toJson() => {
        'day_code': dayCode,
        'started_at': dateTimeToJson(startedAt),
        'completed_at': dateTimeToJson(completedAt),
      };
}

/// Day 완료 결과 (`POST /days/{code}/complete` = 서버 `CompleteOut`)
class DayCompleteResult {
  const DayCompleteResult({
    required this.dayCode,
    this.completedAt,
    this.completedLocalDate,
    this.newlyCompleted = true,
    this.nextDayCode,
    this.streak = const Streak(current: 0, longest: 0),
  });

  factory DayCompleteResult.fromJson(Json json) => DayCompleteResult(
        dayCode: stringOr(json['day_code']),
        completedAt: dateTimeOrNull(json['completed_at']),
        completedLocalDate: stringOrNull(json['completed_local_date']),
        newlyCompleted: boolOr(json['newly_completed'], true),
        nextDayCode: stringOrNull(json['next_day_code']),
        streak: Streak.fromJson(jsonMap(json['streak'])),
      );

  final String dayCode;
  final DateTime? completedAt;

  /// 스트릭에 체크된 날 `YYYY-MM-DD`
  final String? completedLocalDate;

  /// false면 이미 완료했던 Day (진도·스트릭 변화 없음)
  final bool newlyCompleted;

  /// 다음 Day 코드 (모두 끝났으면 null)
  final String? nextDayCode;
  final Streak streak;

  Json toJson() => {
        'day_code': dayCode,
        'completed_at': dateTimeToJson(completedAt),
        'completed_local_date': completedLocalDate,
        'newly_completed': newlyCompleted,
        'next_day_code': nextDayCode,
        'streak': streak.toJson(),
      };
}
