// 2단계 · 회화 적용 (S6–S10, PRD 5.3 L06–L10)

import 'dart:math' as math;

import 'package:factory_ui/factory_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../common/common.dart';
import '../data/data.dart';
import '../drill/recall.dart';
import '../drill/record_panel.dart';
import '../drill/role_play.dart';
import '../drill/text_tools.dart';
import '../session/step_session.dart';
import 'step_utils.dart';

// ─────────────────────────────────────────────────────────────
// S6 대화문 롤플레이
// state: {"roles": {"B": "success", "A": "partial"}, "text_mode": "meaning"}

class RolePlayStep extends ConsumerStatefulWidget {
  const RolePlayStep({super.key, required this.session});
  final StepSession session;

  @override
  ConsumerState<RolePlayStep> createState() => _RolePlayStepState();
}

class _RolePlayStepState extends ConsumerState<RolePlayStep> {
  StepSession get s => widget.session;
  late String _role = sub(s.state, 'roles')['B'] is String ? 'A' : 'B';
  late final RoleTextMode _dayMode = _defaultMode();
  late RoleTextMode _mode = RoleTextMode.values.firstWhere(
    (m) => m.wire == s.state['text_mode'],
    orElse: () => _dayMode,
  );
  final Map<String, Recording> _takes = {};

  RoleTextMode _defaultMode() {
    if (s.day.day.completionMode) return RoleTextMode.off;
    for (final m in RoleTextMode.values) {
      if (m.wire == s.day.day.roleplayTextMode) return m;
    }
    return RoleTextMode.forDay(s.day.day.dayNo);
  }

  Map<String, dynamic> get _roles => sub(s.state, 'roles');

  @override
  void initState() {
    super.initState();
    if (_mode.index < _dayMode.index) _mode = _dayMode;
    _progress();
  }

  void _progress() => s.setProgress(_roles.values.whereType<String>().length / 2);

  Future<void> _onRecorded(RecordingTake take) async {
    final r = await s.record(
      take,
      refType: SpeakingRefType.dialogueRole,
      refId: s.day.dialogue?.id,
      meta: {'role': _role, 'text_mode': _mode.wire},
    );
    if (mounted) setState(() => _takes[_role] = r);
  }

  Future<void> _rate(String rating) async {
    final take = _takes[_role];
    if (take != null) _takes[_role] = await s.rate(take, selfRating: rating);
    final st = copyState(s.state)..['text_mode'] = _mode.wire;
    sub(st, 'roles')[_role] = rating;
    setState(() => s.state = st);
    _progress();
    await s.save(st);
  }

  @override
  Widget build(BuildContext context) {
    final d = s.day.dialogue;
    if (d == null || d.lines.isEmpty) return const MissingContent(what: '대화문');
    final theme = Theme.of(context);
    final lines = unlockedLines(d).map(lineView).toList();
    final rated = _roles[_role] as String?;
    return StepBody(children: [
      SegmentedButton<String>(
        segments: [
          ButtonSegment(
            value: 'B',
            label: const Text('1회차: 나 = B'),
            icon: _roles['B'] is String ? const Icon(Icons.check) : null,
          ),
          ButtonSegment(
            value: 'A',
            label: const Text('2회차: 나 = A'),
            icon: _roles['A'] is String ? const Icon(Icons.check) : null,
          ),
        ],
        selected: {_role},
        showSelectedIcon: false,
        onSelectionChanged: (v) => setState(() => _role = v.first),
      ),
      const SizedBox(height: AppSpacing.sm),
      Row(
        children: [
          const Text('텍스트 표시'),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Wrap(
              spacing: AppSpacing.xs,
              children: [
                for (final m in RoleTextMode.values)
                  ChoiceChip(
                    label: Text(m.label),
                    selected: _mode == m,
                    // 더 어렵게만 바꿀 수 있다. 완성 모드(Day 5)는 끔 고정.
                    onSelected: m.index < _dayMode.index ? null : (_) => setState(() => _mode = m),
                  ),
              ],
            ),
          ),
        ],
      ),
      if (_dayMode == RoleTextMode.off)
        Text('완성 모드: 텍스트 없이 롤플레이해요.', style: theme.textTheme.bodySmall),
      const SizedBox(height: AppSpacing.sm),
      Text('오늘까지 공개된 ${lines.length}줄을 사용해요. 상대 대사는 음성으로 나오고, 내 차례에는 진행 바 동안 말하세요.',
          style: theme.textTheme.bodySmall),
      const SizedBox(height: AppSpacing.sm),
      RolePlayPlayer(
        key: ValueKey('rp-$_role-${_mode.wire}'),
        lines: lines,
        myRole: _role,
        textMode: _mode,
        gapFactor: s.settings.gapFactor,
        roleNames: roleNames(d),
        onRecorded: _onRecorded,
      ),
      if (_takes[_role] != null || rated != null) ...[
        const SizedBox(height: AppSpacing.md),
        Text('자기 판정', style: theme.textTheme.titleSmall),
        const SizedBox(height: AppSpacing.sm),
        SelfRatingBar<String>(options: Ratings.roleplay, selected: rated, onSelected: _rate),
        if (rated != null && _role == 'B' && _roles['A'] is! String) ...[
          const SizedBox(height: AppSpacing.sm),
          FilledButton(onPressed: () => setState(() => _role = 'A'), child: const Text('역할 바꿔서 2회차')),
        ],
      ],
    ]);
  }
}

