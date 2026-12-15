import 'package:factory_core/factory_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workout/src/data/data.dart';
import 'package:workout/src/home/home_page.dart';

import '../helpers.dart';

/// 오늘 Day를 끝낸 직후의 홈 응답: current_day는 이미 다음 Day(W01D2, 0/14)이고
/// 이번 주 체크에서 오늘 날짜가 done이다.
HomeSummary _home({required bool todayDone, String type = 'study', bool hasCurrent = true}) {
  final now = DateTime.now();
  final monday = Formatters.dateOnly(now).subtract(Duration(days: now.weekday - 1));
  return HomeSummary.fromJson({
    'onboarded': true,
    'current_day': hasCurrent
        ? {
            'code': 'W01D2',
            'week_no': 1,
            'day_no': 2,
            'type': type,
            'is_ready': true,
            'unit_title': '인사·자기소개',
            'phase_code': 'P1',
          }
        : null,
    'week_checks': [
      for (var i = 0; i < 7; i++)
        {
          'date': Formatters.ymd(monday.add(Duration(days: i))),
          'done': Formatters.ymd(monday.add(Duration(days: i))) == Formatters.localYmd() && todayDone,
        },
    ],
    'streak': {'current': todayDone ? 3 : 2, 'longest': 5},
    'today': type == 'study' && hasCurrent
        ? {
            'day_code': 'W01D2',
            'steps_done': 0,
            'steps_total': 14,
            'next_step': 'word_sound',
            'stages': [
              {'stage': 1, 'done': 0, 'total': 5},
              {'stage': 2, 'done': 0, 'total': 5},
              {'stage': 3, 'done': 0, 'total': 4},
            ],
          }
        : null,
    'review_due_count': 0,
    'today_words': const [],
  });
}

void main() {
  testWidgets('홈: 오늘 Day를 끝냈으면 "오늘 학습 완료!"와 요약, 녹음 다시 듣기, 다음 Day 미리 시작', (tester) async {
    await pumpPage(tester, const HomePage(), overrides: [
      homeProvider.overrideWith((ref) async => _home(todayDone: true)),
    ]);
    expect(find.text('오늘 학습 완료!'), findsOneWidget);
    expect(find.text('오늘 학습했나요?'), findsNothing);
    expect(find.text('이번 주 1일 학습했어요. 내일도 이어 가면 🔥 4일 연속이에요.'), findsOneWidget);
    expect(find.text('오늘 녹음 다시 듣기'), findsOneWidget);
    expect(find.text('다음 Day 미리 시작 (Week 1 · Day 2)'), findsOneWidget);
    expect(find.text('오늘 학습 시작'), findsNothing);
    // 다음 Day의 0/14 진행 바는 숨긴다
    expect(find.textContaining('다음: S1'), findsNothing);
  });

  testWidgets('홈: 아직 안 했으면 "오늘 학습했나요?"와 오늘 학습 시작', (tester) async {
    await pumpPage(tester, const HomePage(), overrides: [
      homeProvider.overrideWith((ref) async => _home(todayDone: false)),
    ]);
    expect(find.text('오늘 학습했나요?'), findsOneWidget);
    expect(find.text('오늘 학습 시작'), findsOneWidget);
    expect(find.text('오늘 녹음 다시 듣기'), findsNothing);
  });

  testWidgets('홈: 오늘 끝냈고 다음이 주간 점검이면 "미리 하기"', (tester) async {
    await pumpPage(tester, const HomePage(), overrides: [
      homeProvider.overrideWith((ref) async => _home(todayDone: true, type: 'weekly_check')),
    ]);
    expect(find.text('오늘 학습 완료!'), findsOneWidget);
    expect(find.text('주간 말하기 점검 미리 하기'), findsOneWidget);
  });

  testWidgets('홈: 오늘로 모든 Day를 끝냈으면 축하 문구', (tester) async {
    await pumpPage(tester, const HomePage(), overrides: [
      homeProvider.overrideWith((ref) async => _home(todayDone: true, hasCurrent: false)),
    ]);
    expect(find.text('오늘 학습 완료!'), findsOneWidget);
    expect(find.text('24주 과정을 모두 마쳤어요. 정말 수고했어요!'), findsOneWidget);
    expect(find.byKey(const ValueKey('home-graduation')), findsOneWidget); // 수료 화면으로 가는 길
  });

  test('isTodayDone: 오늘 날짜의 주간 체크로 판단한다', () {
    final h = _home(todayDone: true);
    expect(isTodayDone(h), isTrue);
    expect(isTodayDone(h, now: DateTime.now().add(const Duration(days: 30))), isFalse);
    expect(isTodayDone(_home(todayDone: false)), isFalse);
  });
}
