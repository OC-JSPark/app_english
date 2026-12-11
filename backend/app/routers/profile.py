"""Data API 예시: 내 프로필 (DATA_API_URL = /v1).

새 Data API도 이 모양을 따른다:
- DB 세션은 반드시 `UserDb`를 쓴다 → 로그인 필수 + RLS로 자기 데이터만.
- SQL에 user_id 조건을 적어도 되지만, 빠뜨려도 RLS가 남의 데이터를 막아 준다.
"""

import uuid

from fastapi import APIRouter, status
from pydantic import BaseModel, Field
from sqlalchemy import text

from app.db import UserDb
from app.errors import ApiError

router = APIRouter(prefix="/me", tags=["data"])


class ProfileOut(BaseModel):
    user_id: uuid.UUID
    display_name: str | None


class ProfileUpdate(BaseModel):
    display_name: str = Field(min_length=1, max_length=40)


@router.get("/profile")
async def get_profile(db: UserDb) -> ProfileOut:
    row = (
        await db.execute(text("SELECT user_id, display_name FROM core.profiles"))
    ).one_or_none()
    if row is None:
        raise ApiError(status.HTTP_404_NOT_FOUND, "NOT_FOUND", "프로필이 없습니다.")
    return ProfileOut(user_id=row.user_id, display_name=row.display_name)


@router.patch("/profile")
async def update_profile(body: ProfileUpdate, db: UserDb) -> ProfileOut:
    row = (
        await db.execute(
            text(
                "UPDATE core.profiles SET display_name = :name "
                "WHERE user_id = auth.uid() RETURNING user_id, display_name"
            ),
            {"name": body.display_name},
        )
    ).one_or_none()
    if row is None:
        raise ApiError(status.HTTP_404_NOT_FOUND, "NOT_FOUND", "프로필이 없습니다.")
    return ProfileOut(user_id=row.user_id, display_name=row.display_name)
