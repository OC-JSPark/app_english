import 'dart:async';

import 'package:factory_data/factory_data.dart';
import 'package:factory_ui/factory_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../common/common.dart';
import '../data/data.dart';
import '../drill/audio.dart';
import '../drill/record_panel.dart';
import 'step_meta.dart';

/// 스텝 화면 하나의 진행 상태와 저장 기능.
///
/// - [state]: 서버에 보내는 스텝 state JSON(PRD 6.1). 화면은 [save]로 바꾼다.
/// - [completed]: 서버 완료 판정. true면 하단 CTA [다음 스텝]이 켜진다.
/// - 체류 시간은 앱이 앞에 있을 때만 재고, 저장할 때 늘어난 초만큼 보낸다.
class StepSession extends ChangeNotifier {
  StepSession({
    required this.day,
    required this.step,
    required this.settings,
    required this._repo,
    required this._recordings,
    required this.userId,
  })  : state = Map<String, dynamic>.of(day.step(step)?.state ?? const {}),
        completed = day.step(step)?.isCompleted ?? false {
    _watch.start();
    _lifecycle = AppLifecycleListener(
      onResume: _watch.start,
      onInactive: _watch.stop,
      onHide: _watch.stop,
      onPause: _watch.stop,
    );
  }

  final DayContent day;
  final StepKey step;
  final WorkoutSettings settings;
  final String userId;
  final DayRepository _repo;
  final RecordingSync _recordings;
  final Stopwatch _watch = Stopwatch();
  late final AppLifecycleListener _lifecycle;

  Map<String, dynamic> state;
  bool completed;
  bool saving = false;
  String? lastError;

  /// 스텝 안 진행률(0–1). 상단 진행 바에 쓴다.
  double progress = 0;

  String get dayCode => day.day.code;

  void setProgress(double v) {
    if ((v - progress).abs() < 0.001) return;
    progress = v;
    notifyListeners();
  }

  int _takeActiveSec() {
    final sec = _watch.elapsed.inSeconds;
    if (sec > 0) {
      final running = _watch.isRunning;
      _watch.reset();
      if (running) _watch.start();
    }
    return sec;
  }

  /// state를 저장하고 서버 완료 판정을 받는다. 실패하면 false(화면은 스낵바로 알린다).
  Future<bool> save(Map<String, dynamic> newState) async {
    state = newState;
    saving = true;
    notifyListeners();
    try {
      final res = await _repo.saveStep(
        dayCode,
        step,
        state: newState,
        activeSecDelta: _takeActiveSec(),
      );
      completed = completed || res.completed;
      lastError = null;
      return true;
    } catch (e) {
      lastError = errorMessage(e);
      return false;
    } finally {
      saving = false;
      notifyListeners();
    }
  }

  /// 녹음 메타데이터 저장(로컬 + 서버). 스텝 저장 전에 부른다(서버가 녹음으로 완료 판정).
  Future<Recording> record(
    RecordingTake take, {
    SpeakingRefType? refType,
    String? refId,
    Map<String, dynamic>? meta,
    String? selfRating,
    Map<String, int>? selfScores,
    String? textEn,
  }) async {
    final r = Recording(
      id: take.id,
      userId: userId,
      step: step,
      refType: refType,
      refId: refId,
      meta: meta,
      dayCode: dayCode,
      weekNo: day.day.weekNo,
      filePath: take.path,
      durationMs: take.duration.inMilliseconds,
      selfRating: selfRating,
      selfScores: selfScores,
      textEn: textEn,
      createdAt: DateTime.now(),
    );
    await _recordings.record(r);
    return r;
  }

  /// 녹음에 자기 판정을 붙인다(같은 id로 다시 보냄)
  Future<Recording> rate(Recording r, {String? selfRating, Map<String, int>? selfScores, String? textEn}) async {
    final updated = r.copyWith(selfRating: selfRating, selfScores: selfScores, textEn: textEn);
    await _recordings.record(updated);
    return updated;
  }

  /// 회상 판정 저장
  Future<void> saveRecall(List<RecallItem> items) => _repo.saveRecall(dayCode, items);

