/// 앱 전체에서 쓰는 에러 타입. UI는 [message]만 보여 주면 된다.
sealed class AppFailure implements Exception {
  const AppFailure(this.message, {this.cause});

  /// 사용자에게 보여 줄 한국어 메시지
  final String message;

  /// 원래 예외 (로그용)
  final Object? cause;

  @override
  String toString() => '$runtimeType: $message';
}

/// 인터넷 연결·타임아웃 문제
final class NetworkFailure extends AppFailure {
  const NetworkFailure([super.message = '인터넷 연결을 확인해 주세요.', Object? cause])
      : super(cause: cause);
}

/// 로그인이 필요하거나 만료됨 (HTTP 401)
final class UnauthorizedFailure extends AppFailure {
  const UnauthorizedFailure([super.message = '다시 로그인해 주세요.']);
}

/// 서버가 요청을 거절함 (HTTP 4xx). [code]는 서버 에러 코드.
final class ServerFailure extends AppFailure {
  const ServerFailure(super.message, {this.statusCode, this.code, super.cause});

  final int? statusCode;
  final String? code;
}

/// 예상하지 못한 오류
final class UnknownFailure extends AppFailure {
  const UnknownFailure([super.message = '알 수 없는 오류가 발생했어요.', Object? cause])
      : super(cause: cause);
}
