import 'package:factory_ui/factory_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../common/common.dart';
import '../data/data.dart';
import '../drill/audio.dart';
import '../drill/role_play.dart';

/// S11 커리큘럼 (탭 2): 페이즈 칩 필터, 페이즈 Can-do, 주차 카드
class CurriculumPage extends ConsumerStatefulWidget {
  const CurriculumPage({super.key});

  @override
  ConsumerState<CurriculumPage> createState() => _CurriculumPageState();
}

class _CurriculumPageState extends ConsumerState<CurriculumPage> {
  String _phase = 'ALL';
  final Map<int, GlobalKey> _weekKeys = {};
  bool _scrolled = false;

  void _scrollToCurrent(Curriculum c) {
    if (_scrolled || c.currentWeekNo == null) return;
    _scrolled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _weekKeys[c.currentWeekNo]?.currentContext;
      if (ctx != null) Scrollable.ensureVisible(ctx, alignment: 0.2, duration: const Duration(milliseconds: 300));
    });
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(curriculumProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('커리큘럼')),
      body: AsyncView(
        value: async,
        onRetry: () => ref.invalidate(curriculumProvider),
        data: (c) {
          final options = ['ALL', ...c.phases.map((p) => p.code)];
          final phases = c.phases.where((p) => _phase == 'ALL' || p.code == _phase).toList();
          _scrollToCurrent(c);
          return Column(
            children: [
              ChipFilterBar<String>(
                options: options,
                selected: _phase,
                labelOf: (code) => code == 'ALL' ? '전체' : '$code ${phaseShortName(code)}',
                onSelected: (v) => setState(() => _phase = v),
              ),
              Expanded(
                child: phases.isEmpty
                    ? const Center(child: EmptyState(title: '커리큘럼이 비어 있어요'))
                    : ListView(
                        padding: const EdgeInsets.only(bottom: AppSpacing.xl),
                        children: [for (final p in phases) ..._phaseSection(context, p, c.currentWeekNo)],
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _phaseSection(BuildContext context, PhaseSummary p, int? current) {
    final theme = Theme.of(context);
    return [
      SectionHeader(
        title: '${p.code} ${p.title}',
        subtitle: 'Week ${p.weekFrom}–${p.weekTo}${p.targetLevel == null ? '' : ' · ${p.targetLevel}'}',
      ),
      if (p.canDo.isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: Card(
            clipBehavior: Clip.antiAlias,
            child: ExpansionTile(
              title: const Text('페이즈 종료 Can-do'),
              childrenPadding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              children: [for (final c in p.canDo) Text('• $c')],
            ),
          ),
        ),
      for (final w in p.weeks)
        Padding(
          key: _weekKeys.putIfAbsent(w.weekNo, GlobalKey.new),
          padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
          child: AppCard(
            onTap: () => context.push('/curriculum/week/${w.weekNo}'),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Week ${w.weekNo} · ${w.unitTitle}',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: w.weekNo == current ? FontWeight.w800 : null,
                          )),
                      if (w.tedTitle != null)
                        Text('TED · ${w.tedTitle}', style: theme.textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: AppSpacing.xs),
                      Wrap(
                        spacing: AppSpacing.xs,
                        runSpacing: AppSpacing.xs,
                        children: [
                          if (w.status != ProgressStatus.locked) StatusBadge(label: '${w.progressPct}%'),
                          if (w.assessment == AssessmentKind.monthly)
                            const StatusBadge(label: '★ 월간 평가', tone: BadgeTone.warning),
                          if (w.assessment == AssessmentKind.finalExam)
                            const StatusBadge(label: '◆ 최종 평가', tone: BadgeTone.warning),
                          if (!w.isReady) const StatusBadge(label: '준비 중'),
                        ],
                      ),
                    ],
                  ),
                ),
                switch (w.status) {
                  ProgressStatus.done => const Icon(Icons.check_circle, color: AppColors.success),
                  ProgressStatus.locked => Icon(Icons.lock_outline, color: theme.colorScheme.outline),
                  _ => const StatusBadge(label: '진행 중', tone: BadgeTone.primary),
                },
              ],
            ),
          ),
        ),
    ];
  }
}

