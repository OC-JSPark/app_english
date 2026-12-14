import '../data/data.dart';
import '../drill/role_play.dart';

/// state JSON 깊은 복사(Map/List만)
Map<String, dynamic> copyState(Map<String, dynamic> s) =>
    {for (final e in s.entries) e.key: _copy(e.value)};

Object? _copy(Object? v) => switch (v) {
      final Map m => {for (final e in m.entries) '${e.key}': _copy(e.value)},
      final List l => [for (final x in l) _copy(x)],
      _ => v,
    };

/// state 안의 하위 맵(없으면 만든다)
Map<String, dynamic> sub(Map<String, dynamic> s, String key) {
  final v = s[key];
  if (v is Map<String, dynamic>) return v;
  final m = v is Map ? {for (final e in v.entries) '${e.key}': e.value} : <String, dynamic>{};
  s[key] = m;
  return m;
}

int asInt(Object? v) => v is num ? v.toInt() : 0;

/// 대화 줄 → 드릴 엔진용
DialogueLineView lineView(DialogueLine l) =>
    DialogueLineView(id: l.id, seq: l.seq, speaker: l.speaker, textEn: l.textEn, textKo: l.textKo);

/// 오늘까지 공개된 줄(배운 줄 + 오늘 새 줄). 서버는 공개된 줄만 보낸다.
List<DialogueLine> unlockedLines(Dialogue d) => [...d.lines]..sort((a, b) => a.seq.compareTo(b.seq));

Map<String, String> roleNames(Dialogue d) => {'A': d.roleAName ?? 'A', 'B': d.roleBName ?? 'B'};

/// 화면 문구용 이름: 단어(word) / 표현(expression, 13주차부터)
String lexemeNoun(LexemeKind kind) => kind == LexemeKind.expression ? '표현' : '단어';

/// 오늘의 목록 전체를 가리킬 때: 표현이 섞여 있으면 '단어·표현'
String lexemesNoun(Iterable<DayLexeme> items) =>
    items.any((x) => x.kind == LexemeKind.expression) ? '단어·표현' : '단어';
