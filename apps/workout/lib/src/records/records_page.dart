import 'package:factory_core/factory_core.dart';
import 'package:factory_data/factory_data.dart';
import 'package:factory_ui/factory_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../common/common.dart';
import '../data/data.dart';
import 'progress_widgets.dart';

/// S40 기록 (탭 4): 지표 카드, 달력, 테스트 추이, 지난 학습 기록(무한 스크롤)
class RecordsPage extends ConsumerWidget {
  const RecordsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(statsProvider);
    final history = ref.watch(historyProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('기록')),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(assessmentListProvider);
          ref.invalidate(historyProvider);
          ref.invalidate(statsProvider);
          await ref.read(statsProvider.future);
        },
        child: NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (n.metrics.extentAfter < 400) {
              ref.read(historyProvider.notifier).loadMore().catchError((_) {});
            }
            return false;
          },
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: AsyncView(
                  value: stats,
                  onRetry: () => ref.invalidate(statsProvider),
                  data: (s) => _StatsSection(stats: s),
                ),
              ),
              // S42 녹음 보관함 (기기 로컬)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
                  child: AppCard(
                    key: const ValueKey('records-recordings'),
                    onTap: () => context.push('/recordings'),
                    child: Row(
                      children: [
                        const Icon(Icons.library_music_outlined),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('녹음 보관함', style: Theme.of(context).textTheme.titleMedium),
                              Text('이 기기에 저장된 내 녹음 다시 듣기', style: Theme.of(context).textTheme.bodySmall),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right),
                      ],
                    ),
                  ),
                ),
              ),
              // S41 평가 기록 (월간·최종 말하기 평가)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
                  // 말하기 성장 카드(PRD 5.6): 회차 수 + 루브릭 평균 추이 꺾은선 → S41
                  child: AppCard(
                    key: const ValueKey('records-assessments'),
                    onTap: () => context.push('/assessments'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.record_voice_over_outlined),
                            const SizedBox(width: AppSpacing.md),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('평가 기록 · 말하기 성장', style: Theme.of(context).textTheme.titleMedium),
                                  Text(_assessmentSummary(ref.watch(assessmentListProvider).value),
                                      style: Theme.of(context).textTheme.bodySmall),
                                ],
                              ),
                            ),
                            const Icon(Icons.chevron_right),
                          ],
                        ),
                        if (ref.watch(assessmentListProvider).value?.items.any((i) => i.rubricAvg != null) ??
                            false) ...[
                          const SizedBox(height: AppSpacing.md),
                          RubricTrendChart(items: ref.watch(assessmentListProvider).value!.items),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              const SliverToBoxAdapter(child: SectionHeader(title: '지난 학습 기록')),
              ..._history(context, ref, history),
              const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.xl)),
            ],
          ),
        ),
      ),
    );
  }

  /// 평가 카드 부제: 회차 수 + 루브릭 평균 추이
  String _assessmentSummary(AssessmentList? list) {
    final done = [for (final i in list?.items ?? const <AssessmentListItem>[]) if (i.rubricAvg != null) i];
    if (done.isEmpty) return '월간 말하기 평가 회차별 루브릭·퀴즈 점수';
    return '평가 ${done.length}회 · 회차별 상세와 답변 비교 재생';
  }

  List<Widget> _history(BuildContext context, WidgetRef ref, AsyncValue<PagedResult<HistoryItem>> history) {
    if (!history.hasValue) {
      return [
        SliverToBoxAdapter(
          child: history.hasError
              ? ErrorView(message: errorMessage(history.error!), onRetry: () => ref.invalidate(historyProvider))
              : const Padding(padding: EdgeInsets.all(AppSpacing.lg), child: LoadingView()),
        ),
      ];
    }
    final page = history.requireValue;
    if (page.items.isEmpty) {
      return const [
        SliverToBoxAdapter(
          child: EmptyState(icon: Icons.history, title: '아직 기록이 없어요', message: '첫 세션을 끝내면 여기에 쌓여요.'),
        ),
      ];
    }
    return [
      SliverList.builder(
        itemCount: page.items.length,
        itemBuilder: (context, i) {
          final h = page.items[i];
          return ListTile(
            key: ValueKey('history-item-${h.dayCode}'),
            minTileHeight: 64,
            leading: CircleAvatar(child: Text('${h.weekNo}-${h.dayNo}', style: Theme.of(context).textTheme.labelSmall)),
            title: Text('Week ${h.weekNo} · Day ${h.dayNo} · ${h.unitTitle}'),
            subtitle: Text([
              h.completedLocalDate,
              if (h.activeSec > 0) Formatters.duration(Duration(seconds: h.activeSec)),
              if (h.journalFirstLine != null) h.journalFirstLine!,
            ].join(' · '), maxLines: 2, overflow: TextOverflow.ellipsis),
            trailing: h.testScore == null ? null : StatusBadge(label: '${h.testScore}점', tone: h.testScore! >= 80 ? BadgeTone.success : BadgeTone.neutral),
          );
        },
      ),
      if (page.nextPage != null)
        const SliverToBoxAdapter(
          child: Padding(padding: EdgeInsets.all(AppSpacing.md), child: Center(child: CircularProgressIndicator())),
        ),
    ];
  }
}

