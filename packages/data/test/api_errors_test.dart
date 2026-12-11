import 'package:dio/dio.dart';
import 'package:factory_core/factory_core.dart';
import 'package:factory_data/factory_data.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final req = RequestOptions(path: '/x');

  test('401 → UnauthorizedFailure', () {
    final e = DioException(
      requestOptions: req,
      response: Response(requestOptions: req, statusCode: 401),
      type: DioExceptionType.badResponse,
    );
    expect(mapDioError(e), isA<UnauthorizedFailure>());
  });

  test('서버 에러 본문 → ServerFailure(code, message)', () {
    final e = DioException(
      requestOptions: req,
      response: Response(
        requestOptions: req,
        statusCode: 409,
        data: {
          'error': {'code': 'EMAIL_TAKEN', 'message': '이미 가입된 이메일입니다.'},
        },
      ),
      type: DioExceptionType.badResponse,
    );
    final f = mapDioError(e) as ServerFailure;
    expect(f.code, 'EMAIL_TAKEN');
    expect(f.message, '이미 가입된 이메일입니다.');
  });

  test('연결 실패 → NetworkFailure', () {
    final e = DioException(requestOptions: req, type: DioExceptionType.connectionError);
    expect(mapDioError(e), isA<NetworkFailure>());
  });

  test('InMemoryTokenStorage', () async {
    final s = InMemoryTokenStorage();
    expect(await s.read(), isNull);
    await s.write(const AuthTokens(accessToken: 'a', refreshToken: 'r'));
    expect((await s.read())!.refreshToken, 'r');
    await s.clear();
    expect(await s.read(), isNull);
  });
}
