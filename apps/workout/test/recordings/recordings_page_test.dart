import 'dart:async';

import 'package:factory_core/factory_core.dart';
import 'package:factory_data/factory_data.dart';
import 'package:factory_ui/factory_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workout/src/brand.dart';
import 'package:workout/src/data/data.dart';
import 'package:workout/src/drill/audio.dart';
import 'package:workout/src/recordings/recordings_page.dart';

import '../helpers.dart';

/// 재생 요청을 기록하고, [finish]를 부를 때까지 재생 중으로 남는 가짜
class _HoldingPlayback implements PlaybackService {
  final played = <String>[];
  Completer<void>? _c;
  int stops = 0;

  @override
  Future<void> playFile(String path) {
    played.add(path);
    _c = Completer<void>();
    return _c!.future;
  }

  @override
  Future<void> stop() async {
    stops++;
    if (_c != null && !_c!.isCompleted) _c!.complete();
  }
}

Recording _rec(
  String id, {
  StepKey? step = StepKey.dialogueMimmem,
  String? dayCode = 'W01D2',
  DateTime? at,
  String? textEn,
  Map<String, dynamic>? meta,
  RecordingContext context = RecordingContext.step,
  SpeakingRefType? refType,
  String userId = 'u1',
}) =>
    Recording(
      id: id,
      userId: userId,
      context: context,
      step: step,
      refType: refType,
      dayCode: dayCode,
      weekNo: 1,
      meta: meta,
      textEn: textEn,
      filePath: '/rec/$id.m4a',
      durationMs: 42000,
      createdAt: at ?? DateTime.now(),
    );