  /// 화면을 떠날 때 남은 체류 시간을 보낸다
  Future<void> flush() async {
    final sec = _takeActiveSec();
    if (sec < 3) return;
    try {
      await _repo.saveStep(dayCode, step, state: state, activeSecDelta: sec);
    } catch (_) {}
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }
}

/// 스텝 화면 공통 틀(PRD 5.0): 상단 뒤로·"1단계 · S3 …"·스텝 안 진행 바 / 본문 / 하단 고정 CTA.
class StepScaffold extends ConsumerStatefulWidget {
  const StepScaffold({
    super.key,
    required this.dayCode,
    required this.step,
    required this.builder,
  });

  final String dayCode;
  final StepKey step;
  final Widget Function(BuildContext context, StepSession session) builder;

  @override
  ConsumerState<StepScaffold> createState() => _StepScaffoldState();
}

class _StepScaffoldState extends ConsumerState<StepScaffold> {
  StepSession? _session;
  bool _finishing = false;

  /// 스텝 화면은 처음엔 AsyncView 안에서, 세션이 생긴 다음 프레임부터는 body에 바로 그려진다.
  /// 트리 위치가 바뀌어도 State(예: S14에서 막 만든 퀴즈, 플레이어)가 새로 만들어지지 않도록 GlobalKey로 옮긴다.
  /// (예전엔 첫 프레임 직후 [시작]을 누르면 만든 퀴즈가 사라지고, initState 부수효과가 두 번 실행됐다)
  final _stepKey = GlobalKey(debugLabel: 'step-body');
  late final TtsService _tts = ref.read(ttsServiceProvider);

  @override
  void initState() {
    super.initState();
    _tts;
  }

  @override
  void dispose() {
    final s = _session;
    if (s != null) {
      unawaited(s.flush());
      s.dispose();
    }
    unawaited(_tts.stop());
    super.dispose();
  }

  StepSession _ensure(DayContent day, WorkoutSettings settings) {
    if (_session == null) unawaited(_tts.setRate(settings.ttsRate));
    return _session ??= StepSession(
      day: day,
      step: widget.step,
      settings: settings,
      repo: ref.read(dayRepositoryProvider),
      recordings: ref.read(recordingSyncProvider),
      userId: ref.read(authControllerProvider).value?.id ?? '',
    )..addListener(_onSession);
  }

  void _onSession() {
    final err = _session?.lastError;
    if (err != null && mounted) {
      showSnack(context, '저장하지 못했어요. 다시 시도해 주세요. ($err)');
      _session!.lastError = null;
    }
  }

