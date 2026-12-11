/// 공통 프로필 (모든 앱 공통 표 `core.profiles`)
class Profile {
  const Profile({required this.userId, this.displayName});

  factory Profile.fromJson(Map<String, dynamic> json) => Profile(
        userId: json['user_id'] as String,
        displayName: json['display_name'] as String?,
      );

  final String userId;
  final String? displayName;
}
