import 'dart:async';

import 'package:factory_ui/factory_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import 'audio.dart';
import 'record_panel.dart';
import 'text_tools.dart';

/// 대화문 한 줄(드릴 엔진용 최소 정보)
class DialogueLineView {
  const DialogueLineView({
    required this.id,
    required this.seq,
    required this.speaker,
    required this.textEn,
    required this.textKo,
  });

  final String id;
  final int seq;

  /// 'A' 또는 'B'
  final String speaker;
  final String textEn;
  final String textKo;
}

/// 역할 대화의 텍스트 표시 모드 (PRD 2.6). 쉬운 → 어려운 순서.
enum RoleTextMode {
  full('full', '전체'),
  meaning('meaning', '뜻만'),
  off('off', '끔');

  const RoleTextMode(this.wire, this.label);
  final String wire;
  final String label;

  /// Day 규칙: 1–2 전체 / 3–4 뜻만 / 5 이상 끔(PRD 2.5 S6)
  static RoleTextMode forDay(int dayNo) =>
      dayNo <= 2 ? full : (dayNo <= 4 ? meaning : off);
}

TtsVoice voiceOf(String speaker) => speaker == 'B' ? TtsVoice.b : TtsVoice.a;

enum RolePlayPhase { idle, partner, myTurn, paused, finished }

/// 역할 대화 플레이어의 진행 로직(PRD 2.6).
///
/// 상대 줄은 [speak]로 재생하고, 내 줄은 (모델 길이 어림 × 배율)만큼 기다린다.
/// 시작할 때 녹음을 켜고 끝나면 하나의 파일로 끈다([startRecording]/[stopRecording]).
class RolePlayController extends ChangeNotifier {
  RolePlayController({
    required this.lines,
    required this.myRole,
    required this.speak,
    this.gapFactor = 1.5,
    this.ttsRate = 1.0,
    this.startRecording,
    this.stopRecording,
    Future<void> Function(Duration)? wait,
  }) : _wait = wait ?? Future<void>.delayed;

  final List<DialogueLineView> lines;
  final String myRole;
  final Future<void> Function(DialogueLineView line) speak;
  final double gapFactor;
  final double ttsRate;
  final Future<void> Function()? startRecording;
  final Future<RecordingTake?> Function()? stopRecording;
  final Future<void> Function(Duration) _wait;

  int _index = -1;
  RolePlayPhase _phase = RolePlayPhase.idle;
  Duration _gap = Duration.zero;
  Completer<void>? _resume;
  bool _disposed = false;
  RecordingTake? _take;

  int get index => _index;
  RolePlayPhase get phase => _phase;
  Duration get gap => _gap;
  RecordingTake? get take => _take;
  bool get isRunning =>
      _phase == RolePlayPhase.partner || _phase == RolePlayPhase.myTurn || _phase == RolePlayPhase.paused;

  /// 내 줄의 말할 시간
  Duration gapFor(DialogueLineView line) =>
      drillGap(estimateSpeechDuration(line.textEn, rate: ttsRate), gapFactor);

  Future<void> start() async {
    if (isRunning) return;
    _take = null;
    _index = -1;
    await startRecording?.call();
    for (var i = 0; i < lines.length; i++) {
      if (_disposed) return;
      await _waitIfPaused();
      _index = i;
      final line = lines[i];
      if (line.speaker == myRole) {
        _gap = gapFor(line);
        _set(RolePlayPhase.myTurn);
        await _wait(_gap);
      } else {
        _set(RolePlayPhase.partner);
        try {
          await speak(line);
        } catch (_) {}
      }
    }
    if (_disposed) return;
    _take = await stopRecording?.call();
    _set(RolePlayPhase.finished);
  }

  void pause() {
    if (!isRunning || _phase == RolePlayPhase.paused) return;
    _resume = Completer<void>();
    _set(RolePlayPhase.paused);
  }

  void resume() {
    final c = _resume;
    _resume = null;
    c?.complete();
  }

  Future<void> _waitIfPaused() async {
    final c = _resume;
    if (c != null) await c.future;
  }

  void _set(RolePlayPhase p) {
    _phase = p;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    resume();
    super.dispose();
  }
}

/// 대화 말풍선 하나
class DialogueBubble extends StatelessWidget {
  const DialogueBubble({
    super.key,
    required this.line,
    required this.isMine,
    this.mode = RoleTextMode.full,
    this.highlighted = false,
    this.roleName,
    this.hideText = false,
    this.badge,
    this.dimmed = false,
    this.footer,
  });

  /// 말풍선 맨 아래 덧붙일 위젯(예: 내 차례의 말할 시간 진행 바)
  final Widget? footer;

  final DialogueLineView line;
  final bool isMine;
  final RoleTextMode mode;
  final bool highlighted;
  final String? roleName;

