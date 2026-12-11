"""공장 기반: 보안 기본값, API 계정, 로그인 표·함수, 공통 프로필 표

Revision ID: 0001
Revises:
Create Date: 2026-12-11

이 마이그레이션이 만드는 것
1. 보안 기본값
   - public 스키마·DB에 대한 PUBLIC(모든 계정) 권한 제거
   - 앞으로 만드는 표·함수도 기본으로 아무에게도 열리지 않게(ALTER DEFAULT PRIVILEGES)
   - 새 표가 생기면 자동으로 RLS를 켜고 강제하는 이벤트 트리거
2. API 서버 전용 DB 계정(APP_API_DB_USER): RLS를 우회할 수 없는 제한된 계정
3. auth 스키마: 사용자·refresh token 표. API 계정은 표를 직접 못 보고, 아래 DB 함수로만 다룬다.
4. core 스키마: 모든 앱 공통 프로필 표 (자기 데이터만 RLS)
"""

from collections.abc import Sequence

from alembic import op
from settings import env, role_name

revision: str = "0001"
down_revision: str | Sequence[str] | None = None
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def _literal(value: str) -> str:
    """SQL 문자열 리터럴 (작은따옴표 이스케이프)"""
    return "'" + value.replace("'", "''") + "'"


def upgrade() -> None:
    api = role_name("APP_API_DB_USER")
    api_password = _literal(env("APP_API_DB_PASSWORD"))

    # ── 1. 보안 기본값 ────────────────────────────────────────────
    op.execute(
        """
        REVOKE ALL ON SCHEMA public FROM PUBLIC;
        DO $$ BEGIN
          EXECUTE format('REVOKE ALL ON DATABASE %I FROM PUBLIC', current_database());
        END $$;

        -- 마이그레이션 계정이 앞으로 만드는 객체는 기본적으로 아무에게도 열리지 않는다.
        ALTER DEFAULT PRIVILEGES REVOKE ALL ON TABLES FROM PUBLIC;
        ALTER DEFAULT PRIVILEGES REVOKE ALL ON SEQUENCES FROM PUBLIC;
        ALTER DEFAULT PRIVILEGES REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;

        CREATE SCHEMA app_security;
        REVOKE ALL ON SCHEMA app_security FROM PUBLIC;

        -- 새 표가 만들어지면 즉시 RLS를 켜고(ENABLE) 소유자에게도 강제(FORCE)한다.
        -- → 정책(POLICY)을 만들기 전까지 그 표는 아무도 읽고 쓸 수 없다.
        CREATE FUNCTION app_security.enforce_rls_on_new_tables()
        RETURNS event_trigger
        LANGUAGE plpgsql
        AS $$
        DECLARE
          obj record;
        BEGIN
          FOR obj IN
            SELECT * FROM pg_event_trigger_ddl_commands()
            WHERE object_type IN ('table', 'partitioned table')
          LOOP
            EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY', obj.object_identity);
            EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY', obj.object_identity);
          END LOOP;
        END;
        $$;

        CREATE EVENT TRIGGER enforce_rls_on_new_tables
          ON ddl_command_end
          WHEN TAG IN ('CREATE TABLE', 'CREATE TABLE AS', 'SELECT INTO')
          EXECUTE FUNCTION app_security.enforce_rls_on_new_tables();
        """
    )

    # ── 2. API 서버 전용 계정 ─────────────────────────────────────
    op.execute(
        f"""
        DO $$ BEGIN
          IF EXISTS (SELECT FROM pg_roles WHERE rolname = '{api}') THEN
            ALTER ROLE {api} WITH LOGIN PASSWORD {api_password}
              NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
          ELSE
            CREATE ROLE {api} WITH LOGIN PASSWORD {api_password}
              NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS;
          END IF;
          EXECUTE format('GRANT CONNECT ON DATABASE %I TO {api}', current_database());
        END $$;
        """
    )

    # ── 3. auth: 사용자·토큰 ──────────────────────────────────────
    op.execute(
        f"""
        CREATE SCHEMA auth;
        REVOKE ALL ON SCHEMA auth FROM PUBLIC;
        GRANT USAGE ON SCHEMA auth TO {api};

        -- 지금 요청한 사용자 id. API 서버가 트랜잭션마다 SET LOCAL app.user_id 로 넣는다.
        -- 로그인 없는 요청이면 NULL → RLS 정책에 걸려 아무 행도 보이지 않는다.
        CREATE FUNCTION auth.uid() RETURNS uuid
        LANGUAGE sql STABLE
        AS $$ SELECT nullif(current_setting('app.user_id', true), '')::uuid $$;
        GRANT EXECUTE ON FUNCTION auth.uid() TO {api};

        CREATE TABLE auth.users (
          id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
          app_id        text NOT NULL CHECK (app_id ~ '^[a-z][a-z0-9_]{{1,30}}$'),
          email         text NOT NULL CHECK (length(email) BETWEEN 3 AND 254),
          password_hash text NOT NULL,
          created_at    timestamptz NOT NULL DEFAULT now(),
          updated_at    timestamptz NOT NULL DEFAULT now()
        );
        -- 계정은 앱별로 따로 (같은 이메일이라도 앱이 다르면 다른 계정)
        CREATE UNIQUE INDEX users_app_email_key ON auth.users (app_id, lower(email));

        CREATE TABLE auth.refresh_tokens (
          id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
          user_id     uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
          token_hash  text NOT NULL UNIQUE,
          expires_at  timestamptz NOT NULL,
          revoked_at  timestamptz,
          replaced_by uuid REFERENCES auth.refresh_tokens(id) ON DELETE SET NULL,
          created_at  timestamptz NOT NULL DEFAULT now()
        );
        CREATE INDEX refresh_tokens_user_idx ON auth.refresh_tokens (user_id);

        -- 자기 계정 행만, 비밀번호 해시를 뺀 컬럼만 읽을 수 있다.
        CREATE POLICY users_select_self ON auth.users
          FOR SELECT TO {api} USING (id = auth.uid());
        GRANT SELECT (id, app_id, email, created_at) ON auth.users TO {api};
        -- auth.refresh_tokens: 정책·권한 없음 → API 계정은 직접 접근 불가 (아래 함수로만)
        """
    )

    # ── 4. core: 공통 프로필 ──────────────────────────────────────
    op.execute(
        f"""
        CREATE SCHEMA core;
        REVOKE ALL ON SCHEMA core FROM PUBLIC;
        GRANT USAGE ON SCHEMA core TO {api};

        CREATE FUNCTION core.touch_updated_at() RETURNS trigger
        LANGUAGE plpgsql
        AS $$ BEGIN NEW.updated_at := now(); RETURN NEW; END; $$;

        CREATE TABLE core.profiles (
          user_id      uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
          display_name text CHECK (length(display_name) <= 40),
          created_at   timestamptz NOT NULL DEFAULT now(),
          updated_at   timestamptz NOT NULL DEFAULT now()
        );
        CREATE TRIGGER profiles_touch_updated_at
          BEFORE UPDATE ON core.profiles
          FOR EACH ROW EXECUTE FUNCTION core.touch_updated_at();

        CREATE POLICY profiles_select_self ON core.profiles
          FOR SELECT TO {api} USING (user_id = auth.uid());
        CREATE POLICY profiles_update_self ON core.profiles
          FOR UPDATE TO {api} USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());
        GRANT SELECT ON core.profiles TO {api};
        GRANT UPDATE (display_name) ON core.profiles TO {api};
        """
    )

    # ── 5. 로그인용 DB 함수 (SECURITY DEFINER: 정해진 일만 대신 해 준다) ─────
    op.execute(
        f"""
        -- 회원가입: 사용자 + 프로필 생성. 이메일 중복이면 unique_violation(23505).
        CREATE FUNCTION auth.create_user(p_app_id text, p_email text, p_password_hash text)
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

        -- 로그인: 이메일로 사용자 id와 비밀번호 해시를 찾는다(검증은 API 서버가 함).
        CREATE FUNCTION auth.find_credentials(p_app_id text, p_email text)
        RETURNS TABLE (user_id uuid, email text, password_hash text)
        LANGUAGE sql STABLE SECURITY DEFINER
        SET search_path = pg_catalog, pg_temp
        AS $$
          SELECT u.id, u.email, u.password_hash FROM auth.users u
          WHERE u.app_id = p_app_id AND lower(u.email) = lower(trim(p_email))
        $$;

        CREATE FUNCTION auth.issue_refresh_token(
          p_user_id uuid, p_token_hash text, p_expires_at timestamptz)
        RETURNS void
        LANGUAGE sql SECURITY DEFINER
        SET search_path = pg_catalog, pg_temp
        AS $$
          INSERT INTO auth.refresh_tokens (user_id, token_hash, expires_at)
          VALUES (p_user_id, p_token_hash, p_expires_at)
        $$;

        -- refresh token 교체(rotation). 이미 쓴 토큰이 다시 오면 탈취로 보고
        -- 그 사용자의 토큰을 모두 폐기한다. 성공하면 사용자 정보 1행, 실패하면 0행.
        CREATE FUNCTION auth.rotate_refresh_token(
          p_old_hash text, p_new_hash text, p_expires_at timestamptz)
        RETURNS TABLE (user_id uuid, app_id text, email text)
        LANGUAGE plpgsql SECURITY DEFINER
        SET search_path = pg_catalog, pg_temp
        AS $$
        DECLARE
          v_old auth.refresh_tokens%ROWTYPE;
          v_new_id uuid;
        BEGIN
          SELECT * INTO v_old FROM auth.refresh_tokens t
          WHERE t.token_hash = p_old_hash FOR UPDATE;

          IF NOT FOUND THEN
            RETURN;
          END IF;
          IF v_old.revoked_at IS NOT NULL THEN
            UPDATE auth.refresh_tokens t SET revoked_at = now()
            WHERE t.user_id = v_old.user_id AND t.revoked_at IS NULL;
            RETURN;
          END IF;
          IF v_old.expires_at <= now() THEN
            RETURN;
          END IF;

          INSERT INTO auth.refresh_tokens (user_id, token_hash, expires_at)
          VALUES (v_old.user_id, p_new_hash, p_expires_at)
          RETURNING id INTO v_new_id;
          UPDATE auth.refresh_tokens t SET revoked_at = now(), replaced_by = v_new_id
          WHERE t.id = v_old.id;

          RETURN QUERY
            SELECT u.id, u.app_id, u.email FROM auth.users u WHERE u.id = v_old.user_id;
        END;
        $$;

        CREATE FUNCTION auth.revoke_refresh_token(p_token_hash text)
        RETURNS void
        LANGUAGE sql SECURITY DEFINER
        SET search_path = pg_catalog, pg_temp
        AS $$
          UPDATE auth.refresh_tokens SET revoked_at = now()
          WHERE token_hash = p_token_hash AND revoked_at IS NULL
        $$;

        REVOKE ALL ON FUNCTION
          auth.create_user(text, text, text),
          auth.find_credentials(text, text),
          auth.issue_refresh_token(uuid, text, timestamptz),
          auth.rotate_refresh_token(text, text, timestamptz),
          auth.revoke_refresh_token(text)
        FROM PUBLIC;
        GRANT EXECUTE ON FUNCTION
          auth.create_user(text, text, text),
          auth.find_credentials(text, text),
          auth.issue_refresh_token(uuid, text, timestamptz),
          auth.rotate_refresh_token(text, text, timestamptz),
          auth.revoke_refresh_token(text)
        TO {api};
        """
    )


def downgrade() -> None:
    api = role_name("APP_API_DB_USER")
    op.execute(
        f"""
        DROP SCHEMA IF EXISTS core CASCADE;
        DROP SCHEMA IF EXISTS auth CASCADE;
        DROP EVENT TRIGGER IF EXISTS enforce_rls_on_new_tables;
        DROP SCHEMA IF EXISTS app_security CASCADE;
        DO $$ BEGIN
          IF EXISTS (SELECT FROM pg_roles WHERE rolname = '{api}') THEN
            EXECUTE format('REVOKE ALL ON DATABASE %I FROM {api}', current_database());
            DROP OWNED BY {api};
            DROP ROLE {api};
          END IF;
        END $$;
        """
    )
