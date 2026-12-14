"""workout 교차 사용자 보안 테스트 (테스트 담당).

test_workout_security.py(권한·표 단위 점검)와 겹치지 않게, 실제로 학습 기록을 쌓은 사용자 A(alice)의
데이터를 사용자 B(bob)가 **읽거나 바꿀 수 있는지**를 끝까지 확인한다.

- A로 W01D1 완료 + W01D2 진행 중 + 단어 표시 + 퀴즈(끝낸 것·안 끝낸 것) + 녹음 기록을 DB 함수로 쌓는다.
- B로 로그인한 상태(app.user_id = B)에서 모든 사용자 표·읽기 함수·쓰기 함수에 A의 id/ref를 넣어 본다.
- 공격이 끝난 뒤 A의 모든 행을 관리자 권한으로 스냅샷해 **한 글자도 바뀌지 않았는지** 비교한다.
- 로그인 없이(app.user_id 없음) 부를 수 있는 쓰기 함수가 없는지 pg_proc에서 자동으로 모아 확인한다.
- pg_catalog 점검: 모든 workout 함수 search_path 고정, PUBLIC EXECUTE 없음, 사용자 id를 인자로 받는
  SECURITY DEFINER 함수 목록(허용 목록 밖이면 실패), 새 표가 생겨도 쓰기 권한·RLS가 지켜지는지.

보안 결함은 고치지 않고 `xfail(strict=True, reason="SECURITY: ...")`로 남긴다(고쳐지면 XPASS → 실패로 알려 줌).
"""

from __future__ import annotations

import json
import uuid
from typing import Any

import pytest
from psycopg import errors
from settings import role_name

from tests.workout_support import WorkoutDb

API = role_name("APP_API_DB_USER")


# ── 도우미 ────────────────────────────────────────────────────────────
def user_tables(w: WorkoutDb) -> list[str]:
    """workout 스키마에서 user_id 컬럼이 있는 표 = 사용자 표 (하드코딩 대신 카탈로그에서 모은다)."""
    with w.as_admin():
        rows = w.q(
            "SELECT c.table_name FROM information_schema.columns c "
            "JOIN information_schema.tables t USING (table_schema, table_name) "
            "WHERE c.table_schema = 'workout' AND c.column_name = 'user_id' AND t.table_type = 'BASE TABLE' "
            "ORDER BY 1")
    return [r[0] for r in rows]


def snapshot(w: WorkoutDb, user: uuid.UUID) -> dict[str, Any]:
    """그 사용자의 모든 행(workout 사용자 표 + 계정·프로필·토큰)을 관리자 권한으로 통째로 읽는다."""
    out: dict[str, Any] = {}
    tables = [f"workout.{t}" for t in user_tables(w)] + ["core.profiles", "auth.refresh_tokens"]
    with w.as_admin():
        for t in tables:
            out[t] = w.one(
                f"SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY to_jsonb(x)::text), '[]'::jsonb) "
                f"FROM {t} x WHERE x.user_id = %s", (user,))
        out["auth.users"] = w.one("SELECT to_jsonb(u) FROM auth.users u WHERE u.id = %s", (user,))
    return out


def build_alice_history(w: WorkoutDb) -> dict[str, Any]:
    """alice로 실제 학습 기록을 쌓고, bob이 노릴 id·ref를 모아 돌려준다."""
    w.act(w.alice)
    w.q("SELECT workout.save_settings('alice', 'en', 1.2, true, 2.0, 'Asia/Seoul', true)")
    w.play_steps("W01D1")
    w.complete_day("W01D1")
    finished_quiz = w.one(
        "SELECT id FROM workout.quiz_sessions WHERE kind = 'daily_final' AND finished_at IS NOT NULL")
    # 완료한 Day는 재응시 가능 → 끝내지 않은 퀴즈 하나 더
    open_quiz = w.one("SELECT workout.create_final_test('W01D1')")
    open_item = w.one(
        "SELECT id FROM workout.quiz_items WHERE quiz_session_id = %s ORDER BY seq LIMIT 1", (open_quiz,))
    # W01D2 진행 중(S1–S2 완료)
    w.play_steps("W01D2", until="dialogue_mimmem")
    d1 = w.day("W01D1")
    log_id = w.log("W01D1", "retell", ms=32000, rating="smooth")
    lexeme = d1["lexemes"][0]["id"]
    w.q("SELECT * FROM workout.mark_lexeme(%s, 'known')", (lexeme,))
    return {
        "finished_quiz": finished_quiz, "open_quiz": open_quiz, "open_item": open_item,
        "log_id": log_id, "lexeme": lexeme, "d1": d1,
        "day1_id": d1["day"]["id"],
        "day2_id": w.day("W01D2")["day"]["id"],
    }


