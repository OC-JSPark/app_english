import 'package:flutter_test/flutter_test.dart';
import 'package:workout/src/drill/drill_player.dart';
import 'package:workout/src/drill/record_panel.dart';
import 'package:workout/src/drill/role_play.dart';

void main() {
  group('DrillController', () {
    test('모델 → gap(모델 길이 × 배율, 최소 1.5초) → 회차 증가, 수동 모드는 대기', () async {
      final waits = <Duration>[];
      final played = <String>[];
      var finished = false;
      final c = DrillController(
        plan: ['a', 'b a', 'c b a'],
        playModel: (t) async => played.add(t),
        gapFactor: 1.5,
        wait: (d) async => waits.add(d),
        onFinished: () => finished = true,
      );
      await c.playNext();
      expect(c.done, 1);
      expect(c.phase, DrillPhase.waiting);
      expect(waits.single, const Duration(milliseconds: 1500)); // 모델이 거의 0초 → 최소값
      await c.playNext();
      await c.playNext();
      expect(played, ['a', 'b a', 'c b a']);
      expect(c.phase, DrillPhase.done);
      expect(finished, isTrue);
    });

    test('자동 모드는 입력 없이 끝까지 진행', () async {
      final c = DrillController(
        plan: List.filled(3, 'x'),
        playModel: (_) async {},
        auto: true,
        wait: (_) async {},
      );
      await c.playNext();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(c.isFinished, isTrue);
    });

    test('initialDone으로 이어 하기', () {
      final c = DrillController(plan: List.filled(3, 'x'), playModel: (_) async {}, initialDone: 3);
      expect(c.phase, DrillPhase.done);
    });
  });

  group('RolePlayController', () {
    const lines = [
      DialogueLineView(id: '1', seq: 1, speaker: 'A', textEn: 'Hi, I am Tom.', textKo: ''),
      DialogueLineView(id: '2', seq: 2, speaker: 'B', textEn: 'Nice to meet you.', textKo: ''),
      DialogueLineView(id: '3', seq: 3, speaker: 'A', textEn: 'Where are you from?', textKo: ''),
    ];

    test('상대 줄은 TTS, 내 줄은 gap 대기, 전체가 하나의 녹음', () async {
      final events = <String>[];
      final c = RolePlayController(
        lines: lines,
        myRole: 'B',
        speak: (l) async => events.add('speak:${l.id}'),
        wait: (d) async => events.add('wait:${d.inMilliseconds >= 1500}'),
        startRecording: () async => events.add('rec-start'),
        stopRecording: () async {
          events.add('rec-stop');
          return const RecordingTake(id: 'r', path: '/x.m4a', duration: Duration(seconds: 9));
        },
      );
      await c.start();
      expect(events, ['rec-start', 'speak:1', 'wait:true', 'speak:3', 'rec-stop']);
      expect(c.phase, RolePlayPhase.finished);
      expect(c.take?.id, 'r');
    });

    test('일시정지하면 다음 줄로 가지 않고, 재개하면 이어 간다', () async {
      final spoken = <String>[];
      late RolePlayController c;
      c = RolePlayController(
        lines: lines,
        myRole: 'B',
        speak: (l) async {
          spoken.add(l.id);
          if (l.id == '1') c.pause();
        },
        wait: (_) async {},
      );
      final run = c.start();
      await Future<void>.delayed(Duration.zero);
      expect(c.phase, RolePlayPhase.paused);
      expect(spoken, ['1']);
      c.resume();
      await run;
      expect(spoken, ['1', '3']);
    });

    test('텍스트 모드: Day 1–2 전체, 3–4 뜻만, 5 끔', () {
      expect(RoleTextMode.forDay(1), RoleTextMode.full);
      expect(RoleTextMode.forDay(2), RoleTextMode.full);
      expect(RoleTextMode.forDay(3), RoleTextMode.meaning);
      expect(RoleTextMode.forDay(4), RoleTextMode.meaning);
      expect(RoleTextMode.forDay(5), RoleTextMode.off);
    });
  });
}
