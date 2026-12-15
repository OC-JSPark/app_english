import 'dart:async';
import 'dart:io';

import 'package:factory_ui/factory_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import 'audio.dart';

/// 녹음 한 개(파일은 기기에만 있다)
class RecordingTake {
  const RecordingTake({required this.id, required this.path, required this.duration});

  /// uuid. 서버 speaking-log id와 같은 값(멱등 키)
  final String id;
  final String path;
  final Duration duration;
}

enum _RecState { idle, recording, saving, recorded, denied }

/// 녹음 버튼(PRD 2.6): 탭하면 녹음 시작, 다시 탭하면 정지.
/// 최소 길이보다 짧으면 저장하지 않고 안내하고, 최대 길이가 되면 자동 정지한다.
/// 저장한 뒤에는 [다시 듣기]/[다시 녹음]. 마이크 권한이 거부되면 안내와 [설정 열기].
class RecordPanel extends ConsumerStatefulWidget {
  const RecordPanel({
    super.key,
    required this.onSaved,
    this.minDuration = const Duration(seconds: 1),
    this.maxDuration = const Duration(minutes: 3),
    this.idleLabel = '녹음 시작',
    this.autoStart = false,
    this.initialTake,
    this.onRecordingChanged,
  });

  /// 저장할 만한 녹음이 생겼을 때. 여기서 로컬 메타·서버 speaking-log를 저장한다.
  final Future<void> Function(RecordingTake take) onSaved;
  final Duration minDuration;
  final Duration maxDuration;
  final String idleLabel;

  /// 화면에 나오자마자 녹음 시작(준비 카운트다운 뒤 등)
  final bool autoStart;
  final RecordingTake? initialTake;
  final ValueChanged<bool>? onRecordingChanged;

  @override
  ConsumerState<RecordPanel> createState() => RecordPanelState();
}

class RecordPanelState extends ConsumerState<RecordPanel> {
  _RecState _state = _RecState.idle;
  RecordingTake? _take;
  String? _pendingId;
  Timer? _ticker;
  Duration _elapsed = Duration.zero;
  bool _playing = false;
  late final RecorderService _recorder = ref.read(recorderServiceProvider);

  @override
  void initState() {
    super.initState();
    _recorder; // dispose에서 ref를 쓰지 않도록 미리 읽어 둔다
    _take = widget.initialTake;
    if (_take != null) _state = _RecState.recorded;
    if (widget.autoStart) WidgetsBinding.instance.addPostFrameCallback((_) => start());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    if (_state == _RecState.recording) {
      unawaited(_recorder.cancel());
    }
    super.dispose();
  }

  bool get isRecording => _state == _RecState.recording;

