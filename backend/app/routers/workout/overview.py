"""홈·커리큘럼·주차·통계·기록 (읽기). 큰 응답은 DB 읽기 함수가 JSON 한 번으로 만든다."""

from fastapi import APIRouter, Query
from sqlalchemy import text

from app.db import UserDb
from app.routers.workout._db import json_call
from app.routers.workout.schemas import (
    CurriculumOut,
    HistoryItem,
    HistoryPage,
    HomeOut,
    ReviewRecommendation,
    StatsOut,
    WeekOut,
)

router = APIRouter()
HISTORY_PAGE_SIZE = 20


@router.get("/home")
async def home(db: UserDb) -> HomeOut:
    out = HomeOut.model_validate(await json_call(db, "SELECT workout.get_home()"))
    row = (
        await db.execute(
            text(
                "SELECT w.week_no, a.completed_at, a.completed_at + interval '7 days' AS until "
                "FROM workout.assessments a JOIN workout.weeks w ON w.id = a.week_id "
                "WHERE a.meets_threshold = false AND a.completed_at > now() - interval '7 days' "
                "ORDER BY a.completed_at DESC LIMIT 1"
            )
        )
    ).one_or_none()
    if row:
        out.review_recommendation = ReviewRecommendation(
            week_no=row.week_no, completed_at=row.completed_at, until=row.until
        )
    return out


@router.get("/curriculum")
async def curriculum(db: UserDb) -> CurriculumOut:
    return CurriculumOut.model_validate(await json_call(db, "SELECT workout.get_curriculum()"))


@router.get("/weeks/{week_no}")
async def week(week_no: int, db: UserDb) -> WeekOut:
    return WeekOut.model_validate(
        await json_call(db, "SELECT workout.get_week(:w)", {"w": week_no})
    )


@router.get("/stats")
async def stats(db: UserDb) -> StatsOut:
    return StatsOut.model_validate(await json_call(db, "SELECT workout.get_stats()"))


@router.get("/history")
async def history(db: UserDb, page: int = Query(default=1, ge=1, le=1000)) -> HistoryPage:
    rows = (
        await db.execute(
            text(
                """
                SELECT d.code, w.week_no, d.day_no, d.type, w.unit_title, p.completed_at,
                       p.completed_local_date, p.total_active_sec, p.best_test_score,
                       left(split_part(btrim(j.body_en), E'\\n', 1), 120) AS first_line
                FROM workout.user_day_progress p
                JOIN workout.days d ON d.id = p.day_id
                JOIN workout.weeks w ON w.id = d.week_id
                LEFT JOIN workout.journal_entries j ON j.user_id = p.user_id AND j.day_id = p.day_id
                WHERE p.completed_at IS NOT NULL
                ORDER BY p.completed_at DESC
                LIMIT :limit OFFSET :offset
                """
            ),
            {"limit": HISTORY_PAGE_SIZE + 1, "offset": (page - 1) * HISTORY_PAGE_SIZE},
        )
    ).all()
    items = [
        HistoryItem(
            day_code=r.code, week_no=r.week_no, day_no=r.day_no, type=r.type, unit_title=r.unit_title,
            completed_at=r.completed_at, completed_local_date=r.completed_local_date,
            active_sec=r.total_active_sec, test_score=r.best_test_score,
            journal_first_line=r.first_line or None,
        )
        for r in rows[:HISTORY_PAGE_SIZE]
    ]
    return HistoryPage(items=items, page=page, next_page=page + 1 if len(rows) > HISTORY_PAGE_SIZE else None)
