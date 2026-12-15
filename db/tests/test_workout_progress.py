"""진도(PRD 2.4)·스텝 순서 잠금·완료 판정(2.5)·주간 점검(2.9) DB 함수 테스트."""

import json
import uuid


def test_new_user_starts_at_w01d1(wdb):
    home = wdb.one("SELECT workout.get_home()")
    assert home["current_day"]["code"] == "W01D1"
    assert home["today"]["next_step"] == "word_sound"
    assert home["streak"] == {"current": 0, "longest": 0}


def test_future_day_is_locked_and_preview_works(wdb):
    assert wdb.error("SELECT workout.get_day('W01D2')") == "DAY_LOCKED"
    assert wdb.error("SELECT * FROM workout.start_day('W01D2')") == "DAY_LOCKED"
    assert wdb.error("SELECT workout.get_day('W01D7')") == "DAY_LOCKED"
    assert wdb.error("SELECT workout.get_day('NOPE')") == "NOT_FOUND"
    pv = wdb.one("SELECT workout.get_day('W01D2', true)")
    assert pv["day"]["preview"] is True and pv["day"]["status"] == "locked"
    assert len(pv["lexemes"]) == 3 and len(pv["patterns"]) == 3
    assert pv["dialogue"] is None and pv["steps"] == []


def test_day_content_shape(wdb):
    d = wdb.day("W01D1")
    assert d["day"]["status"] == "current" and d["day"]["roleplay_text_mode"] == "full"
    assert [ln["seq"] for ln in d["dialogue"]["lines"]] == [1, 2, 3]
    assert all(ln["is_new"] for ln in d["dialogue"]["lines"])
    assert d["dialogue"]["total_lines"] == 10
    assert len(d["ted"]["segments"]) == 10
    assert len(d["steps"]) == 14
    assert [s["locked"] for s in d["steps"]] == [False] + [True] * 13
    assert all(lx["example"] for lx in d["lexemes"])
    # 오늘의 단어와 연결된 큐가 먼저
    p1 = next(p for p in d["patterns"] if p["code"] == "FXP01")
    assert p1["source_line"]["seq"] == 6
    assert len(p1["cues"]) == 5


def test_step_order_lock(wdb):
    assert wdb.error(
        "SELECT * FROM workout.save_step('W01D1', 'example_speak', '{}', 0, NULL)") == "STEP_LOCKED"
    assert wdb.error(
        "SELECT * FROM workout.log_speaking(gen_random_uuid(), 'W01D1', 'retell', 'none', NULL, NULL, 40000, NULL, NULL, NULL, NULL)"
    ) == "STEP_LOCKED"
    assert wdb.error("SELECT workout.create_final_test('W01D1')") == "STEP_LOCKED"
    assert wdb.error(
        "SELECT * FROM workout.save_journal('W01D1', 'Hi.', NULL, NULL)") == "STEP_LOCKED"
    # 미완료 상태로 저장은 되지만 완료되지 않는다
    r = wdb.save_step("W01D1", "word_sound", {"cards": {}})
    assert r["completed"] is False and len(r["unmet"]) == 3
    assert wdb.error(
        "SELECT * FROM workout.save_step('W01D1', 'example_speak', '{}', 0, NULL)") == "STEP_LOCKED"


def test_word_sound_completion_and_self_mark(wdb):
    lex = [x["id"] for x in wdb.day("W01D1")["lexemes"]]
    cards = {x: {"repeats": 3, "recalled": True} for x in lex}
    cards[lex[0]] = {"repeats": 2, "recalled": True}
    r = wdb.save_step("W01D1", "word_sound", {"cards": cards})
    assert r["unmet"] == [f"card:{lex[0]}"]
    cards[lex[0]] = {"repeats": 3, "recalled": False}
    r = wdb.save_step("W01D1", "word_sound", {"cards": cards}, delta=30)
    assert r["completed"] and r["unmet"] == [] and r["active_sec"] == 40
    marks = dict(wdb.q("SELECT lexeme_id::text, self_mark FROM workout.user_lexeme_state"))
    assert marks[lex[0]] == "unknown" and marks[lex[1]] == "known"
    # 완료 후 다시 저장해도 완료가 풀리지 않는다
    r2 = wdb.save_step("W01D1", "word_sound", {"cards": {}})
    assert r2["completed"] and r2["completed_at"] == r["completed_at"]


