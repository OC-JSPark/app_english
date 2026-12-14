// 1단계 · 듣기·모방·암기 (S1–S5, PRD 5.3 L01–L05)

import 'dart:async';

import 'package:factory_ui/factory_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../common/common.dart';
import '../data/data.dart';
import '../drill/audio.dart';
import '../drill/drill_player.dart';
import '../drill/recall.dart';
import '../drill/record_panel.dart';
import '../drill/role_play.dart';
import '../drill/ted_player.dart';
import '../drill/text_tools.dart';
import '../session/step_session.dart';
import 'step_utils.dart';

// ─────────────────────────────────────────────────────────────
// S1 단어: 소리 ↔ 의미 연결
// state: {"cards": {"<lexeme_id>": {"repeats": 3, "recalled": true}}}

class WordSoundStep extends ConsumerStatefulWidget {
  const WordSoundStep({super.key, required this.session});
  final StepSession session;

  @override
  ConsumerState<WordSoundStep> createState() => _WordSoundStepState();
}

class _WordSoundStepState extends ConsumerState<WordSoundStep> {
  StepSession get s => widget.session;
  List<DayLexeme> get words => s.day.lexemes;
  late int _index = _firstUnfinished();
  bool _showSummary = false;

  Map<String, dynamic> get _cards => sub(s.state, 'cards');
  Map<String, dynamic> _card(String id) => sub(_cards, id);
  bool _done(String id) => asInt(_card(id)['repeats']) >= 3 && _card(id)['recalled'] is bool;

  int _firstUnfinished() {
    final i = s.day.lexemes.indexWhere((w) => !_done(w.id));
    return i < 0 ? 0 : i;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _autoPlay());
    _updateProgress();
  }

  void _updateProgress() {
    if (words.isEmpty) return;
    s.setProgress(words.where((w) => _done(w.id)).length / words.length);
  }

  void _autoPlay() {
    if (!mounted || words.isEmpty) return;
    final w = words[_index];
    if (!_done(w.id)) ref.read(ttsServiceProvider).speak(w.text);
  }

  void _go(int i) {
    setState(() {
      _index = i;
      _showSummary = false;
    });
    _autoPlay();
  }

  Future<void> _setRepeats(String id, int n) async {
    final st = copyState(s.state);
    final c = sub(sub(st, 'cards'), id);
    if (asInt(c['repeats']) >= n) return;
    c['repeats'] = n;
    s.state = st;
    setState(() {});
    if (n >= 3) await s.save(st);
  }

  Future<void> _recall(DayLexeme w, bool recalled) async {
    final st = copyState(s.state);
    sub(sub(st, 'cards'), w.id)['recalled'] = recalled;
    setState(() => s.state = st);
    _updateProgress();
    final tts = ref.read(ttsServiceProvider);
    unawaited(() async {
      await tts.speak(w.text);
      await tts.speak(w.meaningKo, voice: TtsVoice.ko);
    }());
    await s.save(st);
  }

  @override
  Widget build(BuildContext context) {
    if (words.isEmpty) return const MissingContent(what: '오늘의 단어');
    final theme = Theme.of(context);
    final tip = s.day.prompts?.pronunciationTipKo;
    if (_showSummary) {
      final recalled = words.where((w) => _card(w.id)['recalled'] == true).length;
      return StepBody(children: [
        EmptyState(
          icon: Icons.emoji_events_outlined,
          title: '${lexemesNoun(words)} 카드를 모두 마쳤어요',
          message: '떠올림 $recalled개 · 못 떠올림 ${words.length - recalled}개',
        ),
        TextButton(onPressed: () => _go(0), child: const Text('처음 카드부터 다시 보기')),
      ]);
    }
    final w = words[_index];
    final card = _card(w.id);
    final repeats = asInt(card['repeats']);
    final recalled = card['recalled'];
    final revealed = recalled is bool;
    return StepBody(children: [
      if (tip != null && tip.isNotEmpty) InfoBanner(title: '오늘의 발음 포인트', body: tip),
      CardPager(index: _index, count: words.length, onChanged: _go),
      AppCard(
        child: Column(
          children: [
            const SizedBox(height: AppSpacing.sm),
            if (!revealed)
              Text('?', style: theme.textTheme.displayMedium)
            else ...[
              Text(w.text,
                  textAlign: TextAlign.center, // 긴 표현은 여러 줄로 감긴다
                  style: theme.textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w700)),
              if (w.ipa != null) Text(w.ipa!, style: theme.textTheme.titleMedium),
              const SizedBox(height: AppSpacing.xs),
              // 표현은 품사가 'phrase'뿐이라 뜻만 보여 준다
              Text('${w.pos == null || w.kind == LexemeKind.expression ? '' : '${w.pos} · '}${w.meaningKo}',
                  textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
            ],
            SpeakButton(text: w.text, size: 56, tooltip: '${lexemeNoun(w.kind)} 듣기'),
            const SizedBox(height: AppSpacing.sm),
            DrillPlayer(
              key: ValueKey('s1-${w.id}'),
              plan: List.filled(3, w.text),
              showText: false,
              gapFactor: s.settings.gapFactor,
              autoDefault: s.settings.drillAuto,
              initialDone: repeats.clamp(0, 3),
              onRoundDone: (n) => _setRepeats(w.id, n),
            ),
          ],
        ),
      ),
      const SizedBox(height: AppSpacing.md),
      if (repeats >= 3 && !revealed) ...[
        Text('뜻이 떠오르나요?', textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
        const SizedBox(height: AppSpacing.sm),
        SelfRatingBar<bool>(
          options: const [RatingOption(true, '떠올랐어요'), RatingOption(false, '모르겠어요')],
          onSelected: (v) => _recall(w, v),
        ),
      ],
      if (revealed) ...[
        OutlinedButton.icon(
          onPressed: () async {
            final tts = ref.read(ttsServiceProvider);
            await tts.speak(w.text);
            await tts.speak(w.meaningKo, voice: TtsVoice.ko);
          },
          icon: const Icon(Icons.volume_up),
          label: Text('${lexemeNoun(w.kind)} → 뜻 듣기'),
        ),
        const SizedBox(height: AppSpacing.sm),
        FilledButton(
          onPressed: _index < words.length - 1
              ? () => _go(_index + 1)
              : () => setState(() => _showSummary = true),
          child: Text(_index < words.length - 1 ? '다음 카드' : '요약 보기'),
        ),
      ],
    ]);
  }
}