  /// 말풍선 자리만(상황 듣기)
  final bool hideText;

  /// 지금 줄 표시(예: '지금 내 차례 · 3/12'). 텍스트를 숨겨도 어느 줄인지 보이게 한다.
  final String? badge;

  /// 이미 지나간 줄(흐리게)
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bg = isMine ? scheme.primaryContainer : scheme.surfaceContainerHigh;
    final badgeColor = isMine ? scheme.primary : scheme.tertiary;
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 200),
      opacity: dimmed ? 0.5 : 1,
      child: Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          margin: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
          padding: const EdgeInsets.all(AppSpacing.sm + AppSpacing.xs),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: highlighted ? Border.all(color: badgeColor, width: 3) : null,
            boxShadow: highlighted
                ? [BoxShadow(color: badgeColor.withValues(alpha: 0.25), blurRadius: 8, spreadRadius: 1)]
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (badge != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 2),
                    decoration: BoxDecoration(
                      color: badgeColor,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(isMine ? Icons.mic : Icons.volume_up,
                            size: 14, color: isMine ? scheme.onPrimary : scheme.onTertiary),
                        const SizedBox(width: AppSpacing.xs),
                        Text(
                          badge!,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: isMine ? scheme.onPrimary : scheme.onTertiary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              Text(
                '${line.speaker}${roleName == null ? '' : ' · $roleName'}',
                style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
              if (hideText)
                Text('• • •', style: theme.textTheme.titleMedium)
              else ...[
                if (mode == RoleTextMode.full)
                  Text(line.textEn, style: theme.textTheme.bodyLarge),
                if (mode != RoleTextMode.off)
                  Text(
                    line.textKo,
                    style: mode == RoleTextMode.full
                        ? theme.textTheme.bodySmall
                        : theme.textTheme.bodyLarge,
                  ),
                if (mode == RoleTextMode.off) Text('…', style: theme.textTheme.titleMedium),
              ],
              if (footer != null) ...[
                const SizedBox(height: AppSpacing.xs),
                footer!,
              ],
            ],
          ),
        ),
      ),
      ),
    );
  }
}

/// 역할 대화 플레이어 화면 조각: 말풍선 타임라인 + [시작]/[일시정지] + 끝나면 결과 녹음 콜백.
class RolePlayPlayer extends ConsumerStatefulWidget {
  const RolePlayPlayer({
    super.key,
    required this.lines,
    required this.myRole,
    required this.textMode,
    required this.onRecorded,
    this.gapFactor = 1.5,
    this.roleNames = const {},
  });

  final List<DialogueLineView> lines;
  final String myRole;
  final RoleTextMode textMode;
  final double gapFactor;
  final Map<String, String> roleNames;

  /// 전체 녹음 하나가 생겼을 때
  final Future<void> Function(RecordingTake take) onRecorded;

  @override
  ConsumerState<RolePlayPlayer> createState() => _RolePlayPlayerState();
}

class _RolePlayPlayerState extends ConsumerState<RolePlayPlayer> {
  late RolePlayController _c = _create();
  bool _denied = false;
  bool _playingBack = false;
  late final TtsService _tts = ref.read(ttsServiceProvider);
  late final RecorderService _recorder = ref.read(recorderServiceProvider);

  /// 줄마다 키: 지금 줄이 바뀌면 그 말풍선이 화면 안에 오도록 스크롤한다
  late List<GlobalKey> _lineKeys = _makeKeys();
  int _scrolledTo = -1;

  List<GlobalKey> _makeKeys() => [for (var i = 0; i < widget.lines.length; i++) GlobalKey(debugLabel: 'rp-line-$i')];

  @override
  void initState() {
    super.initState();
    // dispose에서 ref를 쓰지 않도록 미리 읽어 둔다
    _tts;
    _recorder;
    _c;
  }

  RolePlayController _create() {
    final tts = ref.read(ttsServiceProvider);
    final recorder = ref.read(recorderServiceProvider);
    String? id;
    return RolePlayController(
      lines: widget.lines,
      myRole: widget.myRole,
      gapFactor: widget.gapFactor,
      ttsRate: tts.rate,
      speak: (l) => tts.speak(l.textEn, voice: voiceOf(l.speaker)),
      startRecording: () async {
        id = const Uuid().v4();
        await recorder.start(await ref.read(recordingPathsProvider).pathFor(id!));
      },
      stopRecording: () async {
        final a = await recorder.stop();
        if (a == null) return null;
        return RecordingTake(id: id!, path: a.path, duration: a.duration);
      },
    )..addListener(_onChange);
  }

