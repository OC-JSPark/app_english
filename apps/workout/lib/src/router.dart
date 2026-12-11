import 'package:go_router/go_router.dart';

import 'home_page.dart';

/// 화면 경로. 기능 개발 시 여기에 화면을 추가한다.
final appRouter = GoRouter(
  routes: [
    GoRoute(path: '/', builder: (context, state) => const HomePage()),
  ],
);
