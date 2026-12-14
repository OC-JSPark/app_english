"""F22 월간·최종 말하기 평가 + 퀴즈 정답 공개 규칙 DB 테스트 (마이그레이션 0008).

- 인터뷰 출제 규칙: anchor 3(고정) + 페이즈 질문 2(이전 회차와 안 겹침) (+ 최종 followup 3)
- 평가 저장 조건(녹음·퀴즈·질문별 20초·기준 문장) → CHECK_INCOMPLETE, 루브릭 평균·기준 충족, Day 6 완료
- 보안: assessments는 본인 행만 SELECT, 쓰기 권한 없음, 남의 평가·퀴즈 다시 보기 불가
- 퀴즈 정답(0009): 답한 문항만 answer_quiz가 정답 위치를 준다. 안 푼 문항은 퀴즈를 끝내기 전까지
  어디로도 나오지 않는다(quiz_review는 끝낸 퀴즈만)
"""

import json

import pytest
from psycopg import errors
from settings import role_name

SAVE = "SELECT * FROM workout.save_assessment(1, %s, %s::jsonb, %s::jsonb, %s, %s, %s, %s::date)"
RUBRIC = {"fluency": 2, "accuracy": 2, "pronunciation": 3, "interaction": 2}


def _make_assessment_day(wdb, day_type="monthly_assessment"):
    with wdb.as_admin():
        wdb.q("UPDATE workout.days SET type = %s WHERE code = 'W01D6'", (day_type,))
        wdb.q("UPDATE workout.weeks SET assessment = %s WHERE week_no = 1",
              ("final" if day_type == "final_assessment" else "monthly",))


def _ready(wdb, day_type="monthly_assessment"):
    _make_assessment_day(wdb, day_type)
    wdb.finish_week1_study()


def _save_args(wdb, rubric=None):
    return ("some_stops", json.dumps({"A": "success", "B": "partial"}), json.dumps(rubric or RUBRIC),
            "끝까지 말함", "시제", "더 길게", wdb.today())


def _do_everything(wdb, answer_ms=25000):
    """평가 시작 → 녹음 전부 → 퀴즈 끝내기. 평가 화면 데이터를 돌려준다."""
    wdb.one("SELECT workout.start_assessment(1)")
    a = wdb.one("SELECT workout.get_assessment(1)")
    dlg = wdb.day("W01D6")["dialogue"]["id"]
    wdb.log("W01D6", None, ref_type="dialogue", ref_id=dlg, meta={"role": "B"})
    for role in ("A", "B"):
        wdb.log("W01D6", None, ref_type="dialogue_role", ref_id=dlg, meta={"role": role})
    for q in a["questions"]:
        wdb.log("W01D6", None, ref_type="question", ref_id=q["id"], ms=answer_ms)
    wdb.log("W01D6", None, ref_type="segment", ref_id=a["benchmark"]["segment_id"])
    quiz = a["quiz"]["quiz_id"]
    wdb.answer_all(quiz, True)
    wdb.q("SELECT * FROM workout.finish_quiz(%s)", (quiz,))
    return wdb.one("SELECT workout.get_assessment(1)")


def test_assessment_day_not_available_elsewhere(wdb):
    # 주간 점검 Day에서는 평가를 시작할 수 없다
    wdb.finish_week1_study()
    assert wdb.error("SELECT workout.start_assessment(1)") == "NOT_ASSESSMENT"
    assert wdb.error("SELECT workout.get_assessment(1)") == "NOT_ASSESSMENT"


def test_locked_assessment_day(wdb):
    _make_assessment_day(wdb)
    assert wdb.error("SELECT workout.start_assessment(1)") == "DAY_LOCKED"
    assert wdb.error("SELECT workout.get_assessment(1)") == "DAY_LOCKED"