@pytest.fixture
def scene(wdb: WorkoutDb):
    """alice의 기록 + 공격 전 스냅샷. 테스트 끝에서 alice 데이터가 그대로인지 자동 확인한다."""
    refs = build_alice_history(wdb)
    before = snapshot(wdb, wdb.alice)
    # 의미 있는 테스트인지(정말 데이터가 쌓였는지) 확인
    assert before["workout.user_day_progress"] and before["workout.quiz_sessions"]
    assert before["workout.user_speaking_logs"] and before["workout.user_lexeme_state"]
    wdb.act(wdb.bob)
    yield wdb, refs
    wdb.act(wdb.bob)
    after = snapshot(wdb, wdb.alice)
    for table in before:
        assert after[table] == before[table], f"bob의 시도로 alice의 {table} 데이터가 바뀌었습니다."


# ── 1. 사용자 표 읽기: bob에게 alice 행이 하나도 안 보인다 ────────────────
def test_bob_cannot_see_any_alice_row(scene):
    w, refs = scene
    tables = user_tables(w)
    assert len(tables) >= 11, tables  # 표가 줄어들면 이 테스트가 의미를 잃는다
    for t in tables:
        cols = "id" if t == "quiz_items" else "*"  # quiz_items는 컬럼 단위 권한
        rows = w.q(f"SELECT {cols} FROM workout.{t}")
        assert rows == [], f"bob에게 workout.{t} 행이 보입니다."
        assert w.one(f"SELECT count(*) FROM workout.{t} WHERE user_id = %s", (w.alice,)) == 0, t
    # id를 직접 알아도 못 읽는다
    assert w.q("SELECT id FROM workout.quiz_sessions WHERE id = %s", (refs["open_quiz"],)) == []
    assert w.q("SELECT id FROM workout.quiz_items WHERE id = %s", (refs["open_item"],)) == []
    assert w.q("SELECT id FROM workout.user_speaking_logs WHERE id = %s", (refs["log_id"],)) == []
    # 계정·프로필·토큰 표
    assert w.q("SELECT user_id FROM core.profiles WHERE user_id = %s", (w.alice,)) == []
    for sql in ("SELECT * FROM auth.users", "SELECT * FROM auth.refresh_tokens"):
        with pytest.raises(errors.InsufficientPrivilege), w.conn.transaction():
            w.conn.execute(sql)
    # alice 본인에게는 보인다(대조군)
    w.act(w.alice)
    assert w.one("SELECT count(*) FROM workout.user_day_progress") >= 2


def test_bob_cannot_read_correct_index_or_answers(scene):
    w, refs = scene
    for sql in ("SELECT correct_index FROM workout.quiz_items",
                "SELECT * FROM workout.quiz_items",
                "SELECT correct_index FROM workout.quiz_items WHERE quiz_session_id = %s"):
        with pytest.raises(errors.InsufficientPrivilege), w.conn.transaction():
            w.conn.execute(sql, (refs["open_quiz"],) if "%s" in sql else None)
    assert w.q("SELECT is_correct FROM workout.quiz_answers") == []
    # alice 본인도 정답 컬럼은 못 본다
    w.act(w.alice)
    with pytest.raises(errors.InsufficientPrivilege), w.conn.transaction():
        w.conn.execute("SELECT correct_index FROM workout.quiz_items WHERE quiz_session_id = %s",
                       (refs["open_quiz"],))


