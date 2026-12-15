import 'dart:async';

import 'package:factory_core/factory_core.dart';
import 'package:factory_data/factory_data.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workout/src/auth/auth_pages.dart';
import 'package:workout/src/curriculum/curriculum_pages.dart';
import 'package:workout/src/data/data.dart';
import 'package:workout/src/home/home_page.dart';
import 'package:workout/src/profile/profile_pages.dart';
import 'package:workout/src/records/records_page.dart';
import 'package:workout/src/session/session_pages.dart';
import 'package:workout/src/steps/stage3_steps.dart';
import 'package:workout/src/words/words_pages.dart';
import 'package:workout/src/session/step_session.dart';

import 'helpers.dart';

HomeSummary _home({int stepsDone = 6, String type = 'study'}) => HomeSummary.fromJson({
      'nickname': '민수',
      'onboarded': true,
      'current_day': {
        'code': 'W01D1',
        'week_no': 1,
        'day_no': 1,
        'type': type,
        'is_ready': true,
        'unit_title': '인사·자기소개',
        'phase_code': 'P1',
      },
      'week_checks': [
        for (var i = 0; i < 7; i++) {'date': '2026-12-0${7 + i}', 'done': i < 2},
      ],
      'streak': {'current': 2, 'longest': 5},
      'today': {
        'day_code': 'W01D1',
        'steps_done': stepsDone,
        'steps_total': 14,
        'next_step': 'retell',
        'stages': [
          {'stage': 1, 'done': 5, 'total': 5},
          {'stage': 2, 'done': 1, 'total': 5},
          {'stage': 3, 'done': 0, 'total': 4},
        ],
      },
      'review_due_count': 3,
      'ted': {'title': 'Try Something New for 30 Days', 'speaker': 'Matt Cutts', 'youtube_id': null},
      'today_words': [
        {'id': 'l1', 'text': 'name', 'meaning_ko': '이름'},
      ],
      'last_test': {'day_code': 'W00D5', 'score': 85, 'passed': true},
      'dialogue': {'week_no': 1, 'learned_lines': 6, 'total_lines': 12},
    });

