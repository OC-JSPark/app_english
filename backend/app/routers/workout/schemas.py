"""workout Data API 요청·응답 모델. `/openapi.json`이 앱과의 최종 계약이다.

필드를 바꾸면 docs/workout-api.md, docs/workout-mvp-plan.md 5절도 같이 고친다.
"""

import uuid
from datetime import date, datetime
from typing import Any, Literal

from pydantic import BaseModel, Field

Step = Literal[
    "word_sound",
    "example_speak",
    "dialogue_mimmem",
    "pattern_drill",
    "ted_shadow",
    "dialogue_roleplay",
    "retell",
    "five_sentences",
    "impromptu",
    "writing",
    "word_sets",
    "pattern_overlearn",
    "ted_recall",
    "final_test",
]
STEPS: tuple[str, ...] = Step.__args__  # type: ignore[attr-defined]

DayType = Literal["study", "weekly_check", "monthly_assessment", "final_assessment", "rest"]
DayStatus = Literal["done", "current", "locked", "rest"]
WeekStatus = Literal["locked", "in_progress", "done"]
Assessment = Literal["none", "monthly", "final"]
SubtitlePref = Literal["auto", "ko", "en", "off"]
RecallResultValue = Literal["correct", "close", "wrong"]
RecallStep = Literal["example_speak", "dialogue_mimmem", "word_sets", "ted_recall"]
RefType = Literal["lexeme", "pattern", "segment", "dialogue", "dialogue_role", "question", "none"]
SelfRating = Literal["smooth", "some_stops", "many_stops", "success", "partial", "fail"]
RecitationRating = Literal["smooth", "some_stops", "many_stops"]
RoleplayRating = Literal["success", "partial", "fail"]
QType = Literal[
    "meaning", "listen", "cloze", "pattern_question", "pattern_negative", "ted_meaning",
    "dialogue_response",
]
ItemType = Literal["lexeme", "pattern", "segment", "dialogue_line"]


# ── 설정 ─────────────────────────────────────────────────────────
class SettingsOut(BaseModel):
    nickname: str | None
    subtitle_pref: SubtitlePref
    tts_rate: float
    drill_auto: bool
    gap_factor: float
    timezone: str
    onboarded: bool
    onboarded_at: datetime | None


class SettingsIn(BaseModel):
    """보낸 필드만 바뀐다(빠진 필드는 그대로)."""

    nickname: str | None = Field(default=None, min_length=1, max_length=12)
    subtitle_pref: SubtitlePref | None = None
    tts_rate: float | None = Field(default=None, ge=0.5, le=2.0)
    drill_auto: bool | None = None
    gap_factor: float | None = Field(default=None, ge=1.0, le=3.0)
    timezone: str | None = Field(default=None, max_length=64)
    onboarded: bool | None = None


# ── 공통 조각 ─────────────────────────────────────────────────────
class Streak(BaseModel):
    current: int
    longest: int


class TedTalk(BaseModel):
    id: uuid.UUID
    code: str
    title: str
    speaker: str
    youtube_id: str | None
    duration_sec: int | None
    level: int | None


# ── 홈 ───────────────────────────────────────────────────────────
class DayRef(BaseModel):
    code: str
    week_no: int
    day_no: int
    type: DayType
    is_ready: bool
    unit_title: str
    phase_code: str


class WeekCheckDay(BaseModel):
    date: date
    done: bool


class StageProgress(BaseModel):
    stage: int
    done: int
    total: int


class TodayProgress(BaseModel):
    day_code: str
    steps_done: int
    steps_total: int = 14
    next_step: Step | None
    stages: list[StageProgress]


class TedBrief(BaseModel):
    title: str
    speaker: str
    youtube_id: str | None


class WordBrief(BaseModel):
    id: uuid.UUID
    text: str
    meaning_ko: str


class LastTest(BaseModel):
    day_code: str
    score: int
    passed: bool


class DialogueProgress(BaseModel):
    week_no: int
    learned_lines: int
    total_lines: int


class ReviewRecommendation(BaseModel):
    """월간 평가 루브릭이 페이즈 기준 미달일 때 홈에 7일 동안 띄우는 복습 추천(PRD 2.10)."""

    week_no: int = Field(description="기준 미달이었던 평가 주차. 지난 4주 대화문 롤플레이를 추천한다")
    completed_at: datetime
    until: datetime


