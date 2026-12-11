import 'enums.dart';
import 'json.dart';
import 'session.dart';

/// 하루 콘텐츠 + 내 진행 (`GET /workout/days/{code}` = 서버 `DayOut`).
///
/// - 미래 Day는 403 `DAY_LOCKED`, 지금 차례인데 콘텐츠가 없으면 403 `NOT_READY`.
/// - 주간 점검 Day(W01D6)도 이 API로 연다: [steps]는 빈 목록, [dialogue]에 대화문 전체.
/// - `preview=true`면 잠긴 Day도 단어·패턴만 담아 온다([DayInfo.preview]).
/// - [journal]/[recall]/[speakingLogs]는 중간에 나갔다 들어왔을 때 이어서 하기 위한 값.
class DayContent {
  const DayContent({
    required this.day,
    required this.lexemes,
    required this.patterns,
    this.dialogue,
    this.ted,
    this.prompts,
    required this.steps,
    this.journal,
    this.recall = const [],
    this.speakingLogs = const [],
  });

  factory DayContent.fromJson(Json json) => DayContent(
        day: DayInfo.fromJson(jsonMap(json['day'])),
        lexemes: jsonList(json['lexemes'], DayLexeme.fromJson),
        patterns: jsonList(json['patterns'], DrillPattern.fromJson),
        dialogue: switch (jsonMapOrNull(json['dialogue'])) {
          final Json d => Dialogue.fromJson(d),
          null => null,
        },
        ted: switch (jsonMapOrNull(json['ted'])) {
          final Json t => DayTed.fromJson(t),
          null => null,
        },
        prompts: switch (jsonMapOrNull(json['prompts'])) {
          final Json p => DayPrompts.fromJson(p),
          null => null,
        },
        steps: jsonList(json['steps'], StepProgress.tryFromJson).nonNulls.toList(),
        journal: switch (jsonMapOrNull(json['journal'])) {
          final Json j => Journal.fromJson(j),
          null => null,
        },
        recall: jsonList(json['recall'], RecallItem.fromJson),
        speakingLogs: jsonList(json['speaking_logs'], SpeakingLog.fromJson),
      );

  final DayInfo day;
  final List<DayLexeme> lexemes;
  final List<DrillPattern> patterns;
  final Dialogue? dialogue;
  final DayTed? ted;
  final DayPrompts? prompts;

  /// 학습일이면 14개, 아니면 빈 목록
  final List<StepProgress> steps;

  /// 저장한 S10 글 (없으면 null)
  final Journal? journal;

  /// 저장한 회상 판정
  final List<RecallItem> recall;

  /// 서버에 등록된 녹음 메타데이터 (self_scores/text_en은 오지 않는다)
  final List<SpeakingLog> speakingLogs;

  /// 해당 스텝 진행 (없으면 null)
  StepProgress? step(StepKey key) {
    for (final s in steps) {
      if (s.step == key) return s;
    }
    return null;
  }

  /// 아직 안 끝난 첫 스텝 (다 끝났거나 학습일이 아니면 null)
  StepKey? get nextStep {
    if (steps.isEmpty) return null;
    for (final key in StepKey.values) {
      if (step(key)?.isCompleted != true) return key;
    }
    return null;
  }

  int get completedCount => steps.where((s) => s.isCompleted).length;

  Json toJson() => {
        'day': day.toJson(),
        'lexemes': [for (final e in lexemes) e.toJson()],
        'patterns': [for (final e in patterns) e.toJson()],
        'dialogue': dialogue?.toJson(),
        'ted': ted?.toJson(),
        'prompts': prompts?.toJson(),
        'steps': [for (final e in steps) e.toJson()],
        'journal': journal?.toJson(),
        'recall': [for (final e in recall) e.toJson()],
        'speaking_logs': [for (final e in speakingLogs) e.toOutJson()],
      };
}

class DayInfo {
  const DayInfo({
    this.id,
    required this.code,
    required this.weekNo,
    required this.dayNo,
    required this.type,
    required this.isReady,
    this.status = ProgressStatus.current,
    this.unitTitle,
    this.situationKo,
    this.phaseCode,
    this.subtitleDefault,
    this.completionMode = false,
    this.roleplayTextMode = 'full',
    this.startedAt,
    this.completedAt,
    this.preview = false,
  });