Future<InMemoryRecordingStore> _pump(
  WidgetTester tester,
  List<Recording> rows, {
  PlaybackService? playback,
  RecordingFilter filter = RecordingFilter.all,
}) async {
  final store = InMemoryRecordingStore();
  for (final r in rows) {
    await store.upsert(r);
  }
  // helpers.pumpPage는 재생 서비스를 이미 가짜로 바꾸므로(두 번 override 불가) 여기서 직접 띄운다.
  await tester.binding.setSurfaceSize(const Size(420, 1600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(ProviderScope(
    overrides: [
      appEnvProvider.overrideWithValue(
        const AppEnv(appId: 'workout', authUrl: 'http://127.0.0.1:9/v1/auth', dataApiUrl: 'http://127.0.0.1:9/v1'),
      ),
      authControllerProvider.overrideWith(FakeAuth.new),
      playbackServiceProvider.overrideWithValue(playback ?? FakePlayback()),
      recordingStoreProvider.overrideWithValue(store),
      recordingFileExistsProvider.overrideWithValue((p) async => !p.contains('missing')),
    ],
    child: MaterialApp(theme: AppTheme.light(brand: workoutBrand), home: RecordingsPage(initialFilter: filter)),
  ));
  await tester.pumpAndSettle();
  return store;
}

void main() {
  testWidgets('녹음 보관함: 녹음이 없으면 빈 상태와 기기 저장 안내', (tester) async {
    await _pump(tester, []);
    expect(find.text('녹음 보관함'), findsOneWidget);
    expect(find.text('녹음은 이 기기에만 저장됩니다. 앱을 삭제하면 함께 지워집니다.'), findsOneWidget);
    expect(find.text('아직 녹음이 없어요'), findsOneWidget);
  });

  testWidgets('녹음 보관함: 날짜·Week·Day로 묶고 스텝 이름·태그·길이를 보여 준다', (tester) async {
    final now = DateTime.now();
    await _pump(tester, [
      _rec('a', at: now, step: StepKey.retell, textEn: 'I tried something new.'),
      _rec('b', at: now.subtract(const Duration(days: 3)), dayCode: 'W01D1', meta: {'role': 'B'}),
      _rec('c', at: now.subtract(const Duration(days: 3, minutes: 1)), dayCode: 'W01D1', userId: 'other'),
    ]);
    expect(find.text('Week 1 · Day 2'), findsOneWidget);
    expect(find.text('Week 1 · Day 1'), findsOneWidget);
    expect(find.text('S7 내 말로 재구성'), findsOneWidget);
    expect(find.text('S3 대화문 Mim-Mem'), findsOneWidget); // 다른 사용자 녹음(c)은 안 보인다
    expect(find.text('“I tried something new.”'), findsOneWidget);
    expect(find.text('B 역할'), findsOneWidget);
    expect(find.textContaining('0:42'), findsNWidgets(2));
  });

  testWidgets('녹음 보관함: 칩 필터(오늘)와 조건에 맞는 녹음이 없을 때', (tester) async {
    final now = DateTime.now();
    await _pump(tester, [
      _rec('a', at: now, step: StepKey.retell),
      _rec('b', at: now.subtract(const Duration(days: 2)), dayCode: 'W01D1'),
    ]);
    await tester.tap(find.widgetWithText(ChoiceChip, '오늘'));
    await tester.pumpAndSettle();
    expect(find.text('S7 내 말로 재구성'), findsOneWidget);
    expect(find.text('S3 대화문 Mim-Mem'), findsNothing);

    await tester.tap(find.widgetWithText(ChoiceChip, '롤플레이'));
    await tester.pumpAndSettle();
    expect(find.text('이 조건에 맞는 녹음이 없어요'), findsOneWidget);
  });

  testWidgets('녹음 보관함: ?filter=today로 열면 오늘만', (tester) async {
    final now = DateTime.now();
    await _pump(tester, [
      _rec('a', at: now, step: StepKey.retell),
      _rec('b', at: now.subtract(const Duration(days: 2)), dayCode: 'W01D1'),
    ], filter: RecordingFilter.fromWire('today'));
    expect(find.text('S7 내 말로 재구성'), findsOneWidget);
    expect(find.text('S3 대화문 Mim-Mem'), findsNothing);
  });

  testWidgets('녹음 보관함: 재생 → 정지 토글', (tester) async {
    final playback = _HoldingPlayback();
    await _pump(tester, [_rec('a')], playback: playback);
    await tester.tap(find.byKey(const ValueKey('recording-play-a')));
    await tester.pump();
    expect(playback.played, ['/rec/a.m4a']);
    expect(find.byIcon(Icons.stop_circle_outlined), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('recording-play-a')));
    await tester.pumpAndSettle();
    expect(playback.stops, greaterThan(0));
    expect(find.byIcon(Icons.play_circle_outline), findsOneWidget);
  });

  testWidgets('녹음 보관함: 파일이 없으면 표시하고 재생을 막는다(삭제는 된다)', (tester) async {
    final playback = _HoldingPlayback();
    final r = Recording(
      id: 'm',
      userId: 'u1',
      step: StepKey.impromptu,
      dayCode: 'W01D2',
      filePath: '/rec/missing.m4a',
      durationMs: 50000,
      createdAt: DateTime.now(),
    );
    await _pump(tester, [r], playback: playback);
    expect(find.textContaining('파일을 찾을 수 없어요'), findsOneWidget);
    final play = tester.widget<IconButton>(find.byKey(const ValueKey('recording-play-m')));
    expect(play.onPressed, isNull);
    expect(playback.played, isEmpty);
  });

  testWidgets('녹음 보관함: 삭제는 확인 후에만', (tester) async {
    final store = await _pump(tester, [_rec('a')]);

    await tester.tap(find.byKey(const ValueKey('recording-delete-a')));
    await tester.pumpAndSettle();
    expect(find.text('이 녹음을 삭제할까요?'), findsOneWidget);
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(await store.byId('a'), isNotNull);

    await tester.tap(find.byKey(const ValueKey('recording-delete-a')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '삭제'));
    await tester.pumpAndSettle();
    expect(await store.byId('a'), isNull);
    expect(find.text('아직 녹음이 없어요'), findsOneWidget);
  });

  testWidgets('녹음 보관함: 스와이프 삭제도 확인을 거친다', (tester) async {
    final store = await _pump(tester, [_rec('a')]);
    await tester.drag(find.byKey(const ValueKey('recording-a')), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(find.text('이 녹음을 삭제할까요?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '삭제'));
    await tester.pumpAndSettle();
    expect(await store.byId('a'), isNull);
    expect(find.text('아직 녹음이 없어요'), findsOneWidget);
  });

  group('필터·묶음 규칙', () {
    test('주간 점검 녹음은 대화문/롤플레이 필터에, 평가는 인터뷰에', () {
      final now = DateTime.now();
      final recite = _rec('r', step: null, context: RecordingContext.weeklyCheck, refType: SpeakingRefType.dialogue);
      final role = _rec('p', step: null, context: RecordingContext.weeklyCheck, refType: SpeakingRefType.dialogueRole);
      final interview = _rec('i', step: null, context: RecordingContext.assessment, refType: SpeakingRefType.question);
      expect(RecordingFilter.dialogue.matches(recite, now), isTrue);
      expect(RecordingFilter.roleplay.matches(role, now), isTrue);
      expect(RecordingFilter.interview.matches(interview, now), isTrue);
      expect(RecordingFilter.dialogue.matches(interview, now), isFalse);
      expect(recordingTitle(recite), '주간 말하기 점검 · 대화문 암송');
      expect(RecordingFilter.fromWire('nope'), RecordingFilter.all);
    });

    test('같은 날짜·같은 Day끼리 묶는다', () {
      final d = DateTime(2026, 12, 14, 9);
      final groups = groupRecordings([
        _rec('a', at: d.add(const Duration(hours: 2))),
        _rec('b', at: d),
        _rec('c', at: d, dayCode: 'W01D1'),
      ]);
      expect(groups, hasLength(2));
      expect(groups.first.title, '2026.12.14 (월)');
      expect(groups.first.subtitle, 'Week 1 · Day 2');
      expect([for (final r in groups.first.recordings) r.id], ['a', 'b']);
    });
  });
}