# ── 2. 읽기 함수: bob의 화면에는 bob의 상태만 ──────────────────────────
def test_read_functions_show_only_bob(scene):
    w, refs = scene
    home = w.one("SELECT workout.get_home()")
    assert home["current_day"]["code"] == "W01D1"
    assert home["nickname"] is None and home["onboarded"] is False
    assert home["streak"] == {"current": 0, "longest": 0}
    assert home["last_test"] is None and home["today"]["steps_done"] == 0
    assert not any(c["done"] for c in home["week_checks"])
    assert home["review_due_count"] == 0

    stats = w.one("SELECT workout.get_stats()")
    assert stats["completed_days"] == 0 and stats["learned_words"] == 0
    assert stats["total_active_sec"] == 0 and stats["total_speaking_sec"] == 0
    assert stats["completed_dates"] == [] and stats["recent_tests"] == []
    assert stats["streak_current"] == 0 and stats["test_avg"] is None

    week = w.one("SELECT workout.get_week(1)")
    assert week["days"][0]["status"] == "current" and week["days"][0]["test_score"] is None
    assert week["days"][0]["steps_done"] == 0 and week["weekly_check"] is None
    assert week["dialogue"]["revealed_lines"] == []  # alice가 배운 줄도 bob에게는 공개 안 됨

    cur = w.one("SELECT workout.get_curriculum()")
    w1 = cur["phases"][0]["weeks"][0]
    assert w1["progress_pct"] == 0

    day = w.day("W01D1")  # alice는 완료한 Day, bob에게는 현재 Day
    assert day["day"]["status"] == "current" and day["day"]["completed_at"] is None
    assert day["day"]["started_at"] is None
    assert day["journal"] is None and day["recall"] == [] and day["speaking_logs"] == []
    assert all(s["completed_at"] is None and s["active_sec"] == 0 for s in day["steps"])
    assert all(lx["self_mark"] is None and lx["box"] is None for lx in day["lexemes"])
    # alice가 진행 중인 W01D2는 bob에게 잠겨 있다
    assert w.error("SELECT workout.get_day('W01D2')") == "DAY_LOCKED"

    assert w.q("SELECT * FROM workout.streak()") == [(0, 0)]
    assert str(w.one("SELECT workout.current_day_id()")) == refs["day1_id"]
    assert w.one("SELECT workout.day_status(%s, NULL)", (refs["day1_id"],)) == "locked"
    assert all(r[4] == 0 for r in w.q("SELECT * FROM workout.week_summaries()"))


# ── 3. 쓰기 함수에 alice의 id/ref 넣기 ─────────────────────────────────
def test_bob_cannot_answer_or_finish_alice_quiz(scene):
    w, refs = scene
    for q in (refs["open_quiz"], refs["finished_quiz"]):
        item = refs["open_item"]
        assert w.error("SELECT * FROM workout.answer_quiz(%s, %s, 0)", (q, item)) == "NOT_FOUND"
        assert w.error("SELECT * FROM workout.finish_quiz(%s)", (q,)) == "NOT_FOUND"


def test_bob_cannot_put_alice_item_into_own_quiz(scene):
    w, refs = scene
    w.play_steps("W01D1", until="final_test")
    bob_quiz = w.one("SELECT workout.create_final_test('W01D1')")
    # bob 퀴즈 id + alice 문항 id → 없는 문항
    assert w.error("SELECT * FROM workout.answer_quiz(%s, %s, 0)",
                   (bob_quiz, refs["open_item"])) == "NOT_FOUND"
    # bob 자신의 퀴즈는 정상 동작(대조군)
    w.answer_all(bob_quiz)
    assert w.q("SELECT * FROM workout.finish_quiz(%s)", (bob_quiz,))[0][2] == 100


def test_bob_cannot_reuse_alice_speaking_log_id(scene):
    w, refs = scene
    lid = refs["log_id"]
    # bob의 현재 Day(W01D1), 열린 스텝(word_sound)으로 같은 id 사용
    assert w.error(
        "SELECT * FROM workout.log_speaking(%s, 'W01D1', 'word_sound', 'none', NULL, %s::jsonb, 1000,"
        " 'fail', %s::jsonb, 'hacked', NULL)",
        (lid, json.dumps({"role": "A"}), json.dumps({"speed": 0}))) == "ID_CONFLICT"
    # bob 본인 기록으로도 생기지 않았다
    assert w.q("SELECT id FROM workout.user_speaking_logs") == []


