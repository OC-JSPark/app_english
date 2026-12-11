import 'package:dio/dio.dart';
import 'package:factory_core/factory_core.dart';

import 'api_errors.dart';

/// JSON 객체 한 개 (`{"key": value}`)
typedef JsonMap = Map<String, dynamic>;

/// Data API 호출을 짧게 쓰기 위한 얇은 래퍼.
///
/// - 응답 본문(JSON 객체)을 [JsonMap]으로 돌려준다. 204 등 본문이 없으면 빈 맵.
/// - 모든 에러를 [mapDioError]로 [AppFailure]로 바꿔 던진다.
/// - `retry: true`면 [NetworkFailure]·5xx일 때 [retryAsync]로 다시 보낸다.
///   **멱등 요청(같은 요청을 여러 번 보내도 결과가 같은 것)에만** 켠다.
///   기본값: GET/PUT/DELETE는 켜짐, POST/PATCH는 꺼짐.
///
/// 앱별 Repository는 `Dio` 대신 이것을 받아 쓴다(`apiClientProvider`).
class ApiClient {
  ApiClient(
    this.dio, {
    this.maxAttempts = 3,
    this.retryDelays = const [
      Duration(milliseconds: 400),
      Duration(seconds: 1),
      Duration(seconds: 2),
    ],
  });

  final Dio dio;

  /// 재시도 켠 요청의 전체 시도 횟수
  final int maxAttempts;

  /// 재시도 사이 대기 시간 (테스트에서는 `const []`)
  final List<Duration> retryDelays;

  Future<JsonMap> get(String path, {Map<String, dynamic>? query, bool retry = true}) =>
      send('GET', path, query: query, retry: retry);

  Future<JsonMap> post(String path, {Object? data, Map<String, dynamic>? query, bool retry = false}) =>
      send('POST', path, data: data, query: query, retry: retry);

  Future<JsonMap> put(String path, {Object? data, Map<String, dynamic>? query, bool retry = true}) =>
      send('PUT', path, data: data, query: query, retry: retry);

  Future<JsonMap> patch(String path, {Object? data, Map<String, dynamic>? query, bool retry = false}) =>
      send('PATCH', path, data: data, query: query, retry: retry);

  Future<JsonMap> delete(String path, {Object? data, Map<String, dynamic>? query, bool retry = true}) =>
      send('DELETE', path, data: data, query: query, retry: retry);

  /// 공통 요청. [query]의 null 값은 빠진다.
  Future<JsonMap> send(
    String method,
    String path, {
    Object? data,
    Map<String, dynamic>? query,
    bool retry = false,
  }) {
    Future<JsonMap> once() async {
      try {
        final res = await dio.request<Object?>(
          path,
          data: data,
          queryParameters: query == null
              ? null
              : {
                  for (final e in query.entries)
                    if (e.value != null) e.key: e.value,
                },
          options: Options(method: method),
        );
        final body = res.data;
        if (body is Map) return Map<String, dynamic>.from(body);
        return <String, dynamic>{};
      } catch (e) {
        throw mapDioError(e);
      }
    }

    if (!retry) return once();
    return retryAsync(
      once,
      maxAttempts: maxAttempts,
      delays: retryDelays,
      retryIf: isRetryableFailure,
    );
  }
}

/// 다시 보내 볼 만한 에러인가: 연결 문제 또는 서버 내부 오류(5xx).
bool isRetryableFailure(Object error) =>
    error is NetworkFailure ||
    (error is ServerFailure && (error.statusCode ?? 0) >= 500);
