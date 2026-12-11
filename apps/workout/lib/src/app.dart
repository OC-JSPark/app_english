import 'package:factory_ui/factory_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'brand.dart';
import 'router.dart';

class WorkoutApp extends StatelessWidget {
  const WorkoutApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: workoutBrand.name,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(brand: workoutBrand),
      darkTheme: AppTheme.dark(brand: workoutBrand),
      themeMode: ThemeMode.light,
      routerConfig: appRouter,
    );
  }
}
