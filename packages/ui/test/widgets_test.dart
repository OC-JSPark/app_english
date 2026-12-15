import 'package:factory_ui/factory_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _wrap(Widget child) => MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(body: child),
    );

void main() {
  group('WeekCheckStrip', () {
    test('statesFor: 완료/오늘/미래/놓친 날을 구분한다', () {
      final monday = DateTime(2026, 12, 7);
      final dates = [for (var i = 0; i < 7; i++) monday.add(Duration(days: i))];
      final states = WeekCheckStrip.statesFor(
        dates: dates,
        doneDates: {DateTime(2026, 12, 7, 15), DateTime(2026, 12, 9)},
        today: DateTime(2026, 12, 10, 9),
      );
      expect(states, [
        DayCheckState.done,
        DayCheckState.missed,
        DayCheckState.done,
        DayCheckState.today,
        DayCheckState.future,
        DayCheckState.future,
        DayCheckState.future,
      ]);
    });

    testWidgets('완료한 날에는 체크 아이콘이 그려진다', (tester) async {
      await tester.pumpWidget(_wrap(const WeekCheckStrip(states: [
        DayCheckState.done,
        DayCheckState.done,
        DayCheckState.today,
        DayCheckState.future,
        DayCheckState.future,
        DayCheckState.future,
        DayCheckState.future,
      ])));
      expect(find.byIcon(Icons.check), findsNWidgets(2));
      expect(find.text('월'), findsOneWidget);
      expect(find.byKey(const ValueKey('day-today')), findsOneWidget);
    });
  });

  testWidgets('ProgressDots: 점 개수와 의미 라벨', (tester) async {
    await tester.pumpWidget(_wrap(const ProgressDots(count: 3, filled: 2)));
    expect(find.bySemanticsLabel('진행 2 / 3'), findsOneWidget);
  });

  testWidgets('StepFormScaffold: onNext가 null이면 CTA가 꺼진다', (tester) async {
    var back = 0;
    await tester.pumpWidget(MaterialApp(
      home: StepFormScaffold(
        stepCount: 3,
        currentStep: 1,
        body: const Text('본문'),
        ctaLabel: '다음',
        onNext: null,
        onBack: () => back++,
      ),
    ));
    final button = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(button.onPressed, isNull);
    await tester.tap(find.byTooltip('뒤로'));
    expect(back, 1);
  });

  testWidgets('StepFormScaffold: 키보드가 올라오면 CTA가 키보드 위로 올라간다', (tester) async {
    tester.view.viewInsets = const FakeViewPadding(bottom: 900); // 물리 픽셀(기본 devicePixelRatio 3 → 300)
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(const MaterialApp(
      home: StepFormScaffold(stepCount: 3, currentStep: 2, body: TextField(), ctaLabel: '학습 시작하기', onNext: null),
    ));
    final screenH = tester.view.physicalSize.height / tester.view.devicePixelRatio;
    expect(tester.getRect(find.byType(FilledButton)).bottom, lessThanOrEqualTo(screenH - 300));
  });

  testWidgets('ChipFilterBar: 칩을 누르면 선택이 바뀐다', (tester) async {
    String? picked;
    await tester.pumpWidget(_wrap(ChipFilterBar<String>(
      options: const ['전체', 'P1', 'P2'],
      selected: '전체',
      labelOf: (s) => s,
      onSelected: (s) => picked = s,
    )));
    await tester.tap(find.text('P2'));
    expect(picked, 'P2');
  });

  testWidgets('StepListTile: 잠긴 스텝은 눌리지 않는다', (tester) async {
    var taps = 0;
    await tester.pumpWidget(_wrap(Column(children: [
      StepListTile(number: 'S1', title: '단어', state: StepTileState.locked, onTap: () => taps++),
      StepListTile(number: 'S2', title: '예문', state: StepTileState.done, onTap: () => taps++),
    ])));
    await tester.tap(find.text('단어'));
    expect(taps, 0);
    await tester.tap(find.text('예문'));
    expect(taps, 1);
    expect(find.byIcon(Icons.lock_outline), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
  });

  testWidgets('MultipleChoiceList: 채점 후 정답·오답 표시, 더 누를 수 없다', (tester) async {
    final chosen = <int>[];
    await tester.pumpWidget(_wrap(MultipleChoiceList(
      choices: const ['a', 'b', 'c', 'd'],
      onChosen: chosen.add,
    )));
    await tester.tap(find.text('b'));
    expect(chosen, [1]);

    await tester.pumpWidget(_wrap(MultipleChoiceList(
      choices: const ['a', 'b', 'c', 'd'],
      chosenIndex: 1,
      correctIndex: 2,
      onChosen: chosen.add,
    )));
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(find.byIcon(Icons.cancel), findsOneWidget);
    await tester.tap(find.text('d'));
    expect(chosen, [1]);
  });

  testWidgets('CountdownRing: 시간이 다 되면 onFinished', (tester) async {
    var done = 0;
    await tester.pumpWidget(_wrap(CountdownRing(
      duration: const Duration(seconds: 2),
      onFinished: () => done++,
    )));
    expect(find.text('2'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('1'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1100));
    expect(done, 1);
  });

  testWidgets('CountdownRing: running=false면 멈춘다', (tester) async {
    await tester.pumpWidget(_wrap(const CountdownRing(
      duration: Duration(seconds: 5),
      running: false,
    )));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('5'), findsOneWidget);
  });

  testWidgets('showTypeToConfirmDialog: 입력이 일치해야 확인이 켜진다', (tester) async {
    bool? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            result = await showTypeToConfirmDialog(
              context: context,
              title: '계정 삭제',
              message: '이메일을 입력하세요',
              expected: 'me@example.com',
            );
          },
          child: const Text('열기'),
        ),
      ),
    ));
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    TextButton deleteButton() =>
        tester.widget<TextButton>(find.widgetWithText(TextButton, '삭제'));
    expect(deleteButton().onPressed, isNull);
    await tester.enterText(find.byKey(const ValueKey('type-confirm-field')), 'Me@Example.com ');
    await tester.pump();
    expect(deleteButton().onPressed, isNotNull);
    await tester.tap(find.text('삭제'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });

  testWidgets('StatusBadge·StatTile·MonthCalendar·MiniBarChart가 그려진다', (tester) async {
    await tester.pumpWidget(_wrap(ListView(children: [
      const StatusBadge(label: '통과', tone: BadgeTone.success),
      const StatTile(label: '연속', value: '3일'),
      MonthCalendar(
        markedDates: {DateTime(2026, 12, 1), DateTime(2026, 12, 2)},
        initialMonth: DateTime(2026, 12),
      ),
      const MiniBarChart(values: [50, 90], threshold: 80),
    ])));
    expect(find.text('통과'), findsOneWidget);
    expect(find.text('3일'), findsOneWidget);
    expect(find.text('2026년 12월 · 2일'), findsOneWidget);
    await tester.tap(find.byTooltip('이전 달'));
    await tester.pump();
    expect(find.text('2026년 11월 · 0일'), findsOneWidget);
  });

  testWidgets('MiniBarChart 막대는 바닥에서 올라가고 폭이 제한된다', (tester) async {
    await tester.pumpWidget(_wrap(const Center(
      child: SizedBox(width: 300, child: MiniBarChart(values: [50], height: 100)),
    )));
    final chart = tester.getRect(find.byType(MiniBarChart));
    final bar = tester.getRect(find.descendant(of: find.byType(MiniBarChart), matching: find.byType(Container)).first);
    expect(bar.height, 50);
    expect(bar.bottom, chart.bottom); // 예전엔 위쪽에 붙어 그려졌다
    expect(bar.width, lessThanOrEqualTo(28));
  });

  testWidgets('MiniLineChart는 x축 라벨과 마지막 값 의미를 보여 준다', (tester) async {
    await tester.pumpWidget(_wrap(const SizedBox(
      width: 300,
      child: MiniLineChart(values: [2.25, 2.75], labels: ['W4', 'W8'], threshold: 2.5),
    )));
    expect(find.text('W4'), findsOneWidget);
    expect(find.text('W8'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('W8 2.8')), findsOneWidget);
  });

  testWidgets('PairedBarChart는 범례·값 라벨을 그리고 값에 비례한 막대를 그린다', (tester) async {
    await tester.pumpWidget(_wrap(const SizedBox(
      width: 320,
      child: PairedBarChart(
        labels: ['유창성', '정확성'],
        before: [2, null],
        after: [4, 3],
        beforeLabel: '1차',
        afterLabel: '최종',
      ),
    )));
    expect(find.text('1차'), findsOneWidget);
    expect(find.text('최종'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
    expect(find.text('-'), findsOneWidget); // 값 없는 막대
    expect(find.bySemanticsLabel('유창성: 1차 2, 최종 4'), findsOneWidget);
  });
}
