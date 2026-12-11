"""단어장: 목록·상세·앎/모름 표시."""

import uuid
from typing import Literal

from fastapi import APIRouter, Query
from sqlalchemy import text

from app.db import UserDb
from app.errors import ApiError
from app.routers.workout._db import lexeme_pattern
from app.routers.workout.schemas import (
    LexemeDetail,
    LexemeDialogueLine,
    LexemeExample,
    LexemeListItem,
    LexemePage,
    LexemeState,
    MarkIn,
    MarkOut,
)

router = APIRouter()

STATUS_SQL = {
    "new": "s.box IS NULL",
    "learned": "s.box IS NOT NULL",
    "unknown": "s.self_mark = 'unknown'",
    "mastered": "s.box >= 3",
    "due": "s.box IS NOT NULL AND s.next_review_on <= workout._today()",
}


def _status(box: int | None) -> str:
    if box is None:
        return "new"
    return "mastered" if box >= 3 else "learning"


@router.get("/lexemes")
async def list_lexemes(
    db: UserDb,
    kind: Literal["word", "expression"] | None = None,
    level: int | None = Query(default=None, ge=1, le=3),
    status: Literal["new", "learned", "unknown", "mastered", "due"] | None = None,
    q: str | None = Query(default=None, max_length=50),
    page: int = Query(default=1, ge=1, le=1000),
    page_size: int = Query(default=50, ge=1, le=200),
) -> LexemePage:
    where, params = ["true"], {"limit": page_size, "offset": (page - 1) * page_size}
    if kind:
        where.append("l.kind = :kind")
        params["kind"] = kind
    if level:
        where.append("l.level = :level")
        params["level"] = level
    if status:
        where.append(STATUS_SQL[status])
    if q and q.strip():
        like = "%" + q.strip().replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_") + "%"
        where.append("(l.text ILIKE :q OR l.meaning_ko ILIKE :q)")
        params["q"] = like
    rows = (
        await db.execute(
            text(
                f"""
                SELECT l.id, l.code, l.kind, l.text, l.meaning_ko, l.pos, l.level,
                       s.box, s.self_mark, s.next_review_on, count(*) OVER () AS total
                FROM workout.lexemes l
                LEFT JOIN workout.user_lexeme_state s ON s.lexeme_id = l.id AND s.user_id = auth.uid()
                WHERE {" AND ".join(where)}
                ORDER BY l.code
                LIMIT :limit OFFSET :offset
                """
            ),
            params,
        )
    ).all()
    total = rows[0].total if rows else 0
    items = [
        LexemeListItem(
            id=r.id, code=r.code, kind=r.kind, text=r.text, meaning_ko=r.meaning_ko, pos=r.pos,
            level=r.level, box=r.box, self_mark=r.self_mark, next_review_on=r.next_review_on,
            status=_status(r.box),
        )
        for r in rows
    ]
    return LexemePage(
        items=items, total=total, page=page,
        next_page=page + 1 if page * page_size < total else None,
    )


@router.get("/lexemes/{lexeme_id}")
async def get_lexeme(lexeme_id: uuid.UUID, db: UserDb) -> LexemeDetail:
    lx = (
        await db.execute(
            text(
                """
                SELECT l.*, s.box, s.self_mark, s.first_learned_on, s.last_reviewed_on,
                       s.next_review_on, s.mastered_at, s.correct_count, s.wrong_count,
                       s.user_id AS has_state
                FROM workout.lexemes l
                LEFT JOIN workout.user_lexeme_state s ON s.lexeme_id = l.id AND s.user_id = auth.uid()
                WHERE l.id = :id
                """
            ),
            {"id": lexeme_id},
        )
    ).one_or_none()
    if lx is None:
        raise ApiError(404, "NOT_FOUND", "없는 단어입니다.")
    examples = (
        await db.execute(
            text(
                "SELECT sentence_en, sentence_ko, is_primary FROM workout.lexeme_examples "
                "WHERE lexeme_id = :id ORDER BY is_primary DESC, sort"
            ),
            {"id": lexeme_id},
        )
    ).all()
    # 배운(완료한 Day) 대화문 줄 중 이 단어가 나오는 줄
    lines = (
        await db.execute(
            text(
                """
                SELECT DISTINCT w.week_no, l.seq, l.speaker, l.text_en, l.text_ko
                FROM workout.day_dialogue_lines x
                JOIN workout.user_day_progress p ON p.day_id = x.day_id AND p.completed_at IS NOT NULL
                JOIN workout.dialogue_lines l ON l.id = x.dialogue_line_id
                JOIN workout.dialogues g ON g.id = l.dialogue_id
                JOIN workout.weeks w ON w.id = g.week_id
                ORDER BY w.week_no, l.seq
                """
            )
        )
    ).all()
    pat = lexeme_pattern(lx.text)
    matched = [
        LexemeDialogueLine(week_no=r.week_no, seq=r.seq, speaker=r.speaker, text_en=r.text_en,
                           text_ko=r.text_ko)
        for r in lines
        if pat and pat.search(r.text_en)
    ][:20]
    state = None
    if lx.has_state is not None:
        state = LexemeState(
            box=lx.box, self_mark=lx.self_mark, first_learned_on=lx.first_learned_on,
            last_reviewed_on=lx.last_reviewed_on, next_review_on=lx.next_review_on,
            fully_mastered=lx.mastered_at is not None, correct_count=lx.correct_count,
            wrong_count=lx.wrong_count,
        )
    return LexemeDetail(
        id=lx.id, code=lx.code, kind=lx.kind, text=lx.text, ipa=lx.ipa, pos=lx.pos,
        meaning_ko=lx.meaning_ko, level=lx.level, freq_rank=lx.freq_rank, topic=lx.topic,
        examples=[LexemeExample(en=e.sentence_en, ko=e.sentence_ko, is_primary=e.is_primary) for e in examples],
        state=state, dialogue_lines=matched,
    )


@router.patch("/lexemes/{lexeme_id}/mark")
async def mark_lexeme(lexeme_id: uuid.UUID, body: MarkIn, db: UserDb) -> MarkOut:
    row = (
        await db.execute(
            text("SELECT * FROM workout.mark_lexeme(:id, :mark)"), {"id": lexeme_id, "mark": body.mark}
        )
    ).one()
    return MarkOut(lexeme_id=row.lexeme_id, self_mark=row.self_mark)
