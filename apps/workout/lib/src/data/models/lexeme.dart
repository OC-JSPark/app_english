import 'enums.dart';
import 'json.dart';

/// 단어장 목록 검색 조건 (`GET /workout/lexemes?kind&level&status&q&page&page_size`).
/// family provider 인자로 쓰므로 ==/hashCode를 구현한다.
class LexemeQuery {
  const LexemeQuery({this.kind, this.level, this.status, this.q, this.page = 1, this.pageSize});

  final LexemeKind? kind;

  /// 1|2|3
  final int? level;
  final LexemeStatus? status;

  /// 검색어 (영어·한국어 부분 검색)
  final String? q;
  final int page;

  /// 페이지 크기 (null이면 서버 기본 50)
  final int? pageSize;

  Map<String, dynamic> toQuery() => {
        'kind': kind?.wire,
        'level': level,
        'status': status?.wire,
        'q': (q == null || q!.trim().isEmpty) ? null : q!.trim(),
        'page': page,
        'page_size': pageSize,
      };

  LexemeQuery copyWith({int? page}) => LexemeQuery(
        kind: kind,
        level: level,
        status: status,
        q: q,
        page: page ?? this.page,
        pageSize: pageSize,
      );

  @override
  bool operator ==(Object other) =>
      other is LexemeQuery &&
      other.kind == kind &&
      other.level == level &&
      other.status == status &&
      other.q == q &&
      other.page == page &&
      other.pageSize == pageSize;

  @override
  int get hashCode => Object.hash(kind, level, status, q, page, pageSize);
}

/// 단어장 목록 항목 + 내 상태 (서버 `LexemeListItem`)
class LexemeItem {
  const LexemeItem({
    required this.id,
    required this.code,
    required this.kind,
    required this.text,
    required this.meaningKo,
    this.pos,
    this.level,
    this.box,
    this.selfMark,
    this.nextReviewOn,
    this.status = LexemeProgress.newWord,
  });

  factory LexemeItem.fromJson(Json json) => LexemeItem(
        id: stringOr(json['id']),
        code: stringOr(json['code']),
        kind: LexemeKind.fromWire(json['kind']),
        text: stringOr(json['text']),
        meaningKo: stringOr(json['meaning_ko']),
        pos: stringOrNull(json['pos']),
        level: intOrNull(json['level']),
        box: intOrNull(json['box']),
        selfMark: SelfMark.fromWire(json['self_mark']),
        nextReviewOn: stringOrNull(json['next_review_on']),
        status: LexemeProgress.fromWire(json['status']),
      );

  final String id;
  final String code;
  final LexemeKind kind;
  final String text;
  final String meaningKo;
  final String? pos;
  final int? level;

  /// Leitner box 0–5. 아직 안 배운 단어면 null
  final int? box;
  final SelfMark? selfMark;

  /// `YYYY-MM-DD`. 배운 단어인데 null이면 '완전히 익힘'
  final String? nextReviewOn;

  /// new / learning / mastered
  final LexemeProgress status;

  Json toJson() => {
        'id': id,
        'code': code,
        'kind': kind.wire,
        'text': text,
        'meaning_ko': meaningKo,
        'pos': pos,
        'level': level,
        'box': box,
        'self_mark': selfMark?.wire,
        'next_review_on': nextReviewOn,
        'status': status.wire,
      };
}

/// 단어 상세 (`GET /workout/lexemes/{id}` = 서버 `LexemeDetail`)
class LexemeDetail {
  const LexemeDetail({
    required this.id,
    required this.code,
    required this.kind,
    required this.text,
    this.ipa,
    this.pos,
    required this.meaningKo,
    this.level,
    this.freqRank,
    this.topic,
    required this.examples,
    this.state,
    required this.dialogueLines,
  });

  factory LexemeDetail.fromJson(Json json) => LexemeDetail(
        id: stringOr(json['id']),
        code: stringOr(json['code']),
        kind: LexemeKind.fromWire(json['kind']),
        text: stringOr(json['text']),
        ipa: stringOrNull(json['ipa']),
        pos: stringOrNull(json['pos']),
        meaningKo: stringOr(json['meaning_ko']),
        level: intOrNull(json['level']),
        freqRank: intOrNull(json['freq_rank']),
        topic: stringOrNull(json['topic']),
        examples: jsonList(json['examples'], LexemeExample.fromJson),
        state: switch (jsonMapOrNull(json['state'])) {
          final Json s => LexemeState.fromJson(s),
          null => null,
        },
        dialogueLines: jsonList(json['dialogue_lines'], LexemeDialogueLine.fromJson),
      );

