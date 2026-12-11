/// 공장 공통 유틸.
///
/// - [AppEnv]: 빌드 시 주입된 공개 환경변수(`--dart-define-from-file=.env`)
/// - [AppFailure]: 앱 전체에서 쓰는 에러 타입
/// - [Formatters]: 날짜·숫자 포맷
library;

export 'src/env.dart';
export 'src/failure.dart';
export 'src/formatters.dart';
