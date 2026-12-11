"""공통 계정 함수: 프로필 변경·계정 삭제를 DB 함수로만

Revision ID: 0002
Revises: 0001
Create Date: 2026-12-11

공장 규칙 (CLAUDE.md 참고):
- 새 표는 자동으로 RLS가 켜지고 아무 권한도 없다. 필요한 권한만 GRANT로 직접 연다.
- 사용자 데이터 표에는 반드시 user_id 컬럼 + `user_id = auth.uid()` 정책을 만든다.
- 이 파일을 만든 뒤 db/tests에 보안 테스트를 추가한다.

이 마이그레이션이 바꾸는 것
1. core.profiles 직접 UPDATE 권한·정책 회수 → core.update_my_profile(text) 함수로만 변경
2. auth.delete_my_account(): 로그인한 본인의 auth.users 행 삭제(관련 데이터는 ON DELETE CASCADE)
3. 공통 예외 형식: RAISE ... USING ERRCODE = 'P0001', MESSAGE = '<에러 코드>', DETAIL = '<한국어 안내>'
   API 서버는 MESSAGE(에러 코드)를 보고 HTTP 상태로 바꾼다(backend/app/errors.py).
"""

from collections.abc import Sequence

from alembic import op
from settings import role_name

revision: str = "0002"
down_revision: str | Sequence[str] | None = "0001"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    api = role_name("APP_API_DB_USER")
    op.execute(
        r"""
        -- 1. 프로필 직접 수정 금지
        REVOKE UPDATE ON core.profiles FROM __API__;
        DROP POLICY profiles_update_self ON core.profiles;

        -- 공통 에러 발생 함수 (core/auth/앱 스키마가 같이 쓴다)
        CREATE FUNCTION core.raise_error(p_code text, p_message text)
        RETURNS void
        LANGUAGE plpgsql
        SET search_path = pg_catalog, pg_temp
        AS $$
        BEGIN
          RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = p_code, DETAIL = p_message;
        END;
        $$;

        -- 지금 로그인한 사용자 id. 없으면 UNAUTHENTICATED 예외.
        CREATE FUNCTION core.require_uid()
        RETURNS uuid
        LANGUAGE plpgsql STABLE
        SET search_path = pg_catalog, pg_temp
        AS $$
        DECLARE
          v_uid uuid := auth.uid();
        BEGIN
          IF v_uid IS NULL THEN
            PERFORM core.raise_error('UNAUTHENTICATED', '로그인이 필요합니다.');
          END IF;
          RETURN v_uid;
        END;
        $$;

        -- 2. 내 프로필 이름 바꾸기
        CREATE FUNCTION core.update_my_profile(p_display_name text)
        RETURNS TABLE (user_id uuid, display_name text)
        LANGUAGE plpgsql SECURITY DEFINER
        SET search_path = pg_catalog, pg_temp
        AS $$
        DECLARE
          v_uid uuid := core.require_uid();
          v_name text := btrim(coalesce(p_display_name, ''));
        BEGIN
          IF length(v_name) NOT BETWEEN 1 AND 40 THEN
            PERFORM core.raise_error('INVALID_INPUT', '이름은 1–40자로 입력해 주세요.');
          END IF;
          RETURN QUERY
            UPDATE core.profiles p SET display_name = v_name
            WHERE p.user_id = v_uid
            RETURNING p.user_id, p.display_name;
          IF NOT FOUND THEN
            PERFORM core.raise_error('NOT_FOUND', '프로필이 없습니다.');
          END IF;
        END;
        $$;

        -- 3. 계정 삭제 (본인만). 관련 데이터는 FK ON DELETE CASCADE로 함께 지워진다.
        CREATE FUNCTION auth.delete_my_account()
        RETURNS boolean
        LANGUAGE plpgsql SECURITY DEFINER
        SET search_path = pg_catalog, pg_temp
        AS $$
        DECLARE
          v_uid uuid := core.require_uid();
        BEGIN
          DELETE FROM auth.users u WHERE u.id = v_uid;
          RETURN FOUND;
        END;
        $$;

        REVOKE ALL ON FUNCTION
          core.raise_error(text, text),
          core.require_uid(),
          core.update_my_profile(text),
          auth.delete_my_account()
        FROM PUBLIC;
        GRANT EXECUTE ON FUNCTION
          core.raise_error(text, text),
          core.require_uid(),
          core.update_my_profile(text),
          auth.delete_my_account()
        TO __API__;
        """.replace("__API__", api)
    )


def downgrade() -> None:
    api = role_name("APP_API_DB_USER")
    op.execute(
        r"""
        DROP FUNCTION IF EXISTS auth.delete_my_account();
        DROP FUNCTION IF EXISTS core.update_my_profile(text);
        DROP FUNCTION IF EXISTS core.require_uid();
        DROP FUNCTION IF EXISTS core.raise_error(text, text);
        CREATE POLICY profiles_update_self ON core.profiles
          FOR UPDATE TO __API__ USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());
        GRANT UPDATE (display_name) ON core.profiles TO __API__;
        """.replace("__API__", api)
    )
