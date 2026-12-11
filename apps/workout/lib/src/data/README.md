# workout 데이터 계층 (`lib/src/data/`)

> 소유: 앱 데이터 담당. 화면 코드는 **`import '../data/data.dart';`(또는 `package:workout/src/data/data.dart`) 하나만** 쓴다.
> 서버 주소·토큰·401 refresh는 `factory_data`가 처리한다. 모든 에러는 `AppFailure`(`factory_core`)로 온다.

## 1. 읽기 provider (화면에서 `ref.watch`)

| provider | 타입 | API |
|---|---|---|
| `workoutSettingsProvider` | `AsyncValue<WorkoutSettings>` | GET `/workout/settings` |
| `homeProvider` | `AsyncValue<HomeSummary>` | GET `/workout/home` |
| `curriculumProvider` | `AsyncValue<Curriculum>` | GET `/workout/curriculum` |
| `weekDetailProvider(weekNo)` | `AsyncValue<WeekDetail>` | GET `/workout/weeks/{n}` |
| `dayContentProvider(code)` | `AsyncValue<DayContent>` | GET `/workout/days/{code}` (미래 Day `DAY_LOCKED`, 준비 중 `NOT_READY`, 둘 다 403). 이어 하기용 `journal`/`recall`/`speakingLogs` 포함 |
| `statsProvider` | `AsyncValue<WorkoutStats>` | GET `/workout/stats` |
| `historyProvider` | `AsyncValue<PagedResult<HistoryItem>>` + `.notifier.loadMore()` | GET `/workout/history?page` |
| `lexemeListProvider(LexemeQuery(...))` | `AsyncValue<PagedResult<LexemeItem>>` + `.notifier.loadMore()` | GET `/workout/lexemes` |
| `lexemeDetailProvider(id)` | `AsyncValue<LexemeDetail>` | GET `/workout/lexemes/{id}` |

- 설정 외에는 `autoDispose`. 로그인 사용자가 바뀌면 자동으로 다시 불러온다.
- 쓰기 뒤 화면 갱신: `ref.invalidate(homeProvider)`, `ref.invalidate(dayContentProvider(code))` 등.

```dart
final home = ref.watch(homeProvider);
return home.when(
  data: (h) => Text('${h.streak.current}일 연속 · 다음: ${h.today.nextStep?.wire}'),
  loading: () => const CircularProgressIndicator(),
  error: (e, _) => Text(e is AppFailure ? e.message : '$e'),
);
```

## 2. 쓰기 (Repository를 `ref.read`)

| provider | 메서드 |
|---|---|
| `workoutSettingsProvider.notifier` | `save(settings)` (상태도 갱신) |
| `dayRepositoryProvider` | `fetch(code, preview:)`, `start(code)`→`DayStartResult`, `saveStep(code, StepKey, state:, activeSecDelta:)`→`StepSaveResult(completed, unmet)`, `postSpeakingLog`→`bool created`, `saveRecall(code, [RecallItem])`→저장 개수, `saveJournal(code, JournalInput)`→`JournalSaveResult`, `createFinalTest(code)`→`Quiz`, `complete(code)`→`DayCompleteResult(streak, nextDayCode, newlyCompleted)` |
| `quizRepositoryProvider` | `create(QuizKind.srs / .weekly, weekNo:)`, `answer(quizId, itemId:, chosenIndex:)`→`QuizAnswerResult`, `finish(quizId)`→`QuizResult` |
| `weeklyCheckRepositoryProvider` | `submit(weekNo, WeeklyCheckInput)`→`WeeklyCheckResult` (조건 미충족 409 `CHECK_INCOMPLETE`) |
| `lexemeRepositoryProvider` | `list(LexemeQuery)`, `detail(id)`, `mark(id, SelfMark)`→저장된 `SelfMark` |
| `statsRepositoryProvider` | `fetchStats()`, `fetchHistory(page:)` |
| `recordingSyncProvider` | `record(Recording)`, `syncPending(userId:)` |
| `workoutAccountServiceProvider` | `deleteAccount()` (서버 계정 삭제 + 이 기기의 내 녹음 삭제 → 로그아웃 상태) |