def test_start_is_idempotent_and_questions_follow_rules(wdb):
    _ready(wdb)
    a0 = wdb.one("SELECT workout.get_assessment(1)")
    assert a0["status"] == "not_started" and a0["questions"] == [] and a0["quiz"] is None
    assert a0["kind"] == "monthly" and float(a0["threshold"]) == 2.0
    aid = wdb.one("SELECT workout.start_assessment(1)")
    assert wdb.one("SELECT workout.start_assessment(1)") == aid
    a = wdb.one("SELECT workout.get_assessment(1)")
    assert a["status"] == "in_progress"
    kinds = [q["kind"] for q in a["questions"]]
    assert kinds == ["anchor"] * 3 + ["phase"] * 2
    assert [q["code"] for q in a["questions"][:3]] == ["iq_anchor_01", "iq_anchor_02", "iq_anchor_03"]
    # 누적 단어 퀴즈: 완료한 Day의 단어(최대 30)
    quiz = a["quiz"]
    assert quiz["total"] == len(wdb.quiz_items(quiz["quiz_id"])) > 0 and quiz["finished"] is False
    assert wdb.one("SELECT kind FROM workout.quiz_sessions WHERE id = %s", (quiz["quiz_id"],)) == "monthly"
    assert a["benchmark"]["hint_ko"] == "힌트 문장 1"


def test_phase_questions_do_not_repeat_previous_session(wdb):
    _ready(wdb)
    wdb.one("SELECT workout.start_assessment(1)")
    first = {q["id"] for q in wdb.one("SELECT workout.get_assessment(1)")["questions"] if q["kind"] == "phase"}
    # 2회차 흉내: 1회차 행을 다른 주차로 옮기고 다시 출제(픽스처 P1 phase 질문은 3개)
    with wdb.as_admin():
        w2 = wdb.one("SELECT id FROM workout.weeks WHERE week_no = 2")
        wdb.q("UPDATE workout.assessments SET week_id = %s WHERE user_id = %s", (w2, wdb.alice))
    wdb.one("SELECT workout.start_assessment(1)")
    second = [q for q in wdb.one("SELECT workout.get_assessment(1)")["questions"] if q["kind"] == "phase"]
    assert len(second) == 2
    # 안 나온 질문(1개)이 반드시 먼저 나온다
    assert any(q["id"] not in first for q in second)


def test_save_requires_every_stage(wdb):
    _ready(wdb)
    args = _save_args(wdb)
    assert "not_started" in _incomplete_message(wdb, args)
    wdb.one("SELECT workout.start_assessment(1)")
    msg = _incomplete_message(wdb, args)
    for part in ("recitation_recording", "roleplay_recording:A", "roleplay_recording:B", "quiz",
                 "interview:1", "interview:5", "benchmark_recording"):
        assert part in msg, part
    # 20초 미만 답변은 인정하지 않는다
    a = _do_everything(wdb, answer_ms=15000)
    msg = _incomplete_message(wdb, args)
    assert "interview:1" in msg and "quiz" not in msg and "recitation" not in msg
    assert all(q["answer_sec"] == 15.0 for q in a["questions"])


def _incomplete_message(wdb, args):
    try:
        with wdb.conn.transaction():
            wdb.conn.execute(SAVE, args)
    except errors.RaiseException as exc:
        assert exc.diag.message_primary == "CHECK_INCOMPLETE"
        return exc.diag.message_detail or ""
    raise AssertionError("CHECK_INCOMPLETE가 나야 함")


@pytest.mark.parametrize("rubric", [
    {"fluency": 5, "accuracy": 2, "pronunciation": 3, "interaction": 2},
    {"fluency": 2, "accuracy": 2, "pronunciation": 3},
    {"fluency": 1.5, "accuracy": 2, "pronunciation": 3, "interaction": 2},
])
def test_rubric_validation(wdb, rubric):
    _ready(wdb)
    _do_everything(wdb)
    assert wdb.error(SAVE, _save_args(wdb, rubric)) == "INVALID_INPUT"


def test_save_completes_day_and_computes_result(wdb):
    _ready(wdb)
    _do_everything(wdb)
    r = wdb.q(SAVE, _save_args(wdb))[0]
    week_no, code, kind, done_at, new, avg, thr, meets, ans, grad = r
    assert (week_no, code, kind, new, grad) == (1, "W01D6", "monthly", True, False)
    assert float(avg) == 2.25 and float(thr) == 2.0 and meets is True and float(ans) == 25.0
    # 다시 보내면 내용만 갱신, 완료 시각 그대로. 기준 미달 → meets_threshold false
    low = {"fluency": 1, "accuracy": 2, "pronunciation": 1, "interaction": 2}
    r2 = wdb.q(SAVE, _save_args(wdb, low))[0]
    assert r2[3] == done_at and r2[4] is False and float(r2[5]) == 1.5 and r2[7] is False
    a = wdb.one("SELECT workout.get_assessment(1)")
    assert a["status"] == "done" and a["day_completed"] is True
    assert a["result"]["rubric"] == low and a["result"]["meets_threshold"] is False
    assert a["result"]["went_well"] == "끝까지 말함" and a["result"]["benchmark_recorded"] is True
    # Day 6 완료 → 휴식일 건너뛰고 W02D1
    assert wdb.one("SELECT workout.get_home()")["current_day"]["code"] == "W02D1"
    ctx = wdb.q("SELECT DISTINCT context FROM workout.user_speaking_logs l JOIN workout.days d "
                "ON d.id = l.day_id WHERE d.code = 'W01D6'")
    assert ctx == [("assessment",)]


