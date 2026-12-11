import 'package:dio/dio.dart';

import '../auth/auth_repository.dart';
import '../auth/token_storage.dart';

/// Data API 요청에 access token을 붙이고, 401이면 한 번만 refresh 후 재시도한다.
class AuthInterceptor extends QueuedInterceptor {
  AuthInterceptor({
    required this.storage,
    required this.authRepository,
    required this.retryDio,
    required this.onSessionExpired,
  });

  final TokenStorage storage;
  final AuthRepository authRepository;

  /// 재시도용 Dio (인터셉터 없는 별도 인스턴스)
  final Dio retryDio;

  /// refresh까지 실패했을 때 호출 (로그아웃 처리)
  final void Function() onSessionExpired;

  static const _retriedKey = 'auth_retried';

  @override
  Future<void> onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    final tokens = await storage.read();
    if (tokens != null) {
      options.headers['Authorization'] = 'Bearer ${tokens.accessToken}';
    }
    handler.next(options);
  }

  @override
  Future<void> onError(DioException err, ErrorInterceptorHandler handler) async {
    final options = err.requestOptions;
    if (err.response?.statusCode != 401 || options.extra[_retriedKey] == true) {
      return handler.next(err);
    }
    final tokens = await authRepository.refresh();
    if (tokens == null) {
      onSessionExpired();
      return handler.next(err);
    }
    options
      ..extra[_retriedKey] = true
      ..headers['Authorization'] = 'Bearer ${tokens.accessToken}';
    try {
      handler.resolve(await retryDio.fetch<dynamic>(options));
    } on DioException catch (e) {
      handler.next(e);
    }
  }
}
