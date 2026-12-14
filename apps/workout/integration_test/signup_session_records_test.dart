// 통합 테스트 초안: 회원가입 → 온보딩 → 홈 → 오늘의 Day 열기 → (14스텝은 API로 채움) → 기록 탭 확인 → 계정 삭제.
//
// ⚠️ 에뮬레이터 + 실행 중인 로컬 API 서버(8080) + 시드가 적재된 DB가 필요하다. `flutter test`(test/)에는 포함되지 않는다.
//
// 실행(코디네이터가 사용자 확인 후):
//   cd apps/workout
//   flutter test integration_test/signup_session_records_test.dart -d emulator-5554 --dart-define-from-file=.env
//
// 실행 전 필요한 것(화면 담당 요청 사항):
//   1) apps/workout/pubspec.yaml dev_dependencies에 `integration_test: {sdk: flutter}` 추가
//   2) 아래 `_ensureBinding()`을 `IntegrationTestWidgetsFlutterBinding.ensureInitialized()`로 교체
//      (지금은 의존성이 없어 flutter_test 바인딩으로 컴파일만 맞춰 둠. 이 바인딩은 실제 HTTP를 막으므로 기기 실행 전에 꼭 교체)
//
// 마이크·TTS·YouTube가 필요한 14스텝 화면 조작은 에뮬레이터에서 불안정하므로,
// 스텝 저장은 앱이 쓰는 것과 같은 ApiClient(토큰 자동 첨부)로 서버 완료 조건을 채운다.
// 화면 쪽은 진입·표시(홈 CTA, Day 화면, 기록 탭, 계정 삭제)만 확인한다.

import 'dart:math';

import 'package:factory_data/factory_data.dart';
import 'package:factory_ui/factory_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workout/main.dart' as app;
import 'package:workout/src/app.dart';
import 'package:workout/src/data/data.dart';

const _password = 'password123';
const _timeout = Duration(seconds: 30);

void _ensureBinding() {
  // TODO(화면 담당): integration_test 의존성 추가 후 IntegrationTestWidgetsFlutterBinding.ensureInitialized()로 교체
  TestWidgetsFlutterBinding.ensureInitialized();
}

