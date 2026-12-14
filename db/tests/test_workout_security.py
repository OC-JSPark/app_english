"""workout 스키마 보안 테스트 (0002–0005).

- 사용자 표: API 계정은 본인 행 SELECT만. INSERT/UPDATE/DELETE 권한 없음(쓰기는 DB 함수로만)
- 콘텐츠 표: 로그인한 사용자만 SELECT, 쓰기 권한 없음
- quiz_items.correct_index는 API 계정이 볼 수 없다
- 내부 함수·시드 적재 함수는 API 계정이 실행할 수 없다
- 로그인 없이 쓰기 함수를 부르면 UNAUTHENTICATED
- SECURITY DEFINER 함수는 모두 search_path가 고정돼 있다
- 계정 삭제 함수는 본인 데이터를 cascade로 지운다
"""

import json
import uuid

import pytest
from psycopg import errors
from settings import role_name

USER_TABLES = (
    "user_settings", "user_day_progress", "user_step_progress", "user_lexeme_state",
    "user_speaking_logs", "user_recall_results", "journal_entries", "quiz_sessions",
    "quiz_items", "quiz_answers", "weekly_checks",
)
CONTENT_TABLES = (
    "phases", "ted_talks", "ted_segments", "weeks", "days", "dialogues", "dialogue_lines",
    "day_dialogue_lines", "dialogue_distractors", "lexemes", "lexeme_examples", "day_lexemes",
    "patterns", "pattern_cues", "day_patterns", "day_ted", "day_segments", "day_prompts",
)


@pytest.mark.parametrize("table", USER_TABLES + CONTENT_TABLES)
def test_api_has_no_write_privilege(admin, table):
    api = role_name("APP_API_DB_USER")
    for priv in ("INSERT", "UPDATE", "DELETE", "TRUNCATE"):
        allowed = admin.execute(
            "SELECT has_table_privilege(%s, %s, %s)", (api, f"workout.{table}", priv)
        ).fetchone()[0]
        assert not allowed, f"workout.{table}에 {priv} 권한이 열려 있습니다."
    # 컬럼 단위 UPDATE/INSERT 권한도 없어야 한다
    cols = admin.execute(
        "SELECT count(*) FROM information_schema.column_privileges "
        "WHERE grantee = %s AND table_schema = 'workout' AND table_name = %s "
        "AND privilege_type IN ('INSERT', 'UPDATE')", (api, table)
    ).fetchone()[0]
    assert cols == 0


@pytest.mark.parametrize("table", USER_TABLES)
def test_api_cannot_write_user_tables(wdb, table):
    for sql in (
        f"INSERT INTO workout.{table} (user_id) VALUES (auth.uid())",
        f"UPDATE workout.{table} SET user_id = user_id",
        f"DELETE FROM workout.{table}",
    ):
        with pytest.raises(errors.InsufficientPrivilege), wdb.conn.transaction():
            wdb.conn.execute(sql)


def test_api_cannot_write_content(wdb):
    with pytest.raises(errors.InsufficientPrivilege), wdb.conn.transaction():
        wdb.conn.execute("UPDATE workout.lexemes SET meaning_ko = 'x'")
    with pytest.raises(errors.InsufficientPrivilege), wdb.conn.transaction():
        wdb.conn.execute("DELETE FROM workout.days")


def test_content_needs_login(wdb):
    assert wdb.one("SELECT count(*) FROM workout.lexemes") > 0
    wdb.act(None)
    for t in CONTENT_TABLES:
        assert wdb.one(f"SELECT count(*) FROM workout.{t}") == 0, t


def test_user_rows_are_private(wdb):
    wdb.q("SELECT workout.save_settings('alice', NULL, NULL, NULL, NULL, NULL, true)")
    wdb.q("SELECT * FROM workout.start_day('W01D1')")
    wdb.act(wdb.bob)
    assert wdb.one("SELECT count(*) FROM workout.user_settings") == 0
    assert wdb.one("SELECT count(*) FROM workout.user_day_progress") == 0
    wdb.act(None)
    assert wdb.one("SELECT count(*) FROM workout.user_settings") == 0
    wdb.act(wdb.alice)
    assert wdb.one("SELECT nickname FROM workout.user_settings") == "alice"


def test_correct_index_is_hidden(wdb):
    wdb.play_steps("W01D1", until="final_test")
    quiz = wdb.one("SELECT workout.create_final_test('W01D1')")
    assert wdb.one("SELECT count(*) FROM workout.quiz_items WHERE quiz_session_id = %s", (quiz,)) > 0
    with pytest.raises(errors.InsufficientPrivilege), wdb.conn.transaction():
        wdb.conn.execute("SELECT correct_index FROM workout.quiz_items")
    with pytest.raises(errors.InsufficientPrivilege), wdb.conn.transaction():
        wdb.conn.execute("SELECT * FROM workout.quiz_items")
    # 다른 사람의 퀴즈에는 답할 수 없다
    item = wdb.one("SELECT id FROM workout.quiz_items WHERE quiz_session_id = %s LIMIT 1", (quiz,))
    wdb.act(wdb.bob)
    assert wdb.error("SELECT * FROM workout.answer_quiz(%s, %s, 0)", (quiz, item)) == "NOT_FOUND"


