import 'package:flutter_test/flutter_test.dart';
import 'package:workout/src/drill/text_tools.dart';

void main() {
  group('drillGap', () {
    test('모델 길이 × 배율', () {
      expect(drillGap(const Duration(seconds: 2), 1.5), const Duration(seconds: 3));
      expect(drillGap(const Duration(seconds: 2), 2.0), const Duration(seconds: 4));
    });
    test('최소 1.5초', () {
      expect(drillGap(const Duration(milliseconds: 400), 1.5), const Duration(milliseconds: 1500));
      expect(drillGap(Duration.zero, 1.0), const Duration(milliseconds: 1500));
    });
  });

  group('buildupChunks (뒤에서부터 쌓기)', () {
    test('시드 덩어리가 있으면 그 순서 + 전체 문장', () {
      expect(
        buildupChunks('I want to go to the station.',
            seedChunks: ['to the station', 'go to the station']),
        ['to the station', 'go to the station', 'I want to go to the station.'],
      );
    });
    test('시드 마지막이 전체 문장이면 중복하지 않는다', () {
      expect(
        buildupChunks("I'm fine.", seedChunks: ['fine', "I'm fine"]),
        ['fine', "I'm fine"],
      );
    });
    test('6단어 이하면 전체 문장 하나', () {
      expect(buildupChunks('Nice to meet you, Mina.'), ['Nice to meet you, Mina.']);
    });
    test('7단어: 끝에서 3 → 2 → 2', () {
      expect(buildupChunks('I want to go to the station'), [
        'to the station',
        'to go to the station',
        'I want to go to the station',
      ]);
    });
    test('8단어: 3 → 3 → 2, 한 단어 덩어리가 생기지 않는다', () {
      final chunks = buildupChunks('Could you tell me where the bus stop is?');
      expect(chunks, [
        'bus stop is?',
        'me where the bus stop is?',
        'Could you tell me where the bus stop is?',
      ]);
    });
    test('10단어: 3+3+2+2', () {
      final chunks = buildupChunks('one two three four five six seven eight nine ten');
      expect(chunks.map((c) => c.split(' ').length), [3, 6, 8, 10]);
    });
    test('모든 덩어리는 문장의 뒷부분이고 마지막은 전체 문장', () {
      const s = 'My name is Jisu and I work at a small design company.';
      final chunks = buildupChunks(s);
      for (final c in chunks) {
        expect(s.endsWith(c), isTrue, reason: c);
      }
      expect(chunks.last, s);
    });
    test('drill plan: 덩어리 다음 남은 회차는 전체 문장', () {
      expect(buildupDrillPlan(['a', 'b a', 'c b a'], 5), ['a', 'b a', 'c b a', 'c b a', 'c b a']);
      expect(buildupDrillPlan(['1', '2', '3', '4', '5', '6'], 5), ['2', '3', '4', '5', '6']);
    });
  });

  group('firstLetterMask (첫 글자 가리기)', () {
    test('기본', () {
      expect(firstLetterMask('I want to go'), 'I w___ t_ g_');
    });
    test('구두점은 그대로', () {
      expect(firstLetterMask('Hello, Mina! How are you?'), 'H____, M___! H__ a__ y__?');
      expect(firstLetterMask('"Yes."'), '"Y__."');
    });
    test("축약형의 아포스트로피를 깨뜨리지 않는다", () {
      expect(firstLetterMask("I'm fine"), "I'_ f___");
      expect(firstLetterMask("don't"), "d__'_");
      expect(firstLetterMask('I’ll go.'), 'I’__ g_.');
      expect(firstLetterMask("It's John's book."), "I_'_ J___'_ b___.");
    });
    test('하이픈·숫자', () {
      expect(firstLetterMask('well-known 3 cats'), 'w___-k____ 3 c___');
    });
    test('글자 수와 공백 위치가 원문과 같다', () {
      const s = "We're going to the café at 7:30, aren't we?";
      final m = firstLetterMask(s);
      expect(m.length, s.length);
      for (var i = 0; i < s.length; i++) {
        if (s[i] == ' ' || s[i] == "'" || s[i] == ',' || s[i] == '?') expect(m[i], s[i]);
      }
    });
  });

  group('countSentences', () {
    test('구두점 기준', () {
      expect(countSentences('I like coffee. I drink it every day! Do you?'), 3);
    });
    test('마지막 문장에 구두점이 없어도 2단어 이상이면 센다', () {
      expect(countSentences('I like tea. I drink it'), 2);
      expect(countSentences('Hi'), 0);
      expect(countSentences(''), 0);
    });
  });

  group('usedLexemes (굴절형 매칭)', () {
    test('-s/-es/-ed/-ing, 대소문자 무시', () {
      final used = usedLexemes(
        'She Works hard. He watches TV. We played games and are studying now.',
        ['work', 'watch', 'play', 'study', 'name'],
      );
      expect(used, {'work', 'watch', 'play', 'study'});
    });
    test('y→ies, e 탈락, 자음 겹침', () {
      expect(usedLexemes('She studies and is making tea. He stopped.', ['study', 'make', 'stop']),
          {'study', 'make', 'stop'});
    });
    test('여러 단어 표현은 구 전체로', () {
      expect(usedLexemes('Nice to meet you.', ['meet you', 'see you']), {'meet you'});
    });
    test('다른 단어의 일부는 매칭하지 않는다', () {
      expect(usedLexemes('I am a teacher.', ['tea']), isEmpty);
    });
  });

  group('watchedCoverage (시청 구간 병합)', () {
    test('겹치는 구간은 한 번만 센다', () {
      expect(watchedCoverage([(0, 6000), (4000, 10000)], 0, 10000), 1.0);
      expect(watchedCoverage([(0, 5000), (0, 5000)], 0, 10000), 0.5);
    });
    test('범위 밖은 잘라 낸다', () {
      expect(watchedCoverage([(-1000, 2000), (9000, 20000)], 0, 10000), closeTo(0.3, 1e-9));
    });
    test('mergeRanges', () {
      expect(mergeRanges([(5, 8), (0, 3), (2, 6)]), [(0, 8)]);
    });
  });

  test('과잉훈련 큐 순환: 대입 → 의문 → 부정', () {
    expect([for (var i = 0; i < 6; i++) overlearnCueFor(i)], [
      OverlearnCue.substitution,
      OverlearnCue.question,
      OverlearnCue.negative,
      OverlearnCue.substitution,
      OverlearnCue.question,
      OverlearnCue.negative,
    ]);
  });

  test('fadedEnglish', () {
    expect(fadedEnglish('I am', FadeLevel.full), 'I am');
    expect(fadedEnglish('I am', FadeLevel.firstLetters), 'I a_');
    expect(fadedEnglish('I am', FadeLevel.meaningOnly), isNull);
  });

  group('lexemeRanges (단어·표현 강조 위치)', () {
    String hit(String s, String lex) => [for (final (a, b) in lexemeRanges(s, lex)) s.substring(a, b)].join('|');

    test('여러 단어 표현은 구 전체(대소문자·공백 무시)', () {
      expect(hit('I have a sore throat from talking all day.', 'have a sore throat'), 'have a sore throat');
      expect(hit("I don't feel well, so I'll go home early.", "I don't feel well"), "I don't feel well");
      expect(hit('What seems to be the problem with your back?', 'What seems to be the problem'),
          'What seems to be the problem');
      expect(hit('Since  Last Night it hurts.', 'since last night'), 'Since  Last Night');
      expect(hit("I think I've come down with the flu.", 'come down with'), 'come down with');
    });

    test('한 단어는 굴절형까지, 다른 단어 속은 제외', () {
      expect(hit('She studies hard. I studied.', 'study'), 'studies|studied');
      expect(hit('Nice to meet you, Minsu.', 'meet'), 'meet');
      expect(hit('The meeting is over.', 'meet'), 'meeting');
      expect(hit('Something new', 'thing'), '');
    });

    test('쉼표·슬래시 대안', () {
      expect(hit('Excuse me, sorry!', 'excuse me / sorry'), 'Excuse me|sorry');
    });

    test('usedLexemes도 표현을 구 단위로 센다', () {
      expect(usedLexemes('I feel dizzy today.', ['feel dizzy', 'have a fever']), {'feel dizzy'});
    });
  });
}
