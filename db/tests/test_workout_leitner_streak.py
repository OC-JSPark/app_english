"""Leitner(PRD 2.8)·스트릭(PRD 6.1) DB 함수 테스트."""

import datetime as dt

import pytest


def test_leitner_interval_table(wdb):
    assert [wdb.one("SELECT workout.leitner_interval(%s)", (b,)) for b in range(6)] == [1, 1, 2, 4, 7, 14]


def _state(wdb, text):
    return wdb.q(
        "SELECT s.box, s.next_review_on, s.mastered_at IS NOT NULL FROM workout.user_lexeme_state s "
        "JOIN workout.lexemes l ON l.id = s.lexeme_id WHERE l.text = %s", (text,))[0]


def test_initial_box_from_first_final_test_and_s11_rule(wdb):
    d = wdb.day("W01D1")
    ids = {x["text"]: x["id"] for x in d["lexemes"]}
    wdb.play_steps("W01D1", until="word_sets")
    # 'nice'는 S11에서 2세트 ✗ → S14를 맞혀도 box 0
    sets = {str(n): {x: True for x in ids.values()} for n in (1, 2, 3)}
    sets["1"][ids["nice"]] = False
    sets["2"][ids["nice"]] = False
    wdb.save_step("W01D1", "word_sets", {"sets": sets})
    for step, state in (
        ("pattern_overlearn", {"counts": {p["id"]: 20 for p in d["patterns"]}}),
        ("ted_recall", {"segments": {s["id"]: "close" for s in d["ted"]["segments"]}}),
    ):
        assert wdb.save_step("W01D1", step, state)["completed"]
    quiz = wdb.one("SELECT workout.create_final_test('W01D1')")
    wdb.answer_all(quiz, {ids["meet"]: False})  # meet만 틀림
    wdb.q("SELECT * FROM workout.finish_quiz(%s)", (quiz,))
    tomorrow = dt.date.fromisoformat(wdb.today()) + dt.timedelta(days=1)
    assert _state(wdb, "name") == (1, tomorrow, False)
    assert _state(wdb, "meet") == (0, tomorrow, False)
    assert _state(wdb, "nice") == (0, tomorrow, False)

    # 재응시는 box를 바꾸지 않는다
    q2 = wdb.one("SELECT workout.create_final_test('W01D1')")
    wdb.answer_all(q2, True)
    wdb.q("SELECT * FROM workout.finish_quiz(%s)", (q2,))
    assert _state(wdb, "meet")[0] == 0


def _set_box(wdb, box, next_on):
    with wdb.as_admin():
        wdb.q("UPDATE workout.user_lexeme_state SET box = %s, next_review_on = %s, mastered_at = NULL "
              "WHERE user_id = %s", (box, next_on, wdb.alice))


@pytest.mark.parametrize("box, ok, expect_box, expect_days, mastered", [
    (0, True, 1, 1, False),
    (1, True, 2, 2, False),
    (2, True, 3, 4, False),
    (3, True, 4, 7, False),
    (4, True, 5, 14, False),
    (5, True, 5, None, True),
    (3, False, 1, 1, False),
    (5, False, 1, 1, False),
])
def test_srs_review_transitions(wdb, box, ok, expect_box, expect_days, mastered):
    wdb.play_steps("W01D1")
    today = dt.date.fromisoformat(wdb.today())
    _set_box(wdb, box, today)
    quiz = wdb.one("SELECT workout.create_quiz('srs', NULL)")
    items = wdb.quiz_items(quiz)
    assert len(items) == 3
    item_id, _t, _q, ref_id, _c = items[0]
    ci = wdb.correct_index(item_id)
    res = wdb.q("SELECT * FROM workout.answer_quiz(%s, %s, %s)", (quiz, item_id, ci if ok else (ci + 1) % 4))[0]
    assert res[1] is ok and res[3] == box and res[4] == expect_box
    b, nxt, m = wdb.q("SELECT box, next_review_on, mastered_at IS NOT NULL FROM workout.user_lexeme_state "
                      "WHERE lexeme_id = %s", (ref_id,))[0]
    assert b == expect_box and m is mastered
    assert nxt == (None if expect_days is None else today + dt.timedelta(days=expect_days))


def test_srs_nothing_due(wdb):
    assert wdb.error("SELECT workout.create_quiz('srs', NULL)") == "NOTHING_TO_REVIEW"
    wdb.play_steps("W01D1")
    assert wdb.error("SELECT workout.create_quiz('srs', NULL)") == "NOTHING_TO_REVIEW"  # 내일부터
    assert wdb.one("SELECT workout.get_home()")["review_due_count"] == 0
    _set_box(wdb, 1, dt.date.fromisoformat(wdb.today()))
    assert wdb.one("SELECT workout.get_home()")["review_due_count"] == 3


def test_weekly_quiz_requires_open_day6(wdb):
    assert wdb.error("SELECT workout.create_quiz('weekly', 1)") == "DAY_LOCKED"
    assert wdb.error("SELECT workout.create_quiz('weekly', 99)") == "NOT_FOUND"
    assert wdb.error("SELECT workout.create_quiz('monthly', 1)") == "INVALID_INPUT"


# ── 스트릭 ───────────────────────────────────────────────────────────
def _complete(wdb, code, date):
    with wdb.as_admin():
        wdb.q(
            "INSERT INTO workout.user_day_progress (user_id, day_id, completed_at, completed_local_date) "
            "SELECT %s, id, now(), %s FROM workout.days WHERE code = %s",
            (wdb.alice, date, code))


def _streak(wdb):
    return wdb.q("SELECT * FROM workout.streak()")[0]


def test_streak_rules(wdb):
    today = dt.date.fromisoformat(wdb.today())
    day = lambda n: today - dt.timedelta(days=n)
    assert _streak(wdb) == (0, 0)
    # 8일 전 ~ 4일 전 연속 3일(D1~D3) → 끊김 → 오늘 하나
    _complete(wdb, "W01D1", day(8))
    _complete(wdb, "W01D2", day(7))
    _complete(wdb, "W01D3", day(6))
    _complete(wdb, "W01D4", day(0))
    assert _streak(wdb) == (1, 3)


def test_streak_rest_day_after_day6_is_not_a_break(wdb):
    today = dt.date.fromisoformat(wdb.today())
    # D5(3일 전), D6(2일 전), 어제 = 휴식일(기록 없음), 오늘 다음 주 D1(→ W02D1 대신 같은 주 Day로 대체 가능)
    _complete(wdb, "W01D5", today - dt.timedelta(days=3))
    _complete(wdb, "W01D6", today - dt.timedelta(days=2))
    assert _streak(wdb) == (2, 2)  # 어제가 휴식일이라 아직 이어져 있음
    _complete(wdb, "W01D1", today)
    assert _streak(wdb) == (3, 3)


def test_streak_breaks_when_gap_without_day6(wdb):
    today = dt.date.fromisoformat(wdb.today())
    _complete(wdb, "W01D1", today - dt.timedelta(days=2))
    assert _streak(wdb) == (0, 1)
    _complete(wdb, "W01D2", today)
    assert _streak(wdb) == (1, 1)


def test_same_date_counts_once(wdb):
    today = dt.date.fromisoformat(wdb.today())
    _complete(wdb, "W01D1", today - dt.timedelta(days=1))
    _complete(wdb, "W01D2", today - dt.timedelta(days=1))
    _complete(wdb, "W01D3", today)
    assert _streak(wdb) == (2, 2)
    assert wdb.one("SELECT workout.get_stats()")["streak_current"] == 2
