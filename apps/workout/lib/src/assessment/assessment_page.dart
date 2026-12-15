import 'package:factory_core/factory_core.dart';
import 'package:factory_data/factory_data.dart';
import 'package:factory_ui/factory_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../common/common.dart';
import '../data/data.dart';
import '../drill/audio.dart';
import '../drill/recall.dart';
import '../drill/record_panel.dart';
import '../drill/role_play.dart';
import '../drill/ted_player.dart';
import '../records/progress_widgets.dart';
import '../words/quiz_runner.dart';

/// 루브릭 항목 이름과 1점·4점 예시 (PRD 5.4 M01 5단계)
const rubricLabels = {
  'fluency': ('유창성', '1점: 자주 멈추고 끊긴다', '4점: 멈춤 없이 이어 말한다'),
  'accuracy': ('정확성', '1점: 문형·시제가 자주 틀린다', '4점: 배운 문형과 시제를 맞게 쓴다'),
  'pronunciation': ('발음·억양', '1점: 알아듣기 어렵다', '4점: 또렷하고 억양이 자연스럽다'),
  'interaction': ('내용·상호작용', '1점: 질문과 다른 답, 한두 마디', '4점: 질문에 맞게 답하고 내용을 늘린다'),
};

/// M01 월간 말하기 평가 / 최종 평가 (PRD 2.10, 5.4):
/// ① 대화문 점검(암송 + 롤플레이) ② 누적 단어 퀴즈 ③ 모의 인터뷰 ④ 기준 문장 녹음 ⑤ 루브릭 자기 평가 → 결과(최종이면 수료)
///
/// 쓰기는 모두 API → DB 함수: 시작 `POST /weeks/{n}/assessment`, 녹음 메타 `speaking-logs`, 퀴즈 `answers/finish`,
/// 저장 `PUT /weeks/{n}/assessment`. 완료한 평가는 결과 화면을 보여 준다.
class AssessmentPage extends ConsumerStatefulWidget {
  const AssessmentPage({super.key, required this.weekNo});
  final int weekNo;

  @override
  ConsumerState<AssessmentPage> createState() => _AssessmentPageState();
}

class _AssessmentPageState extends ConsumerState<AssessmentPage> {
  int _step = 0;
  bool _starting = false;
  bool _submitting = false;
  AssessmentSaveResult? _saved;

  // ① 대화문 점검
  Recording? _recital;
  String? _recitalRating;
  final Map<String, Recording> _rpTakes = {};
  final Map<String, String> _rpRatings = {};
  String _rpRole = 'B';

  // ② 퀴즈
  Quiz? _quiz;
  QuizOutcome? _quizOutcome;

  // ③ 인터뷰
  int _qIndex = 0;
  final Map<String, Recording> _answers = {};
  final Set<String> _replayed = {};

  // ④ 기준 문장
  Recording? _bench;
  TedController? _ted;

  // ⑤ 루브릭
  final Map<String, int> _rubric = {};
  final _wentWell = TextEditingController();
  final _toChange = TextEditingController();
  final _goal = TextEditingController();

  @override
  void dispose() {
    _wentWell.dispose();
    _toChange.dispose();
    _goal.dispose();
    super.dispose();
  }

  String get _userId => ref.read(authControllerProvider).value?.id ?? '';

