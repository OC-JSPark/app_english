import 'dart:async';

import 'package:factory_core/factory_core.dart';
import 'package:factory_data/factory_data.dart';
import 'package:factory_ui/factory_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workout/src/brand.dart';
import 'package:workout/src/data/data.dart';
import 'package:workout/src/drill/audio.dart';

/// 말하지 않는 TTS (호출만 기록)
class FakeTts implements TtsService {
  final spoken = <String>[];
  @override
  double rate = 1.0;
  @override
  Future<void> setRate(double r) async => rate = r;
  @override
  Future<void> speak(String text, {TtsVoice voice = TtsVoice.a}) async => spoken.add(text);
  @override
  Future<void> stop() async {}
}

class FakeRecorder implements RecorderService {
  bool permission = true;
  String? _path;
  @override
  Future<bool> ensurePermission() async => permission;
  @override
  Future<void> start(String path) async => _path = path;
  @override
  Future<RecordedAudio?> stop() async {
    final p = _path;
    _path = null;
    return p == null ? null : RecordedAudio(path: p, duration: const Duration(seconds: 40));
  }

  @override
  Future<void> cancel() async => _path = null;
  @override
  Future<void> openSettings() async {}
}

class FakePlayback implements PlaybackService {
  @override
  Future<void> playFile(String path) async {}
  @override
  Future<void> stop() async {}
}

class FakePaths implements RecordingPaths {
  @override
  Future<String> pathFor(String id) async => '/tmp/fake/$id.m4a';
  @override
  Future<Never> root() => throw UnimplementedError();
}

/// 로그인한 상태로 고정
class FakeAuth extends AuthController {
  FakeAuth([this.user = const AuthUser(id: 'u1', email: 'me@example.com')]);
  final AuthUser? user;
  @override
  Future<AuthUser?> build() async => user;
}

class FakeSettings extends WorkoutSettingsController {
  @override
  Future<WorkoutSettings> build() async => const WorkoutSettings(nickname: '민수', onboarded: true);
}

List<Override> baseOverrides({FakeTts? tts, FakeRecorder? recorder, bool auth = true}) => [
      appEnvProvider.overrideWithValue(
        const AppEnv(appId: 'workout', authUrl: 'http://127.0.0.1:9/v1/auth', dataApiUrl: 'http://127.0.0.1:9/v1'),
      ),
      ttsServiceProvider.overrideWithValue(tts ?? FakeTts()),
      recorderServiceProvider.overrideWithValue(recorder ?? FakeRecorder()),
      playbackServiceProvider.overrideWithValue(FakePlayback()),
      recordingPathsProvider.overrideWithValue(FakePaths()),
      if (auth) authControllerProvider.overrideWith(FakeAuth.new),
      workoutSettingsProvider.overrideWith(FakeSettings.new),
    ];

Future<void> pumpPage(WidgetTester tester, Widget page,
    {List<Override> overrides = const [], bool defaultAuth = true, FakeTts? tts}) async {
  await tester.binding.setSurfaceSize(const Size(420, 1600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(ProviderScope(
    overrides: [...baseOverrides(auth: defaultAuth, tts: tts), ...overrides],
    child: MaterialApp(theme: AppTheme.light(brand: workoutBrand), home: page),
  ));
  await tester.pump();
  await tester.pump();
}

/// W01D1 가짜 하루 콘텐츠 (서버 응답 모양)
Map<String, dynamic> dayJson({Map<String, Map<String, dynamic>> steps = const {}}) => {
      'day': {
        'code': 'W01D1',
        'week_no': 1,
        'day_no': 1,
        'type': 'study',
        'is_ready': true,
        'status': 'current',
        'unit_title': '인사·자기소개',
        'phase_code': 'P1',
        'completion_mode': false,
        'roleplay_text_mode': 'full',
      },
      'lexemes': [
        {
          'id': 'l1',
          'text': 'name',
          'ipa': '/neɪm/',
          'pos': 'n.',
          'meaning_ko': '이름',
          'example': {'en': 'My name is Mina.', 'ko': '제 이름은 미나예요.'},
        },
        {
          'id': 'l2',
          'text': 'work',
          'meaning_ko': '일하다',
          'example': {'en': 'I work at a bank.', 'ko': '저는 은행에서 일해요.'},
        },
      ],
      'dialogue': {
        'id': 'd1',
        'title': 'First meeting',
        'situation_ko': '처음 만난 두 사람',
        'role_a_name': 'Tom',
        'role_b_name': 'Mina',
        'total_lines': 12,
        'lines': [
          {'id': 'x1', 'seq': 1, 'speaker': 'A', 'text_en': 'Hi, I am Tom.', 'text_ko': '안녕, 난 톰이야.', 'is_new': true},
          {'id': 'x2', 'seq': 2, 'speaker': 'B', 'text_en': "Nice to meet you, I'm Mina.", 'text_ko': '반가워, 난 미나야.', 'is_new': true},
        ],
      },
      'patterns': [
        {
          'id': 'p1',
          'template_en': "I'm {name}.",
          'meaning_ko': '나는 ~이야',
          'structure_note_ko': 'I am = I\'m',
          'model_en': "I'm Mina.",
          'model_ko': '난 미나야.',
          'question_en': 'Are you Mina?',
          'question_ko': '네가 미나니?',
          'negative_en': "I'm not Mina.",
          'negative_ko': '난 미나가 아니야.',
          'cues': [
            {'id': 'c1', 'cue_en': 'Tom', 'answer_en': "I'm Tom.", 'answer_ko': '난 톰이야.'},
          ],
        },
      ],
      'ted': null,
      'prompts': {'pronunciation_tip_ko': 'name의 a는 [에이]'},
      'steps': [
        for (final s in StepKey.values)
          {
            'step': s.wire,
            'state': steps[s.wire]?['state'] ?? <String, dynamic>{},
            'completed_at': steps[s.wire]?['completed_at'],
            'locked': steps[s.wire]?['locked'] ?? (s.number > 1 && steps[s.wire] == null),
          },
      ],
    };

/// 완료되지 않는 Future (로딩 상태 테스트)
Future<T> never<T>() => Completer<T>().future;
