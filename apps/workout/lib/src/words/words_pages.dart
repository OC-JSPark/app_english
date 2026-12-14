import 'package:factory_ui/factory_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../common/common.dart';
import '../data/data.dart';
import '../drill/audio.dart';
import '../drill/recall.dart';
import 'quiz_runner.dart';

/// 단어장 칩 필터
enum WordFilter {
  all('전체'),
  learned('학습함'),
  unknown('모름'),
  mastered('익힘'),
  level1('단계 1'),
  level2('단계 2'),
  level3('단계 3');

  const WordFilter(this.label);
  final String label;

  bool get isLevel => this == level1 || this == level2 || this == level3;

  /// 표현(kind=expression)에는 단계(level)가 없어서 단계 칩을 보여 주지 않는다.
  static List<WordFilter> optionsFor(LexemeKind kind) =>
      kind == LexemeKind.expression ? [for (final f in values) if (!f.isLevel) f] : values;

  LexemeQuery query(LexemeKind kind, String? q) => LexemeQuery(
        kind: kind,
        q: q == null || q.isEmpty ? null : q,
        status: switch (this) {
          WordFilter.learned => LexemeStatus.learned,
          WordFilter.unknown => LexemeStatus.unknown,
          WordFilter.mastered => LexemeStatus.mastered,
          _ => null,
        },
        level: switch (this) {
          WordFilter.level1 => 1,
          WordFilter.level2 => 2,
          WordFilter.level3 => 3,
          _ => null,
        },
      );
}

/// S30 단어장 (탭 3)
class WordsPage extends ConsumerStatefulWidget {
  const WordsPage({super.key});

  @override
  ConsumerState<WordsPage> createState() => _WordsPageState();
}

class _WordsPageState extends ConsumerState<WordsPage> {
  int _tab = 0; // 0 단어, 1 표현, 2 대화문
  WordFilter _filter = WordFilter.all;
  String? _q;
  bool _searching = false;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reviewDue = ref.watch(homeProvider).value?.reviewDueCount ?? 0;
    final kind = _tab == 0 ? LexemeKind.word : LexemeKind.expression;
    // 표현 탭에서는 단계 필터가 없다 → 단계 칩을 골라 둔 채 넘어오면 '전체'로 본다
    final filter = kind == LexemeKind.expression && _filter.isLevel ? WordFilter.all : _filter;
    return Scaffold(
      appBar: AppBar(
        title: _searching
            ? TextField(
                controller: _search,
                autofocus: true,
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(hintText: '영어·한국어 검색', filled: false, border: InputBorder.none),
                onSubmitted: (v) => setState(() => _q = v.trim()),
              )
            : const Text('단어장'),
        actions: [
          IconButton(
            tooltip: _searching ? '검색 닫기' : '검색',
            icon: Icon(_searching ? Icons.close : Icons.search),
            onPressed: () => setState(() {
              _searching = !_searching;
              if (!_searching) {
                _q = null;
                _search.clear();
              }
            }),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 0, label: Text('단어')),
                ButtonSegment(value: 1, label: Text('표현')),
                ButtonSegment(value: 2, label: Text('대화문')),
              ],
              selected: {_tab},
              showSelectedIcon: false,
              onSelectionChanged: (v) => setState(() => _tab = v.first),
            ),
          ),
          if (reviewDue > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
              child: Card(
                color: Theme.of(context).colorScheme.primaryContainer,
                child: ListTile(
                  leading: const Icon(Icons.style_outlined),
                  title: Text('복습할 단어·표현 $reviewDue개'),
                  trailing: FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                    onPressed: () => context.push('/review'),
                    child: const Text('복습 시작'),
                  ),
                ),
              ),
            ),
          if (_tab < 2) ...[
            const SizedBox(height: AppSpacing.sm),
            ChipFilterBar<WordFilter>(
              key: ValueKey('word-filters-$_tab'),
              options: WordFilter.optionsFor(kind),
              selected: filter,
              labelOf: (f) => f.label,
              onSelected: (f) => setState(() => _filter = f),
            ),
            Expanded(
              child: _LexemeList(
                query: filter.query(kind, _q),
                emptyMessage: _tab == 1 ? '표현은 13주차부터 열려요.' : '조건에 맞는 단어가 없어요.',
              ),
            ),
          ] else
            const Expanded(child: _DialogueList()),
        ],
      ),
    );
  }
}