  factory DayInfo.fromJson(Json json) => DayInfo(
        id: stringOrNull(json['id']),
        code: stringOr(json['code']),
        weekNo: intOr(json['week_no']),
        dayNo: intOr(json['day_no']),
        type: DayType.fromWire(json['type']),
        isReady: boolOr(json['is_ready'], true),
        status: ProgressStatus.fromWire(json['status']),
        unitTitle: stringOrNull(json['unit_title']),
        situationKo: stringOrNull(json['situation_ko']),
        phaseCode: stringOrNull(json['phase_code']),
        subtitleDefault: stringOrNull(json['subtitle_default']),
        completionMode: boolOr(json['completion_mode']),
        roleplayTextMode: stringOr(json['roleplay_text_mode'], 'full'),
        startedAt: dateTimeOrNull(json['started_at']),
        completedAt: dateTimeOrNull(json['completed_at']),
        preview: boolOr(json['preview']),
      );

  final String? id;
  final String code;
  final int weekNo;
  final int dayNo;
  final DayType type;
  final bool isReady;

  /// done / current / locked / rest
  final ProgressStatus status;
  final String? unitTitle;
  final String? situationKo;
  final String? phaseCode;

  /// S5 전체 듣기 자막 기본값 `ko|en|off` (페이즈별)
  final String? subtitleDefault;

  /// 대화문 새 줄이 없는 날(Day 5): S3 ②③ 건너뜀, S6 텍스트 끔
  final bool completionMode;

  /// S6 기본 텍스트 모드 `full|meaning|off`
  final String roleplayTextMode;
  final DateTime? startedAt;
  final DateTime? completedAt;

  /// true면 미리보기(단어·패턴만)
  final bool preview;

  /// [completionMode]의 다른 이름 (예전 코드 호환)
  bool get isCompletionDay => completionMode;

  bool get isCompleted => completedAt != null;

  Json toJson() => {
        'id': id,
        'code': code,
        'week_no': weekNo,
        'day_no': dayNo,
        'type': type.wire,
        'is_ready': isReady,
        'status': status.wire,
        'unit_title': unitTitle,
        'situation_ko': situationKo,
        'phase_code': phaseCode,
        'subtitle_default': subtitleDefault,
        'completion_mode': completionMode,
        'roleplay_text_mode': roleplayTextMode,
        'started_at': dateTimeToJson(startedAt),
        'completed_at': dateTimeToJson(completedAt),
        'preview': preview,
      };
}

/// 오늘의 단어 + 대표 예문 + 내 상태
class DayLexeme {
  const DayLexeme({
    required this.id,
    this.code,
    this.kind = LexemeKind.word,
    required this.text,
    this.ipa,
    this.pos,
    required this.meaningKo,
    this.isNew = true,
    this.example,
    this.selfMark,
    this.box,
  });

  factory DayLexeme.fromJson(Json json) => DayLexeme(
        id: stringOr(json['id']),
        code: stringOrNull(json['code']),
        kind: LexemeKind.fromWire(json['kind']),
        text: stringOr(json['text']),
        ipa: stringOrNull(json['ipa']),
        pos: stringOrNull(json['pos']),
        meaningKo: stringOr(json['meaning_ko']),
        isNew: boolOr(json['is_new'], true),
        example: switch (jsonMapOrNull(json['example'])) {
          final Json e => Example.fromJson(e),
          null => null,
        },
        selfMark: SelfMark.fromWire(json['self_mark']),
        box: intOrNull(json['box']),
      );

  final String id;
  final String? code;
  final LexemeKind kind;
  final String text;
  final String? ipa;
  final String? pos;
  final String meaningKo;

  /// 오늘 처음 배우는 단어
  final bool isNew;
  final Example? example;
  final SelfMark? selfMark;

  /// Leitner box (아직 없으면 null)
  final int? box;

  Json toJson() => {
        'id': id,
        'code': code,
        'kind': kind.wire,
        'text': text,
        'ipa': ipa,
        'pos': pos,
        'meaning_ko': meaningKo,
        'is_new': isNew,
        'example': example?.toJson(),
        'self_mark': selfMark?.wire,
        'box': box,
      };
}

/// 예문 (영어/한국어)
class Example {
  const Example({required this.en, required this.ko});

  factory Example.fromJson(Json json) =>
      Example(en: stringOr(json['en']), ko: stringOr(json['ko']));

  final String en;
  final String ko;

  Json toJson() => {'en': en, 'ko': ko};
}