// ─────────────────────────────────────────────────────────────
// S7 내 말로 재구성
// state: {"best_duration_ms": 48000, "outline": "..."}

class RetellStep extends ConsumerStatefulWidget {
  const RetellStep({super.key, required this.session});
  final StepSession session;

  @override
  ConsumerState<RetellStep> createState() => _RetellStepState();
}

class _RetellStepState extends ConsumerState<RetellStep> {
  StepSession get s => widget.session;
  late final _outline = TextEditingController(text: s.state['outline'] as String? ?? '');

  @override
  void initState() {
    super.initState();
    s.setProgress(asInt(s.state['best_duration_ms']) >= 30000 ? 1 : 0);
  }

  @override
  void dispose() {
    _outline.dispose();
    super.dispose();
  }

  Future<void> _saved(RecordingTake take) async {
    await s.record(take, refType: SpeakingRefType.none);
    final best = math.max(asInt(s.state['best_duration_ms']), take.duration.inMilliseconds);
    final st = copyState(s.state)
      ..['best_duration_ms'] = best
      ..['outline'] = _outline.text;
    setState(() => s.state = st);
    s.setProgress(best >= 30000 ? 1 : best / 30000);
    await s.save(st);
  }

  @override
  Widget build(BuildContext context) {
    final p = s.day.prompts;
    final theme = Theme.of(context);
    final best = asInt(s.state['best_duration_ms']);
    return StepBody(children: [
      Text('오늘 TED 분량을 내 말로 다시 말해 보세요.', style: theme.textTheme.titleMedium),
      const SizedBox(height: AppSpacing.sm),
      Wrap(
        spacing: AppSpacing.xs,
        runSpacing: AppSpacing.xs,
        children: [for (final k in p?.retellKeywords ?? const <String>[]) Chip(label: Text(k))],
      ),
      if (p?.retellGuideKo != null) ...[
        const SizedBox(height: AppSpacing.sm),
        InfoBanner(title: '가이드 질문', body: p!.retellGuideKo!, icon: Icons.help_outline),
      ],
      const SizedBox(height: AppSpacing.sm),
      TextField(
        controller: _outline,
        maxLines: 3,
        decoration: const InputDecoration(hintText: '(선택) 말할 순서를 간단히 메모'),
      ),
      const SizedBox(height: AppSpacing.lg),
      Center(
        child: TimedRecorder(
          prepare: const Duration(seconds: 30),
          maxDuration: const Duration(minutes: 3),
          minDuration: const Duration(seconds: 5),
          startLabel: '준비 30초 시작',
          onSaved: _saved,
        ),
      ),
      const SizedBox(height: AppSpacing.md),
      Text(
        best >= 30000
            ? '30초 이상 녹음 완료 ✓ (최고 ${best ~/ 1000}초)'
            : '30초 이상 말해야 완료돼요${best > 0 ? ' (지금 최고 ${best ~/ 1000}초)' : ''}',
        textAlign: TextAlign.center,
      ),
    ]);
  }
}

// ─────────────────────────────────────────────────────────────
// S8 오늘의 단어로 5문장 말하기
// state: {"lexeme_ids": [..5]}

class FiveSentencesStep extends ConsumerStatefulWidget {
  const FiveSentencesStep({super.key, required this.session});
  final StepSession session;

  @override
  ConsumerState<FiveSentencesStep> createState() => _FiveSentencesStepState();
}

class _FiveSentencesStepState extends ConsumerState<FiveSentencesStep> {
  StepSession get s => widget.session;
  String? _selected;
  RecordingTake? _take;
  final _text = TextEditingController();
  bool _saving = false;

  List<String> get _used => [for (final x in (s.state['lexeme_ids'] as List? ?? const [])) '$x'];

