import 'package:material_ui/material_ui.dart';

/// 앱마다 바뀌는 디자인 값. 새 앱은 이것만 정하면 공통 테마가 완성된다.
@immutable
class AppBrand {
  const AppBrand({
    required this.name,
    required this.seedColor,
    this.fontFamily,
  });

  /// 앱 표시 이름
  final String name;

  /// 대표 색. Material 3 색 체계(ColorScheme)가 이 색에서 자동 생성된다.
  final Color seedColor;

  /// 글꼴 이름. null이면 기기 기본 글꼴.
  /// 글꼴 파일을 쓰려면 앱 pubspec.yaml의 `flutter: fonts:`에 등록한다.
  final String? fontFamily;

  /// 공장 기본 브랜드 (새 앱의 시작값)
  static const factoryDefault = AppBrand(
    name: 'App Factory',
    seedColor: Color(0xFF3D5AFE),
  );
}
