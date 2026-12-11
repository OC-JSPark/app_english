"""DB 보안 테스트 공통 준비물.

- admin: 마이그레이션 계정 연결 (테스트 데이터 준비·정리용)
- api:   API 서버 계정 연결 (실제 앱 요청과 같은 권한)
테스트가 만든 사용자는 app_id='dbtest'로 만들고 끝나면 지운다.
"""

import uuid
from collections.abc import Iterator

import psycopg
import pytest
from settings import admin_url, api_url, libpq

TEST_APP = "dbtest"


@pytest.fixture(scope="session")
def admin() -> Iterator[psycopg.Connection]:
    with psycopg.connect(libpq(admin_url()), autocommit=True) as conn:
        conn.execute("DELETE FROM auth.users WHERE app_id = %s", (TEST_APP,))
        yield conn
        conn.execute("DELETE FROM auth.users WHERE app_id = %s", (TEST_APP,))


@pytest.fixture
def api() -> Iterator[psycopg.Connection]:
    """테스트마다 새 연결. 트랜잭션 안에서 실행하고 끝나면 되돌린다."""
    with psycopg.connect(libpq(api_url())) as conn:
        yield conn
        conn.rollback()


def act_as(conn: psycopg.Connection, user_id: uuid.UUID | None) -> None:
    """API 서버가 하는 것과 똑같이 '지금 사용자'를 트랜잭션에 설정한다."""
    conn.execute("SELECT set_config('app.user_id', %s, true)", (str(user_id) if user_id else "",))


@pytest.fixture(scope="session")
def two_users(admin: psycopg.Connection) -> tuple[uuid.UUID, uuid.UUID]:
    ids = []
    for name in ("alice", "bob"):
        row = admin.execute(
            "SELECT auth.create_user(%s, %s, %s)",
            (TEST_APP, f"{name}-{uuid.uuid4().hex[:6]}@example.com", "not-a-real-hash"),
        ).fetchone()
        ids.append(row[0])
    return ids[0], ids[1]


@pytest.fixture
def wdb():
    """workout 테스트용: 픽스처 콘텐츠 + 사용자 2명, API 계정 권한으로 실행, 끝나면 rollback.
    (tests/workout_support.py 참고)"""
    from tests.workout_support import open_workout_db

    yield from open_workout_db()
