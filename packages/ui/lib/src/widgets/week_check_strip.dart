import 'package:material_ui/material_ui.dart';

import '../tokens.dart';

/// 한 날의 체크 상태
enum DayCheckState { done, today, future, missed }

/// 주간 체크 스트립: 요일 7개 원. 완료한 날은 채운 체크, 오늘은 점, 미래는 흐리게.
class WeekCheckStrip extends StatelessWidget {
  const WeekCheckStrip({
    super.key,
    required this.states,
    this.labels = const ['월', '화', '수', '목', '금', '토', '일'],
    this.size = 36,
  });

  final List<DayCheckState> states;
  final List<String> labels;
  final double size;

  /// 날짜 목록과 완료 여부로 상태를 만든다. [today]는 날짜만 비교한다.
  static List<DayCheckState> statesFor({
    required List<DateTime> dates,
    required Set<DateTime> doneDates,
    required DateTime today,
  }) {
    DateTime d(DateTime x) => DateTime(x.year, x.month, x.day);
    final t = d(today);
    final done = doneDates.map(d).toSet();
    return [
      for (final date in dates.map(d))
        if (done.contains(date))
          DayCheckState.done
        else if (date == t)
          DayCheckState.today
        else if (date.isAfter(t))
          DayCheckState.future
        else
          DayCheckState.missed,
    ];
  }

  @override
  Widget build(BuildContext context) {
    assert(states.length == labels.length, 'states와 labels 길이가 같아야 합니다.');
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        for (var i = 0; i < states.length; i++)
          Semantics(
            label: '${labels[i]} ${_semantic(states[i])}',
            excludeSemantics: true,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  labels[i],
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: states[i] == DayCheckState.future
                        ? scheme.outline
                        : scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                _circle(scheme, states[i]),
              ],
            ),
          ),
      ],
    );
  }

  String _semantic(DayCheckState s) => switch (s) {
        DayCheckState.done => '완료',
        DayCheckState.today => '오늘',
        DayCheckState.future => '예정',
        DayCheckState.missed => '안 함',
      };

  Widget _circle(ColorScheme scheme, DayCheckState state) {
    return Container(
      key: ValueKey('day-${state.name}'),
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: state == DayCheckState.done ? scheme.primary : null,
        border: state == DayCheckState.done
            ? null
            : Border.all(
                color: state == DayCheckState.today
                    ? scheme.primary
                    : scheme.outlineVariant.withValues(
                        alpha: state == DayCheckState.future ? 0.5 : 1,
                      ),
                width: 2,
              ),
      ),
      child: switch (state) {
        DayCheckState.done => Icon(Icons.check, size: size * 0.6, color: scheme.onPrimary),
        DayCheckState.today => Center(
            child: Container(
              width: size * 0.25,
              height: size * 0.25,
              decoration: BoxDecoration(shape: BoxShape.circle, color: scheme.primary),
            ),
          ),
        _ => null,
      },
    );
  }
}