// ─────────────────────────────────────────────────────────────
// S2 예문 말하기
// state: {"cards": {"<lexeme_id>": {"repeats": 3, "recall": "correct"}}}

class ExampleSpeakStep extends ConsumerStatefulWidget {
  const ExampleSpeakStep({super.key, required this.session});
  final StepSession session;

  @override
  ConsumerState<ExampleSpeakStep> createState() => _ExampleSpeakStepState();
}

class _ExampleSpeakStepState extends ConsumerState<ExampleSpeakStep> {
  StepSession get s => widget.session;
  List<DayLexeme> get words => s.day.lexemes.where((w) => w.example != null).toList();
  int _index = 0;

  Map<String, dynamic> _card(String id) => sub(sub(s.state, 'cards'), id);
  bool _done(String id) => asInt(_card(id)['repeats']) >= 3 && _card(id)['recall'] is String;

  @override
  void initState() {
    super.initState();
    final i = words.indexWhere((w) => !_done(w.id));
    _index = i < 0 ? 0 : i;
    _progress();
  }

  void _progress() {
    if (words.isNotEmpty) s.setProgress(words.where((w) => _done(w.id)).length / words.length);
  }

  Future<void> _repeats(String id, int n) async {
    final st = copyState(s.state);
    final c = sub(sub(st, 'cards'), id);
    if (asInt(c['repeats']) >= n) return;
    c['repeats'] = n;
    setState(() => s.state = st);
    if (n >= 3) await s.save(st);
  }

  Future<void> _judge(DayLexeme w, String result) async {
    final st = copyState(s.state);
    sub(sub(st, 'cards'), w.id)['recall'] = result;
    setState(() => s.state = st);
    _progress();
    unawaited(s
        .saveRecall([RecallItem(step: s.step, refId: w.id, result: RecallResult.fromWire(result))])
        .catchError((_) {}));
    await s.save(st);
  }