/// 이번 주 기본 대화문
class Dialogue {
  const Dialogue({
    this.id,
    required this.title,
    this.situationKo,
    this.roleAName,
    this.roleADescKo,
    this.roleBName,
    this.roleBDescKo,
    this.totalLines = 0,
    required this.lines,
  });

  factory Dialogue.fromJson(Json json) => Dialogue(
        id: stringOrNull(json['id']),
        title: stringOr(json['title']),
        situationKo: stringOrNull(json['situation_ko']),
        roleAName: stringOrNull(json['role_a_name']),
        roleADescKo: stringOrNull(json['role_a_desc_ko']),
        roleBName: stringOrNull(json['role_b_name']),
        roleBDescKo: stringOrNull(json['role_b_desc_ko']),
        totalLines: intOr(json['total_lines']),
        lines: jsonList(json['lines'], DialogueLine.fromJson),
      );

  /// 대화문 id (S3 암송·S6 롤플레이 녹음의 ref_id)
  final String? id;
  final String title;
  final String? situationKo;
  final String? roleAName;
  final String? roleADescKo;
  final String? roleBName;
  final String? roleBDescKo;

  /// 전체 줄 수 (보통 10–12)
  final int totalLines;

  /// 오늘까지 공개된 줄(누적) + 오늘 새 줄, seq 순
  final List<DialogueLine> lines;

  List<DialogueLine> get newLines => lines.where((l) => l.isNew).toList();

  Json toJson() => {
        'id': id,
        'title': title,
        'situation_ko': situationKo,
        'role_a_name': roleAName,
        'role_a_desc_ko': roleADescKo,
        'role_b_name': roleBName,
        'role_b_desc_ko': roleBDescKo,
        'total_lines': totalLines,
        'lines': [for (final l in lines) l.toJson()],
      };
}

class DialogueLine {
  const DialogueLine({
    required this.id,
    required this.seq,
    required this.speaker,
    required this.textEn,
    required this.textKo,
    this.buildupChunks,
    this.isNew = false,
  });

  factory DialogueLine.fromJson(Json json) => DialogueLine(
        id: stringOr(json['id']),
        seq: intOr(json['seq']),
        speaker: stringOr(json['speaker'], 'A'),
        textEn: stringOr(json['text_en']),
        textKo: stringOr(json['text_ko']),
        buildupChunks: json['buildup_chunks'] is List ? stringList(json['buildup_chunks']) : null,
        isNew: boolOr(json['is_new']),
      );

  final String id;
  final int seq;

  /// `A` 또는 `B`
  final String speaker;
  final String textEn;
  final String textKo;

  /// 뒤에서부터 쌓기 덩어리 (짧은 것 → 긴 것). 없으면 앱이 자동으로 나눈다.
  final List<String>? buildupChunks;

  /// 오늘 새로 배우는 줄
  final bool isNew;

  Json toJson() => {
        'id': id,
        'seq': seq,
        'speaker': speaker,
        'text_en': textEn,
        'text_ko': textKo,
        'buildup_chunks': buildupChunks,
        'is_new': isNew,
      };
}

/// 대화문 줄 텍스트만 (패턴 출처 줄, 주차 상세의 공개된 줄)
class LineText {
  const LineText({
    required this.id,
    required this.seq,
    required this.speaker,
    required this.textEn,
    required this.textKo,
  });

  factory LineText.fromJson(Json json) => LineText(
        id: stringOr(json['id']),
        seq: intOr(json['seq']),
        speaker: stringOr(json['speaker'], 'A'),
        textEn: stringOr(json['text_en']),
        textKo: stringOr(json['text_ko']),
      );

  final String id;
  final int seq;
  final String speaker;
  final String textEn;
  final String textKo;

  Json toJson() => {
        'id': id,
        'seq': seq,
        'speaker': speaker,
        'text_en': textEn,
        'text_ko': textKo,
      };
}

/// ALM 패턴 (dart:core의 Pattern과 겹치지 않게 DrillPattern)
class DrillPattern {
  const DrillPattern({
    required this.id,
    required this.code,
    required this.templateEn,
    required this.meaningKo,
    this.structureNoteKo,
    required this.modelEn,
    required this.modelKo,
    required this.questionEn,
    required this.questionKo,
    required this.negativeEn,
    required this.negativeKo,
    this.sourceLine,
    required this.cues,
  });

