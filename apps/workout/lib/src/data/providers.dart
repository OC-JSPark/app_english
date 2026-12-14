import 'package:factory_core/factory_core.dart';
import 'package:factory_data/factory_data.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'models/assessment.dart';
import 'models/curriculum.dart';
import 'models/day_content.dart';
import 'models/history.dart';
import 'models/home.dart';
import 'models/lexeme.dart';
import 'models/quiz.dart';
import 'models/settings.dart';
import 'models/stats.dart';
import 'recordings/recording_store.dart';
import 'recordings/recording_sync.dart';
import 'repositories/workout_repositories.dart';

// ── Repository ─────────────────────────────────────────────
// 모두 factory_data의 apiClientProvider(= dataDioProvider: 토큰 자동 첨부·401 refresh)를 쓴다.

final workoutSettingsRepositoryProvider = Provider<WorkoutSettingsRepository>(
  (ref) => WorkoutSettingsRepository(ref.watch(apiClientProvider)),
);

final homeRepositoryProvider = Provider<HomeRepository>(
  (ref) => HomeRepository(ref.watch(apiClientProvider)),
);

final curriculumRepositoryProvider = Provider<CurriculumRepository>(
  (ref) => CurriculumRepository(ref.watch(apiClientProvider)),
);

final dayRepositoryProvider = Provider<DayRepository>(
  (ref) => DayRepository(ref.watch(apiClientProvider)),
);

final quizRepositoryProvider = Provider<QuizRepository>(
  (ref) => QuizRepository(ref.watch(apiClientProvider)),
);

final weeklyCheckRepositoryProvider = Provider<WeeklyCheckRepository>(
  (ref) => WeeklyCheckRepository(ref.watch(apiClientProvider)),
);

final assessmentRepositoryProvider = Provider<AssessmentRepository>(
  (ref) => AssessmentRepository(ref.watch(apiClientProvider)),
);

final lexemeRepositoryProvider = Provider<LexemeRepository>(
  (ref) => LexemeRepository(ref.watch(apiClientProvider)),
);

final statsRepositoryProvider = Provider<StatsRepository>(
  (ref) => StatsRepository(ref.watch(apiClientProvider)),
);

// ── 녹음 ───────────────────────────────────────────────────

/// 녹음 메타데이터 로컬 저장소. 기본은 메모리 구현이고,
/// **화면 담당이 drift 구현으로 main()에서 override 한다** ([RecordingStore] 주석 참고).
final recordingStoreProvider = Provider<RecordingStore>((ref) => InMemoryRecordingStore());

final recordingSyncProvider = Provider<RecordingSync>(
  (ref) => RecordingSync(
    store: ref.watch(recordingStoreProvider),
    days: ref.watch(dayRepositoryProvider),
  ),
);

// ── 화면용 데이터 ──────────────────────────────────────────
// 로그인한 사용자가 바뀌면(로그아웃·다른 계정) 다시 불러오도록 사용자 id를 watch 한다.
// 쓰기 뒤 화면을 새로 고치려면 ref.invalidate(homeProvider) 처럼 무효화한다.

// 로그인 상태 복원이 끝날 때까지 기다린 뒤, 로그아웃 상태(null)면 서버에 요청하지 않고 UnauthorizedFailure로 끝낸다.
// (예전에는 로그아웃·계정 삭제 직후에도 토큰 없이 요청해 401이 반복됐다. 라우터가 설정을 listen 하므로 특히 설정이.)
// 사용자 id를 watch 하므로 로그인 사용자가 바뀌면 다시 불러온다.
// 저장소(repository)는 await 전에 watch 한다(비동기 틈 뒤의 ref.watch를 피하려고).
Future<String> _requireUserId(Ref ref) async {
  final id = await ref.watch(authControllerProvider.selectAsync((u) => u?.id));
  if (id == null) throw const UnauthorizedFailure();
  return id;
}

/// 학습 설정. `ref.read(workoutSettingsProvider.notifier).save(s.copyWith(...))`로 저장.
final workoutSettingsProvider = AsyncNotifierProvider<WorkoutSettingsController, WorkoutSettings>(
  WorkoutSettingsController.new,
);

class WorkoutSettingsController extends AsyncNotifier<WorkoutSettings> {
  @override
  Future<WorkoutSettings> build() async {
    final repo = ref.watch(workoutSettingsRepositoryProvider);
    await _requireUserId(ref);
    return repo.fetch();
  }

  /// 서버에 저장하고 상태를 서버 값으로 바꾼다. 실패하면 AppFailure를 던지고 상태는 그대로.
  Future<WorkoutSettings> save(WorkoutSettings settings) async {
    final saved = await ref.read(workoutSettingsRepositoryProvider).save(settings);
    if (ref.mounted) state = AsyncData(saved);
    return saved;
  }
}

final homeProvider = FutureProvider.autoDispose<HomeSummary>((ref) async {
  final repo = ref.watch(homeRepositoryProvider);
  await _requireUserId(ref);
  return repo.fetch();
});

final curriculumProvider = FutureProvider.autoDispose<Curriculum>((ref) async {
  final repo = ref.watch(curriculumRepositoryProvider);
  await _requireUserId(ref);
  return repo.fetchCurriculum();
});

/// 주차 상세. `ref.watch(weekDetailProvider(1))`
final weekDetailProvider = FutureProvider.autoDispose.family<WeekDetail, int>((ref, weekNo) async {
  final repo = ref.watch(curriculumRepositoryProvider);
  await _requireUserId(ref);
  return repo.fetchWeek(weekNo);
});