class _StatsSection extends StatelessWidget {
  const _StatsSection({required this.stats});
  final WorkoutStats stats;

  @override
  Widget build(BuildContext context) {
    final s = stats;
    String pct(double? v) => v == null ? '-' : '${(v <= 1 ? v * 100 : v).round()}%';
    final tiles = [
      StatTile(key: const ValueKey('stats-streak-current'), label: '연속 일수', value: '${s.streakCurrent}일', icon: Icons.local_fire_department_outlined),
      StatTile(label: '최장 연속', value: '${s.streakLongest}일', icon: Icons.emoji_events_outlined),
      StatTile(label: '누적 학습 시간', value: Formatters.duration(s.totalActive), icon: Icons.timer_outlined),
      StatTile(label: '누적 말하기 시간', value: Formatters.duration(s.totalSpeaking), icon: Icons.mic_none),
      // 단어(공식 800)와 표현(13주차부터)은 따로 센다(0010). 예전엔 합쳐 세서 800을 넘을 수 있었다.
      StatTile(
        key: const ValueKey('stats-words'),
        label: '익힌 단어',
        value: '${s.masteredWords}/${s.totalWords}',
        icon: Icons.menu_book_outlined,
        caption: '배운 단어 ${s.learnedWords}개',
      ),
      if (s.totalExpressions > 0)
        StatTile(
          key: const ValueKey('stats-expressions'),
          label: '익힌 표현',
          value: '${s.masteredExpressions}/${s.totalExpressions}',
          icon: Icons.chat_bubble_outline,
          caption: '배운 표현 ${s.learnedExpressions}개',
        ),
      StatTile(label: '외운 대화문', value: '${s.dialoguesMemorized}개', icon: Icons.forum_outlined),
      StatTile(label: '패턴 과잉훈련', value: '${s.overlearnTotal}회', icon: Icons.repeat),
      StatTile(
        label: '종합 테스트',
        value: s.testAvg == null ? '-' : '${s.testAvg!.round()}점',
        icon: Icons.fact_check_outlined,
        caption: '통과율 ${pct(s.testPassRate)}',
      ),
    ];
    final now = DateTime.now();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: AppSpacing.sm,
            crossAxisSpacing: AppSpacing.sm,
            childAspectRatio: 1.5,
            children: tiles,
          ),
        ),
        const SectionHeader(title: '학습 달력'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: AppCard(
            child: MonthCalendar(
              markedDates: {for (final d in s.completedDates) ?parseYmd(d)},
              initialMonth: now,
              today: now,
            ),
          ),
        ),
        if (s.canDoByPhase.isNotEmpty) ...[
          const SectionHeader(title: 'Can-do 현황', subtitle: '주간 점검에서 "예"로 체크한 수 / 전체'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            child: AppCard(child: CanDoStatusList(phases: s.canDoByPhase)),
          ),
        ],
        if (s.recentTests.isNotEmpty) ...[
          // 서버가 최근 20개 Day를 오래된 것부터 준다(0011) → 왼쪽이 오래된 것
          SectionHeader(
            title: '종합 테스트 점수 추이',
            subtitle: '최근 ${s.recentTests.length < 20 ? '${s.recentTests.length}' : '20'} Day · 왼쪽이 오래된 것 · 선은 통과 기준 80점',
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            child: AppCard(
              key: const ValueKey('records-test-trend'),
              child: MiniBarChart(
                values: [for (final t in s.recentTests) t.score.toDouble()],
                threshold: 80,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
