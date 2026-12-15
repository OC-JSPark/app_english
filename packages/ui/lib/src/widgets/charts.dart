import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../tokens.dart';

/// 월 달력 히트맵: 표시할 날짜([markedDates])를 채운 원으로 보여 준다. 좌우로 달을 바꾼다.
class MonthCalendar extends StatefulWidget {
  const MonthCalendar({
    super.key,
    required this.markedDates,
    required this.initialMonth,
    this.today,
  });

  final Set<DateTime> markedDates;
  final DateTime initialMonth;
  final DateTime? today;

  @override
  State<MonthCalendar> createState() => _MonthCalendarState();
}

class _MonthCalendarState extends State<MonthCalendar> {
  late DateTime _month = DateTime(widget.initialMonth.year, widget.initialMonth.month);

  void _move(int delta) =>
      setState(() => _month = DateTime(_month.year, _month.month + delta));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final marked = widget.markedDates.map((d) => DateTime(d.year, d.month, d.day)).toSet();
    final first = DateTime(_month.year, _month.month);
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final leading = first.weekday - 1; // 월요일 시작
    final today = widget.today == null
        ? null
        : DateTime(widget.today!.year, widget.today!.month, widget.today!.day);
    final cells = leading + daysInMonth;
    final rows = (cells / 7).ceil();
    final count = marked.where((d) => d.year == _month.year && d.month == _month.month).length;

