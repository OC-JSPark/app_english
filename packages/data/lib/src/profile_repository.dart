import 'package:dio/dio.dart';

import 'api/api_errors.dart';
import 'models/profile.dart';

/// Data API 예시: 내 프로필 읽기/수정. 새 데이터 API도 이 모양을 따라 만든다.
class ProfileRepository {
  ProfileRepository(this._dio);

  final Dio _dio;

  Future<Profile> fetchMine() async {
    try {
      final res = await _dio.get<Map<String, dynamic>>('/me/profile');
      return Profile.fromJson(res.data!);
    } catch (e) {
      throw mapDioError(e);
    }
  }

  Future<Profile> updateMine({required String displayName}) async {
    try {
      final res = await _dio.patch<Map<String, dynamic>>(
        '/me/profile',
        data: {'display_name': displayName},
      );
      return Profile.fromJson(res.data!);
    } catch (e) {
      throw mapDioError(e);
    }
  }
}