class HomeOut(BaseModel):
    nickname: str | None
    onboarded: bool
    current_day: DayRef | None = Field(description="null이면 모든 Day를 끝냄")
    week_checks: list[WeekCheckDay] = Field(description="이번 주 월–일(사용자 timezone) 완료 여부")
    streak: Streak
    today: TodayProgress | None
    review_due_count: int
    ted: TedBrief | None
    today_words: list[WordBrief]
    last_test: LastTest | None
    dialogue: DialogueProgress | None
    review_recommendation: ReviewRecommendation | None = None


# ── 커리큘럼·주차 ─────────────────────────────────────────────────
class CurriculumWeek(BaseModel):
    week_no: int
    unit_title: str
    ted_title: str | None
    status: WeekStatus
    progress_pct: int
    assessment: Assessment
    is_ready: bool = Field(description="학습 가능한(is_ready) Day가 하나라도 있는지")


class CurriculumPhase(BaseModel):
    code: str
    title: str
    description: str | None
    target_level: str | None
    can_do: list[str]
    week_from: int
    week_to: int
    weeks: list[CurriculumWeek]


class CurriculumOut(BaseModel):
    current_week_no: int | None
    phases: list[CurriculumPhase]


class WeekDay(BaseModel):
    code: str
    day_no: int
    type: DayType
    status: DayStatus
    is_ready: bool
    steps_done: int
    test_score: int | None
    completed_at: datetime | None


class DialogueLineText(BaseModel):
    id: uuid.UUID
    seq: int
    speaker: Literal["A", "B"]
    text_en: str
    text_ko: str


class WeekDialogue(BaseModel):
    title: str
    situation_ko: str | None
    total_lines: int
    revealed_lines: list[DialogueLineText] = Field(description="완료한 Day에서 배운 줄만")


class WeeklyCheckOut(BaseModel):
    completed_at: datetime
    recitation_rating: RecitationRating
    roleplay_ratings: dict[str, str]
    can_do_results: dict[str, bool]
    next_goal: str | None


class WeekOut(BaseModel):
    week_no: int
    phase_code: str
    unit_title: str
    situation_ko: str | None
    can_do: list[str]
    assessment: Assessment
    status: WeekStatus
    progress_pct: int
    ted: TedTalk | None
    days: list[WeekDay]
    dialogue: WeekDialogue | None
    weekly_check: WeeklyCheckOut | None


# ── 하루 콘텐츠 ───────────────────────────────────────────────────
class DayInfo(BaseModel):
    id: uuid.UUID
    code: str
    week_no: int
    day_no: int
    type: DayType
    is_ready: bool
    status: DayStatus
    unit_title: str
    situation_ko: str | None
    phase_code: str
    subtitle_default: Literal["ko", "en", "off"]
    completion_mode: bool = Field(description="대화문 새 줄이 없는 날(Day 5): S3·S6 완성 모드")
    roleplay_text_mode: Literal["full", "meaning", "off"] = Field(
        description="S6 기본 텍스트 모드: Day1–2 full, Day3–4 meaning, Day5 off(필수)"
    )
    started_at: datetime | None
    completed_at: datetime | None
    preview: bool = Field(description="true면 미리보기(단어·패턴만, 나머지는 비어 있음)")


class Example(BaseModel):
    en: str
    ko: str


class DayLexeme(BaseModel):
    id: uuid.UUID
    code: str
    kind: Literal["word", "expression"]
    text: str
    ipa: str | None
    pos: str | None
    meaning_ko: str
    is_new: bool
    example: Example | None
    self_mark: Literal["known", "unknown"] | None
    box: int | None


class DialogueLine(BaseModel):
    id: uuid.UUID
    seq: int
    speaker: Literal["A", "B"]
    text_en: str
    text_ko: str
    buildup_chunks: list[str] | None
    is_new: bool


class DayDialogue(BaseModel):
    id: uuid.UUID
    title: str
    situation_ko: str | None
    role_a_name: str | None
    role_a_desc_ko: str | None
    role_b_name: str | None
    role_b_desc_ko: str | None
    total_lines: int
    lines: list[DialogueLine] = Field(description="오늘까지 공개된 줄(누적) + 오늘 새 줄, seq 순")


