import 'package:factory_ui/factory_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../common/common.dart';
import '../data/data.dart';
import '../drill/audio.dart';

/// 퀴즈 결과 + 틀린 문항
class QuizOutcome {
  const QuizOutcome({required this.result, required this.wrong, required this.quizId});
  final QuizResult result;
  final List<QuizItem> wrong;
  final String quizId;
}

String quizTypeLabel(QuizItem item) => switch (item.itemType) {
      'lexeme' => '단어·표현',
      'pattern' => '패턴',
      'segment' => 'TED',
      'dialogue_line' => '대화',
      _ => '문항',
    };

/// 4지선다 퀴즈 진행(S14 종합 테스트, S31 복습 퀴즈, W01 단어 퀴즈 공용).
///
/// 답을 고르면 서버가 채점(`answers`)하고 즉시 정답(초록)·내 오답(빨강)을 보여 준다(PRD S31).
/// 서버는 답한 그 문항의 정답 위치만 준다(0009). 끝낸 뒤 [QuizResultView]에서 틀린 문항을 눌러 해설까지 다시 본다.
class QuizRunner extends ConsumerStatefulWidget {
  const QuizRunner({super.key, required this.quiz, required this.onFinished});

  final Quiz quiz;
  final ValueChanged<QuizOutcome> onFinished;

  @override
  ConsumerState<QuizRunner> createState() => _QuizRunnerState();
}

class _QuizRunnerState extends ConsumerState<QuizRunner> {
  int _index = 0;
  int? _chosen;

  /// 채점 결과. null이면 아직 채점 전
  bool? _isCorrect;

  /// 정답 위치(채점 뒤 서버가 준 값)
  int? _correct;
  bool _busy = false;
  final List<QuizItem> _wrong = [];

  QuizItem get _item => widget.quiz.items[_index];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _autoAudio());
  }

  void _autoAudio() {
    if (!mounted || widget.quiz.items.isEmpty) return;
    final a = _item.audioText;
    if (a != null && a.isNotEmpty) ref.read(ttsServiceProvider).speak(a);
  }

  Future<void> _choose(int i) async {
    setState(() {
      _chosen = i;
      _busy = true;
    });
    try {
      final res = await ref
          .read(quizRepositoryProvider)
          .answer(widget.quiz.quizId, itemId: _item.id, chosenIndex: i);
      if (!res.isCorrect) _wrong.add(_item);
      if (mounted) {
        setState(() {
          _isCorrect = res.isCorrect;
          // 정답 위치가 없으면(예전 서버) 맞음/틀림만: 맞으면 고른 보기, 틀리면 -1(정답 표시 없음)
          _correct = res.correctIndex ?? (res.isCorrect ? i : -1);
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _chosen = null);
        showSnack(context, '채점하지 못했어요. 다시 골라 주세요. (${errorMessage(e)})');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _next() async {
    if (_index < widget.quiz.items.length - 1) {
      setState(() {
        _index++;
        _chosen = null;
        _isCorrect = null;
        _correct = null;
      });
      _autoAudio();
      return;
    }
    setState(() => _busy = true);
    try {
      final result = await ref.read(quizRepositoryProvider).finish(widget.quiz.quizId);
      widget.onFinished(QuizOutcome(result: result, wrong: _wrong, quizId: widget.quiz.quizId));
    } catch (e) {
      if (mounted) showSnack(context, '결과를 저장하지 못했어요. 다시 시도해 주세요. (${errorMessage(e)})');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.quiz.items;
    if (items.isEmpty) {
      return const Center(child: EmptyState(title: '풀 문항이 없어요', icon: Icons.check_circle_outline));
    }
    final theme = Theme.of(context);
    final item = _item;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        AppProgressBar(value: (_index + (_isCorrect == null ? 0 : 1)) / items.length, label: '${_index + 1}/${items.length}'),
        const SizedBox(height: AppSpacing.md),
        Row(
          children: [
            StatusBadge(label: quizTypeLabel(item), tone: BadgeTone.primary),
            const Spacer(),
            if (item.audioText != null && item.audioText!.isNotEmpty)
              TextButton.icon(
                onPressed: () => ref.read(ttsServiceProvider).speak(item.audioText!),
                icon: const Icon(Icons.play_arrow),
                label: const Text('듣기'),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(item.prompt, style: theme.textTheme.titleLarge),
        const SizedBox(height: AppSpacing.md),
        MultipleChoiceList(
          key: ValueKey('q-${item.id}'),
          choices: item.choices,
          chosenIndex: _chosen,
          // 정답 = 초록, 내가 고른 오답 = 빨강
          correctIndex: _correct,
          onChosen: _busy ? null : _choose,
        ),
        if (_isCorrect == false && _correct != null && _correct! >= 0 && _correct! < item.choices.length) ...[
          const SizedBox(height: AppSpacing.sm),
          Text('정답: ${item.choices[_correct!]}',
              key: const ValueKey('quiz-correct-answer'),
              style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.success), textAlign: TextAlign.center),
        ],
        const SizedBox(height: AppSpacing.lg),
        FilledButton(
          onPressed: _isCorrect != null && !_busy ? _next : null,
          child: Text(_index < items.length - 1 ? '다음' : '결과 보기'),
        ),
      ],
    );
  }
}

/// 결과 요약 카드: 점수 + 통과 배지 + 틀린 문항(눌러서 정답·해설 확인)
class QuizResultView extends StatelessWidget {
  const QuizResultView({super.key, required this.outcome, this.showPass = true});
  final QuizOutcome outcome;
  final bool showPass;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final r = outcome.result;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: ProgressRing(
            value: r.score / 100,
            size: 140,
            strokeWidth: 12,
            center: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('${r.score}점', style: theme.textTheme.headlineMedium),
                Text('${r.correct}/${r.total}', style: theme.textTheme.labelLarge),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        if (showPass)
          Center(
            child: StatusBadge(
              label: r.passed ? '통과' : '미통과 (80% 필요)',
              tone: r.passed ? BadgeTone.success : BadgeTone.warning,
            ),
          ),
        if (r.correct < r.total) QuizWrongList(quizId: outcome.quizId, fallback: outcome.wrong),
      ],
    );
  }
}

/// 끝낸 퀴즈의 틀린(또는 안 푼) 문항 목록. 문항을 누르면 정답과 해설이 펼쳐진다.
/// 정답은 서버 `GET /quizzes/{id}/review`(끝낸 본인 퀴즈만)에서 받는다.
class QuizWrongList extends ConsumerWidget {
  const QuizWrongList({super.key, required this.quizId, this.fallback = const []});
  final String quizId;

  /// 다시 보기를 못 받았을 때 보여 줄 문항(정답 없이)
  final List<QuizItem> fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final review = ref.watch(quizReviewProvider(quizId));
    final header = const SectionHeader(
      title: '틀린 문항',
      subtitle: '문항을 누르면 정답을 볼 수 있어요',
      padding: EdgeInsets.only(top: AppSpacing.lg, bottom: AppSpacing.sm),
    );
    return review.when(
      data: (rv) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          for (final w in rv.wrong) _WrongTile(key: ValueKey('wrong-${w.itemId}'), item: w),
        ],
      ),
      loading: () => const Padding(padding: EdgeInsets.all(AppSpacing.md), child: LoadingView()),
      error: (e, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          for (final w in fallback)
            ListTile(
              leading: const Icon(Icons.close, color: AppColors.danger),
              title: Text(w.prompt),
              subtitle: Text(quizTypeLabel(QuizItem(id: w.id, itemType: w.itemType, qtype: w.qtype, prompt: '', choices: const []))),
            ),
          TextButton(
            onPressed: () => ref.invalidate(quizReviewProvider(quizId)),
            child: Text('정답을 불러오지 못했어요. 다시 시도 (${errorMessage(e)})'),
          ),
        ],
      ),
    );
  }
}

