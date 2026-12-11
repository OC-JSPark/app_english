import 'package:factory_ui/factory_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workout/src/brand.dart';
import 'package:workout/src/home_page.dart';

void main() {
  testWidgets('빈 시작 화면이 공통 테마로 그려진다', (tester) async {
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light(brand: workoutBrand), home: const HomePage()),
    );
    expect(find.text('앱 공장 뼈대 준비 완료'), findsOneWidget);
    expect(find.byType(AppButton), findsOneWidget);
  });
}