def test_recording_conditions(wdb):
    wdb.play_steps("W01D1", until="retell")
    r = wdb.save_step("W01D1", "retell", {})
    assert r["unmet"] == ["recording_30s"]
    wdb.log("W01D1", "retell", ms=29000)
    assert wdb.save_step("W01D1", "retell", {})["completed"] is False
    # 녹음 등록만으로도 완료가 다시 판정된다
    wdb.log("W01D1", "retell", ms=30000)
    assert wdb.one("SELECT completed_at IS NOT NULL FROM workout.user_step_progress WHERE step = 'retell'")


def test_five_sentences_needs_distinct_today_words(wdb):
    wdb.play_steps("W01D1", until="five_sentences")
    lex = [x["id"] for x in wdb.day("W01D1")["lexemes"]]
    wdb.log("W01D1", "five_sentences", ref_type="lexeme", ref_id=lex[0])
    wdb.log("W01D1", "five_sentences", ref_type="lexeme", ref_id=lex[0])
    wdb.log("W01D1", "five_sentences", ref_type="lexeme", ref_id=str(uuid.uuid4()))
    r = wdb.save_step("W01D1", "five_sentences", {})
    assert r["unmet"] == ["recordings:1/3"]


def test_writing_journal_counts(wdb):
    wdb.play_steps("W01D1", until="writing")
    r = wdb.q("SELECT * FROM workout.save_journal('W01D1', %s, 'memo', NULL)",
              ("My NAME is Mina. It was nice. We met yesterday!",))[0]
    assert r[0] == 3
    texts = dict(wdb.q("SELECT l.id, l.text FROM workout.lexemes l WHERE l.id = ANY(%s)", (r[1],)))
    assert sorted(texts.values()) == ["name", "nice"]  # met은 meet의 굴절이 아님
    s = wdb.save_step("W01D1", "writing", {})
    assert set(s["unmet"]) == {"used_words", "recording"}
    wdb.q("SELECT * FROM workout.save_journal('W01D1', %s, NULL, NULL)",
          ("My name is Mina. Nice day. I am meeting friends.",))
    wdb.log("W01D1", "writing")
    assert wdb.save_step("W01D1", "writing", {})["completed"]


def test_recall_validation(wdb):
    wdb.play_steps("W01D1", until="example_speak")
    lex = [x["id"] for x in wdb.day("W01D1")["lexemes"]]
    assert wdb.recall("W01D1", [{"step": "example_speak", "ref_id": x, "result": "close"} for x in lex]) == 3
    assert wdb.error("SELECT workout.save_recall('W01D1', %s::jsonb)",
                     (json.dumps([{"step": "example_speak", "ref_id": str(uuid.uuid4()), "result": "close"}]),)
                     ) == "INVALID_INPUT"
    assert wdb.error("SELECT workout.save_recall('W01D1', %s::jsonb)",
                     (json.dumps([{"step": "word_sets", "ref_id": lex[0], "set_no": 1, "result": "wrong"}]),)
                     ) == "STEP_LOCKED"
    # state에 판정이 없어도 recall 표로 완료
    r = wdb.save_step("W01D1", "example_speak", {"cards": {x: {"repeats": 3} for x in lex}})
    assert r["completed"]


