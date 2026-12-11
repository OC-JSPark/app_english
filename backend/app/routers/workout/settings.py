"""설정 GET/PUT /v1/workout/settings"""

from decimal import Decimal

from fastapi import APIRouter
from sqlalchemy import text

from app.db import UserDb
from app.routers.workout.schemas import SettingsIn, SettingsOut

router = APIRouter()


async def _read(db: UserDb) -> SettingsOut:
    row = (
        await db.execute(
            text(
                "SELECT nickname, subtitle_pref, tts_rate, drill_auto, gap_factor, timezone, onboarded_at "
                "FROM workout.user_settings"
            )
        )
    ).one_or_none()
    if row is None:
        return SettingsOut(nickname=None, subtitle_pref="auto", tts_rate=1.0, drill_auto=False,
                           gap_factor=1.5, timezone="Asia/Seoul", onboarded=False, onboarded_at=None)
    return SettingsOut(
        nickname=row.nickname, subtitle_pref=row.subtitle_pref, tts_rate=float(row.tts_rate),
        drill_auto=row.drill_auto, gap_factor=float(row.gap_factor), timezone=row.timezone,
        onboarded=row.onboarded_at is not None, onboarded_at=row.onboarded_at,
    )


@router.get("/settings")
async def get_settings(db: UserDb) -> SettingsOut:
    return await _read(db)


@router.put("/settings")
async def put_settings(body: SettingsIn, db: UserDb) -> SettingsOut:
    """보낸 필드만 바뀐다."""
    await db.execute(
        text(
            "SELECT workout.save_settings(:nickname, :subtitle, :tts, :auto, :gap, :tz, :onboarded)"
        ),
        {
            "nickname": body.nickname,
            "subtitle": body.subtitle_pref,
            "tts": None if body.tts_rate is None else Decimal(str(body.tts_rate)),
            "auto": body.drill_auto,
            "gap": None if body.gap_factor is None else Decimal(str(body.gap_factor)),
            "tz": body.timezone,
            "onboarded": body.onboarded,
        },
    )
    return await _read(db)