def test_bob_cannot_move_alice_progress(scene):
    w, refs = scene
    lex = [x["id"] for x in refs["d1"]["lexemes"]]
    # alice가 진행 중인 W01D2: bob에게는 잠긴 Day
    for sql in (
        "SELECT * FROM workout.start_day('W01D2')",
        "SELECT * FROM workout.save_step('W01D2', 'word_sound', '{}', 100, NULL)",
        ("SELECT * FROM workout.log_speaking(gen_random_uuid(), 'W01D2', 'word_sound', 'none', NULL, NULL,"
         " 1000, NULL, NULL, NULL, NULL)"),
        "SELECT workout.save_recall('W01D2', '[]')",
        "SELECT * FROM workout.save_journal('W01D2', 'Hi.', NULL, NULL)",
        "SELECT workout.create_final_test('W01D2')",
        "SELECT * FROM workout.complete_day('W01D2', workout._today())",
    ):
        assert w.error(sql) == "DAY_LOCKED", sql
    # alice가 완료한 W01D1: bob은 처음부터 해야 한다
    assert w.error("SELECT * FROM workout.complete_day('W01D1', workout._today())") == "STEP_INCOMPLETE"
    assert w.error("SELECT workout.create_final_test('W01D1')") == "STEP_LOCKED"
    assert w.error("SELECT * FROM workout.save_journal('W01D1', 'Hi.', NULL, NULL)") == "STEP_LOCKED"
    assert w.error("SELECT workout.save_recall('W01D1', %s::jsonb)", (json.dumps(
        [{"step": "example_speak", "ref_id": lex[0], "result": "correct"}]),)) == "STEP_LOCKED"
    assert w.error("SELECT * FROM workout.save_step('W01D1', 'final_test', '{}', 0, NULL)") == "STEP_LOCKED"
    # bob이 W01D1 S1을 저장해도 bob 행만 생긴다(스냅샷 비교는 scene 픽스처가 한다)
    r = w.save_step("W01D1", "word_sound", {"cards": {x: {"repeats": 3, "recalled": False} for x in lex}})
    assert r["completed"] is True
    assert w.one("SELECT count(*) FROM workout.user_step_progress") == 1
    assert w.one("SELECT count(DISTINCT user_id) FROM workout.user_lexeme_state") == 1


def test_bob_cannot_change_alice_lexeme_state(scene):
    w, refs = scene
    lexeme = refs["lexeme"]
    assert w.q("SELECT * FROM workout.mark_lexeme(%s, 'unknown')", (lexeme,)) == [(uuid.UUID(lexeme), "unknown")]
    # bob 행만 생겼다
    assert w.q("SELECT user_id, self_mark, box FROM workout.user_lexeme_state") == [(w.bob, "unknown", None)]
    # 복습 퀴즈: bob에게는 복습할 단어가 없다(alice의 단어 상태를 쓰지 않는다)
    assert w.error("SELECT workout.create_quiz('srs', NULL)") == "NOTHING_TO_REVIEW"
    # 존재하지 않는 id(예: alice의 퀴즈 id)를 단어 id로 넣어도 행이 생기지 않는다
    assert w.error("SELECT * FROM workout.mark_lexeme(%s, 'known')", (refs["open_quiz"],)) == "NOT_FOUND"


def test_bob_cannot_overwrite_alice_settings_or_profile(scene):
    w, _ = scene
    w.q("SELECT workout.save_settings('bob', NULL, NULL, NULL, NULL, 'UTC', NULL)")
    w.q("SELECT * FROM core.update_my_profile('bob')")
    assert w.q("SELECT user_id, nickname FROM workout.user_settings") == [(w.bob, "bob")]
    w.act(w.alice)
    assert w.one("SELECT nickname FROM workout.user_settings") == "alice"


