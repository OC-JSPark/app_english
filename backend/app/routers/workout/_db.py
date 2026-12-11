"""workout 라우터 공용 DB 도우미."""

import json
import re
from typing import Any

from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession


def as_json(value: Any) -> Any:
    """asyncpg는 text() 쿼리의 jsonb를 문자열로 돌려줄 수 있다."""
    return json.loads(value) if isinstance(value, str) else value


def dumps(value: Any) -> str:
    return json.dumps(value, ensure_ascii=False, default=str)


async def json_call(db: AsyncSession, sql: str, params: dict | None = None) -> Any:
    return as_json((await db.execute(text(sql), params or {})).scalar_one())


async def current_day_code(db: AsyncSession) -> str | None:
    return (
        await db.execute(
            text("SELECT d.code FROM workout.days d WHERE d.id = workout.current_day_id()")
        )
    ).scalar_one_or_none()


async def streak(db: AsyncSession) -> dict[str, int]:
    row = (await db.execute(text("SELECT current_streak, longest_streak FROM workout.streak()"))).one()
    return {"current": row.current_streak, "longest": row.longest_streak}


def lexeme_pattern(lexeme_text: str) -> re.Pattern[str] | None:
    """DB workout._lexeme_regex와 같은 규칙(대소문자 무시, -s/-es/-ed/-d/-ing, 쉼표·빗금 표기)."""
    alts = []
    for part in re.split(r"\s*[,/]\s*", lexeme_text or ""):
        core = re.sub(r"^[^a-z0-9]+|[^a-z0-9]+$", "", part.lower())
        if core:
            alts.append(r"\s+".join(re.escape(w) for w in core.split()))
    if not alts:
        return None
    return re.compile(r"\b(" + "|".join(alts) + r")(s|es|ed|d|ing)?\b", re.IGNORECASE)
