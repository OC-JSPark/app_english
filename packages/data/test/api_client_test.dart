import 'package:factory_core/factory_core.dart';
import 'package:factory_data/factory_data.dart';
import 'package:factory_data/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('GET: 경로·쿼리(null 제외)·JSON 응답', () async {
    final fake = FakeHttpAdapter((_) => const FakeResponse.json({'a': 1}));
    final api = ApiClient(fakeDio(fake), retryDelays: const []);
    final res = await api.get('/things', query: {'page': 2, 'q': null});
    expect(res, {'a': 1});
    expect(fake.last.method, 'GET');
    expect(fake.last.path, '/things');
    expect(fake.last.query, {'page': 2});
  });

  test('204 → 빈 맵', () async {
    final fake = FakeHttpAdapter((_) => const FakeResponse.noContent());
    final api = ApiClient(fakeDio(fake), retryDelays: const []);
    expect(await api.delete('/x'), isEmpty);
  });

  test('에러 → ServerFailure(code)', () async {
    final fake = FakeHttpAdapter((_) => FakeResponse.error(409, 'CONFLICT'));
    final api = ApiClient(fakeDio(fake), retryDelays: const []);
    await expectLater(
      api.put('/x', data: {'v': 1}),
      throwsA(isA<ServerFailure>().having((f) => f.code, 'code', 'CONFLICT')),
    );
    expect(fake.requests, hasLength(1), reason: '4xx는 재시도하지 않음');
  });

  test('멱등 요청은 네트워크 실패 시 3번까지 시도', () async {
    final fake = FakeHttpAdapter((req) {
      throw DioException.connectionError(requestOptions: req.options, reason: 'offline');
    });
    final api = ApiClient(fakeDio(fake), retryDelays: const []);
    await expectLater(api.put('/x', data: const {}), throwsA(isA<NetworkFailure>()));
    expect(fake.requests, hasLength(3));
  });

  test('5xx 뒤 성공하면 결과 반환', () async {
    var n = 0;
    final fake = FakeHttpAdapter(
      (_) => ++n == 1 ? FakeResponse.error(503, 'DOWN') : const FakeResponse.json({'ok': true}),
    );
    final api = ApiClient(fakeDio(fake), retryDelays: const []);
    expect(await api.get('/x'), {'ok': true});
    expect(n, 2);
  });

  test('POST는 기본으로 재시도하지 않음', () async {
    final fake = FakeHttpAdapter((_) => FakeResponse.error(503, 'DOWN'));
    final api = ApiClient(fakeDio(fake), retryDelays: const []);
    await expectLater(api.post('/x'), throwsA(isA<ServerFailure>()));
    expect(fake.requests, hasLength(1));
  });

  test('PagedResult fromJson/toJson/append', () {
    final p = PagedResult<int>.fromJson(
      {
        'items': [
          {'v': 1},
          {'v': 2},
        ],
        'next_page': 2,
      },
      (j) => j['v'] as int,
    );
    expect(p.items, [1, 2]);
    expect(p.hasMore, isTrue);
    final last = PagedResult<int>.fromJson(
      {
        'items': [
          {'v': 3},
        ],
        'next_page': null,
      },
      (j) => j['v'] as int,
    );
    final all = p.append(last);
    expect(all.items, [1, 2, 3]);
    expect(all.hasMore, isFalse);
    expect(all.toJson((v) => {'v': v}), {
      'items': [
        {'v': 1},
        {'v': 2},
        {'v': 3},
      ],
      'next_page': null,
    });
  });
}