def test_final_assessment_has_followups_and_graduates(wdb):
    _ready(wdb, "final_assessment")
    wdb.one("SELECT workout.start_assessment(1)")
    a = wdb.one("SELECT workout.get_assessment(1)")
    assert a["kind"] == "final"
    assert [q["kind"] for q in a["questions"]] == ["anchor"] * 3 + ["phase"] * 2 + ["followup"] * 3
    _do_everything(wdb)
    r = wdb.q(SAVE, _save_args(wdb))[0]
    assert r[2] == "final" and r[9] is True


# ── 보안 ─────────────────────────────────────────────────────────
def test_api_cannot_write_new_tables(wdb, admin):
    api = role_name("APP_API_DB_USER")
    for table in ("assessments", "interview_questions"):
        for priv in ("INSERT", "UPDATE", "DELETE", "TRUNCATE"):
            assert not admin.execute("SELECT has_table_privilege(%s, %s, %s)",
                                     (api, f"workout.{table}", priv)).fetchone()[0], (table, priv)
    for sql in (("INSERT INTO workout.assessments (user_id, week_id, day_id, kind) "
                 "SELECT auth.uid(), w.id, d.id, 'monthly' FROM workout.weeks w JOIN workout.days d "
                 "ON d.week_id = w.id LIMIT 1"),
                "UPDATE workout.assessments SET rubric_avg = 4",
                "DELETE FROM workout.assessments",
                "INSERT INTO workout.interview_questions (code, kind, text_en, text_ko) VALUES ('x','anchor','x','x')",
                "UPDATE workout.interview_questions SET text_en = 'x'"):
        with pytest.raises(errors.InsufficientPrivilege), wdb.conn.transaction():
            wdb.conn.execute(sql)


def test_assessment_rows_are_private(wdb):
    _ready(wdb)
    _do_everything(wdb)
    wdb.q(SAVE, _save_args(wdb))
    assert wdb.one("SELECT count(*) FROM workout.assessments") == 1
    wdb.act(wdb.bob)
    assert wdb.one("SELECT count(*) FROM workout.assessments") == 0
    # bob은 아직 W01D6에 못 왔다 → 평가 화면도 잠김
    assert wdb.error("SELECT workout.get_assessment(1)") == "DAY_LOCKED"
    wdb.act(None)
    assert wdb.one("SELECT count(*) FROM workout.assessments") == 0
    assert wdb.one("SELECT count(*) FROM workout.interview_questions") == 0


@pytest.mark.parametrize("sql", [
    "SELECT workout.start_assessment(1)",
    "SELECT workout.get_assessment(1)",
    "SELECT * FROM workout.save_assessment(1, 'smooth', '{}', '{}', NULL, NULL, NULL, current_date)",
    "SELECT * FROM workout.quiz_review(gen_random_uuid())",
])
def test_new_functions_require_login(wdb, sql):
    wdb.act(None)
    assert wdb.error(sql) == "UNAUTHENTICATED"


def test_admin_loader_not_executable(wdb):
    with pytest.raises(errors.InsufficientPrivilege), wdb.conn.transaction():
        wdb.conn.execute("SELECT workout_admin.load_interview_questions('[]'::jsonb)")


