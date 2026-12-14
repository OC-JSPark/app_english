"""퀴즈: 복습(srs)·주간(weekly) 출제, 답 채점, 끝내기, 끝낸 뒤 다시 보기(정답·해설).

S14 출제는 days.py(final-test), 월간 누적 퀴즈는 assessments.py(평가 시작 때 함께 만든다).
"""

import uuid

from fastapi import APIRouter, status
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession

from app.db import UserDb
from app.routers.workout.schemas import (
    AnswerIn,
    AnswerOut,
    FinishOut,
    QuizCreateIn,
    QuizItem,
    QuizOut,
    QuizReviewItem,
    QuizReviewOut,
)

router = APIRouter()


async def load_quiz(db: AsyncSession, quiz_id: uuid.UUID) -> QuizOut:
    """문항 조회. 정답 위치(correct_index)는 API 계정이 볼 수 없는 컬럼이라 응답에도 없다."""
    kind = (
        await db.execute(text("SELECT kind FROM workout.quiz_sessions WHERE id = :q"), {"q": quiz_id})
    ).scalar_one()
    rows = (
        await db.execute(
            text(
                "SELECT id, seq, item_type, qtype, ref_id, prompt, prompt_ko, audio_text, choices "
                "FROM workout.quiz_items WHERE quiz_session_id = :q ORDER BY seq"
            ),
            {"q": quiz_id},
        )
    ).all()
    items = [QuizItem.model_validate(r._asdict()) for r in rows]
    return QuizOut(quiz_id=quiz_id, kind=kind, total=len(items), items=items)


@router.post("/quizzes", status_code=status.HTTP_201_CREATED)
async def create_quiz(body: QuizCreateIn, db: UserDb) -> QuizOut:
    quiz_id = (
        await db.execute(
            text("SELECT workout.create_quiz(:kind, :week)"), {"kind": body.kind, "week": body.week_no}
        )
    ).scalar_one()
    return await load_quiz(db, quiz_id)


@router.post("/quizzes/{quiz_id}/answers")
async def answer(quiz_id: uuid.UUID, body: AnswerIn, db: UserDb) -> AnswerOut:
    row = (
        await db.execute(
            text("SELECT * FROM workout.answer_quiz(:q, :item, :chosen)"),
            {"q": quiz_id, "item": body.item_id, "chosen": body.chosen_index},
        )
    ).one()
    return AnswerOut.model_validate(row._asdict())


@router.post("/quizzes/{quiz_id}/finish")
async def finish(quiz_id: uuid.UUID, db: UserDb) -> FinishOut:
    row = (await db.execute(text("SELECT * FROM workout.finish_quiz(:q)"), {"q": quiz_id})).one()
    return FinishOut(quiz_id=quiz_id, **row._asdict())


@router.get("/quizzes/{quiz_id}/review")
async def review(quiz_id: uuid.UUID, db: UserDb) -> QuizReviewOut:
    """끝낸 퀴즈의 문항별 내 답·정답·해설. 안 끝났으면 409 QUIZ_NOT_FINISHED, 남의 퀴즈는 404."""
    rows = (await db.execute(text("SELECT * FROM workout.quiz_review(:q)"), {"q": quiz_id})).all()
    s = (
        await db.execute(
            text("SELECT kind, total, correct, score FROM workout.quiz_sessions WHERE id = :q"), {"q": quiz_id}
        )
    ).one()
    items = [QuizReviewItem.model_validate(r._asdict()) for r in rows]
    return QuizReviewOut(
        quiz_id=quiz_id, kind=s.kind, total=s.total or len(items), correct=s.correct or 0,
        score=s.score or 0, items=items,
    )
