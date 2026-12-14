import 'package:factory_data/factory_data.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'assessment/assessment_page.dart';
import 'auth/auth_pages.dart';
import 'curriculum/curriculum_pages.dart';
import 'data/data.dart';
import 'home/home_page.dart';
import 'onboarding/onboarding_page.dart';
import 'profile/profile_pages.dart';
import 'recordings/recordings_page.dart';
import 'records/records_page.dart';
import 'session/session_pages.dart';
import 'shell/main_shell.dart';
import 'weekly/weekly_check_page.dart';
import 'words/words_pages.dart';

/// 화면 경로 (PRD 5장)
///
/// | 경로 | 화면 |
/// |---|---|
/// | /splash | S01 스플래시 |
/// | /welcome, /signup, /login | S02–S04 |
/// | /onboarding | S05–S07 |
/// | /home, /curriculum, /words, /records, /profile | 하단 5탭 |
/// | /curriculum/week/:weekNo | S12 주차 상세 |
/// | /words/:id | S34 단어 상세 |
/// | /day/:code | L00 하루 세션 (전체 화면) |
/// | /day/:code/step/:step | L01–L14 (step = 서버 step 값) |
/// | /day/:code/done | L15 세션 완료 |
/// | /week/:weekNo/check | W01 주간 말하기 점검 |
/// | /week/:weekNo/assessment | M01 월간·최종 말하기 평가 → 결과(M02 수료) |
/// | /assessments | S41 평가 기록 |
/// | /review | S31 복습 퀴즈 → S32 결과 |
/// | /settings, /guide | S51 설정, 학습 방법 다시 보기 |
/// | /recordings?filter=today | S42 녹음 보관함 (기기 로컬) |
const _authPaths = {'/welcome', '/signup', '/login'};

/// redirect 판단(테스트용으로 분리)
String? decideRedirect({
  required AsyncValue<AuthUser?> auth,
  required AsyncValue<WorkoutSettings>? settings,
  required String location,
  bool restored = false,
}) {
  final atSplash = location == '/splash';
  if (!auth.hasValue && !restored) {
    // 처음 로그인 상태 복원 중(또는 복원 실패)
    return atSplash ? null : '/splash';
  }
  // 복원이 한 번 끝난 뒤의 로딩·에러(로그인 시도 중, 비밀번호 틀림)는 로그아웃 상태로 본다.
  final user = auth.hasValue ? auth.value : null;
  if (user == null) {
    return _authPaths.contains(location) ? null : '/welcome';
  }
  final s = settings;
  if (s == null || !s.hasValue) {
    return atSplash ? null : '/splash';
  }
  final onboarded = s.requireValue.onboarded;
  if (!onboarded) return location == '/onboarding' ? null : '/onboarding';
  if (atSplash || _authPaths.contains(location) || location == '/onboarding') return '/home';
  return null;
}

final _rootKey = GlobalKey<NavigatorState>();

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<int>(0);
  ref.onDispose(refresh.dispose);
  var restored = false;
  ref.listen(authControllerProvider, (prev, next) {
    if (next.hasValue && !next.isLoading) restored = true;
    // 로그인 시도 중(로딩)에는 화면을 바꾸지 않는다
    if (restored && next.isLoading) return;
    refresh.value++;
    // 로그인 직후 못 보낸 녹음 메타데이터 재전송
    final uid = next.value?.id;
    if (uid != null && prev?.value?.id != uid) {
      ref.read(recordingSyncProvider).syncPending(userId: uid).catchError((_) => 0);
    }
  });
  ref.listen(workoutSettingsProvider, (_, _) => refresh.value++);

  final router = GoRouter(
    navigatorKey: _rootKey,
    initialLocation: '/splash',
    refreshListenable: refresh,
    redirect: (context, state) {
      final auth = ref.read(authControllerProvider);
      if (auth.hasValue && !auth.isLoading) restored = true;
      final user = auth.hasValue ? auth.value : null;
      return decideRedirect(
        auth: auth,
        settings: user == null ? null : ref.read(workoutSettingsProvider),
        location: state.matchedLocation,
        restored: restored,
      );
    },
    routes: [
      GoRoute(path: '/splash', builder: (_, _) => const SplashPage()),
      GoRoute(path: '/welcome', builder: (_, _) => const WelcomePage()),
      GoRoute(path: '/signup', builder: (_, _) => const SignUpPage()),
      GoRoute(path: '/login', builder: (_, _) => const LoginPage()),
      GoRoute(path: '/onboarding', builder: (_, _) => const OnboardingPage()),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => MainShell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [GoRoute(path: '/home', builder: (_, _) => const HomePage())]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/curriculum',
              builder: (_, _) => const CurriculumPage(),
              routes: [
                GoRoute(
                  path: 'week/:weekNo',
                  builder: (_, s) => WeekDetailPage(weekNo: int.tryParse(s.pathParameters['weekNo']!) ?? 1),
                ),
              ],
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/words',
              builder: (_, _) => const WordsPage(),
              routes: [
                GoRoute(path: ':id', builder: (_, s) => WordDetailPage(id: s.pathParameters['id']!)),
              ],
            ),
          ]),
          StatefulShellBranch(routes: [GoRoute(path: '/records', builder: (_, _) => const RecordsPage())]),
          StatefulShellBranch(routes: [GoRoute(path: '/profile', builder: (_, _) => const ProfilePage())]),
        ],
      ),
      // 학습 화면은 탭 위에 전체 화면으로(하단 탭 숨김)
      GoRoute(
        path: '/day/:code',
        parentNavigatorKey: _rootKey,
        builder: (_, s) => DaySessionPage(dayCode: s.pathParameters['code']!),
        routes: [
          GoRoute(
            path: 'step/:step',
            parentNavigatorKey: _rootKey,
            builder: (_, s) {
              final step = StepKey.fromWire(s.pathParameters['step']);
              final code = s.pathParameters['code']!;
              if (step == null) return DaySessionPage(dayCode: code);
              return StepPage(dayCode: code, step: step);
            },
          ),
          GoRoute(
            path: 'done',
            parentNavigatorKey: _rootKey,
            builder: (_, s) => SessionCompletePage(
              dayCode: s.pathParameters['code']!,
              result: s.extra is DayCompleteResult ? s.extra! as DayCompleteResult : null,
            ),
          ),
        ],
      ),
      GoRoute(
        path: '/week/:weekNo/check',
        parentNavigatorKey: _rootKey,
        builder: (_, s) => WeeklyCheckPage(weekNo: int.tryParse(s.pathParameters['weekNo']!) ?? 1),
      ),
      GoRoute(
        path: '/week/:weekNo/assessment',
        parentNavigatorKey: _rootKey,
        builder: (_, s) => AssessmentPage(weekNo: int.tryParse(s.pathParameters['weekNo']!) ?? 4),
      ),
      GoRoute(path: '/assessments', parentNavigatorKey: _rootKey, builder: (_, _) => const AssessmentHistoryPage()),
      GoRoute(path: '/review', parentNavigatorKey: _rootKey, builder: (_, _) => const ReviewQuizPage()),
      GoRoute(path: '/settings', parentNavigatorKey: _rootKey, builder: (_, _) => const SettingsPage()),
      GoRoute(path: '/guide', parentNavigatorKey: _rootKey, builder: (_, _) => const GuidePage()),
      GoRoute(
        path: '/recordings',
        parentNavigatorKey: _rootKey,
        builder: (_, s) => RecordingsPage(initialFilter: RecordingFilter.fromWire(s.uri.queryParameters['filter'])),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