    return Column(
      children: [
        Row(
          children: [
            IconButton(
              tooltip: '이전 달',
              onPressed: () => _move(-1),
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: Text(
                '${_month.year}년 ${_month.month}월 · $count일',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleSmall,
              ),
            ),
            IconButton(
              tooltip: '다음 달',
              onPressed: () => _move(1),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        Row(
          children: [
            for (final l in const ['월', '화', '수', '목', '금', '토', '일'])
              Expanded(
                child: Center(child: Text(l, style: theme.textTheme.labelSmall)),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        for (var r = 0; r < rows; r++)
          Row(
            children: [
              for (var c = 0; c < 7; c++)
                Expanded(
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: Builder(builder: (context) {
                      final day = r * 7 + c - leading + 1;
                      if (day < 1 || day > daysInMonth) return const SizedBox.shrink();
                      final date = DateTime(_month.year, _month.month, day);
                      final isMarked = marked.contains(date);
                      final isToday = date == today;
                      return Padding(
                        padding: const EdgeInsets.all(3),
                        child: Container(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: isMarked ? scheme.primary : null,
                            border: isToday ? Border.all(color: scheme.primary, width: 2) : null,
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            '$day',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: isMarked ? scheme.onPrimary : scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

/// 간단한 세로 막대 차트(예: 최근 테스트 점수). [threshold]가 있으면 기준선을 긋는다.
class MiniBarChart extends StatelessWidget {
  const MiniBarChart({
    super.key,
    required this.values,
    this.maxValue = 100,
    this.height = 120,
    this.threshold,
  });

  final List<double> values;
  final double maxValue;
  final double height;
  final double? threshold;

  static const double _maxBarWidth = 28;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: height,
      child: LayoutBuilder(builder: (context, constraints) {
        // StackFit.expand: 막대 줄이 차트 높이를 다 써야 막대가 바닥에서부터 올라간다
        // (기본 loose면 Row가 가장 긴 막대 높이로 줄어들어 위쪽에 붙는다).
        return Stack(
          fit: StackFit.expand,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final v in values)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        // 값이 적을 때 막대 하나가 가로 전체를 덮지 않도록 폭 제한
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: _maxBarWidth),
                          child: Container(
                            width: double.infinity,
                            height: math.max(2, height * (v / maxValue).clamp(0, 1)),
                            decoration: BoxDecoration(
                              color: threshold != null && v < threshold!
                                  ? scheme.tertiary
                                  : scheme.primary,
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.sm / 2)),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            if (threshold != null)
              Positioned(
                left: 0,
                right: 0,
                bottom: height * (threshold! / maxValue),
                child: Container(height: 1, color: scheme.outline),
              ),
          ],
        );
      }),
    );
  }
}

/// 작은 꺾은선 차트(예: 회차별 루브릭 평균 추이). 점마다 아래 [labels], 마지막 점에만 값 라벨.
///
/// [threshold]가 있으면 가로 기준선. 값은 0–[maxValue]로 자른다.
class MiniLineChart extends StatelessWidget {
  const MiniLineChart({
    super.key,
    required this.values,
    this.labels = const [],
    this.maxValue = 4,
    this.minValue = 0,
    this.height = 120,
    this.threshold,
    this.valueFormat,
  });

  final List<double> values;

  /// x축 라벨(값과 같은 개수일 때만 그린다)
  final List<String> labels;
  final double maxValue;
  final double minValue;
  final double height;
  final double? threshold;

  /// 값 라벨 형식(기본 소수 1자리)
  final String Function(double v)? valueFormat;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fmt = valueFormat ?? (v) => v.toStringAsFixed(1);
    final showLabels = labels.length == values.length && labels.isNotEmpty;
    return Semantics(
      label: '추이 ${[for (var i = 0; i < values.length; i++) '${showLabels ? '${labels[i]} ' : ''}${fmt(values[i])}'].join(', ')}',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: height,
              child: CustomPaint(
                painter: _LinePainter(
                  values: values,
                  minValue: minValue,
                  maxValue: maxValue,
                  threshold: threshold,
                  line: scheme.primary,
                  surface: scheme.surface,
                  grid: scheme.outlineVariant,
                  thresholdColor: scheme.outline,
                  lastLabel: values.isEmpty ? null : fmt(values.last),
                  labelStyle: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurface) ?? const TextStyle(),
                ),
              ),
            ),
            if (showLabels) ...[
              const SizedBox(height: AppSpacing.xs),
              Row(
                children: [
                  for (final l in labels)
                    Expanded(
                      child: Text(l, textAlign: TextAlign.center, style: theme.textTheme.labelSmall),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter({
    required this.values,
    required this.minValue,
    required this.maxValue,
    required this.threshold,
    required this.line,
    required this.surface,
    required this.grid,
    required this.thresholdColor,
    required this.lastLabel,
    required this.labelStyle,
  });

  final List<double> values;
  final double minValue;
  final double maxValue;
  final double? threshold;
  final Color line;
  final Color surface;
  final Color grid;
  final Color thresholdColor;
  final String? lastLabel;
  final TextStyle labelStyle;

  @override
  void paint(Canvas canvas, Size size) {
    const top = 18.0; // 값 라벨 자리
    const bottom = 6.0;
    final h = size.height - top - bottom;
    final span = (maxValue - minValue) == 0 ? 1 : maxValue - minValue;
    double y(double v) => top + h * (1 - ((v - minValue) / span).clamp(0.0, 1.0));
    // x: 칸 가운데(아래 라벨 Row의 Expanded와 맞춘다)
    final n = values.length;
    double x(int i) => n == 0 ? 0 : size.width * (i + 0.5) / n;

    // 바닥선
    canvas.drawLine(Offset(0, y(minValue)), Offset(size.width, y(minValue)), Paint()..color = grid..strokeWidth = 1);
    if (threshold != null) {
      final ty = y(threshold!);
      final p = Paint()
        ..color = thresholdColor
        ..strokeWidth = 1;
      // 점선
      for (var dx = 0.0; dx < size.width; dx += 8) {
        canvas.drawLine(Offset(dx, ty), Offset(math.min(dx + 4, size.width), ty), p);
      }
    }
    if (n == 0) return;
    final path = Path()..moveTo(x(0), y(values[0]));
    for (var i = 1; i < n; i++) {
      path.lineTo(x(i), y(values[i]));
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round,
    );
    for (var i = 0; i < n; i++) {
      final c = Offset(x(i), y(values[i]));
      canvas.drawCircle(c, 6, Paint()..color = surface); // 2px 테두리(겹침 구분)
      canvas.drawCircle(c, 4, Paint()..color = line);
    }
    if (lastLabel != null) {
      final tp = TextPainter(
        text: TextSpan(text: lastLabel, style: labelStyle.copyWith(fontWeight: FontWeight.w700)),
        textDirection: TextDirection.ltr,
      )..layout();
      final c = Offset(x(n - 1), y(values.last));
      final dx = (c.dx - tp.width / 2).clamp(0.0, math.max(0.0, size.width - tp.width)).toDouble();
      tp.paint(canvas, Offset(dx, math.max(0.0, c.dy - 8 - tp.height)));
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.values != values || old.threshold != threshold || old.line != line || old.lastLabel != lastLabel;
}

/// 항목마다 두 값(예: 1차 vs 최종)을 나란히 보여 주는 가로 막대 차트. 범례와 값 라벨을 함께 그린다.
class PairedBarChart extends StatelessWidget {
  const PairedBarChart({
    super.key,
    required this.labels,
    required this.before,
    required this.after,
    this.beforeLabel = '이전',
    this.afterLabel = '이번',
    this.maxValue = 4,
    this.valueFormat,
  });

  /// 항목 이름
  final List<String> labels;

  /// 항목별 값(null이면 막대 없이 '-')
  final List<double?> before;
  final List<double?> after;
  final String beforeLabel;
  final String afterLabel;
  final double maxValue;
  final String Function(double v)? valueFormat;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fmt = valueFormat ?? (v) => v % 1 == 0 ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
    final beforeColor = scheme.outline;
    final afterColor = scheme.primary;

    Widget legend(Color c, String t) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 12, height: 12, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
            const SizedBox(width: AppSpacing.xs),
            Text(t, style: theme.textTheme.labelMedium),
          ],
        );

    Widget bar(double? v, Color c) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 1), // 막대 사이 2px 틈
          child: Row(
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, cons) => Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      height: 12,
                      width: v == null ? 0 : math.max(2, cons.maxWidth * (v / maxValue).clamp(0, 1)),
                      decoration: BoxDecoration(
                        color: c,
                        borderRadius: const BorderRadius.horizontal(right: Radius.circular(4)),
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: 32,
                child: Text(v == null ? '-' : fmt(v), textAlign: TextAlign.end, style: theme.textTheme.labelSmall),
              ),
            ],
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(spacing: AppSpacing.md, children: [legend(beforeColor, beforeLabel), legend(afterColor, afterLabel)]),
        const SizedBox(height: AppSpacing.sm),
        for (var i = 0; i < labels.length; i++)
          Semantics(
            label: '${labels[i]}: $beforeLabel ${i < before.length && before[i] != null ? fmt(before[i]!) : '없음'}, '
                '$afterLabel ${i < after.length && after[i] != null ? fmt(after[i]!) : '없음'}',
            child: ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: Row(
                  children: [
                    SizedBox(width: 88, child: Text(labels[i], style: theme.textTheme.bodySmall)),
                    Expanded(
                      child: Column(
                        children: [
                          bar(i < before.length ? before[i] : null, beforeColor),
                          bar(i < after.length ? after[i] : null, afterColor),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
