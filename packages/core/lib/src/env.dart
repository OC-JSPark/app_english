/// 앱 빌드 시 `flutter run/build --dart-define-from-file=.env` 로 주입되는 값.
///
/// 이 값들은 앱 바이너리에 그대로 들어가므로 **공개돼도 되는 값만** 둔다.
/// (DB 주소, JWT 비밀키 같은 비밀값은 절대 넣지 않는다.)
class AppEnv {
  const AppEnv({
    required this.appId,
    required this.authUrl,
    required this.dataApiUrl,
  });

  /// `.env`에서 읽어 만든다. 필수 값이 비어 있으면 [StateError].
  factory AppEnv.fromEnvironment() {
    const appId = String.fromEnvironment('APP_ID');
    const authUrl = String.fromEnvironment('AUTH_URL');
    const dataApiUrl = String.fromEnvironment('DATA_API_URL');
    final missing = <String>[
      if (appId.isEmpty) 'APP_ID',
      if (authUrl.isEmpty) 'AUTH_URL',
      if (dataApiUrl.isEmpty) 'DATA_API_URL',
    ];
    if (missing.isNotEmpty) {
      throw StateError(
        '환경변수 누락: ${missing.join(', ')}. '
        '앱 폴더의 .env를 확인하고 --dart-define-from-file=.env 로 실행하세요.',
      );
    }
    return const AppEnv(appId: appId, authUrl: authUrl, dataApiUrl: dataApiUrl);
  }

  /// 앱 식별자 (예: `workout`). 서버가 계정을 앱별로 구분하는 데 쓴다.
  final String appId;

  /// 로그인/회원가입 API 주소 (예: `http://10.0.2.2:8080/v1/auth`)
  final String authUrl;

  /// 데이터 API 주소 (예: `http://10.0.2.2:8080/v1`)
  final String dataApiUrl;
}