  @override
  Widget build(BuildContext context) {
    if (words.isEmpty) return const MissingContent(what: '예문');
    final theme = Theme.of(context);
    final w = words[_index];
    final ex = w.example!;
    final card = _card(w.id);
    final repeats = asInt(card['repeats']);
    return StepBody(children: [
      CardPager(index: _index, count: words.length, onChanged: (i) => setState(() => _index = i)),
      // Chip은 한 줄이라 긴 표현(예: "could you repeat the question · 질문을…")이 넘친다 → 감기는 상자로
      Align(
        alignment: Alignment.centerLeft,
        child: Container(
          key: const ValueKey('s2-target'),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
          decoration: BoxDecoration(
            border: Border.all(color: theme.colorScheme.outlineVariant),
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          child: Text('${w.text} · ${w.meaningKo}', style: theme.textTheme.labelLarge),
        ),
      ),
      const SizedBox(height: AppSpacing.sm),
      AppCard(
        child: DrillPlayer(
          key: ValueKey('s2-${w.id}'),
          plan: List.filled(3, ex.en),
          gapFactor: s.settings.gapFactor,
          autoDefault: s.settings.drillAuto,
          initialDone: repeats.clamp(0, 3),
          onRoundDone: (n) => _repeats(w.id, n),
          textBuilder: (context, text) => Column(
            children: [
              _HighlightedSentence(sentence: text, word: w.text),
              Text(ex.ko, style: theme.textTheme.bodyMedium, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
      const SizedBox(height: AppSpacing.md),
      if (repeats >= 3)
        AppCard(
          child: RecallCard<String>(
            key: ValueKey('s2r-${w.id}'),
            prompt: Text(ex.ko, textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
            answer: ex.en,
            options: Ratings.recall2,
            selected: card['recall'] as String?,
            onJudged: (r) => _judge(w, r),
          ),
        ),
      if (_done(w.id) && _index < words.length - 1)
        Padding(
          padding: const EdgeInsets.only(top: AppSpacing.md),
          child: FilledButton(onPressed: () => setState(() => _index++), child: const Text('다음 예문')),
        ),
    ]);
  }
}

/// 문장 안의 오늘의 단어(굴절형 포함)를 굵게
class _HighlightedSentence extends StatelessWidget {
  const _HighlightedSentence({required this.sentence, required this.word});
  final String sentence;
  final String word;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.titleLarge;
    final bold = TextStyle(fontWeight: FontWeight.w800, color: Theme.of(context).colorScheme.primary);
    // 여러 단어 표현도 구 전체를 강조한다(예: "have a sore throat")
    final spans = <TextSpan>[];
    var at = 0;
    for (final (start, end) in lexemeRanges(sentence, word)) {
      if (start > at) spans.add(TextSpan(text: sentence.substring(at, start)));
      spans.add(TextSpan(text: sentence.substring(start, end), style: bold));
      at = end;
    }
    if (at < sentence.length) spans.add(TextSpan(text: sentence.substring(at)));
    return Text.rich(TextSpan(style: style, children: spans), textAlign: TextAlign.center);
  }
}

// ─────────────────────────────────────────────────────────────
// S3 기본 대화문 Mim-Mem
// state: {"listened": true, "lines": {"<line_id>": {"repeats": 5, "fade_level": 3}},
//         "recited": {"B": "some_stops"}}  (Day 5: {"A": .., "B": ..})

class DialogueMimMemStep extends ConsumerStatefulWidget {
  const DialogueMimMemStep({super.key, required this.session});
  final StepSession session;

  @override
  ConsumerState<DialogueMimMemStep> createState() => _DialogueMimMemStepState();
}

class _DialogueMimMemStepState extends ConsumerState<DialogueMimMemStep> {
  StepSession get s => widget.session;
  Dialogue? get d => s.day.dialogue;
  late final List<DialogueLine> _lines = d == null ? const [] : unlockedLines(d!);
  late final List<DialogueLine> _newLines = _lines.where((l) => l.isNew).toList();
  bool get _completionMode => s.day.day.isCompletionDay || _newLines.isEmpty;

  late int _phase = _initialPhase();
  int _lineIndex = 0;
  bool _listening = false;
  int _playingLine = -1;
  final Map<String, Recording> _takes = {};

  Map<String, dynamic> _line(String id) => sub(sub(s.state, 'lines'), id);
  bool _lineImitated(String id) => asInt(_line(id)['repeats']) >= 5;
  bool _lineFaded(String id) => asInt(_line(id)['fade_level']) >= 3;
  Map<String, dynamic> get _recited => sub(s.state, 'recited');

  /// 하위 단계: 0 상황 듣기, 1 새 줄 모방, 2 점점 가리기, 3 누적 암송 (완성 모드는 0, 3)
  int _initialPhase() {
    if (s.state['listened'] != true) return 0;
    if (_completionMode) return 3;
    if (!_newLines.every((l) => _lineImitated(l.id))) return 1;
    if (!_newLines.every((l) => _lineFaded(l.id))) return 2;
    return 3;
  }

  List<int> get _phases => _completionMode ? const [0, 3] : const [0, 1, 2, 3];

  @override
  void initState() {
    super.initState();
    _progress();
  }

  void _progress() => s.setProgress(_phases.indexOf(_phase) / _phases.length);

  void _setPhase(int p) {
    setState(() {
      _phase = p;
      _lineIndex = 0;
    });
    _progress();
  }

  Future<void> _listen() async {
    setState(() => _listening = true);
    await playDialogue(
      ref.read(ttsServiceProvider),
      _lines.map(lineView).toList(),
      cancelled: () => !mounted || !_listening,
      onLine: (i) => mounted ? setState(() => _playingLine = i) : null,
    );
    if (!mounted) return;
    setState(() {
      _listening = false;
      _playingLine = -1;
    });
    if (s.state['listened'] != true) {
      final st = copyState(s.state)..['listened'] = true;
      setState(() => s.state = st);
      await s.save(st);
    }
  }

  Future<void> _setLine(String id, String key, int value) async {
    final st = copyState(s.state);
    final l = sub(sub(st, 'lines'), id);
    if (asInt(l[key]) >= value) return;
    l[key] = value;
    setState(() => s.state = st);
    await s.save(st);
  }

  Future<void> _onRecited(String role, RecordingTake take) async {
    final r = await s.record(
      take,
      refType: SpeakingRefType.dialogue,
      refId: d?.id,
      meta: {'role': role, 'text_mode': _completionMode ? 'off' : 'meaning', 'mode': 'recitation'},
    );
    setState(() => _takes[role] = r);
  }

  Future<void> _rateRecital(String role, String rating) async {
    final take = _takes[role];
    if (take != null) _takes[role] = await s.rate(take, selfRating: rating);
    final st = copyState(s.state);
    sub(st, 'recited')[role] = rating;
    setState(() => s.state = st);
    await s.save(st);
  }

  @override
  Widget build(BuildContext context) {
    final dialogue = d;
    if (dialogue == null || _lines.isEmpty) return const MissingContent(what: '대화문');
    final theme = Theme.of(context);
    final names = roleNames(dialogue);
    return StepBody(children: [
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(dialogue.title, style: theme.textTheme.titleMedium),
            const SizedBox(height: AppSpacing.xs),
            Text(dialogue.situationKo ?? ''),
            const SizedBox(height: AppSpacing.xs),
            Text('A · ${names['A']}${dialogue.roleADescKo == null ? '' : ' (${dialogue.roleADescKo})'}',
                style: theme.textTheme.bodySmall),
            Text('B · ${names['B']}${dialogue.roleBDescKo == null ? '' : ' (${dialogue.roleBDescKo})'} = 나',
                style: theme.textTheme.bodySmall),
            if (!_completionMode)
              Text('오늘 새 줄 ${_newLines.where((l) => _lineFaded(l.id)).length}/${_newLines.length}',
                  style: theme.textTheme.labelLarge),
            if (_completionMode) const StatusBadge(label: 'Day 5 완성 모드', tone: BadgeTone.primary),
          ],
        ),
      ),
      const SizedBox(height: AppSpacing.md),
      Center(
        child: ProgressDots(
          count: _phases.length,
          filled: _phases.indexOf(_phase),
          current: _phases.indexOf(_phase),
        ),
      ),
      const SizedBox(height: AppSpacing.md),
      ...switch (_phase) {
        0 => _listenPhase(theme),
        1 => _imitatePhase(theme),
        2 => _fadePhase(theme),
        _ => _recitePhase(theme, names),
      },
    ]);
  }

  List<Widget> _listenPhase(ThemeData theme) => [
        Text('① 상황 듣기', style: theme.textTheme.titleMedium),
        const Text('텍스트 없이 대화 전체를 A/B 음성으로 들어 보세요.'),
        const SizedBox(height: AppSpacing.sm),
        for (var i = 0; i < _lines.length; i++)
          DialogueBubble(
            line: lineView(_lines[i]),
            isMine: _lines[i].speaker == 'B',
            hideText: true,
            highlighted: i == _playingLine,
          ),
        const SizedBox(height: AppSpacing.md),
        FilledButton.icon(
          onPressed: _listening ? () => setState(() => _listening = false) : _listen,
          icon: Icon(_listening ? Icons.stop : Icons.play_arrow),
          label: Text(_listening ? '멈추기' : (s.state['listened'] == true ? '한 번 더 듣기' : '대화 듣기')),
        ),
        if (s.state['listened'] == true) ...[
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton(
            onPressed: () => _setPhase(_completionMode ? 3 : 1),
            child: Text(_completionMode ? '전체 암송으로' : '새 줄 모방으로'),
          ),
        ],
      ];

  List<Widget> _imitatePhase(ThemeData theme) {
    final line = _newLines[_lineIndex];
    final chunks = buildupChunks(line.textEn, seedChunks: line.buildupChunks);
    final plan = buildupDrillPlan(chunks, 5);
    return [
      Text('② 새 줄 모방 (${_lineIndex + 1}/${_newLines.length})', style: theme.textTheme.titleMedium),
      const Text('뒤에서부터 덩어리를 늘려 가며 따라 말해요. 합쳐서 5회.'),
      const SizedBox(height: AppSpacing.sm),
      AppCard(
        child: Column(
          children: [
            Text('${line.speaker} · ${line.textKo}', style: theme.textTheme.bodyMedium),
            const SizedBox(height: AppSpacing.sm),
            DrillPlayer(
              key: ValueKey('s3i-${line.id}'),
              plan: plan,
              voice: voiceOf(line.speaker),
              gapFactor: s.settings.gapFactor,
              autoDefault: s.settings.drillAuto,
              initialDone: asInt(_line(line.id)['repeats']).clamp(0, 5),
              onRoundDone: (n) => _setLine(line.id, 'repeats', n),
            ),
          ],
        ),
      ),
      const SizedBox(height: AppSpacing.md),
      if (_lineImitated(line.id))
        FilledButton(
          onPressed: _lineIndex < _newLines.length - 1
              ? () => setState(() => _lineIndex++)
              : (_newLines.every((l) => _lineImitated(l.id)) ? () => _setPhase(2) : null),
          child: Text(_lineIndex < _newLines.length - 1 ? '다음 줄' : '점점 가리기로'),
        ),
    ];
  }

  List<Widget> _fadePhase(ThemeData theme) {
    final line = _newLines[_lineIndex];
    final level = asInt(_line(line.id)['fade_level']);
    final shown = FadeLevel.values[level.clamp(0, 2)];
    return [
      Text('③ 점점 가리기 (${_lineIndex + 1}/${_newLines.length})', style: theme.textTheme.titleMedium),
      Text('지금: ${shown.label}보고 말하기 · ${level.clamp(0, 3)}/3단계'),
      const SizedBox(height: AppSpacing.sm),
      AppCard(
        child: Column(
          children: [
            if (level < 3) ...[
              if (fadedEnglish(line.textEn, shown) case final String en)
                Text(en, style: theme.textTheme.titleLarge, textAlign: TextAlign.center),
              Text(line.textKo, textAlign: TextAlign.center),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => ref.read(ttsServiceProvider).speak(line.textEn, voice: voiceOf(line.speaker)),
                      icon: const Icon(Icons.volume_up),
                      label: const Text('정답 듣기'),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => _setLine(line.id, 'fade_level', level + 1),
                      child: const Text('말했어요'),
                    ),
                  ),
                ],
              ),
            ] else
              Text('이 줄은 3단계를 모두 마쳤어요 ✓\n${line.textEn}', textAlign: TextAlign.center),
          ],
        ),
      ),
      const SizedBox(height: AppSpacing.md),
      if (_lineFaded(line.id))
        FilledButton(
          onPressed: _lineIndex < _newLines.length - 1
              ? () => setState(() => _lineIndex++)
              : (_newLines.every((l) => _lineFaded(l.id)) ? () => _setPhase(3) : null),
          child: Text(_lineIndex < _newLines.length - 1 ? '다음 줄' : '누적 암송으로'),
        ),
    ];
  }

  List<Widget> _recitePhase(ThemeData theme, Map<String, String> names) {
    final roles = _completionMode ? const ['A', 'B'] : const ['B'];
    return [
      Text('④ 누적 암송', style: theme.textTheme.titleMedium),
      Text(_completionMode
          ? '텍스트 없이 A 역할 전체, B 역할 전체를 각각 이어서 말하고 녹음해요.'
          : '1줄부터 오늘 줄까지 내(B) 대사를 이어서 말하고 녹음해요. A 대사는 화면에서 읽으며 진행해요.'),
      const SizedBox(height: AppSpacing.sm),
      if (!_completionMode)
        for (final l in _lines)
          DialogueBubble(
            line: lineView(l),
            isMine: l.speaker == 'B',
            mode: l.speaker == 'B' ? RoleTextMode.meaning : RoleTextMode.full,
            roleName: names[l.speaker],
          ),
      for (final role in roles) ...[
        const SizedBox(height: AppSpacing.md),
        AppCard(
          child: Column(
            children: [
              Text('$role 역할 전체 암송', style: theme.textTheme.titleSmall),
              const SizedBox(height: AppSpacing.sm),
              RecordPanel(
                key: ValueKey('s3rec-$role'),
                minDuration: const Duration(seconds: 3),
                onSaved: (t) => _onRecited(role, t),
              ),
              if (_takes[role] != null || _recited[role] is String) ...[
                const SizedBox(height: AppSpacing.md),
                SelfRatingBar<String>(
                  options: Ratings.recitation,
                  selected: _recited[role] as String?,
                  onSelected: (v) => _takes[role] == null && _recited[role] == null ? null : _rateRecital(role, v),
                ),
              ],
            ],
          ),
        ),
      ],
    ];
  }
}

