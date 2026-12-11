/// 공장 공통 로그인·데이터 계층.
///
/// 앱은 `ProviderScope(overrides: [appEnvProvider.overrideWithValue(env)])`
/// 하나만 해 주면 아래 provider를 바로 쓸 수 있다.
/// - [authControllerProvider]: 로그인 상태 / 가입·로그인·로그아웃
/// - [profileRepositoryProvider]: Data API 예시 (내 프로필)
library;

export 'src/api/api_errors.dart';
export 'src/auth/auth_repository.dart';
export 'src/auth/token_storage.dart';
export 'src/models/auth_session.dart';
export 'src/models/profile.dart';
export 'src/profile_repository.dart';
export 'src/providers.dart';
