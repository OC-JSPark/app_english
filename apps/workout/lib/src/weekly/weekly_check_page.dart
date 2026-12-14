import 'package:factory_data/factory_data.dart';
import 'package:factory_ui/factory_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../common/common.dart';
import '../data/data.dart';
import '../drill/recall.dart';
import '../drill/record_panel.dart';
import '../drill/role_play.dart';
import '../words/quiz_runner.dart';

/// W01 주간 말하기 점검 (Day 6, PRD 2.9): 암송 → 롤플레이 A·B → 단어 퀴즈 → 돌아보기
class WeeklyCheckPage extends ConsumerStatefulWidget {
  const WeeklyCheckPage({super.key, required this.weekNo});
  final int weekNo;

  @override
  ConsumerState<WeeklyCheckPage> createState() => _WeeklyCheckPageState();
}

class _WeeklyCheckPageState extends ConsumerState<WeeklyCheckPage> {
  int _step = 0;
  Recording? _recital;
  String? _recitalRating;
  final Map<String, Recording> _rpTakes = {};
  final Map<String, String> _rpRatings = {};
  String _rpRole = 'B';
  Quiz? _quiz;
  QuizOutcome? _quizOutcome;
  bool _quizLoading = false;
  final Map<int, bool> _canDo = {};
  final _goal = TextEditingController();
  bool _submitting = false;

  @override
  void dispose() {
    _goal.dispose();
    super.dispose();
  }

  /// Day 6 (주간 점검 / 월간·최종 평가일)
  DaySummary? _checkDay(WeekDetail w) => w.days
      .where((d) =>
          d.type == DayType.weeklyCheck ||
          d.type == DayType.monthlyAssessment ||
          d.type == DayType.finalAssessment)
      .firstOrNull;

  /// 녹음 태그(docs/workout-api.md 태그 규칙): 암송 = dialogue, 롤플레이 = dialogue_role, step 없음
  Future<Recording> _save(
    WeekDetail w,
    RecordingTake take,
    Map<String, dynamic> meta, {
    required SpeakingRefType refType,
    String? dialogueId,
  }) async {
    final day = _checkDay(w);
    final r = Recording(
      id: take.id,
      userId: ref.read(authControllerProvider).value?.id ?? '',
      context: day?.type == DayType.weeklyCheck || day == null ? RecordingContext.weeklyCheck : RecordingContext.assessment,
      refType: refType,
      refId: dialogueId,
      meta: meta,
      dayCode: day?.code,
      weekNo: widget.weekNo,
      filePath: take.path,
      durationMs: take.duration.inMilliseconds,
      createdAt: DateTime.now(),
    );
    await ref.read(recordingSyncProvider).record(r);
    return r;
  }

  Future<Recording> _rate(Recording r, String rating) async {
    final u = r.copyWith(selfRating: rating);
    await ref.read(recordingSyncProvider).record(u);
    return u;
  }

  Future<void> _startQuiz() async {
    setState(() => _quizLoading = true);
    try {
      final q = await ref.read(quizRepositoryProvider).create(QuizKind.weekly, weekNo: widget.weekNo);
      if (mounted) setState(() => _quiz = q);
    } catch (e) {
      if (mounted) showSnack(context, errorMessage(e));
    } finally {
      if (mounted) setState(() => _quizLoading = false);
    }
  }

