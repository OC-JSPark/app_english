"""비밀번호 해시(pwdlib/Argon2)와 토큰(PyJWT) 처리"""

import hashlib
import secrets
import uuid
from dataclasses import dataclass
from datetime import UTC, datetime, timedelta

import jwt
from jwt.exceptions import InvalidTokenError
from pwdlib import PasswordHash

from app.config import get_settings

ALGORITHM = "HS256"
password_hash = PasswordHash.recommended()
# 없는 이메일로 로그인해도 같은 시간이 걸리도록 검증할 가짜 해시
DUMMY_HASH = password_hash.hash("dummy-password-for-timing")


@dataclass(frozen=True)
class AccessClaims:
    user_id: uuid.UUID
    app_id: str


def create_access_token(user_id: uuid.UUID, app_id: str) -> tuple[str, int]:
    settings = get_settings()
    ttl = timedelta(minutes=settings.jwt_access_ttl_minutes)
    now = datetime.now(UTC)
    payload = {"sub": str(user_id), "app": app_id, "typ": "access", "iat": now, "exp": now + ttl}
    token = jwt.encode(payload, settings.jwt_secret.get_secret_value(), algorithm=ALGORITHM)
    return token, int(ttl.total_seconds())


def decode_access_token(token: str) -> AccessClaims | None:
    try:
        payload = jwt.decode(
            token,
            get_settings().jwt_secret.get_secret_value(),
            algorithms=[ALGORITHM],
            options={"require": ["exp", "sub", "app", "typ"]},
        )
        if payload["typ"] != "access":
            return None
        return AccessClaims(user_id=uuid.UUID(payload["sub"]), app_id=payload["app"])
    except (InvalidTokenError, ValueError):
        return None


def new_refresh_token() -> tuple[str, str, datetime]:
    """(앱에 줄 원본 토큰, DB에 저장할 해시, 만료 시각)"""
    raw = secrets.token_urlsafe(32)
    expires = datetime.now(UTC) + timedelta(days=get_settings().jwt_refresh_ttl_days)
    return raw, hash_refresh_token(raw), expires


def hash_refresh_token(raw: str) -> str:
    return hashlib.sha256(raw.encode()).hexdigest()
