import 'package:dio/dio.dart';
import 'package:factory_core/factory_core.dart';

/// Dio 예외를 공장 공통 에러([AppFailure])로 바꾼다.
///
/// 서버 에러 형식: `{"error": {"code": "...", "message": "..."}}`
AppFailure mapDioError(Object error) {
  if (error is AppFailure) return error;
  if (error is! DioException) return UnknownFailure('알 수 없는 오류가 발생했어요.', error);

  switch (error.type) {
    case DioExceptionType.connectionError:
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.receiveTimeout:
    case DioExceptionType.sendTimeout:
      return NetworkFailure('인터넷 연결을 확인해 주세요.', error);
    default:
      break;
  }

  final response = error.response;
  final status = response?.statusCode;
  if (status == 401) return const UnauthorizedFailure();

  final data = response?.data;
  if (data is Map && data['error'] is Map) {
    final body = data['error'] as Map;
    return ServerFailure(
      (body['message'] as String?) ?? '요청을 처리하지 못했어요.',
      statusCode: status,
      code: body['code'] as String?,
      cause: error,
    );
  }
  if (status != null) {
    return ServerFailure('요청을 처리하지 못했어요. ($status)', statusCode: status, cause: error);
  }
  return UnknownFailure('알 수 없는 오류가 발생했어요.', error);
}