  Future<void> _submit(WeekDetail w) async {
    setState(() => _submitting = true);
    try {
      await ref.read(weeklyCheckRepositoryProvider).submit(
            widget.weekNo,
            WeeklyCheckInput(
              recitationRating: _recitalRating!,
              roleplayRatings: Map.of(_rpRatings),
              quizId: _quizOutcome!.quizId,
              canDoResults: {for (var i = 0; i < w.canDo.length; i++) i: _canDo[i] ?? false},
              nextGoal: _goal.text.trim().isEmpty ? null : _goal.text.trim(),
            ),
          );
      ref.invalidate(homeProvider);
      ref.invalidate(weekDetailProvider(widget.weekNo));
      ref.invalidate(curriculumProvider);
      if (!mounted) return;
      showSnack(context, '주간 말하기 점검 완료! 스트릭에 체크했어요.');
      context.go('/home');
    } catch (e) {
      if (mounted) showSnack(context, '저장하지 못했어요. 다시 시도해 주세요. (${errorMessage(e)})');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  bool _canNext(WeekDetail w) => switch (_step) {
        0 => _recitalRating != null,
        1 => _rpRatings.containsKey('A') && _rpRatings.containsKey('B'),
        2 => _quizOutcome != null,
        _ => w.canDo.isEmpty || _canDo.length == w.canDo.length,
      };

  Future<bool> _confirmLeave() => showConfirmDialog(
        context: context,
        title: '점검을 그만할까요?',
        message: '지금까지 한 녹음은 기기에 남지만, 점검은 처음부터 다시 해야 해요.',
        confirmLabel: '나가기',
      );

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(weekDetailProvider(widget.weekNo));
    final w = async.value;
    final code = w == null ? null : _checkDay(w)?.code;
    // Day 6 콘텐츠에서 대화문 전체(id 포함)를 받는다
    final dayAsync = code == null ? null : ref.watch(dayContentProvider(code));
    _dialogue = dayAsync?.value?.dialogue;
    if (w == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('주간 말하기 점검')),
        body: AsyncView(
          value: async,
          onRetry: () => ref.invalidate(weekDetailProvider(widget.weekNo)),
          data: (_) => const SizedBox.shrink(),
        ),
      );
    }
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmLeave() && context.mounted) context.pop();
      },
      child: StepFormScaffold(
        title: _checkDay(w)?.type == DayType.weeklyCheck || _checkDay(w) == null ? '주간 말하기 점검' : '월간 말하기 점검',
        stepCount: 4,
        currentStep: _step,
        onBack: () async {
          if (_step > 0) {
            setState(() => _step--);
          } else if (await _confirmLeave() && context.mounted) {
            context.pop();
          }
        },
        ctaLabel: _step < 3 ? '다음' : '점검 완료',
        isLoading: _submitting,
        onNext: !_canNext(w) ? null : (_step < 3 ? () => setState(() => _step++) : () => _submit(w)),
        body: switch (_step) {
          0 => _recitation(w),
          1 => _roleplay(w),
          2 => _quizStep(),
          _ => _review(w),
        },
      ),
    );
  }

  Dialogue? _dialogue;

  List<DialogueLineView> _lines(WeekDetail w) {
    final d = _dialogue;
    if (d != null && d.lines.isNotEmpty) {
      return [
        for (final l in [...d.lines]..sort((a, b) => a.seq.compareTo(b.seq)))
          DialogueLineView(id: l.id, seq: l.seq, speaker: l.speaker, textEn: l.textEn, textKo: l.textKo),
      ];
    }
    return [
      for (final l in w.dialogue?.revealedLines ?? const <LineText>[])
        DialogueLineView(id: l.id, seq: l.seq, speaker: l.speaker, textEn: l.textEn, textKo: l.textKo),
    ];
  }

  Widget _recitation(WeekDetail w) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        Text('1. 대화문 전체 암송', style: theme.textTheme.titleLarge),
        const SizedBox(height: AppSpacing.sm),
        Text('텍스트 없이 ${w.dialogue?.title ?? '이번 주 대화문'}의 B 역할 대사 전체를 이어서 말하고 녹음해요.'),
        const SizedBox(height: AppSpacing.xl),
        RecordPanel(
          minDuration: const Duration(seconds: 3),
          onSaved: (t) async {
            final r = await _save(w, t, {'role': 'B'},
                refType: SpeakingRefType.dialogue, dialogueId: _dialogue?.id);
            setState(() => _recital = r);
          },
        ),
        if (_recital != null || _recitalRating != null) ...[
          const SizedBox(height: AppSpacing.lg),
          SelfRatingBar<String>(
            options: Ratings.recitation,
            selected: _recitalRating,
            onSelected: (v) async {
              setState(() => _recitalRating = v);
              if (_recital != null) _recital = await _rate(_recital!, v);
            },
          ),
        ],
      ],
    );
  }

  Widget _roleplay(WeekDetail w) {
    final theme = Theme.of(context);
    final lines = _lines(w);
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        Text('2. 롤플레이 점검 (텍스트 끔)', style: theme.textTheme.titleLarge),
        const SizedBox(height: AppSpacing.sm),
        SegmentedButton<String>(
          segments: [
            ButtonSegment(value: 'B', label: const Text('나 = B'), icon: _rpRatings['B'] != null ? const Icon(Icons.check) : null),
            ButtonSegment(value: 'A', label: const Text('나 = A'), icon: _rpRatings['A'] != null ? const Icon(Icons.check) : null),
          ],
          selected: {_rpRole},
          showSelectedIcon: false,
          onSelectionChanged: (v) => setState(() => _rpRole = v.first),
        ),
        const SizedBox(height: AppSpacing.md),
        if (lines.isEmpty)
          const Text('대화문이 아직 없어요.')
        else
          RolePlayPlayer(
            key: ValueKey('w01-$_rpRole'),
            lines: lines,
            myRole: _rpRole,
            textMode: RoleTextMode.off,
            onRecorded: (t) async {
              final role = _rpRole;
              final r = await _save(w, t, {'role': role, 'text_mode': 'off'},
                  refType: SpeakingRefType.dialogueRole, dialogueId: _dialogue?.id);
              if (mounted) setState(() => _rpTakes[role] = r);
            },
          ),
        if (_rpTakes[_rpRole] != null || _rpRatings[_rpRole] != null) ...[
          const SizedBox(height: AppSpacing.md),
          SelfRatingBar<String>(
            options: Ratings.roleplay,
            selected: _rpRatings[_rpRole],
            onSelected: (v) async {
              final role = _rpRole;
              setState(() => _rpRatings[role] = v);
              if (_rpTakes[role] != null) _rpTakes[role] = await _rate(_rpTakes[role]!, v);
            },
          ),
        ],
      ],
    );
  }

  Widget _quizStep() {
    final q = _quiz;
    if (q != null) {
      return QuizRunner(
        quiz: q,
        onFinished: (o) => setState(() {
          _quiz = null;
          _quizOutcome = o;
        }),
      );
    }
    final o = _quizOutcome;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        Text('3. 이번 주 단어 퀴즈', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: AppSpacing.md),
        if (o != null) QuizResultView(outcome: o, showPass: false),
        if (o == null) const Text('이번 주 단어·표현 전체로 4지선다 퀴즈를 풀어요. 결과는 복습 일정(Leitner)에 반영돼요.'),
        const SizedBox(height: AppSpacing.lg),
        if (o == null)
          FilledButton(onPressed: _quizLoading ? null : _startQuiz, child: const Text('퀴즈 시작')),
      ],
    );
  }

  Widget _review(WeekDetail w) {
    final theme = Theme.of(context);
    final history = ref.watch(historyProvider).value?.items.where((h) => h.weekNo == widget.weekNo).toList() ?? const [];
    final totalSec = history.fold<int>(0, (a, h) => a + h.activeSec);
    final scores = [for (final h in history) if (h.testScore != null) h.testScore!];
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        Text('4. 돌아보기', style: theme.textTheme.titleLarge),
        const SizedBox(height: AppSpacing.sm),
        Row(
          children: [
            Expanded(child: StatTile(label: '학습 시간', value: '${totalSec ~/ 60}분')),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: StatTile(
                label: '테스트 평균',
                value: scores.isEmpty ? '-' : '${(scores.reduce((a, b) => a + b) / scores.length).round()}점',
              ),
            ),
          ],
        ),
        if (history.isNotEmpty) ...[
          const SectionHeader(title: '이번 주 학습일지', padding: EdgeInsets.only(top: AppSpacing.md, bottom: AppSpacing.xs)),
          for (final h in history)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('Day ${h.dayNo} · ${h.completedLocalDate}'),
              subtitle: Text(h.journalFirstLine ?? '(글 없음)'),
            ),
        ],
        const SectionHeader(title: '이번 주 Can-do', padding: EdgeInsets.only(top: AppSpacing.md, bottom: AppSpacing.xs)),
        for (var i = 0; i < w.canDo.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(w.canDo[i]),
                const SizedBox(height: AppSpacing.xs),
                SelfRatingBar<bool>(
                  options: const [RatingOption(true, '예'), RatingOption(false, '아직')],
                  selected: _canDo[i],
                  onSelected: (v) => setState(() => _canDo[i] = v),
                ),
              ],
            ),
          ),
        const SizedBox(height: AppSpacing.sm),
        TextField(
          controller: _goal,
          decoration: const InputDecoration(labelText: '다음 주 목표 한 줄'),
          maxLength: 100,
        ),
      ],
    );
  }
}