  @override
  void initState() {
    super.initState();
    s.setProgress(_used.length / 5);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final id = _selected;
    final take = _take;
    if (id == null || take == null) return;
    setState(() => _saving = true);
    await s.record(
      take,
      refType: SpeakingRefType.lexeme,
      refId: id,
      textEn: _text.text.trim().isEmpty ? null : _text.text.trim(),
    );
    final st = copyState(s.state)..['lexeme_ids'] = [..._used, id];
    s.state = st;
    s.setProgress(math.min(1, (_used.length) / 5));
    await s.save(st);
    if (!mounted) return;
    setState(() {
      _saving = false;
      _selected = null;
      _take = null;
      _text.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final words = s.day.lexemes;
    if (words.isEmpty) return const MissingContent(what: '오늘의 단어');
    final theme = Theme.of(context);
    final used = _used.toSet();
    return StepBody(children: [
      Row(
        children: [
          Text('진행 ${used.length.clamp(0, 5)}/5', style: theme.textTheme.titleMedium),
          const SizedBox(width: AppSpacing.sm),
          ProgressDots(count: 5, filled: used.length.clamp(0, 5)),
        ],
      ),
      const SizedBox(height: AppSpacing.sm),
      const Text('단어 칩 하나를 고르고, 그 단어로 문장을 말하며 녹음하세요. 이미 쓴 단어는 다시 고를 수 없어요.'),
      const SizedBox(height: AppSpacing.sm),
      Wrap(
        spacing: AppSpacing.xs,
        runSpacing: AppSpacing.xs,
        children: [
          for (final w in words)
            ChoiceChip(
              avatar: used.contains(w.id) ? const Icon(Icons.check, size: 16) : null,
              label: Text(w.text),
              selected: _selected == w.id,
              onSelected: used.contains(w.id) || _saving
                  ? null
                  : (_) => setState(() {
                        _selected = w.id;
                        _take = null;
                      }),
            ),
        ],
      ),
      const SizedBox(height: AppSpacing.md),
      if (_selected != null) ...[
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${words.firstWhere((w) => w.id == _selected).text} · ${words.firstWhere((w) => w.id == _selected).meaningKo}',
                style: theme.textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.md),
              RecordPanel(
                key: ValueKey('s8-$_selected'),
                minDuration: const Duration(seconds: 2),
                maxDuration: const Duration(seconds: 60),
                onSaved: (t) async => setState(() => _take = t),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _text,
                decoration: const InputDecoration(hintText: '(선택) 말한 문장 적기'),
              ),
              const SizedBox(height: AppSpacing.sm),
              FilledButton(
                onPressed: _take != null && !_saving ? _save : null,
                child: const Text('저장'),
              ),
            ],
          ),
        ),
      ],
      if (used.length >= 5) const Text('5문장 완료 ✓', textAlign: TextAlign.center),
    ]);
  }
}

// ─────────────────────────────────────────────────────────────
// S9 즉흥 말하기
// state: {"attempts": 2, "best_duration_ms": 58000, "primary_id": "<recording id>",
//         "takes": [{"id", "duration_ms"}]}

class ImpromptuStep extends ConsumerStatefulWidget {
  const ImpromptuStep({super.key, required this.session});
  final StepSession session;

  @override
  ConsumerState<ImpromptuStep> createState() => _ImpromptuStepState();
}

class _ImpromptuStepState extends ConsumerState<ImpromptuStep> {
  StepSession get s => widget.session;
  int get _attempts => asInt(s.state['attempts']);
  List<Map<String, dynamic>> get _takes => [
        for (final t in (s.state['takes'] as List? ?? const []))
          if (t is Map) {for (final e in t.entries) '${e.key}': e.value},
      ];

  @override
  void initState() {
    super.initState();
    _progress();
  }

  void _progress() => s.setProgress(math.min(1, asInt(s.state['best_duration_ms']) / 45000));

  Future<void> _saved(RecordingTake take) async {
    final attempt = _attempts + 1;
    await s.record(take, refType: SpeakingRefType.none, meta: {'attempt': attempt});
    final ms = take.duration.inMilliseconds;
    final best = math.max(asInt(s.state['best_duration_ms']), ms);
    final st = copyState(s.state)
      ..['attempts'] = attempt
      ..['best_duration_ms'] = best
      ..['takes'] = [..._takes, {'id': take.id, 'duration_ms': ms}];
    if (ms >= best) st['primary_id'] = take.id;
    setState(() => s.state = st);
    _progress();
    await s.save(st);
  }

