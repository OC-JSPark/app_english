import 'dart:async';

import 'package:dio/dio.dart';
import 'package:factory_core/factory_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api/api_client.dart';
import 'api/auth_interceptor.dart';
import 'auth/auth_repository.dart';
import 'auth/token_storage.dart';
import 'models/auth_session.dart';
import 'profile_repository.dart';

/// 앱 환경값. **앱의 main()에서 반드시 override 한다.**
final appEnvProvider = Provider<AppEnv>(
  (ref) => throw UnimplementedError('appEnvProvider를 main()에서 override 하세요.'),
);

final tokenStorageProvider = Provider<TokenStorage>(
  (ref) => SecureTokenStorage(appId: ref.watch(appEnvProvider).appId),
);

BaseOptions _baseOptions(String baseUrl) => BaseOptions(
      baseUrl: baseUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 20),
      contentType: Headers.jsonContentType,
    );

/// 로그인 API용 Dio (토큰 없이 호출)
final authDioProvider = Provider<Dio>(
  (ref) => Dio(_baseOptions(ref.watch(appEnvProvider).authUrl)),
);

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepository(
    authDio: ref.watch(authDioProvider),
    storage: ref.watch(tokenStorageProvider),
    appId: ref.watch(appEnvProvider).appId,
    dataApiUrl: ref.watch(appEnvProvider).dataApiUrl,
  ),
);

/// Data API용 Dio (access token 자동 첨부 + 401 시 refresh)
final dataDioProvider = Provider<Dio>((ref) {
  final options = _baseOptions(ref.watch(appEnvProvider).dataApiUrl);
  return Dio(options)
    ..interceptors.add(
      AuthInterceptor(
        storage: ref.watch(tokenStorageProvider),
        authRepository: ref.watch(authRepositoryProvider),
        retryDio: Dio(options),
        onSessionExpired: () => ref.read(authControllerProvider.notifier).markSignedOut(),
      ),
    );
});

/// Data API 호출 래퍼([dataDioProvider] 사용). 앱별 Repository는 이것을 받는다.
final apiClientProvider = Provider<ApiClient>(
  (ref) => ApiClient(ref.watch(dataDioProvider)),
);

final profileRepositoryProvider = Provider<ProfileRepository>(
  (ref) => ProfileRepository(ref.watch(dataDioProvider)),
);

/// 로그인 상태. 값이 null이면 로그아웃 상태.
final authControllerProvider = AsyncNotifierProvider<AuthController, AuthUser?>(
  AuthController.new,
);

class AuthController extends AsyncNotifier<AuthUser?> {
  AuthRepository get _repo => ref.read(authRepositoryProvider);

  @override
  Future<AuthUser?> build() => _repo.restore();

  Future<void> signUp({required String email, required String password}) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(
      () async => (await _repo.signUp(email: email, password: password)).user,
    );
  }

  Future<void> signIn({required String email, required String password}) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(
      () async => (await _repo.signIn(email: email, password: password)).user,
    );
  }

  Future<void> signOut() async {
    await _repo.signOut();
    state = const AsyncData(null);
  }

  /// 계정 영구 삭제. 성공하면 로그아웃 상태(null)가 된다.
  ///
  /// 실패하면 [AppFailure]를 그대로 던지고 상태는 바꾸지 않는다(화면에서 에러 표시).
  /// 단, 세션 만료([UnauthorizedFailure])면 이미 토큰이 없으므로 로그아웃 상태로 바꾼 뒤 던진다.
  /// 기기에 남은 앱 데이터(녹음 등) 정리는 앱이 이 호출 성공 뒤에 한다.
  Future<void> deleteAccount() async {
    try {
      await _repo.deleteAccount();
    } on UnauthorizedFailure {
      state = const AsyncData(null);
      rethrow;
    }
    state = const AsyncData(null);
  }

  /// 토큰 갱신까지 실패했을 때 (인터셉터가 호출)
  void markSignedOut() => state = const AsyncData(null);
}