  factory DrillPattern.fromJson(Json json) => DrillPattern(
        id: stringOr(json['id']),
        code: stringOr(json['code']),
        templateEn: stringOr(json['template_en']),
        meaningKo: stringOr(json['meaning_ko']),
        structureNoteKo: stringOrNull(json['structure_note_ko']),
        modelEn: stringOr(json['model_en']),
        modelKo: stringOr(json['model_ko']),
        questionEn: stringOr(json['question_en']),
        questionKo: stringOr(json['question_ko']),
        negativeEn: stringOr(json['negative_en']),
        negativeKo: stringOr(json['negative_ko']),
        sourceLine: switch (jsonMapOrNull(json['source_line'])) {
          final Json l => LineText.fromJson(l),
          null => null,
        },
        cues: jsonList(json['cues'], PatternCue.fromJson),
      );

  final String id;
  final String code;

  /// 예: `I'd like {slot}.`
  final String templateEn;
  final String meaningKo;

  /// 3줄 이내 구조 노트
  final String? structureNoteKo;
  final String modelEn;
  final String modelKo;
  final String questionEn;
  final String questionKo;
  final String negativeEn;
  final String negativeKo;

  /// 대화문 속 원래 문장 (S4 ① 반복)
  final LineText? sourceLine;

  /// 대입 큐 (오늘의 단어와 연결된 큐가 먼저)
  final List<PatternCue> cues;

  Json toJson() => {
        'id': id,
        'code': code,
        'template_en': templateEn,
        'meaning_ko': meaningKo,
        'structure_note_ko': structureNoteKo,
        'model_en': modelEn,
        'model_ko': modelKo,
        'question_en': questionEn,
        'question_ko': questionKo,
        'negative_en': negativeEn,
        'negative_ko': negativeKo,
        'source_line': sourceLine?.toJson(),
        'cues': [for (final c in cues) c.toJson()],
      };
}

/// 대입 드릴 큐
class PatternCue {
  const PatternCue({
    required this.id,
    required this.cueEn,
    required this.answerEn,
    required this.answerKo,
    this.lexemeId,
  });

  factory PatternCue.fromJson(Json json) => PatternCue(
        id: stringOr(json['id']),
        cueEn: stringOr(json['cue_en']),
        answerEn: stringOr(json['answer_en']),
        answerKo: stringOr(json['answer_ko']),
        lexemeId: stringOrNull(json['lexeme_id']),
      );

  final String id;
  final String cueEn;
  final String answerEn;
  final String answerKo;
  final String? lexemeId;

  Json toJson() => {
        'id': id,
        'cue_en': cueEn,
        'answer_en': answerEn,
        'answer_ko': answerKo,
        'lexeme_id': lexemeId,
      };
}

/// 오늘 TED 분량
class DayTed {
  const DayTed({
    required this.talk,
    required this.listenStartMs,
    required this.listenEndMs,
    required this.segments,
  });

  factory DayTed.fromJson(Json json) => DayTed(
        talk: TedTalk.fromJson(jsonMap(json['talk'])),
        listenStartMs: intOr(json['listen_start_ms']),
        listenEndMs: intOr(json['listen_end_ms']),
        segments: jsonList(json['segments'], TedSegment.fromJson),
      );

  final TedTalk talk;
  final int listenStartMs;
  final int listenEndMs;

  /// 오늘 10문장
  final List<TedSegment> segments;

  Json toJson() => {
        'talk': talk.toJson(),
        'listen_start_ms': listenStartMs,
        'listen_end_ms': listenEndMs,
        'segments': [for (final s in segments) s.toJson()],
      };
}

class TedTalk {
  const TedTalk({
    this.id,
    this.code,
    required this.title,
    required this.speaker,
    this.youtubeId,
    this.durationSec,
    this.level,
  });

  factory TedTalk.fromJson(Json json) => TedTalk(
        id: stringOrNull(json['id']),
        code: stringOrNull(json['code']),
        title: stringOr(json['title']),
        speaker: stringOr(json['speaker']),
        youtubeId: stringOrNull(json['youtube_id']),
        durationSec: intOrNull(json['duration_sec']),
        level: intOrNull(json['level']),
      );

  final String? id;
  final String? code;
  final String title;
  final String speaker;

  /// 확인되지 않은 영상이면 null → 화면은 "영상 준비 중"
  final String? youtubeId;
  final int? durationSec;
  final int? level;

  Json toJson() => {
        'id': id,
        'code': code,
        'title': title,
        'speaker': speaker,
        'youtube_id': youtubeId,
        'duration_sec': durationSec,
        'level': level,
      };
}

