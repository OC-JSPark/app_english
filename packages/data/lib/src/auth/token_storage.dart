import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/auth_session.dart';

/// 토큰 저장소. 실제 앱은 [SecureTokenStorage], 테스트는 [InMemoryTokenStorage].
abstract interface class TokenStorage {
  Future<AuthTokens?> read();
  Future<void> write(AuthTokens tokens);
  Future<void> clear();
}

/// 기기 보안 저장소(iOS Keychain / Android Keystore)에 토큰을 보관한다.
class SecureTokenStorage implements TokenStorage {
  SecureTokenStorage({required String appId, FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage(),
        _accessKey = '$appId.access_token',
        _refreshKey = '$appId.refresh_token';

  final FlutterSecureStorage _storage;
  final String _accessKey;
  final String _refreshKey;

  @override
  Future<AuthTokens?> read() async {
    final access = await _storage.read(key: _accessKey);
    final refresh = await _storage.read(key: _refreshKey);
    if (access == null || refresh == null) return null;
    return AuthTokens(accessToken: access, refreshToken: refresh);
  }

  @override
  Future<void> write(AuthTokens tokens) async {
    await _storage.write(key: _accessKey, value: tokens.accessToken);
    await _storage.write(key: _refreshKey, value: tokens.refreshToken);
  }

  @override
  Future<void> clear() async {
    await _storage.delete(key: _accessKey);
    await _storage.delete(key: _refreshKey);
  }
}

/// 메모리에만 저장 (테스트용)
class InMemoryTokenStorage implements TokenStorage {
  AuthTokens? _tokens;

  @override
  Future<AuthTokens?> read() async => _tokens;

  @override
  Future<void> write(AuthTokens tokens) async => _tokens = tokens;

  @override
  Future<void> clear() async => _tokens = null;
}