/// 하루 콘텐츠 + 스텝 진행. `ref.watch(dayContentProvider('W01D1'))`
final dayContentProvider = FutureProvider.autoDispose.family<DayContent, String>((ref, code) async {
  final repo = ref.watch(dayRepositoryProvider);
  await _requireUserId(ref);
  return repo.fetch(code);
});

/// 월간·최종 평가 화면 데이터 (주차별)
final assessmentProvider = FutureProvider.autoDispose.family<AssessmentDetail, int>((ref, weekNo) async {
  final repo = ref.watch(assessmentRepositoryProvider);
  await _requireUserId(ref);
  return repo.fetch(weekNo);
});

/// 평가 회차 목록 (기록 탭 S41)
final assessmentListProvider = FutureProvider.autoDispose<AssessmentList>((ref) async {
  final repo = ref.watch(assessmentRepositoryProvider);
  await _requireUserId(ref);
  return repo.list();
});

/// 끝낸 퀴즈 다시 보기 (오답 정답 확인)
final quizReviewProvider = FutureProvider.autoDispose.family<QuizReview, String>((ref, quizId) async {
  final repo = ref.watch(quizRepositoryProvider);
  await _requireUserId(ref);
  return repo.review(quizId);
});

final statsProvider = FutureProvider.autoDispose<WorkoutStats>((ref) async {
  final repo = ref.watch(statsRepositoryProvider);
  await _requireUserId(ref);
  return repo.fetchStats();
});

/// 지난 학습 기록 (무한 스크롤). 끝에 닿으면 `ref.read(historyProvider.notifier).loadMore()`.
final historyProvider =
    AsyncNotifierProvider.autoDispose<HistoryController, PagedResult<HistoryItem>>(HistoryController.new);

class HistoryController extends AsyncNotifier<PagedResult<HistoryItem>> {
  bool _loading = false;

  @override
  Future<PagedResult<HistoryItem>> build() async {
    final repo = ref.watch(statsRepositoryProvider);
    await _requireUserId(ref);
    return repo.fetchHistory();
  }

  /// 다음 페이지를 이어 붙인다. 더 없거나 불러오는 중이면 아무것도 안 한다.
  /// 실패하면 AppFailure를 던지고 지금까지 목록은 유지한다.
  Future<void> loadMore() async {
    final current = state.value;
    final next = current?.nextPage;
    if (current == null || next == null || _loading) return;
    _loading = true;
    try {
      final page = await ref.read(statsRepositoryProvider).fetchHistory(page: next);
      if (ref.mounted) state = AsyncData(current.append(page));
    } finally {
      _loading = false;
    }
  }
}

/// 단어장 목록 (무한 스크롤). 인자의 `page`는 무시하고 1페이지부터 불러온다.
/// `ref.watch(lexemeListProvider(const LexemeQuery(status: LexemeStatus.learned)))`
final lexemeListProvider = AsyncNotifierProvider.autoDispose
    .family<LexemeListController, PagedResult<LexemeItem>, LexemeQuery>(LexemeListController.new);

class LexemeListController extends AsyncNotifier<PagedResult<LexemeItem>> {
  LexemeListController(this.query);

  final LexemeQuery query;
  bool _loading = false;

  @override
  Future<PagedResult<LexemeItem>> build() async {
    final repo = ref.watch(lexemeRepositoryProvider);
    await _requireUserId(ref);
    return repo.list(query.copyWith(page: 1));
  }

  Future<void> loadMore() async {
    final current = state.value;
    final next = current?.nextPage;
    if (current == null || next == null || _loading) return;
    _loading = true;
    try {
      final page = await ref.read(lexemeRepositoryProvider).list(query.copyWith(page: next));
      if (ref.mounted) state = AsyncData(current.append(page));
    } finally {
      _loading = false;
    }
  }
}

/// 단어 상세. `ref.watch(lexemeDetailProvider(id))`
final lexemeDetailProvider = FutureProvider.autoDispose.family<LexemeDetail, String>((ref, id) async {
  final repo = ref.watch(lexemeRepositoryProvider);
  await _requireUserId(ref);
  return repo.detail(id);
});

// ── 계정 ───────────────────────────────────────────────────

/// workout 계정 삭제 = 서버 계정 삭제(factory_data) + 이 기기의 내 녹음 삭제(PRD 6.2).
final workoutAccountServiceProvider = Provider<WorkoutAccountService>(
  (ref) => WorkoutAccountService(
    currentUserId: () => ref.read(authControllerProvider).value?.id,
    deleteRemoteAccount: () => ref.read(authControllerProvider.notifier).deleteAccount(),
    recordings: ref.watch(recordingStoreProvider),
  ),
);

class WorkoutAccountService {
  WorkoutAccountService({
    required this.currentUserId,
    required this.deleteRemoteAccount,
    required this.recordings,
  });

  final String? Function() currentUserId;
  final Future<void> Function() deleteRemoteAccount;
  final RecordingStore recordings;

  /// 서버 삭제가 성공한 뒤에만 로컬 녹음을 지운다. 실패하면 AppFailure를 던지고 아무것도 안 지운다.
  /// 성공하면 authControllerProvider가 null(로그아웃)이 되어 라우터가 웰컴으로 보낸다.
  Future<void> deleteAccount() async {
    final userId = currentUserId();
    await deleteRemoteAccount();
    if (userId != null) await recordings.deleteAllForUser(userId);
  }
}