  Future<void> _start() async {
    setState(() => _starting = true);
    try {
      await ref.read(assessmentRepositoryProvider).start(widget.weekNo);
      ref.invalidate(assessmentProvider(widget.weekNo));
    } catch (e) {
      if (mounted) showSnack(context, '평가를 시작하지 못했어요. (${errorMessage(e)})');
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  /// 녹음 태그(docs/workout-api.md 6-1절): 평가 Day, step 없음, context=assessment
  Future<Recording> _save(
    AssessmentDetail a,
    RecordingTake take, {
    required SpeakingRefType refType,
    String? refId,
    Map<String, dynamic>? meta,
  }) async {
    final r = Recording(
      id: take.id,
      userId: _userId,
      context: RecordingContext.assessment,
      refType: refType,
      refId: refId,
      meta: meta,
      dayCode: a.dayCode,
      weekNo: a.weekNo,
      filePath: take.path,
      durationMs: take.duration.inMilliseconds,
      createdAt: DateTime.now(),
    );
    final sent = await ref.read(recordingSyncProvider).record(r);
    if (!sent && mounted) showSnack(context, '녹음 기록을 서버에 보내지 못했어요. 앱을 다시 켜면 다시 보내요.');
    return r;
  }

  Future<Recording> _rate(Recording r, String rating) async {
    final u = r.copyWith(selfRating: rating);
    await ref.read(recordingSyncProvider).record(u);
    return u;
  }

  bool _recitationDone(AssessmentDetail a) => (_recital != null || a.recorded.recitation) && _recitalRating != null;
  bool _roleDone(AssessmentDetail a, String role) =>
      (_rpTakes[role] != null || (role == 'A' ? a.recorded.roleplayA : a.recorded.roleplayB)) &&
      _rpRatings[role] != null;
  bool _quizDone(AssessmentDetail a) => _quizOutcome != null || (a.quiz?.finished ?? false);
  bool _answered(InterviewQuestion q) =>
      (_answers[q.id]?.durationMs ?? 0) >= 20000 || q.answered;
  bool _benchDone(AssessmentDetail a) => a.benchmark == null || _bench != null || a.recorded.benchmark;

  bool _canNext(AssessmentDetail a) => switch (_step) {
        0 => _recitationDone(a) && _roleDone(a, 'A') && _roleDone(a, 'B'),
        1 => _quizDone(a),
        2 => a.questions.every(_answered),
        3 => _benchDone(a),
        _ => rubricKeys.every(_rubric.containsKey),
      };

  Future<void> _submit(AssessmentDetail a) async {
    setState(() => _submitting = true);
    try {
      final res = await ref.read(assessmentRepositoryProvider).submit(
            widget.weekNo,
            AssessmentInput(
              recitationRating: _recitalRating!,
              roleplayRatings: Map.of(_rpRatings),
              rubric: Map.of(_rubric),
              wentWell: _wentWell.text.trim().isEmpty ? null : _wentWell.text.trim(),
              toChange: _toChange.text.trim().isEmpty ? null : _toChange.text.trim(),
              nextGoal: _goal.text.trim().isEmpty ? null : _goal.text.trim(),
            ),
          );
      ref.invalidate(homeProvider);
      ref.invalidate(weekDetailProvider(widget.weekNo));
      ref.invalidate(curriculumProvider);
      ref.invalidate(assessmentListProvider);
      ref.invalidate(statsProvider);
      if (mounted) setState(() => _saved = res);
      ref.invalidate(assessmentProvider(widget.weekNo));
    } catch (e) {
      if (mounted) showSnack(context, '저장하지 못했어요. 다시 시도해 주세요. (${errorMessage(e)})');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<bool> _confirmLeave() => showConfirmDialog(
        context: context,
        title: '평가를 잠시 멈출까요?',
        message: '녹음과 퀴즈 결과는 저장돼 있어요. 다시 들어오면 판정·루브릭만 새로 고르면 돼요.',
        confirmLabel: '나가기',
      );

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(assessmentProvider(widget.weekNo));
    final a = async.value;
    if (a == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('월간 말하기 평가')),
        body: AsyncView(
          value: async,
          onRetry: () => ref.invalidate(assessmentProvider(widget.weekNo)),
          data: (_) => const SizedBox.shrink(),
        ),
      );
    }
    final title = a.isFinal ? '최종 말하기 평가' : '월간 말하기 평가';
    if (a.isDone || _saved != null) {
      return Scaffold(
        appBar: AppBar(title: Text('$title 결과')),
        body: AssessmentResultView(detail: a, saved: _saved),
      );
    }
    if (!a.isStarted) return _intro(a, title);

    final dialogue = ref.watch(dayContentProvider(a.dayCode)).value?.dialogue;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmLeave() && context.mounted) context.pop();
      },
      child: StepFormScaffold(
        title: title,
        stepCount: 5,
        currentStep: _step,
        onBack: () async {
          if (_step > 0) {
            setState(() => _step--);
          } else if (await _confirmLeave() && context.mounted) {
            context.pop();
          }
        },
        ctaLabel: _step < 4 ? '다음' : '평가 완료',
        ctaKey: const ValueKey('assessment-cta'),
        isLoading: _submitting,
        onNext: !_canNext(a) ? null : (_step < 4 ? () => setState(() => _step++) : () => _submit(a)),
        body: switch (_step) {
          0 => _dialogueStep(a, dialogue),
          1 => _quizStep(a),
          2 => _interviewStep(a),
          3 => _benchmarkStep(a),
          _ => _rubricStep(a),
        },
      ),
    );
  }

  Widget _intro(AssessmentDetail a, String title) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          Icon(Icons.record_voice_over, size: 64, color: theme.colorScheme.primary),
          const SizedBox(height: AppSpacing.md),
          Text('Week ${a.weekNo} · ${a.unitTitle}', textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
          const SizedBox(height: AppSpacing.md),
          Text(
            '혼자 하는 모의 인터뷰예요. 5단계로 진행해요.\n'
            '① 이번 주 대화문 암송·롤플레이\n'
            '② 누적 단어 퀴즈(최대 30문항)\n'
            '③ 모의 인터뷰: 질문 ${a.isFinal ? '8' : '5'}개, 질문마다 준비 10초 → 답변 20–90초\n'
            '④ 기준 문장 녹음\n'
            '⑤ 녹음을 들으며 루브릭 자기 평가',
            style: theme.textTheme.bodyLarge,
          ),
          if (a.threshold != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text('이번 페이즈 기준: 루브릭 평균 ${a.threshold!.toStringAsFixed(1)}점 (진도는 막히지 않아요)',
                style: theme.textTheme.bodySmall),
          ],
          const SizedBox(height: AppSpacing.xl),
          FilledButton(
            key: const ValueKey('assessment-start'),
            onPressed: _starting ? null : _start,
            child: _starting
                ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('평가 시작'),
          ),
        ],
      ),
    );
  }

  // ── ① 대화문 점검 ────────────────────────────────────────────
  Widget _dialogueStep(AssessmentDetail a, Dialogue? d) {
    final theme = Theme.of(context);
    final lines = [
      for (final l in [...?d?.lines]..sort((x, y) => x.seq.compareTo(y.seq)))
        DialogueLineView(id: l.id, seq: l.seq, speaker: l.speaker, textEn: l.textEn, textKo: l.textKo),
    ];
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        Text('1. 이번 주 대화문 점검', style: theme.textTheme.titleLarge),
        const SizedBox(height: AppSpacing.sm),
        Text('텍스트 없이 B 역할 대사 전체를 이어서 말하고 녹음해요.', style: theme.textTheme.bodyMedium),
        if (a.recorded.recitation && _recital == null)
          Text('이미 녹음했어요. 판정만 다시 골라 주세요.', style: theme.textTheme.bodySmall),
        const SizedBox(height: AppSpacing.md),
        RecordPanel(
          minDuration: const Duration(seconds: 3),
          onSaved: (t) async {
            final r = await _save(a, t, refType: SpeakingRefType.dialogue, refId: d?.id, meta: {'role': 'B'});
            if (mounted) setState(() => _recital = r);
          },
        ),
        if (_recital != null || a.recorded.recitation) ...[
          const SizedBox(height: AppSpacing.sm),
          SelfRatingBar<String>(
            options: Ratings.recitation,
            selected: _recitalRating,
            onSelected: (v) async {
              setState(() => _recitalRating = v);
              if (_recital != null) _recital = await _rate(_recital!, v);
            },
          ),
        ],
        const Divider(height: AppSpacing.xl),
        Text('롤플레이 A·B (텍스트 끔)', style: theme.textTheme.titleMedium),
        const SizedBox(height: AppSpacing.sm),
        SegmentedButton<String>(
          segments: [
            ButtonSegment(value: 'B', label: const Text('나 = B'), icon: _roleDone(a, 'B') ? const Icon(Icons.check) : null),
            ButtonSegment(value: 'A', label: const Text('나 = A'), icon: _roleDone(a, 'A') ? const Icon(Icons.check) : null),
          ],
          selected: {_rpRole},
          showSelectedIcon: false,
          onSelectionChanged: (v) => setState(() => _rpRole = v.first),
        ),
        const SizedBox(height: AppSpacing.md),
        if (lines.isEmpty)
          const Text('대화문을 불러오는 중이에요…')
        else
          RolePlayPlayer(
            key: ValueKey('m01-$_rpRole'),
            lines: lines,
            myRole: _rpRole,
            textMode: RoleTextMode.off,
            onRecorded: (t) async {
              final role = _rpRole;
              final r = await _save(a, t,
                  refType: SpeakingRefType.dialogueRole, refId: d?.id, meta: {'role': role, 'text_mode': 'off'});
              if (mounted) setState(() => _rpTakes[role] = r);
            },
          ),
        if (_rpTakes[_rpRole] != null || (_rpRole == 'A' ? a.recorded.roleplayA : a.recorded.roleplayB)) ...[
          const SizedBox(height: AppSpacing.sm),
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

  // ── ② 누적 단어 퀴즈 ──────────────────────────────────────────
  Widget _quizStep(AssessmentDetail a) {
    final q = _quiz;
    if (q != null) {
      return QuizRunner(
        quiz: q,
        onFinished: (o) {
          setState(() {
            _quiz = null;
            _quizOutcome = o;
          });
          ref.invalidate(assessmentProvider(widget.weekNo));
        },
      );
    }
    final theme = Theme.of(context);
    final o = _quizOutcome;
    final aq = a.quiz;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        Text('2. 누적 단어 퀴즈', style: theme.textTheme.titleLarge),
        const SizedBox(height: AppSpacing.md),
        if (o != null)
          QuizResultView(outcome: o, showPass: false)
        else if (aq != null && aq.finished) ...[
          Center(child: Text('${aq.score ?? 0}점 (${aq.correct ?? 0}/${aq.total})', style: theme.textTheme.headlineSmall)),
          if ((aq.correct ?? 0) < aq.total) QuizWrongList(quizId: aq.quizId),
        ] else ...[
          Text('지금까지 배운 단어 중 무작위 ${aq?.total ?? 30}문항이에요. 결과는 복습 일정(Leitner)에 반영돼요.'),
          if ((aq?.answered ?? 0) > 0)
            Text('${aq!.answered}문항은 이미 풀었어요. 이어서 풀어요.', style: theme.textTheme.bodySmall),
          const SizedBox(height: AppSpacing.lg),
          FilledButton(
            key: const ValueKey('assessment-quiz-start'),
            onPressed: () async {
              final rq = a.remainingQuiz;
              if (rq == null) return;
              if (rq.items.isEmpty) {
                // 다 풀었는데 끝내지 않은 경우: 바로 마무리
                try {
                  final res = await ref.read(quizRepositoryProvider).finish(rq.quizId);
                  if (mounted) setState(() => _quizOutcome = QuizOutcome(result: res, wrong: const [], quizId: rq.quizId));
                } catch (e) {
                  if (mounted) showSnack(context, errorMessage(e));
                }
                return;
              }
              setState(() => _quiz = rq);
            },
            child: Text((aq?.answered ?? 0) > 0 ? '이어서 풀기' : '퀴즈 시작'),
          ),
        ],
      ],
    );
  }

  // ── ③ 모의 인터뷰 ────────────────────────────────────────────
  Widget _interviewStep(AssessmentDetail a) {
    final theme = Theme.of(context);
    final qs = a.questions;
    if (qs.isEmpty) return const Center(child: Text('인터뷰 질문이 없어요.'));
    final i = _qIndex.clamp(0, qs.length - 1);
    final q = qs[i];
    final tts = ref.read(ttsServiceProvider);
    final follow = q.kind == 'followup';
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        Text(follow ? '3. 자유 대화 (꼬리 질문)' : '3. 모의 인터뷰', style: theme.textTheme.titleLarge),
        const SizedBox(height: AppSpacing.sm),
        AppCard(
          child: Column(
            children: [
              const Icon(Icons.person_outline, size: 48),
              Text('Question ${i + 1}/${qs.length}', style: theme.textTheme.titleMedium),
              const SizedBox(height: AppSpacing.xs),
              Text('질문은 소리로만 들려줘요. (다시 듣기 1회)', style: theme.textTheme.bodySmall),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                children: [
                  FilledButton.tonalIcon(
                    key: ValueKey('iq-play-${q.id}'),
                    onPressed: () => tts.speak(q.textEn),
                    icon: const Icon(Icons.volume_up),
                    label: const Text('질문 듣기'),
                  ),
                  OutlinedButton(
                    onPressed: _replayed.contains(q.id)
                        ? null
                        : () {
                            setState(() => _replayed.add(q.id));
                            tts.speak(q.textEn);
                          },
                    child: const Text('다시 듣기'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        TimedRecorder(
          key: ValueKey('iq-rec-${q.id}'),
          prepare: const Duration(seconds: 10),
          maxDuration: const Duration(seconds: 90),
          minDuration: const Duration(seconds: 20),
          startLabel: '준비 10초 → 답변 녹음 (20–90초)',
          onSaved: (t) async {
            final r = await _save(a, t, refType: SpeakingRefType.question, refId: q.id, meta: {'seq': q.seq, 'kind': q.kind});
            if (mounted) setState(() => _answers[q.id] = r);
          },
        ),
        const SizedBox(height: AppSpacing.sm),
        if (_answered(q))
          Center(child: StatusBadge(label: '답변 완료', tone: BadgeTone.success)),
        const SizedBox(height: AppSpacing.md),
        Row(
          children: [
            if (i > 0)
              TextButton(onPressed: () => setState(() => _qIndex = i - 1), child: const Text('이전 질문')),
            const Spacer(),
            if (i < qs.length - 1)
              FilledButton(
                key: const ValueKey('iq-next'),
                // 테마의 버튼 최소 폭이 무한대(가로 꽉 채움)라 Row 안에서는 폭을 직접 정해 준다.
                // (안 그러면 레이아웃 예외로 화면이 멈췄다: 인터뷰 단계 진입 시)
                style: FilledButton.styleFrom(minimumSize: const Size(120, 48)),
                onPressed: _answered(q) ? () => setState(() => _qIndex = i + 1) : null,
                child: const Text('다음 질문'),
              ),
          ],
        ),
        Text('답변한 질문 ${qs.where(_answered).length}/${qs.length}', textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
      ],
    );
  }

  // ── ④ 기준 문장 ─────────────────────────────────────────────
  Widget _benchmarkStep(AssessmentDetail a) {
    final theme = Theme.of(context);
    final b = a.benchmark;
    if (b == null) {
      return ListView(padding: const EdgeInsets.all(AppSpacing.md), children: [
        Text('4. 기준 문장 녹음', style: theme.textTheme.titleLarge),
        const SizedBox(height: AppSpacing.md),
        const Text('기준 문장이 아직 준비되지 않았어요. 다음으로 넘어가요.'),
      ]);
    }
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        Text('4. 기준 문장 녹음', style: theme.textTheme.titleLarge),
        const SizedBox(height: AppSpacing.sm),
        Text('매 회차 같은 문장을 녹음해 성장을 비교해요. ${b.speaker} · ${b.talkTitle}', style: theme.textTheme.bodySmall),
        const SizedBox(height: AppSpacing.sm),
        if (b.youtubeId != null)
          SizedBox(
            height: 200,
            child: TedVideo(youtubeId: b.youtubeId, small: true, onController: (c) => setState(() => _ted = c)),
          ),
        if (b.youtubeId != null)
          TextButton.icon(
            onPressed: _ted == null
                ? null
                : () => _ted!.playSegment(b.startMs, b.endMs).catchError((Object e) => debugPrint('기준 문장 재생 실패: $e')),
            icon: const Icon(Icons.play_arrow),
            label: const Text('원음 듣기'),
          ),
        AppCard(child: Text('뜻: ${b.hintKo}', style: theme.textTheme.bodyLarge)),
        const SizedBox(height: AppSpacing.md),
        if (a.recorded.benchmark && _bench == null) Text('이미 녹음했어요. 다시 녹음해도 돼요.', style: theme.textTheme.bodySmall),
        RecordPanel(
          minDuration: const Duration(seconds: 1),
          onSaved: (t) async {
            final r = await _save(a, t, refType: SpeakingRefType.segment, refId: b.segmentId);
            if (mounted) setState(() => _bench = r);
          },
        ),
        const SizedBox(height: AppSpacing.md),
        _CompareRow(
          label: '기준 문장',
          dayCode: a.dayCode,
          previousDayCode: a.previous?.dayCode,
          refId: b.segmentId,
          current: _bench,
        ),
      ],
    );
  }

  // ── ⑤ 루브릭 ───────────────────────────────────────────────
  Widget _rubricStep(AssessmentDetail a) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        Text('5. 루브릭 자기 평가', style: theme.textTheme.titleLarge),
        const SizedBox(height: AppSpacing.xs),
        Text('녹음한 답을 다시 들으며 4개 항목을 1–4점으로 평가해요.', style: theme.textTheme.bodySmall),
        const SectionHeader(title: '내 답변', padding: EdgeInsets.only(top: AppSpacing.md, bottom: AppSpacing.xs)),
        for (final q in a.questions)
          _CompareRow(
            label: 'Q${q.seq}. ${q.textKo}',
            dayCode: a.dayCode,
            previousDayCode: q.kind == 'anchor' ? q.previousDayCode : null,
            refId: q.id,
            current: _answers[q.id],
            showPrevious: q.kind == 'anchor',
          ),
        const SectionHeader(title: '항목별 점수', padding: EdgeInsets.only(top: AppSpacing.md, bottom: AppSpacing.xs)),
        for (final k in rubricKeys)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(rubricLabels[k]!.$1, style: theme.textTheme.titleSmall),
                Text('${rubricLabels[k]!.$2} / ${rubricLabels[k]!.$3}', style: theme.textTheme.bodySmall),
                const SizedBox(height: AppSpacing.xs),
                SelfRatingBar<int>(
                  key: ValueKey('rubric-$k'),
                  options: const [RatingOption(1, '1'), RatingOption(2, '2'), RatingOption(3, '3'), RatingOption(4, '4')],
                  selected: _rubric[k],
                  onSelected: (v) => setState(() => _rubric[k] = v),
                ),
              ],
            ),
          ),
        TextField(controller: _wentWell, decoration: const InputDecoration(labelText: '잘된 점'), maxLength: 500, maxLines: 2, minLines: 1),
        TextField(controller: _toChange, decoration: const InputDecoration(labelText: '바꿀 점'), maxLength: 500, maxLines: 2, minLines: 1),
        TextField(
          controller: _goal,
          decoration: InputDecoration(labelText: a.isFinal ? '앞으로의 목표' : '다음 달 목표'),
          maxLength: 200,
        ),
      ],
    );
  }
}

