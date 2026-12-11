"""요청에서 로그인 사용자 꺼내기. 토큰이 없거나 틀리면 401 (DB에 가기 전에 거절)."""

from typing import Annotated

from fastapi import Depends
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from app.errors import unauthorized
from app.security import AccessClaims, decode_access_token

_bearer = HTTPBearer(auto_error=False)


async def get_current_user(
    credentials: Annotated[HTTPAuthorizationCredentials | None, Depends(_bearer)],
) -> AccessClaims:
    if credentials is None:
        raise unauthorized()
    claims = decode_access_token(credentials.credentials)
    if claims is None:
        raise unauthorized("로그인이 만료되었거나 올바르지 않습니다.", "INVALID_TOKEN")
    return claims


CurrentUser = Annotated[AccessClaims, Depends(get_current_user)]
