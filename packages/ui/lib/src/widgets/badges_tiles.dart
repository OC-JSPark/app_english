import 'package:material_ui/material_ui.dart';

import '../tokens.dart';

/// 배지 색 종류
enum BadgeTone { neutral, primary, success, warning, danger }

/// 작은 상태 배지(예: "통과", "준비 중", "★ 월간 평가", "85%").
class StatusBadge extends StatelessWidget {
  const StatusBadge({
    super.key,
    required this.label,
    this.tone = BadgeTone.neutral,
    this.icon,
  });

  final String label;
  final BadgeTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (bg, fg) = switch (tone) {
      BadgeTone.neutral => (scheme.surfaceContainerHighest, scheme.onSurfaceVariant),
      BadgeTone.primary => (scheme.primaryContainer, scheme.onPrimaryContainer),
      BadgeTone.success => (AppColors.success.withValues(alpha: 0.14), AppColors.success),
      BadgeTone.warning => (AppColors.warning.withValues(alpha: 0.2), const Color(0xFF6D4C00)),
      BadgeTone.danger => (AppColors.danger.withValues(alpha: 0.12), AppColors.danger),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: AppSpacing.xs),
          ],
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(color: fg, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

/// 스텝 상태
enum StepTileState { locked, notStarted, inProgress, done }

/// 단계 안 스텝 행: 번호, 이름, 권장 시간, 상태. 잠긴 스텝은 눌리지 않는다.
class StepListTile extends StatelessWidget {
  const StepListTile({
    super.key,
    required this.number,
    required this.title,
    required this.state,
    this.subtitle,
    this.onTap,
  });

  final String number;
  final String title;
  final String? subtitle;
  final StepTileState state;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final locked = state == StepTileState.locked;
    final (Widget trailing, String semantic) = switch (state) {
      StepTileState.locked => (Icon(Icons.lock_outline, color: scheme.outline), '잠김'),
      StepTileState.notStarted => (Icon(Icons.chevron_right, color: scheme.onSurfaceVariant), '시작 전'),
      StepTileState.inProgress => (const StatusBadge(label: '진행 중', tone: BadgeTone.primary), '진행 중'),
      StepTileState.done => (const Icon(Icons.check_circle, color: AppColors.success), '완료'),
    };
    return Semantics(
      button: !locked,
      enabled: !locked,
      label: '$number $title $semantic',
      excludeSemantics: true,
      child: ListTile(
        minTileHeight: 64,
        enabled: !locked,
        onTap: locked ? null : onTap,
        leading: CircleAvatar(
          radius: 18,
          backgroundColor: state == StepTileState.done
              ? AppColors.success.withValues(alpha: 0.14)
              : locked
                  ? scheme.surfaceContainerHighest
                  : scheme.primaryContainer,
          child: Text(
            number,
            style: theme.textTheme.labelMedium?.copyWith(
              color: locked ? scheme.outline : scheme.onPrimaryContainer,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        title: Text(title),
        subtitle: subtitle == null ? null : Text(subtitle!),
        trailing: trailing,
      ),
    );
  }
}

/// 지표 카드(2열 그리드 등): 값 + 라벨 + 선택 아이콘.
class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.label,
    required this.value,
    this.icon,
    this.caption,
  });

  final String label;
  final String value;
  final IconData? icon;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 18, color: theme.colorScheme.primary),
                  const SizedBox(width: AppSpacing.xs),
                ],
                Expanded(
                  child: Text(
                    label,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              value,
              style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            if (caption != null)
              Text(caption!, style: theme.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}