class _WrongTile extends ConsumerStatefulWidget {
  const _WrongTile({super.key, required this.item});
  final QuizReviewItem item;

  @override
  ConsumerState<_WrongTile> createState() => _WrongTileState();
}

class _WrongTileState extends ConsumerState<_WrongTile> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final w = widget.item;
    final typeLabel = quizTypeLabel(QuizItem(id: w.itemId, itemType: w.itemType, qtype: w.qtype, prompt: '', choices: const []));
    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: InkWell(
        key: ValueKey('wrong-toggle-${w.itemId}'),
        onTap: () => setState(() => _open = !_open),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  StatusBadge(label: typeLabel, tone: BadgeTone.neutral),
                  const Spacer(),
                  // 펼침 표시: 체크박스처럼 보이지 않게 '정답 보기' 글자 + 회전하는 화살표(ExpansionTile과 같은 모양)
                  Text(_open ? '정답 숨기기' : '정답 보기',
                      style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary)),
                  AnimatedRotation(
                    turns: _open ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Icon(Icons.expand_more,
                        key: ValueKey('wrong-chevron-${w.itemId}'), color: theme.colorScheme.primary),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(w.prompt, style: theme.textTheme.titleMedium),
              if (w.promptKo != null && w.promptKo!.isNotEmpty) Text(w.promptKo!, style: theme.textTheme.bodySmall),
              const SizedBox(height: AppSpacing.xs),
              Text('내 답: ${w.chosenText ?? '(풀지 않음)'}',
                  style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.danger)),
              if (_open) ...[
                const SizedBox(height: AppSpacing.xs),
                Row(
                  children: [
                    Expanded(
                      child: Text('정답: ${w.correctText}',
                          key: ValueKey('answer-${w.itemId}'),
                          style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.success, fontWeight: FontWeight.w600)),
                    ),
                    if (w.qtype != 'meaning' && w.qtype != 'ted_meaning') // 정답이 영어일 때만
                      IconButton(
                        tooltip: '정답 듣기',
                        icon: const Icon(Icons.volume_up_outlined),
                        onPressed: () => ref.read(ttsServiceProvider).speak(w.correctText),
                      ),
                  ],
                ),
                if (w.explanation != null && w.explanation!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Text(w.explanation!, style: theme.textTheme.bodySmall),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
