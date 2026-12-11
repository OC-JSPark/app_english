import 'enums.dart';
import 'json.dart';

/// 학습 설정 (`GET /workout/settings` = 서버 `SettingsOut`)
class WorkoutSettings {
  const WorkoutSettings({
    this.nickname,
    this.subtitlePref = SubtitlePref.auto,
    this.ttsRate = 1.0,
    this.drillAuto = false,
    this.gapFactor = 1.5,
    this.timezone = 'Asia/Seoul',
    this.onboarded = false,
    this.onboardedAt,
  });

  factory WorkoutSettings.fromJson(Json json) => WorkoutSettings(
        nickname: stringOrNull(json['nickname']),
        subtitlePref: SubtitlePref.fromWire(json['subtitle_pref']),
        ttsRate: doubleOr(json['tts_rate'], 1.0),
        drillAuto: boolOr(json['drill_auto']),
        gapFactor: doubleOr(json['gap_factor'], 1.5),
        timezone: stringOr(json['timezone'], 'Asia/Seoul'),
        onboarded: boolOr(json['onboarded']),
        onboardedAt: dateTimeOrNull(json['onboarded_at']),
      );

  /// 닉네임 (1–12자)
  final String? nickname;
  final SubtitlePref subtitlePref;

  /// TTS 속도 0.5–2.0 (1.0 = 보통)
  final double ttsRate;

  /// 드릴 자동 모드 기본값
  final bool drillAuto;

  /// 말할 시간(gap) 배율 1.0–3.0 (기본 1.5)
  final double gapFactor;

  /// IANA 시간대 (서버가 client_local_date 검증·스트릭 계산에 씀)
  final String timezone;

  /// 온보딩 완료 여부
  final bool onboarded;
  final DateTime? onboardedAt;

  Json toJson() => {
        'nickname': nickname,
        'subtitle_pref': subtitlePref.wire,
        'tts_rate': ttsRate,
        'drill_auto': drillAuto,
        'gap_factor': gapFactor,
        'timezone': timezone,
        'onboarded': onboarded,
        'onboarded_at': dateTimeToJson(onboardedAt),
      };

  /// `PUT /workout/settings` 본문(서버 `SettingsIn`). 서버는 보낸 필드만 바꾸므로
  /// null(닉네임 없음)과 읽기 전용 `onboarded_at`은 보내지 않는다.
  Json toUpdateJson() => {
        'nickname': ?nickname,
        'subtitle_pref': subtitlePref.wire,
        'tts_rate': ttsRate,
        'drill_auto': drillAuto,
        'gap_factor': gapFactor,
        'timezone': timezone,
        'onboarded': onboarded,
      };

  WorkoutSettings copyWith({
    String? nickname,
    SubtitlePref? subtitlePref,
    double? ttsRate,
    bool? drillAuto,
    double? gapFactor,
    String? timezone,
    bool? onboarded,
  }) =>
      WorkoutSettings(
        nickname: nickname ?? this.nickname,
        subtitlePref: subtitlePref ?? this.subtitlePref,
        ttsRate: ttsRate ?? this.ttsRate,
        drillAuto: drillAuto ?? this.drillAuto,
        gapFactor: gapFactor ?? this.gapFactor,
        timezone: timezone ?? this.timezone,
        onboarded: onboarded ?? this.onboarded,
        onboardedAt: onboardedAt,
      );
}
