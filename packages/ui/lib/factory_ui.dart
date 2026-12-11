/// 공장 공통 디자인.
///
/// 앱은 `AppTheme.light(brand: ...)`로 테마를 만들고,
/// 화면에서는 `AppButton`, `AppCard` 같은 공통 위젯을 쓴다.
/// 앱마다 다른 것은 [AppBrand](브랜드 색·폰트) 하나뿐이다.
library;

export 'src/brand.dart';
export 'src/theme.dart';
export 'src/tokens.dart';
export 'src/widgets/app_button.dart';
export 'src/widgets/app_card.dart';
export 'src/widgets/empty_state.dart';
