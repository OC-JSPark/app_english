import 'package:factory_ui/factory_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../data/data.dart';

/// 페이즈 짧은 이름(P1 → '페이즈 1')
String _phaseLabel(PhaseCanDo p) => p.title.isEmpty ? p.phaseCode : '${p.phaseCode} ${p.title}';

/// 말하기 성장: 완료한 평가 회차의 루브릭 평균 추이(꺾은선, 1–4점). 회차가 없으면 빈 상자.
class RubricTrendChart extends StatelessWidget {
  const RubricTrendChart({super.key, required this.items});

  /// 평가 회차 목록(완료 안 된 회차는 건너뛴다)
  final List<AssessmentListItem> items;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final done = [for (final i in items) if (i.rubricAvg != null) i]..sort((a, b) => a.weekNo.compareTo(b.weekNo));
    if (done.isEmpty) {
      return Text('4주차 Day 6에 첫 월간 말하기 평가를 마치면 루브릭 추이가 그려져요.', style: theme.textTheme.bodySmall);
    }
    final answers = [for (final i in done) if (i.avgAnswerSec != null) i.avgAnswerSec!];
    return Column(
      key: const ValueKey('rubric-trend'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MiniLineChart(
          values: [for (final i in done) i.rubricAvg!],
          labels: [for (final i in done) 'W${i.weekNo}'],
          minValue: 1,
          maxValue: 4,
          height: 110,
          valueFormat: (v) => v.toStringAsFixed(2),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          [
            '루브릭 평균(1–4점) ${done.first.rubricAvg!.toStringAsFixed(2)} → ${done.last.rubricAvg!.toStringAsFixed(2)}',
            if (answers.isNotEmpty) '평균 답변 ${(answers.reduce((a, b) => a + b) / answers.length).toStringAsFixed(0)}초',
          ].join(' · '),
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

/// Can-do 현황: 페이즈별 달성 수/전체 (주간 점검에서 '예'로 체크한 수)
class CanDoStatusList extends StatelessWidget {
  const CanDoStatusList({super.key, required this.phases});
  final List<PhaseCanDo> phases;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (phases.isEmpty) return Text('주간 말하기 점검을 마치면 Can-do 달성 현황이 쌓여요.', style: theme.textTheme.bodySmall);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final p in phases)
          Padding(
            key: ValueKey('cando-${p.phaseCode}'),
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(_phaseLabel(p), style: theme.textTheme.titleSmall)),
                    Text('${p.achieved}/${p.total}', style: theme.textTheme.labelLarge),
                    if (p.total > 0 && p.achieved >= p.total) ...[
                      const SizedBox(width: AppSpacing.xs),
                      const Icon(Icons.check_circle, size: 18, color: AppColors.success),
                    ],
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                AppProgressBar(value: p.total == 0 ? 0 : p.achieved / p.total),
                Text('점검한 주 ${p.weeksChecked}/${p.weeksTotal}', style: theme.textTheme.bodySmall),
              ],
            ),
          ),
      ],
    );
  }
}