  Future<void> _setPrimary(String id) async {
    final st = copyState(s.state)..['primary_id'] = id;
    setState(() => s.state = st);
    await s.save(st);
  }

  @override
  Widget build(BuildContext context) {
    final p = s.day.prompts;
    final theme = Theme.of(context);
    final refs = <String>{
      for (final pt in s.day.patterns) pt.templateEn,
      for (final w in s.day.lexemes) w.text,
    };
    final best = asInt(s.state['best_duration_ms']);
    return StepBody(children: [
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('즉흥 주제', style: theme.textTheme.labelLarge),
            const SizedBox(height: AppSpacing.xs),
            Text(p?.impromptuTopicEn ?? '주제 준비 중', style: theme.textTheme.titleMedium),
            if (p?.impromptuTopicKo != null) Text(p!.impromptuTopicKo!),
          ],
        ),
      ),
      const SizedBox(height: AppSpacing.sm),
      Text('참고 표현', style: theme.textTheme.labelLarge),
      Wrap(
        spacing: AppSpacing.xs,
        runSpacing: AppSpacing.xs,
        children: [for (final r in refs) Chip(label: Text(r))],
      ),
      const SizedBox(height: AppSpacing.lg),
      if (_attempts < 3)
        Center(
          child: TimedRecorder(
            key: ValueKey('s9-$_attempts'),
            prepare: const Duration(seconds: 15),
            maxDuration: const Duration(seconds: 60),
            minDuration: const Duration(seconds: 5),
            startLabel: _attempts == 0 ? '시작 (준비 15초 → 녹음 60초)' : '한 번 더 도전 (${_attempts + 1}/3)',
            onSaved: _saved,
          ),
        )
      else
        const Text('최대 3회까지 도전했어요.', textAlign: TextAlign.center),
      const SizedBox(height: AppSpacing.md),
      Text(
        best >= 45000 ? '45초 이상 녹음 완료 ✓' : '45초 이상 말해야 완료돼요${best > 0 ? ' (지금 최고 ${best ~/ 1000}초)' : ''}',
        textAlign: TextAlign.center,
      ),
      if (_takes.isNotEmpty) ...[
        const SizedBox(height: AppSpacing.md),
        Text('대표 녹음', style: theme.textTheme.titleSmall),
        RadioGroup<String>(
          groupValue: s.state['primary_id'] as String?,
          onChanged: (v) => v == null ? null : _setPrimary(v),
          child: Column(
            children: [
              for (var i = 0; i < _takes.length; i++)
                RadioListTile<String>(
                  value: '${_takes[i]['id']}',
                  title: Text('${i + 1}회차 · ${asInt(_takes[i]['duration_ms']) ~/ 1000}초'),
                ),
            ],
          ),
        ),
      ],
    ]);
  }
}

// ─────────────────────────────────────────────────────────────
// S10 짧은 글쓰기 + 낭독 녹음
// state: {"saved": true, "sentence_count": 4, "used_count": 3, "read_aloud": true}

class WritingStep extends ConsumerStatefulWidget {
  const WritingStep({super.key, required this.session});
  final StepSession session;

  @override
  ConsumerState<WritingStep> createState() => _WritingStepState();
}

class _WritingStepState extends ConsumerState<WritingStep> {
  StepSession get s => widget.session;
  late final _body = TextEditingController(text: s.state['body_en'] as String? ?? '');
  late final _unknown = TextEditingController(text: s.state['unknown_notes'] as String? ?? '');
  late final _ted = TextEditingController(text: s.state['ted_notes'] as String? ?? '');
  bool _saving = false;
  late String? _savedBody = s.state['saved'] == true ? _body.text : null;

  @override
  void initState() {
    super.initState();
    _progress();
  }

  @override
  void dispose() {
    _body.dispose();
    _unknown.dispose();
    _ted.dispose();
    super.dispose();
  }

  int get _sentences => countSentences(_body.text);
  Set<String> get _usedWords => usedLexemes(_body.text, s.day.lexemes.map((w) => w.text));
  bool get _enough => _sentences >= 3 && _usedWords.length >= 3;

