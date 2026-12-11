import 'package:factory_core/factory_core.dart';
import 'package:factory_data/factory_data.dart';
import 'package:factory_data/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workout/src/data/data.dart';

Recording rec(String id, {String user = 'u1', String? day = 'W01D1', int minute = 0}) => Recording(
      id: id,
      userId: user,
      step: StepKey.retell,
      refType: SpeakingRefType.none,
      dayCode: day,
      filePath: '/rec/$id.m4a',
      durationMs: 31000,
      createdAt: DateTime.utc(2026, 12, 11, 1, minute),
    );

void main() {
  test('InMemoryRecordingStore: 사용자별 목록·미전송·삭제', () async {
    final store = InMemoryRecordingStore();
    await store.upsert(rec('a', minute: 1));
    await store.upsert(rec('b', minute: 2));
    await store.upsert(rec('c', user: 'u2'));
    expect((await store.list(userId: 'u1')).map((r) => r.id), ['b', 'a'], reason: '최신순');
    expect((await store.unsynced(userId: 'u1')).map((r) => r.id), ['a', 'b'], reason: '오래된 순');

    await store.markSynced('a');
    expect((await store.unsynced(userId: 'u1')).map((r) => r.id), ['b']);

    expect(await store.deleteAllForUser('u1'), 2);
    expect(await store.list(userId: 'u1'), isEmpty);
    expect(await store.byId('c'), isNotNull);
  });

  group('RecordingSync', () {
    late InMemoryRecordingStore store;
    late FakeHttpAdapter fake;
    late RecordingSync sync;
    var online = true;

    setUp(() {
      online = true;
      store = InMemoryRecordingStore();
      fake = FakeHttpAdapter((r) {
        if (!online) throw DioException.connectionError(requestOptions: r.options, reason: 'off');
        return const FakeResponse.json({'id': 'x', 'created': true}, status: 201);
      });
      sync = RecordingSync(
        store: store,
        days: DayRepository(ApiClient(fakeDio(fake), retryDelays: const [])),
      );
    });

    test('record 성공 → speaking-logs 전송 + synced', () async {
      expect(await sync.record(rec('a')), isTrue);
      expect(fake.last.path, '/workout/days/W01D1/speaking-logs');
      expect(fake.last.jsonBody['id'], 'a');
      expect((await store.byId('a'))!.synced, isTrue);
    });

    test('오프라인이면 로컬에만 남고(false), 다음에 syncPending으로 전송', () async {
      online = false;
      expect(await sync.record(rec('a', minute: 1)), isFalse);
      expect(await sync.record(rec('b', minute: 2)), isFalse);
      expect((await store.unsynced(userId: 'u1')), hasLength(2));

      expect(await sync.syncPending(userId: 'u1'), 0, reason: '여전히 오프라인 → 첫 실패에서 멈춤');

      online = true;
      fake.requests.clear();
      expect(await sync.syncPending(userId: 'u1'), 2);
      expect(fake.requests.map((r) => r.jsonBody['id']), ['a', 'b']);
      expect(await store.unsynced(userId: 'u1'), isEmpty);
    });

    test('dayCode 없는 녹음은 전송하지 않음', () async {
      expect(await sync.record(rec('x', day: null)), isFalse);
      expect(fake.requests, isEmpty);
      expect((await store.byId('x'))!.synced, isFalse);
    });
  });

  test('WorkoutAccountService: 서버 삭제 성공 뒤 내 녹음만 삭제', () async {
    final store = InMemoryRecordingStore();
    await store.upsert(rec('a'));
    await store.upsert(rec('c', user: 'u2'));
    var deleted = false;
    final svc = WorkoutAccountService(
      currentUserId: () => 'u1',
      deleteRemoteAccount: () async => deleted = true,
      recordings: store,
    );
    await svc.deleteAccount();
    expect(deleted, isTrue);
    expect(await store.byId('a'), isNull);
    expect(await store.byId('c'), isNotNull);
  });

  test('WorkoutAccountService: 서버 삭제 실패면 녹음 유지', () async {
    final store = InMemoryRecordingStore();
    await store.upsert(rec('a'));
    final svc = WorkoutAccountService(
      currentUserId: () => 'u1',
      deleteRemoteAccount: () async => throw const ServerFailure('x', statusCode: 500),
      recordings: store,
    );
    await expectLater(svc.deleteAccount(), throwsA(isA<ServerFailure>()));
    expect(await store.byId('a'), isNotNull);
  });
}
