"""공통 Data API: 내 프로필·계정 (DATA_API_URL = /v1).

새 Data API도 이 모양을 따른다:
- DB 세션은 반드시 `UserDb`를 쓴다 → 로그인 필수 + RLS로 자기 데이터만.
- 쓰기는 DB 함수(SECURITY DEFINER)로만 한다. API 계정에는 표 쓰기 권한이 없다.
"""

import uuid

from fastapi import APIRouter, Response, status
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
    """DB 함수 core.update_my_profile 경유 (직접 UPDATE 권한 없음)"""
    row = (
        await db.execute(
            text("SELECT user_id, display_name FROM core.update_my_profile(:name)"),
            {"name": body.display_name},
        )
    ).one()
    return ProfileOut(user_id=row.user_id, display_name=row.display_name)


@router.delete("", status_code=status.HTTP_204_NO_CONTENT)
async def delete_account(db: UserDb) -> Response:
    """계정과 모든 데이터 영구 삭제 (auth.delete_my_account → ON DELETE CASCADE)"""
    await db.execute(text("SELECT auth.delete_my_account()"))
    return Response(status_code=status.HTTP_204_NO_CONTENT)