/// S12 주차 상세
class WeekDetailPage extends ConsumerWidget {
  const WeekDetailPage({super.key, required this.weekNo});
  final int weekNo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(weekDetailProvider(weekNo));
    return Scaffold(
      appBar: AppBar(title: Text('Week $weekNo')),
      body: AsyncView(
        value: async,
        onRetry: () => ref.invalidate(weekDetailProvider(weekNo)),
        data: (w) => _body(context, ref, w),
      ),
    );
  }

  Widget _body(BuildContext context, WidgetRef ref, WeekDetail w) {
    final theme = Theme.of(context);
    final check = w.weeklyCheck;
    final dlg = w.dialogue;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        Text('Unit $weekNo · ${w.unitTitle}', style: theme.textTheme.headlineSmall),
        if (w.situationKo != null) Text(w.situationKo!),
        const SizedBox(height: AppSpacing.sm),
        AppProgressBar(value: w.progressPct / 100, label: '${w.progressPct}%'),
        if (w.canDo.isNotEmpty) ...[
          const SectionHeader(title: '이번 주 Can-do', padding: EdgeInsets.only(top: AppSpacing.lg, bottom: AppSpacing.sm)),
          for (var i = 0; i < w.canDo.length; i++)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                check?.canDoResults[i] == true ? Icons.check_box : Icons.check_box_outline_blank,
                color: check?.canDoResults[i] == true ? AppColors.success : null,
              ),
              title: Text(w.canDo[i]),
              subtitle: check == null ? null : Text(check.canDoResults[i] == true ? '할 수 있어요' : '아직'),
            ),
        ],
        if (dlg != null) ...[
          SectionHeader(
            title: '대화문 · ${dlg.title}',
            subtitle: '공개된 줄 ${dlg.revealedLines.length}/${dlg.totalLines}',
            padding: const EdgeInsets.only(top: AppSpacing.lg, bottom: AppSpacing.sm),
            trailing: dlg.revealedLines.isEmpty
                ? null
                : TextButton.icon(
                    onPressed: () => playDialogue(
                      ref.read(ttsServiceProvider),
                      [
                        for (final l in dlg.revealedLines)
                          DialogueLineView(id: l.id, seq: l.seq, speaker: l.speaker, textEn: l.textEn, textKo: l.textKo),
                      ],
                    ),
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('전체 듣기'),
                  ),
          ),
          for (var seq = 1; seq <= dlg.totalLines; seq++)
            if (dlg.revealedLines.where((l) => l.seq == seq).firstOrNull case final l?)
              DialogueBubble(
                line: DialogueLineView(id: l.id, seq: l.seq, speaker: l.speaker, textEn: l.textEn, textKo: l.textKo),
                isMine: l.speaker == 'B',
              )
            else
              DialogueBubble(
                line: DialogueLineView(id: '$seq', seq: seq, speaker: '·', textEn: '', textKo: ''),
                isMine: seq.isEven,
                hideText: true,
              ),
        ],
        const SectionHeader(title: 'Day 목록', padding: EdgeInsets.only(top: AppSpacing.lg, bottom: AppSpacing.sm)),
        for (final d in w.days) _dayTile(context, ref, d),
      ],
    );
  }

  Widget _dayTile(BuildContext context, WidgetRef ref, DaySummary d) {
    final type = switch (d.type) {
      DayType.study => '학습',
      DayType.weeklyCheck => '주간 말하기 점검',
      DayType.monthlyAssessment => '월간 평가',
      DayType.finalAssessment => '최종 평가',
      DayType.rest => '휴식',
      DayType.unknown => '',
    };
    final locked = d.status == ProgressStatus.locked;
    final sub = [
      type,
      if (d.type == DayType.study) '${d.stepsDone}/14',
      if (d.testScore != null) '테스트 ${d.testScore}점',
      if (!d.isReady) '준비 중',
    ].join(' · ');
    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: ListTile(
        minTileHeight: 64,
        leading: CircleAvatar(child: Text('${d.dayNo}')),
        title: Text('Day ${d.dayNo}'),
        subtitle: Text(sub),
        trailing: switch (d.status) {
          ProgressStatus.done => const Icon(Icons.check_circle, color: AppColors.success),
          ProgressStatus.locked => const Icon(Icons.lock_outline),
          _ => d.type == DayType.rest ? null : const Icon(Icons.chevron_right),
        },
        onTap: () {
          if (d.type == DayType.rest) {
            showSnack(context, 'Day 7은 휴식일이에요. 푹 쉬고 다음 주에 만나요!');
          } else if (!d.isReady) {
            showSnack(context, '아직 준비 중인 Day예요.');
          } else if (locked) {
            _preview(context, d);
          } else if (d.type == DayType.study) {
            context.push('/day/${d.code}');
          } else if (d.type == DayType.monthlyAssessment || d.type == DayType.finalAssessment) {
            context.push('/week/$weekNo/assessment');
          } else {
            context.push('/week/$weekNo/check');
          }
        },
      ),
    );
  }

  void _preview(BuildContext context, DaySummary d) {
    showAppBottomSheet<void>(
      context: context,
      title: 'Day ${d.dayNo} 미리보기',
      builder: (context) => _DayPreview(code: d.code),
    );
  }
}

/// 잠긴 Day 미리보기(오늘의 단어·패턴만)
class _DayPreview extends ConsumerWidget {
  const _DayPreview({required this.code});
  final String code;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(dayPreviewProvider(code));
    return AsyncView(
      value: async,
      data: (d) => ListView(
        shrinkWrap: true,
        children: [
          const Text('아직 잠긴 Day예요. 앞 Day를 끝내면 시작할 수 있어요.'),
          const SizedBox(height: AppSpacing.md),
          Text('오늘의 단어', style: Theme.of(context).textTheme.titleSmall),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [for (final w in d.lexemes) Chip(label: Text('${w.text} ${w.meaningKo}'))],
          ),
          const SizedBox(height: AppSpacing.md),
          Text('패턴', style: Theme.of(context).textTheme.titleSmall),
          for (final p in d.patterns) ListTile(title: Text(p.templateEn), subtitle: Text(p.meaningKo)),
        ],
      ),
    );
  }
}

/// 잠긴 Day 미리보기(`?preview=1`: 단어·패턴만)
final dayPreviewProvider = FutureProvider.autoDispose.family<DayContent, String>(
  (ref, code) => ref.watch(dayRepositoryProvider).fetch(code, preview: true),
);