  void _progress() {
    final st = s.state;
    s.setProgress(st['read_aloud'] == true ? 1 : (st['saved'] == true && _enough ? 0.6 : 0.2 * math.min(3, _sentences) / 3));
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final res = await ref.read(dayRepositoryProvider).saveJournal(
            s.dayCode,
            JournalInput(
              bodyEn: _body.text.trim(),
              unknownNotes: _unknown.text.trim().isEmpty ? null : _unknown.text.trim(),
              tedNotes: _ted.text.trim().isEmpty ? null : _ted.text.trim(),
            ),
          );
      final st = copyState(s.state)
        ..['saved'] = true
        ..['body_en'] = _body.text.trim()
        ..['unknown_notes'] = _unknown.text.trim()
        ..['ted_notes'] = _ted.text.trim()
        ..['sentence_count'] = res.sentenceCount
        ..['used_count'] = res.usedLexemeIds.length;
      _savedBody = _body.text;
      await s.save(st);
      if (mounted) showSnack(context, '저장했어요. 이제 소리 내 읽고 녹음해요.');
    } catch (e) {
      if (mounted) showSnack(context, '저장 실패, 다시 시도해 주세요. (${errorMessage(e)})');
    } finally {
      if (mounted) setState(() => _saving = false);
      _progress();
    }
  }

  Future<void> _readAloud(RecordingTake take) async {
    await s.record(take, refType: SpeakingRefType.none, textEn: _body.text.trim(), meta: {'kind': 'read_aloud'});
    final st = copyState(s.state)..['read_aloud'] = true;
    setState(() => s.state = st);
    _progress();
    await s.save(st);
  }

  @override
  Widget build(BuildContext context) {
    final p = s.day.prompts;
    final theme = Theme.of(context);
    final used = _usedWords;
    final saved = s.state['saved'] == true && _savedBody == _body.text;
    return StepBody(children: [
      if (p?.writingPromptKo != null)
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('글쓰기 주제', style: theme.textTheme.labelLarge),
              Text(p!.writingPromptKo!, style: theme.textTheme.titleMedium),
              if (p.writingPromptEn != null) Text(p.writingPromptEn!),
            ],
          ),
        ),
      const SizedBox(height: AppSpacing.md),
      TextField(
        key: const ValueKey('writing-body'),
        controller: _body,
        minLines: 5,
        maxLines: 10,
        keyboardType: TextInputType.multiline,
        decoration: const InputDecoration(hintText: '오늘의 단어로 3–5문장을 영어로 써 보세요.'),
        onChanged: (_) => setState(_progress),
      ),
      const SizedBox(height: AppSpacing.sm),
      Wrap(
        spacing: AppSpacing.sm,
        children: [
          StatusBadge(
            label: '문장 $_sentences/3+',
            tone: _sentences >= 3 ? BadgeTone.success : BadgeTone.neutral,
          ),
          StatusBadge(
            label: '오늘의 단어 ${used.length}/3+ 사용',
            tone: used.length >= 3 ? BadgeTone.success : BadgeTone.neutral,
          ),
        ],
      ),
      const SizedBox(height: AppSpacing.sm),
      Wrap(
        spacing: AppSpacing.xs,
        runSpacing: AppSpacing.xs,
        children: [
          for (final w in s.day.lexemes)
            Chip(
              label: Text(w.text),
              backgroundColor: used.contains(w.text) ? theme.colorScheme.primaryContainer : null,
              avatar: used.contains(w.text) ? const Icon(Icons.check, size: 16) : null,
            ),
        ],
      ),
      const SizedBox(height: AppSpacing.md),
      TextField(
        controller: _unknown,
        maxLines: 2,
        decoration: const InputDecoration(labelText: '모르는 단어·표현 메모 (선택)'),
      ),
      const SizedBox(height: AppSpacing.sm),
      TextField(
        controller: _ted,
        maxLines: 2,
        decoration: const InputDecoration(labelText: 'TED 메모 (선택)'),
      ),
      const SizedBox(height: AppSpacing.md),
      FilledButton(
        onPressed: _body.text.trim().isEmpty || _saving ? null : _save,
        child: Text(s.state['saved'] == true ? '다시 저장(덮어쓰기)' : '저장'),
      ),
      if (saved && _enough) ...[
        const SizedBox(height: AppSpacing.lg),
        Text('낭독 녹음', style: theme.textTheme.titleMedium),
        const SizedBox(height: AppSpacing.sm),
        AppCard(child: Text(_body.text, style: theme.textTheme.bodyLarge)),
        const SizedBox(height: AppSpacing.md),
        RecordPanel(minDuration: const Duration(seconds: 3), onSaved: _readAloud),
        if (s.state['read_aloud'] == true) const Text('낭독 녹음 완료 ✓', textAlign: TextAlign.center),
      ] else if (saved)
        const Padding(
          padding: EdgeInsets.only(top: AppSpacing.sm),
          child: Text('문장 3개 이상, 오늘의 단어 3개 이상을 쓰면 낭독 녹음이 열려요.', textAlign: TextAlign.center),
        ),
    ]);
  }
}