def test_complete_day_and_progress(wdb):
    wdb.play_steps("W01D1", until="final_test")
    assert wdb.error("SELECT * FROM workout.complete_day('W01D1', workout._today())") == "STEP_INCOMPLETE"
    assert wdb.error("SELECT * FROM workout.complete_day('W01D1', workout._today() + 3)") == "INVALID_LOCAL_DATE"
    quiz = wdb.one("SELECT workout.create_final_test('W01D1')")
    items = wdb.quiz_items(quiz)
    # 3단어 + 3패턴 + TED 3 + 대화 응답(Day1 공개 줄 1–3 중 A→B 쌍 1개)
    assert [i[1] for i in items].count("lexeme") == 3
    assert [i[1] for i in items].count("pattern") == 3
    assert [i[1] for i in items].count("segment") == 3
    assert [i[1] for i in items].count("dialogue_line") == 1
    for _id, _t, _q, _r, choices in items:
        assert len(choices) == 4 and len(set(choices)) == 4
    wdb.answer_all(quiz, True)
    fin = wdb.q("SELECT * FROM workout.finish_quiz(%s)", (quiz,))[0]
    assert fin == (10, 10, 100, True)
    first = wdb.complete_day("W01D1")
    assert first[3] is True
    again = wdb.complete_day("W01D1")
    assert again[3] is False and again[1] == first[1]
    assert wdb.one("SELECT workout.get_home()")["current_day"]["code"] == "W01D2"
    # 끝낸 Day는 다시 열 수 있고 진도는 그대로
    assert wdb.day("W01D1")["day"]["status"] == "done"
    wdb.save_step("W01D1", "word_sound", {"cards": {}})
    assert wdb.one("SELECT workout.get_home()")["current_day"]["code"] == "W01D2"
    d2 = wdb.day("W01D2")
    assert [(ln["seq"], ln["is_new"]) for ln in d2["dialogue"]["lines"]] == [
        (1, False), (2, False), (3, False), (4, True), (5, True), (6, True)]
    assert d2["day"]["roleplay_text_mode"] == "full"


def test_final_test_retake_keeps_best(wdb):
    wdb.play_steps("W01D1", until="final_test")
    q1 = wdb.one("SELECT workout.create_final_test('W01D1')")
    wdb.answer_all(q1, False)
    assert wdb.q("SELECT * FROM workout.finish_quiz(%s)", (q1,))[0] == (10, 0, 0, False)
    step = wdb.q("SELECT state, completed_at FROM workout.user_step_progress WHERE step = 'final_test'")[0]
    assert step[0] == {"attempts": 1, "best_score": 0, "passed": False} and step[1] is not None
    q2 = wdb.one("SELECT workout.create_final_test('W01D1')")
    wdb.answer_all(q2, True)
    wdb.q("SELECT * FROM workout.finish_quiz(%s)", (q2,))
    assert wdb.q("SELECT best_test_score, test_passed FROM workout.user_day_progress")[0] == (100, True)
    # 끝낸 퀴즈에는 새 답을 낼 수 없다
    item = wdb.quiz_items(q2)[0][0]
    wdb.q("SELECT * FROM workout.answer_quiz(%s, %s, 0)", (q2, item))  # 이미 답한 문항 = 같은 결과
    with wdb.as_admin():
        wdb.q("DELETE FROM workout.quiz_answers WHERE quiz_item_id = %s", (item,))
    assert wdb.error("SELECT * FROM workout.answer_quiz(%s, %s, 0)", (q2, item)) == "QUIZ_FINISHED"


def test_answer_is_idempotent(wdb):
    wdb.play_steps("W01D1", until="final_test")
    q = wdb.one("SELECT workout.create_final_test('W01D1')")
    item = wdb.quiz_items(q)[0][0]
    ci = wdb.correct_index(item)
    a1 = wdb.q("SELECT * FROM workout.answer_quiz(%s, %s, %s)", (q, item, (ci + 1) % 4))[0]
    a2 = wdb.q("SELECT * FROM workout.answer_quiz(%s, %s, %s)", (q, item, ci))[0]
    # 0009: 답한 문항의 정답 위치는 바로 준다(PRD S31). 다시 답해도 처음 결과 그대로
    assert a1 == a2 and a1[1] is False and a1[2] == ci
    assert wdb.error("SELECT * FROM workout.answer_quiz(%s, %s, 7)", (q, wdb.quiz_items(q)[1][0])) == "INVALID_INPUT"


