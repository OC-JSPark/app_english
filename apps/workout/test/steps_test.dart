import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workout/src/data/data.dart';
import 'package:workout/src/session/step_session.dart';
import 'package:workout/src/steps/stage1_steps.dart';

import 'helpers.dart';

class _Repo implements DayRepository {
  final saved = <Map<String, dynamic>>[];
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
  @override
  Future<StepSaveResult> saveStep(String code, StepKey step, {required Map<String, dynamic> state, int activeSecDelta = 0}) async {
    saved.add(state);
    return StepSaveResult(step: step, completed: false, state: state);
  }
}

void main() {
  testWidgets('S1: 철자는 가려진 채 소리 → 따라 말하기 3회 → 떠올림 체크 뒤에 공개', (tester) async {
    final tts = FakeTts();
    final repo = _Repo();
    await pumpPage(
      tester,
      StepScaffold(dayCode: 'W01D1', step: StepKey.wordSound, builder: (_, s) => WordSoundStep(session: s)),
      tts: tts,
      overrides: [
        dayContentProvider('W01D1').overrideWith((ref) async => DayContent.fromJson(dayJson())),
        dayRepositoryProvider.overrideWithValue(repo),
      ],
    );
    await tester.pump();
    expect(find.text('?'), findsOneWidget);
    expect(find.text('name'), findsNothing);
    expect(find.text('오늘의 발음 포인트'), findsOneWidget);
    expect(tts.spoken, contains('name')); // 자동 재생

    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byType(FilledButton).first);
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
    }
    await tester.pump();
    expect(find.text('뜻이 떠오르나요?'), findsOneWidget);
    expect(find.text('name'), findsNothing);
    await tester.tap(find.text('떠올랐어요'));
    await tester.pump();
    expect(find.text('name'), findsOneWidget);
    expect(find.text('n. · 이름'), findsOneWidget);
    final cards = repo.saved.last['cards'] as Map;
    expect(cards['l1'], {'repeats': 3, 'recalled': true});
  });
}
