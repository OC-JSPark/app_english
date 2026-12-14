import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// 하단 5탭: 홈 / 커리큘럼 / 단어장 / 기록 / 프로필
class MainShell extends StatelessWidget {
  const MainShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: shell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: shell.currentIndex,
        onDestinationSelected: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
        destinations: const [
          NavigationDestination(key: ValueKey('nav-home'), icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: '홈'),
          NavigationDestination(key: ValueKey('nav-curriculum'), icon: Icon(Icons.map_outlined), selectedIcon: Icon(Icons.map), label: '커리큘럼'),
          NavigationDestination(key: ValueKey('nav-words'), icon: Icon(Icons.menu_book_outlined), selectedIcon: Icon(Icons.menu_book), label: '단어장'),
          NavigationDestination(key: ValueKey('nav-records'), icon: Icon(Icons.insights_outlined), selectedIcon: Icon(Icons.insights), label: '기록'),
          NavigationDestination(key: ValueKey('nav-profile'), icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: '프로필'),
        ],
      ),
    );
  }
}