```dart
// 스텝 저장 (client_local_date는 자동으로 기기 오늘 날짜)
try {
  final r = await ref.read(dayRepositoryProvider).saveStep(
    'W01D1', StepKey.wordSound,
    state: {'cards': {lexId: {'repeats': 3, 'recalled': true}}},
    activeSecDelta: 42,
  );
  if (r.completed) ref.invalidate(dayContentProvider('W01D1'));
} on ServerFailure catch (e) {
  if (e.code == 'STEP_LOCKED') { /* 앞 스텝 먼저 */ }
}

// S14
final quiz = await ref.read(dayRepositoryProvider).createFinalTest(code);
final a = await ref.read(quizRepositoryProvider).answer(quiz.quizId, itemId: item.id, chosenIndex: 2);
final result = await ref.read(quizRepositoryProvider).finish(quiz.quizId);
```

- 요청·응답 모양과 녹음 태그 규칙(step/ref_type/ref_id/meta)·스텝 완료 조건은 `docs/workout-api.md`가 자세하다.
- 주간 점검 흐름: `dayContentProvider('W01D6')` → 암송·롤플레이 녹음을 `step: null`로 `record` → `create(QuizKind.weekly, weekNo:)` → answer/finish → `submit`.
- `StepKey`: 14스텝 enum. `.wire`(서버 값), `.number`(1–14), `.stage`(1–3), `.next`.
- state JSON 모양은 PRD 6.1 표 그대로 `Map<String, dynamic>`으로 보낸다. 판정은 서버가 한다.
- 멱등 쓰기(PUT, start, speaking-logs, complete, answers, finish, mark)는 네트워크 실패·5xx에 최대 3번 자동 재시도한다.
  그래도 실패하면 `NetworkFailure` → "저장 실패, 다시 시도" 스낵바.

## 3. 녹음 (PRD 6.2)

1. 화면이 m4a 파일을 저장 (`<documents>/recordings/<uuid>.m4a`)
2. `await ref.read(recordingSyncProvider).record(Recording(id: uuid, userId: ..., step: ..., dayCode: ..., filePath: ..., durationMs: ..., createdAt: DateTime.now()))`
   - 로컬 저장 후 `POST /workout/days/{code}/speaking-logs`. 실패해도 예외 없이 `false`(로컬 `synced=false`로 남음)
   - 자기 판정이 나중에 정해지면 `record(r.copyWith(selfRating: 'success'))`로 다시 부른다(같은 id → 멱등)
   - **스텝 저장(`saveStep`) 전에** 부른다(서버가 녹음 개수·길이로 완료 판정)
3. 로그인 직후/앱 시작 시: `ref.read(recordingSyncProvider).syncPending(userId: user.id)`
4. 목록·재생: `ref.read(recordingStoreProvider).list(userId:, dayCode:, step:)`

`recordingStoreProvider` 기본값은 **메모리 구현**(앱 끄면 사라짐). 실제 저장은 화면 담당이
`RecordingStore` 인터페이스(`recordings/recording_store.dart` 주석의 구현 규칙)를 drift 등으로 구현해 main()에서 override:

```dart
ProviderScope(overrides: [
  appEnvProvider.overrideWithValue(env),
  recordingStoreProvider.overrideWithValue(DriftRecordingStore(db)),
], child: const WorkoutApp());
```

## 4. 테스트

`package:factory_data/testing.dart`의 `FakeHttpAdapter` + `fakeDio()`로 서버 없이 검사한다(`test/data/` 참고):

```dart
final fake = FakeHttpAdapter((req) => const FakeResponse.json({...}));
final container = ProviderContainer(overrides: [
  apiClientProvider.overrideWithValue(ApiClient(fakeDio(fake), retryDelays: const [])),
]);
```
