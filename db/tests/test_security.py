"""공장 DB 보안 규칙 테스트.

규칙
1. 모든 표는 RLS가 켜져 있고(ENABLE) 강제된다(FORCE).
2. 새로 만든 표는 자동으로 잠긴다 (RLS ON + API 계정 권한 없음).
3. PUBLIC(모든 계정)에게 열린 표가 없다.
4. 로그인 없는 요청(app.user_id 없음)은 아무 데이터도 볼 수 없다.
5. 로그인한 사용자는 자기 데이터만 보고, 고칠 때는 DB 함수로만 고친다.
6. API 계정은 비밀번호 해시·토큰 표를 직접 볼 수 없고, 표를 만들 수 없다.
"""

import uuid

import psycopg
import pytest
from psycopg import errors

from tests.conftest import act_as

APP_SCHEMAS = ("auth", "core", "app_security", "workout", "workout_admin")
# alembic이 마이그레이션 기록용으로 쓰는 표 (관리자 전용, public 스키마는 PUBLIC 권한 제거됨)
IGNORED_TABLES = {("public", "alembic_version")}


def _user_tables(admin: psycopg.Connection) -> list[tuple[str, str, bool, bool]]:
    return admin.execute(
        """
        SELECT n.nspname, c.relname, c.relrowsecurity, c.relforcerowsecurity
        FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
        WHERE c.relkind IN ('r', 'p')
          AND n.nspname NOT IN ('pg_catalog', 'information_schema')
          AND n.nspname NOT LIKE 'pg_toast%%'
          AND n.nspname NOT LIKE 'pg_temp%%'
        ORDER BY 1, 2
        """
    ).fetchall()


def test_every_table_has_forced_rls(admin):
    tables = [t for t in _user_tables(admin) if (t[0], t[1]) not in IGNORED_TABLES]
    assert tables, "검사할 표가 없습니다. 마이그레이션이 적용됐는지 확인하세요."
    unlocked = [f"{s}.{t}" for s, t, rls, force in tables if not (rls and force)]
    assert unlocked == [], f"RLS가 꺼져 있거나 강제되지 않은 표: {unlocked}"


def test_new_table_is_locked_automatically(admin):
    api_user = admin.execute("SELECT current_setting('is_superuser')").fetchone()
    assert api_user[0] == "on", "이 테스트는 관리자(마이그레이션) 계정으로 실행해야 합니다."
    from settings import role_name

    api = role_name("APP_API_DB_USER")
    with admin.transaction(force_rollback=True):
        admin.execute("CREATE TABLE core.zz_probe (id int, user_id uuid)")
        rls, force = admin.execute(
            "SELECT relrowsecurity, relforcerowsecurity FROM pg_class "
            "WHERE oid = 'core.zz_probe'::regclass"
        ).fetchone()
        assert rls and force, "새 표에 RLS가 자동으로 켜지지 않았습니다."
        for priv in ("SELECT", "INSERT", "UPDATE", "DELETE"):
            allowed = admin.execute(
                "SELECT has_table_privilege(%s, 'core.zz_probe', %s)", (api, priv)
            ).fetchone()[0]
            assert not allowed, f"새 표에 {priv} 권한이 자동으로 열렸습니다."


def test_no_table_is_granted_to_public(admin):
    rows = admin.execute(
        """
        SELECT table_schema, table_name, privilege_type
        FROM information_schema.role_table_grants
        WHERE grantee = 'PUBLIC' AND table_schema = ANY(%s)
        """,
        (list(APP_SCHEMAS) + ["public"],),
    ).fetchall()
    assert rows == []


def test_anonymous_request_sees_nothing(api, two_users):
    act_as(api, None)
    assert api.execute("SELECT count(*) FROM core.profiles").fetchone()[0] == 0
    assert api.execute("SELECT count(*) FROM auth.users").fetchone()[0] == 0


def test_user_sees_and_updates_only_own_rows(api, two_users):
    alice, bob = two_users
    act_as(api, alice)
    rows = api.execute("SELECT user_id FROM core.profiles").fetchall()
    assert [r[0] for r in rows] == [alice]

    # 직접 UPDATE 권한은 없다(0002). 프로필 변경은 core.update_my_profile 함수로만.
    with pytest.raises(errors.InsufficientPrivilege):
        api.execute("UPDATE core.profiles SET display_name = 'hacked' WHERE user_id = %s", (bob,))
    api.rollback()
    act_as(api, alice)
    row = api.execute("SELECT * FROM core.update_my_profile('Alice')").fetchone()
    assert row == (alice, "Alice")
    act_as(api, bob)
    assert api.execute("SELECT display_name FROM core.profiles").fetchone()[0] != "Alice"


def test_api_cannot_read_secrets(api, two_users):
    act_as(api, two_users[0])
    with pytest.raises(errors.InsufficientPrivilege):
        api.execute("SELECT password_hash FROM auth.users")
    api.rollback()
    with pytest.raises(errors.InsufficientPrivilege):
        api.execute("SELECT * FROM auth.refresh_tokens")


def test_api_cannot_create_or_delete(api, two_users):
    with pytest.raises(errors.InsufficientPrivilege):
        api.execute("CREATE TABLE core.evil (id int)")
    api.rollback()
    act_as(api, two_users[0])
    with pytest.raises(errors.InsufficientPrivilege):
        api.execute("DELETE FROM core.profiles")


def test_refresh_token_rotation_and_reuse_detection(api, two_users):
    alice = two_users[0]
    old, new, newer = (uuid.uuid4().hex for _ in range(3))
    api.execute(
        "SELECT auth.issue_refresh_token(%s, %s, now() + interval '1 day')", (alice, old)
    )
    rotated = api.execute(
        "SELECT * FROM auth.rotate_refresh_token(%s, %s, now() + interval '1 day')", (old, new)
    ).fetchall()
    assert len(rotated) == 1 and rotated[0][0] == alice

    # 이미 쓴 토큰을 다시 쓰면(탈취 의심) 실패하고, 새 토큰까지 모두 폐기된다.
    reused = api.execute(
        "SELECT * FROM auth.rotate_refresh_token(%s, %s, now() + interval '1 day')", (old, newer)
    ).fetchall()
    assert reused == []
    after = api.execute(
        "SELECT * FROM auth.rotate_refresh_token(%s, %s, now() + interval '1 day')", (new, newer)
    ).fetchall()
    assert after == []
