// 오디오 서비스: TTS(flutter_tts), 녹음(record), 재생(just_audio).
// 화면과 드릴 엔진은 이 인터페이스만 쓰고, 테스트에서는 provider를 가짜로 override 한다.

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart' as ph;
import 'package:record/record.dart';

/// 대화문 역할 음성. 한국어 뜻은 [ko].
enum TtsVoice { a, b, ko }

/// 텍스트 → 음성. [speak]는 말이 끝날 때 완료된다.
abstract class TtsService {
  Future<void> speak(String text, {TtsVoice voice = TtsVoice.a});
  Future<void> stop();

  /// 0.75 / 1.0 (사용자 설정)
  Future<void> setRate(double rate);
  double get rate;
}

/// 기기 TTS. A/B 역할에 서로 다른 en-US 음성을 쓰고, 음성이 하나뿐이면 pitch로 구분한다.
class FlutterTtsService implements TtsService {
  FlutterTtsService() {
    _ready = _init();
  }

  final FlutterTts _tts = FlutterTts();
  late final Future<void> _ready;
  Map<String, String>? _voiceA;
  Map<String, String>? _voiceB;
  double _rate = 1.0;
  TtsVoice? _current;

  @override
  double get rate => _rate;

  Future<void> _init() async {
    try {
      await _tts.awaitSpeakCompletion(true);
      final voices = await _tts.getVoices;
      if (voices is List) {
        final en = [
          for (final v in voices)
            if (v is Map && '${v['locale']}'.toLowerCase().replaceAll('_', '-').startsWith('en-us'))
              {'name': '${v['name']}', 'locale': '${v['locale']}'},
        ];
        if (en.isNotEmpty) _voiceA = en.first;
        if (en.length > 1) _voiceB = en[1];
      }
    } catch (_) {
      // 음성 목록을 못 받으면 기기 기본 음성 + pitch 차이로 구분한다.
    }
  }

  @override
  Future<void> setRate(double rate) async {
    _rate = rate;
  }

  Future<void> _apply(TtsVoice voice) async {
    if (_current == voice) return;
    _current = voice;
    if (voice == TtsVoice.ko) {
      await _tts.setLanguage('ko-KR');
      await _tts.setPitch(1.0);
      return;
    }
    await _tts.setLanguage('en-US');
    final v = voice == TtsVoice.a ? _voiceA : (_voiceB ?? _voiceA);
    if (v != null) await _tts.setVoice(v);
    // 두 역할 음성이 같으면 pitch로 구분한다(PRD 1).
    final sameVoice = _voiceB == null;
    await _tts.setPitch(voice == TtsVoice.b && sameVoice ? 0.8 : 1.0);
  }

  @override
  Future<void> speak(String text, {TtsVoice voice = TtsVoice.a}) async {
    await _ready;
    await _apply(voice);
    // flutter_tts의 0.5가 대략 보통 속도(Android 기준). 사용자 배율을 곱한다.
    await _tts.setSpeechRate(0.5 * _rate);
    await _tts.speak(text);
  }

  @override
  Future<void> stop() => _tts.stop();
}

/// 녹음 결과
class RecordedAudio {
  const RecordedAudio({required this.path, required this.duration});
  final String path;
  final Duration duration;
}

/// 마이크 녹음 (m4a)
abstract class RecorderService {
  /// 권한 확인(필요하면 요청). 거부되면 false.
  Future<bool> ensurePermission();
  Future<void> start(String path);

  /// 정지하고 결과를 돌려준다. 녹음 중이 아니면 null.
  Future<RecordedAudio?> stop();

  /// 정지하고 파일을 지운다.
  Future<void> cancel();

  /// 시스템 설정 화면 열기(권한 거부 시)
  Future<void> openSettings();
}

class RecordRecorderService implements RecorderService {
  final AudioRecorder _rec = AudioRecorder();
  final Stopwatch _watch = Stopwatch();
  String? _path;

  @override
  Future<bool> ensurePermission() => _rec.hasPermission();

  @override
  Future<void> start(String path) async {
    await File(path).parent.create(recursive: true);
    _path = path;
    await _rec.start(
      const RecordConfig(encoder: AudioEncoder.aacLc, numChannels: 1, bitRate: 64000),
      path: path,
    );
    _watch
      ..reset()
      ..start();
  }

  @override
  Future<RecordedAudio?> stop() async {
    if (_path == null) return null;
    final path = await _rec.stop() ?? _path!;
    _watch.stop();
    _path = null;
    return RecordedAudio(path: path, duration: _watch.elapsed);
  }

  @override
  Future<void> cancel() async {
    final p = _path;
    _path = null;
    _watch.stop();
    await _rec.cancel();
    if (p != null) {
      try {
        await File(p).delete();
      } catch (_) {}
    }
  }

  @override
  Future<void> openSettings() async {
    await ph.openAppSettings();
  }
}

/// 녹음 파일 재생. [playFile]은 재생이 끝나면 완료된다.
abstract class PlaybackService {
  Future<void> playFile(String path);
  Future<void> stop();
}

class JustAudioPlaybackService implements PlaybackService {
  final AudioPlayer _player = AudioPlayer();

  @override
  Future<void> playFile(String path) async {
    await _player.setFilePath(path);
    await _player.play(); // play()는 재생이 끝나거나 멈출 때 완료된다.
    await _player.stop();
  }

  @override
  Future<void> stop() => _player.stop();
}

/// 녹음 파일 위치: `<앱 문서 폴더>/recordings/<id>.m4a` (PRD 6.2)
abstract class RecordingPaths {
  Future<String> pathFor(String id);
  Future<Directory> root();
}

class DocumentsRecordingPaths implements RecordingPaths {
  @override
  Future<Directory> root() async {
    final docs = await getApplicationDocumentsDirectory();
    return Directory('${docs.path}/recordings');
  }

  @override
  Future<String> pathFor(String id) async => '${(await root()).path}/$id.m4a';
}

final ttsServiceProvider = Provider<TtsService>((ref) {
  final s = FlutterTtsService();
  ref.onDispose(s.stop);
  return s;
});

final recorderServiceProvider = Provider<RecorderService>((ref) => RecordRecorderService());

final playbackServiceProvider = Provider<PlaybackService>((ref) {
  final s = JustAudioPlaybackService();
  ref.onDispose(s.stop);
  return s;
});

final recordingPathsProvider = Provider<RecordingPaths>((ref) => DocumentsRecordingPaths());
