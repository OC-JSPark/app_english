import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'progress.dart';

/// 남은 시간을 원형으로 보여 주는 링(표시 전용).
class TimerRing extends StatelessWidget {
  const TimerRing({
    super.key,
    required this.remaining,
    required this.total,
    this.size = 160,
    this.label,
    this.color,
  });

  final Duration remaining;
  final Duration total;
  final double size;

  /// 숫자 아래 작은 글씨(예: "준비", "녹음 중")
  final String? label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final frac = total.inMilliseconds == 0
        ? 0.0
        : remaining.inMilliseconds / total.inMilliseconds;
    final secs = (remaining.inMilliseconds / 1000).ceil();
    final text = secs >= 60
        ? '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}'
        : '$secs';
    return ProgressRing(
      value: frac,
      size: size,
      strokeWidth: size / 14,
      color: color,
      center: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            style: theme.textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          if (label != null) Text(label!, style: theme.textTheme.labelLarge),
        ],
      ),
    );
  }
}

/// 카운트다운 타이머 링. 시작하면 [duration]부터 줄어들고 0이 되면 [onFinished].
///
/// [running]이 false면 멈춘다(일시정지). [duration]이나 [key]가 바뀌면 처음부터.
class CountdownRing extends StatefulWidget {
  const CountdownRing({
    super.key,
    required this.duration,
    this.running = true,
    this.onFinished,
    this.onTick,
    this.size = 160,
    this.label,
    this.color,
    this.countUp = false,
  });

  final Duration duration;
  final bool running;
  final VoidCallback? onFinished;
  final ValueChanged<Duration>? onTick;
  final double size;
  final String? label;
  final Color? color;

  /// true면 경과 시간을 표시(녹음 경과 등). 링은 그대로 줄어든다.
  final bool countUp;

  @override
  State<CountdownRing> createState() => _CountdownRingState();
}

class _CountdownRingState extends State<CountdownRing> {
  static const _tick = Duration(milliseconds: 100);
  Timer? _timer;
  Duration _elapsed = Duration.zero;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(CountdownRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) _elapsed = Duration.zero;
    _sync();
  }

  void _sync() {
    if (widget.running && _timer == null && _elapsed < widget.duration) {
      _timer = Timer.periodic(_tick, (_) => _onTick());
    } else if (!widget.running) {
      _timer?.cancel();
      _timer = null;
    }
  }

  void _onTick() {
    setState(() => _elapsed += _tick);
    widget.onTick?.call(_elapsed);
    if (_elapsed >= widget.duration) {
      _timer?.cancel();
      _timer = null;
      widget.onFinished?.call();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final remaining = widget.duration - _elapsed;
    return TimerRing(
      remaining: widget.countUp ? _elapsed : (remaining.isNegative ? Duration.zero : remaining),
      total: widget.duration,
      size: widget.size,
      label: widget.label,
      color: widget.color,
    );
  }
}