/// TED 문장(구간) 한 개
class TedSegment {
  const TedSegment({
    required this.id,
    required this.seq,
    required this.startMs,
    required this.endMs,
    required this.hintKo,
  });

  factory TedSegment.fromJson(Json json) => TedSegment(
        id: stringOr(json['id']),
        seq: intOr(json['seq']),
        startMs: intOr(json['start_ms']),
        endMs: intOr(json['end_ms']),
        hintKo: stringOr(json['hint_ko']),
      );

  final String id;
  final int seq;
  final int startMs;
  final int endMs;

  /// 한국어 의미 힌트
  final String hintKo;

  Duration get length => Duration(milliseconds: endMs - startMs);

  Json toJson() => {
        'id': id,
        'seq': seq,
        'start_ms': startMs,
        'end_ms': endMs,
        'hint_ko': hintKo,
      };
}

/// 스텝별 안내 문구
class DayPrompts {
  const DayPrompts({
    this.pronunciationTipKo,
    this.retellKeywords = const [],
    this.retellGuideKo,
    this.impromptuTopicEn,
    this.impromptuTopicKo,
    this.writingPromptKo,
    this.writingPromptEn,
  });

  factory DayPrompts.fromJson(Json json) => DayPrompts(
        pronunciationTipKo: stringOrNull(json['pronunciation_tip_ko']),
        retellKeywords: stringList(json['retell_keywords']),
        retellGuideKo: stringOrNull(json['retell_guide_ko']),
        impromptuTopicEn: stringOrNull(json['impromptu_topic_en']),
        impromptuTopicKo: stringOrNull(json['impromptu_topic_ko']),
        writingPromptKo: stringOrNull(json['writing_prompt_ko']),
        writingPromptEn: stringOrNull(json['writing_prompt_en']),
      );

  /// S1 발음 포인트
  final String? pronunciationTipKo;

  /// S7 키워드 5–8개
  final List<String> retellKeywords;

  /// S7 가이드 질문
  final String? retellGuideKo;

  /// S9 즉흥 주제
  final String? impromptuTopicEn;
  final String? impromptuTopicKo;

  /// S10 글쓰기 프롬프트
  final String? writingPromptKo;
  final String? writingPromptEn;

  Json toJson() => {
        'pronunciation_tip_ko': pronunciationTipKo,
        'retell_keywords': retellKeywords,
        'retell_guide_ko': retellGuideKo,
        'impromptu_topic_en': impromptuTopicEn,
        'impromptu_topic_ko': impromptuTopicKo,
        'writing_prompt_ko': writingPromptKo,
        'writing_prompt_en': writingPromptEn,
      };
}

/// 스텝 진행 한 개. [state] 모양은 `docs/workout-api.md` 4절 완료 조건 표(= PRD 6.1)를 따른다.
class StepProgress {
  const StepProgress({
    required this.step,
    this.state = const {},
    this.activeSec = 0,
    this.completedAt,
    this.locked = false,
  });

  /// 모르는 step 값이면 [FormatException]. 목록은 [tryFromJson]으로 읽어 건너뛴다.
  factory StepProgress.fromJson(Json json) =>
      tryFromJson(json) ?? (throw FormatException('알 수 없는 step: ${json['step']}'));

  static StepProgress? tryFromJson(Json json) {
    final step = StepKey.fromWire(json['step']);
    if (step == null) return null;
    return StepProgress(
      step: step,
      state: jsonMap(json['state']),
      activeSec: intOr(json['active_sec']),
      completedAt: dateTimeOrNull(json['completed_at']),
      locked: boolOr(json['locked']),
    );
  }

  final StepKey step;

  /// 스텝별 세부 진행 (예: `{"cards": {"<lexeme_id>": {"repeats": 3, "recalled": true}}}`)
  final Map<String, dynamic> state;

  /// 지금까지 쌓인 체류 시간(초)
  final int activeSec;
  final DateTime? completedAt;

  /// 앞 스텝이 안 끝나서 아직 못 여는 스텝
  final bool locked;

  bool get isCompleted => completedAt != null;

  Json toJson() => {
        'step': step.wire,
        'no': step.number,
        'stage': step.stage,
        'state': state,
        'active_sec': activeSec,
        'completed_at': dateTimeToJson(completedAt),
        'locked': locked,
      };
}
