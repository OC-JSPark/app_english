import 'package:factory_ui/factory_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'brand.dart';

/// 빈 시작 화면 (공장 뼈대 확인용). 공통 테마와 공통 위젯이 적용된 상태.
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(workoutBrand.name)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: AppCard(
            child: EmptyState(
              icon: Icons.construction_outlined,
              title: '앱 공장 뼈대 준비 완료',
              message: '공통 테마(packages/ui)가 적용된 빈 화면입니다.\n이제 기능을 만들 차례예요.',
              action: AppButton(label: '시작하기', onPressed: () {}),
            ),
          ),
        ),
      ),
    );
  }
}
