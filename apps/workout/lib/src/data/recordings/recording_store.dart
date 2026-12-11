import '../models/enums.dart';
import 'recording.dart';

/// 녹음 메타데이터 로컬 저장소 (PRD 6.2 `recordings` 표).
///
/// **데이터 계층에는 인터페이스와 메모리 구현([InMemoryRecordingStore])만 있다.**
/// 실제 앱은 화면 담당이 drift(SQLite) 등으로 구현해 `recordingStoreProvider`를 override 한다:
///
/// ```dart
/// ProviderScope(overrides: [
///   appEnvProvider.overrideWithValue(env),
///   recordingStoreProvider.overrideWithValue(DriftRecordingStore(db)),
/// ], child: ...)
/// ```
///
/// 구현 규칙:
/// - 행 = [Recording] 필드 그대로 (컬럼 매핑은 [Recording.toJson] 키 참고. meta/self_scores는 JSON 문자열).
/// - [upsert]는 id가 같으면 덮어쓴다(자기 판정이 나중에 붙는 경우).
/// - 목록 메서드는 **[Recording.userId]로 반드시 걸러** 다른 계정의 녹음이 보이지 않게 한다.
///   로그아웃해도 녹음은 지우지 않는다(같은 계정으로 다시 로그인하면 보임).
/// - [delete]/[deleteAllForUser]는 행과 함께 **오디오 파일([Recording.filePath])도 지운다.**
///   메모리 구현은 파일을 모르므로 행만 지운다.
/// - 모든 메서드는 같은 isolate에서 동시에 불려도 안전해야 한다.
abstract interface class RecordingStore {
  /// 추가 또는 같은 id 덮어쓰기
  Future<void> upsert(Recording recording);

  Future<Recording?> byId(String id);

  /// [userId]의 녹음 (최신순). [dayCode]/[step]으로 좁힐 수 있다.
  Future<List<Recording>> list({required String userId, String? dayCode, StepKey? step});

  /// 서버에 아직 못 보낸 녹음 (오래된 순)
  Future<List<Recording>> unsynced({required String userId});

  /// 서버 전송 성공 표시
  Future<void> markSynced(String id);

  /// 녹음 한 개 삭제 (파일 포함)
  Future<void> delete(String id);

  /// 회원 탈퇴 시: 그 사용자의 녹음 전부 삭제 (파일 포함). 지운 개수를 돌려준다.
  Future<int> deleteAllForUser(String userId);
}

/// 메모리에만 저장하는 구현 (테스트·초기 개발용). 앱을 끄면 사라진다.
class InMemoryRecordingStore implements RecordingStore {
  final Map<String, Recording> _rows = {};

  @override
  Future<void> upsert(Recording recording) async => _rows[recording.id] = recording;

  @override
  Future<Recording?> byId(String id) async => _rows[id];

  @override
  Future<List<Recording>> list({required String userId, String? dayCode, StepKey? step}) async =>
      _rows.values
          .where((r) =>
              r.userId == userId &&
              (dayCode == null || r.dayCode == dayCode) &&
              (step == null || r.step == step))
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  @override
  Future<List<Recording>> unsynced({required String userId}) async => _rows.values
      .where((r) => r.userId == userId && !r.synced)
      .toList()
    ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

  @override
  Future<void> markSynced(String id) async {
    final r = _rows[id];
    if (r != null) _rows[id] = r.copyWith(synced: true);
  }

  @override
  Future<void> delete(String id) async => _rows.remove(id);

  @override
  Future<int> deleteAllForUser(String userId) async {
    final ids = [for (final r in _rows.values) if (r.userId == userId) r.id];
    ids.forEach(_rows.remove);
    return ids.length;
  }
}
