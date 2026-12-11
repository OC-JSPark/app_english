import 'package:dio/dio.dart';
import 'package:factory_core/factory_core.dart';

import '../api/api_errors.dart';
import '../models/auth_session.dart';
import 'token_storage.dart';

/// 로그인 API(`AUTH_URL`) 호출 담당.
class AuthRepository {
  AuthRepository({
    required Dio authDio,
    required this._storage,
    required this.appId,
  }) : _dio = authDio;

  final Dio _dio;
  final TokenStorage _storage;
  final String appId;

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
}
