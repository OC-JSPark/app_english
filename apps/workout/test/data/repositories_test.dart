import 'package:factory_core/factory_core.dart';
import 'package:factory_data/factory_data.dart';
import 'package:factory_data/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workout/src/data/data.dart';

import 'fixtures.dart';

void main() {
  late FakeHttpAdapter fake;
  late ApiClient api;
  FakeResponse Function(RecordedRequest) respond = (_) => const FakeResponse.json({});

  setUp(() {
    respond = (_) => const FakeResponse.json({});
    fake = FakeHttpAdapter((r) => respond(r));
    api = ApiClient(fakeDio(fake), retryDelays: const []);
  });

  String sig(RecordedRequest r) => '${r.method} ${r.path}';

  test('Settings: GET/PUT /workout/settings', () async {
    respond = (_) => const FakeResponse.json(settingsJson);
    final repo = WorkoutSettingsRepository(api);
    final s = await repo.fetch();
    expect(sig(fake.last), 'GET /workout/settings');
    await repo.save(s.copyWith(ttsRate: 1.2));
    expect(sig(fake.last), 'PUT /workout/settings');
    expect(fake.last.jsonBody['tts_rate'], 1.2);
    expect(fake.last.jsonBody['subtitle_pref'], 'en');
    expect(fake.last.jsonBody.containsKey('onboarded_at'), isFalse);
  });

  test('Home / Curriculum / Week 경로', () async {
    respond = (r) => switch (r.path) {
          '/workout/home' => const FakeResponse.json(homeJson),
          '/workout/curriculum' => const FakeResponse.json(curriculumJson),
          _ => const FakeResponse.json(weekJson),
        };
    expect((await HomeRepository(api).fetch()).streak.longest, 3);
    final cur = CurriculumRepository(api);
    expect((await cur.fetchCurriculum()).phases, hasLength(1));
    expect((await cur.fetchWeek(1)).days, hasLength(2));
    expect(fake.requests.map(sig), [
      'GET /workout/home',
      'GET /workout/curriculum',
      'GET /workout/weeks/1',
    ]);
  });

  group('DayRepository', () {
    late DayRepository days;
    setUp(() => days = DayRepository(api, localDate: () => '2026-12-11'));

    test('fetch / start', () async {
      respond = (r) => r.method == 'GET'
          ? const FakeResponse.json(dayJson)
          : const FakeResponse.json({'day_code': 'W01D1', 'started_at': '2026-12-11T09:00:00Z', 'completed_at': null});
      final d = await days.fetch('W01D1');
      expect(d.day.code, 'W01D1');
      expect(fake.last.query, isEmpty);
      await days.fetch('W02D1', preview: true);
      expect(fake.last.query, {'preview': true});
      final st = await days.start('W01D1');
      expect(st.startedAt, isNotNull);
      expect(fake.requests.map(sig), [
        'GET /workout/days/W01D1',
        'GET /workout/days/W02D1',
        'POST /workout/days/W01D1/start',
      ]);
    });

    test('잠긴 Day → ServerFailure(DAY_LOCKED, 403)', () async {
      respond = (_) => FakeResponse.error(403, 'DAY_LOCKED', '아직 열리지 않았어요');
      await expectLater(
        days.fetch('W02D1'),
        throwsA(isA<ServerFailure>()
            .having((f) => f.code, 'code', 'DAY_LOCKED')
            .having((f) => f.statusCode, 'status', 403)
            .having((f) => f.message, 'message', '아직 열리지 않았어요')),
      );
    });

    test('saveStep: PUT 경로 + state·active_sec_delta·client_local_date', () async {
      respond = (_) => const FakeResponse.json({
            'step': 'word_sound',
            'completed': true,
            'completed_at': '2026-12-11T01:00:00Z',
            'state': {'cards': <String, dynamic>{}},
            'active_sec': 42,
            'unmet': <String>[],
          });
      final res = await days.saveStep(
        'W01D1',
        StepKey.wordSound,
        state: const {
          'cards': {
            'l1': {'repeats': 3, 'recalled': true},
          },
        },
        activeSecDelta: 42,
      );
      expect(res.completed, isTrue);
      expect(sig(fake.last), 'PUT /workout/days/W01D1/steps/word_sound');
      expect(fake.last.jsonBody, {
        'state': {
          'cards': {
            'l1': {'repeats': 3, 'recalled': true},
          },
        },
        'active_sec_delta': 42,
        'client_local_date': '2026-12-11',
      });
    });

    test('saveStep 순서 위반 → STEP_LOCKED (재시도 안 함)', () async {
      respond = (_) => FakeResponse.error(409, 'STEP_LOCKED');
      await expectLater(
        days.saveStep('W01D1', StepKey.retell, state: const {}),
        throwsA(isA<ServerFailure>().having((f) => f.code, 'code', 'STEP_LOCKED')),
      );
      expect(fake.requests, hasLength(1));
    });

    test('saveStep 네트워크 실패 → 3번 시도 후 NetworkFailure', () async {
      respond = (r) => throw DioException.connectionError(requestOptions: r.options, reason: 'off');
      await expectLater(
        days.saveStep('W01D1', StepKey.retell, state: const {}),
        throwsA(isA<NetworkFailure>()),
      );
      expect(fake.requests, hasLength(3));
    });

    test('speaking-logs / recall / journal / final-test / complete', () async {
      respond = (r) => switch (r.path) {
            '/workout/days/W01D1/journal' =>
              const FakeResponse.json({'sentence_count': 3, 'used_lexeme_ids': ['l1']}),
            '/workout/days/W01D1/final-test' => const FakeResponse.json(quizJson),
            '/workout/days/W01D1/complete' => const FakeResponse.json(completeJson),
            '/workout/days/W01D1/recall' => const FakeResponse.json({'saved': 1}),
            _ => const FakeResponse.json({'id': 'r1', 'created': true}, status: 201),
          };
      final created = await days.postSpeakingLog(
        'W01D1',
        const SpeakingLog(id: 'r1', step: StepKey.retell, refType: SpeakingRefType.none, durationMs: 31000),
      );
      expect(created, isTrue);
      expect(sig(fake.last), 'POST /workout/days/W01D1/speaking-logs');
      expect(fake.last.jsonBody['id'], 'r1');
      expect(fake.last.jsonBody['step'], 'retell');
      expect(fake.last.jsonBody['duration_ms'], 31000);

      final saved = await days.saveRecall('W01D1', const [
        RecallItem(step: StepKey.tedRecall, refId: 's1', result: RecallResult.close),
      ]);
      expect(saved, 1);
      expect(sig(fake.last), 'PUT /workout/days/W01D1/recall');
      expect(fake.last.jsonBody, {
        'items': [
          {'step': 'ted_recall', 'ref_id': 's1', 'set_no': 1, 'result': 'close'},
        ],
      });

      final j = await days.saveJournal('W01D1', const JournalInput(bodyEn: 'Hi. I am Jisu. I like tea.'));
      expect(j.sentenceCount, 3);
      expect(sig(fake.last), 'PUT /workout/days/W01D1/journal');
      expect(fake.last.jsonBody['body_en'], 'Hi. I am Jisu. I like tea.');

      final q = await days.createFinalTest('W01D1');
      expect(q.items.single.choices, hasLength(4));
      expect(sig(fake.last), 'POST /workout/days/W01D1/final-test');

      final c = await days.complete('W01D1');
      expect(sig(fake.last), 'POST /workout/days/W01D1/complete');
      expect(fake.last.jsonBody, {'client_local_date': '2026-12-11'});
      expect(c.dayCode, 'W01D1');
      expect(c.streak.current, 2);
      expect(c.nextDayCode, 'W01D2');
      expect(c.completedLocalDate, '2026-12-11');
    });

    test('complete 미완료 → STEP_INCOMPLETE', () async {
      respond = (_) => FakeResponse.error(409, 'STEP_INCOMPLETE');
      await expectLater(
        days.complete('W01D1'),
        throwsA(isA<ServerFailure>().having((f) => f.code, 'code', 'STEP_INCOMPLETE')),
      );
    });
  });

  test('QuizRepository: create / answer / finish', () async {
    respond = (r) => switch (r.path) {
          '/workout/quizzes' => const FakeResponse.json(quizJson),
          '/workout/quizzes/q1/answers' => const FakeResponse.json(
              {'item_id': 'i1', 'is_correct': true, 'correct_index': 0, 'box_before': null, 'box_after': null}),
          _ => const FakeResponse.json({'quiz_id': 'q1', 'total': 1, 'correct': 1, 'score': 100, 'passed': true}),
        };
    final quizzes = QuizRepository(api);
    final q = await quizzes.create(QuizKind.weekly, weekNo: 1);
    expect(fake.last.jsonBody, {'kind': 'weekly', 'week_no': 1});
    await quizzes.create(QuizKind.srs);
    expect(fake.last.jsonBody, {'kind': 'srs'}, reason: 'week_no가 null이면 보내지 않음');
    final a = await quizzes.answer(q.quizId, itemId: 'i1', chosenIndex: 0);
    expect(a.isCorrect, isTrue);
    expect(sig(fake.last), 'POST /workout/quizzes/q1/answers');
    expect(fake.last.jsonBody, {'item_id': 'i1', 'chosen_index': 0});
    final res = await quizzes.finish('q1');
    expect(res.score, 100);
    expect(sig(fake.last), 'POST /workout/quizzes/q1/finish');
  });

  test('WeeklyCheckRepository: PUT + client_local_date', () async {
    respond = (_) => const FakeResponse.json({
          'week_no': 1,
          'day_code': 'W01D6',
          'completed_at': '2026-12-13T10:00:00Z',
          'newly_completed': true,
          'streak': {'current': 6, 'longest': 6},
        });
    final res = await WeeklyCheckRepository(api, localDate: () => '2026-12-13').submit(
      1,
      const WeeklyCheckInput(
        recitationRating: 'smooth',
        roleplayRatings: {'A': 'success', 'B': 'partial'},
        quizId: 'q1',
        canDoResults: {0: true, 1: false},
        nextGoal: '더 크게 말하기',
      ),
    );
    expect(sig(fake.last), 'PUT /workout/weeks/1/weekly-check');
    expect(fake.last.jsonBody['can_do_results'], {'0': true, '1': false});
    expect(fake.last.jsonBody['client_local_date'], '2026-12-13');
    expect(res.dayCode, 'W01D6');
    expect(res.streak.current, 6);
  });

  test('주간 점검 조건 미충족 → CHECK_INCOMPLETE', () async {
    respond = (_) => FakeResponse.error(409, 'CHECK_INCOMPLETE', '롤플레이 A 녹음이 없어요');
    await expectLater(
      WeeklyCheckRepository(api).submit(
        1,
        const WeeklyCheckInput(
          recitationRating: 'smooth',
          roleplayRatings: {'A': 'success', 'B': 'success'},
          quizId: 'q1',
          canDoResults: {0: true},
        ),
      ),
      throwsA(isA<ServerFailure>().having((f) => f.code, 'code', 'CHECK_INCOMPLETE')),
    );
  });

  test('LexemeRepository: 목록 쿼리·상세·mark', () async {
    respond = (r) => switch (r.method) {
          'GET' when r.path == '/workout/lexemes' => const FakeResponse.json({
              'items': [lexemeItemJson],
              'total': 800,
              'page': 1,
              'next_page': 2,
            }),
          'GET' => const FakeResponse.json(lexemeDetailJson),
          _ => const FakeResponse.json({'lexeme_id': 'l1', 'self_mark': 'unknown'}),
        };
    final lex = LexemeRepository(api);
    final page = await lex.list(const LexemeQuery(kind: LexemeKind.word, status: LexemeStatus.learned, q: ' na '));
    expect(page.items.single.text, 'name');
    expect(page.nextPage, 2);
    expect(page.total, 800);
    expect(fake.last.query, {'kind': 'word', 'status': 'learned', 'q': 'na', 'page': 1});

    expect((await lex.detail('l1')).id, 'l1');
    expect(sig(fake.last), 'GET /workout/lexemes/l1');

    expect(await lex.mark('l1', SelfMark.unknown), SelfMark.unknown);
    expect(sig(fake.last), 'PATCH /workout/lexemes/l1/mark');
    expect(fake.last.jsonBody, {'mark': 'unknown'});
  });

  test('StatsRepository: stats / history?page', () async {
    respond = (r) => r.path == '/workout/stats'
        ? const FakeResponse.json(statsJson)
        : const FakeResponse.json({
            'items': [historyItemJson],
            'next_page': null,
          });
    final stats = StatsRepository(api);
    expect((await stats.fetchStats()).learnedWords, 40);
    final h = await stats.fetchHistory(page: 3);
    expect(h.hasMore, isFalse);
    expect(sig(fake.last), 'GET /workout/history');
    expect(fake.last.query, {'page': 3});
  });

  test('401 → UnauthorizedFailure', () async {
    respond = (_) => FakeResponse.error(401, 'UNAUTHORIZED');
    await expectLater(HomeRepository(api).fetch(), throwsA(isA<UnauthorizedFailure>()));
  });
}