  @override
  void didUpdateWidget(RolePlayPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.myRole != widget.myRole || oldWidget.lines.length != widget.lines.length) {
      _c.dispose();
      _c = _create();
      _lineKeys = _makeKeys();
      _scrolledTo = -1;
    }
  }

  /// 지금 줄을 화면 위쪽 1/3 지점쯤으로 끌어온다(이미 보이면 거의 안 움직인다).
  void _scrollToCurrent() {
    final i = _c.index;
    if (!_c.isRunning || i < 0 || i >= _lineKeys.length || i == _scrolledTo) return;
    _scrolledTo = i;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _lineKeys[i].currentContext;
      if (!mounted || ctx == null) return;
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.3,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    });
  }

  /// 지금 줄 배지 글자
  String _badgeFor(int i) {
    final pos = '${i + 1}/${widget.lines.length}';
    final mine = widget.lines[i].speaker == widget.myRole;
    if (_c.phase == RolePlayPhase.paused) return '일시정지 · $pos';
    return mine ? '지금 내 차례 · $pos' : '상대 차례 · $pos';
  }

  void _onChange() {
    _scrollToCurrent();
    if (_c.phase == RolePlayPhase.finished && _c.take != null) {
      widget.onRecorded(_c.take!).catchError((_) {});
    }
  }

  Future<void> _start() async {
    final ok = await ref.read(recorderServiceProvider).ensurePermission();
    if (!ok) {
      setState(() => _denied = true);
      return;
    }
    setState(() => _denied = false);
    await _c.start();
  }

  @override
  void dispose() {
    final running = _c.isRunning;
    _c.dispose();
    if (running) {
      unawaited(_tts.stop());
      unawaited(_recorder.cancel());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: _c,
      builder: (context, _) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < widget.lines.length; i++)
              DialogueBubble(
                key: _lineKeys[i],
                line: widget.lines[i],
                isMine: widget.lines[i].speaker == widget.myRole,
                mode: widget.textMode,
                highlighted: i == _c.index && _c.isRunning,
                badge: i == _c.index && _c.isRunning ? _badgeFor(i) : null,
                dimmed: _c.isRunning && i < _c.index,
                roleName: widget.roleNames[widget.lines[i].speaker],
                // 내 차례의 말할 시간은 그 줄 말풍선 안에서 보여 준다(아래 버튼까지 스크롤하지 않아도 되게)
                footer: i == _c.index && _c.phase == RolePlayPhase.myTurn
                    ? TweenAnimationBuilder<double>(
                        key: ValueKey('rp-gap-${_c.index}'),
                        tween: Tween(begin: 0, end: 1),
                        duration: _c.gap,
                        builder: (_, v, _) => SizedBox(width: 160, child: AppProgressBar(value: v)),
                      )
                    : null,
              ),
            const SizedBox(height: AppSpacing.md),
            if (_c.phase == RolePlayPhase.myTurn)
              Text('지금 말하세요 · ${_c.index + 1}/${widget.lines.length}',
                  key: const ValueKey('rp-now'), textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
            if (_c.phase == RolePlayPhase.partner)
              const Text('🔊 상대 대사를 들어 보세요', textAlign: TextAlign.center),
            if (_denied)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: Row(
                  children: [
                    const Expanded(child: Text('마이크 권한이 필요해요.')),
                    TextButton(
                      onPressed: () => ref.read(recorderServiceProvider).openSettings(),
                      child: const Text('설정 열기'),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: AppSpacing.sm),
            if (_c.isRunning)
              OutlinedButton.icon(
                onPressed: _c.phase == RolePlayPhase.paused ? _c.resume : _c.pause,
                icon: Icon(_c.phase == RolePlayPhase.paused ? Icons.play_arrow : Icons.pause),
                label: Text(_c.phase == RolePlayPhase.paused ? '계속' : '일시정지'),
              )
            else ...[
              if (_c.take != null)
                OutlinedButton.icon(
                  onPressed: _playingBack
                      ? null
                      : () async {
                          setState(() => _playingBack = true);
                          try {
                            await ref.read(playbackServiceProvider).playFile(_c.take!.path);
                          } catch (_) {}
                          if (mounted) setState(() => _playingBack = false);
                        },
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('녹음 다시 듣기'),
                ),
              const SizedBox(height: AppSpacing.sm),
              FilledButton.icon(
                onPressed: _start,
                icon: const Icon(Icons.record_voice_over),
                label: Text(_c.phase == RolePlayPhase.finished ? '다시 하기' : '시작 (녹음 자동)'),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// 대화 전체를 A/B 음성으로 차례로 재생(상황 듣기, [대화문 듣기]).
Future<void> playDialogue(TtsService tts, List<DialogueLineView> lines,
    {bool Function()? cancelled, ValueChanged<int>? onLine}) async {
  for (var i = 0; i < lines.length; i++) {
    if (cancelled?.call() ?? false) return;
    onLine?.call(i);
    await tts.speak(lines[i].textEn, voice: voiceOf(lines[i].speaker));
  }
}
