import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:workout/src/data/data.dart';
import 'package:workout/src/recordings/json_recording_store.dart';

void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('rec_store'));
  tearDown(() async => dir.delete(recursive: true));

  Recording rec(String id, String user, {String? day}) => Recording(
        id: id,
        userId: user,
        step: StepKey.retell,
        dayCode: day,
        filePath: '${dir.path}/$id.m4a',
        durationMs: 1000,
        createdAt: DateTime(2026, 12, 11, 9, int.parse(id.substring(1))),
      );

  test('저장 → 다시 열어도 남고, 사용자별로 걸러진다', () async {
    final file = File('${dir.path}/index.json');
    final store = JsonFileRecordingStore(Future.value(file));
    await store.upsert(rec('r1', 'u1', day: 'W01D1'));
    await store.upsert(rec('r2', 'u1'));
    await store.upsert(rec('r3', 'u2'));

    final reopened = JsonFileRecordingStore(Future.value(file));
    final mine = await reopened.list(userId: 'u1');
    expect(mine.map((r) => r.id), ['r2', 'r1']); // 최신순
    expect((await reopened.list(userId: 'u1', dayCode: 'W01D1')).single.id, 'r1');
    expect((await reopened.unsynced(userId: 'u1')).length, 2);
    await reopened.markSynced('r1');
    expect((await reopened.unsynced(userId: 'u1')).single.id, 'r2');
  });

  test('삭제하면 오디오 파일도 지운다, 탈퇴 시 그 사용자 것만', () async {
    final store = JsonFileRecordingStore(Future.value(File('${dir.path}/index.json')));
    for (final r in [rec('r1', 'u1'), rec('r2', 'u1'), rec('r3', 'u2')]) {
      await File(r.filePath).writeAsString('audio');
      await store.upsert(r);
    }
    await store.delete('r1');
    expect(File('${dir.path}/r1.m4a').existsSync(), isFalse);
    expect(await store.deleteAllForUser('u1'), 1);
    expect(File('${dir.path}/r2.m4a').existsSync(), isFalse);
    expect(File('${dir.path}/r3.m4a').existsSync(), isTrue);
    expect((await store.list(userId: 'u2')).single.id, 'r3');
  });
}