// ─────────────────────────────────────────────────────────────
// S4 ALM 패턴 드릴
// state: {"patterns": {"<id>": {"note_seen", "repeat", "cues_done", "transform", "own_recorded"}}}

class PatternDrillStep extends ConsumerStatefulWidget {
  const PatternDrillStep({super.key, required this.session});
  final StepSession session;

  @override
  ConsumerState<PatternDrillStep> createState() => _PatternDrillStepState();
}

class _PatternDrillStepState extends ConsumerState<PatternDrillStep> {
  StepSession get s => widget.session;
  List<DrillPattern> get patterns => s.day.patterns;
  int _tab = 0;
  int _cueIndex = 0;
  bool _cueRevealed = false;
  int _transformStage = 0; // 0 긍정 1 의문 2 부정
  final _ownText = TextEditingController();

  Map<String, dynamic> _p(String id) => sub(sub(s.state, 'patterns'), id);

  bool _patternDone(DrillPattern p) {
    final m = _p(p.id);
    return m['note_seen'] == true &&
        asInt(m['repeat']) >= 3 &&
        asInt(m['cues_done']) >= p.cues.length &&
        m['transform'] == true &&
        m['own_recorded'] == true;
  }

  /// 0 구조 · 1 반복 · 2 대입 · 3 변환 · 4 내 문장
  int _stage(DrillPattern p) {
    final m = _p(p.id);
    if (asInt(m['repeat']) < 3) return m['note_seen'] == true ? 1 : 0;
    if (asInt(m['cues_done']) < p.cues.length) return 2;
    if (m['transform'] != true) return 3;
    return 4;
  }