@pytest.mark.parametrize("sql", [
    "SELECT workout_admin.load_seed('{}'::jsonb)",
    "SELECT workout._step_unmet(gen_random_uuid(), 'retell', '{}'::jsonb)",
    "SELECT workout._refresh_step(gen_random_uuid(), 'retell')",
    "SELECT * FROM workout._leitner_review(gen_random_uuid(), true)",
    "SELECT workout._leitner_initial(gen_random_uuid(), gen_random_uuid())",
    "SELECT workout._insert_item(gen_random_uuid(), 1, 'lexeme', gen_random_uuid(), 'meaning', 'p', NULL, NULL, 'a', '{}')",
])
def test_internal_functions_not_executable(wdb, sql):
    with pytest.raises(errors.InsufficientPrivilege), wdb.conn.transaction():
        wdb.conn.execute(sql)


@pytest.mark.parametrize("sql", [
    "SELECT workout.save_settings('x', NULL, NULL, NULL, NULL, NULL, NULL)",
    "SELECT * FROM workout.start_day('W01D1')",
    "SELECT * FROM workout.save_step('W01D1', 'word_sound', '{}', 0, NULL)",
    "SELECT workout.save_recall('W01D1', '[]')",
    "SELECT * FROM workout.complete_day('W01D1', current_date)",
    "SELECT workout.create_quiz('srs', NULL)",
    "SELECT workout.get_home()",
    "SELECT workout.get_day('W01D1')",
    "SELECT * FROM core.update_my_profile('x')",
    "SELECT auth.delete_my_account()",
])
def test_functions_require_login(wdb, sql):
    wdb.act(None)
    assert wdb.error(sql) == "UNAUTHENTICATED"


def test_security_definer_functions_pin_search_path(admin):
    rows = admin.execute(
        """
        SELECT p.oid::regprocedure::text FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname IN ('workout', 'workout_admin', 'core', 'auth') AND p.prosecdef
          AND NOT coalesce(p.proconfig::text LIKE '%search_path=pg_catalog, pg_temp%', false)
        """
    ).fetchall()
    assert rows == []


def test_no_workout_function_granted_to_public(admin):
    rows = admin.execute(
        """
        SELECT p.oid::regprocedure::text FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname IN ('workout', 'workout_admin') AND has_function_privilege('public', p.oid, 'EXECUTE')
        """
    ).fetchall()
    assert rows == []


def test_delete_my_account_cascades(wdb):
    wdb.play_steps("W01D1", until="dialogue_mimmem")
    assert wdb.one("SELECT count(*) FROM workout.user_step_progress") == 2
    assert wdb.one("SELECT auth.delete_my_account()") is True
    with wdb.as_admin():
        assert wdb.one("SELECT count(*) FROM auth.users WHERE id = %s", (wdb.alice,)) == 0
        for t in ("user_step_progress", "user_day_progress", "user_lexeme_state"):
            assert wdb.one(f"SELECT count(*) FROM workout.{t} WHERE user_id = %s", (wdb.alice,)) == 0
        assert wdb.one("SELECT count(*) FROM core.profiles WHERE user_id = %s", (wdb.alice,)) == 0
        assert wdb.one("SELECT count(*) FROM auth.users WHERE id = %s", (wdb.bob,)) == 1


def test_update_my_profile_validates(wdb):
    assert wdb.error("SELECT * FROM core.update_my_profile('   ')") == "INVALID_INPUT"
    assert wdb.q("SELECT * FROM core.update_my_profile(' 민지 ')")[0][1] == "민지"


def test_speaking_log_id_cannot_be_hijacked(wdb):
    lid = uuid.uuid4()
    wdb.q("SELECT * FROM workout.log_speaking(%s, 'W01D1', 'word_sound', 'none', NULL, NULL, 1000, NULL, NULL, NULL, NULL)",
          (lid,))
    wdb.act(wdb.bob)
    assert wdb.error(
        "SELECT * FROM workout.log_speaking(%s, 'W01D1', 'word_sound', 'none', NULL, %s::jsonb, 1000, NULL, NULL, NULL, NULL)",
        (lid, json.dumps({"x": 1})),
    ) == "ID_CONFLICT"


@pytest.mark.parametrize("sql", [
    "SELECT auth.create_user('workout', 'guard-x@example.com', 'h')",
    "SELECT * FROM auth.find_credentials('workout', 'guard-x@example.com')",
    "SELECT auth.issue_refresh_token(%(alice)s, 'h', now() + interval '1 day')",
])
def test_pre_login_auth_functions_refuse_logged_in_session(wdb, sql):
    """0007: 회원가입·로그인 전용 함수는 app.user_id가 설정된(로그인한) 트랜잭션에서 거부된다."""
    params = {"alice": wdb.alice}
    assert wdb.error(sql, params) == "FORBIDDEN"
    wdb.act(None)
    with wdb.conn.transaction(force_rollback=True):
        wdb.conn.execute(sql, params)  # 로그인 전 흐름에서는 동작