def test_completion_mode_day5(wdb):
    for n in range(1, 5):
        wdb.play_steps(f"W01D{n}")
        wdb.complete_day(f"W01D{n}")
    d5 = wdb.day("W01D5")
    assert d5["day"]["completion_mode"] is True and d5["day"]["roleplay_text_mode"] == "off"
    assert len(d5["dialogue"]["lines"]) == 10 and not any(ln["is_new"] for ln in d5["dialogue"]["lines"])
    wdb.play_steps("W01D5", until="dialogue_mimmem")
    dlg = d5["dialogue"]["id"]
    wdb.log("W01D5", "dialogue_mimmem", ref_type="dialogue", ref_id=dlg, meta={"role": "B"})
    r = wdb.save_step("W01D5", "dialogue_mimmem", {"listened": True, "recited": {"A": "smooth", "B": "smooth"}})
    assert r["unmet"] == ["recording:A"]
    wdb.log("W01D5", "dialogue_mimmem", ref_type="dialogue", ref_id=dlg, meta={"role": "A"})
    assert wdb.save_step("W01D5", "dialogue_mimmem",
                         {"listened": True, "recited": {"A": "smooth", "B": "smooth"}})["completed"]


def test_weekly_check_then_rest_skip_then_not_ready(wdb):
    wdb.finish_week1_study()
    home = wdb.one("SELECT workout.get_home()")
    assert home["current_day"]["code"] == "W01D6" and home["today"] is None
    d6 = wdb.day("W01D6")
    assert d6["steps"] == [] and len(d6["dialogue"]["lines"]) == 10
    assert wdb.error("SELECT * FROM workout.complete_day('W01D6', workout._today())") == "NOT_STUDY_DAY"

    dlg = d6["dialogue"]["id"]
    quiz = wdb.one("SELECT workout.create_quiz('weekly', 1)")
    assert len(wdb.quiz_items(quiz)) == 15
    args = ("some_stops", json.dumps({"A": "success", "B": "partial"}), quiz,
            json.dumps({"0": True, "1": False}), "goal", wdb.today())
    sql = "SELECT * FROM workout.save_weekly_check(1, %s, %s::jsonb, %s, %s::jsonb, %s, %s::date)"
    assert wdb.error(sql, args) == "CHECK_INCOMPLETE"
    wdb.log("W01D6", None, ref_type="dialogue", ref_id=dlg, meta={"role": "B"}, rating="smooth")
    wdb.log("W01D6", None, ref_type="dialogue_role", ref_id=dlg, meta={"role": "A"})
    wdb.log("W01D6", None, ref_type="dialogue_role", ref_id=dlg, meta={"role": "B"})
    assert wdb.one("SELECT context FROM workout.user_speaking_logs WHERE day_id = %s LIMIT 1",
                   (d6["day"]["id"],)) == "weekly_check"
    assert wdb.error(sql, args) == "CHECK_INCOMPLETE"  # 퀴즈 미완료
    wdb.answer_all(quiz, True)
    wdb.q("SELECT * FROM workout.finish_quiz(%s)", (quiz,))
    bad = args[:3] + (json.dumps({"0": True}),) + args[4:]
    assert wdb.error(sql, bad) == "CHECK_INCOMPLETE"  # Can-do 1번 빠짐
    r = wdb.q(sql, args)[0]
    assert r[0] == 1 and r[1] == "W01D6" and r[3] is True
    assert wdb.q(sql, args)[0][3] is False  # 다시 보내도 완료 날짜는 그대로

    week = wdb.one("SELECT workout.get_week(1)")
    assert week["status"] == "done" and week["progress_pct"] == 100
    assert week["weekly_check"]["can_do_results"] == {"0": True, "1": False}
    assert [d["status"] for d in week["days"]] == ["done"] * 6 + ["rest"]
    assert len(week["dialogue"]["revealed_lines"]) == 10

    # Day 7(휴식)을 건너뛰고 W02D1 — 준비 중이라 막힌다
    home = wdb.one("SELECT workout.get_home()")
    assert home["current_day"]["code"] == "W02D1" and home["current_day"]["is_ready"] is False
    assert wdb.error("SELECT workout.get_day('W02D1')") == "NOT_READY"
    cur = wdb.one("SELECT workout.get_curriculum()")
    assert cur["current_week_no"] == 2
    w1 = cur["phases"][0]["weeks"][0]
    assert w1["week_no"] == 1 and w1["status"] == "done"


