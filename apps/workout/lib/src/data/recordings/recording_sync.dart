import 'package:factory_core/factory_core.dart';

import '../repositories/workout_repositories.dart';
import 'recording.dart';
import 'recording_store.dart';

/// 녹음 메타데이터 저장·전송 (PRD 6.2 순서).
///
/// 1. 화면이 오디오 파일을 저장한다 (`<documents>/recordings/<id>.m4a`)
/// 2. [record] → 로컬 행을 `synced=false`로 저장 → `POST /days/{code}/speaking-logs`
///    → 성공하면 `synced=true`. 실패해도 로컬 행은 남는다(예외를 던지지 않고 false 반환)
/// 3. 앱을 켤 때(로그인 직후) [syncPending]으로 못 보낸 것을 다시 보낸다
///
/// 서버의 스텝 완료 판정이 녹음 개수·길이를 보므로, 스텝 저장(`saveStep`) 전에 [record]를 먼저 부른다.
class RecordingSync {
  RecordingSync({required this.store, required this.days});

  final RecordingStore store;
  final DayRepository days;

  /// 녹음을 로컬에 저장하고 서버에 메타데이터를 보낸다. 보냈으면 true.
  ///
  /// [Recording.dayCode]가 없으면(평가 등) 로컬에만 저장하고 false.
  /// 자기 판정을 나중에 붙일 때도 `copyWith(selfRating: ...)`로 다시 부르면 된다(같은 id → 멱등 덮어쓰기).
  Future<bool> record(Recording recording) async {
    await store.upsert(recording.copyWith(synced: false));
    return _send(recording);
  }

  /// 아직 못 보낸 녹음을 다시 보낸다. 보낸 개수를 돌려준다.
  /// 네트워크 실패가 나면 거기서 멈춘다(다음 기회에 다시).
  Future<int> syncPending({required String userId}) async {
    var sent = 0;
    for (final r in await store.unsynced(userId: userId)) {
      try {
        if (await _send(r, rethrowNetwork: true)) sent++;
      } on NetworkFailure {
        break;
      }
    }
    return sent;
  }

  Future<bool> _send(Recording r, {bool rethrowNetwork = false}) async {
    final code = r.dayCode;
    if (code == null) return false;
    try {
      await days.postSpeakingLog(code, r.toSpeakingLog());
      await store.markSynced(r.id);
      return true;
    } on NetworkFailure {
      if (rethrowNetwork) rethrow;
      return false;
    } on AppFailure {
      return false;
    }
  }
}
