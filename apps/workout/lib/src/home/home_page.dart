import 'package:factory_core/factory_core.dart';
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
    final doneToday = isTodayDone(home);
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
                    if (doneToday) ...[
                      Icon(Icons.check_circle, color: theme.colorScheme.primary),
                      const SizedBox(width: AppSpacing.sm),
                    ],
                    Expanded(
                      child: Text(
                        doneToday ? '오늘 학습 완료!' : '오늘 학습했나요?',
                        key: const ValueKey('home-today-title'),
                        style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    Text('🔥 ${home.streak.current}일', style: theme.textTheme.titleMedium),
                  ],
                ),
                if (doneToday) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    _doneSummary(home),
                    key: const ValueKey('home-done-summary'),
                    style: theme.textTheme.bodyMedium,
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                if (home.weekChecks.isNotEmpty)
                  WeekCheckStrip(
                    states: weekCheckStates(home.weekChecks),
                    labels: weekCheckLabels(home.weekChecks),
                  ),
                // 오늘 끝냈으면 진행 바는 숨긴다(current_day가 이미 다음 Day라 0/14로 보이기 때문)
                if (!doneToday && t != null && cd?.type == DayType.study) ...[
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
                if (doneToday) ...[
                  FilledButton.icon(
                    key: const ValueKey('home-today-recordings'),
                    onPressed: () => context.push('/recordings?filter=today'),
                    icon: const Icon(Icons.headphones),
                    label: const Text('오늘 녹음 다시 듣기'),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
                _mainButton(context, cd, t, doneToday: doneToday),
              ],
            ),
          ),
        ),
        // 월간 평가 기준 미달 → 7일 동안 복습 추천 카드 (PRD 2.10). 누르면 지난 4주 중 고른 주의 대화문 롤플레이로 바로
        if (home.reviewRecommendWeekNo case final rw?)
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm),
            child: AppCard(
              key: const ValueKey('home-review-recommend'),
              onTap: () => showReviewRoleplaySheet(context, ref, rw),
              child: Row(
                children: [
                  const Icon(Icons.replay),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('복습 추천', style: theme.textTheme.titleMedium),
                        Text('Week ${rw > 3 ? rw - 3 : 1}–$rw 대화문 롤플레이를 다시 해 보세요.', style: theme.textTheme.bodySmall),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right),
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

  /// 오늘 끝낸 뒤의 요약 한 줄
  String _doneSummary(HomeSummary home) {
    final weekDone = home.weekChecks.where((c) => c.done).length;
    final streak = home.streak.current;
    return [
      if (weekDone > 0) '이번 주 $weekDone일 학습했어요.',
      '내일도 이어 가면 🔥 ${streak + 1}일 연속이에요.',
    ].join(' ');
  }

  /// 주 버튼. [doneToday]면 오늘 몫은 끝났으므로 "다음 Day 미리 하기" 보조 버튼으로 바꾼다
  /// (PRD 2.4: 하루에 여러 Day를 끝낼 수 있다 — 따라잡기 허용).
  Widget _mainButton(BuildContext context, CurrentDay? cd, TodayProgress? t, {bool doneToday = false}) {
    if (cd == null) {
      // 현재 Day가 없음 = 168개 Day를 모두 끝냄(준비 중인 Day가 있으면 그 Day가 current_day로 온다).
      // 예전엔 다음 날부터 '진행할 Day가 없어요. 커리큘럼을 확인해 주세요.'가 떠서 수료한 사용자를 헷갈리게 했고,
      // 수료 화면(M02)으로 가는 길도 홈에 없었다.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('24주 과정을 모두 마쳤어요. 정말 수고했어요!', textAlign: TextAlign.center),
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton.icon(
            key: const ValueKey('home-graduation'),
            onPressed: () => context.push('/week/24/assessment'),
            icon: const Icon(Icons.workspace_premium_outlined),
            label: const Text('수료 화면 보기'),
          ),
        ],
      );
    }
    if (!cd.isReady) {
      return doneToday
          ? const OutlinedButton(onPressed: null, child: Text('다음 Day는 준비 중이에요'))
          : const FilledButton(onPressed: null, child: Text('준비 중인 Day예요'));
    }
    final String label;
    final VoidCallback? onPressed;
    IconData? icon;
    switch (cd.type) {
      case DayType.weeklyCheck:
        label = doneToday ? '주간 말하기 점검 미리 하기' : '주간 말하기 점검 시작';
        icon = Icons.record_voice_over;
        onPressed = () => context.push('/week/${cd.weekNo}/check');
      case DayType.monthlyAssessment:
      case DayType.finalAssessment:
        // F22: 모의 인터뷰가 있는 평가 흐름 (docs/workout-api.md 6-1절)
        final name = cd.type == DayType.finalAssessment ? '최종 말하기 평가' : '월간 말하기 평가';
        label = doneToday ? '$name 미리 하기' : '$name 시작';
        icon = Icons.record_voice_over;
        onPressed = () => context.push('/week/${cd.weekNo}/assessment');
      case DayType.rest:
        return doneToday
            ? const SizedBox.shrink()
            : const FilledButton(onPressed: null, child: Text('오늘은 휴식일이에요'));
      case DayType.study:
      case DayType.unknown:
        final done = t?.stepsDone ?? 0;
        final total = t?.stepsTotal ?? 14;
        final next = t?.nextStep;
        if (doneToday) {
          label = done == 0 || done >= total
              ? '다음 Day 미리 시작 (Week ${cd.weekNo} · Day ${cd.dayNo})'
              : '다음 Day 이어서 하기 ($done/$total)';
        } else {
          label = done == 0 ? '오늘 학습 시작' : (done >= total ? '다시 보기' : '이어서 하기 ($done/$total)');
        }
        onPressed = () {
          if (done > 0 && next != null) {
            context.push('/day/${cd.code}');
            context.push('/day/${cd.code}/step/${next.wire}');
          } else {
            context.push('/day/${cd.code}');
          }
        };
    }
    const key = ValueKey('home-main-cta');
    if (doneToday) {
      return icon == null
          ? OutlinedButton(key: key, onPressed: onPressed, child: Text(label))
          : OutlinedButton.icon(key: key, onPressed: onPressed, icon: Icon(icon), label: Text(label));
    }
    return icon == null
        ? FilledButton(key: key, onPressed: onPressed, child: Text(label))
        : FilledButton.icon(key: key, onPressed: onPressed, icon: Icon(icon), label: Text(label));
  }
}