class PatternCue(BaseModel):
    id: uuid.UUID
    cue_en: str
    answer_en: str
    answer_ko: str
    lexeme_id: uuid.UUID | None


class SourceLine(BaseModel):
    id: uuid.UUID
    seq: int
    speaker: Literal["A", "B"]
    text_en: str
    text_ko: str


class DayPattern(BaseModel):
    id: uuid.UUID
    code: str
    template_en: str
    meaning_ko: str
    structure_note_ko: str | None
    model_en: str
    model_ko: str
    question_en: str
    question_ko: str
    negative_en: str
    negative_ko: str
    source_line: SourceLine | None
    cues: list[PatternCue] = Field(description="오늘의 단어와 연결된 큐가 먼저")


class TedSegment(BaseModel):
    id: uuid.UUID
    seq: int
    start_ms: int
    end_ms: int
    hint_ko: str


class DayTed(BaseModel):
    talk: TedTalk
    listen_start_ms: int
    listen_end_ms: int
    segments: list[TedSegment]


class DayPrompts(BaseModel):
    pronunciation_tip_ko: str | None
    retell_keywords: list[str]
    retell_guide_ko: str | None
    impromptu_topic_en: str | None
    impromptu_topic_ko: str | None
    writing_prompt_ko: str | None
    writing_prompt_en: str | None


class StepOut(BaseModel):
    step: Step
    no: int = Field(description="1–14 (S1–S14)")
    stage: int = Field(description="1–3단계")
    state: dict[str, Any]
    active_sec: int
    completed_at: datetime | None
    locked: bool


class JournalOut(BaseModel):
    body_en: str
    unknown_notes: str | None
    ted_notes: str | None
    sentence_count: int
    used_lexeme_ids: list[uuid.UUID]
    updated_at: datetime


class RecallOut(BaseModel):
    step: RecallStep
    ref_id: uuid.UUID
    set_no: int
    result: RecallResultValue


class SpeakingLogOut(BaseModel):
    id: uuid.UUID
    step: Step | None
    ref_type: RefType | None
    ref_id: uuid.UUID | None
    meta: dict[str, Any] | None
    duration_ms: int
    self_rating: SelfRating | None
    recorded_at: datetime


class DayOut(BaseModel):
    day: DayInfo
    lexemes: list[DayLexeme]
    patterns: list[DayPattern]
    dialogue: DayDialogue | None
    ted: DayTed | None
    prompts: DayPrompts | None
    steps: list[StepOut] = Field(description="학습일이면 14개, 아니면 빈 목록")
    journal: JournalOut | None
    recall: list[RecallOut]
    speaking_logs: list[SpeakingLogOut]


# ── 하루 쓰기 ─────────────────────────────────────────────────────
class DayStartOut(BaseModel):
    day_code: str
    started_at: datetime
    completed_at: datetime | None


class StepIn(BaseModel):
    state: dict[str, Any] = Field(default_factory=dict, description="스텝 전체 state(덮어쓰기)")
    active_sec_delta: int = Field(default=0, ge=0, le=3600)
    client_local_date: date | None = None


class StepResult(BaseModel):
    step: Step
    completed: bool
    completed_at: datetime | None
    state: dict[str, Any]
    active_sec: int
    unmet: list[str] = Field(description="아직 못 채운 완료 조건(완료면 빈 목록)")


class SpeakingLogIn(BaseModel):
    id: uuid.UUID = Field(description="기기 recordings.id (멱등 키)")
    step: Step | None = Field(default=None, description="학습일이면 필수. 주간 점검 Day면 null")
    ref_type: RefType | None = None
    ref_id: uuid.UUID | None = None
    meta: dict[str, Any] | None = Field(default=None, description='예: {"role":"B","text_mode":"off"}')
    duration_ms: int = Field(ge=1, le=600_000)
    self_rating: SelfRating | None = None
    self_scores: dict[str, int] | None = Field(
        default=None, description='예: {"intonation":2,"speed":3,"pronunciation":2}'
    )
    text_en: str | None = Field(default=None, max_length=2000)
    recorded_at: datetime | None = None


