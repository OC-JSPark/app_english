import 'package:material_ui/material_ui.dart';

import '../tokens.dart';
import 'progress.dart';

/// 하단 고정 CTA 영역. 키보드·안전 영역을 고려해 버튼을 아래에 붙인다.
class BottomCtaBar extends StatelessWidget {
  const BottomCtaBar({super.key, required this.child, this.secondary});

  final Widget child;

  /// 주 버튼 위에 놓는 보조 요소(안내 문구, 보조 버튼 등)
  final Widget? secondary;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.sm,
            AppSpacing.md,
            AppSpacing.md,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (secondary != null) ...[secondary!, const SizedBox(height: AppSpacing.sm)],
              child,
            ],
          ),
        ),
      ),
    );
  }
}

/// Scaffold.bottomNavigationBar는 키보드가 올라와도 화면 맨 아래에 남아 키보드에 가려진다.
/// 폼 화면의 CTA는 키보드 바로 위로 올린다(키보드가 시스템 내비게이션 영역까지 덮으므로 하단 안전 여백은 뺀다).
class _AboveKeyboard extends StatelessWidget {
  const _AboveKeyboard({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    if (inset <= 0) return child;
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: MediaQuery.removePadding(context: context, removeBottom: true, child: child),
    );
  }
}

/// 단계형 폼 레이아웃: 상단 진행 점 + 뒤로 가기, 본문, 하단 고정 CTA.
///
/// [onNext]가 null이면 CTA가 꺼진다(필수값 미입력).
class StepFormScaffold extends StatelessWidget {
  const StepFormScaffold({
    super.key,
    required this.stepCount,
    required this.currentStep,
    required this.body,
    required this.ctaLabel,
    required this.onNext,
    this.onBack,
    this.title,
    this.isLoading = false,
    this.ctaKey,
  });

  final int stepCount;

  /// 0부터
  final int currentStep;
  final Widget body;
  final String ctaLabel;
  final VoidCallback? onNext;

  /// null이면 뒤로 가기 버튼을 숨긴다.
  final VoidCallback? onBack;
  final String? title;
  final bool isLoading;

  /// 하단 CTA 버튼 Key(통합 테스트용)
  final Key? ctaKey;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: onBack == null
            ? null
            : IconButton(
                tooltip: '뒤로',
                icon: const Icon(Icons.arrow_back),
                onPressed: onBack,
              ),
        title: title == null ? null : Text(title!),
        centerTitle: true,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.md),
            child: Center(
              child: ProgressDots(
                count: stepCount,
                filled: currentStep,
                current: currentStep,
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(bottom: false, child: body),
      bottomNavigationBar: _AboveKeyboard(
        child: BottomCtaBar(
          child: FilledButton(
            key: ctaKey,
            onPressed: isLoading ? null : onNext,
            child: isLoading
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(ctaLabel),
          ),
        ),
      ),
    );
  }
}

/// 섹션 머리: 제목 + 선택 부제 + 오른쪽 동작(예: "전체 보기").
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(
      AppSpacing.md,
      AppSpacing.lg,
      AppSpacing.md,
      AppSpacing.sm,
    ),
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// 가로 스크롤 칩 필터(단일 선택).
class ChipFilterBar<T> extends StatelessWidget {
  const ChipFilterBar({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
    required this.labelOf,
    this.padding = const EdgeInsets.symmetric(horizontal: AppSpacing.md),
  });

  final List<T> options;
  final T selected;
  final ValueChanged<T> onSelected;
  final String Function(T) labelOf;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: padding,
        itemCount: options.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
        itemBuilder: (context, i) {
          final o = options[i];
          return Center(
            child: ChoiceChip(
              label: Text(labelOf(o)),
              selected: o == selected,
              onSelected: (_) => onSelected(o),
            ),
          );
        },
      ),
    );
  }
}

/// 가로 스크롤 카드 섹션의 목록 부분.
class HorizontalCardList extends StatelessWidget {
  const HorizontalCardList({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.height = 140,
    this.itemWidth = 220,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final double height;
  final double itemWidth;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        itemCount: itemCount,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
        itemBuilder: (context, i) =>
            SizedBox(width: itemWidth, child: itemBuilder(context, i)),
      ),
    );
  }
}
