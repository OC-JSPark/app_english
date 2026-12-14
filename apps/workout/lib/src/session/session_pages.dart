import 'package:factory_core/factory_core.dart';
import 'package:factory_ui/factory_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../common/common.dart';
import '../data/data.dart';
import '../steps/stage1_steps.dart';
import '../steps/stage2_steps.dart';
import '../steps/stage3_steps.dart';
import 'step_meta.dart';
import 'step_session.dart';

/// L01–L14: 스텝 경로(`/day/:code/step/:step`) → 스텝 화면
class StepPage extends StatelessWidget {
  const StepPage({super.key, required this.dayCode, required this.step});
  final String dayCode;
  final StepKey step;

  @override
  Widget build(BuildContext context) {
    return StepScaffold(
      dayCode: dayCode,
      step: step,
      builder: (context, s) => switch (step) {
        StepKey.wordSound => WordSoundStep(session: s),
        StepKey.exampleSpeak => ExampleSpeakStep(session: s),
        StepKey.dialogueMimmem => DialogueMimMemStep(session: s),
        StepKey.patternDrill => PatternDrillStep(session: s),
        StepKey.tedShadow => TedShadowStep(session: s),
        StepKey.dialogueRoleplay => RolePlayStep(session: s),
        StepKey.retell => RetellStep(session: s),
        StepKey.fiveSentences => FiveSentencesStep(session: s),
        StepKey.impromptu => ImpromptuStep(session: s),
        StepKey.writing => WritingStep(session: s),
        StepKey.wordSets => WordSetsStep(session: s),
        StepKey.patternOverlearn => PatternOverlearnStep(session: s),
        StepKey.tedRecall => TedRecallStep(session: s),
        StepKey.finalTest => FinalTestStep(session: s),
      },
    );
  }
}

/// L00 하루 세션: 3단계 아코디언, 스텝 순서 잠금, 하단 [다음 스텝 시작]
class DaySessionPage extends ConsumerStatefulWidget {
  const DaySessionPage({super.key, required this.dayCode});
  final String dayCode;

  @override
  ConsumerState<DaySessionPage> createState() => _DaySessionPageState();
}

class _DaySessionPageState extends ConsumerState<DaySessionPage> {
  bool _started = false;
  bool _completing = false;

  void _start(DayContent day) {
    if (_started || day.day.isCompleted) return;
    _started = true;
    ref.read(dayRepositoryProvider).start(widget.dayCode).then((_) {}, onError: (_) {});
  }

  Future<void> _openStep(StepKey step) async {
    await context.push('/day/${widget.dayCode}/step/${step.wire}');
    ref.invalidate(dayContentProvider(widget.dayCode));
  }

  Future<void> _complete() async {
    setState(() => _completing = true);
    try {
      final r = await ref.read(dayRepositoryProvider).complete(widget.dayCode);
      ref.invalidate(homeProvider);
      ref.invalidate(curriculumProvider);
      ref.invalidate(dayContentProvider(widget.dayCode));
      if (mounted) context.pushReplacement('/day/${widget.dayCode}/done', extra: r);
    } catch (e) {
      if (mounted) showSnack(context, errorMessage(e));
    } finally {
      if (mounted) setState(() => _completing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(dayContentProvider(widget.dayCode));
    final day = async.value;
    return Scaffold(
      key: ValueKey('day-page-${widget.dayCode}'),
      appBar: AppBar(
        title: Text(day == null
            ? widget.dayCode
            : 'Week ${day.day.weekNo} · Day ${day.day.dayNo}${day.day.unitTitle == null ? '' : ' · ${day.day.unitTitle}'}'),
      ),
      body: async.hasError && !async.hasValue
          ? _error(async.error!)
          : AsyncView(
              value: async,
              onRetry: () => ref.invalidate(dayContentProvider(widget.dayCode)),
              data: (d) {
                WidgetsBinding.instance.addPostFrameCallback((_) => _start(d));
                return _body(d);
              },
            ),
      bottomNavigationBar: day == null || !day.day.isReady
          ? null
          : BottomCtaBar(
              child: day.nextStep == null
                  ? FilledButton(
                      onPressed: _completing || day.day.isCompleted
                          ? (day.day.isCompleted ? () => context.go('/home') : null)
                          : _complete,
                      child: Text(day.day.isCompleted ? '홈으로' : '세션 마치기'),
                    )
                  : FilledButton(
                      key: const ValueKey('start-next-step'),
                      onPressed: () => _openStep(day.nextStep!),
                      child: Text('다음 스텝 시작 · ${day.nextStep!.label} ${day.nextStep!.title}'),
                    ),
            ),
    );
  }

  Widget _error(Object e) {
    if (errorCode(e) == 'DAY_LOCKED') {
      return const Center(
        child: EmptyState(
          icon: Icons.lock_outline,
          title: '아직 열리지 않은 Day예요',
          message: '앞 Day를 먼저 끝내면 열려요.',
        ),
      );
    }
    return ErrorView(
      message: errorMessage(e),
      onRetry: () => ref.invalidate(dayContentProvider(widget.dayCode)),
    );
  }

  Widget _body(DayContent day) {
    final theme = Theme.of(context);
    if (!day.day.isReady) {
      return const Center(child: EmptyState(icon: Icons.hourglass_empty, title: '준비 중인 Day예요'));
    }
    final done = day.completedCount;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        AppProgressBar(value: done / 14, label: '$done/14'),
        const SizedBox(height: AppSpacing.md),
        for (final stage in stages) _stage(theme, day, stage),
      ],
    );
  }