class _LexemeList extends ConsumerWidget {
  const _LexemeList({required this.query, required this.emptyMessage});
  final LexemeQuery query;
  final String emptyMessage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(lexemeListProvider(query));
    return AsyncView(
      value: async,
      onRetry: () => ref.invalidate(lexemeListProvider(query)),
      data: (page) {
        if (page.items.isEmpty) {
          return Center(child: EmptyState(title: '비어 있어요', message: emptyMessage, icon: Icons.menu_book_outlined));
        }
        return NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (n.metrics.extentAfter < 400) {
              ref.read(lexemeListProvider(query).notifier).loadMore().catchError((_) {});
            }
            return false;
          },
          child: ListView.builder(
            itemCount: page.items.length + (page.nextPage == null ? 0 : 1),
            itemBuilder: (context, i) {
              if (i >= page.items.length) {
                return const Padding(
                  padding: EdgeInsets.all(AppSpacing.md),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              return LexemeRow(item: page.items[i]);
            },
          ),
        );
      },
    );
  }
}

/// 단어 목록 행: 단어, 뜻, 단계, Leitner box 점(0–5), 듣기
class LexemeRow extends StatelessWidget {
  const LexemeRow({super.key, required this.item});
  final LexemeItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final faded = item.status == LexemeProgress.newWord;
    return Opacity(
      opacity: faded ? 0.55 : 1,
      child: ListTile(
        minTileHeight: 60,
        onTap: () => context.push('/words/${item.id}'),
        title: Text(item.text, style: theme.textTheme.titleMedium),
        subtitle: Text(
          '${item.meaningKo}${item.level == null ? '' : ' · 단계 ${item.level}'}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (item.box != null) ProgressDots(count: 5, filled: item.box!.clamp(0, 5), size: 6),
            SpeakButton(text: item.text, size: 22),
          ],
        ),
      ),
    );
  }
}

/// 대화문 탭: 완료한 Unit의 대화문(누르면 주차 상세에서 전체 듣기)
class _DialogueList extends ConsumerWidget {
  const _DialogueList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(curriculumProvider);
    return AsyncView(
      value: async,
      onRetry: () => ref.invalidate(curriculumProvider),
      data: (c) {
        final weeks = c.weeks.where((w) => w.status == ProgressStatus.done || w.status == ProgressStatus.inProgress).toList();
        if (weeks.isEmpty) {
          return const Center(
            child: EmptyState(icon: Icons.forum_outlined, title: '아직 외운 대화문이 없어요', message: 'Unit을 진행하면 여기에 쌓여요.'),
          );
        }
        return ListView(
          children: [
            for (final w in weeks)
              ListTile(
                leading: const Icon(Icons.forum_outlined),
                title: Text('Unit ${w.weekNo} · ${w.unitTitle}'),
                subtitle: Text(w.status == ProgressStatus.done ? '완료' : '진행 중'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/curriculum/week/${w.weekNo}'),
              ),
          ],
        );
      },
    );
  }
}