def test_settings(wdb):
    wdb.q("SELECT workout.save_settings('민지', 'en', 0.9, true, 2.0, 'Asia/Seoul', true)")
    row = wdb.q("SELECT nickname, subtitle_pref, tts_rate, drill_auto, gap_factor, onboarded_at IS NOT NULL "
                "FROM workout.user_settings")[0]
    assert row[0] == "민지" and row[1] == "en" and float(row[2]) == 0.9 and row[5] is True
    wdb.q("SELECT workout.save_settings(NULL, NULL, NULL, NULL, NULL, NULL, NULL)")
    assert wdb.one("SELECT nickname FROM workout.user_settings") == "민지"
    assert wdb.error("SELECT workout.save_settings('열세글자가넘는아주긴닉네임', NULL, NULL, NULL, NULL, NULL, NULL)") == "INVALID_INPUT"
    assert wdb.error("SELECT workout.save_settings(NULL, NULL, NULL, NULL, NULL, 'Mars/Base', NULL)") == "INVALID_INPUT"
    assert wdb.one("SELECT workout.get_home()")["onboarded"] is True


def test_stats_after_one_day(wdb):
    wdb.play_steps("W01D1")
    wdb.complete_day("W01D1")
    s = wdb.one("SELECT workout.get_stats()")
    assert s["completed_days"] == 1 and s["streak_current"] == 1
    assert s["learned_words"] == 3 and s["overlearn_total"] == 60
    assert s["total_active_sec"] == 130 and s["test_avg"] == 100
    assert s["recent_tests"] == [{"day_code": "W01D1", "score": 100}]


def test_stats_split_words_and_expressions(wdb):
    """0010: 단어(word)와 표현(expression)을 따로 센다. 예전엔 합쳐 세서 '익힌 단어 N/800'이 800을 넘을 수 있었다."""
    d = wdb.day("W01D1")
    first = d["lexemes"][0]["id"]
    with wdb.as_admin():
        wdb.q("UPDATE workout.lexemes SET kind = 'expression' WHERE id = %s", (first,))
        totals = wdb.q("SELECT count(*) FILTER (WHERE kind = 'word'), count(*) FILTER (WHERE kind = 'expression') "
                       "FROM workout.lexemes")[0]
    wdb.play_steps("W01D1")
    wdb.complete_day("W01D1")
    s = wdb.one("SELECT workout.get_stats()")
    assert s["learned_words"] == 2 and s["learned_expressions"] == 1
    assert s["mastered_words"] == 0 and s["mastered_expressions"] == 0
    assert (s["total_words"], s["total_expressions"]) == totals
    # 남의 통계와 섞이지 않는다: 다른(로그인 안 한) 세션은 함수 자체가 막힌다
    wdb.act(None)
    assert wdb.error("SELECT workout.get_stats()") == "UNAUTHENTICATED"


def test_listen_item_prompt_is_kind_aware(wdb):
    """0010: 듣기 문항 안내가 표현이면 '들리는 표현을 고르세요'."""
    with wdb.as_admin():
        wdb.q("UPDATE workout.lexemes SET kind = 'expression' WHERE id IN "
              "(SELECT dl.lexeme_id FROM workout.day_lexemes dl JOIN workout.days x ON x.id = dl.day_id "
              "WHERE x.code = 'W01D1')")
    wdb.play_steps("W01D1", until="final_test")
    quiz = wdb.one("SELECT workout.create_final_test('W01D1')")
    prompts = {p for (p,) in wdb.q("SELECT prompt FROM workout.quiz_items WHERE quiz_session_id = %s AND qtype = 'listen'",
                                   (quiz,))}
    assert prompts == {"들리는 표현을 고르세요"}


def test_weekly_check_flow_rejected_on_assessment_day(wdb):
    """0008: 0006 임시 규칙 종료. 월간·최종 평가일은 주간 점검 흐름으로 완료할 수 없다(F22 평가 흐름으로)."""
    with wdb.as_admin():
        wdb.q("UPDATE workout.days SET type = 'monthly_assessment' WHERE code = 'W01D6'")
    wdb.finish_week1_study()
    assert wdb.one("SELECT workout.get_home()")["current_day"]["code"] == "W01D6"
    assert wdb.error("SELECT workout.create_quiz('weekly', 1)") == "NOT_WEEKLY_CHECK"
    assert wdb.error(
        "SELECT * FROM workout.save_weekly_check(1, 'smooth', %s::jsonb, NULL, %s::jsonb, NULL, %s::date)",
        (json.dumps({"A": "success", "B": "success"}), json.dumps({"0": True, "1": True}), wdb.today()),
    ) == "NOT_WEEKLY_CHECK"


