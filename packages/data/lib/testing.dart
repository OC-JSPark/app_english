/// 테스트 도구: 네트워크 없이 Dio 요청을 가로채 가짜 응답을 준다.
///
/// ```dart
/// final fake = FakeHttpAdapter((req) => FakeResponse.json({'ok': true}));
/// final dio = fakeDio(fake);               // baseUrl: http://test.local/v1
/// final api = ApiClient(dio, retryDelays: const []);
/// ...
/// expect(fake.requests.single.path, '/workout/home');
/// ```
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

export 'package:dio/dio.dart' show Dio, BaseOptions, DioException, DioExceptionType, RequestOptions;

/// 가로챈 요청 한 개
class RecordedRequest {
  RecordedRequest(this.options);

  final RequestOptions options;

  String get method => options.method;

  /// baseUrl을 뺀 경로 (예: `/workout/home`). 절대 URL로 보낸 요청은 전체 URL의 path.
  String get path {
    final p = options.path;
    if (p.startsWith('http://') || p.startsWith('https://')) return Uri.parse(p).path;
    return p;
  }

  /// 최종 URL (baseUrl + path + query)
  Uri get uri => options.uri;

  Map<String, dynamic> get query => options.queryParameters;

  /// 보낸 본문 (JSON 객체면 Map)
  Object? get body => options.data;

  Map<String, dynamic> get jsonBody => Map<String, dynamic>.from(options.data as Map);

  Object? header(String name) => options.headers[name];
}

/// 가짜 응답
class FakeResponse {
  const FakeResponse(this.statusCode, [this.body]);

  /// JSON 본문 응답 (기본 200)
  const FakeResponse.json(Object? body, {int status = 200}) : this(status, body);

  /// 본문 없는 204
  const FakeResponse.noContent() : this(204);

  /// 공장 에러 형식 응답 `{"error":{"code","message"}}`
  FakeResponse.error(int status, String code, [String message = '에러'])
      : this(status, {
          'error': {'code': code, 'message': message},
        });

  final int statusCode;
  final Object? body;
}

/// 요청마다 [handler]를 불러 응답을 만든다. 연결 실패를 흉내 내려면 handler에서
/// `throw DioException.connectionError(requestOptions: req.options, reason: 'offline')`.
class FakeHttpAdapter implements HttpClientAdapter {
  FakeHttpAdapter(this.handler);

  /// 경로별 고정 응답 (키: `'GET /workout/home'`). 없는 경로는 404.
  factory FakeHttpAdapter.routes(Map<String, FakeResponse> routes) => FakeHttpAdapter(
        (req) => routes['${req.method} ${req.path}'] ?? FakeResponse.error(404, 'NOT_FOUND'),
      );

  final FakeResponse Function(RecordedRequest request) handler;
  final List<RecordedRequest> requests = [];

  RecordedRequest get last => requests.last;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final req = RecordedRequest(options);
    requests.add(req);
    final res = handler(req);
    final body = res.body;
    return ResponseBody.fromString(
      body == null ? '' : jsonEncode(body),
      res.statusCode,
      headers: {
        if (body != null) Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// [adapter]를 끼운 Dio. 기본 baseUrl은 `http://test.local/v1`.
Dio fakeDio(FakeHttpAdapter adapter, {String baseUrl = 'http://test.local/v1'}) =>
    Dio(BaseOptions(baseUrl: baseUrl, contentType: Headers.jsonContentType))
      ..httpClientAdapter = adapter;