void main() {
  _ensureBinding();

  testWidgets('회원가입 → 온보딩 → 세션 → 기록 확인 → 계정 삭제', (tester) async {
    final email = 'it-${DateTime.now().millisecondsSinceEpoch}-${Random().nextInt(9999)}@example.com';

    app.main();
    await _pumpUntilAny(tester, [find.byKey(const ValueKey('welcome-signup')), find.text('홈')]);
    await _ensureLoggedOut(tester);

    // ── 1. 회원가입 ────────────────────────────────────────────
    await tester.tap(find.byKey(const ValueKey('welcome-signup')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('signup-email')), email);
    await tester.enterText(find.byKey(const ValueKey('signup-password')), _password);
    await tester.enterText(find.byKey(const ValueKey('signup-password2')), _password);
    await tester.tap(find.byKey(const ValueKey('signup-agree')));
    await tester.pump();
    // TODO(Key 요청): 'signup-submit'
    await tester.tap(find.text('가입하기'));

    // ── 2. 온보딩 (3단계) ──────────────────────────────────────
    await _pumpUntil(tester, find.text('다음'));
    // TODO(Key 요청): 'onboarding-next'
    await tester.tap(find.text('다음'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('다음'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('onboarding-nickname')), 'QA테스터');
    await tester.pump();
    await tester.tap(find.text('학습 시작하기'));

    // ── 3. 홈 → 오늘의 Day 열기 ─────────────────────────────────
    final cta = find.byKey(const ValueKey('home-main-cta'));
    await _pumpUntil(tester, cta);
    expect(find.descendant(of: cta, matching: find.text('오늘 학습 시작')), findsOneWidget);
    await tester.tap(cta);
    await _pumpUntil(tester, find.byKey(const ValueKey('start-next-step')));
    // TODO(Key 요청): Day 화면 루트 'day-page-W01D1' 로 어떤 Day인지까지 확인
    await tester.pageBack();
    await tester.pumpAndSettle();

    // ── 4. 14스텝 + 종합 테스트 + 완료 (앱의 ApiClient로 서버 완료 조건 채우기) ──
    final container = ProviderScope.containerOf(tester.element(find.byType(WorkoutApp)));
    final api = container.read(apiClientProvider);
    await tester.runAsync(() => _playDay(api, 'W01D1'));
    container.invalidate(homeProvider);
    container.invalidate(statsProvider);
    container.invalidate(historyProvider);
    await tester.pumpAndSettle();

    // 홈: 다음 Day로 넘어감
    await _pumpUntil(tester, cta);
    expect(find.descendant(of: cta, matching: find.text('오늘 학습 시작')), findsOneWidget);

    // ── 5. 기록 탭: 지난 기록 + 통계 ─────────────────────────────
    // TODO(Key 요청): 'nav-records', 'nav-profile' (지금은 NavigationDestination 라벨 텍스트로 찾음)
    await tester.tap(find.text('기록').last);
    await _pumpUntil(tester, find.textContaining('Week 1 · Day 1'));
    expect(find.text('아직 기록이 없어요'), findsNothing);
    // TODO(Key 요청): 'stats-streak-current' → 값 '1일' 확인. 지금은 라벨 옆 텍스트로 확인
    expect(find.text('연속 일수'), findsOneWidget);
    expect(find.text('1일'), findsWidgets);

    // ── 6. 계정 삭제 → 웰컴 화면 ─────────────────────────────────
    await tester.tap(find.text('프로필').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('delete-account')), 200);
    await tester.tap(find.byKey(const ValueKey('delete-account')));
    await tester.pumpAndSettle();
    // TODO(Key 요청): 'type-confirm-field', 'type-confirm-ok' (factory_ui showTypeToConfirmDialog)
    await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), email);
    await tester.pump();
    await tester.tap(find.text('영구 삭제'));
    await _pumpUntil(tester, find.byKey(const ValueKey('welcome-signup')));

    // 삭제된 계정으로는 로그인 불가
    await tester.tap(find.byKey(const ValueKey('welcome-login')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('login-email')), email);
    await tester.enterText(find.byKey(const ValueKey('login-password')), _password);
    // TODO(Key 요청): 'login-submit', 'login-error'
    await tester.tap(find.widgetWithText(AppButton, '로그인').last);
    await _pumpUntil(tester, find.textContaining('올바르지 않'));
  });
}

Future<void> _pumpUntil(WidgetTester tester, Finder finder, {Duration timeout = _timeout}) =>
    _pumpUntilAny(tester, [finder], timeout: timeout);

Future<void> _pumpUntilAny(WidgetTester tester, List<Finder> finders, {Duration timeout = _timeout}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 200));
    if (finders.any((f) => f.evaluate().isNotEmpty)) return;
  }
  throw TestFailure('시간 안에 나타나지 않음: $finders');
}

/// 이전 실행에서 로그인이 남아 있으면 로그아웃한다.
Future<void> _ensureLoggedOut(WidgetTester tester) async {
  if (find.byKey(const ValueKey('welcome-signup')).evaluate().isNotEmpty) return;
  await tester.tap(find.text('프로필').last);
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(find.text('로그아웃'), 200);
  await tester.tap(find.text('로그아웃').first);
  await tester.pumpAndSettle();
  await tester.tap(find.text('로그아웃').last); // 확인 대화상자
  await _pumpUntil(tester, find.byKey(const ValueKey('welcome-signup')));
}

String _uuid() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

String _today() {
  final n = DateTime.now();
  return '${n.year.toString().padLeft(4, '0')}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
}

