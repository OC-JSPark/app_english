import 'package:dio/dio.dart';
import 'package:factory_core/factory_core.dart';

import '../api/api_errors.dart';
import '../models/auth_session.dart';
import 'token_storage.dart';

/// 로그인 API(`AUTH_URL`) 호출 담당. 계정 삭제(`DELETE {DATA_API_URL}/me`)도 여기서 한다.
class AuthRepository {
  AuthRepository({
    required Dio authDio,
    required this._storage,
    required this.appId,
    required this.dataApiUrl,
  }) : _dio = authDio;

  final Dio _dio;
  final TokenStorage _storage;
  final String appId;

  /// Data API 주소 (예: `http://10.0.2.2:8080/v1`). 계정 삭제에 쓴다.
  final String dataApiUrl;

  Future<AuthSession> signUp({required String email, required String password}) =>
      _authenticate('/signup', email, password);

  Future<AuthSession> signIn({required String email, required String password}) =>
      _authenticate('/login', email, password);

  Future<AuthSession> _authenticate(String path, String email, String password) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        path,
        data: {'app_id': appId, 'email': email, 'password': password},
      );
      final session = AuthSession.fromJson(res.data!);
      await _storage.write(session.tokens);
      return session;
    } catch (e) {
      throw mapDioError(e);
    }
  }

  /// 저장된 refresh token으로 새 토큰을 받는다. 실패하면 저장소를 비우고 null.
  Future<AuthTokens?> refresh() async {
    final current = await _storage.read();
    if (current == null) return null;
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/refresh',
        data: {'refresh_token': current.refreshToken},
      );
      final tokens = AuthTokens.fromJson(res.data!);
      await _storage.write(tokens);
      return tokens;
    } catch (e) {
      final failure = mapDioError(e);
      if (failure is UnauthorizedFailure || failure is ServerFailure) {
        await _storage.clear();
        return null;
      }
      throw failure;
    }
  }

  /// 로그인 상태 복원: 앱 시작 시 refresh를 시도해 사용자 정보를 받는다.
  Future<AuthUser?> restore() async {
    final current = await _storage.read();
    if (current == null) return null;
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/refresh',
        data: {'refresh_token': current.refreshToken},
      );
      final session = AuthSession.fromJson(res.data!);
      await _storage.write(session.tokens);
      return session.user;
    } catch (e) {
      final failure = mapDioError(e);
      if (failure is NetworkFailure) rethrow;
      await _storage.clear();
      return null;
    }
  }

  Future<void> signOut() async {
    final current = await _storage.read();
    await _storage.clear();
    if (current == null) return;
    try {
      await _dio.post<void>('/logout', data: {'refresh_token': current.refreshToken});
    } catch (_) {
      // 서버 폐기 실패해도 기기에서는 이미 로그아웃됨
    }
  }

  /// 계정 영구 삭제: `DELETE {DATA_API_URL}/me` (204) → 기기 토큰 삭제.
  ///
  /// - access token이 만료돼 401이면 한 번 refresh 후 다시 보낸다.
  /// - 성공하면 저장소가 비워져 로그아웃 상태가 된다.
  /// - 실패하면 [AppFailure]를 던지고 토큰은 그대로 둔다(로그인 유지).
  ///   refresh까지 실패하면 [UnauthorizedFailure] (이때는 refresh가 이미 토큰을 지웠다).
  Future<void> deleteAccount() async {
    final current = await _storage.read();
    if (current == null) throw const UnauthorizedFailure();
    final url = '${dataApiUrl.replaceFirst(RegExp(r'/+$'), '')}/me';

    Future<void> send(String accessToken) => _dio.delete<void>(
          url,
          options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
        );

    try {
      try {
        await send(current.accessToken);
      } on DioException catch (e) {
        if (e.response?.statusCode != 401) rethrow;
        final tokens = await refresh();
        if (tokens == null) throw const UnauthorizedFailure();
        await send(tokens.accessToken);
      }
    } catch (e) {
      throw mapDioError(e);
    }
    await _storage.clear();
  }
}
