import 'package:factory_ui/factory_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../common/common.dart';
import '../data/data.dart';
import '../drill/audio.dart';
import '../session/session_pages.dart';
import '../session/step_meta.dart';

/// S10 홈 (탭 1)
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(homeProvider);
    final h = async.value;
    final cd = h?.currentDay;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 72,
        title: cd == null
            ? const Text('오늘의 학습')
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Week ${cd.weekNo} · Day ${cd.dayNo}'),
                  Text(
                    '${phaseShortName(cd.phaseCode)} · Unit ${cd.weekNo} ${cd.unitTitle}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(homeProvider.future),
        child: AsyncView(
          value: async,
          onRetry: () => ref.invalidate(homeProvider),
          data: (h) => _HomeBody(home: h),
        ),
      ),
    );
  }
}

class _HomeBody extends ConsumerWidget {
  const _HomeBody({required this.home});
  final HomeSummary home;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cd = home.currentDay;
    final t = home.today;
    final doneToday = t != null && t.stepsDone >= t.stepsTotal;
    return ListView(
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      children: [
        // ① 오늘 학습 카드
        Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: AppCard(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        doneToday ? '오늘 학습 완료' : '오늘 학습했나요?',
                        style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    Text('🔥 ${home.streak.current}일', style: theme.textTheme.titleMedium),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                if (home.weekChecks.isNotEmpty)
                  WeekCheckStrip(
                    states: weekCheckStates(home.weekChecks),
                    labels: weekCheckLabels(home.weekChecks),
                  ),
                if (t != null && cd?.type == DayType.study) ...[
                  const SizedBox(height: AppSpacing.md),
                  SegmentedProgressBar(
                    segments: t.stages.isNotEmpty
                        ? [for (final s in t.stages) (s.done, s.total)]
                        : [(t.stepsDone, t.stepsTotal)],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    t.nextStep == null ? '14스텝 모두 완료' : '다음: ${t.nextStep!.label} ${t.nextStep!.title}',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                _mainButton(context, cd, t),
              ],
            ),
          ),
        ),
        // ② 이번 주 대화문
        if (home.dialogue case final d?)
          _section(
            context,
            '이번 주 대화문',
            AppCard(
              child: Row(
                children: [
                  ProgressRing(
                    value: d.totalLines == 0 ? 0 : d.learnedLines / d.totalLines,
                    size: 56,
                    strokeWidth: 6,
                    center: Text('${d.learnedLines}/${d.totalLines}', style: theme.textTheme.labelSmall),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Text(
                      '외운 줄 ${d.learnedLines}/${d.totalLines}줄'
                      '${cd != null && cd.dayNo < 5 ? '\nDay 5 완성까지 ${5 - cd.dayNo}일' : ''}',
                    ),
                  ),
                  TextButton(
                    onPressed: () => context.push('/curriculum/week/${d.weekNo}'),
                    child: const Text('대화문 듣기'),
                  ),
                ],
              ),
            ),
          ),
        // ④ 복습 카드
        if (home.reviewDueCount > 0)
          _section(
            context,
            '복습',
            AppCard(
              onTap: () => context.push('/review'),
              child: Row(
                children: [
                  const Icon(Icons.style_outlined),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(child: Text('복습할 단어 ${home.reviewDueCount}개', style: theme.textTheme.titleMedium)),
                  FilledButton.tonal(
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                    onPressed: () => context.push('/review'),
                    child: const Text('복습하기'),
                  ),
                ],
              ),
            ),
          ),
        // ⑤ 이번 주 TED
        if (home.ted case final ted?)
          _section(
            context,
            '이번 주 TED',
            AppCard(
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    child: ted.youtubeId == null
                        ? Container(
                            width: 96,
                            height: 54,
                            color: theme.colorScheme.surfaceContainerHighest,
                            child: const Icon(Icons.ondemand_video),
                          )
                        : Image.network(
                            'https://img.youtube.com/vi/${ted.youtubeId}/mqdefault.jpg',
                            width: 96,
                            height: 54,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => const SizedBox(width: 96, height: 54, child: Icon(Icons.ondemand_video)),
                          ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(ted.title, style: theme.textTheme.titleSmall, maxLines: 2, overflow: TextOverflow.ellipsis),
                        Text(ted.speaker, style: theme.textTheme.bodySmall),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        // ⑥ 오늘의 단어 미리보기
        if (home.todayWords.isNotEmpty) ...[
          const SectionHeader(title: '오늘의 단어', subtitle: '칩을 누르면 발음을 들려줘요'),
          SizedBox(
            height: 48,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              itemCount: home.todayWords.length,
              separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
              itemBuilder: (context, i) {
                final w = home.todayWords[i];
                return ActionChip(
                  avatar: const Icon(Icons.volume_up, size: 18),
                  label: Text(w.text),
                  tooltip: w.meaningKo,
                  onPressed: () => ref.read(ttsServiceProvider).speak(w.text),
                );
              },
            ),
          ),
        ],
        // ⑦ 최근 종합 테스트
        if (home.lastTest case final lt?)
          _section(
            context,
            '최근 종합 테스트',
            AppCard(
              child: Row(
                children: [
                  Expanded(child: Text('${lt.dayCode} · ${lt.score}점', style: theme.textTheme.titleMedium)),
                  StatusBadge(
                    label: lt.passed ? '통과' : '미통과',
                    tone: lt.passed ? BadgeTone.success : BadgeTone.warning,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _section(BuildContext context, String title, Widget child) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(title: title),
          Padding(padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md), child: child),
        ],
      );

  Widget _mainButton(BuildContext context, CurrentDay? cd, TodayProgress? t) {
    if (cd == null) {
      return const Text('진행할 Day가 없어요. 커리큘럼을 확인해 주세요.', textAlign: TextAlign.center);
    }
    if (!cd.isReady) {
      return const FilledButton(onPressed: null, child: Text('준비 중인 Day예요'));
    }
    switch (cd.type) {
      case DayType.weeklyCheck:
      case DayType.monthlyAssessment:
      case DayType.finalAssessment:
        // MVP: 월간·최종 평가일도 주간 점검 흐름으로 완료한다(docs/workout-api.md 6절)
        return FilledButton.icon(
          key: const ValueKey('home-main-cta'),
          onPressed: () => context.push('/week/${cd.weekNo}/check'),
          icon: const Icon(Icons.record_voice_over),
          label: Text(cd.type == DayType.weeklyCheck ? '주간 말하기 점검 시작' : '월간 말하기 점검 시작'),
        );
      case DayType.rest:
        return const FilledButton(onPressed: null, child: Text('오늘은 휴식일이에요'));
      case DayType.study:
      case DayType.unknown:
        final done = t?.stepsDone ?? 0;
        final total = t?.stepsTotal ?? 14;
        final next = t?.nextStep;
        final label = done == 0 ? '오늘 학습 시작' : (done >= total ? '다시 보기' : '이어서 하기 ($done/$total)');
        return FilledButton(
          key: const ValueKey('home-main-cta'),
          onPressed: () {
            if (done > 0 && next != null) {
              context.push('/day/${cd.code}');
              context.push('/day/${cd.code}/step/${next.wire}');
            } else {
              context.push('/day/${cd.code}');
            }
          },
          child: Text(label),
        );
    }
  }
}