/// 서버 완료 조건(docs/workout-api.md 4장)대로 14스텝을 저장하고 종합 테스트를 끝낸 뒤 Day를 완료한다.
/// backend/tests/conftest.py `Api.play_day`와 같은 순서.
Future<void> _playDay(ApiClient api, String code) async {
  final base = '/workout/days/$code';
  final d = await api.get(base);
  List<Map<String, dynamic>> list(Object? v) => [for (final x in (v as List? ?? const [])) x as Map<String, dynamic>];
  final lexemes = list(d['lexemes']);
  final lex = [for (final x in lexemes) x['id'] as String];
  final pats = [for (final p in list(d['patterns'])) p['id'] as String];
  final ted = d['ted'] as Map<String, dynamic>;
  final segs = [for (final s in list(ted['segments'])) s['id'] as String];
  final dialogue = d['dialogue'] as Map<String, dynamic>;
  final dlg = dialogue['id'] as String;
  final newLines = [for (final l in list(dialogue['lines'])) if (l['is_new'] == true) l['id'] as String];
  final completion = (d['day'] as Map<String, dynamic>)['completion_mode'] == true;

  Future<void> log(String? step, {String refType = 'none', String? refId, Map<String, dynamic>? meta, int ms = 5000}) =>
      api.post('$base/speaking-logs', data: {
        'id': _uuid(),
        'step': step,
        'ref_type': refType,
        'ref_id': refId,
        'meta': meta,
        'duration_ms': ms,
      });

  Future<void> step(String name, Map<String, dynamic> state) async {
    final r = await api.put('$base/steps/$name',
        data: {'state': state, 'active_sec_delta': 10, 'client_local_date': _today()});
    expect(r['completed'], isTrue, reason: '$name 미완료: ${r['unmet']}');
  }

  await api.post('$base/start');
  await step('word_sound', {
    'cards': {for (final x in lex) x: {'repeats': 3, 'recalled': true}},
  });
  await step('example_speak', {
    'cards': {for (final x in lex) x: {'repeats': 3, 'recall': 'correct'}},
  });
  for (final role in completion ? ['A', 'B'] : ['B']) {
    await log('dialogue_mimmem', refType: 'dialogue', refId: dlg, meta: {'role': role});
  }
  await step('dialogue_mimmem', {
    'listened': true,
    'lines': {for (final x in newLines) x: {'repeats': 5, 'fade_level': 3}},
    'recited': {'A': 'smooth', 'B': 'smooth'},
  });
  for (final p in pats) {
    await log('pattern_drill', refType: 'pattern', refId: p);
  }
  await step('pattern_drill', {
    'patterns': {for (final p in pats) p: {'note_seen': true, 'repeat': 3, 'cues_done': 5, 'transform': true}},
  });
  await log('ted_shadow', refType: 'segment', refId: segs.first);
  await step('ted_shadow', {
    'coverage': 0.95,
    'segments': {for (final s in segs) s: {'mimic': 3, 'shadow': 3}},
    'self_checked': true,
  });
  for (final role in ['A', 'B']) {
    await log('dialogue_roleplay', refType: 'dialogue_role', refId: dlg, meta: {'role': role, 'text_mode': 'off'});
  }
  await step('dialogue_roleplay', {
    'roles': {'A': 'success', 'B': 'success'},
    'text_mode': 'off',
  });
  await log('retell', ms: 31000);
  await step('retell', {});
  for (final x in lex) {
    await log('five_sentences', refType: 'lexeme', refId: x);
  }
  await step('five_sentences', {'lexeme_ids': lex});
  await log('impromptu', ms: 46000);
  await step('impromptu', {'attempts': 1});
  final body = [for (final x in lexemes) 'I like the word ${x['text']}.'].join(' ');
  await api.put('$base/journal', data: {'body_en': body});
  await log('writing', ms: 20000);
  await step('writing', {'saved': true, 'read_aloud': true});
  await step('word_sets', {
    'sets': {
      for (final n in ['1', '2', '3']) n: {for (final x in lex) x: true},
    },
  });
  await step('pattern_overlearn', {
    'counts': {for (final p in pats) p: 20},
  });
  await step('ted_recall', {
    'segments': {for (final s in segs) s: 'correct'},
  });

  // S14: 정답 위치는 앱에 오지 않는다 → 0번을 고른다(점수와 무관하게 finish하면 S14 완료)
  final quiz = await api.post('$base/final-test');
  for (final item in list(quiz['items'])) {
    await api.post('/workout/quizzes/${quiz['quiz_id']}/answers', data: {'item_id': item['id'], 'chosen_index': 0});
  }
  await api.post('/workout/quizzes/${quiz['quiz_id']}/finish');
  final done = await api.post('$base/complete', data: {'client_local_date': _today()});
  expect(done['newly_completed'], isTrue);
  expect((done['streak'] as Map)['current'], 1);
}
