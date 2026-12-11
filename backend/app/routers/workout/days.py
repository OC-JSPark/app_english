"""하루 세션: 콘텐츠·스텝 저장·녹음·회상·글·S14 출제·Day 완료 + 주간 점검 저장."""

from fastapi import APIRouter, Query, status
from sqlalchemy import text

from app.db import UserDb
from app.routers.workout._db import as_json, current_day_code, dumps, json_call, streak
from app.routers.workout.quizzes import load_quiz
from app.routers.workout.schemas import (
    CompleteIn,
    CompleteOut,
    DayOut,
    DayStartOut,
    JournalIn,
    JournalResult,
    QuizOut,
    RecallIn,
    RecallSaved,
    SpeakingLogIn,
    SpeakingLogResult,
    Step,
    StepIn,
    StepResult,
    WeeklyCheckIn,
    WeeklyCheckResult,
)

router = APIRouter()
DayCode = str


@router.get("/days/{code}")
async def get_day(code: DayCode, db: UserDb, preview: bool = Query(default=False)) -> DayOut:
    """완료한 Day 또는 현재 Day. 미래 Day는 403 DAY_LOCKED(preview=true면 단어·패턴만)."""
    return DayOut.model_validate(
        await json_call(db, "SELECT workout.get_day(:code, :preview)", {"code": code, "preview": preview})
    )


@router.post("/days/{code}/start")
async def start_day(code: DayCode, db: UserDb) -> DayStartOut:
    row = (await db.execute(text("SELECT * FROM workout.start_day(:code)"), {"code": code})).one()
    return DayStartOut.model_validate(row._asdict())


@router.put("/days/{code}/steps/{step}")
async def save_step(code: DayCode, step: Step, body: StepIn, db: UserDb) -> StepResult:
    """state 전체를 덮어쓰고 서버가 완료를 판정한다. 앞 스텝 미완료면 409 STEP_LOCKED."""
    row = (
        await db.execute(
            text(
                "SELECT * FROM workout.save_step(:code, :step, CAST(:state AS jsonb), :delta, :date)"
            ),
            {"code": code, "step": step, "state": dumps(body.state), "delta": body.active_sec_delta,
             "date": body.client_local_date},
        )
    ).one()
    r = row._asdict()
    r["state"] = as_json(r["state"])
    return StepResult.model_validate(r)


@router.post("/days/{code}/speaking-logs", status_code=status.HTTP_201_CREATED)
async def speaking_log(code: DayCode, body: SpeakingLogIn, db: UserDb) -> SpeakingLogResult:
    """녹음 메타데이터(파일은 기기에만). id 기준 멱등."""
    row = (
        await db.execute(
            text(
                "SELECT * FROM workout.log_speaking(:id, :code, :step, :ref_type, :ref_id, "
                "CAST(:meta AS jsonb), :ms, :rating, CAST(:scores AS jsonb), :text_en, :recorded_at)"
            ),
            {
                "id": body.id, "code": code, "step": body.step, "ref_type": body.ref_type,
                "ref_id": body.ref_id, "meta": None if body.meta is None else dumps(body.meta),
                "ms": body.duration_ms, "rating": body.self_rating,
                "scores": None if body.self_scores is None else dumps(body.self_scores),
                "text_en": body.text_en, "recorded_at": body.recorded_at,
            },
        )
    ).one()
    return SpeakingLogResult(id=row.id, created=row.created)


@router.put("/days/{code}/recall")
async def save_recall(code: DayCode, body: RecallIn, db: UserDb) -> RecallSaved:
    saved = (
        await db.execute(
            text("SELECT workout.save_recall(:code, CAST(:items AS jsonb))"),
            {"code": code, "items": dumps([i.model_dump(mode="json") for i in body.items])},
        )
    ).scalar_one()
    return RecallSaved(saved=saved)


@router.put("/days/{code}/journal")
async def save_journal(code: DayCode, body: JournalIn, db: UserDb) -> JournalResult:
    row = (
        await db.execute(
            text("SELECT * FROM workout.save_journal(:code, :body, :unknown, :ted)"),
            {"code": code, "body": body.body_en, "unknown": body.unknown_notes, "ted": body.ted_notes},
        )
    ).one()
    return JournalResult(sentence_count=row.sentence_count, used_lexeme_ids=row.used_lexeme_ids)


@router.post("/days/{code}/final-test", status_code=status.HTTP_201_CREATED)
async def final_test(code: DayCode, db: UserDb) -> QuizOut:
    """S14 문항 생성(PRD 6.3). S1–S13 미완료면 409 STEP_LOCKED. 부를 때마다 새 퀴즈."""
    quiz_id = (
        await db.execute(text("SELECT workout.create_final_test(:code)"), {"code": code})
    ).scalar_one()
    return await load_quiz(db, quiz_id)


@router.post("/days/{code}/complete")
async def complete_day(code: DayCode, body: CompleteIn, db: UserDb) -> CompleteOut:
    """14스텝 완료 확인 후 Day 완료(멱등). 미완료면 409 STEP_INCOMPLETE."""
    row = (
        await db.execute(
            text("SELECT * FROM workout.complete_day(:code, :date)"),
            {"code": code, "date": body.client_local_date},
        )
    ).one()
    return CompleteOut(
        day_code=row.day_code, completed_at=row.completed_at,
        completed_local_date=row.completed_local_date, newly_completed=row.newly_completed,
        next_day_code=await current_day_code(db), streak=await streak(db),
    )


@router.put("/weeks/{week_no}/weekly-check")
async def weekly_check(week_no: int, body: WeeklyCheckIn, db: UserDb) -> WeeklyCheckResult:
    """주간 말하기 점검 저장 + Day 6 완료. 조건 미충족이면 409 CHECK_INCOMPLETE."""
    row = (
        await db.execute(
            text(
                "SELECT * FROM workout.save_weekly_check(:w, :rec, CAST(:roles AS jsonb), :quiz, "
                "CAST(:cando AS jsonb), :goal, :date)"
            ),
            {
                "w": week_no, "rec": body.recitation_rating,
                "roles": dumps(body.roleplay_ratings.model_dump()), "quiz": body.quiz_id,
                "cando": dumps(body.can_do_results), "goal": body.next_goal,
                "date": body.client_local_date,
            },
        )
    ).one()
    return WeeklyCheckResult(
        week_no=row.week_no, day_code=row.day_code, completed_at=row.completed_at,
        newly_completed=row.newly_completed, streak=await streak(db),
    )
