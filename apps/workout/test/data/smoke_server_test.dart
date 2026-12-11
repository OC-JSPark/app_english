// 실제 서버 스모크: 회원가입 → home → days/W01D1 → settings.
// 평소에는 건너뛴다. 서버가 떠 있을 때만:
//   cd apps/workout && flutter test test/data/smoke_server_test.dart --dart-define=SMOKE_API=http://localhost:8080
import 'dart:math';

import 'package:factory_core/factory_core.dart';
import 'package:factory_data/factory_data.dart';
import 'package:factory_data/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workout/src/data/data.dart';

const _server = String.fromEnvironment('SMOKE_API');

void main() {
  test('실서버: 가입 → home → days/W01D1', () async {
    final storage = InMemoryTokenStorage();
    final auth = AuthRepository(
      authDio: Dio(BaseOptions(baseUrl: '$_server/v1/auth')),
      storage: storage,
      appId: 'workout',
      dataApiUrl: '$_server/v1',
    );
    final email = 'smoke-${Random().nextInt(1 << 32).toRadixString(16)}@example.com';
    final session = await auth.signUp(email: email, password: 'Smoke-pass-1234');

    final api = ApiClient(
      Dio(BaseOptions(
        baseUrl: '$_server/v1',
        headers: {'Authorization': 'Bearer ${session.tokens.accessToken}'},
      )),
      retryDelays: const [],
    );

    final settings = await WorkoutSettingsRepository(api).fetch();
    expect(settings.onboarded, isFalse);
    final saved = await WorkoutSettingsRepository(api).save(settings.copyWith(nickname: '스모크', onboarded: true));
    expect(saved.onboarded, isTrue);

    final home = await HomeRepository(api).fetch();
    expect(home.currentDay?.code, 'W01D1');
    expect(home.streak.current, 0);

    final day = await DayRepository(api).fetch('W01D1');
    expect(day.day.code, 'W01D1');
    expect(day.steps, hasLength(14));
    expect(day.lexemes, isNotEmpty);
    expect(day.dialogue?.lines, isNotEmpty);
    expect(day.step(StepKey.wordSound)?.locked, isFalse);
    expect(day.step(StepKey.exampleSpeak)?.locked, isTrue);

    final r = await DayRepository(api).saveStep('W01D1', StepKey.wordSound, state: const {'cards': {}});
    expect(r.completed, isFalse);
    expect(r.unmet, isNotEmpty);

    await expectLater(
      DayRepository(api).fetch('W01D2'),
      throwsA(isA<ServerFailure>().having((f) => f.code, 'code', 'DAY_LOCKED')),
    );

    final cur = await CurriculumRepository(api).fetchCurriculum();
    expect(cur.weeks, hasLength(24));

    // 뒷정리: 테스트 계정 삭제
    await auth.deleteAccount();
    expect(await storage.read(), isNull);
    // ignore: avoid_print
    print('스모크 통과: $email, 단어 ${day.lexemes.length}개, 대화 줄 ${day.dialogue?.lines.length}개, unmet ${r.unmet.length}개');
  }, skip: _server.isEmpty ? 'SMOKE_API 미지정 (실서버 스모크)' : false);
}
