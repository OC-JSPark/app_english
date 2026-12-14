// 3단계 · 과잉학습·점검 (S11–S14, PRD 5.3 L11–L14)

import 'dart:async';
import 'dart:math' show min;

import 'package:factory_ui/factory_ui.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../common/common.dart';
import '../data/data.dart';
import '../drill/audio.dart';
import '../drill/recall.dart';
import '../drill/ted_player.dart';
import '../drill/text_tools.dart';
import '../session/step_session.dart';
import '../words/quiz_runner.dart';
import 'step_utils.dart';

// ─────────────────────────────────────────────────────────────
// S11 오늘의 단어 3세트 말하기
// state: {"sets": {"1": {"<lexeme_id>": true}, "2": {...}, "3": {...}}}

class WordSetsStep extends ConsumerStatefulWidget {
  const WordSetsStep({super.key, required this.session});
  final StepSession session;

  @override
  ConsumerState<WordSetsStep> createState() => _WordSetsStepState();
}

class _WordSetsStepState extends ConsumerState<WordSetsStep> {
  StepSession get s => widget.session;
  List<DayLexeme> get words => s.day.lexemes;
  int _set = 1;
  int _card = 0;
  bool _revealed = false;
  bool _summary = false;

  Map<String, dynamic> _marks(int set) => sub(sub(s.state, 'sets'), '$set');
  List<DayLexeme> _order(int set) => seededShuffle(words, set * 7919 + s.dayCode.hashCode);

  @override
  void initState() {
    super.initState();
    for (var k = 1; k <= 3; k++) {
      final order = _order(k);
      final i = order.indexWhere((w) => _marks(k)[w.id] is! bool);
      if (i >= 0) {
        _set = k;
        _card = i;
        break;
      }
      if (k == 3) {
        _set = 3;
        _summary = true;
      }
    }
    _progress();
  }

  void _progress() {
    if (words.isEmpty) return;
    var n = 0;
    for (var k = 1; k <= 3; k++) {
      n += _marks(k).values.whereType<bool>().length;
    }
    s.setProgress(n / (words.length * 3));
  }

  Future<void> _judge(DayLexeme w, bool ok) async {
    final st = copyState(s.state);
    sub(sub(st, 'sets'), '$_set')[w.id] = ok;
    setState(() {
      s.state = st;
      _revealed = false;
      if (_card < words.length - 1) {
        _card++;
      } else {
        _summary = true;
      }
    });
    _progress();
    unawaited(s
        .saveRecall([
          RecallItem(step: s.step, refId: w.id, setNo: _set, result: ok ? RecallResult.correct : RecallResult.wrong),
        ])
        .catchError((_) {}));
    await s.save(st);
  }

