import 'package:factory_ui/factory_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'audio.dart';

/// 스피커 버튼: 누르면 TTS로 읽는다.
class SpeakButton extends ConsumerWidget {
  const SpeakButton({
    super.key,
    required this.text,
    this.voice = TtsVoice.a,
    this.size = 28,
    this.tooltip = '듣기',
  });

  final String text;
  final TtsVoice voice;
  final double size;
  final String tooltip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return IconButton(
      tooltip: tooltip,
      iconSize: size,
      icon: const Icon(Icons.volume_up),
      onPressed: () => ref.read(ttsServiceProvider).speak(text, voice: voice),
    );
  }
}

/// 자기 판정 선택지 하나
class RatingOption<T> {
  const RatingOption(this.value, this.label, {this.icon, this.tone = BadgeTone.neutral});
  final T value;
  final String label;
  final IconData? icon;
  final BadgeTone tone;
}

/// 자기 판정 버튼 줄(맞음/비슷함/못함, 성공/부분/실패, 막힘 없음/…)
class SelfRatingBar<T> extends StatelessWidget {
  const SelfRatingBar({
    super.key,
    required this.options,
    required this.onSelected,
    this.selected,
  });

  final List<RatingOption<T>> options;
  final ValueChanged<T> onSelected;
  final T? selected;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < options.length; i++) ...[
          if (i > 0) const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: options[i].value == selected
                ? FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 52),
                      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                    ),
                    onPressed: () => onSelected(options[i].value),
                    child: Text(options[i].label, textAlign: TextAlign.center),
                  )
                : OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 52),
                      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                    ),
                    onPressed: () => onSelected(options[i].value),
                    child: Text(options[i].label, textAlign: TextAlign.center),
                  ),
          ),
        ],
      ],
    );
  }
}

/// 회상 카드(PRD 2.6): 단서(한국어 뜻 등)만 보이고 정답은 가려져 있다 →
/// [정답 듣기]를 누르면 정답이 보이고 읽어 준다 → 자기 판정.
class RecallCard<T> extends ConsumerStatefulWidget {
  const RecallCard({
    super.key,
    required this.prompt,
    required this.answer,
    required this.options,
    required this.onJudged,
    this.instruction = '영어로 말해 보세요',
    this.answerSpeech,
    this.selected,
    this.revealLabel = '정답 듣기',
    this.extraAnswer,
  });

  /// 단서(위에 크게)
  final Widget prompt;

  /// 정답(공개 전에는 가림)
  final String answer;

  /// 읽어 줄 문장(없으면 [answer])
  final String? answerSpeech;
  final Widget? extraAnswer;
  final String instruction;
  final List<RatingOption<T>> options;
  final ValueChanged<T> onJudged;
  final T? selected;
  final String revealLabel;

  @override
  ConsumerState<RecallCard<T>> createState() => _RecallCardState<T>();
}

class _RecallCardState<T> extends ConsumerState<RecallCard<T>> {
  late bool _revealed = widget.selected != null;

  @override
  void didUpdateWidget(RecallCard<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.answer != widget.answer) _revealed = widget.selected != null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        widget.prompt,
        const SizedBox(height: AppSpacing.sm),
        Text(
          widget.instruction,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: AppSpacing.md),
        AnimatedCrossFade(
          duration: const Duration(milliseconds: 200),
          crossFadeState: _revealed ? CrossFadeState.showSecond : CrossFadeState.showFirst,
          firstChild: Container(
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: const Text('정답은 가려져 있어요'),
          ),
          secondChild: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.answer,
                key: const ValueKey('recall-answer'),
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge,
              ),
              ?widget.extraAnswer,
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        if (!_revealed)
          FilledButton.tonalIcon(
            onPressed: () {
              setState(() => _revealed = true);
              ref.read(ttsServiceProvider).speak(widget.answerSpeech ?? widget.answer);
            },
            icon: const Icon(Icons.volume_up),
            label: Text(widget.revealLabel),
          )
        else
          SelfRatingBar<T>(
            options: widget.options,
            selected: widget.selected,
            onSelected: widget.onJudged,
          ),
      ],
    );
  }
}

/// 판정 선택지 모음
abstract final class Ratings {
  static const recall3 = [
    RatingOption('correct', '맞음'),
    RatingOption('close', '비슷함'),
    RatingOption('wrong', '못함'),
  ];
  static const recall2 = [
    RatingOption('correct', '맞음'),
    RatingOption('wrong', '틀림'),
  ];
  static const recitation = [
    RatingOption('smooth', '막힘 없음'),
    RatingOption('some_stops', '한두 번 막힘'),
    RatingOption('many_stops', '많이 막힘'),
  ];
  static const roleplay = [
    RatingOption('success', '성공'),
    RatingOption('partial', '부분 성공'),
    RatingOption('fail', '실패'),
  ];
}
