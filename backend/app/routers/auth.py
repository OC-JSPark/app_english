"""로그인 API (AUTH_URL = /v1/auth). 계정은 앱(app_id)별로 따로 관리된다."""

import re
import uuid

from fastapi import APIRouter, Response, status
from pydantic import BaseModel, EmailStr, Field
from sqlalchemy import text
from sqlalchemy.exc import IntegrityError

from app.config import get_settings
from app.db import ServiceDb
from app.errors import ApiError, unauthorized
from app.security import (
    DUMMY_HASH,
    create_access_token,
    hash_refresh_token,
    new_refresh_token,
    password_hash,
)

router = APIRouter(prefix="/auth", tags=["auth"])
_PASSWORD_RULE = re.compile(r"^(?=.*[A-Za-z])(?=.*\d).{8,128}$")


class Credentials(BaseModel):
    app_id: str = Field(pattern=r"^[a-z][a-z0-9_]{1,30}$")
    email: EmailStr
    password: str = Field(min_length=8, max_length=128)


class RefreshIn(BaseModel):
    refresh_token: str = Field(min_length=10, max_length=200)


class UserOut(BaseModel):
    id: uuid.UUID
    email: str


class SessionOut(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = "bearer"
    expires_in: int
    user: UserOut


def _check_app(app_id: str) -> None:
    if app_id not in get_settings().app_ids:
        raise ApiError(status.HTTP_400_BAD_REQUEST, "UNKNOWN_APP", "등록되지 않은 앱입니다.")


async def _issue(db: ServiceDb, user_id: uuid.UUID, app_id: str, email: str) -> SessionOut:
    access, expires_in = create_access_token(user_id, app_id)
    raw, hashed, expires_at = new_refresh_token()
    await db.execute(
        text("SELECT auth.issue_refresh_token(:uid, :hash, :exp)"),
        {"uid": user_id, "hash": hashed, "exp": expires_at},
    )
    return SessionOut(
        access_token=access,
        refresh_token=raw,
        expires_in=expires_in,
        user=UserOut(id=user_id, email=email),
    )


@router.post("/signup", status_code=status.HTTP_201_CREATED)
async def signup(body: Credentials, db: ServiceDb) -> SessionOut:
    _check_app(body.app_id)
    if not _PASSWORD_RULE.match(body.password):
        raise ApiError(422, "WEAK_PASSWORD", "비밀번호는 영문과 숫자를 포함해 8자 이상이어야 합니다.")
    try:
        async with db.begin_nested():
            user_id = (
                await db.execute(
                    text("SELECT auth.create_user(:app, :email, :hash)"),
                    {"app": body.app_id, "email": body.email, "hash": password_hash.hash(body.password)},
                )
            ).scalar_one()
    except IntegrityError as exc:
        raise ApiError(status.HTTP_409_CONFLICT, "EMAIL_TAKEN", "이미 가입된 이메일입니다.") from exc
    return await _issue(db, user_id, body.app_id, body.email.lower())


@router.post("/login")
async def login(body: Credentials, db: ServiceDb) -> SessionOut:
    _check_app(body.app_id)
    row = (
        await db.execute(
            text("SELECT user_id, email, password_hash FROM auth.find_credentials(:app, :email)"),
            {"app": body.app_id, "email": body.email},
        )
    ).one_or_none()
    if row is None:
        password_hash.verify(body.password, DUMMY_HASH)
        raise unauthorized("이메일 또는 비밀번호가 올바르지 않습니다.", "INVALID_CREDENTIALS")
    if not password_hash.verify(body.password, row.password_hash):
        raise unauthorized("이메일 또는 비밀번호가 올바르지 않습니다.", "INVALID_CREDENTIALS")
    return await _issue(db, row.user_id, body.app_id, row.email)


@router.post("/refresh")
async def refresh(body: RefreshIn, db: ServiceDb) -> SessionOut:
    raw, new_hash, expires_at = new_refresh_token()
    row = (
        await db.execute(
            text("SELECT user_id, app_id, email FROM auth.rotate_refresh_token(:old, :new, :exp)"),
            {"old": hash_refresh_token(body.refresh_token), "new": new_hash, "exp": expires_at},
        )
    ).one_or_none()
    if row is None:
        raise unauthorized("다시 로그인해 주세요.", "INVALID_REFRESH_TOKEN")
    access, expires_in = create_access_token(row.user_id, row.app_id)
    return SessionOut(
        access_token=access,
        refresh_token=raw,
        expires_in=expires_in,
        user=UserOut(id=row.user_id, email=row.email),
    )


@router.post("/logout", status_code=status.HTTP_204_NO_CONTENT)
async def logout(body: RefreshIn, db: ServiceDb) -> Response:
    await db.execute(
        text("SELECT auth.revoke_refresh_token(:hash)"),
        {"hash": hash_refresh_token(body.refresh_token)},
    )
    return Response(status_code=status.HTTP_204_NO_CONTENT)