class SpeakingLogResult(BaseModel):
    id: uuid.UUID
    created: bool = Field(description="처음 저장이면 true, 같은 id 재전송(갱신)이면 false")


class RecallItem(BaseModel):
    step: RecallStep
    ref_id: uuid.UUID
    set_no: int = Field(default=1, ge=1, le=3)
    result: RecallResultValue


class RecallIn(BaseModel):
    items: list[RecallItem] = Field(min_length=1, max_length=300)


class RecallSaved(BaseModel):
    saved: int


class JournalIn(BaseModel):
    body_en: str = Field(max_length=5000)
    unknown_notes: str | None = Field(default=None, max_length=2000)
    ted_notes: str | None = Field(default=None, max_length=2000)


class JournalResult(BaseModel):
    sentence_count: int
    used_lexeme_ids: list[uuid.UUID]


class CompleteIn(BaseModel):
    client_local_date: date


class CompleteOut(BaseModel):
    day_code: str
    completed_at: datetime
    completed_local_date: date
    newly_completed: bool
    next_day_code: str | None
    streak: Streak


# ── 퀴즈 ─────────────────────────────────────────────────────────
class QuizItem(BaseModel):
    id: uuid.UUID
    seq: int
    item_type: ItemType
    qtype: QType
    ref_id: uuid.UUID
    prompt: str
    prompt_ko: str | None
    audio_text: str | None = Field(description="TTS로 읽어 줄 영어(듣기·대화 응답 문항)")
    choices: list[str]


class QuizOut(BaseModel):
    quiz_id: uuid.UUID
    kind: Literal["daily_final", "srs", "weekly", "monthly"]
    total: int
    items: list[QuizItem]


class QuizCreateIn(BaseModel):
    kind: Literal["srs", "weekly"]
    week_no: int | None = Field(default=None, ge=1, le=24, description="weekly면 필수")


class AnswerIn(BaseModel):
    item_id: uuid.UUID
    chosen_index: int = Field(ge=0, le=3)


class AnswerOut(BaseModel):
    item_id: uuid.UUID
    is_correct: bool
    correct_index: int = Field(
        description="방금 답한(또는 이미 답한) 이 문항의 정답 위치(0부터). 안 푼 문항의 정답은 주지 않는다"
    )
    box_before: int | None
    box_after: int | None


class FinishOut(BaseModel):
    quiz_id: uuid.UUID
    total: int
    correct: int
    score: int
    passed: bool


class QuizReviewItem(BaseModel):
    item_id: uuid.UUID
    seq: int
    item_type: ItemType
    qtype: QType
    ref_id: uuid.UUID
    prompt: str
    prompt_ko: str | None
    audio_text: str | None
    choices: list[str]
    chosen_index: int | None = Field(description="안 푼 문항이면 null")
    is_correct: bool
    correct_index: int
    correct_text: str
    explanation: str | None = Field(description="뜻·예문·패턴 설명 등(있을 때)")


class QuizReviewOut(BaseModel):
    """끝낸 본인 퀴즈만. 안 끝났으면 409 QUIZ_NOT_FINISHED, 남의 퀴즈는 404."""

    quiz_id: uuid.UUID
    kind: Literal["daily_final", "srs", "weekly", "monthly"]
    total: int
    correct: int
    score: int
    items: list[QuizReviewItem]


# ── 주간 점검 ─────────────────────────────────────────────────────
class RoleplayRatings(BaseModel):
    A: RoleplayRating
    B: RoleplayRating


class WeeklyCheckIn(BaseModel):
    recitation_rating: RecitationRating
    roleplay_ratings: RoleplayRatings
    quiz_id: uuid.UUID = Field(description="이 주의 weekly 퀴즈(finish까지 마친 것)")
    can_do_results: dict[str, bool] = Field(description='weeks.can_do 인덱스: {"0":true,"1":false}')
    next_goal: str | None = Field(default=None, max_length=200)
    client_local_date: date


class WeeklyCheckResult(BaseModel):
    week_no: int
    day_code: str
    completed_at: datetime
    newly_completed: bool
    streak: Streak


