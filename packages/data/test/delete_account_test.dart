import 'package:factory_core/factory_core.dart';
import 'package:factory_data/factory_data.dart';
import 'package:factory_data/testing.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _env = AppEnv(
  appId: 'testapp',
  authUrl: 'http://test.local/v1/auth',
  dataApiUrl: 'http://test.local/v1',
);

Map<String, dynamic> _session(String access) => {
      'access_token': access,
      'refresh_token': 'r-$access',
      'user': {'id': 'u1', 'email': 'a@b.c'},
    };

void main() {
  late InMemoryTokenStorage storage;

  setUp(() async {
    storage = InMemoryTokenStorage();
    await storage.write(const AuthTokens(accessToken: 'a1', refreshToken: 'r1'));
  });

  AuthRepository repo(FakeHttpAdapter fake) => AuthRepository(
        authDio: fakeDio(fake, baseUrl: _env.authUrl),
        storage: storage,
        appId: _env.appId,
        dataApiUrl: _env.dataApiUrl,
      );

  test('deleteAccount: DELETE /v1/me + Bearer 토큰 → 저장소 비움', () async {
    final fake = FakeHttpAdapter((_) => const FakeResponse.noContent());
    await repo(fake).deleteAccount();

    final req = fake.requests.single;
    expect(req.method, 'DELETE');
    expect(req.uri.toString(), 'http://test.local/v1/me');
    expect(req.header('Authorization'), 'Bearer a1');
    expect(await storage.read(), isNull);
  });

  test('deleteAccount: 401이면 refresh 후 새 토큰으로 재시도', () async {
    var deletes = 0;
    final fake = FakeHttpAdapter((req) {
      if (req.path.endsWith('/refresh')) return FakeResponse.json(_session('a2'));
      deletes++;
      return deletes == 1
          ? FakeResponse.error(401, 'UNAUTHORIZED')
          : const FakeResponse.noContent();
    });
    await repo(fake).deleteAccount();

    expect(fake.requests.map((r) => '${r.method} ${r.path}'), [
      'DELETE /v1/me',
      'POST /refresh',
      'DELETE /v1/me',
    ]);
    expect(fake.last.header('Authorization'), 'Bearer a2');
    expect(await storage.read(), isNull);
  });

  test('deleteAccount: 서버 에러면 AppFailure, 토큰은 유지', () async {
    final fake = FakeHttpAdapter((_) => FakeResponse.error(500, 'INTERNAL', '서버 오류'));
    await expectLater(
      repo(fake).deleteAccount(),
      throwsA(isA<ServerFailure>().having((f) => f.code, 'code', 'INTERNAL')),
    );
    expect(await storage.read(), isNotNull);
  });

  test('deleteAccount: 토큰이 없으면 UnauthorizedFailure', () async {
    await storage.clear();
    final fake = FakeHttpAdapter((_) => const FakeResponse.noContent());
    await expectLater(repo(fake).deleteAccount(), throwsA(isA<UnauthorizedFailure>()));
    expect(fake.requests, isEmpty);
  });

  test('AuthController.deleteAccount → 로그아웃 상태(null)', () async {
    final fake = FakeHttpAdapter((req) {
      if (req.path == '/refresh') return FakeResponse.json(_session('a1'));
      if (req.method == 'DELETE') return const FakeResponse.noContent();
      return FakeResponse.error(404, 'NOT_FOUND');
    });
    final container = ProviderContainer(
      overrides: [
        appEnvProvider.overrideWithValue(_env),
        tokenStorageProvider.overrideWithValue(storage),
        authDioProvider.overrideWithValue(fakeDio(fake, baseUrl: _env.authUrl)),
      ],
    );
    addTearDown(container.dispose);

    final user = await container.read(authControllerProvider.future);
    expect(user?.id, 'u1');

    await container.read(authControllerProvider.notifier).deleteAccount();
    expect(container.read(authControllerProvider).value, isNull);
    expect(await storage.read(), isNull);
    expect(fake.last.uri.toString(), 'http://test.local/v1/me');
  });

  test('AuthController.deleteAccount 실패 → 상태 유지 + 에러 전달', () async {
    final fake = FakeHttpAdapter((req) {
      if (req.path == '/refresh') return FakeResponse.json(_session('a1'));
      return FakeResponse.error(503, 'UNAVAILABLE');
    });
    final container = ProviderContainer(
      overrides: [
        appEnvProvider.overrideWithValue(_env),
        tokenStorageProvider.overrideWithValue(storage),
        authDioProvider.overrideWithValue(fakeDio(fake, baseUrl: _env.authUrl)),
      ],
    );
    addTearDown(container.dispose);
    await container.read(authControllerProvider.future);

    await expectLater(
      container.read(authControllerProvider.notifier).deleteAccount(),
      throwsA(isA<ServerFailure>()),
    );
    expect(container.read(authControllerProvider).value?.id, 'u1');
  });
}
