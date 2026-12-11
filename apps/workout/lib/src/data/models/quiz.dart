import 'enums.dart';
import 'json.dart';

/// 퀴즈 문항 세트 (`POST /days/{code}/final-test`, `POST /quizzes` = 서버 `QuizOut`).
/// 정답 위치는 오지 않는다. 답할 때마다 서버가 채점한다.
class Quiz {
  const Quiz({required this.quizId, this.kind = QuizKind.dailyFinal, required this.total, required this.items});

  factory Quiz.fromJson(Json json) {
    final items = jsonList(json['items'], QuizItem.fromJson);
    return Quiz(
      quizId: stringOr(json['quiz_id']),
      kind: QuizKind.fromWire(json['kind']),
      total: intOr(json['total'], items.length),
      items: items,
    );
  }

  final String quizId;
  final QuizKind kind;
  /// 문항 수
  final int total;
  final List<QuizItem> items;

  Json toJson() => {
        'quiz_id': quizId,
        'kind': kind.wire,
        'total': total,
        'items': [for (final e in items) e.toJson()],
      };
}

/// 4지선다 문항
class QuizItem {
  const QuizItem({
    required this.id,
    this.seq = 0,
    required this.itemType,
    required this.qtype,
    this.refId,
    required this.prompt,
    this.promptKo,
    this.audioText,
    required this.choices,
  });

  factory QuizItem.fromJson(Json json) => QuizItem(
        id: stringOr(json['id']),
        seq: intOr(json['seq']),
        itemType: stringOr(json['item_type']),
        qtype: stringOr(json['qtype']),
        refId: stringOrNull(json['ref_id']),
        prompt: stringOr(json['prompt']),
        promptKo: stringOrNull(json['prompt_ko']),
        audioText: stringOrNull(json['audio_text']),
        choices: stringList(json['choices']),
      );

  final String id;
  final int seq;

  /// `lexeme|pattern|segment|dialogue_line`
  final String itemType;

  /// `meaning|listen|cloze|pattern_question|pattern_negative|ted_meaning|dialogue_response`
  final String qtype;

  /// 문항 대상 id (lexeme/pattern/segment/대화문 B줄). `ted_meaning`이면 이 segment 구간을 재생한다.
  final String? refId;

  /// 화면에 보일 문제
  final String prompt;

  /// 보조 문구 (예문 뜻, "알맞은 의문문을 고르세요")
  final String? promptKo;

  /// TTS로 읽어 줄 문장 (듣기 문항). 없으면 null
  final String? audioText;

  /// 보기 4개
  final List<String> choices;

  Json toJson() => {
        'id': id,
        'seq': seq,
        'item_type': itemType,
        'qtype': qtype,
        'ref_id': refId,
        'prompt': prompt,
        'prompt_ko': promptKo,
        'audio_text': audioText,
        'choices': choices,
      };
}

/// 답 채점 결과
/// 같은 문항에 다시 답하면 처음 결과를 그대로 준다(멱등).
class QuizAnswerResult {
  const QuizAnswerResult({
    this.itemId = '',
    required this.isCorrect,
    required this.correctIndex,
    this.boxBefore,
    this.boxAfter,
  });

  factory QuizAnswerResult.fromJson(Json json) => QuizAnswerResult(
        itemId: stringOr(json['item_id']),
        isCorrect: boolOr(json['is_correct']),
        correctIndex: intOr(json['correct_index']),
        boxBefore: intOrNull(json['box_before']),
        boxAfter: intOrNull(json['box_after']),
      );

  final String itemId;
  final bool isCorrect;
  final int correctIndex;

  /// srs/weekly 단어 문항의 Leitner box 변화 (daily_final은 null)
  final int? boxBefore;
  final int? boxAfter;

  Json toJson() => {
        'item_id': itemId,
        'is_correct': isCorrect,
        'correct_index': correctIndex,
        'box_before': boxBefore,
        'box_after': boxAfter,
      };
}

/// 퀴즈 결과 요약
class QuizResult {
  const QuizResult({
    this.quizId = '',
    required this.total,
    required this.correct,
    required this.score,
    required this.passed,
  });

  factory QuizResult.fromJson(Json json) => QuizResult(
        quizId: stringOr(json['quiz_id']),
        total: intOr(json['total']),
        correct: intOr(json['correct']),
        score: intOr(json['score']),
        passed: boolOr(json['passed']),
      );

  final String quizId;
  final int total;
  final int correct;

  /// 0–100
  final int score;

  /// 80% 이상이면 통과 (S14)
  final bool passed;

  Json toJson() => {'quiz_id': quizId, 'total': total, 'correct': correct, 'score': score, 'passed': passed};
}