  Future<void> _next() async {
    final code = widget.dayCode;
    ref.invalidate(homeProvider);
    final next = widget.step.next;
    if (next != null) {
      ref.invalidate(dayContentProvider(code));
      context.pushReplacement('/day/$code/step/${next.wire}');
      return;
    }
    // 마지막 스텝(S14) → Day 완료 → L15
    setState(() => _finishing = true);
    try {
      final result = await ref.read(dayRepositoryProvider).complete(code);
      // 완료 **뒤에** 홈도 다시 불러온다(위의 무효화는 완료 전 값이라, 그대로 두면 홈이 '오늘 학습했나요?'로 남았다)
      ref.invalidate(homeProvider);
      ref.invalidate(dayContentProvider(code));
      ref.invalidate(curriculumProvider);
      ref.invalidate(statsProvider);
      ref.invalidate(historyProvider);
      if (!mounted) return;
      context.pushReplacement('/day/$code/done', extra: result);
    } catch (e) {
      if (mounted) showSnack(context, errorMessage(e));
    } finally {
      if (mounted) setState(() => _finishing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dayAsync = ref.watch(dayContentProvider(widget.dayCode));
    final settingsAsync = ref.watch(workoutSettingsProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.step.fullTitle, style: theme.textTheme.titleMedium),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(8),
          child: _session == null
              ? const SizedBox(height: 8)
              : ListenableBuilder(
                  listenable: _session!,
                  builder: (_, _) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                    child: AppProgressBar(value: _session!.completed ? 1 : _session!.progress, height: 4),
                  ),
                ),
        ),
      ),
      body: _session != null
          ? KeyedSubtree(key: _stepKey, child: widget.builder(context, _session!))
          : AsyncView(
              value: dayAsync,
              onRetry: () => ref.invalidate(dayContentProvider(widget.dayCode)),
              data: (day) {
                if (isStepLocked(day, widget.step)) {
                  return const Center(
                    child: EmptyState(
                      icon: Icons.lock_outline,
                      title: '아직 열리지 않은 스텝이에요',
                      message: '앞 스텝을 먼저 끝내 주세요.',
                    ),
                  );
                }
                return AsyncView(
                  value: settingsAsync,
                  onRetry: () => ref.invalidate(workoutSettingsProvider),
                  data: (settings) {
                    final s = _ensure(day, settings);
                    // 첫 프레임 뒤 AppBar 진행 바를 붙이기 위해 다시 그린다.
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) setState(() {});
                    });
                    return KeyedSubtree(key: _stepKey, child: widget.builder(context, s));
                  },
                );
              },
            ),
      bottomNavigationBar: _session == null
          ? null
          : ListenableBuilder(
              listenable: _session!,
              builder: (context, _) {
                final s = _session!;
                final isLast = widget.step.next == null;
                return BottomCtaBar(
                  secondary: s.completed
                      ? null
                      : Text(
                          '완료 조건을 채우면 다음 스텝이 열려요',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall,
                        ),
                  child: FilledButton(
                    key: const ValueKey('next-step'),
                    onPressed: s.completed && !_finishing && !s.saving ? _next : null,
                    child: _finishing
                        ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(isLast ? '세션 마치기' : '다음 스텝'),
                  ),
                );
              },
            ),
    );
  }
}

/// 스텝 본문 공통 스크롤 영역
class StepBody extends StatelessWidget {
  const StepBody({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.xl),
        children: children,
      );
}

/// 카드 n/N 머리 + 이전/다음 넘기기
class CardPager extends StatelessWidget {
  const CardPager({
    super.key,
    required this.index,
    required this.count,
    required this.onChanged,
    this.canNext = true,
    this.label,
  });

  final int index;
  final int count;
  final ValueChanged<int> onChanged;
  final bool canNext;
  final String? label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton(
          tooltip: '이전',
          onPressed: index > 0 ? () => onChanged(index - 1) : null,
          icon: const Icon(Icons.chevron_left),
        ),
        Expanded(
          child: Text(
            '${label ?? '카드'} ${index + 1} / $count',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
        IconButton(
          tooltip: '다음',
          onPressed: index < count - 1 && canNext ? () => onChanged(index + 1) : null,
          icon: const Icon(Icons.chevron_right),
        ),
      ],
    );
  }
}

/// 상단 배너(접을 수 있음)
class InfoBanner extends StatefulWidget {
  const InfoBanner({super.key, required this.title, required this.body, this.initiallyOpen = true, this.icon});
  final String title;
  final String body;
  final bool initiallyOpen;
  final IconData? icon;

  @override
  State<InfoBanner> createState() => _InfoBannerState();
}

class _InfoBannerState extends State<InfoBanner> {
  late bool _open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.secondaryContainer,
      child: InkWell(
        onTap: () => setState(() => _open = !_open),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(widget.icon ?? Icons.lightbulb_outline, size: 20),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(child: Text(widget.title, style: theme.textTheme.titleSmall)),
                  Icon(_open ? Icons.expand_less : Icons.expand_more),
                ],
              ),
              if (_open) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(widget.body),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 비어 있는 콘텐츠 안내(시드가 없을 때)
class MissingContent extends StatelessWidget {
  const MissingContent({super.key, this.what = '오늘 콘텐츠'});
  final String what;

  @override
  Widget build(BuildContext context) => Center(
        child: EmptyState(
          icon: Icons.hourglass_empty,
          title: '$what 준비 중',
          message: '콘텐츠가 아직 준비되지 않았어요.',
        ),
      );
}