  final String id;
  final String code;
  final LexemeKind kind;
  final String text;
  final String? ipa;
  final String? pos;
  final String meaningKo;
  final int? level;
  final int? freqRank;
  final String? topic;
  final List<LexemeExample> examples;

  /// 내 학습 상태 (아직 안 배웠으면 null)
  final LexemeState? state;

  /// 배운 대화문 줄 중 이 단어가 나오는 줄
  final List<LexemeDialogueLine> dialogueLines;

  Json toJson() => {
        'id': id,
        'code': code,
        'kind': kind.wire,
        'text': text,
        'ipa': ipa,
        'pos': pos,
        'meaning_ko': meaningKo,
        'level': level,
        'freq_rank': freqRank,
        'topic': topic,
        'examples': [for (final e in examples) e.toJson()],
        'state': state?.toJson(),
        'dialogue_lines': [for (final e in dialogueLines) e.toJson()],
      };
}

/// 단어 하나의 Leitner 상태
class LexemeState {
  const LexemeState({
    this.box,
    this.selfMark,
    this.firstLearnedOn,
    this.lastReviewedOn,
    this.nextReviewOn,
    this.fullyMastered = false,
    this.correctCount = 0,
    this.wrongCount = 0,
  });

  factory LexemeState.fromJson(Json json) => LexemeState(
        box: intOrNull(json['box']),
        selfMark: SelfMark.fromWire(json['self_mark']),
        firstLearnedOn: stringOrNull(json['first_learned_on']),
        lastReviewedOn: stringOrNull(json['last_reviewed_on']),
        nextReviewOn: stringOrNull(json['next_review_on']),
        fullyMastered: boolOr(json['fully_mastered']),
        correctCount: intOr(json['correct_count']),
        wrongCount: intOr(json['wrong_count']),
      );

  final int? box;
  final SelfMark? selfMark;

  /// 날짜는 모두 `YYYY-MM-DD`
  final String? firstLearnedOn;
  final String? lastReviewedOn;
  final String? nextReviewOn;

  /// box 5에서 맞혀 복습 대상에서 빠짐
  final bool fullyMastered;
  final int correctCount;
  final int wrongCount;

  Json toJson() => {
        'box': box,
        'self_mark': selfMark?.wire,
        'first_learned_on': firstLearnedOn,
        'last_reviewed_on': lastReviewedOn,
        'next_review_on': nextReviewOn,
        'fully_mastered': fullyMastered,
        'correct_count': correctCount,
        'wrong_count': wrongCount,
      };
}

class LexemeExample {
  const LexemeExample({required this.en, required this.ko, this.isPrimary = false});

  factory LexemeExample.fromJson(Json json) => LexemeExample(
        en: stringOr(json['en']),
        ko: stringOr(json['ko']),
        isPrimary: boolOr(json['is_primary']),
      );

  final String en;
  final String ko;
  final bool isPrimary;

  Json toJson() => {'en': en, 'ko': ko, 'is_primary': isPrimary};
}

class LexemeDialogueLine {
  const LexemeDialogueLine({
    required this.weekNo,
    required this.seq,
    required this.speaker,
    required this.textEn,
    required this.textKo,
  });

  factory LexemeDialogueLine.fromJson(Json json) => LexemeDialogueLine(
        weekNo: intOr(json['week_no']),
        seq: intOr(json['seq']),
        speaker: stringOr(json['speaker']),
        textEn: stringOr(json['text_en']),
        textKo: stringOr(json['text_ko']),
      );

  final int weekNo;
  final int seq;
  final String speaker;
  final String textEn;
  final String textKo;

  Json toJson() => {
        'week_no': weekNo,
        'seq': seq,
        'speaker': speaker,
        'text_en': textEn,
        'text_ko': textKo,
      };
}
