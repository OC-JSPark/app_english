import 'package:factory_core/factory_core.dart';
import 'package:factory_data/factory_data.dart';
import 'package:factory_data/testing.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workout/src/data/data.dart';

import 'fixtures.dart';

class _SignedOut extends AuthController {
  @override
  Future<AuthUser?> build() async => null;
}

class _SignedIn extends AuthController {
  @override
  Future<AuthUser?> build() async => const AuthUser(id: 'u1', email: 'a@b.c');
}

void main() {
  late FakeHttpAdapter fake;
  late ProviderContainer container;

  setUp(() {
    fake = FakeHttpAdapter((r) => switch (r.path) {
          '/workout/home' => const FakeResponse.json(homeJson),
          '/workout/settings' => const FakeResponse.json(settingsJson),
          '/workout/days/W01D1' => const FakeResponse.json(dayJson),
          '/workout/history' => FakeResponse.json({
              'items': [historyItemJson],
              'next_page': r.query['page'] == 1 ? 2 : null,
            }),
          _ => FakeResponse.error(404, 'NOT_FOUND'),
        });
    container = ProviderContainer(
      overrides: [
        apiClientProvider.overrideWithValue(ApiClient(fakeDio(fake), retryDelays: const [])),
        authControllerProvider.overrideWith(_SignedIn.new),
      ],
      retry: (_, _) => null,
    );
    addTearDown(container.dispose);
  });

  test('homeProvider / dayContentProvider', () async {
    final sub = container.listen(homeProvider, (_, _) {});
    expect((await container.read(homeProvider.future)).currentDay!.code, 'W01D2');
    sub.close();

    final sub2 = container.listen(dayContentProvider('W01D1'), (_, _) {});
    expect((await container.read(dayContentProvider('W01D1').future)).lexemes, hasLength(1));
    sub2.close();
  });

  test('workoutSettingsProvider.save → 상태 갱신', () async {
    final sub = container.listen(workoutSettingsProvider, (_, _) {});
    addTearDown(sub.close);
    final s = await container.read(workoutSettingsProvider.future);
    await container.read(workoutSettingsProvider.notifier).save(s.copyWith(onboarded: true));
    expect(fake.last.method, 'PUT');
    expect(container.read(workoutSettingsProvider).value?.nickname, '지수');
  });

  test('historyProvider.loadMore → 페이지 이어 붙이기', () async {
    final sub = container.listen(historyProvider, (_, _) {});
    final first = await container.read(historyProvider.future);
    expect(first.items, hasLength(1));
    await container.read(historyProvider.notifier).loadMore();
    final all = container.read(historyProvider).value!;
    expect(all.items, hasLength(2));
    expect(all.hasMore, isFalse);
    expect(fake.last.query, {'page': 2});
    sub.close();
  });

  test('recordingStoreProvider 기본값은 메모리 구현', () {
    expect(container.read(recordingStoreProvider), isA<InMemoryRecordingStore>());
  });

  test('로그아웃 상태면 서버에 요청하지 않고 UnauthorizedFailure', () async {
    final out = ProviderContainer(
      overrides: [
        apiClientProvider.overrideWithValue(ApiClient(fakeDio(fake), retryDelays: const [])),
        authControllerProvider.overrideWith(_SignedOut.new),
      ],
      retry: (_, _) => null,
    );
    addTearDown(out.dispose);
    final sub = out.listen(workoutSettingsProvider, (_, _) {});
    addTearDown(sub.close);
    await expectLater(out.read(workoutSettingsProvider.future), throwsA(isA<UnauthorizedFailure>()));
    expect(fake.requests, isEmpty); // 예전엔 계정 삭제·로그아웃 직후 토큰 없이 요청해 401이 반복됐다
  });
}