  @override
  void initState() {
    super.initState();
    final i = patterns.indexWhere((p) => !_patternDone(p));
    _tab = i < 0 ? 0 : i;
    _resetTab();
    _progress();
  }

  @override
  void dispose() {
    _ownText.dispose();
    super.dispose();
  }

  void _resetTab() {
    final p = patterns.isEmpty ? null : patterns[_tab];
    _cueIndex = p == null ? 0 : asInt(_p(p.id)['cues_done']).clamp(0, p.cues.isEmpty ? 0 : p.cues.length - 1);
    _cueRevealed = false;
    _transformStage = 0;
    _ownText.clear();
  }

  void _progress() {
    if (patterns.isEmpty) return;
    var sum = 0.0;
    for (final p in patterns) {
      sum += _patternDone(p) ? 1 : _stage(p) / 5;
    }
    s.setProgress(sum / patterns.length);
  }

  Future<void> _update(DrillPattern p, Map<String, Object> values) async {
    final st = copyState(s.state);
    sub(sub(st, 'patterns'), p.id).addAll(values);
    setState(() => s.state = st);
    _progress();
    await s.save(st);
  }

  /// 오늘의 단어와 연결된 큐가 먼저(PRD F10)
  List<PatternCue> _orderedCues(DrillPattern p) {
    final todayIds = s.day.lexemes.map((l) => l.id).toSet();
    return [...p.cues]..sort((a, b) {
        final ai = todayIds.contains(a.lexemeId) ? 0 : 1;
        final bi = todayIds.contains(b.lexemeId) ? 0 : 1;
        return ai.compareTo(bi);
      });
  }