def test_weekly_check_rejects_alice_quiz(wdb: WorkoutDb):
    """bob이 alice의 '끝낸 주간 퀴즈' id로 주간 점검을 통과시키려 해도 막힌다."""
    for user in (wdb.alice, wdb.bob):
        wdb.act(user)
        wdb.finish_week1_study()
    wdb.act(wdb.alice)
    a_quiz = wdb.one("SELECT workout.create_quiz('weekly', 1)")
    wdb.answer_all(a_quiz)
    wdb.q("SELECT * FROM workout.finish_quiz(%s)", (a_quiz,))
    before = snapshot(wdb, wdb.alice)

    wdb.act(wdb.bob)
    dlg = wdb.day("W01D6")["dialogue"]["id"]
    wdb.log("W01D6", None, ref_type="dialogue", ref_id=dlg, meta={"role": "B"})
    for r in ("A", "B"):
        wdb.log("W01D6", None, ref_type="dialogue_role", ref_id=dlg, meta={"role": r})
    sql = ("SELECT * FROM workout.save_weekly_check(1, 'smooth', '{\"A\":\"success\",\"B\":\"success\"}',"
           " %s, '{\"0\":true,\"1\":true}', NULL, workout._today())")
    try:
        with wdb.conn.transaction():
            wdb.conn.execute(sql, (a_quiz,))
        raise AssertionError("alice의 퀴즈로 bob의 주간 점검이 통과됐습니다.")
    except errors.RaiseException as exc:
        assert exc.diag.message_primary == "CHECK_INCOMPLETE"
        assert "quiz" in (exc.diag.message_detail or "")
    assert wdb.one("SELECT count(*) FROM workout.weekly_checks") == 0
    assert snapshot(wdb, wdb.alice) == before


# ── 4. 로그인 없이 부르는 함수 ─────────────────────────────────────────
def _definer_functions_for_api(w: WorkoutDb) -> list[tuple[str, list[str]]]:
    """API 계정이 실행할 수 있는 SECURITY DEFINER 함수(workout/core/auth). auth의 로그인 전 함수는 제외."""
    pre_login = {"create_user", "find_credentials", "issue_refresh_token", "revoke_refresh_token",
                 "rotate_refresh_token"}
    with w.as_admin():
        rows = w.q(
            "SELECT n.nspname || '.' || p.proname, "
            "       array(SELECT format_type(t, NULL) FROM unnest(p.proargtypes::oid[]) t) "
            "FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace "
            "WHERE n.nspname IN ('workout', 'core', 'auth') AND p.prosecdef "
            "  AND has_function_privilege(%s, p.oid, 'EXECUTE') ORDER BY 1", (API,))
    return [(name, list(types)) for name, types in rows if name.split(".")[1] not in pre_login]


def test_every_write_function_rejects_anonymous(wdb: WorkoutDb):
    funcs = _definer_functions_for_api(wdb)
    names = {f for f, _ in funcs}
    # 지금 있는 쓰기 함수가 모두 잡히는지(목록이 비면 테스트가 무의미)
    for expected in ("workout.save_step", "workout.log_speaking", "workout.answer_quiz",
                     "workout.finish_quiz", "workout.save_weekly_check", "workout.mark_lexeme",
                     "workout.save_journal", "workout.save_recall", "workout.complete_day",
                     "workout.start_day", "workout.create_final_test", "workout.create_quiz",
                     "workout.save_settings", "core.update_my_profile", "auth.delete_my_account"):
        assert expected in names, expected
    wdb.act(None)
    for name, types in funcs:
        args = ", ".join(f"NULL::{t}" for t in types)
        assert wdb.error(f"SELECT * FROM {name}({args})") == "UNAUTHENTICATED", name
    # app.user_id가 아예 설정되지 않은 연결(RESET)도 똑같다
    wdb.conn.execute("RESET app.user_id")
    assert wdb.error("SELECT * FROM workout.save_settings('x', NULL, NULL, NULL, NULL, NULL, true)") \
        == "UNAUTHENTICATED"


@pytest.mark.parametrize("sql", [
    "SELECT workout.get_week(1)", "SELECT workout.get_curriculum()", "SELECT workout.get_stats()",
    "SELECT * FROM workout.streak()", "SELECT workout.get_day('W01D1', true)",
])
def test_read_functions_reject_anonymous(wdb: WorkoutDb, sql):
    wdb.act(None)
    assert wdb.error(sql) == "UNAUTHENTICATED"


