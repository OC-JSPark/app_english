import 'package:factory_data/factory_data.dart';
import 'package:factory_data/testing.dart';
import 'package:factory_ui/factory_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workout/src/assessment/assessment_page.dart';
import 'package:workout/src/data/data.dart';
import 'package:workout/src/words/quiz_runner.dart';

import 'helpers.dart';

/// F22 월간·최종 평가 + 퀴즈 오답 다시 보기(정답은 퀴즈를 끝낸 뒤에만)

const _q1 = {
  'id': 'q-a1', 'seq': 1, 'code': 'iq_anchor_01', 'kind': 'anchor',
  'text_en': 'Can you tell me about yourself?', 'text_ko': '자기소개', 'answer_sec': 25.0,
  'previous_day_code': null,
};

Map<String, dynamic> _assessment({String status = 'in_progress', bool finished = false}) => {
      'week_no': 4,
      'day_code': 'W04D6',
      'unit_title': '취미',
      'kind': 'monthly',
      'phase_code': 'P1',
      'threshold': '2.0',
      'status': status,
      'day_completed': status == 'done',
      'started_at': '2026-12-14T00:00:00Z',
      'completed_at': status == 'done' ? '2026-12-14T01:00:00Z' : null,
      'questions': [
        _q1,
        {..._q1, 'id': 'q-p1', 'seq': 2, 'kind': 'phase', 'answer_sec': 12.0},
      ],
      'quiz': {'quiz_id': 'mq', 'total': 3, 'answered': 1, 'finished': finished, 'correct': null, 'score': null},
      'quiz_items': [
        for (final id in ['i1', 'i2', 'i3'])
          {'id': id, 'seq': 1, 'item_type': 'lexeme', 'qtype': 'meaning', 'ref_id': 'l', 'prompt': 'p',
           'prompt_ko': null, 'audio_text': null, 'choices': ['a', 'b', 'c', 'd']},
      ],
      'answered_item_ids': ['i1'],
      'benchmark': {'segment_id': 's1', 'seq': 1, 'start_ms': 0, 'end_ms': 4000, 'hint_ko': '기준 뜻',
                    'talk_title': 'Talk', 'speaker': 'Matt', 'youtube_id': null},
      'recorded': {'recitation': true, 'roleplay_a': false, 'roleplay_b': true, 'benchmark': false},
      'result': status == 'done'
          ? {'recitation_rating': 'smooth', 'roleplay_ratings': {'A': 'success', 'B': 'partial'},
             'rubric': {'fluency': 1, 'accuracy': 2, 'pronunciation': 1, 'interaction': 2},
             'rubric_avg': '1.50', 'threshold': '2.0', 'meets_threshold': false, 'avg_answer_sec': '30.0',
             'benchmark_recorded': true, 'went_well': '끝까지', 'to_change': null, 'next_goal': null}
          : null,
      'previous': null,
    };

const _review = {
  'quiz_id': 'q1',
  'kind': 'daily_final',
  'total': 2,
  'correct': 1,
  'score': 50,
  'items': [
    {'item_id': 'i1', 'seq': 1, 'item_type': 'lexeme', 'qtype': 'meaning', 'ref_id': 'l1', 'prompt': 'name',
     'prompt_ko': null, 'audio_text': null, 'choices': ['이름', '나이', '집', '일'], 'chosen_index': 1,
     'is_correct': false, 'correct_index': 0, 'correct_text': '이름', 'explanation': 'name — 이름'},
    {'item_id': 'i2', 'seq': 2, 'item_type': 'lexeme', 'qtype': 'listen', 'ref_id': 'l2', 'prompt': '듣기',
     'prompt_ko': null, 'audio_text': 'meet', 'choices': ['meet', 'nice', 'name', 'job'], 'chosen_index': 0,
     'is_correct': true, 'correct_index': 0, 'correct_text': 'meet', 'explanation': null},
  ],
};

