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


# scope="function": 라우트 함수가 끝나면 **응답을 보내기 전에** 커밋한다.
# 기본값("request")은 응답을 보낸 뒤에 커밋하므로, 앱이 응답을 받자마자 보낸 다음 요청이
# 아직 커밋 안 된 데이터를 못 보는 경쟁 상태가 생긴다(예: 스텝 1 저장 직후 스텝 2가 STEP_LOCKED).
# 커밋 실패도 이렇게 해야 클라이언트에 에러로 전달된다.
ServiceDb = Annotated[AsyncSession, Depends(get_service_db, scope="function")]
UserDb = Annotated[AsyncSession, Depends(get_user_db, scope="function")]