/// S34 단어 상세
class WordDetailPage extends ConsumerWidget {
  const WordDetailPage({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(lexemeDetailProvider(id));
    return Scaffold(
      appBar: AppBar(title: const Text('단어 상세')),
      body: AsyncView(
        value: async,
        onRetry: () => ref.invalidate(lexemeDetailProvider(id)),
        data: (d) => _body(context, ref, d),
      ),
    );
  }

  Widget _body(BuildContext context, WidgetRef ref, LexemeDetail d) {
    final theme = Theme.of(context);
    final st = d.state;
    Future<void> mark(SelfMark m) async {
      try {
        await ref.read(lexemeRepositoryProvider).mark(d.id, m);
        ref.invalidate(lexemeDetailProvider(id));
        if (context.mounted) showSnack(context, m == SelfMark.known ? '앎으로 표시했어요' : '모름으로 표시했어요');
      } catch (e) {
        if (context.mounted) showSnack(context, errorMessage(e));
      }
    }

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        Row(
          children: [
            Expanded(child: Text(d.text, style: theme.textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w700))),
            SpeakButton(text: d.text, size: 36),
          ],
        ),
        if (d.ipa != null) Text(d.ipa!, style: theme.textTheme.titleMedium),
        Text('${d.pos == null ? '' : '${d.pos} · '}${d.meaningKo}', style: theme.textTheme.titleLarge),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.xs,
          children: [
            if (d.level != null) StatusBadge(label: '단계 ${d.level}'),
            if (st?.box != null)
              StatusBadge(
                label: st!.fullyMastered ? '완전히 익힘' : 'box ${st.box}',
                tone: st.box! >= 3 ? BadgeTone.success : BadgeTone.primary,
              )
            else
              const StatusBadge(label: '아직 배우지 않음'),
            if (st?.nextReviewOn != null) StatusBadge(label: '다음 복습 ${st!.nextReviewOn}'),
          ],
        ),
        if (d.examples.isNotEmpty) ...[
          const SectionHeader(title: '예문', padding: EdgeInsets.only(top: AppSpacing.lg, bottom: AppSpacing.xs)),
          for (final e in d.examples)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(e.en),
              subtitle: Text(e.ko),
              leading: e.isPrimary ? const Icon(Icons.star, size: 20) : null,
              trailing: SpeakButton(text: e.en),
            ),
        ],
        if (d.dialogueLines.isNotEmpty) ...[
          const SectionHeader(title: '이 단어가 나오는 대화문', padding: EdgeInsets.only(top: AppSpacing.lg, bottom: AppSpacing.xs)),
          for (final l in d.dialogueLines)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${l.speaker}: ${l.textEn}'),
              subtitle: Text('Week ${l.weekNo} · ${l.seq}줄 · ${l.textKo}'),
              trailing: SpeakButton(text: l.textEn, voice: l.speaker == 'B' ? TtsVoice.b : TtsVoice.a),
            ),
        ],
        const SizedBox(height: AppSpacing.md),
        if (st != null) Text('맞힘 ${st.correctCount} · 틀림 ${st.wrongCount}', style: theme.textTheme.bodySmall),
        const SizedBox(height: AppSpacing.lg),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => mark(SelfMark.unknown),
                child: Text(st?.selfMark == SelfMark.unknown ? '모름 ✓' : '모름으로 표시'),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: FilledButton(
                onPressed: () => mark(SelfMark.known),
                child: Text(st?.selfMark == SelfMark.known ? '앎 ✓' : '앎으로 표시'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// S31 복습 퀴즈 → S32 결과
class ReviewQuizPage extends ConsumerStatefulWidget {
  const ReviewQuizPage({super.key});

  @override
  ConsumerState<ReviewQuizPage> createState() => _ReviewQuizPageState();
}

class _ReviewQuizPageState extends ConsumerState<ReviewQuizPage> {
  late Future<Quiz> _quiz = _create();
  QuizOutcome? _outcome;

  Future<Quiz> _create() => ref.read(quizRepositoryProvider).create(QuizKind.srs);

  void _done(QuizOutcome o) {
    ref.invalidate(homeProvider);
    setState(() => _outcome = o);
  }

  @override
  Widget build(BuildContext context) {
    final o = _outcome;
    return PopScope(
      canPop: o != null,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await showConfirmDialog(
          context: context,
          title: '복습을 그만할까요?',
          message: '지금까지 답한 문항은 저장돼요.',
          confirmLabel: '나가기',
        );
        if (leave && context.mounted) context.pop();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(o == null ? '복습 퀴즈' : '퀴즈 결과')),
        body: o != null
            ? QuizResultPage(
                outcome: o,
                onRetry: () => setState(() {
                  _outcome = null;
                  _quiz = _create();
                }),
              )
            : FutureBuilder<Quiz>(
                future: _quiz,
                builder: (context, snap) {
                  if (snap.hasError) {
                    return ErrorView(
                      message: errorMessage(snap.error!),
                      onRetry: () => setState(() => _quiz = _create()),
                    );
                  }
                  if (!snap.hasData) return const LoadingView(message: '복습 문항을 만드는 중…');
                  final q = snap.data!;
                  if (q.items.isEmpty) {
                    return const Center(
                      child: EmptyState(icon: Icons.celebration_outlined, title: '오늘 복습할 단어가 없어요', message: '잘하고 있어요!'),
                    );
                  }
                  return QuizRunner(quiz: q, onFinished: _done);
                },
              ),
      ),
    );
  }
}

/// S32 퀴즈 결과
class QuizResultPage extends StatelessWidget {
  const QuizResultPage({super.key, required this.outcome, required this.onRetry});
  final QuizOutcome outcome;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        QuizResultView(outcome: outcome, showPass: false),
        const SizedBox(height: AppSpacing.xl),
        if (outcome.wrong.isNotEmpty)
          OutlinedButton(onPressed: onRetry, child: const Text('복습 퀴즈 다시 풀기')),
        const SizedBox(height: AppSpacing.sm),
        FilledButton(onPressed: () => context.pop(), child: const Text('닫기')),
      ],
    );
  }
}
