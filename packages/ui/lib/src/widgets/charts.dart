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
