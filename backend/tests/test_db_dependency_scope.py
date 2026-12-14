"""DB 세션 의존성은 응답을 보내기 **전에** 커밋해야 한다 (DB 없이도 실행되는 테스트).

FastAPI의 yield 의존성 기본 scope("request")는 응답을 보낸 뒤에 정리 코드(커밋)를 실행한다.
그러면 앱이 응답을 받자마자 보낸 다음 요청이 아직 커밋 안 된 데이터를 못 보는 경쟁 상태가 생긴다
(에뮬레이터 통합 테스트에서 스텝 1 저장 직후 스텝 2가 STEP_LOCKED로 실패했던 버그).
"""

from typing import get_args

from app.db import ServiceDb, UserDb, get_service_db, get_user_db
from app.main import app
from fastapi.params import Depends
from fastapi.routing import APIRoute


def _depends(alias) -> Depends:
    return next(a for a in get_args(alias) if isinstance(a, Depends))


def test_db_aliases_commit_before_response():
    assert _depends(UserDb).scope == "function"
    assert _depends(ServiceDb).scope == "function"


def test_every_route_uses_function_scope_for_db():
    """라우트가 별칭 대신 Depends(get_user_db)를 직접 써서 scope를 빠뜨리지 않았는지."""

    def walk(dependant):
        for sub in dependant.dependencies:
            if sub.call in (get_user_db, get_service_db):
                yield sub
            yield from walk(sub)

    def routes(items):
        for r in items:
            if isinstance(r, APIRoute):
                yield r
            elif (inner := getattr(r, "original_router", None)) is not None:  # include_router로 묶인 라우터
                yield from routes(inner.routes)

    found = 0
    for route in routes(app.routes):
        for sub in walk(route.dependant):
            found += 1
            assert sub.scope == "function", f"{route.path}: DB 의존성 scope={sub.scope}"
    assert found > 0