  @override
  Widget build(BuildContext context) {
    if (patterns.isEmpty) return const MissingContent(what: '오늘의 패턴');
    final theme = Theme.of(context);
    final p = patterns[_tab];
    final stage = _stage(p);
    final m = _p(p.id);
    return StepBody(children: [
      SegmentedButton<int>(
        segments: [
          for (var i = 0; i < patterns.length; i++)
            ButtonSegment(
              value: i,
              label: Text('패턴 ${i + 1}'),
              icon: _patternDone(patterns[i]) ? const Icon(Icons.check) : null,
            ),
        ],
        selected: {_tab},
        showSelectedIcon: false,
        onSelectionChanged: (v) => setState(() {
          _tab = v.first;
          _resetTab();
        }),
      ),
      const SizedBox(height: AppSpacing.md),
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(p.templateEn, style: theme.textTheme.titleLarge),
            Text(p.meaningKo),
            const SizedBox(height: AppSpacing.sm),
            Text('대화문 속 문장: ${p.modelEn}', style: theme.textTheme.bodySmall),
          ],
        ),
      ),
      const SizedBox(height: AppSpacing.sm),
      ExpansionTile(
        key: ValueKey('note-${p.id}-${m['note_seen'] == true}'),
        initiallyExpanded: m['note_seen'] != true,
        title: const Text('구조 노트'),
        childrenPadding: const EdgeInsets.all(AppSpacing.md),
        expandedAlignment: Alignment.centerLeft,
        children: [Text(p.structureNoteKo ?? '구조 노트가 없어요.')],
      ),
      if (stage == 0)
        FilledButton(onPressed: () => _update(p, {'note_seen': true}), child: const Text('구조를 읽었어요 → 반복')),
      const SizedBox(height: AppSpacing.md),
      Center(child: ProgressDots(count: 5, filled: _patternDone(p) ? 5 : stage, current: _patternDone(p) ? null : stage)),
      const SizedBox(height: AppSpacing.md),
      if (stage >= 1)
        _section(theme, '① 반복 (대화문 원래 문장 3회)', DrillPlayer(
          key: ValueKey('s4r-${p.id}'),
          plan: List.filled(3, p.modelEn),
          gapFactor: s.settings.gapFactor,
          autoDefault: s.settings.drillAuto,
          initialDone: asInt(m['repeat']).clamp(0, 3),
          onRoundDone: (n) {
            if (n > asInt(_p(p.id)['repeat'])) _update(p, {'repeat': n});
          },
        )),
      if (stage >= 2 && p.cues.isNotEmpty) _cueSection(theme, p),
      if (stage >= 3) _transformSection(theme, p),
      if (stage >= 4) _ownSection(theme, p),
    ]);
  }

  Widget _section(ThemeData theme, String title, Widget child) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.md),
        child: AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: theme.textTheme.titleSmall),
              const SizedBox(height: AppSpacing.sm),
              child,
            ],
          ),
        ),
      );

  Widget _cueSection(ThemeData theme, DrillPattern p) {
    final cues = _orderedCues(p);
    final done = asInt(_p(p.id)['cues_done']);
    final i = _cueIndex.clamp(0, cues.length - 1);
    final cue = cues[i];
    return _section(
      theme,
      '② 대입 (${done.clamp(0, cues.length)}/${cues.length})',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('큐: ${cue.cueEn}', style: theme.textTheme.titleLarge)),
              SpeakButton(text: cue.cueEn, tooltip: '큐 듣기'),
            ],
          ),
          const Text('큐를 넣어 완성 문장을 말해 보세요.'),
          if (_cueRevealed) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(cue.answerEn, style: theme.textTheme.titleMedium),
            Text(cue.answerKo, style: theme.textTheme.bodySmall),
          ],
          const SizedBox(height: AppSpacing.sm),
          if (!_cueRevealed)
            FilledButton.tonalIcon(
              onPressed: () {
                setState(() => _cueRevealed = true);
                ref.read(ttsServiceProvider).speak(cue.answerEn);
              },
              icon: const Icon(Icons.volume_up),
              label: const Text('정답 듣기'),
            )
          else if (done < cues.length || i < cues.length - 1)
            FilledButton(
              onPressed: () async {
                final next = i + 1;
                if (next > done) await _update(p, {'cues_done': next});
                setState(() {
                  _cueIndex = next.clamp(0, cues.length - 1);
                  _cueRevealed = false;
                });
              },
              child: Text(i < cues.length - 1 ? '다음 큐' : '대입 마치기'),
            ),
        ],
      ),
    );
  }

  Widget _transformSection(ThemeData theme, DrillPattern p) {
    final done = _p(p.id)['transform'] == true;
    final steps = [
      ('긍정', p.modelEn, p.modelKo),
      ('의문문으로', p.questionEn, p.questionKo),
      ('부정문으로', p.negativeEn, p.negativeKo),
    ];
    final cur = done ? 2 : _transformStage;
    return _section(
      theme,
      '③ 변환 (긍정 → 의문 → 부정)',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var k = 0; k <= cur; k++)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(steps[k].$1),
              subtitle: Text(k < cur || done ? '${steps[k].$2}\n${steps[k].$3}' : '말해 본 뒤 [정답]을 눌러요'),
              trailing: SpeakButton(text: steps[k].$2),
            ),
          if (!done)
            FilledButton(
              onPressed: () async {
                await ref.read(ttsServiceProvider).speak(steps[cur].$2);
                if (cur < 2) {
                  setState(() => _transformStage = cur + 1);
                } else {
                  await _update(p, {'transform': true});
                }
              },
              child: Text(cur < 2 ? '정답 듣고 다음' : '정답 듣고 변환 마치기'),
            ),
        ],
      ),
    );
  }

  Widget _ownSection(ThemeData theme, DrillPattern p) {
    final recorded = _p(p.id)['own_recorded'] == true;
    return _section(
      theme,
      '④ 내 문장 녹음',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('오늘의 단어로 이 패턴 문장을 하나 만들어 말하고 녹음해요.'),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [for (final w in s.day.lexemes) Chip(label: Text(w.text))],
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _ownText,
            decoration: const InputDecoration(hintText: '(선택) 내 문장을 적어 두기'),
          ),
          const SizedBox(height: AppSpacing.md),
          RecordPanel(
            key: ValueKey('s4own-${p.id}'),
            onSaved: (t) async {
              await s.record(
                t,
                refType: SpeakingRefType.pattern,
                refId: p.id,
                textEn: _ownText.text.trim().isEmpty ? null : _ownText.text.trim(),
              );
              await _update(p, {'own_recorded': true});
              if (_tab < patterns.length - 1 && mounted && _patternDone(p)) {
                showSnack(context, '패턴 ${_tab + 1} 완료! 다음 패턴으로 넘어가요.');
                setState(() {
                  _tab++;
                  _resetTab();
                });
              }
            },
          ),
          if (recorded) const Text('녹음 완료 ✓', textAlign: TextAlign.center),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// S5 TED 리스닝 & 쉐도잉
// state: {"coverage": 0.93, "watched_ranges": [[0,95000]], "segments": {"<id>": {"mimic": 3, "shadow": 3}},
//         "recorded": 1, "self_checked": true, "manual_listen": false}

class TedShadowStep extends ConsumerStatefulWidget {
  const TedShadowStep({super.key, required this.session});
  final StepSession session;

  @override
  ConsumerState<TedShadowStep> createState() => _TedShadowStepState();
}

class _TedShadowStepState extends ConsumerState<TedShadowStep> {
  StepSession get s => widget.session;
  DayTed? get ted => s.day.ted;
  TedController? _player;
  int _tab = 0;
  int _segIndex = 0;
  double _rate = 1.0;
  String? _caption;
  late List<(int, int)> _ranges = [
    for (final r in (s.state['watched_ranges'] as List? ?? const []))
      if (r is List && r.length == 2) (asInt(r[0]), asInt(r[1])),
  ];
  int? _lastPos;
  double _savedCoverage = 0;
  Recording? _take;
  final Map<String, int> _scores = {};
  String? _recordSegId;

  Map<String, dynamic> _seg(String id) => sub(sub(s.state, 'segments'), id);

  double get _coverage =>
      ted == null ? 0 : watchedCoverage(_ranges, ted!.listenStartMs, ted!.listenEndMs);
  bool get _listenOk => _coverage >= 0.9 || s.state['manual_listen'] == true;

  @override
  void initState() {
    super.initState();
    _savedCoverage = (s.state['coverage'] as num?)?.toDouble() ?? 0;
    _caption = switch (s.settings.subtitlePref) {
      SubtitlePref.ko => 'ko',
      SubtitlePref.en => 'en',
      SubtitlePref.off => null,
      SubtitlePref.auto => switch (s.day.day.weekNo) {
          <= 8 => 'ko',
          <= 16 => 'en',
          _ => null,
        },
    };
    _progress();
  }

  void _progress() {
    final segs = ted?.segments ?? const [];
    if (segs.isEmpty) return;
    final mimic = segs.where((x) => asInt(_seg(x.id)['mimic']) >= 3).length / segs.length;
    final shadow = segs.where((x) => asInt(_seg(x.id)['shadow']) >= 3).length / segs.length;
    final rec = s.state['self_checked'] == true ? 1.0 : 0.0;
    s.setProgress(((_listenOk ? 1 : _coverage) + mimic + shadow + rec) / 4);
  }

  void _onPosition(int ms, bool playing) {
    if (!playing) {
      _lastPos = null;
      return;
    }
    final last = _lastPos;
    _lastPos = ms;
    if (last == null || ms <= last || ms - last > 3000) return;
    _ranges = mergeRanges([..._ranges, (last, ms)]);
    final c = _coverage;
    if (c - _savedCoverage >= 0.05 || (c >= 0.9 && _savedCoverage < 0.9)) {
      _savedCoverage = c;
      _saveCoverage();
    }
    if (mounted) setState(() {});
  }

  Future<void> _saveCoverage() async {
    final st = copyState(s.state)
      ..['coverage'] = double.parse(_coverage.toStringAsFixed(3))
      ..['watched_ranges'] = [for (final r in _ranges) [r.$1, r.$2]];
    s.state = st;
    _progress();
    await s.save(st);
  }

  Future<void> _bump(TedSegment seg, String key) async {
    final st = copyState(s.state);
    final m = sub(sub(st, 'segments'), seg.id);
    if (asInt(m[key]) >= 3) return;
    m[key] = asInt(m[key]) + 1;
    setState(() => s.state = st);
    _progress();
    await s.save(st);
  }

  Future<void> _setMimic(TedSegment seg, int n) async {
    final st = copyState(s.state);
    final m = sub(sub(st, 'segments'), seg.id);
    if (asInt(m['mimic']) >= n) return;
    m['mimic'] = n;
    setState(() => s.state = st);
    _progress();
    await s.save(st);
  }

  @override
  Widget build(BuildContext context) {
    final t = ted;
    if (t == null || t.segments.isEmpty) return const MissingContent(what: 'TED 분량');
    final theme = Theme.of(context);
    // 영상은 항상 같은 자리에 보인다(재생 중 숨기지 않음, PRD 2.7)
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
          child: TedVideo(
            youtubeId: t.talk.youtubeId,
            captionLanguage: _tab == 0 ? _caption : null,
            onController: (c) => setState(() => _player = c), // 재생 버튼을 켜려면 다시 그려야 한다
            onPosition: _onPosition,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.xs),
          child: Text('${t.talk.title} · ${t.talk.speaker}', style: theme.textTheme.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('①듣기')),
              ButtonSegment(value: 1, label: Text('②모방')),
              ButtonSegment(value: 2, label: Text('③쉐도잉')),
              ButtonSegment(value: 3, label: Text('④녹음')),
            ],
            selected: {_tab},
            showSelectedIcon: false,
            onSelectionChanged: (v) {
              if (v.first > 0 && !_listenOk) {
                showSnack(context, '오늘 분량을 90% 이상 들어야 넘어갈 수 있어요.');
                return;
              }
              setState(() => _tab = v.first);
            },
          ),
        ),
        Expanded(
          child: StepBody(children: switch (_tab) {
            0 => _listenTab(theme, t),
            1 => _mimicTab(theme, t),
            2 => _shadowTab(theme, t),
            _ => _recordTab(theme, t),
          }),
        ),
      ],
    );
  }

  List<Widget> _listenTab(ThemeData theme, DayTed t) => [
        Text('오늘 분량 ${formatMs(t.listenStartMs)}–${formatMs(t.listenEndMs)}', style: theme.textTheme.titleSmall),
        const SizedBox(height: AppSpacing.sm),
        AppProgressBar(value: _coverage, label: '${(_coverage * 100).round()}%'),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          children: [
            for (final (code, label) in const [('ko', '한국어 자막'), ('en', '영어 자막'), (null, '자막 끔')])
              ChoiceChip(
                label: Text(label),
                selected: _caption == code,
                onSelected: (_) => setState(() => _caption = code),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        FilledButton.icon(
          onPressed: _player == null
              ? null
              : () async {
                  try {
                    await _player!.seekTo(t.listenStartMs);
                    await _player!.play();
                  } catch (_) {
                    if (mounted) showSnack(context, '영상을 아직 불러오는 중이에요. 영상을 한 번 눌러 재생한 뒤 다시 시도해 주세요.');
                  }
                },
          icon: const Icon(Icons.play_arrow),
          label: const Text('오늘 분량 처음부터 재생'),
        ),
        if (t.talk.youtubeId == null) ...[
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton(
            onPressed: s.state['manual_listen'] == true
                ? null
                : () async {
                    final st = copyState(s.state)..['manual_listen'] = true;
                    setState(() => s.state = st);
                    _progress();
                    await s.save(st);
                  },
            child: const Text('영상을 다른 곳에서 봤어요(수동 체크)'),
          ),
        ],
        if (_listenOk) ...[
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton(onPressed: () => setState(() => _tab = 1), child: const Text('문장 모방으로')),
        ],
      ];

  Widget _segmentList(DayTed t, String key) => Column(
        children: [
          for (var i = 0; i < t.segments.length; i++)
            ListTile(
              selected: i == _segIndex,
              leading: CircleAvatar(radius: 14, child: Text('${t.segments[i].seq}')),
              title: Text(t.segments[i].hintKo),
              subtitle: Text(formatMs(t.segments[i].startMs)),
              trailing: Text('${asInt(_seg(t.segments[i].id)[key]).clamp(0, 3)}/3'),
              onTap: () => setState(() => _segIndex = i),
            ),
        ],
      );

  Future<void> _playSeg(TedSegment seg, {double rate = 1.0}) async {
    final p = _player;
    if (p == null) {
      await Future<void>.delayed(seg.length);
      return;
    }
    try {
      await p.playSegment(seg.startMs, seg.endMs, rate: rate);
    } catch (_) {
      // 플레이어가 아직 준비되지 않음(TimeoutException): 드릴이 멈추지 않도록 구간 길이만큼 기다린다
      await Future<void>.delayed(seg.length);
    }
  }

  List<Widget> _mimicTab(ThemeData theme, DayTed t) {
    final seg = t.segments[_segIndex.clamp(0, t.segments.length - 1)];
    return [
      Text('문장 ${seg.seq}: 재생 → 자동 일시정지 → 따라 말하기 × 3', style: theme.textTheme.titleSmall),
      const SizedBox(height: AppSpacing.sm),
      AppCard(
        child: DrillPlayer(
          key: ValueKey('s5m-${seg.id}'),
          plan: List.filled(3, seg.hintKo),
          showText: true,
          textBuilder: (_, hint) => Text(hint, textAlign: TextAlign.center),
          gapFactor: s.settings.gapFactor,
          autoDefault: s.settings.drillAuto,
          initialDone: asInt(_seg(seg.id)['mimic']).clamp(0, 3),
          playModel: (_) => _playSeg(seg),
          onRoundDone: (n) => _setMimic(seg, n),
          onFinished: () {
            if (_segIndex < t.segments.length - 1) setState(() => _segIndex++);
          },
        ),
      ),
      const SizedBox(height: AppSpacing.sm),
      _segmentList(t, 'mimic'),
    ];
  }

  List<Widget> _shadowTab(ThemeData theme, DayTed t) {
    final seg = t.segments[_segIndex.clamp(0, t.segments.length - 1)];
    final n = asInt(_seg(seg.id)['shadow']);
    return [
      Text('문장 ${seg.seq}: 재생하면서 동시에 따라 말하기 × 3', style: theme.textTheme.titleSmall),
      const SizedBox(height: AppSpacing.sm),
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(seg.hintKo, textAlign: TextAlign.center),
            const SizedBox(height: AppSpacing.sm),
            SegmentedButton<double>(
              segments: const [
                ButtonSegment(value: 0.75, label: Text('0.75배')),
                ButtonSegment(value: 1.0, label: Text('1.0배')),
              ],
              selected: {_rate},
              onSelectionChanged: (v) => setState(() => _rate = v.first),
            ),
            const SizedBox(height: AppSpacing.sm),
            OutlinedButton.icon(
              onPressed: () => _playSeg(seg, rate: _rate),
              icon: const Icon(Icons.repeat),
              label: const Text('A–B 반복 재생'),
            ),
            const SizedBox(height: AppSpacing.sm),
            ProgressDots(count: 3, filled: n.clamp(0, 3)),
            const SizedBox(height: AppSpacing.sm),
            FilledButton(
              onPressed: n >= 3
                  ? (_segIndex < t.segments.length - 1 ? () => setState(() => _segIndex++) : null)
                  : () => _bump(seg, 'shadow'),
              child: Text(n >= 3 ? '다음 문장' : '1회 완료 (${n + 1}/3)'),
            ),
          ],
        ),
      ),
      const SizedBox(height: AppSpacing.sm),
      _segmentList(t, 'shadow'),
    ];
  }

  List<Widget> _recordTab(ThemeData theme, DayTed t) {
    final segId = _recordSegId ?? t.segments.first.id;
    final seg = t.segments.firstWhere((x) => x.id == segId, orElse: () => t.segments.first);
    const items = [('intonation', '억양'), ('speed', '속도'), ('pronunciation', '발음')];
    return [
      Text('문장을 골라 녹음하고 원음과 번갈아 들어 보세요.', style: theme.textTheme.titleSmall),
      const SizedBox(height: AppSpacing.sm),
      DropdownButtonFormField<String>(
        initialValue: seg.id,
        isExpanded: true,
        items: [
          for (final x in t.segments)
            DropdownMenuItem(value: x.id, child: Text('${x.seq}. ${x.hintKo}', overflow: TextOverflow.ellipsis)),
        ],
        onChanged: (v) => setState(() {
          _recordSegId = v;
          _take = null;
        }),
      ),
      const SizedBox(height: AppSpacing.md),
      OutlinedButton.icon(
        onPressed: () => _playSeg(seg),
        icon: const Icon(Icons.play_circle_outline),
        label: const Text('원음 듣기'),
      ),
      const SizedBox(height: AppSpacing.md),
      RecordPanel(
        key: ValueKey('s5rec-${seg.id}'),
        onSaved: (take) async {
          final r = await s.record(take, refType: SpeakingRefType.segment, refId: seg.id);
          setState(() => _take = r);
        },
      ),
      if (_take != null || s.state['self_checked'] == true) ...[
        const SizedBox(height: AppSpacing.md),
        Text('자기 체크 (1–3점)', style: theme.textTheme.titleSmall),
        for (final (key, label) in items)
          Row(
            children: [
              SizedBox(width: 56, child: Text(label)),
              Expanded(
                child: SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 1, label: Text('1')),
                    ButtonSegment(value: 2, label: Text('2')),
                    ButtonSegment(value: 3, label: Text('3')),
                  ],
                  emptySelectionAllowed: true,
                  selected: {?_scores[key]},
                  onSelectionChanged: (v) => setState(() {
                    if (v.isNotEmpty) _scores[key] = v.first;
                  }),
                ),
              ),
            ],
          ),
        const SizedBox(height: AppSpacing.sm),
        FilledButton(
          onPressed: _take != null && _scores.length == 3
              ? () async {
                  _take = await s.rate(_take!, selfScores: Map.of(_scores));
                  final st = copyState(s.state)
                    ..['recorded'] = asInt(s.state['recorded']) + 1
                    ..['self_checked'] = true;
                  setState(() => s.state = st);
                  _progress();
                  await s.save(st);
                }
              : null,
          child: const Text('자기 체크 저장'),
        ),
        if (s.state['self_checked'] == true) const Text('자기 체크 완료 ✓', textAlign: TextAlign.center),
      ],
    ];
  }
}