/// 오늘(사용자 로컬 날짜) 학습을 끝냈는가.
///
/// 서버 `current_day`는 "아직 끝내지 않은 첫 Day"라서 오늘 Day를 끝내면 곧바로 다음 Day로 바뀐다.
/// 그래서 `today.steps_done`만 보면 완료 직후에도 "오늘 학습했나요?"로 보인다.
/// 이번 주 체크(`week_checks`)에서 오늘 날짜가 done인지로 판단한다. [now]는 테스트용.
bool isTodayDone(HomeSummary home, {DateTime? now}) {
  final todayYmd = Formatters.localYmd(now);
  if (home.weekChecks.any((c) => c.date == todayYmd && c.done)) return true;
  final t = home.today;
  return t != null && t.stepsTotal > 0 && t.stepsDone >= t.stepsTotal;
}

/// 복습 추천 대상 주차: 평가 주차 [weekNo]를 포함한 지난 4주(1주 미만은 자른다)
List<int> reviewWeeks(int weekNo) => [for (var w = weekNo > 3 ? weekNo - 3 : 1; w <= weekNo; w++) w];

/// 그 주 대화문 롤플레이 스텝 경로(대화문 전체가 공개되는 Day 5)
String reviewRoleplayPath(int weekNo) =>
    '/day/W${weekNo.toString().padLeft(2, '0')}D5/step/${StepKey.dialogueRoleplay.wire}';

/// 복습 추천 카드 → 지난 4주 중 한 주를 골라 그 주 대화문 롤플레이(Day 5)로 바로 들어간다.
Future<void> showReviewRoleplaySheet(BuildContext context, WidgetRef ref, int weekNo) {
  final weeks = ref.read(curriculumProvider).value?.weeks ?? const <WeekSummary>[];
  String? titleOf(int w) => weeks.where((x) => x.weekNo == w).firstOrNull?.unitTitle;
  return showAppBottomSheet<void>(
    context: context,
    title: '대화문 롤플레이 복습',
    builder: (sheet) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('다시 할 주를 고르면 그 주 대화문 롤플레이로 바로 들어가요.', style: Theme.of(sheet).textTheme.bodySmall),
        const SizedBox(height: AppSpacing.sm),
        for (final w in reviewWeeks(weekNo))
          ListTile(
            key: ValueKey('review-roleplay-$w'),
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(child: Text('W$w')),
            title: Text('Week $w 대화문 롤플레이'),
            subtitle: titleOf(w) == null ? null : Text(titleOf(w)!),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.of(sheet).pop();
              context.push(reviewRoleplayPath(w));
            },
          ),
      ],
    ),
  );
}
