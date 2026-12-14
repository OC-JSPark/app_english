import 'package:factory_data/factory_data.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workout/src/data/data.dart';
import 'package:workout/src/router.dart';

void main() {
  const user = AuthUser(id: 'u', email: 'a@b.c');
  const done = AsyncData(WorkoutSettings(onboarded: true));
  const notDone = AsyncData(WorkoutSettings());

  String? go(AsyncValue<AuthUser?> auth, AsyncValue<WorkoutSettings>? s, String loc, {bool restored = false}) =>
      decideRedirect(auth: auth, settings: s, location: loc, restored: restored);

  test('복원 중에는 스플래시', () {
    expect(go(const AsyncLoading(), null, '/home'), '/splash');
    expect(go(const AsyncLoading(), null, '/splash'), isNull);
  });

  test('로그아웃 → 웰컴, 인증 화면은 그대로', () {
    expect(go(const AsyncData(null), null, '/home'), '/welcome');
    expect(go(const AsyncData(null), null, '/day/W01D1'), '/welcome');
    expect(go(const AsyncData(null), null, '/login'), isNull);
  });

  test('로그인 시도 중·실패(복원 끝난 뒤)는 로그인 화면에 머문다', () {
    expect(go(const AsyncLoading(), null, '/login', restored: true), isNull);
    expect(go(AsyncError<AuthUser?>(Exception('401'), StackTrace.empty), null, '/login', restored: true), isNull);
  });

  test('온보딩 미완 → 온보딩', () {
    expect(go(const AsyncData(user), notDone, '/home'), '/onboarding');
    expect(go(const AsyncData(user), notDone, '/onboarding'), isNull);
  });

  test('로그인 + 온보딩 완료: 인증·스플래시·온보딩 화면에서 홈으로, 나머지는 그대로', () {
    expect(go(const AsyncData(user), done, '/login'), '/home');
    expect(go(const AsyncData(user), done, '/splash'), '/home');
    expect(go(const AsyncData(user), done, '/onboarding'), '/home');
    expect(go(const AsyncData(user), done, '/curriculum/week/1'), isNull);
  });

  test('설정을 불러오는 중이면 스플래시', () {
    expect(go(const AsyncData(user), const AsyncLoading(), '/home'), '/splash');
  });
}