  Future<void> start() async {
    if (_state == _RecState.recording) return;
    final recorder = ref.read(recorderServiceProvider);
    final ok = await recorder.ensurePermission();
    if (!mounted) return;
    if (!ok) {
      setState(() => _state = _RecState.denied);
      return;
    }
    await ref.read(playbackServiceProvider).stop();
    await ref.read(ttsServiceProvider).stop();
    final id = const Uuid().v4();
    final path = await ref.read(recordingPathsProvider).pathFor(id);
    await recorder.start(path);
    if (!mounted) return;
    _pendingId = id;
    _elapsed = Duration.zero;
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) {
      setState(() => _elapsed += const Duration(milliseconds: 200));
      if (_elapsed >= widget.maxDuration) stop();
    });
    setState(() => _state = _RecState.recording);
    widget.onRecordingChanged?.call(true);
  }

  Future<void> stop() async {
    if (_state != _RecState.recording) return;
    _ticker?.cancel();
    setState(() => _state = _RecState.saving);
    widget.onRecordingChanged?.call(false);
    final audio = await ref.read(recorderServiceProvider).stop();
    if (!mounted) return;
    final duration = audio?.duration ?? _elapsed;
    if (audio == null || duration < widget.minDuration) {
      if (audio != null) await _deleteQuietly(audio.path);
      if (!mounted) return;
      setState(() => _state = _take == null ? _RecState.idle : _RecState.recorded);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
        content: Text('${widget.minDuration.inSeconds}초 이상 녹음해 주세요. 이번 녹음은 저장하지 않았어요.'),
      ));
      return;
    }
    final take = RecordingTake(id: _pendingId!, path: audio.path, duration: duration);
    try {
      await widget.onSaved(take);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text('녹음 정보를 저장하지 못했어요. 나중에 다시 보낼게요.\n$e')),
        );
      }
    }
    if (!mounted) return;
    setState(() {
      _take = take;
      _state = _RecState.recorded;
    });
  }

  Future<void> _deleteQuietly(String path) async {
    try {
      await File(path).delete();
    } catch (_) {}
  }

  Future<void> _play() async {
    final take = _take;
    if (take == null) return;
    setState(() => _playing = true);
    try {
      await ref.read(playbackServiceProvider).playFile(take.path);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(const SnackBar(content: Text('녹음을 재생하지 못했어요.')));
      }
    }
    if (mounted) setState(() => _playing = false);
  }

  String _fmt(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (_state == _RecState.denied) {
      return Card(
        color: scheme.errorContainer,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '마이크 권한이 필요해요. 말하기 연습을 녹음하려면 설정에서 마이크를 허용해 주세요.',
                style: TextStyle(color: scheme.onErrorContainer),
              ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  TextButton(
                    onPressed: () => ref.read(recorderServiceProvider).openSettings(),
                    child: const Text('설정 열기'),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _state = _RecState.idle),
                    child: const Text('다시 시도'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    final recording = _state == _RecState.recording;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          label: recording ? '녹음 정지' : widget.idleLabel,
          excludeSemantics: true,
          child: InkResponse(
            key: const ValueKey('record-button'),
            onTap: _state == _RecState.saving ? null : (recording ? stop : start),
            radius: 48,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: recording ? AppColors.danger : scheme.primary,
              ),
              child: Icon(
                recording ? Icons.stop : Icons.mic,
                size: 40,
                color: Colors.white,
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          switch (_state) {
            _RecState.recording =>
              '녹음 중 ${_fmt(_elapsed)} / ${_fmt(widget.maxDuration)}',
            _RecState.saving => '저장 중…',
            _RecState.recorded => '녹음 ${_fmt(_take!.duration)} · 다시 누르면 새로 녹음',
            _ => widget.idleLabel,
          },
          style: theme.textTheme.labelLarge,
        ),
        if (recording && _elapsed < widget.minDuration)
          Text(
            '${widget.minDuration.inSeconds}초 이상 말해 주세요',
            style: theme.textTheme.bodySmall,
          ),
        if (_state == _RecState.recorded) ...[
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            alignment: WrapAlignment.center,
            children: [
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                onPressed: _playing ? () => ref.read(playbackServiceProvider).stop() : _play,
                icon: Icon(_playing ? Icons.stop : Icons.play_arrow),
                label: Text(_playing ? '정지' : '다시 듣기'),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                onPressed: start,
                icon: const Icon(Icons.refresh),
                label: const Text('다시 녹음'),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// 준비 카운트다운 → 녹음(타이머 링) 흐름(S7 재구성 30초 준비, S9 즉흥 15초 준비 → 60초 녹음).
class TimedRecorder extends ConsumerStatefulWidget {
  const TimedRecorder({
    super.key,
    required this.prepare,
    required this.maxDuration,
    required this.minDuration,
    required this.onSaved,
    this.startLabel = '시작',
  });

  final Duration prepare;
  final Duration maxDuration;
  final Duration minDuration;
  final Future<void> Function(RecordingTake take) onSaved;
  final String startLabel;

  @override
  ConsumerState<TimedRecorder> createState() => _TimedRecorderState();
}

enum _TimedStage { ready, preparing, recording }

class _TimedRecorderState extends ConsumerState<TimedRecorder> {
  _TimedStage _stage = _TimedStage.ready;
  final _panelKey = GlobalKey<RecordPanelState>();
  int _round = 0;

  /// 녹음 패널 상태: null = 아직 시작 전(자동 시작 대기), true = 녹음 중, false = 멈춤(저장했거나 취소)
  bool? _recording;

  /// 녹음을 새로 시작할 때마다 늘려서 남은 시간 링을 처음부터 다시 센다
  int _take = 0;

  void _onRecordingChanged(bool recording) {
    setState(() {
      if (recording && _recording != true) _take++;
      _recording = recording;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        switch (_stage) {
          _TimedStage.ready => FilledButton.icon(
              onPressed: () => setState(() {
                _recording = null;
                _stage = _TimedStage.preparing;
              }),
              icon: const Icon(Icons.play_arrow),
              label: Text(widget.startLabel),
            ),
          _TimedStage.preparing => Column(
              children: [
                CountdownRing(
                  key: ValueKey('prep-$_round'),
                  duration: widget.prepare,
                  label: '준비',
                  onFinished: () => setState(() => _stage = _TimedStage.recording),
                ),
                TextButton(
                  onPressed: () => setState(() => _stage = _TimedStage.recording),
                  child: const Text('바로 녹음하기'),
                ),
              ],
            ),
          _TimedStage.recording => Column(
              children: [
                // 남은 시간 링은 녹음하는 동안만 보인다. 녹음을 끝내면 멈춘 링이 남지 않도록 숨기고,
                // [다시 녹음]하면 새 링으로 처음부터 센다.
                if (_recording != false) ...[
                  CountdownRing(
                    key: ValueKey('rec-$_round-$_take'),
                    duration: widget.maxDuration,
                    label: '남은 시간',
                    color: AppColors.danger,
                    size: 120,
                    running: _recording == true,
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
                RecordPanel(
                  key: _panelKey,
                  autoStart: true,
                  minDuration: widget.minDuration,
                  maxDuration: widget.maxDuration,
                  onRecordingChanged: _onRecordingChanged,
                  onSaved: widget.onSaved,
                ),
                TextButton(
                  onPressed: () => setState(() {
                    _round++;
                    _recording = null;
                    _stage = _TimedStage.preparing;
                  }),
                  child: const Text('준비부터 다시'),
                ),
              ],
            ),
        },
      ],
    );
  }
}