void main() {
  group('모델', () {
    test('답 채점: 답한 문항의 정답 위치', () {
      final a = QuizAnswerResult.fromJson({'item_id': 'i1', 'is_correct': false, 'correct_index': 2});
      expect(a.correctIndex, 2);
      expect(a.isCorrect, isFalse);
    });

    test('QuizReview: 틀린 문항만 골라낸다', () {
      final r = QuizReview.fromJson(_review);
      expect(r.wrong.map((w) => w.itemId), ['i1']);
      expect(r.wrong.single.chosenText, '나이');
      expect(r.wrong.single.correctText, '이름');
    });

    test('AssessmentDetail: 이어 풀 문항과 답변 여부', () {
      final a = AssessmentDetail.fromJson(_assessment());
      expect(a.threshold, 2.0);
      expect(a.questions.map((q) => q.answered), [true, false]);
      expect(a.remainingQuiz!.items.map((i) => i.id), ['i2', 'i3']);
      expect(a.remainingQuiz!.kind, QuizKind.monthly);
      final done = AssessmentDetail.fromJson(_assessment(status: 'done', finished: true));
      expect(done.remainingQuiz, isNull);
      expect(done.result!.rubric['fluency'], 1);
      expect(done.result!.meetsThreshold, isFalse);
    });
  });

  test('AssessmentRepository / QuizRepository.review 경로', () async {
    final fake = FakeHttpAdapter((r) => switch (r.path) {
          '/workout/assessments' => const FakeResponse.json({'items': [], 'graduated_at': null, 'review_recommended': false}),
          '/workout/quizzes/q1/review' => const FakeResponse.json(_review),
          _ when r.method == 'PUT' => const FakeResponse.json({
              'week_no': 4, 'day_code': 'W04D6', 'kind': 'monthly', 'completed_at': '2026-12-14T00:00:00Z',
              'newly_completed': true, 'rubric_avg': 2.5, 'threshold': 2.0, 'meets_threshold': true,
              'avg_answer_sec': 30.0, 'graduated': false, 'streak': {'current': 1, 'longest': 1}}),
          _ => FakeResponse.json(_assessment()),
        });
    final api = ApiClient(fakeDio(fake), retryDelays: const []);
    final repo = AssessmentRepository(api, localDate: () => '2026-12-14');
    expect((await repo.fetch(4)).weekNo, 4);
    await repo.start(4);
    final res = await repo.submit(
      4,
      const AssessmentInput(
        recitationRating: 'smooth',
        roleplayRatings: {'A': 'success', 'B': 'success'},
        rubric: {'fluency': 2, 'accuracy': 3, 'pronunciation': 2, 'interaction': 3},
      ),
    );
    expect(res.meetsThreshold, isTrue);
    expect(fake.last.jsonBody['client_local_date'], '2026-12-14');
    expect(fake.last.jsonBody['rubric'], {'fluency': 2, 'accuracy': 3, 'pronunciation': 2, 'interaction': 3});
    await repo.list();
    expect((await QuizRepository(api).review('q1')).score, 50);
    expect(fake.requests.map((r) => '${r.method} ${r.path}'), [
      'GET /workout/weeks/4/assessment',
      'POST /workout/weeks/4/assessment',
      'PUT /workout/weeks/4/assessment',
      'GET /workout/assessments',
      'GET /workout/quizzes/q1/review',
    ]);
  });

  testWidgets('오답 목록: 누르기 전에는 정답이 안 보이고, 누르면 정답·해설이 보인다', (tester) async {
    await pumpPage(
      tester,
      const Scaffold(body: SingleChildScrollView(child: QuizWrongList(quizId: 'q1'))),
      overrides: [quizReviewProvider('q1').overrideWith((ref) async => QuizReview.fromJson(_review))],
    );
    await tester.pumpAndSettle();
    expect(find.text('name'), findsOneWidget);
    expect(find.text('듣기'), findsNothing, reason: '맞힌 문항은 목록에 없다');
    expect(find.text('내 답: 나이'), findsOneWidget);
    expect(find.text('정답: 이름'), findsNothing);
    // 펼침 표시는 체크박스가 아니라 '정답 보기' + 아래 화살표
    expect(find.byIcon(Icons.check_box_outline_blank), findsNothing);
    expect(find.byIcon(Icons.expand_more), findsOneWidget);
    await tester.tap(find.text('정답 보기'));
    await tester.pump();
    expect(find.text('정답: 이름'), findsOneWidget);
    expect(find.text('name — 이름'), findsOneWidget);
    await tester.tap(find.text('정답 숨기기'));
    await tester.pump();
    expect(find.text('정답: 이름'), findsNothing);
  });

  testWidgets('평가 시작 전: 안내와 [평가 시작]', (tester) async {
    await pumpPage(tester, const AssessmentPage(weekNo: 4), overrides: [
      assessmentProvider(4).overrideWith((ref) async => AssessmentDetail.fromJson(
            {..._assessment(status: 'not_started'), 'questions': [], 'quiz': null, 'quiz_items': []})),
    ]);
    await tester.pump();
    expect(find.text('월간 말하기 평가'), findsOneWidget);
    expect(find.byKey(const ValueKey('assessment-start')), findsOneWidget);
  });

  testWidgets('인터뷰 단계가 레이아웃 예외 없이 그려진다(다음 질문 버튼이 Row 안)', (tester) async {
    await pumpPage(tester, const AssessmentPage(weekNo: 4), overrides: [
      assessmentProvider(4).overrideWith((ref) async => AssessmentDetail.fromJson({
            ..._assessment(finished: true),
            'recorded': {'recitation': true, 'roleplay_a': true, 'roleplay_b': true, 'benchmark': false},
          })),
      quizReviewProvider('mq').overrideWith((ref) async => QuizReview.fromJson(_review)),
    ]);
    await tester.pump();
    Future<void> tapText(String t) async {
      final f = find.text(t).first;
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tapText('막힘 없음');
    await tapText('성공'); // 나 = B
    await tapText('나 = A');
    await tapText('성공');
    final cta = find.byKey(const ValueKey('assessment-cta'));
    await tester.tap(cta); // ① → ②
    await tester.pumpAndSettle();
    await tester.tap(cta); // ② (퀴즈 끝남) → ③
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull); // 예전엔 'BoxConstraints forces an infinite width'로 화면이 멈췄다
    expect(find.text('3. 모의 인터뷰'), findsOneWidget);
    expect(find.byKey(const ValueKey('iq-next')), findsOneWidget);
  });

  testWidgets('완료한 평가: 결과(기준 미달 → 복습 추천)', (tester) async {
    await pumpPage(tester, const AssessmentPage(weekNo: 4), overrides: [
      assessmentProvider(4).overrideWith((ref) async => AssessmentDetail.fromJson(_assessment(status: 'done', finished: true))),
      assessmentListProvider.overrideWith((ref) async => const AssessmentList()),
      quizReviewProvider('mq').overrideWith((ref) async => QuizReview.fromJson(_review)),
    ]);
    await tester.pump();
    expect(find.text('1.50'), findsOneWidget);
    expect(find.textContaining('기준 미달'), findsOneWidget);
    expect(find.textContaining('복습 추천'), findsOneWidget);
  });

  testWidgets('M02 수료 화면: 24주 요약, 1차 vs 최종 루브릭 막대, 페이즈별 Can-do', (tester) async {
    final finalDone = {
      ..._assessment(status: 'done', finished: true),
      'week_no': 24,
      'day_code': 'W24D6',
      'kind': 'final',
      'phase_code': 'P3',
    };
    (finalDone['result']! as Map<String, dynamic>)['rubric'] = {'fluency': 3, 'accuracy': 3, 'pronunciation': 4, 'interaction': 3};
    (finalDone['result']! as Map<String, dynamic>)['rubric_avg'] = '3.25';
    (finalDone['result']! as Map<String, dynamic>)['meets_threshold'] = true;
    await pumpPage(tester, const AssessmentPage(weekNo: 24), overrides: [
      assessmentProvider(24).overrideWith((ref) async => AssessmentDetail.fromJson(finalDone)),
      assessmentListProvider.overrideWith((ref) async => AssessmentList.fromJson({
            'graduated_at': '2026-12-14T01:00:00Z',
            'items': [
              {'week_no': 4, 'day_code': 'W04D6', 'kind': 'monthly', 'rubric_avg': '1.75',
               'completed_at': '2026-07-01T00:00:00Z',
               'rubric': {'fluency': 1, 'accuracy': 2, 'pronunciation': 2, 'interaction': 2}},
              {'week_no': 24, 'day_code': 'W24D6', 'kind': 'final', 'rubric_avg': '3.25',
               'completed_at': '2026-12-14T01:00:00Z',
               'rubric': {'fluency': 3, 'accuracy': 3, 'pronunciation': 4, 'interaction': 3}},
            ],
          })),
      statsProvider.overrideWith((ref) async => WorkoutStats.fromJson({
            'streak_current': 0, 'streak_longest': 30, 'total_active_sec': 360000, 'total_speaking_sec': 36000,
            'mastered_words': 700, 'learned_words': 800, 'total_words': 800, 'overlearn_total': 3000,
            'dialogues_memorized': 24, 'completed_days': 144, 'completed_dates': ['2026-12-10', '2026-12-11'],
            'recent_tests': [], 'speaking_count': 950,
            'can_do_by_phase': [
              {'phase_code': 'P1', 'title': '생존', 'achieved': 20, 'total': 20, 'weeks_checked': 8, 'weeks_total': 8},
              {'phase_code': 'P2', 'title': '일상', 'achieved': 15, 'total': 20, 'weeks_checked': 8, 'weeks_total': 8},
            ],
          })),
      quizReviewProvider('mq').overrideWith((ref) async => QuizReview.fromJson(_review)),
    ]);
    await tester.pump();
    expect(find.text('24주 과정 수료!'), findsOneWidget);
    expect(find.byKey(const ValueKey('graduation-stats')), findsOneWidget);
    expect(find.text('2일'), findsOneWidget); // 학습한 날 = 완료 날짜 수
    expect(find.text('녹음 950회'), findsOneWidget);
    expect(find.text('24개'), findsOneWidget); // 외운 대화문
    final compare = find.byKey(const ValueKey('graduation-rubric-compare'));
    await tester.scrollUntilVisible(compare, 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('1차(Week 4) vs 최종'), findsOneWidget);
    final chart = tester.widget<PairedBarChart>(find.byType(PairedBarChart));
    expect(chart.labels, ['유창성', '정확성', '발음·억양', '내용·상호작용']);
    expect(chart.before, [1, 2, 2, 2]);
    expect(chart.after, [3, 3, 4, 3]);
    expect(find.text('1차 (W4)'), findsOneWidget); // 범례
    expect(find.text('루브릭 평균 1.75 → 3.25'), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('cando-P2')), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('15/20'), findsOneWidget);
  });

  testWidgets('퀴즈 진행: 틀리면 바로 정답 표시(PRD S31), 다음 문항에서는 다시 숨김', (tester) async {
    final fake = FakeHttpAdapter((r) => const FakeResponse.json(
        {'item_id': 'i1', 'is_correct': false, 'correct_index': 0, 'box_before': null, 'box_after': null}));
    final api = ApiClient(fakeDio(fake), retryDelays: const []);
    final quiz = Quiz.fromJson({
      'quiz_id': 'q1',
      'kind': 'srs',
      'total': 2,
      'items': [
        for (final id in ['i1', 'i2'])
          {'id': id, 'seq': 1, 'item_type': 'lexeme', 'qtype': 'meaning', 'ref_id': 'l', 'prompt': 'p-$id',
           'prompt_ko': null, 'audio_text': null, 'choices': ['이름', '나이', '집', '일']},
      ],
    });
    await pumpPage(
      tester,
      Scaffold(body: QuizRunner(quiz: quiz, onFinished: (_) {})),
      overrides: [quizRepositoryProvider.overrideWithValue(QuizRepository(api))],
    );
    expect(find.byKey(const ValueKey('quiz-correct-answer')), findsNothing);
    await tester.tap(find.text('나이'));
    await tester.pumpAndSettle();
    expect(fake.last.jsonBody, {'item_id': 'i1', 'chosen_index': 1});
    expect(find.text('정답: 이름'), findsOneWidget);
    await tester.tap(find.text('다음'));
    await tester.pumpAndSettle();
    expect(find.text('p-i2'), findsOneWidget);
    expect(find.byKey(const ValueKey('quiz-correct-answer')), findsNothing);
  });
}
