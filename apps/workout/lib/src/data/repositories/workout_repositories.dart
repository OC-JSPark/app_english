import 'package:factory_core/factory_core.dart';
import 'package:factory_data/factory_data.dart';

import '../models/assessment.dart';
import '../models/curriculum.dart';
import '../models/day_content.dart';
import '../models/enums.dart';
import '../models/history.dart';
import '../models/home.dart';
import '../models/lexeme.dart';
import '../models/quiz.dart';
import '../models/session.dart';
import '../models/settings.dart';
import '../models/stats.dart';
import '../models/weekly_check.dart';

// workout 전용 Data API(`{DATA_API_URL}/workout/...`) 저장소 모음.
// 모든 메서드는 실패하면 AppFailure(NetworkFailure / UnauthorizedFailure / ServerFailure(code))를 던진다.
// 서버 에러 코드: DAY_LOCKED(403), STEP_LOCKED(409), STEP_INCOMPLETE(409), NOT_READY …
// 멱등 쓰기(PUT, 멱등 POST)는 ApiClient가 네트워크 실패·5xx에 최대 3번까지 자동으로 다시 보낸다.

const _base = '/workout';

/// `client_local_date`를 만드는 함수. 테스트에서 바꿔 끼운다.
typedef LocalDateFn = String Function();

String _todayLocal() => Formatters.localYmd();

/// `GET/PUT /workout/settings`
class WorkoutSettingsRepository {
  WorkoutSettingsRepository(this._api);

  final ApiClient _api;

  Future<WorkoutSettings> fetch() async =>
      WorkoutSettings.fromJson(await _api.get('$_base/settings'));

  /// 설정 저장 (서버는 보낸 필드만 바꾼다). 서버가 저장한 값을 돌려준다.
  /// 범위 밖 값은 422 `VALIDATION_ERROR`.
  Future<WorkoutSettings> save(WorkoutSettings settings) async => WorkoutSettings.fromJson(
        await _api.put('$_base/settings', data: settings.toUpdateJson()),
      );
}

/// `GET /workout/home`
class HomeRepository {
  HomeRepository(this._api);

  final ApiClient _api;

  Future<HomeSummary> fetch() async => HomeSummary.fromJson(await _api.get('$_base/home'));
}

/// `GET /workout/curriculum`, `GET /workout/weeks/{week_no}`
class CurriculumRepository {
  CurriculumRepository(this._api);

  final ApiClient _api;

  Future<Curriculum> fetchCurriculum() async =>
      Curriculum.fromJson(await _api.get('$_base/curriculum'));

  Future<WeekDetail> fetchWeek(int weekNo) async =>
      WeekDetail.fromJson(await _api.get('$_base/weeks/$weekNo'));
}

/// 하루 세션: 콘텐츠, 시작, 스텝 저장, 녹음 메타데이터, 회상, 학습일지, 종합 테스트, 완료.
class DayRepository {
  DayRepository(this._api, {LocalDateFn? localDate}) : _localDate = localDate ?? _todayLocal;

  final ApiClient _api;
  final LocalDateFn _localDate;

  String _day(String code) => '$_base/days/${Uri.encodeComponent(code)}';

  /// 미래 Day면 `ServerFailure(code: 'DAY_LOCKED', statusCode: 403)`,
  /// 지금 차례인데 준비 중이면 `NOT_READY`(403).
  /// [preview]가 true면 잠긴 Day도 단어·패턴만 받는다.
  Future<DayContent> fetch(String code, {bool preview = false}) async => DayContent.fromJson(
        await _api.get(_day(code), query: preview ? {'preview': true} : null),
      );

  /// 시작 기록 (멱등)
  Future<DayStartResult> start(String code) async =>
      DayStartResult.fromJson(await _api.post('${_day(code)}/start', retry: true));