void main() {
  testWidgets('홈: 이어서 하기 (6/14), 다음 스텝, 스트릭, 복습 카드', (tester) async {
    await pumpPage(tester, const HomePage(), overrides: [
      homeProvider.overrideWith((ref) async => _home()),
    ]);
    expect(find.text('Week 1 · Day 1'), findsOneWidget);
    expect(find.text('이어서 하기 (6/14)'), findsOneWidget);
    expect(find.text('다음: S7 내 말로 재구성'), findsOneWidget);
    expect(find.text('🔥 2일'), findsOneWidget);
    expect(find.text('복습할 단어 3개'), findsOneWidget);
    expect(find.text('외운 줄 6/12줄\nDay 5 완성까지 4일'), findsOneWidget);
  });

  testWidgets('홈: 모든 Day를 마치면(현재 Day 없음) 수료 안내와 수료 화면 버튼', (tester) async {
    final done = _home().toJson()
      ..['current_day'] = null
      ..['today'] = null;
    await pumpPage(tester, const HomePage(), overrides: [
      homeProvider.overrideWith((ref) async => HomeSummary.fromJson(done)),
    ]);
    expect(find.text('진행할 Day가 없어요. 커리큘럼을 확인해 주세요.'), findsNothing);
    expect(find.byKey(const ValueKey('home-graduation')), findsOneWidget);
  });

  testWidgets('홈: Day 6이면 주간 말하기 점검 시작', (tester) async {
    await pumpPage(tester, const HomePage(), overrides: [
      homeProvider.overrideWith((ref) async => _home(type: 'weekly_check')),
    ]);
    expect(find.text('주간 말하기 점검 시작'), findsOneWidget);
  });

  testWidgets('홈: 로딩 상태', (tester) async {
    await pumpPage(tester, const HomePage(), overrides: [
      homeProvider.overrideWith((ref) => never<HomeSummary>()),
    ]);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('홈: 에러 상태와 다시 시도', (tester) async {
    await pumpPage(tester, const HomePage(), overrides: [
      homeProvider.overrideWith((ref) async => throw const NetworkFailure()),
    ]);
    expect(find.text('인터넷 연결을 확인해 주세요.'), findsOneWidget);
    expect(find.text('다시 시도'), findsOneWidget);
  });

  testWidgets('커리큘럼: 칩 필터와 주차 카드·배지', (tester) async {
    await pumpPage(tester, const CurriculumPage(), overrides: [
      curriculumProvider.overrideWith((ref) async => Curriculum.fromJson({
            'current_week_no': 1,
            'phases': [
              {
                'code': 'P1',
                'title': '생존 회화 기초',
                'target_level': 'A1→A2',
                'can_do': ['자기소개'],
                'week_from': 1,
                'week_to': 8,
                'weeks': [
                  {'week_no': 1, 'unit_title': '인사·자기소개', 'status': 'in_progress', 'progress_pct': 20, 'assessment': 'none', 'is_ready': true},
                  {'week_no': 4, 'unit_title': '좋아하는 것·취미', 'status': 'locked', 'progress_pct': 0, 'assessment': 'monthly', 'is_ready': false},
                ],
              },
              {
                'code': 'P2',
                'title': '생활 회화 확장',
                'can_do': [],
                'week_from': 9,
                'week_to': 16,
                'weeks': [
                  {'week_no': 9, 'unit_title': '카페·식당 주문', 'status': 'locked', 'progress_pct': 0, 'assessment': 'none'},
                ],
              },
            ],
          })),
    ]);
    expect(find.text('Week 1 · 인사·자기소개'), findsOneWidget);
    expect(find.text('★ 월간 평가'), findsOneWidget);
    expect(find.text('준비 중'), findsOneWidget);
    expect(find.text('Week 9 · 카페·식당 주문'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'P1 생존 회화 기초'));
    await tester.pump();
    expect(find.text('Week 9 · 카페·식당 주문'), findsNothing);
  });

  testWidgets('L00 하루 세션: 3단계, 순서 잠금, 다음 스텝 버튼', (tester) async {
    await pumpPage(tester, const DaySessionPage(dayCode: 'W01D1'), overrides: [
      dayContentProvider('W01D1').overrideWith((ref) async => DayContent.fromJson(dayJson(steps: {
            'word_sound': {'completed_at': '2026-12-11T01:00:00Z', 'state': {}, 'locked': false},
            'example_speak': {'state': {}, 'locked': false},
          }))),
      dayRepositoryProvider.overrideWithValue(_NoopDayRepo()),
    ]);
    expect(find.text('Week 1 · Day 1 · 인사·자기소개'), findsOneWidget);
    expect(find.text('1단계 · 듣기·모방·암기'), findsOneWidget);
    expect(find.text('3단계 · 과잉학습·점검'), findsOneWidget);
    expect(find.text('다음 스텝 시작 · S2 예문 말하기'), findsOneWidget);
    expect(find.text('1/14'), findsOneWidget);
    // 1단계는 펼쳐져 있고 S3는 잠김
    expect(find.byIcon(Icons.lock_outline), findsWidgets);
  });

  testWidgets('L00: 잠긴 Day면 안내', (tester) async {
    await pumpPage(tester, const DaySessionPage(dayCode: 'W01D3'), overrides: [
      dayContentProvider('W01D3').overrideWith(
        (ref) async => throw const ServerFailure('잠김', statusCode: 403, code: 'DAY_LOCKED'),
      ),
    ]);
    expect(find.text('아직 열리지 않은 Day예요'), findsOneWidget);
  });

  testWidgets('StepScaffold: 로딩 뒤 스텝 화면 State가 한 번만 만들어진다', (tester) async {
    var inits = 0;
    await pumpPage(
      tester,
      StepScaffold(
        dayCode: 'W01D1',
        step: StepKey.wordSound,
        builder: (_, s) => _InitProbe(onInit: () => inits++),
      ),
      overrides: [
        dayContentProvider('W01D1').overrideWith((ref) async => DayContent.fromJson(dayJson())),
      ],
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('probe'), findsOneWidget);
    expect(inits, 1); // 예전엔 AsyncView → body로 옮겨지며 2번(S14에서 막 만든 퀴즈가 사라짐)
  });

  testWidgets('S14 시작 화면: 문항 수·통과 기준, CTA는 응시 전 꺼짐', (tester) async {
    await pumpPage(
      tester,
      StepScaffold(dayCode: 'W01D1', step: StepKey.finalTest, builder: (_, s) => FinalTestStep(session: s)),
      overrides: [
        dayContentProvider('W01D1').overrideWith((ref) async => DayContent.fromJson(dayJson(steps: {
              for (final s in StepKey.values.take(13)) s.wire: {'completed_at': '2026-12-11T01:00:00Z', 'locked': false},
              'final_test': {'locked': false},
            }))),
      ],
    );
    await tester.pump();
    expect(find.text('오늘 범위 종합 테스트'), findsOneWidget);
    // 서버 출제 규칙과 같게: 단어 2 + 패턴 1 + 대화 응답 1 (TED 구간 없음)
    expect(find.textContaining('문항 4개 (단어 2 · 패턴 1 · 대화 1)'), findsOneWidget);
    final cta = tester.widget<FilledButton>(find.byKey(const ValueKey('next-step')));
    expect(cta.onPressed, isNull);
    expect(find.text('세션 마치기'), findsOneWidget);
  });

  testWidgets('L15 세션 완료: 스트릭 숫자를 보여 준다', (tester) async {
    await pumpPage(
      tester,
      const SessionCompletePage(
        dayCode: 'W01D1',
        result: DayCompleteResult(dayCode: 'W01D1', streak: Streak(current: 3, longest: 5)),
      ),
      overrides: [
        dayContentProvider('W01D1').overrideWith((ref) async => DayContent.fromJson(dayJson())),
        homeProvider.overrideWith((ref) => Completer<HomeSummary>().future),
      ],
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('🔥 3일 연속'), findsOneWidget); // 예전엔 "Instance of 'Streak'일 연속"
  });

  testWidgets('S12 패턴 과잉훈련: [말했어요]로 카운트, 큐 순환', (tester) async {
    await pumpPage(
      tester,
      StepScaffold(dayCode: 'W01D1', step: StepKey.patternOverlearn, builder: (_, s) => PatternOverlearnStep(session: s)),
      overrides: [
        dayContentProvider('W01D1').overrideWith((ref) async => DayContent.fromJson(dayJson(steps: {
              for (final s in StepKey.values.take(11)) s.wire: {'completed_at': '2026-12-11T01:00:00Z', 'locked': false},
              'pattern_overlearn': {'locked': false},
            }))),
        dayRepositoryProvider.overrideWithValue(_NoopDayRepo()),
      ],
    );
    await tester.pump();
    expect(find.text('0 / 20'), findsOneWidget);
    expect(find.text('+ Tom'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('said-it')));
    await tester.pump();
    expect(find.text('1 / 20'), findsOneWidget);
    expect(find.text('의문문'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('said-it')));
    await tester.pump();
    expect(find.text('부정문'), findsOneWidget);
  });

  testWidgets('로그인: 실패하면 안내 문구', (tester) async {
    await pumpPage(tester, const LoginPage(), defaultAuth: false, overrides: [
      authControllerProvider.overrideWith(_FailingAuth.new),
    ]);
    await tester.enterText(find.byKey(const ValueKey('login-email')), 'me@example.com');
    await tester.enterText(find.byKey(const ValueKey('login-password')), 'wrong1234');
    await tester.pump();
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(find.text('이메일 또는 비밀번호가 올바르지 않습니다'), findsOneWidget);
  });

  testWidgets('회원가입: 규칙에 맞아야 가입 버튼이 켜진다', (tester) async {
    await pumpPage(tester, const SignUpPage(), defaultAuth: false, overrides: [
      authControllerProvider.overrideWith(() => FakeAuth(null)),
    ]);
    FilledButton cta() => tester.widget<FilledButton>(find.byType(FilledButton));
    await tester.enterText(find.byKey(const ValueKey('signup-email')), 'me@example.com');
    await tester.enterText(find.byKey(const ValueKey('signup-password')), 'short');
    await tester.pump();
    expect(find.text('8자 이상 입력해 주세요'), findsOneWidget);
    expect(cta().onPressed, isNull);
    await tester.enterText(find.byKey(const ValueKey('signup-password')), 'abcd1234');
    await tester.enterText(find.byKey(const ValueKey('signup-password2')), 'abcd1234');
    await tester.pump();
    expect(cta().onPressed, isNull); // 동의 전
    await tester.tap(find.byKey(const ValueKey('signup-agree')));
    await tester.pump();
    expect(cta().onPressed, isNotNull);
  });

  testWidgets('프로필: 계정 삭제는 이메일을 다시 입력해야 진행된다', (tester) async {
    var deleted = 0;
    await pumpPage(tester, const ProfilePage(), overrides: [
      homeProvider.overrideWith((ref) async => _home()),
      workoutAccountServiceProvider.overrideWithValue(WorkoutAccountService(
        currentUserId: () => 'u1',
        deleteRemoteAccount: () async => deleted++,
        recordings: InMemoryRecordingStore(),
      )),
    ]);
    expect(find.text('개인정보처리방침'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('delete-account')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('type-confirm-field')), 'other@example.com');
    await tester.pump();
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, '영구 삭제')).onPressed, isNull);
    await tester.enterText(find.byKey(const ValueKey('type-confirm-field')), 'me@example.com');
    await tester.pump();
    await tester.tap(find.text('영구 삭제'));
    await tester.pumpAndSettle();
    expect(deleted, 1);
  });

  test('단어장: 표현 탭에는 단계 칩이 없다', () {
    expect(WordFilter.optionsFor(LexemeKind.word), contains(WordFilter.level1));
    expect(WordFilter.optionsFor(LexemeKind.expression).where((f) => f.isLevel), isEmpty);
    expect(WordFilter.optionsFor(LexemeKind.expression), contains(WordFilter.mastered));
  });

  testWidgets('기록: 지표 카드와 지난 기록', (tester) async {
    await pumpPage(tester, const RecordsPage(), overrides: [
      statsProvider.overrideWith((ref) async => WorkoutStats.fromJson({
            'streak_current': 3,
            'streak_longest': 7,
            'total_active_sec': 7200,
            'total_speaking_sec': 600,
            'mastered_words': 12,
            'learned_words': 30,
            'mastered_expressions': 4,
            'learned_expressions': 9,
            'total_words': 800,
            'total_expressions': 480,
            'overlearn_total': 180,
            'test_avg': 86.0,
            'test_pass_rate': 0.75,
            'completed_dates': ['2026-12-10'],
            'recent_tests': [
              {'day_code': 'W01D1', 'score': 90},
            ],
            'speaking_count': 5,
            'can_do_by_phase': [
              {'phase_code': 'P1', 'title': '생존 회화', 'achieved': 3, 'total': 20, 'weeks_checked': 2, 'weeks_total': 8},
            ],
          })),
      historyProvider.overrideWith(_FakeHistory.new),
      assessmentListProvider.overrideWith((ref) async => AssessmentList.fromJson({
            'items': [
              {'week_no': 8, 'day_code': 'W08D6', 'kind': 'monthly', 'rubric_avg': '2.75', 'avg_answer_sec': '40',
               'rubric': {'fluency': 3, 'accuracy': 3, 'pronunciation': 3, 'interaction': 2}},
              {'week_no': 4, 'day_code': 'W04D6', 'kind': 'monthly', 'rubric_avg': '2.25', 'avg_answer_sec': '30',
               'rubric': {'fluency': 2, 'accuracy': 2, 'pronunciation': 3, 'interaction': 2}},
            ],
          })),
    ]);
    expect(find.text('3일'), findsOneWidget);
    expect(find.text('12/800'), findsOneWidget);
    // 단어와 표현은 따로 센다
    expect(find.text('4/480'), findsOneWidget);
    expect(find.text('배운 표현 9개'), findsOneWidget);
    // Can-do 현황(페이즈별)과 테스트 추이 라벨
    final scrollable = find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.byKey(const ValueKey('cando-P1')), 300, scrollable: scrollable);
    expect(find.text('P1 생존 회화'), findsOneWidget);
    expect(find.text('3/20'), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('records-test-trend')), 300, scrollable: scrollable);
    expect(find.textContaining('최근 1 Day'), findsOneWidget);
    // 말하기 성장: 루브릭 추이 꺾은선(회차 순서대로) + 처음→마지막 요약
    await tester.scrollUntilVisible(find.byKey(const ValueKey('rubric-trend')), 300, scrollable: scrollable);
    expect(find.text('평가 2회 · 회차별 상세와 답변 비교 재생'), findsOneWidget);
    expect(find.text('W4'), findsOneWidget);
    expect(find.text('W8'), findsOneWidget);
    expect(find.text('루브릭 평균(1–4점) 2.25 → 2.75 · 평균 답변 35초'), findsOneWidget);
    // 지난 기록은 지표 카드·달력 아래라 스크롤해야 만들어진다
    await tester.scrollUntilVisible(find.text('Week 1 · Day 1 · 인사·자기소개'), 300, scrollable: scrollable);
    expect(find.text('Week 1 · Day 1 · 인사·자기소개'), findsOneWidget);
  });
}

