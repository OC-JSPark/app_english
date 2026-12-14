"""로그인 전 전용 auth 함수에 가드: 로그인한(app.user_id가 설정된) 트랜잭션에서는 거부

Revision ID: 0007
Revises: 0006
Create Date: 2026-12-14

공장 규칙 (CLAUDE.md 참고):
- 새 표는 자동으로 RLS가 켜지고 아무 권한도 없다. 필요한 권한만 GRANT로 직접 연다.
- 사용자 데이터 표에는 반드시 user_id 컬럼 + `user_id = auth.uid()` 정책을 만든다.
- 이 파일을 만든 뒤 db/tests에 보안 테스트를 추가한다.

auth.create_user / auth.find_credentials / auth.issue_refresh_token은 사용자 id·이메일을 인자로 받는다.
회원가입·로그인 흐름(서버의 get_service_db = app.user_id 없음) 전용이므로, 로그인한 사용자의 트랜잭션
(get_user_db가 app.user_id를 설정함)에서 불리면 FORBIDDEN으로 거부한다. (심층 방어: API 계정으로
임의 SQL이 실행되더라도 로그인 세션에서 다른 사용자의 refresh token을 만들 수 없게)
시그니처·반환형·권한은 그대로다.
"""

from collections.abc import Sequence

from alembic import op

revision: str = "0007"
down_revision: str | Sequence[str] | None = "0006"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

UPGRADE = r"""
CREATE FUNCTION auth.require_pre_login() RETURNS void
LANGUAGE plpgsql STABLE
SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
  IF auth.uid() IS NOT NULL THEN
    PERFORM core.raise_error('FORBIDDEN', '로그인 전 흐름에서만 쓸 수 있는 함수입니다.');
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION auth.require_pre_login() FROM PUBLIC;

CREATE OR REPLACE FUNCTION auth.create_user(p_app_id text, p_email text, p_password_hash text)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_id uuid;
BEGIN
  PERFORM auth.require_pre_login();
  INSERT INTO auth.users (app_id, email, password_hash)
  VALUES (p_app_id, lower(trim(p_email)), p_password_hash)
  RETURNING id INTO v_id;
  INSERT INTO core.profiles (user_id) VALUES (v_id);
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION auth.find_credentials(p_app_id text, p_email text)
RETURNS TABLE (user_id uuid, email text, password_hash text)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
  PERFORM auth.require_pre_login();
  RETURN QUERY
    SELECT u.id, u.email, u.password_hash FROM auth.users u
    WHERE u.app_id = p_app_id AND lower(u.email) = lower(trim(p_email));
END;
$$;

CREATE OR REPLACE FUNCTION auth.issue_refresh_token(
  p_user_id uuid, p_token_hash text, p_expires_at timestamptz)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
  PERFORM auth.require_pre_login();
  INSERT INTO auth.refresh_tokens (user_id, token_hash, expires_at)
  VALUES (p_user_id, p_token_hash, p_expires_at);
END;
$$;
"""

DOWNGRADE = r"""
CREATE OR REPLACE FUNCTION auth.create_user(p_app_id text, p_email text, p_password_hash text)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_id uuid;
BEGIN
  INSERT INTO auth.users (app_id, email, password_hash)
  VALUES (p_app_id, lower(trim(p_email)), p_password_hash)
  RETURNING id INTO v_id;
  INSERT INTO core.profiles (user_id) VALUES (v_id);
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION auth.find_credentials(p_app_id text, p_email text)
RETURNS TABLE (user_id uuid, email text, password_hash text)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
  RETURN QUERY
    SELECT u.id, u.email, u.password_hash FROM auth.users u
    WHERE u.app_id = p_app_id AND lower(u.email) = lower(trim(p_email));
END;
$$;

CREATE OR REPLACE FUNCTION auth.issue_refresh_token(
  p_user_id uuid, p_token_hash text, p_expires_at timestamptz)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
  INSERT INTO auth.refresh_tokens (user_id, token_hash, expires_at)
  VALUES (p_user_id, p_token_hash, p_expires_at);
END;
$$;

DROP FUNCTION IF EXISTS auth.require_pre_login();
"""


def upgrade() -> None:
    op.execute(UPGRADE)


def downgrade() -> None:
    op.execute(DOWNGRADE)
