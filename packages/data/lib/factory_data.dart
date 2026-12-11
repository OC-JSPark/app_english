/// 공장 공통 로그인·데이터 계층.
///
/// 앱은 `ProviderScope(overrides: [appEnvProvider.overrideWithValue(env)])`
/// 하나만 해 주면 아래 provider를 바로 쓸 수 있다.
/// - [authControllerProvider]: 로그인 상태 / 가입·로그인·로그아웃
/// - [profileRepositoryProvider]: Data API 예시 (내 프로필)
/// - [apiClientProvider]: 앱별 Repository가 쓰는 Data API 호출 래퍼([ApiClient])
/// - [PagedResult]: `{items, next_page}` 페이지 응답
///
/// 테스트에서는 `package:factory_data/testing.dart`의 [FakeHttpAdapter]로 서버를 흉내 낸다.
library;

export 'src/api/api_client.dart';
export 'src/api/api_errors.dart';
export 'src/auth/auth_repository.dart';
export 'src/auth/token_storage.dart';
export 'src/models/auth_session.dart';
export 'src/models/paged.dart';
export 'src/models/profile.dart';
export 'src/profile_repository.dart';
export 'src/providers.dart';
