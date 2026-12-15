import 'package:factory_ui/factory_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workout/src/brand.dart';
import 'package:workout/src/drill/record_panel.dart';
import 'package:workout/src/drill/role_play.dart';
import 'package:workout/src/home/home_page.dart';

import '../helpers.dart';

/// 역할 대화: 텍스트를 숨겨도 지금 줄이 보이고(배지), 지금 줄로 자동 스크롤한다.
/// 시간 녹음: 녹음을 끝내면 멈춘 '남은 시간' 링이 남지 않는다.
/// 복습 추천: 지난 4주 중 고른 주의 대화문 롤플레이로 바로 간다.
void main() {
  final lines = [
    for (var i = 0; i < 12; i++)
      DialogueLineView(id: 'l$i', seq: i + 1, speaker: i.isEven ? 'A' : 'B', textEn: 'Hi', textKo: '안녕'),
  ];

  testWidgets('롤플레이: 지금 줄 배지 + 지금 줄로 자동 스크롤', (tester) async {
    await pumpPage(
      tester,
      Scaffold(
        body: ListView(children: [
          RolePlayPlayer(lines: lines, myRole: 'B', textMode: RoleTextMode.off, onRecorded: (_) async {}),
        ]),
      ),
    );
    // 화면을 작게 해서 줄 목록이 다 안 들어가게
    await tester.binding.setSurfaceSize(const Size(420, 500));
    await tester.pump();
    final start = find.text('시작 (녹음 자동)');
    await tester.ensureVisible(start);
    await tester.pumpAndSettle();
    await tester.tap(start);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // 1줄(A, 상대)은 바로 지나가고 2줄(B, 나)이 지금 줄
    final badge = find.text('지금 내 차례 · 2/12');
    expect(badge, findsOneWidget);
    expect(find.text('지금 말하세요 · 2/12'), findsOneWidget);
    final r = tester.getRect(badge);
    expect(r.top, greaterThanOrEqualTo(0), reason: '지금 줄이 화면 안으로 스크롤돼야 한다');
    expect(r.bottom, lessThanOrEqualTo(500));

    // 다음 내 차례(4줄)로 넘어가면 배지도 따라간다
    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('지금 내 차례 · 4/12'), findsOneWidget);
    expect(find.text('지금 내 차례 · 2/12'), findsNothing);

    // 끝까지 진행(타이머 정리)
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(seconds: 2));
    }
    expect(find.textContaining('지금 내 차례'), findsNothing);
    expect(find.text('다시 하기'), findsOneWidget);
  });

  testWidgets('시간 녹음: 녹음을 끝내면 남은 시간 링이 사라지고, 다시 녹음하면 새로 센다', (tester) async {
    await pumpPage(
      tester,
      Scaffold(
        body: ListView(children: [
          TimedRecorder(
            prepare: const Duration(seconds: 10),
            maxDuration: const Duration(seconds: 90),
            minDuration: const Duration(seconds: 20),
            startLabel: '시작',
            onSaved: (_) async {},
          ),
        ]),
      ),
    );
    await tester.tap(find.text('시작'));
    await tester.pump();
    await tester.tap(find.text('바로 녹음하기'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('남은 시간'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('record-button'))); // 정지 → 저장(가짜 녹음 40초)
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('남은 시간'), findsNothing, reason: '멈춘 링이 남으면 안 된다');
    expect(find.text('다시 녹음'), findsOneWidget);
    await tester.tap(find.text('다시 녹음'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('남은 시간'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('record-button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  });

  test('복습 추천 주차와 롤플레이 경로', () {
    expect(reviewWeeks(8), [5, 6, 7, 8]);
    expect(reviewWeeks(2), [1, 2]);
    expect(reviewRoleplayPath(5), '/day/W05D5/step/dialogue_roleplay');
  });

  testWidgets('복습 추천 시트: 주를 고르면 그 주 대화문 롤플레이로 바로 간다', (tester) async {
    final router = GoRouter(routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => showReviewRoleplaySheet(context, ref, 8),
              child: const Text('열기'),
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/day/:code/step/:step',
        builder: (_, s) => Text('step ${s.pathParameters['code']} ${s.pathParameters['step']}'),
      ),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: baseOverrides(),
      child: MaterialApp.router(theme: AppTheme.light(brand: workoutBrand), routerConfig: router),
    ));
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    expect(find.text('Week 5 대화문 롤플레이'), findsOneWidget);
    expect(find.text('Week 8 대화문 롤플레이'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('review-roleplay-6')));
    await tester.pumpAndSettle();
    expect(find.text('step W06D5 dialogue_roleplay'), findsOneWidget);
  });
}