# ── 단어장 ───────────────────────────────────────────────────────
class LexemeListItem(BaseModel):
    id: uuid.UUID
    code: str
    kind: Literal["word", "expression"]
    text: str
    meaning_ko: str
    pos: str | None
    level: int | None
    box: int | None
    self_mark: Literal["known", "unknown"] | None
    next_review_on: date | None
    status: Literal["new", "learning", "mastered"] = Field(
        description="new=아직 안 배움, learning=box 0–2, mastered=box ≥ 3(익힘)"
    )


class LexemePage(BaseModel):
    items: list[LexemeListItem]
    total: int
    page: int
    next_page: int | None


class LexemeExample(BaseModel):
    en: str
    ko: str
    is_primary: bool


class LexemeState(BaseModel):
    box: int | None
    self_mark: Literal["known", "unknown"] | None
    first_learned_on: date | None
    last_reviewed_on: date | None
    next_review_on: date | None
    fully_mastered: bool
    correct_count: int
    wrong_count: int


class LexemeDialogueLine(BaseModel):
    week_no: int
    seq: int
    speaker: Literal["A", "B"]
    text_en: str
    text_ko: str


class LexemeDetail(BaseModel):
    id: uuid.UUID
    code: str
    kind: Literal["word", "expression"]
    text: str
    ipa: str | None
    pos: str | None
    meaning_ko: str
    level: int | None
    freq_rank: int | None
    topic: str | None
    examples: list[LexemeExample]
    state: LexemeState | None
    dialogue_lines: list[LexemeDialogueLine] = Field(description="배운(완료한 Day) 대화문 줄 중 이 단어가 나오는 줄")


class MarkIn(BaseModel):
    mark: Literal["known", "unknown"]


class MarkOut(BaseModel):
    lexeme_id: uuid.UUID
    self_mark: Literal["known", "unknown"]


# ── 기록 ─────────────────────────────────────────────────────────
class RecentTest(BaseModel):
    day_code: str
    score: int


class PhaseCanDo(BaseModel):
    phase_code: str
    title: str
    achieved: int = Field(description="주간 점검에서 '예'로 체크한 Can-do 수(이 페이즈 주차들)")
    total: int = Field(description="이 페이즈 주차들의 Can-do 전체 수")
    weeks_checked: int = Field(description="주간 점검(또는 평가)을 끝낸 주 수")
    weeks_total: int


class StatsOut(BaseModel):
    streak_current: int
    streak_longest: int
    total_active_sec: int
    total_speaking_sec: int
    mastered_words: int = Field(description="box ≥ 3인 단어(kind=word만, 0010)")
    learned_words: int = Field(description="box가 정해진 단어(S14를 본 단어, kind=word만)")
    mastered_expressions: int = Field(0, description="box ≥ 3인 표현(kind=expression)")
    learned_expressions: int = Field(0, description="box가 정해진 표현")
    total_words: int = Field(0, description="콘텐츠의 전체 단어 수(공식 800)")
    total_expressions: int = Field(0, description="콘텐츠의 전체 표현 수")
    overlearn_total: int = Field(description="S12 패턴 과잉훈련 누적 횟수")
    dialogues_memorized: int = Field(description="Day 5(완성 모드)를 끝낸 주 수")
    completed_days: int
    test_avg: float | None
    test_pass_rate: float | None = Field(description="0–1")
    completed_dates: list[date]
    recent_tests: list[RecentTest] = Field(description="최근 20개 Day의 최고 점수(오래된 것부터, 0011)")
    speaking_count: int = Field(0, description="말하기 녹음 기록 수(0011)")
    can_do_by_phase: list[PhaseCanDo] = Field(default_factory=list, description="페이즈별 Can-do 현황(0011)")


class HistoryItem(BaseModel):
    day_code: str
    week_no: int
    day_no: int
    type: DayType
    unit_title: str
    completed_at: datetime
    completed_local_date: date
    active_sec: int
    test_score: int | None
    journal_first_line: str | None


class HistoryPage(BaseModel):
    items: list[HistoryItem]
    page: int
    next_page: int | None


# ── 월간·최종 말하기 평가 (F22) ───────────────────────────────────
AssessmentKind = Literal["monthly", "final"]
Rubric = dict[Literal["fluency", "accuracy", "pronunciation", "interaction"], int]