def test_anonymous_helpers_return_nothing(wdb: WorkoutDb):
    build_alice_history(wdb)
    wdb.act(None)
    assert wdb.q("SELECT * FROM workout.week_summaries()") == []
    assert wdb.one("SELECT workout.current_day_id()") is None


def test_forged_user_id_setting_is_rejected(wdb: WorkoutDb):
    """app.user_id에 uuid가 아닌 값이 들어오면 실패해야 한다(조용히 남의 데이터로 바뀌면 안 됨)."""
    wdb.conn.execute("SELECT set_config('app.user_id', %s, true)", (f"{wdb.alice} OR true",))
    with pytest.raises(errors.InvalidTextRepresentation), wdb.conn.transaction():
        wdb.conn.execute("SELECT count(*) FROM workout.user_settings")


# ── 5. 콘텐츠·표 전체 점검(카탈로그 기반, 새 표도 자동 포함) ───────────────
def test_no_workout_table_is_writable_by_api(admin):
    rows = admin.execute(
        """
        SELECT c.relname, priv FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace,
          unnest(ARRAY['INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER']) priv
        WHERE n.nspname IN ('workout', 'workout_admin') AND c.relkind IN ('r', 'p', 'v', 'm')
          AND has_table_privilege(%s, c.oid, priv)
        """, (API,)).fetchall()
    assert rows == []


def test_every_workout_table_has_forced_rls_and_safe_policies(admin):
    rows = admin.execute(
        """
        SELECT c.relname, c.relrowsecurity, c.relforcerowsecurity,
               EXISTS (SELECT 1 FROM information_schema.columns k
                       WHERE k.table_schema = 'workout' AND k.table_name = c.relname
                         AND k.column_name = 'user_id') AS is_user
        FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
        WHERE n.nspname = 'workout' AND c.relkind = 'r'
        """).fetchall()
    assert len(rows) >= 29
    for name, rls, force, is_user in rows:
        assert rls and force, f"workout.{name}에 RLS(FORCE)가 꺼져 있습니다."
        pols = admin.execute(
            "SELECT cmd, roles::text[], qual FROM pg_policies WHERE schemaname = 'workout' AND tablename = %s",
            (name,)).fetchall()
        assert pols, f"workout.{name}에 정책이 없습니다."
        for cmd, roles, qual in pols:
            assert cmd == "SELECT", f"workout.{name}에 {cmd} 정책이 있습니다(쓰기는 DB 함수로만)."
            assert "public" not in roles, name
            if is_user:
                assert qual == "(user_id = auth.uid())", f"workout.{name} 정책: {qual}"
            else:
                assert qual == "(auth.uid() IS NOT NULL)", f"workout.{name} 정책: {qual}"


def test_workout_admin_schema_closed_to_api(admin):
    assert admin.execute("SELECT has_schema_privilege(%s, 'workout_admin', 'USAGE')", (API,)).fetchone()[0] is False
    assert admin.execute("SELECT has_schema_privilege(%s, 'workout', 'CREATE')", (API,)).fetchone()[0] is False


# ── 6. 함수 정의 점검(pg_proc) ─────────────────────────────────────────
def test_every_workout_function_pins_search_path(admin):
    """SECURITY DEFINER뿐 아니라 workout/workout_admin의 모든 함수가 search_path를 고정한다."""
    rows = admin.execute(
        """
        SELECT p.oid::regprocedure::text FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname IN ('workout', 'workout_admin')
          AND NOT coalesce(p.proconfig::text LIKE '%search_path=pg_catalog, pg_temp%', false)
        """).fetchall()
    assert rows == []


def test_no_public_execute_on_definer_functions(admin):
    """workout뿐 아니라 core/auth의 SECURITY DEFINER 함수도 PUBLIC(=아무 계정)이 실행할 수 없다."""
    rows = admin.execute(
        """
        SELECT p.oid::regprocedure::text FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname IN ('workout', 'workout_admin', 'core', 'auth')
          AND (p.prosecdef OR n.nspname LIKE 'workout%%')
          AND has_function_privilege('public', p.oid, 'EXECUTE')
        """).fetchall()
    assert rows == []


