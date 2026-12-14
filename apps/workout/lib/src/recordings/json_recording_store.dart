import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../data/data.dart';

/// 녹음 메타데이터 로컬 저장소: 앱 문서 폴더의 JSON 파일 하나(PRD 6.2 `recordings`).
///
/// - 행은 [Recording.toJson] 그대로 저장한다. 녹음 수가 많지 않아(하루 수십 개) 파일 하나로 충분하다.
/// - 쓰기는 큐로 순서대로 처리하고, 임시 파일에 쓴 뒤 rename 해서 중간에 꺼져도 깨지지 않게 한다.
/// - 목록은 userId로 거르고, 삭제 시 오디오 파일도 지운다(RecordingStore 구현 규칙).
class JsonFileRecordingStore implements RecordingStore {
  JsonFileRecordingStore(this._fileFuture);

  /// 예: `<documents>/recordings/index.json`
  final Future<File> _fileFuture;
  Map<String, Recording>? _rows;
  Future<void> _queue = Future.value();

  Future<Map<String, Recording>> _load() async {
    if (_rows != null) return _rows!;
    final file = await _fileFuture;
    final rows = <String, Recording>{};
    if (await file.exists()) {
      try {
        final list = jsonDecode(await file.readAsString());
        if (list is List) {
          for (final e in list) {
            if (e is Map) {
              final r = Recording.fromJson(Map<String, dynamic>.from(e));
              rows[r.id] = r;
            }
          }
        }
      } catch (_) {
        // 손상된 파일은 무시하고 새로 시작한다(오디오 파일은 그대로 남음)
      }
    }
    return _rows = rows;
  }

  Future<T> _locked<T>(Future<T> Function(Map<String, Recording> rows) fn) {
    final completer = Completer<T>();
    _queue = _queue.then((_) async {
      try {
        completer.complete(await fn(await _load()));
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  Future<void> _persist(Map<String, Recording> rows) async {
    final file = await _fileFuture;
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode([for (final r in rows.values) r.toJson()]), flush: true);
    await tmp.rename(file.path);
  }

  Future<void> _deleteFile(String path) async {
    try {
      final f = File(path);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  @override
  Future<void> upsert(Recording recording) => _locked((rows) async {
        rows[recording.id] = recording;
        await _persist(rows);
      });

  @override
  Future<Recording?> byId(String id) => _locked((rows) async => rows[id]);

  @override
  Future<List<Recording>> list({required String userId, String? dayCode, StepKey? step}) =>
      _locked((rows) async => rows.values
          .where((r) =>
              r.userId == userId && (dayCode == null || r.dayCode == dayCode) && (step == null || r.step == step))
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt)));

  @override
  Future<List<Recording>> unsynced({required String userId}) => _locked((rows) async =>
      rows.values.where((r) => r.userId == userId && !r.synced).toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt)));

  @override
  Future<void> markSynced(String id) => _locked((rows) async {
        final r = rows[id];
        if (r == null) return;
        rows[id] = r.copyWith(synced: true);
        await _persist(rows);
      });

  @override
  Future<void> delete(String id) => _locked((rows) async {
        final r = rows.remove(id);
        if (r == null) return;
        await _deleteFile(r.filePath);
        await _persist(rows);
      });

  @override
  Future<int> deleteAllForUser(String userId) => _locked((rows) async {
        final mine = rows.values.where((r) => r.userId == userId).toList();
        for (final r in mine) {
          rows.remove(r.id);
          await _deleteFile(r.filePath);
        }
        await _persist(rows);
        return mine.length;
      });
}
