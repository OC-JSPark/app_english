import '../models/enums.dart';
import '../models/json.dart';
import '../models/session.dart';

/// 기기에 저장한 녹음 한 개의 메타데이터 (PRD 6.2 `recordings` 행).
///
/// 오디오 파일 자체는 [filePath]에 있고 서버로는 보내지 않는다.
/// [id]는 서버 `user_speaking_logs.id`와 같은 uuid(멱등 키)다.
class Recording {
  const Recording({
    required this.id,
    required this.userId,
    this.context = RecordingContext.step,
    this.step,
    this.refType,
    this.refId,
    this.meta,
    this.dayCode,
    this.weekNo,
    required this.filePath,
    required this.durationMs,
    this.selfRating,
    this.selfScores,
    this.textEn,
    this.synced = false,
    required this.createdAt,
  });

  factory Recording.fromJson(Json json) => Recording(
        id: stringOr(json['id']),
        userId: stringOr(json['user_id']),
        context: RecordingContext.fromWire(json['context']),
        step: StepKey.fromWire(json['step']),
        refType: SpeakingRefType.fromWire(json['ref_type']),
        refId: stringOrNull(json['ref_id']),
        meta: jsonMapOrNull(json['meta']),
        dayCode: stringOrNull(json['day_code']),
        weekNo: intOrNull(json['week_no']),
        filePath: stringOr(json['file_path']),
        durationMs: intOr(json['duration_ms']),
        selfRating: stringOrNull(json['self_rating']),
        selfScores: switch (jsonMapOrNull(json['self_scores'])) {
          final Json m => {for (final e in m.entries) e.key: intOr(e.value)},
          null => null,
        },
        textEn: stringOrNull(json['text_en']),
        synced: boolOr(json['synced']),
        createdAt: dateTimeOrNull(json['created_at']) ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      );

  final String id;
  final String userId;
  final RecordingContext context;

  /// 학습일 녹음이면 필수. 주간 점검 Day(W01D6) 녹음은 null
  final StepKey? step;
  final SpeakingRefType? refType;
  final String? refId;

  /// 예: `{"role":"A","text_mode":"off","attempt":2}`
  final Map<String, dynamic>? meta;
  final String? dayCode;
  final int? weekNo;

  /// `<app documents>/recordings/<id>.m4a`
  final String filePath;
  final int durationMs;

  /// 자기 판정 (녹음 뒤에 정해지면 [copyWith]로 바꾸고 다시 저장·전송)
  final String? selfRating;
  final Map<String, int>? selfScores;
  final String? textEn;

  /// 메타데이터를 서버에 보냈는가 (false면 앱을 켤 때 재전송)
  final bool synced;
  final DateTime createdAt;

  Duration get duration => Duration(milliseconds: durationMs);

  /// 서버로 보낼 메타데이터
  SpeakingLog toSpeakingLog() => SpeakingLog(
        id: id,
        step: step,
        refType: refType,
        refId: refId,
        meta: meta,
        durationMs: durationMs,
        selfRating: selfRating,
        selfScores: selfScores,
        textEn: textEn,
        recordedAt: createdAt,
      );

  /// 로컬 DB 직렬화 (drift 구현에서 컬럼 매핑 참고용)
  Json toJson() => {
        'id': id,
        'user_id': userId,
        'context': context.wire,
        'step': step?.wire,
        'ref_type': refType?.wire,
        'ref_id': refId,
        'meta': meta,
        'day_code': dayCode,
        'week_no': weekNo,
        'file_path': filePath,
        'duration_ms': durationMs,
        'self_rating': selfRating,
        'self_scores': selfScores,
        'text_en': textEn,
        'synced': synced,
        'created_at': dateTimeToJson(createdAt),
      };

  Recording copyWith({
    String? selfRating,
    Map<String, int>? selfScores,
    String? textEn,
    Map<String, dynamic>? meta,
    bool? synced,
  }) =>
      Recording(
        id: id,
        userId: userId,
        context: context,
        step: step,
        refType: refType,
        refId: refId,
        meta: meta ?? this.meta,
        dayCode: dayCode,
        weekNo: weekNo,
        filePath: filePath,
        durationMs: durationMs,
        selfRating: selfRating ?? this.selfRating,
        selfScores: selfScores ?? this.selfScores,
        textEn: textEn ?? this.textEn,
        synced: synced ?? this.synced,
        createdAt: createdAt,
      );
}