  void _reveal(DayLexeme w) {
    setState(() => _revealed = true);
    final tts = ref.read(ttsServiceProvider);
    if (_set == 3 && w.example != null) {
      unawaited(() async {
        await tts.speak(w.text);
        await tts.speak(w.example!.en);
      }());
    } else {
      unawaited(tts.speak(w.text));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (words.isEmpty) return const MissingContent(what: '오늘의 단어');
    final theme = Theme.of(context);
    if (_summary) {
      final ok = _marks(_set).values.where((v) => v == true).length;
      return StepBody(children: [
        EmptyState(
          icon: Icons.check_circle_outline,
          title: '세트 $_set 끝',
          message: '✓ $ok / ${words.length}',
        ),
        if (_set < 3)
          FilledButton(
            onPressed: () => setState(() {
              _set++;
              _card = 0;
              _summary = false;
            }),
            child: Text('세트 ${_set + 1} 시작 (순서 섞음)'),
          ),
      ]);
    }
    final w = _order(_set)[_card];
    final prompt = switch (_set) {
      1 => Column(children: [
          SpeakButton(text: w.text, size: 56, tooltip: '소리 듣기'),
          const Text('소리를 듣고 영어와 뜻을 말해 보세요'),
        ]),
      2 => Column(children: [
          Text(w.meaningKo, style: theme.textTheme.headlineSmall, textAlign: TextAlign.center),
          const Text('영어로 말해 보세요'),
        ]),
      _ => Column(children: [
          Text(w.meaningKo, style: theme.textTheme.headlineSmall, textAlign: TextAlign.center),
          Text(w.kind == LexemeKind.expression ? '표현과 대표 예문을 말해 보세요' : '단어와 대표 예문을 말해 보세요'),
        ]),
    };
    return StepBody(children: [
      Text('세트 $_set/3 · 카드 ${_card + 1}/${words.length}', style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
      const SizedBox(height: AppSpacing.md),
      AppCard(
        child: Column(
          children: [
            prompt,
            const SizedBox(height: AppSpacing.md),
            if (_revealed) ...[
              Text(w.text, style: theme.textTheme.headlineMedium),
              Text(w.meaningKo),
              if (_set == 3 && w.example != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(w.example!.en, textAlign: TextAlign.center),
              ],
            ],
          ],
        ),
      ),
      const SizedBox(height: AppSpacing.md),
      if (!_revealed)
        FilledButton.tonalIcon(
          onPressed: () => _reveal(w),
          icon: const Icon(Icons.volume_up),
          label: const Text('정답 듣기'),
        )
      else
        SelfRatingBar<bool>(
          options: const [RatingOption(true, '✓ 맞음'), RatingOption(false, '✗ 틀림')],
          onSelected: (v) => _judge(w, v),
        ),
    ]);
  }
}

// ─────────────────────────────────────────────────────────────
// S12 패턴 과잉훈련 (각 20회)
// state: {"counts": {"<pattern_id>": 20}}

class PatternOverlearnStep extends ConsumerStatefulWidget {
  const PatternOverlearnStep({super.key, required this.session});
  final StepSession session;

  @override
  ConsumerState<PatternOverlearnStep> createState() => _PatternOverlearnStepState();
}

class _PatternOverlearnStepState extends ConsumerState<PatternOverlearnStep> {
  static const target = 20;
  StepSession get s => widget.session;
  List<DrillPattern> get patterns => s.day.patterns;
  int _tab = 0;
  bool _auto = false;
  int _autoRun = 0;
  late final TtsService _tts = ref.read(ttsServiceProvider);

  int _count(String id) => asInt(sub(s.state, 'counts')[id]);

  @override
  void initState() {
    super.initState();
    _tts;
    final i = patterns.indexWhere((p) => _count(p.id) < target);
    _tab = i < 0 ? 0 : i;
    _progress();
  }

  @override
  void dispose() {
    _autoRun++;
    super.dispose();
  }

  void _progress() {
    if (patterns.isEmpty) return;
    final total = patterns.fold<int>(0, (a, p) => a + _count(p.id).clamp(0, target));
    s.setProgress(total / (patterns.length * target));
  }

  /// 회차별 큐와 모범 문장: 대입 → 의문 → 부정 순환
  (String cue, String model) _cueFor(DrillPattern p, int round) {
    switch (overlearnCueFor(round)) {
      case OverlearnCue.substitution:
        if (p.cues.isEmpty) return ('반복', p.modelEn);
        final c = p.cues[(round ~/ 3) % p.cues.length];
        return ('+ ${c.cueEn}', c.answerEn);
      case OverlearnCue.question:
        return ('의문문', p.questionEn);
      case OverlearnCue.negative:
        return ('부정문', p.negativeEn);
    }
  }

  Future<void> _increment(DrillPattern p) async {
    final n = _count(p.id);
    if (n >= target) return;
    unawaited(HapticFeedback.lightImpact());
    final st = copyState(s.state);
    sub(st, 'counts')[p.id] = n + 1;
    setState(() => s.state = st);
    _progress();
    final reached = n + 1 >= target;
    if (reached || (n + 1) % 5 == 0) unawaited(s.save(st));
    if (reached) {
      final next = patterns.indexWhere((x) => _count(x.id) < target);
      if (next >= 0) {
        setState(() => _tab = next);
      } else {
        setState(() => _auto = false);
        _autoRun++;
      }
    }
  }

  Future<void> _runAuto() async {
    final run = ++_autoRun;
    while (mounted && _auto && run == _autoRun) {
      final p = patterns[_tab];
      if (_count(p.id) >= target) break;
      final (cue, model) = _cueFor(p, _count(p.id));
      await _tts.speak(cue.startsWith('+ ') ? cue.substring(2) : model);
      if (!mounted || run != _autoRun) return;
      await Future<void>.delayed(drillGap(estimateSpeechDuration(model, rate: _tts.rate), s.settings.gapFactor));
      if (!mounted || run != _autoRun) return;
      await _increment(p);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (patterns.isEmpty) return const MissingContent(what: '오늘의 패턴');
    final theme = Theme.of(context);
    final p = patterns[_tab];
    final n = _count(p.id);
    final (cue, model) = _cueFor(p, n);
    return StepBody(children: [
      SegmentedButton<int>(
        segments: [
          for (var i = 0; i < patterns.length; i++)
            ButtonSegment(
              value: i,
              label: Text('패턴 ${i + 1}'),
              icon: _count(patterns[i].id) >= target ? const Icon(Icons.check) : null,
            ),
        ],
        selected: {_tab},
        showSelectedIcon: false,
        onSelectionChanged: (v) => setState(() => _tab = v.first),
      ),
      const SizedBox(height: AppSpacing.md),
      Text(p.templateEn, textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
      const SizedBox(height: AppSpacing.md),
      Text(
        '${n.clamp(0, target)} / $target',
        key: const ValueKey('overlearn-counter'),
        textAlign: TextAlign.center,
        style: theme.textTheme.displayMedium?.copyWith(fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: AppSpacing.sm),
      AppCard(
        child: Column(
          children: [
            Text('지금 큐', style: theme.textTheme.labelLarge),
            Text(n >= target ? '완료 ✓' : cue, style: theme.textTheme.headlineSmall),
          ],
        ),
      ),
      const SizedBox(height: AppSpacing.md),
      SizedBox(
        height: 96,
        child: FilledButton(
          key: const ValueKey('said-it'),
          onPressed: n >= target || _auto ? null : () => _increment(p),
          child: const Text('말했어요', style: TextStyle(fontSize: 24)),
        ),
      ),
      const SizedBox(height: AppSpacing.sm),
      Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => _tts.speak(model),
              icon: const Icon(Icons.volume_up),
              label: const Text('모델 듣기'),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          const Text('자동'),
          Switch(
            value: _auto,
            onChanged: (v) {
              setState(() => _auto = v);
              if (v) {
                _runAuto();
              } else {
                _autoRun++;
                _tts.stop();
              }
            },
          ),
        ],
      ),
    ]);
  }
}

// ─────────────────────────────────────────────────────────────
// S13 TED 문장 10개 다시 말하기 (영상 없이)
// state: {"segments": {"<seg_id>": "close"}}

class TedRecallStep extends ConsumerStatefulWidget {
  const TedRecallStep({super.key, required this.session});
  final StepSession session;

  @override
  ConsumerState<TedRecallStep> createState() => _TedRecallStepState();
}

class _TedRecallStepState extends ConsumerState<TedRecallStep> {
  StepSession get s => widget.session;
  List<TedSegment> get segs => s.day.ted?.segments ?? const [];
  int _index = 0;
  bool _showPlayer = false;
  bool _summary = false;

  Map<String, dynamic> get _results => sub(s.state, 'segments');

  @override
  void initState() {
    super.initState();
    final i = segs.indexWhere((x) => _results[x.id] is! String);
    if (i < 0 && segs.isNotEmpty) {
      _summary = true;
    } else {
      _index = i < 0 ? 0 : i;
    }
    _progress();
  }

  void _progress() {
    if (segs.isNotEmpty) s.setProgress(_results.values.whereType<String>().length / segs.length);
  }

  Future<void> _judge(TedSegment seg, String r) async {
    final st = copyState(s.state);
    sub(st, 'segments')[seg.id] = r;
    setState(() {
      s.state = st;
      _showPlayer = false;
      if (_index < segs.length - 1) {
        _index++;
      } else {
        _summary = true;
      }
    });
    _progress();
    unawaited(s
        .saveRecall([RecallItem(step: s.step, refId: seg.id, result: RecallResult.fromWire(r))])
        .catchError((_) {}));
    await s.save(st);
  }

  @override
  Widget build(BuildContext context) {
    if (segs.isEmpty) return const MissingContent(what: 'TED 문장');
    final theme = Theme.of(context);
    if (_summary) {
      final correct = _results.values.where((v) => v == 'correct').length;
      final close = _results.values.where((v) => v == 'close').length;
      return StepBody(children: [
        EmptyState(
          icon: Icons.emoji_events_outlined,
          title: '10문장 회상 끝',
          message: '맞음 $correct · 비슷함 $close · 못함 ${segs.length - correct - close}',
        ),
        TextButton(
          onPressed: () => setState(() {
            _summary = false;
            _index = 0;
          }),
          child: const Text('처음부터 다시 보기'),
        ),
      ]);
    }
    final seg = segs[_index];
    return StepBody(children: [
      Text('문장 ${_index + 1}/${segs.length}', textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
      const SizedBox(height: AppSpacing.md),
      AppCard(
        child: Column(
          children: [
            Text(seg.hintKo, style: theme.textTheme.titleLarge, textAlign: TextAlign.center),
            const SizedBox(height: AppSpacing.sm),
            const Text('기억해서 영어로 말해 보세요'),
          ],
        ),
      ),
      const SizedBox(height: AppSpacing.md),
      if (!_showPlayer)
        FilledButton.tonalIcon(
          onPressed: () => setState(() => _showPlayer = true),
          icon: const Icon(Icons.play_circle_outline),
          label: const Text('원음 확인'),
        )
      else ...[
        // 원음 확인 때만 작은 플레이어를 보여 주고 그 구간을 재생한다(PRD 2.7)
        Center(
          child: SizedBox(
            width: 280,
            child: TedVideo(
              key: ValueKey('s13-${seg.id}'),
              youtubeId: s.day.ted?.talk.youtubeId,
              small: true,
              onController: (c) => c.playSegment(seg.startMs, seg.endMs).catchError((Object e) => debugPrint('TED 구간 재생 실패: $e')),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        SelfRatingBar<String>(
          options: Ratings.recall3,
          selected: _results[seg.id] as String?,
          onSelected: (r) => _judge(seg, r),
        ),
      ],
    ]);
  }
}

// ─────────────────────────────────────────────────────────────
// S14 종합 테스트
// state: {"attempts": 1, "best_score": 85, "passed": true}

class FinalTestStep extends ConsumerStatefulWidget {
  const FinalTestStep({super.key, required this.session});
  final StepSession session;

  @override
  ConsumerState<FinalTestStep> createState() => _FinalTestStepState();
}

class _FinalTestStepState extends ConsumerState<FinalTestStep> {
  StepSession get s => widget.session;
  Quiz? _quiz;
  QuizOutcome? _outcome;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    s.setProgress(asInt(s.state['attempts']) > 0 ? 1 : 0);
  }

  Future<void> _start() async {
    setState(() {
      _loading = true;
      _outcome = null;
    });
    try {
      final q = await ref.read(dayRepositoryProvider).createFinalTest(s.dayCode);
      if (mounted) setState(() => _quiz = q);
    } catch (e) {
      if (mounted) showSnack(context, errorMessage(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _finished(QuizOutcome o) async {
    final best = asInt(s.state['best_score']);
    final st = copyState(s.state)
      ..['attempts'] = asInt(s.state['attempts']) + 1
      ..['best_score'] = o.result.score > best ? o.result.score : best
      ..['passed'] = s.state['passed'] == true || o.result.passed;
    setState(() {
      _quiz = null;
      _outcome = o;
      s.state = st;
    });
    s.setProgress(1);
    await s.save(st);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final q = _quiz;
    if (q != null) return QuizRunner(quiz: q, onFinished: _finished);
    final o = _outcome;
    if (o != null) {
      return StepBody(children: [
        QuizResultView(outcome: o),
        const SizedBox(height: AppSpacing.lg),
        OutlinedButton(onPressed: _loading ? null : _start, child: const Text('다시 응시')),
        const SizedBox(height: AppSpacing.sm),
        Text('최고 점수 ${asInt(s.state['best_score'])}점이 기록돼요. 아래 [세션 마치기]로 오늘 학습을 끝내요.',
            textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
      ]);
    }
    final attempts = asInt(s.state['attempts']);
    // 문항 수는 서버 출제(workout.create_final_test)와 같은 규칙으로 센다:
    // 단어 전부 · 패턴 전부 · TED 최대 3 · 대화 응답(바로 앞 줄이 A인 B 줄) 최대 3
    final d = s.day;
    final lines = d.dialogue?.lines ?? const <DialogueLine>[];
    final bySeq = {for (final l in lines) l.seq: l};
    final nWords = d.lexemes.length;
    final nPatterns = d.patterns.length;
    final nTed = min(3, d.ted?.segments.length ?? 0);
    final nDialogue = min(3, lines.where((l) => l.speaker == 'B' && bySeq[l.seq - 1]?.speaker == 'A').length);
    final breakdown = [
      '${lexemesNoun(d.lexemes)} $nWords',
      if (nPatterns > 0) '패턴 $nPatterns',
      if (nTed > 0) 'TED $nTed',
      if (nDialogue > 0) '대화 $nDialogue',
    ].join(' · ');
    return StepBody(children: [
      const SizedBox(height: AppSpacing.lg),
      Icon(Icons.fact_check_outlined, size: 64, color: theme.colorScheme.primary),
      const SizedBox(height: AppSpacing.md),
      Text('오늘 범위 종합 테스트', textAlign: TextAlign.center, style: theme.textTheme.headlineSmall),
      const SizedBox(height: AppSpacing.sm),
      Text(
        '문항 ${nWords + nPatterns + nTed + nDialogue}개 ($breakdown)\n4지선다 · 80% 이상이면 통과',
        textAlign: TextAlign.center,
      ),
      if (attempts > 0) ...[
        const SizedBox(height: AppSpacing.sm),
        Center(
          child: StatusBadge(
            label: '최고 ${asInt(s.state['best_score'])}점 · ${s.state['passed'] == true ? '통과' : '미통과'}',
            tone: s.state['passed'] == true ? BadgeTone.success : BadgeTone.warning,
          ),
        ),
      ],
      const SizedBox(height: AppSpacing.lg),
      FilledButton(
        onPressed: _loading ? null : _start,
        child: _loading
            ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
            : Text(attempts > 0 ? '다시 응시' : '시작'),
      ),
    ]);
  }
}