# ── 퀴즈 정답 공개 규칙 ───────────────────────────────────────────
def test_only_answered_item_reveals_answer(wdb):
    wdb.play_steps("W01D1", until="final_test")
    quiz = wdb.one("SELECT workout.create_final_test('W01D1')")
    items = wdb.quiz_items(quiz)
    first, second = items[0][0], items[1][0]
    ci = wdb.correct_index(first)
    res = wdb.q("SELECT * FROM workout.answer_quiz(%s, %s, %s)", (quiz, first, (ci + 1) % 4))[0]
    assert res[1] is False and res[2] == ci  # 답한 문항: 정답 위치 바로 공개(PRD S31)
    # 다시 답해도 처음 결과 그대로(바꿔 답해 점수를 올릴 수 없다)
    assert wdb.q("SELECT * FROM workout.answer_quiz(%s, %s, %s)", (quiz, first, ci))[0] == res
    # 안 푼 문항의 정답은 어떤 경로로도 나오지 않는다
    assert wdb.error("SELECT * FROM workout.quiz_review(%s)", (quiz,)) == "QUIZ_NOT_FINISHED"
    with pytest.raises(errors.InsufficientPrivilege), wdb.conn.transaction():
        wdb.conn.execute("SELECT correct_index FROM workout.quiz_items WHERE id = %s", (second,))
    assert wdb.one("SELECT count(*) FROM workout.quiz_answers WHERE quiz_item_id = %s", (second,)) == 0
    # 잘못된 보기 번호로는 답이 기록되지 않는다(정답도 안 나옴)
    assert wdb.error("SELECT * FROM workout.answer_quiz(%s, %s, 9)", (quiz, second)) == "INVALID_INPUT"
    # 남의 퀴즈 문항에는 답할 수 없다
    wdb.act(wdb.bob)
    assert wdb.error("SELECT * FROM workout.answer_quiz(%s, %s, 0)", (quiz, second)) == "NOT_FOUND"
    wdb.act(wdb.alice)

    wdb.answer_all(quiz, True)  # 나머지(첫 문항은 이미 답함 = 멱등)
    wdb.q("SELECT * FROM workout.finish_quiz(%s)", (quiz,))
    assert wdb.q("SELECT * FROM workout.answer_quiz(%s, %s, 0)", (quiz, first))[0][2] == ci
    rows = wdb.q("SELECT item_id, chosen_index, is_correct, correct_index, correct_text, explanation, "
                 "choices, item_type FROM workout.quiz_review(%s)", (quiz,))
    assert len(rows) == len(items)
    r0 = rows[0]
    assert r0[0] == first and r0[1] == (ci + 1) % 4 and r0[2] is False and r0[3] == ci
    assert r0[4] == r0[6][ci] and r0[5]
    assert all(r[2] for r in rows[1:])
    assert all(r[5] for r in rows if r[7] in ("lexeme", "pattern", "dialogue_line"))


def test_others_cannot_review_quiz(wdb):
    wdb.play_steps("W01D1")  # S14까지 끝냄
    quiz = wdb.one("SELECT id FROM workout.quiz_sessions WHERE kind = 'daily_final' LIMIT 1")
    assert len(wdb.q("SELECT * FROM workout.quiz_review(%s)", (quiz,))) > 0
    wdb.act(wdb.bob)
    assert wdb.error("SELECT * FROM workout.quiz_review(%s)", (quiz,)) == "NOT_FOUND"
    assert wdb.one("SELECT count(*) FROM workout.quiz_items WHERE quiz_session_id = %s", (quiz,)) == 0
    assert wdb.one("SELECT count(*) FROM workout.quiz_answers WHERE quiz_session_id = %s", (quiz,)) == 0


def test_assessment_quiz_reveals_only_answered(wdb):
    _ready(wdb)
    wdb.one("SELECT workout.start_assessment(1)")
    quiz = wdb.one("SELECT workout.get_assessment(1)")["quiz"]["quiz_id"]
    item = wdb.quiz_items(quiz)[0][0]
    assert wdb.q("SELECT * FROM workout.answer_quiz(%s, %s, 0)", (quiz, item))[0][2] == wdb.correct_index(item)
    assert wdb.error("SELECT * FROM workout.quiz_review(%s)", (quiz,)) == "QUIZ_NOT_FINISHED"
    wdb.q("SELECT * FROM workout.finish_quiz(%s)", (quiz,))
    rows = wdb.q("SELECT chosen_index, correct_index FROM workout.quiz_review(%s)", (quiz,))
    assert rows[0][0] == 0 and rows[0][1] is not None
    assert all(r[0] is None for r in rows[1:])  # 안 푼 문항은 내 답 없음
