"""월간·최종 말하기 평가 (F22, PRD 2.10): 화면 데이터, 시작(멱등), 저장·완료, 회차 목록.

쓰기는 DB 함수(workout.start_assessment / workout.save_assessment)로만 한다.
녹음 메타데이터는 기존 POST /days/{code}/speaking-logs (step 없음):
  암송 ref_type=dialogue, 롤플레이 ref_type=dialogue_role(meta.role), 인터뷰 ref_type=question(ref_id=질문 id, 20초 이상),
  기준 문장 ref_type=segment(ref_id=benchmark.segment_id)
"""

from fastapi import APIRouter
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession

from app.db import UserDb
from app.routers.workout._db import as_json, dumps, json_call, streak
from app.routers.workout.schemas import (
    AssessmentIn,
    AssessmentListItem,
    AssessmentListOut,
    AssessmentOut,
    AssessmentSaveResult,
    QuizItem,
)

router = APIRouter()


async def _load(db: AsyncSession, week_no: int) -> AssessmentOut:
    out = AssessmentOut.model_validate(await json_call(db, "SELECT workout.get_assessment(:w)", {"w": week_no}))
    if out.quiz and not out.quiz.finished:
        rows = (
            await db.execute(
                text(
                    "SELECT id, seq, item_type, qtype, ref_id, prompt, prompt_ko, audio_text, choices "
                    "FROM workout.quiz_items WHERE quiz_session_id = :q ORDER BY seq"
                ),
                {"q": out.quiz.quiz_id},
            )
        ).all()
        out.quiz_items = [QuizItem.model_validate(r._asdict()) for r in rows]
        out.answered_item_ids = list(
            (
                await db.execute(
                    text("SELECT quiz_item_id FROM workout.quiz_answers WHERE quiz_session_id = :q"),
                    {"q": out.quiz.quiz_id},
                )
            ).scalars()
        )
    return out


@router.get("/weeks/{week_no}/assessment")
async def get_assessment(week_no: int, db: UserDb) -> AssessmentOut:
    """평가 화면 데이터. 평가 Day가 아니면 409 NOT_ASSESSMENT, 아직 못 여는 Day면 403 DAY_LOCKED."""
    return await _load(db, week_no)


@router.post("/weeks/{week_no}/assessment")
async def start_assessment(week_no: int, db: UserDb) -> AssessmentOut:
    """평가 시작(멱등): 인터뷰 질문 출제 + 누적 단어 퀴즈 생성. 이미 시작했으면 그대로 돌려준다."""
    await db.execute(text("SELECT workout.start_assessment(:w)"), {"w": week_no})
    return await _load(db, week_no)


@router.put("/weeks/{week_no}/assessment")
async def save_assessment(week_no: int, body: AssessmentIn, db: UserDb) -> AssessmentSaveResult:
    """루브릭·메모 저장 + Day 6 완료. 녹음·퀴즈가 빠졌으면 409 CHECK_INCOMPLETE(message에 빠진 항목)."""
    row = (
        await db.execute(
            text(
                "SELECT * FROM workout.save_assessment(:w, :rec, CAST(:roles AS jsonb), CAST(:rubric AS jsonb), "
                ":well, :change, :goal, :date)"
            ),
            {
                "w": week_no, "rec": body.recitation_rating,
                "roles": dumps(body.roleplay_ratings.model_dump()), "rubric": dumps(body.rubric),
                "well": body.went_well, "change": body.to_change, "goal": body.next_goal,
                "date": body.client_local_date,
            },
        )
    ).one()
    return AssessmentSaveResult(**row._asdict(), streak=await streak(db))


@router.get("/assessments")
async def list_assessments(db: UserDb) -> AssessmentListOut:
    """평가 회차 목록(기록 탭 S41) + 수료 시각 + 복습 추천 여부."""
    rows = (
        await db.execute(
            text(
                """
                SELECT w.week_no, d.code AS day_code, a.kind, ph.code AS phase_code, w.unit_title,
                       a.started_at, a.completed_at, a.rubric, a.rubric_avg, a.threshold,
                       a.meets_threshold, a.avg_answer_sec, q.score AS quiz_score
                FROM workout.assessments a
                JOIN workout.weeks w ON w.id = a.week_id
                JOIN workout.phases ph ON ph.id = w.phase_id
                JOIN workout.days d ON d.id = a.day_id
                LEFT JOIN workout.quiz_sessions q ON q.id = a.quiz_session_id
                ORDER BY w.week_no
                """
            )
        )
    ).all()
    items = []
    for r in rows:
        data = r._asdict()
        data["rubric"] = as_json(data["rubric"])
        items.append(AssessmentListItem.model_validate(data))
    graduated = next((i.completed_at for i in items if i.kind == "final" and i.completed_at), None)
    recent = (
        await db.execute(
            text(
                "SELECT EXISTS (SELECT 1 FROM workout.assessments a WHERE a.meets_threshold = false "
                "AND a.completed_at > now() - interval '7 days')"
            )
        )
    ).scalar_one()
    return AssessmentListOut(items=items, graduated_at=graduated, review_recommended=recent)