class InterviewQuestion(BaseModel):
    id: uuid.UUID
    seq: int = Field(description="출제 순서(1부터)")
    code: str
    kind: Literal["anchor", "phase", "followup"]
    text_en: str = Field(description="TTS로 읽어 준다(인터뷰 중 화면에는 숨김)")
    text_ko: str
    answer_sec: float | None = Field(description="이 질문에 남긴 가장 긴 답변 녹음(초). 없으면 null")
    previous_day_code: str | None = Field(description="같은 질문이 나온 지난 회차 Day(비교 재생용)")


class AssessmentQuiz(BaseModel):
    quiz_id: uuid.UUID
    total: int
    answered: int
    finished: bool
    correct: int | None
    score: int | None


class BenchmarkSegment(BaseModel):
    segment_id: uuid.UUID
    seq: int
    start_ms: int
    end_ms: int
    hint_ko: str
    talk_title: str
    speaker: str
    youtube_id: str | None


class AssessmentRecorded(BaseModel):
    recitation: bool
    roleplay_a: bool
    roleplay_b: bool
    benchmark: bool


class AssessmentResult(BaseModel):
    recitation_rating: RecitationRating | None
    roleplay_ratings: dict[str, RoleplayRating] | None
    rubric: Rubric | None
    rubric_avg: float | None
    threshold: float | None
    meets_threshold: bool | None
    avg_answer_sec: float | None
    benchmark_recorded: bool
    went_well: str | None
    to_change: str | None
    next_goal: str | None


class PreviousAssessment(BaseModel):
    week_no: int
    day_code: str
    kind: AssessmentKind
    rubric: Rubric | None
    rubric_avg: float | None
    meets_threshold: bool | None
    completed_at: datetime


class AssessmentOut(BaseModel):
    week_no: int
    day_code: str
    unit_title: str
    kind: AssessmentKind
    phase_code: str
    threshold: float | None = Field(description="페이즈 루브릭 기준(P1 2.0 / P2 2.5 / P3 3.0)")
    status: Literal["not_started", "in_progress", "done"]
    day_completed: bool
    started_at: datetime | None
    completed_at: datetime | None
    questions: list[InterviewQuestion]
    quiz: AssessmentQuiz | None
    quiz_items: list[QuizItem] = Field(
        default_factory=list, description="퀴즈를 아직 안 끝냈으면 문항 전체(정답 위치 없음)"
    )
    answered_item_ids: list[uuid.UUID] = Field(default_factory=list, description="이미 답한 문항(이어 풀기)")
    benchmark: BenchmarkSegment | None
    recorded: AssessmentRecorded
    result: AssessmentResult | None
    previous: PreviousAssessment | None = Field(description="이 주 이전의 마지막 완료 회차")


class AssessmentIn(BaseModel):
    recitation_rating: RecitationRating
    roleplay_ratings: RoleplayRatings
    rubric: dict[Literal["fluency", "accuracy", "pronunciation", "interaction"], int] = Field(
        description="4개 항목 모두 1–4점"
    )
    went_well: str | None = Field(default=None, max_length=500)
    to_change: str | None = Field(default=None, max_length=500)
    next_goal: str | None = Field(default=None, max_length=200)
    client_local_date: date


class AssessmentSaveResult(BaseModel):
    week_no: int
    day_code: str
    kind: AssessmentKind
    completed_at: datetime
    newly_completed: bool
    rubric_avg: float
    threshold: float | None
    meets_threshold: bool
    avg_answer_sec: float | None
    graduated: bool = Field(description="최종 평가를 마쳤으면 true(수료)")
    streak: Streak


class AssessmentListItem(BaseModel):
    week_no: int
    day_code: str
    kind: AssessmentKind
    phase_code: str
    unit_title: str
    started_at: datetime
    completed_at: datetime | None
    rubric: Rubric | None
    rubric_avg: float | None
    threshold: float | None
    meets_threshold: bool | None
    avg_answer_sec: float | None
    quiz_score: int | None


class AssessmentListOut(BaseModel):
    items: list[AssessmentListItem] = Field(description="주차 순")
    graduated_at: datetime | None = Field(description="최종 평가 완료 시각(수료)")
    review_recommended: bool = Field(description="최근 7일 안에 끝낸 회차가 기준 미달이면 true(복습 추천)")
