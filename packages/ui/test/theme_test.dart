import 'package:factory_ui/factory_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('브랜드 색으로 Material 3 테마를 만든다', () {
    const brand = AppBrand(name: 'Test', seedColor: Color(0xFF00AA00));
    final theme = AppTheme.light(brand: brand);
    expect(theme.useMaterial3, isTrue);
    expect(theme.colorScheme.brightness, Brightness.light);
  });

  testWidgets('AppButton: isLoading이면 눌리지 않는다', (tester) async {
    var tapped = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: AppButton(label: '저장', isLoading: true, onPressed: () => tapped++),
        ),
      ),
    );
    await tester.tap(find.byType(FilledButton));
    expect(tapped, 0);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });
}