# 사용자 id·이메일처럼 "누구의 데이터인지"를 인자로 받는 SECURITY DEFINER 함수 허용 목록.
# 이들은 로그인 전(회원가입·로그인·토큰 갱신) 서버 흐름 전용이다. 새 함수가 여기 없이 생기면 실패.
IDENTITY_ARG_ALLOWLIST = {
    "auth.create_user": {"p_app_id", "p_email"},
    "auth.find_credentials": {"p_app_id", "p_email"},
    "auth.issue_refresh_token": {"p_user_id"},
}


def test_definer_functions_never_take_user_identity(admin):
    rows = admin.execute(
        """
        SELECT n.nspname || '.' || p.proname,
               coalesce((SELECT array_agg(a.n) FROM unnest(p.proargnames, p.proargmodes) AS a(n, m)
                         WHERE coalesce(m, 'i') IN ('i', 'b', 'v')), '{}')   -- 입력 인자만
        FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname IN ('workout', 'workout_admin', 'core', 'auth') AND p.prosecdef
        """).fetchall()
    found: dict[str, set[str]] = {}
    for name, argnames in rows:
        bad = {a for a in argnames if a and ("user" in a or "uid" in a or "email" in a or a == "p_app_id")}
        if bad:
            found[name] = bad
    assert found == IDENTITY_ARG_ALLOWLIST, (
        "사용자 id를 인자로 받는 SECURITY DEFINER 함수가 바뀌었습니다. 본인 확인은 auth.uid()로 해야 합니다: "
        f"{found}")
    # workout/core 함수는 어떤 것도 사용자 id를 인자로 받지 않는다
    assert not any(n.startswith(("workout", "core")) for n in found)


def test_definer_functions_check_owner_explicitly(admin):
    """관리자(소유자)는 RLS를 우회하므로, workout 쓰기 함수는 사용자 표를 읽을 때 반드시 v_uid/auth.uid()로 거른다.
    소스에서 'user_id = v_uid' 또는 'user_id = auth.uid()'가 없는 사용자 표 SELECT가 있는지 거칠게 점검한다."""
    is_su = admin.execute(
        "SELECT r.rolsuper OR r.rolbypassrls FROM pg_proc p JOIN pg_roles r ON r.oid = p.proowner "
        "WHERE p.oid = 'workout.save_step(text,text,jsonb,integer,date)'::regprocedure").fetchone()[0]
    rows = admin.execute(
        """
        SELECT p.proname, p.prosrc FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname = 'workout' AND p.prosecdef
        """).fetchall()
    assert rows
    for name, src in rows:
        uses_user_tables = any(t in src for t in ("user_", "quiz_sessions", "journal_entries", "weekly_checks"))
        if uses_user_tables:
            assert "core.require_uid()" in src, f"{name}: 본인 확인(core.require_uid) 없음"
            assert src.count("v_uid") >= 2, f"{name}: v_uid로 거르지 않음"
    # 소유자가 RLS를 우회하는 구조라는 사실을 기록(바뀌면 위 점검 기준도 다시 볼 것)
    assert is_su is True


# ── 7. 발견한 문제(심층 방어) ──────────────────────────────────────────
@pytest.mark.xfail(strict=True, reason=(
    "SECURITY(낮음·심층방어): auth.issue_refresh_token(p_user_id, ...)이 호출자 확인 없이 아무 사용자에게나 "
    "refresh token을 발급한다. 로그인한 세션(app.user_id=B)에서도 A의 토큰을 만들 수 있다. "
    "API 계정으로 임의 SQL을 실행할 수 있게 되면(SQL 인젝션 등) 계정 탈취로 이어진다. "
    "제안: auth.uid()가 설정돼 있으면(로그인 후 트랜잭션) 거부하거나, 로그인 전 전용 함수로 분리."))
def test_issue_refresh_token_refuses_other_user_when_logged_in(wdb: WorkoutDb):
    wdb.act(wdb.bob)
    try:
        with wdb.conn.transaction():
            wdb.conn.execute(
                "SELECT auth.issue_refresh_token(%s, %s, now() + interval '1 day')",
                (wdb.alice, "x" * 64))
    except errors.RaiseException:
        return  # 거부됨 = 기대 동작
    except errors.InsufficientPrivilege:
        return
    raise AssertionError("bob 세션에서 alice의 refresh token이 발급됐습니다.")