  /// 스텝 state 저장 → 서버가 완료 판정. 순서 위반은 `STEP_LOCKED`(409).
  ///
  /// [state] 모양은 PRD 6.1 표. [activeSecDelta]는 지난 저장 뒤 늘어난 체류 시간(초).
  Future<StepSaveResult> saveStep(
    String code,
    StepKey step, {
    required Map<String, dynamic> state,
    int activeSecDelta = 0,
  }) async =>
      StepSaveResult.fromJson(
        await _api.put(
          '${_day(code)}/steps/${step.wire}',
          data: {
            'state': state,
            'active_sec_delta': activeSecDelta,
            'client_local_date': _localDate(),
          },
        ),
      );

  /// 녹음 메타데이터 등록 (id 기준 멱등). 처음 저장이면 true, 같은 id 재전송(갱신)이면 false.
  /// 보통 직접 부르지 말고 `RecordingSync.record`를 쓴다.
  /// 잠긴 스텝이면 `STEP_LOCKED`, id가 다른 사용자/Day 것과 겹치면 `ID_CONFLICT`(409).
  Future<bool> postSpeakingLog(String code, SpeakingLog log) async {
    final res = await _api.post('${_day(code)}/speaking-logs', data: log.toJson(), retry: true);
    return res['created'] != false;
  }

  /// 회상 자기 판정 일괄 저장 (같은 키는 덮어씀, 1–300개). 저장한 개수를 돌려준다.
  Future<int> saveRecall(String code, List<RecallItem> items) async {
    final res = await _api.put(
      '${_day(code)}/recall',
      data: {
        'items': [for (final i in items) i.toJson()],
      },
    );
    return (res['saved'] as num?)?.toInt() ?? items.length;
  }

  /// S10 글 저장 (덮어쓰기)
  Future<JournalSaveResult> saveJournal(String code, JournalInput input) async =>
      JournalSaveResult.fromJson(await _api.put('${_day(code)}/journal', data: input.toJson()));

  /// S14 문항 생성 (재응시할 때마다 새 퀴즈, S1–S13 완료 필요). 채점·마무리는 [QuizRepository].
  Future<Quiz> createFinalTest(String code) async =>
      Quiz.fromJson(await _api.post('${_day(code)}/final-test'));

  /// Day 완료. 14스텝이 다 안 끝났으면 `STEP_INCOMPLETE`(409).
  /// 이미 완료한 Day면 처음 기록을 그대로 준다(`newlyCompleted == false`).
  Future<DayCompleteResult> complete(String code) async => DayCompleteResult.fromJson(
        await _api.post(
          '${_day(code)}/complete',
          data: {'client_local_date': _localDate()},
          retry: true,
        ),
      );
}

/// 퀴즈 (S14 채점, 단어장 복습, 주간 점검 단어 퀴즈)
class QuizRepository {
  QuizRepository(this._api);

  final ApiClient _api;

  /// 복습(srs) 또는 주간(weekly, [weekNo] 필수) 퀴즈 생성.
  /// 복습할 단어가 없으면 409 `NOTHING_TO_REVIEW`.
  Future<Quiz> create(QuizKind kind, {int? weekNo}) async {
    assert(kind != QuizKind.dailyFinal, 'S14는 DayRepository.createFinalTest로 만든다');
    assert(kind != QuizKind.weekly || weekNo != null, 'weekly 퀴즈는 weekNo가 필요해요');
    return Quiz.fromJson(
      await _api.post(
        '$_base/quizzes',
        data: {'kind': kind.wire, 'week_no': ?weekNo},
      ),
    );
  }

  /// 한 문항 답 제출 → 채점 (같은 문항 재전송은 멱등)
  Future<QuizAnswerResult> answer(String quizId, {required String itemId, required int chosenIndex}) async =>
      QuizAnswerResult.fromJson(
        await _api.post(
          '$_base/quizzes/${Uri.encodeComponent(quizId)}/answers',
          data: {'item_id': itemId, 'chosen_index': chosenIndex},
          retry: true,
        ),
      );

  /// 퀴즈 마무리 → 결과 요약
  Future<QuizResult> finish(String quizId) async => QuizResult.fromJson(
        await _api.post('$_base/quizzes/${Uri.encodeComponent(quizId)}/finish', retry: true),
      );

