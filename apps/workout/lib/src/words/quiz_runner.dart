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
      'lexeme' => '단어',
      'pattern' => '패턴',
      'segment' => 'TED',
      'dialogue_line' => '대화',
      _ => '문항',
    };

/// 4지선다 퀴즈 진행(S14 종합 테스트, S31 복습 퀴즈, W01 단어 퀴즈 공용).
///
/// 답을 고르면 서버가 채점(`answers`)하고 즉시 정답/오답을 보여 준다. 마지막 문항 뒤 `finish`.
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
      if (mounted) setState(() => _correct = res.correctIndex);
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
        AppProgressBar(value: (_index + (_correct == null ? 0 : 1)) / items.length, label: '${_index + 1}/${items.length}'),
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
          correctIndex: _correct,
          onChosen: _busy ? null : _choose,
        ),
        const SizedBox(height: AppSpacing.lg),
        FilledButton(
          onPressed: _correct != null && !_busy ? _next : null,
          child: Text(_index < items.length - 1 ? '다음' : '결과 보기'),
        ),
      ],
    );
  }
}

/// 결과 요약 카드: 점수 + 통과 배지 + 틀린 문항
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
        if (outcome.wrong.isNotEmpty) ...[
          const SectionHeader(title: '틀린 문항', padding: EdgeInsets.only(top: AppSpacing.lg, bottom: AppSpacing.sm)),
          for (final w in outcome.wrong)
            ListTile(
              leading: const Icon(Icons.close, color: AppColors.danger),
              title: Text(w.prompt),
              subtitle: Text(quizTypeLabel(w)),
            ),
        ],
      ],
    );
  }
}
