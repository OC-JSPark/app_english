// 드릴 엔진의 순수 로직(PRD 2.6). UI·플러그인과 무관해서 단위 테스트로 검증한다.

import 'dart:math' as math;

/// 말할 시간(gap) = 모델 길이 × 배율, 최소 1.5초 (PRD 2.6).
Duration drillGap(Duration model, double factor) {
  const min = Duration(milliseconds: 1500);
  final ms = (model.inMilliseconds * factor).round();
  return ms < min.inMilliseconds ? min : Duration(milliseconds: ms);
}

/// TTS 재생 전에 모델 길이를 어림한다(역할 대화에서 내 대사 gap 계산용).
/// 보통 속도(1.0)에서 초당 약 2.5단어 + 시작 지연 0.4초.
Duration estimateSpeechDuration(String text, {double rate = 1.0}) {
  final words = wordsOf(text).length;
  final secs = words / (2.5 * (rate <= 0 ? 1 : rate)) + 0.4;
  return Duration(milliseconds: (secs * 1000).round());
}

/// 공백으로 나눈 단어(구두점은 단어에 붙은 채로 둔다)
List<String> wordsOf(String text) =>
    text.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();

/// 뒤에서부터 쌓기(Backward Build-up) 덩어리 (PRD 2.6).
///
/// - [seedChunks]가 있으면 그 순서(짧은 것 → 긴 것)를 쓰고, 마지막이 전체 문장이 아니면 전체 문장을 붙인다.
/// - 없으면 7단어 이상인 문장만 끝에서부터 2–3단어씩 늘려 간다. 마지막은 항상 전체 문장.
/// - 6단어 이하면 전체 문장 하나.
List<String> buildupChunks(String sentence, {List<String>? seedChunks}) {
  final full = sentence.trim();
  final seeds = [
    for (final c in seedChunks ?? const <String>[])
      if (c.trim().isNotEmpty) c.trim(),
  ];
  if (seeds.isNotEmpty) {
    return [
      ...seeds,
      if (_norm(seeds.last) != _norm(full)) full,
    ];
  }
  final words = wordsOf(full);
  if (words.length < 7) return [full];

  // 끝에서부터 3단어씩 떼되, 1단어가 남지 않게 4단어가 남으면 2+2로 나눈다.
  final sizes = <int>[];
  var remaining = words.length;
  while (remaining > 0) {
    final step = (remaining == 4 || remaining == 2) ? 2 : 3;
    sizes.add(step);
    remaining -= step;
  }
  final chunks = <String>[];
  var taken = 0;
  for (final s in sizes) {
    taken += s;
    chunks.add(words.sublist(words.length - taken).join(' '));
  }
  return chunks;
}

String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r"[^a-z0-9']"), '');

/// 뒤에서부터 쌓기 덩어리를 [total]회 드릴 순서로 펼친다. 덩어리를 차례로 한 번씩 하고,
/// 남은 회차는 전체 문장. 덩어리가 [total]보다 많으면 뒤쪽(긴 것)을 남긴다.
List<String> buildupDrillPlan(List<String> chunks, int total) {
  if (chunks.isEmpty || total <= 0) return const [];
  final use = chunks.length > total ? chunks.sublist(chunks.length - total) : chunks;
  return [
    ...use,
    for (var i = use.length; i < total; i++) use.last,
  ];
}

final _letter = RegExp(r"[A-Za-z]");

/// 텍스트 점점 가리기의 '첫 글자만' 모드: `I want to go` → `I w___ t_ g_`.
///
/// - 단어마다 첫 글자만 남기고 나머지 글자는 `_`로 바꾼다.
/// - 구두점(, . ? ! " 등)·숫자·공백은 그대로 둔다.
/// - 축약형의 아포스트로피(' ’)는 그 자리에 남긴다: `I'm` → `I'_`, `don't` → `d__'_`.
/// - 하이픈으로 이어진 단어는 부분마다 첫 글자를 남긴다: `well-known` → `w___-k____`.
String firstLetterMask(String text) {
  final out = StringBuffer();
  var inWord = false;
  for (final ch in text.split('')) {
    if (_letter.hasMatch(ch)) {
      out.write(inWord ? '_' : ch);
      inWord = true;
    } else if (ch == "'" || ch == '’') {
      out.write(ch);
      // 아포스트로피는 단어 안에 있는 것으로 본다(축약형). 단어 밖이면 그냥 따옴표.
    } else {
      out.write(ch);
      inWord = false;
    }
  }
  return out.toString();
}

/// 텍스트 표시 단계
enum FadeLevel {
  full('전체 문장'),
  firstLetters('첫 글자만'),
  meaningOnly('뜻만'),
  none('없음');

  const FadeLevel(this.label);
  final String label;
}

/// 가리기 단계에 맞는 영어 표시 문자열(뜻만/없음이면 null)
String? fadedEnglish(String en, FadeLevel level) => switch (level) {
      FadeLevel.full => en,
      FadeLevel.firstLetters => firstLetterMask(en),
      FadeLevel.meaningOnly || FadeLevel.none => null,
    };

/// 영어 문장 수. 마침표·물음표·느낌표로 나누고, 단어가 있는 조각만 센다.
/// 마지막 문장에 구두점이 없어도 2단어 이상이면 센다.
int countSentences(String text) {
  final parts = text.split(RegExp(r'[.!?]+'));
  var n = 0;
  for (var i = 0; i < parts.length; i++) {
    final words = RegExp(r"[A-Za-z]+").allMatches(parts[i]).length;
    final isLast = i == parts.length - 1;
    if (isLast) {
      if (words >= 2) n++;
    } else if (words >= 1) {
      n++;
    }
  }
  return n;
}

