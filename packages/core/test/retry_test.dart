import 'package:factory_core/factory_core.dart';
import 'package:test/test.dart';

void main() {
  test('재시도 대상 에러면 성공할 때까지 다시 시도', () async {
    var calls = 0;
    final v = await retryAsync(
      () async {
        calls++;
        if (calls < 3) throw const NetworkFailure();
        return 'ok';
      },
      delays: const [],
      retryIf: (e) => e is NetworkFailure,
    );
    expect(v, 'ok');
    expect(calls, 3);
  });

  test('maxAttempts를 넘으면 마지막 에러를 던짐', () async {
    var calls = 0;
    await expectLater(
      retryAsync<void>(
        () async {
          calls++;
          throw const NetworkFailure();
        },
        delays: const [],
        retryIf: (e) => e is NetworkFailure,
      ),
      throwsA(isA<NetworkFailure>()),
    );
    expect(calls, 3);
  });

  test('재시도 대상이 아니면 바로 던짐', () async {
    var calls = 0;
    await expectLater(
      retryAsync<void>(
        () async {
          calls++;
          throw const ServerFailure('x', statusCode: 409);
        },
        delays: const [],
        retryIf: (e) => e is NetworkFailure,
      ),
      throwsA(isA<ServerFailure>()),
    );
    expect(calls, 1);
  });

  test('localYmd', () {
    expect(Formatters.localYmd(DateTime(2026, 3, 5, 23, 59)), '2026-03-05');
  });
}
