import 'dart:async';

import 'package:factory_ui/factory_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'audio.dart';
import 'text_tools.dart';

/// 드릴 플레이어 상태
enum DrillPhase { idle, model, gap, waiting, done }

/// 드릴 플레이어(Listen → Gap → Next, PRD 2.6)의 진행 로직.
///
/// 회차마다 모델 음성([playModel])을 재생하고, 걸린 시간 × [gapFactor](최소 1.5초)만큼
/// 말할 시간을 준 뒤 회차를 올린다. [auto]면 다음 회차로 바로 넘어가고, 아니면 [DrillPhase.waiting]에서 멈춘다.
class DrillController extends ChangeNotifier {
  DrillController({
    required this.plan,
    required this.playModel,
    this.gapFactor = 1.5,
    this.auto = false,
    int initialDone = 0,
    this.onRoundDone,
    this.onFinished,
    Future<void> Function(Duration)? wait,
  })  : _done = initialDone.clamp(0, plan.length),
        _wait = wait ?? Future<void>.delayed {
    if (_done >= plan.length) _phase = DrillPhase.done;
  }

  /// 회차별 모델 문장(예: 쌓기 덩어리 → 전체 문장)
  final List<String> plan;
  final Future<void> Function(String text) playModel;
  final double gapFactor;
  bool auto;
  final ValueChanged<int>? onRoundDone;
  final VoidCallback? onFinished;
  final Future<void> Function(Duration) _wait;

  int _done;
  DrillPhase _phase = DrillPhase.idle;
  Duration _gap = Duration.zero;
  int _runId = 0;
  bool _disposed = false;

  int get done => _done;
  int get total => plan.length;
  DrillPhase get phase => _phase;
  Duration get gap => _gap;
  bool get isFinished => _done >= plan.length;
  String get currentText => plan[_done.clamp(0, plan.length - 1)];

  /// 다음 회차 재생(수동 모드의 [다음 회차] 버튼)
  Future<void> playNext() async {
    if (isFinished || _phase == DrillPhase.model || _phase == DrillPhase.gap) return;
    final run = ++_runId;
    _set(DrillPhase.model);
    final watch = Stopwatch()..start();
    try {
      await playModel(currentText);
    } catch (_) {
      // TTS 실패해도 드릴은 계속한다(최소 gap)
    }
    watch.stop();
    if (_cancelled(run)) return;
    _gap = drillGap(watch.elapsed, gapFactor);
    _set(DrillPhase.gap);
    await _wait(_gap);
    if (_cancelled(run)) return;
    _done++;
    onRoundDone?.call(_done);
    if (isFinished) {
      _set(DrillPhase.done);
      onFinished?.call();
    } else if (auto) {
      _phase = DrillPhase.waiting;
      unawaited(playNext());
    } else {
      _set(DrillPhase.waiting);
    }
  }

  /// 진행 중인 회차를 멈춘다(회차 수는 그대로)
  void pause() {
    _runId++;
    if (!isFinished) _set(DrillPhase.waiting);
  }

  /// 처음부터 다시(완료 후 한 번 더 연습)
  void restart() {
    _runId++;
    _done = 0;
    _set(DrillPhase.idle);
  }

  bool _cancelled(int run) => _disposed || run != _runId;

  void _set(DrillPhase p) {
    _phase = p;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _runId++;
    super.dispose();
  }
}

/// 드릴 플레이어 화면 조각: 회차 점(●●○), 현재 문장, gap 진행 바, [듣고 따라 말하기] 버튼, 자동 토글.
class DrillPlayer extends ConsumerStatefulWidget {
  const DrillPlayer({
    super.key,
    required this.plan,
    this.voice = TtsVoice.a,
    this.gapFactor = 1.5,
    this.autoDefault = false,
    this.initialDone = 0,
    this.showText = true,
    this.textBuilder,
    this.onRoundDone,
    this.onFinished,
    this.playModel,
  });

  final List<String> plan;
  final TtsVoice voice;
  final double gapFactor;
  final bool autoDefault;
  final int initialDone;
  final bool showText;

  /// 현재 회차 문장을 그리는 방법(없으면 큰 글씨)
  final Widget Function(BuildContext, String text)? textBuilder;
  final ValueChanged<int>? onRoundDone;
  final VoidCallback? onFinished;

  /// 모델 재생 방법(기본: TTS). TED 구간 재생 등에 바꿔 쓴다.
  final Future<void> Function(String text)? playModel;

  @override
  ConsumerState<DrillPlayer> createState() => _DrillPlayerState();
}

class _DrillPlayerState extends ConsumerState<DrillPlayer> {
  late DrillController _c;

  @override
  void initState() {
    super.initState();
    _c = _create();
  }

  DrillController _create() {
    final tts = ref.read(ttsServiceProvider);
    return DrillController(
      plan: widget.plan,
      playModel: widget.playModel ?? (t) => tts.speak(t, voice: widget.voice),
      gapFactor: widget.gapFactor,
      auto: widget.autoDefault,
      initialDone: widget.initialDone,
      onRoundDone: widget.onRoundDone,
      onFinished: widget.onFinished,
    );
  }

  @override
  void didUpdateWidget(DrillPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.plan.join('|') != widget.plan.join('|')) {
      _c.dispose();
      _c = _create();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: _c,
      builder: (context, _) {
        final busy = _c.phase == DrillPhase.model || _c.phase == DrillPhase.gap;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                ProgressDots(count: _c.total, filled: _c.done),
                const SizedBox(width: AppSpacing.sm),
                Text('${_c.done}/${_c.total}회', style: theme.textTheme.labelLarge),
                const Spacer(),
                Text('자동', style: theme.textTheme.labelMedium),
                Switch(
                  value: _c.auto,
                  onChanged: (v) => setState(() => _c.auto = v),
                ),
              ],
            ),
            if (widget.showText) ...[
              const SizedBox(height: AppSpacing.sm),
              widget.textBuilder?.call(context, _c.currentText) ??
                  Text(
                    _c.currentText,
                    style: theme.textTheme.titleLarge,
                    textAlign: TextAlign.center,
                  ),
            ],
            const SizedBox(height: AppSpacing.md),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: switch (_c.phase) {
                DrillPhase.model => const Center(child: Text('🔊 잘 들어 보세요')),
                DrillPhase.gap => Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('지금 따라 말하세요'),
                      const SizedBox(height: AppSpacing.xs),
                      TweenAnimationBuilder<double>(
                        key: ValueKey('gap-${_c.done}'),
                        tween: Tween(begin: 0, end: 1),
                        duration: _c.gap,
                        builder: (_, v, _) => AppProgressBar(value: v, height: 6),
                      ),
                    ],
                  ),
                DrillPhase.done => const Center(child: Text('따라 말하기 완료 ✓')),
                _ => const SizedBox.shrink(),
              },
            ),
            const SizedBox(height: AppSpacing.sm),
            if (_c.isFinished)
              OutlinedButton.icon(
                onPressed: _c.restart,
                icon: const Icon(Icons.replay),
                label: const Text('한 번 더 연습'),
              )
            else
              FilledButton.tonalIcon(
                onPressed: busy ? _c.pause : _c.playNext,
                icon: Icon(busy ? Icons.pause : Icons.play_arrow),
                label: Text(busy
                    ? '멈추기'
                    : _c.done == 0
                        ? '듣고 따라 말하기'
                        : '다음 회차 (${_c.done + 1}/${_c.total})'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              ),
          ],
        );
      },
    );
  }
}
