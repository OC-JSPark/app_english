"""DB 연결. 모든 요청은 RLS를 받는 API 계정으로 접속한다.

- `get_user_db`: 로그인한 사용자의 요청. 트랜잭션마다 `app.user_id`를 설정해
  DB의 RLS 정책(`user_id = auth.uid()`)이 '자기 데이터만' 보이게 한다.
- `get_service_db`: 로그인 전 요청(회원가입·로그인). auth.* DB 함수만 호출한다.
"""

from collections.abc import AsyncIterator
from typing import Annotated

from fastapi import Depends
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker, create_async_engine

from app.config import get_settings
from app.deps import CurrentUser

engine = create_async_engine(get_settings().database_url, pool_pre_ping=True)
SessionLocal = async_sessionmaker(engine, expire_on_commit=False)


async def get_service_db() -> AsyncIterator[AsyncSession]:
    async with SessionLocal() as session, session.begin():
        yield session


async def get_user_db(user: CurrentUser) -> AsyncIterator[AsyncSession]:
    async with SessionLocal() as session, session.begin():
        await session.execute(
            text("SELECT set_config('app.user_id', :uid, true)"), {"uid": str(user.user_id)}
        )
        yield session


ServiceDb = Annotated[AsyncSession, Depends(get_service_db)]
UserDb = Annotated[AsyncSession, Depends(get_user_db)]