  /// 끝낸 퀴즈 다시 보기: 문항별 내 답·정답·해설.
  /// 끝내지 않았으면 409 `QUIZ_NOT_FINISHED`, 남의 퀴즈면 404 `NOT_FOUND`.
  Future<QuizReview> review(String quizId) async => QuizReview.fromJson(
        await _api.get('$_base/quizzes/${Uri.encodeComponent(quizId)}/review'),
      );
}

/// 월간·최종 말하기 평가 (F22). 녹음 메타데이터는 `RecordingSync.record`(평가 Day 코드)로 보낸다.
class AssessmentRepository {
  AssessmentRepository(this._api, {LocalDateFn? localDate}) : _localDate = localDate ?? _todayLocal;

  final ApiClient _api;
  final LocalDateFn _localDate;

  /// 평가 화면 데이터. 평가 Day가 아니면 409 `NOT_ASSESSMENT`, 아직 못 여는 Day면 403 `DAY_LOCKED`.
  Future<AssessmentDetail> fetch(int weekNo) async =>
      AssessmentDetail.fromJson(await _api.get('$_base/weeks/$weekNo/assessment'));

  /// 평가 시작(멱등): 인터뷰 질문 + 누적 단어 퀴즈 생성
  Future<AssessmentDetail> start(int weekNo) async =>
      AssessmentDetail.fromJson(await _api.post('$_base/weeks/$weekNo/assessment', retry: true));

  /// 저장 + Day 6 완료. 빠진 항목이 있으면 409 `CHECK_INCOMPLETE`.
  Future<AssessmentSaveResult> submit(int weekNo, AssessmentInput input) async => AssessmentSaveResult.fromJson(
        await _api.put(
          '$_base/weeks/$weekNo/assessment',
          data: {...input.toJson(), 'client_local_date': _localDate()},
        ),
      );

  /// 회차 목록 (기록 탭)
  Future<AssessmentList> list() async => AssessmentList.fromJson(await _api.get('$_base/assessments'));
}

/// `PUT /workout/weeks/{week_no}/weekly-check`
class WeeklyCheckRepository {
  WeeklyCheckRepository(this._api, {LocalDateFn? localDate}) : _localDate = localDate ?? _todayLocal;

  final ApiClient _api;
  final LocalDateFn _localDate;

  /// 조건 미충족이면 409 `CHECK_INCOMPLETE`(message에 빠진 항목).
  Future<WeeklyCheckResult> submit(int weekNo, WeeklyCheckInput input) async => WeeklyCheckResult.fromJson(
        await _api.put(
          '$_base/weeks/$weekNo/weekly-check',
          data: {...input.toJson(), 'client_local_date': _localDate()},
        ),
      );
}

/// 단어장
class LexemeRepository {
  LexemeRepository(this._api);

  final ApiClient _api;

  Future<PagedResult<LexemeItem>> list(LexemeQuery query) async =>
      PagedResult.fromJson(await _api.get('$_base/lexemes', query: query.toQuery()), LexemeItem.fromJson);

  Future<LexemeDetail> detail(String id) async =>
      LexemeDetail.fromJson(await _api.get('$_base/lexemes/${Uri.encodeComponent(id)}'));

  /// 앎/모름 표시 → 저장된 값
  Future<SelfMark> mark(String id, SelfMark mark) async {
    final res = await _api.patch(
      '$_base/lexemes/${Uri.encodeComponent(id)}/mark',
      data: {'mark': mark.wire},
      retry: true,
    );
    return SelfMark.fromWire(res['self_mark']) ?? mark;
  }
}

/// 기록 탭: 통계 + 지난 기록
class StatsRepository {
  StatsRepository(this._api);

  final ApiClient _api;

  Future<WorkoutStats> fetchStats() async => WorkoutStats.fromJson(await _api.get('$_base/stats'));

  /// 1부터 시작. 마지막 페이지면 `nextPage == null`
  Future<PagedResult<HistoryItem>> fetchHistory({int page = 1}) async => PagedResult.fromJson(
        await _api.get('$_base/history', query: {'page': page}),
        HistoryItem.fromJson,
      );
}