class _FailingAuth extends AuthController {
  @override
  Future<AuthUser?> build() async => null;

  @override
  Future<void> signIn({required String email, required String password}) async {
    state = AsyncError(const UnauthorizedFailure(), StackTrace.empty);
  }
}

class _FakeHistory extends HistoryController {
  @override
  Future<PagedResult<HistoryItem>> build() async => PagedResult(
        items: [
          HistoryItem.fromJson({
            'day_code': 'W01D1',
            'week_no': 1,
            'day_no': 1,
            'type': 'study',
            'unit_title': '인사·자기소개',
            'completed_local_date': '2026-12-10',
            'active_sec': 6000,
            'test_score': 90,
            'journal_first_line': 'My name is Minsu.',
          }),
        ],
      );
}

class _NoopDayRepo implements DayRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(invocation.memberName.toString());

  @override
  Future<DayStartResult> start(String code) => Future.error(const NetworkFailure());

  @override
  Future<StepSaveResult> saveStep(String code, StepKey step, {required Map<String, dynamic> state, int activeSecDelta = 0}) async =>
      StepSaveResult(step: step, completed: false, state: state);
}

class _InitProbe extends StatefulWidget {
  const _InitProbe({required this.onInit});
  final VoidCallback onInit;
  @override
  State<_InitProbe> createState() => _InitProbeState();
}

class _InitProbeState extends State<_InitProbe> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) => const Text('probe');
}
