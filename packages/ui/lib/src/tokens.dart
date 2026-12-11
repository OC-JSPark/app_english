import 'package:material_ui/material_ui.dart';

/// 간격(여백) 단위. 화면에서는 숫자 대신 이 값만 쓴다.
abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 48;
}

/// 모서리 둥글기
abstract final class AppRadius {
  static const double sm = 8;
  static const double md = 16;
  static const double lg = 24;
  static const double pill = 999;

  static BorderRadius get card => BorderRadius.circular(md);
  static BorderRadius get button => BorderRadius.circular(pill);
}

/// 브랜드 색과 무관하게 공통으로 쓰는 의미 색
abstract final class AppColors {
  static const success = Color(0xFF2E7D32);
  static const warning = Color(0xFFF9A825);
  static const danger = Color(0xFFC62828);
}
