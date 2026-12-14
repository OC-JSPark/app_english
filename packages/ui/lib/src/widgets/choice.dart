import 'package:material_ui/material_ui.dart';

import '../tokens.dart';

/// 보기 하나의 표시 상태
enum ChoiceState { idle, selected, correct, wrong, dimmed }

/// 4지선다 보기 카드 하나.
class ChoiceCard extends StatelessWidget {
  const ChoiceCard({
    super.key,
    required this.index,
    required this.label,
    this.state = ChoiceState.idle,
    this.onTap,
  });

  final int index;
  final String label;
  final ChoiceState state;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (Color border, Color bg, IconData? icon) = switch (state) {
      ChoiceState.idle => (scheme.outlineVariant, scheme.surface, null),
      ChoiceState.selected => (scheme.primary, scheme.primaryContainer, null),
      ChoiceState.correct => (AppColors.success, AppColors.success.withValues(alpha: 0.1), Icons.check_circle),
      ChoiceState.wrong => (AppColors.danger, AppColors.danger.withValues(alpha: 0.08), Icons.cancel),
      ChoiceState.dimmed => (scheme.outlineVariant.withValues(alpha: 0.5), scheme.surface, null),
    };
    return Semantics(
      button: true,
      label: '${index + 1}번 $label'
          '${state == ChoiceState.correct ? ' 정답' : state == ChoiceState.wrong ? ' 오답' : ''}',
      excludeSemantics: true,
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          side: BorderSide(color: border, width: 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm + AppSpacing.xs,
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 14,
                    backgroundColor: scheme.surfaceContainerHighest,
                    child: Text('${index + 1}', style: theme.textTheme.labelMedium),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Text(
                      label,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: state == ChoiceState.dimmed ? scheme.outline : null,
                      ),
                    ),
                  ),
                  if (icon != null) Icon(icon, color: border),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 4지선다 묶음. [correctIndex]가 정해지면(채점 후) 정답/오답을 표시하고 더 누를 수 없다.
class MultipleChoiceList extends StatelessWidget {
  const MultipleChoiceList({
    super.key,
    required this.choices,
    required this.onChosen,
    this.chosenIndex,
    this.correctIndex,
  });

  final List<String> choices;
  final ValueChanged<int>? onChosen;
  final int? chosenIndex;

  /// null이면 아직 채점 전
  final int? correctIndex;

  bool get _graded => correctIndex != null;

  ChoiceState _stateOf(int i) {
    if (!_graded) return i == chosenIndex ? ChoiceState.selected : ChoiceState.idle;
    if (i == correctIndex) return ChoiceState.correct;
    if (i == chosenIndex) return ChoiceState.wrong;
    return ChoiceState.dimmed;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < choices.length; i++) ...[
          if (i > 0) const SizedBox(height: AppSpacing.sm),
          ChoiceCard(
            key: ValueKey('choice-$i'),
            index: i,
            label: choices[i],
            state: _stateOf(i),
            onTap: _graded || chosenIndex != null || onChosen == null
                ? null
                : () => onChosen!(i),
          ),
        ],
      ],
    );
  }
}