/// 글에서 쓰인 오늘의 단어를 찾는다(대소문자 무시, 기본 굴절형 -s/-es/-ed/-d/-ing, y→ies/ied,
/// e 탈락 -ing). 여러 단어 표현은 구 전체가 들어 있으면 쓴 것으로 본다. 반환값은 [lexemes]의 원소.
Set<String> usedLexemes(String text, Iterable<String> lexemes) {
  final lower = text.toLowerCase();
  final tokens = RegExp(r"[a-z']+").allMatches(lower).map((m) => m.group(0)!).toSet();
  final used = <String>{};
  for (final lex in lexemes) {
    final l = lex.toLowerCase().trim();
    if (l.isEmpty) continue;
    if (l.contains(' ')) {
      if (lexemeRanges(text, lex).isNotEmpty) used.add(lex);
      continue;
    }
    if (inflectionsOf(l).any(tokens.contains)) used.add(lex);
  }
  return used;
}

/// 문장에서 단어·표현 [lexeme]이 나온 위치(start, end) 목록. 겹치지 않고 앞에서부터 정렬돼 있다.
///
/// 서버 `workout._lexeme_regex`와 같은 규칙: `,`/`/`로 나뉜 대안마다 앞뒤 문장부호를 떼고,
/// 대소문자 무시·단어 경계·공백 여러 개 허용·끝에 -s/-es/-ed/-d/-ing 허용.
/// 한 단어면 [inflectionsOf] 굴절형(y→ies, 자음 겹침 등)도 찾는다.
/// 여러 단어 표현(예: "have a sore throat", "I don't feel well")은 구 전체를 하나로 찾는다.
List<(int, int)> lexemeRanges(String sentence, String lexeme) {
  final alts = [
    for (final part in lexeme.split(RegExp(r'\s*[,/]\s*')))
      if (part.toLowerCase().replaceAll(RegExp(r"^[^a-z0-9']+|[^a-z0-9']+$"), '') case final a when a.isNotEmpty) a,
  ];
  if (alts.isEmpty) return const [];
  final patterns = <String>[
    for (final a in alts) a.split(RegExp(r'\s+')).map(RegExp.escape).join(r'\s+'),
    // 한 단어 대안은 굴절형도
    for (final a in alts)
      if (!a.contains(' ')) ...inflectionsOf(a).map(RegExp.escape),
  ];
  // 긴 것부터 시도해야 "feel dizzy"가 "feel"보다 먼저 잡힌다
  patterns.sort((x, y) => y.length.compareTo(x.length));
  final re = RegExp("(?<![A-Za-z0-9'])(?:${patterns.join('|')})(?:s|es|ed|d|ing)?(?![A-Za-z0-9'])", caseSensitive: false);
  return [for (final m in re.allMatches(sentence)) (m.start, m.end)];
}

/// 기본 굴절형 목록
Set<String> inflectionsOf(String word) {
  final w = word.toLowerCase();
  final forms = {w, '${w}s', '${w}es', '${w}ed', '${w}d', '${w}ing'};
  if (w.endsWith('y') && w.length > 1) {
    final stem = w.substring(0, w.length - 1);
    forms.addAll({'${stem}ies', '${stem}ied'});
  }
  if (w.endsWith('e') && w.length > 2) {
    forms.add('${w.substring(0, w.length - 1)}ing');
  }
  // 단모음+단자음으로 끝나는 짧은 단어의 자음 겹침 (stop → stopped, stopping)
  if (RegExp(r'^[^aeiou]*[aeiou][bdgmnprt]$').hasMatch(w)) {
    final last = w[w.length - 1];
    forms.addAll({'$w${last}ed', '$w${last}ing'});
  }
  return forms;
}

/// 시청 구간 병합 후 [start, end] 범위 안에서 본 비율(0–1). 겹치는 구간은 한 번만 센다.
double watchedCoverage(List<(int, int)> ranges, int start, int end) {
  if (end <= start) return 0;
  final clipped = [
    for (final (a, b) in ranges)
      if (math.min(b, end) > math.max(a, start)) (math.max(a, start), math.min(b, end)),
  ]..sort((x, y) => x.$1.compareTo(y.$1));
  var covered = 0;
  int? curA, curB;
  for (final (a, b) in clipped) {
    if (curB == null || a > curB) {
      if (curB != null) covered += curB - curA!;
      curA = a;
      curB = b;
    } else if (b > curB) {
      curB = b;
    }
  }
  if (curB != null) covered += curB - curA!;
  return covered / (end - start);
}

/// 시청 구간 목록을 병합한다(저장용).
List<(int, int)> mergeRanges(List<(int, int)> ranges) {
  final sorted = [...ranges]..sort((x, y) => x.$1.compareTo(y.$1));
  final out = <(int, int)>[];
  for (final r in sorted) {
    if (out.isNotEmpty && r.$1 <= out.last.$2) {
      final last = out.removeLast();
      out.add((last.$1, math.max(last.$2, r.$2)));
    } else {
      out.add(r);
    }
  }
  return out;
}

/// S12 패턴 과잉훈련의 회차별 큐 종류: 대입 → 의문 → 부정 순환
enum OverlearnCue { substitution, question, negative }

OverlearnCue overlearnCueFor(int round) =>
    OverlearnCue.values[round % OverlearnCue.values.length];

/// 시드로 고정된 셔플(세트마다 순서를 섞되 다시 들어와도 같은 순서)
List<T> seededShuffle<T>(List<T> items, int seed) => [...items]..shuffle(math.Random(seed));