def test_stats_can_do_totals_exclude_assessment_weeks(wdb):
    """0012: 평가 주(Day 6 = 월간·최종 평가)는 Can-do 분모에서 뺀다. 안 그러면 다 마쳐도 'n/전체'를 못 채운다."""
    def p1():
        return next(p for p in wdb.one("SELECT workout.get_stats()")["can_do_by_phase"] if p["phase_code"] == "P1")

    before = p1()
    with wdb.as_admin():
        w1 = wdb.one("SELECT cardinality(can_do) FROM workout.weeks WHERE week_no = 1")
        wdb.q("UPDATE workout.days SET type = 'monthly_assessment' WHERE code = 'W01D6'")
    after = p1()
    assert w1 > 0
    assert after["total"] == before["total"] - w1 and after["weeks_total"] == before["weeks_total"] - 1


def test_stats_can_do_by_phase_and_speaking_count(wdb):
    """0011: 페이즈별 Can-do 현황(주간 점검 결과 기준)과 말하기 녹음 횟수. 테스트 추이는 최대 20 Day."""
    s0 = wdb.one("SELECT workout.get_stats()")
    assert s0["speaking_count"] == 0
    p1 = next(p for p in s0["can_do_by_phase"] if p["phase_code"] == "P1")
    assert p1["achieved"] == 0 and p1["weeks_checked"] == 0
    # 0012: 분모는 Day 6이 주간 점검인 주만(평가 주에는 Can-do 체크가 없다)
    only_check = ("EXISTS (SELECT 1 FROM workout.days d6 WHERE d6.week_id = w.id AND d6.type = 'weekly_check')")
    with wdb.as_admin():
        total = wdb.one("SELECT coalesce(sum(cardinality(w.can_do)), 0) FROM workout.weeks w "
                        "JOIN workout.phases ph ON ph.id = w.phase_id WHERE ph.code = 'P1' AND " + only_check)
        weeks = wdb.one("SELECT count(*) FROM workout.weeks w JOIN workout.phases ph ON ph.id = w.phase_id "
                        "WHERE ph.code = 'P1' AND " + only_check)
    assert (p1["total"], p1["weeks_total"]) == (total, weeks)

    wdb.finish_week1_study()
    d6 = wdb.day("W01D6")
    dlg = d6["dialogue"]["id"]
    quiz = wdb.one("SELECT workout.create_quiz('weekly', 1)")
    wdb.log("W01D6", None, ref_type="dialogue", ref_id=dlg, meta={"role": "B"}, rating="smooth")
    wdb.log("W01D6", None, ref_type="dialogue_role", ref_id=dlg, meta={"role": "A"})
    wdb.log("W01D6", None, ref_type="dialogue_role", ref_id=dlg, meta={"role": "B"})
    wdb.answer_all(quiz, True)
    wdb.q("SELECT * FROM workout.finish_quiz(%s)", (quiz,))
    wdb.q("SELECT * FROM workout.save_weekly_check(1, 'smooth', %s::jsonb, %s, %s::jsonb, NULL, %s::date)",
          (json.dumps({"A": "success", "B": "success"}), quiz, json.dumps({"0": True, "1": False}), wdb.today()))

    s = wdb.one("SELECT workout.get_stats()")
    logs = wdb.one("SELECT count(*) FROM workout.user_speaking_logs")
    assert s["speaking_count"] == logs and logs >= 3
    p1 = next(p for p in s["can_do_by_phase"] if p["phase_code"] == "P1")
    assert p1["achieved"] == 1 and p1["weeks_checked"] == 1
    assert [p["phase_code"] for p in s["can_do_by_phase"]] == sorted(p["phase_code"] for p in s["can_do_by_phase"])
    assert len(s["recent_tests"]) <= 20

    # 다른 사용자에게는 내 점검·녹음이 섞이지 않는다
    wdb.act(wdb.bob)
    other = wdb.one("SELECT workout.get_stats()")
    assert other["speaking_count"] == 0
    assert all(p["achieved"] == 0 and p["weeks_checked"] == 0 for p in other["can_do_by_phase"])