  Widget _stage(ThemeData theme, DayContent day, StageInfo stage) {
    final steps = stage.steps;
    final doneCount = steps.where((s) => day.step(s)?.isCompleted ?? false).length;
    final locked = isStepLocked(day, steps.first);
    final current = day.nextStep?.stage == stage.number;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: ExpansionTile(
          key: PageStorageKey('stage-${stage.number}'),
          initiallyExpanded: current,
          leading: Icon(
            doneCount == steps.length
                ? Icons.check_circle
                : (locked ? Icons.lock_outline : Icons.play_circle_outline),
            color: doneCount == steps.length ? AppColors.success : null,
          ),
          title: Text('${stage.number}단계 · ${stage.title}'),
          subtitle: Text('${stage.minutes}분 · $doneCount/${steps.length}'),
          children: [
            for (final s in steps)
              StepListTile(
                number: s.label,
                title: s.title,
                subtitle: '${s.minutes}분',
                state: _tileState(day, s),
                onTap: () => _openStep(s),
              ),
          ],
        ),
      ),
    );
  }

  StepTileState _tileState(DayContent day, StepKey s) {
    final p = day.step(s);
    if (p?.isCompleted ?? false) return StepTileState.done;
    if (isStepLocked(day, s)) return StepTileState.locked;
    if (p != null && p.state.isNotEmpty) return StepTileState.inProgress;
    return StepTileState.notStarted;
  }
}

/// L15 세션 완료
class SessionCompletePage extends ConsumerWidget {
  const SessionCompletePage({super.key, required this.dayCode, this.result});
  final String dayCode;
  final DayCompleteResult? result;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final home = ref.watch(homeProvider);
    final day = ref.watch(dayContentProvider(dayCode)).value;
    final test = day?.step(StepKey.finalTest)?.state;
    final dialogue = day?.dialogue;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            const SizedBox(height: AppSpacing.lg),
            Icon(Icons.celebration, size: 72, color: theme.colorScheme.primary),
            const SizedBox(height: AppSpacing.md),
            Text('오늘 학습 완료!', textAlign: TextAlign.center, style: theme.textTheme.headlineMedium),
            const SizedBox(height: AppSpacing.sm),
            Text('3단계 14스텝을 모두 마쳤어요.', textAlign: TextAlign.center, style: theme.textTheme.bodyLarge),
            const SizedBox(height: AppSpacing.lg),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 800),
              builder: (_, v, _) => Opacity(
                opacity: v,
                child: Transform.scale(
                  scale: 0.8 + 0.2 * v,
                  child: Text(
                    '🔥 ${result?.streak.current ?? home.value?.streak.current ?? '-'}일 연속',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall,
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: AppSpacing.sm,
              crossAxisSpacing: AppSpacing.sm,
              childAspectRatio: 1.6,
              children: [
                StatTile(
                  label: '종합 테스트',
                  value: test == null || test['best_score'] == null ? '-' : '${test['best_score']}점',
                  icon: Icons.fact_check_outlined,
                ),
                const StatTile(label: '패턴 과잉훈련', value: '60회', icon: Icons.repeat),
                StatTile(
                  label: '대화문 진행',
                  value: dialogue == null ? '-' : '${dialogue.lines.length}/${dialogue.totalLines}줄',
                  icon: Icons.forum_outlined,
                ),
                StatTile(
                  label: '완료 날짜',
                  value: result?.completedLocalDate ?? Formatters.ymd(DateTime.now()),
                  icon: Icons.event_available,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            if (home.value case final h?)
              AppCard(
                child: WeekCheckStrip(
                  states: weekCheckStates(h.weekChecks),
                  labels: weekCheckLabels(h.weekChecks),
                ),
              ),
            const SizedBox(height: AppSpacing.xl),
            FilledButton(onPressed: () => context.go('/home'), child: const Text('홈으로')),
            const SizedBox(height: AppSpacing.sm),
            OutlinedButton.icon(
              key: const ValueKey('done-recordings'),
              onPressed: () => context.push('/recordings?filter=today'),
              icon: const Icon(Icons.headphones),
              label: const Text('오늘 녹음 다시 듣기'),
            ),
            const SizedBox(height: AppSpacing.sm),
            OutlinedButton(onPressed: () => context.go('/records'), child: const Text('기록 보기')),
          ],
        ),
      ),
    );
  }
}

String _weekday(String ymd) {
  final d = parseYmd(ymd);
  if (d == null) return '';
  return const ['월', '화', '수', '목', '금', '토', '일'][d.weekday - 1];
}

/// 홈 등에서 쓰는 주간 체크 상태 변환
List<DayCheckState> weekCheckStates(List<WeekCheck> checks) => [
      for (final c in checks)
        if (c.done)
          DayCheckState.done
        else if (parseYmd(c.date) == today())
          DayCheckState.today
        else if (parseYmd(c.date)?.isAfter(today()) ?? false)
          DayCheckState.future
        else
          DayCheckState.missed,
    ];

List<String> weekCheckLabels(List<WeekCheck> checks) => [for (final c in checks) _weekday(c.date)];
