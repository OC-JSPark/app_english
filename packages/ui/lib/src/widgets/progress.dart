import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../tokens.dart';

/// 진행 점(●●○). 단계형 폼, 회차 표시에 쓴다.
///
/// [count]개 중 [filled]개를 채우고, [current]가 있으면 그 점을 길게 강조한다.
class ProgressDots extends StatelessWidget {
  const ProgressDots({
    super.key,
    required this.count,
    this.filled = 0,
    this.current,
    this.size = 10,
  });

  final int count;
  final int filled;

  /// 현재 위치(0부터). 단계형 폼에서 "지금 여기"를 표시한다.
  final int? current;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: '진행 ${math.min(filled, count)} / $count',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < count; i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              margin: EdgeInsets.symmetric(horizontal: size * 0.3),
              width: i == current ? size * 2.4 : size,
              height: size,
              decoration: BoxDecoration(
                color: i < filled || i == current
                    ? scheme.primary
                    : scheme.outlineVariant,
                borderRadius: BorderRadius.circular(AppRadius.pill),
              ),
            ),
        ],
      ),
    );
  }
}

/// 둥근 선형 진행 바 + 선택 라벨("5/14").
class AppProgressBar extends StatelessWidget {
  const AppProgressBar({
    super.key,
    required this.value,
    this.label,
    this.height = 8,
    this.color,
  });

  /// 0.0 ~ 1.0
  final double value;
  final String? label;
  final double height;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bar = ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.pill),
      child: LinearProgressIndicator(
        value: value.clamp(0.0, 1.0),
        minHeight: height,
        color: color ?? theme.colorScheme.primary,
        backgroundColor: theme.colorScheme.surfaceContainerHighest,
      ),
    );
    if (label == null) return bar;
    return Row(
      children: [
        Expanded(child: bar),
        const SizedBox(width: AppSpacing.sm),
        Text(label!, style: theme.textTheme.labelLarge),
      ],
    );
  }
}

/// 여러 구간으로 나뉜 진행 바. 예) 3단계 진행(5/5, 1/5, 0/4).
class SegmentedProgressBar extends StatelessWidget {
  const SegmentedProgressBar({
    super.key,
    required this.segments,
    this.height = 8,
  });

  /// 구간별 (완료 수, 전체 수)
  final List<(int done, int total)> segments;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < segments.length; i++) ...[
          if (i > 0) const SizedBox(width: AppSpacing.xs),
          Expanded(
            flex: math.max(1, segments[i].$2),
            child: AppProgressBar(
              value: segments[i].$2 == 0 ? 0 : segments[i].$1 / segments[i].$2,
              height: height,
            ),
          ),
        ],
      ],
    );
  }
}

/// 원형 진행률. 가운데에 [center](없으면 퍼센트)를 보여 준다.
class ProgressRing extends StatelessWidget {
  const ProgressRing({
    super.key,
    required this.value,
    this.size = 72,
    this.strokeWidth = 8,
    this.center,
    this.color,
  });

  final double value;
  final double size;
  final double strokeWidth;
  final Widget? center;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final v = value.clamp(0.0, 1.0);
    return SizedBox.square(
      dimension: size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          CircularProgressIndicator(
            value: v,
            strokeWidth: strokeWidth,
            color: color ?? theme.colorScheme.primary,
            backgroundColor: theme.colorScheme.surfaceContainerHighest,
            strokeCap: StrokeCap.round,
          ),
          Center(
            child: center ??
                Text('${(v * 100).round()}%', style: theme.textTheme.titleMedium),
          ),
        ],
      ),
    );
  }
}