/// 이번 답변 / 지난 회차 답변 나란히 재생 (기기 로컬 녹음. 없으면 안내)
class _CompareRow extends ConsumerWidget {
  const _CompareRow({
    required this.label,
    required this.dayCode,
    required this.refId,
    this.previousDayCode,
    this.current,
    this.showPrevious = true,
  });

  final String label;
  final String dayCode;
  final String? previousDayCode;
  final String refId;
  final Recording? current;
  final bool showPrevious;

  Future<Recording?> _find(WidgetRef ref, String code) async {
    final uid = ref.read(authControllerProvider).value?.id;
    if (uid == null) return null;
    final list = await ref.read(recordingStoreProvider).list(userId: uid, dayCode: code);
    final hits = [for (final r in list) if (r.refId == refId) r];
    if (hits.isEmpty) return null;
    hits.sort((a, b) => b.durationMs.compareTo(a.durationMs));
    return hits.first;
  }

  Future<void> _play(BuildContext context, WidgetRef ref, Future<Recording?> find, String missing) async {
    final r = await find;
    if (!context.mounted) return;
    if (r == null) {
      showSnack(context, missing);
      return;
    }
    try {
      await ref.read(playbackServiceProvider).playFile(r.filePath);
    } catch (_) {
      if (context.mounted) showSnack(context, missing);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.bodyMedium),
          Wrap(
            spacing: AppSpacing.sm,
            children: [
              OutlinedButton.icon(
                onPressed: () => _play(
                    context, ref, current != null ? Future.value(current) : _find(ref, dayCode), '이번 녹음이 이 기기에 없습니다'),
                icon: const Icon(Icons.play_arrow),
                label: const Text('이번'),
              ),
              if (showPrevious && previousDayCode != null)
                OutlinedButton.icon(
                  onPressed: () => _play(context, ref, _find(ref, previousDayCode!), '이전 녹음이 이 기기에 없습니다'),
                  icon: const Icon(Icons.history),
                  label: const Text('지난 회차'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 평가 결과 (완료 화면 + 기록에서 다시 보기). 최종 평가면 M02 수료 카드도 보여 준다.
class AssessmentResultView extends ConsumerWidget {
  const AssessmentResultView({super.key, required this.detail, this.saved});
  final AssessmentDetail detail;

  /// 방금 저장한 결과(있으면 우선)
  final AssessmentSaveResult? saved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final r = detail.result;
    final avg = saved?.rubricAvg ?? r?.rubricAvg;
    final threshold = saved?.threshold ?? r?.threshold ?? detail.threshold;
    final meets = saved?.meetsThreshold ?? r?.meetsThreshold ?? true;
    final prev = detail.previous;
    final graduated = saved?.graduated ?? detail.isFinal;
    final list = ref.watch(assessmentListProvider).value;
    // 1차 회차 = 이번 회차가 아닌 가장 이른 완료 회차(보통 Week 4)
    final first = ([for (final i in list?.items ?? const <AssessmentListItem>[])
      if (i.completedAt != null && i.weekNo != detail.weekNo) i]..sort((a, b) => a.weekNo.compareTo(b.weekNo)))
        .firstOrNull;
    final rubricNow = r?.rubric ?? const <String, int>{};
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        if (graduated) ...[
          Icon(Icons.workspace_premium, size: 72, color: theme.colorScheme.primary),
          Text('24주 과정 수료!', textAlign: TextAlign.center, style: theme.textTheme.headlineSmall),
          const SizedBox(height: AppSpacing.sm),
          Text('이제 홈은 복습 모드예요. 아무 Unit이나 다시 할 수 있어요.', textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
          const SizedBox(height: AppSpacing.md),
        ],
        Center(
          child: ProgressRing(
            value: (avg ?? 0) / 4,
            size: 140,
            strokeWidth: 12,
            center: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(avg == null ? '-' : avg.toStringAsFixed(2), style: theme.textTheme.headlineMedium),
                Text('루브릭 평균 / 4', style: theme.textTheme.labelMedium),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Center(
          child: StatusBadge(
            key: const ValueKey('assessment-meets'),
            label: meets
                ? '페이즈 기준 충족${threshold == null ? '' : ' (${threshold.toStringAsFixed(1)})'}'
                : '기준 미달${threshold == null ? '' : ' (기준 ${threshold.toStringAsFixed(1)})'}',
            tone: meets ? BadgeTone.success : BadgeTone.warning,
          ),
        ),
        if (!meets) ...[
          const SizedBox(height: AppSpacing.md),
          AppCard(
            child: Text(
              '복습 추천: 지난 4주 Unit의 대화문 롤플레이를 다시 해 보세요. 홈에 일주일 동안 추천 카드가 떠요. 진도는 막히지 않아요.',
              style: theme.textTheme.bodyMedium,
            ),
          ),
        ],
        if (r != null || saved != null) ...[
          const SectionHeader(title: '항목별 점수'),
          for (final k in rubricKeys)
            ListTile(
              dense: true,
              title: Text(rubricLabels[k]!.$1),
              trailing: Text([
                '${r?.rubric[k] ?? '-'}점',
                if (prev != null && prev.rubric[k] != null && r?.rubric[k] != null)
                  _delta(r!.rubric[k]! - prev.rubric[k]!),
              ].join(' ')),
            ),
        ],
        if (prev?.rubricAvg != null && avg != null)
          Text('지난 회차(Week ${prev!.weekNo}) 대비 ${_deltaD(avg - prev.rubricAvg!)}',
              textAlign: TextAlign.center, style: theme.textTheme.bodyMedium),
        if ((saved?.avgAnswerSec ?? r?.avgAnswerSec) != null)
          Text('평균 답변 길이 ${(saved?.avgAnswerSec ?? r?.avgAnswerSec)!.toStringAsFixed(1)}초',
              textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
        if (graduated) ...[
          // M02 수료 화면 (PRD 5.4): 24주 요약 · 1차 vs 최종 루브릭 막대 · 페이즈별 Can-do
          const SectionHeader(title: '24주 요약'),
          _GraduationStats(),
          if (first != null && first.rubricAvg != null && avg != null) ...[
            SectionHeader(title: '1차(Week ${first.weekNo}) vs 최종'),
            AppCard(
              key: const ValueKey('graduation-rubric-compare'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PairedBarChart(
                    labels: [for (final k in rubricKeys) rubricLabels[k]!.$1],
                    before: [for (final k in rubricKeys) first.rubric[k]?.toDouble()],
                    after: [for (final k in rubricKeys) rubricNow[k]?.toDouble()],
                    beforeLabel: '1차 (W${first.weekNo})',
                    afterLabel: '최종',
                  ),
                  Text('루브릭 평균 ${first.rubricAvg!.toStringAsFixed(2)} → ${avg.toStringAsFixed(2)}',
                      textAlign: TextAlign.center, style: theme.textTheme.titleSmall),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text('고정 질문 답변 비교', style: theme.textTheme.titleSmall),
            for (final q in detail.questions.where((q) => q.kind == 'anchor'))
              _CompareRow(label: q.textKo, dayCode: detail.dayCode, previousDayCode: first.dayCode, refId: q.id),
          ],
          if (ref.watch(statsProvider).value?.canDoByPhase case final phases? when phases.isNotEmpty) ...[
            const SectionHeader(title: '페이즈별 Can-do 달성'),
            AppCard(child: CanDoStatusList(phases: phases)),
          ],
        ],
        if (detail.quiz?.score != null) ...[
          const SectionHeader(title: '누적 단어 퀴즈'),
          Text('${detail.quiz!.score}점 (${detail.quiz!.correct ?? 0}/${detail.quiz!.total})', textAlign: TextAlign.center),
          if (detail.quiz!.finished && (detail.quiz!.correct ?? 0) < detail.quiz!.total)
            QuizWrongList(quizId: detail.quiz!.quizId),
        ],
        if (r?.wentWell != null) ListTile(title: const Text('잘된 점'), subtitle: Text(r!.wentWell!)),
        if (r?.toChange != null) ListTile(title: const Text('바꿀 점'), subtitle: Text(r!.toChange!)),
        if (r?.nextGoal != null) ListTile(title: const Text('목표'), subtitle: Text(r!.nextGoal!)),
        const SizedBox(height: AppSpacing.lg),
        OutlinedButton(onPressed: () => context.go('/records'), child: const Text('기록 보기')),
        const SizedBox(height: AppSpacing.sm),
        FilledButton(key: const ValueKey('assessment-home'), onPressed: () => context.go('/home'), child: const Text('홈으로')),
      ],
    );
  }

  static String _delta(int d) => d > 0 ? '(+$d)' : (d < 0 ? '($d)' : '(=)');
  static String _deltaD(double d) => d > 0 ? '+${d.toStringAsFixed(2)}' : d.toStringAsFixed(2);
}

/// M02 24주 요약 지표(기록 탭 통계와 같은 값)
class _GraduationStats extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(statsProvider);
    final s = async.value;
    if (s == null) {
      return async.hasError
          ? TextButton(onPressed: () => ref.invalidate(statsProvider), child: const Text('요약을 불러오지 못했어요. 다시 시도'))
          : const Padding(padding: EdgeInsets.all(AppSpacing.md), child: LoadingView());
    }
    final tiles = [
      StatTile(key: const ValueKey('grad-study-days'), label: '학습한 날', value: '${s.studyDays}일',
          icon: Icons.event_available_outlined, caption: '완료한 Day ${s.completedDays}개'),
      StatTile(label: '최장 연속', value: '${s.streakLongest}일', icon: Icons.emoji_events_outlined),
      StatTile(label: '총 학습 시간', value: Formatters.duration(s.totalActive), icon: Icons.timer_outlined),
      StatTile(
        key: const ValueKey('grad-speaking'),
        label: '총 말하기 시간',
        value: Formatters.duration(s.totalSpeaking),
        icon: Icons.mic_none,
        caption: s.speakingCount > 0 ? '녹음 ${s.speakingCount}회' : null,
      ),
      StatTile(label: '외운 대화문', value: '${s.dialoguesMemorized}개', icon: Icons.forum_outlined),
      StatTile(label: '익힌 단어', value: '${s.masteredWords}/${s.totalWords}', icon: Icons.menu_book_outlined,
          caption: '배운 단어 ${s.learnedWords}개'),
      if (s.totalExpressions > 0)
        StatTile(label: '익힌 표현', value: '${s.masteredExpressions}/${s.totalExpressions}',
            icon: Icons.chat_bubble_outline, caption: '배운 표현 ${s.learnedExpressions}개'),
      StatTile(label: '패턴 과잉훈련', value: '${s.overlearnTotal}회', icon: Icons.repeat),
    ];
    return GridView.count(
      key: const ValueKey('graduation-stats'),
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: AppSpacing.sm,
      crossAxisSpacing: AppSpacing.sm,
      childAspectRatio: 1.5,
      children: tiles,
    );
  }
}

/// S41 평가 기록: 회차 목록(주차, 날짜, 루브릭, 퀴즈 점수, 기준 충족). 누르면 그 회차 결과.
class AssessmentHistoryPage extends ConsumerWidget {
  const AssessmentHistoryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(assessmentListProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('평가 기록')),
      body: AsyncView(
        value: async,
        onRetry: () => ref.invalidate(assessmentListProvider),
        data: (list) {
          if (list.items.isEmpty) {
            return const EmptyState(
              icon: Icons.record_voice_over_outlined,
              title: '아직 평가 기록이 없어요',
              message: '4주차 Day 6에 첫 월간 말하기 평가가 열려요.',
            );
          }
          return ListView(
            children: [
              if (list.graduatedAt != null)
                const ListTile(leading: Icon(Icons.workspace_premium), title: Text('24주 과정 수료')),
              for (final i in list.items)
                ListTile(
                  key: ValueKey('assessment-item-${i.weekNo}'),
                  leading: CircleAvatar(child: Text('W${i.weekNo}')),
                  title: Text('${i.kind == 'final' ? '최종' : '월간'} 평가 · ${i.unitTitle}'),
                  subtitle: Text([
                    if (i.completedAt != null) Formatters.localYmd(i.completedAt!.toLocal()) else '진행 중',
                    if (i.rubric.isNotEmpty) rubricKeys.map((k) => '${rubricLabels[k]!.$1} ${i.rubric[k]}').join(' · '),
                    if (i.quizScore != null) '퀴즈 ${i.quizScore}점',
                  ].join('\n')),
                  isThreeLine: i.rubric.isNotEmpty,
                  trailing: i.rubricAvg == null
                      ? null
                      : StatusBadge(
                          label: i.rubricAvg!.toStringAsFixed(2),
                          tone: i.meetsThreshold == false ? BadgeTone.warning : BadgeTone.success,
                        ),
                  onTap: () => context.push('/week/${i.weekNo}/assessment'),
                ),
            ],
          );
        },
      ),
    );
  }
}
