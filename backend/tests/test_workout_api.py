"""workout Data API 테스트 (엔드포인트·에러 코드·흐름). DB가 없으면 건너뛴다."""

import pytest
from app.main import app
from fastapi.testclient import TestClient
from sqlalchemy import text

from tests.conftest import today

pytestmark = pytest.mark.anyio


# ── 로그인 필수 (DB 없이도 실행) ─────────────────────────────────────
def _workout_routes() -> list[tuple[str, str]]:
    spec = app.openapi()
    out = []
    for path, ops in spec["paths"].items():
        if path.startswith(("/v1/workout", "/v1/me")):
            for method in ops:
                out.append((method.upper(), path))
    return out


@pytest.mark.parametrize("method, path", _workout_routes())
def test_every_data_route_requires_login(method, path):
    url = (path.replace("{code}", "W01D1").replace("{step}", "word_sound").replace("{week_no}", "1")
           .replace("{quiz_id}", "00000000-0000-0000-0000-000000000000")
           .replace("{lexeme_id}", "00000000-0000-0000-0000-000000000000"))
    res = TestClient(app).request(method, url, json={})
    assert res.status_code == 401
    assert res.json()["error"]["code"] == "UNAUTHORIZED"


def test_openapi_has_all_planned_routes():
    routes = set(_workout_routes())
    for r in [
        ("GET", "/v1/workout/settings"), ("PUT", "/v1/workout/settings"), ("GET", "/v1/workout/home"),
        ("GET", "/v1/workout/curriculum"), ("GET", "/v1/workout/weeks/{week_no}"),
        ("GET", "/v1/workout/days/{code}"), ("POST", "/v1/workout/days/{code}/start"),
        ("PUT", "/v1/workout/days/{code}/steps/{step}"), ("POST", "/v1/workout/days/{code}/speaking-logs"),
        ("PUT", "/v1/workout/days/{code}/recall"), ("PUT", "/v1/workout/days/{code}/journal"),
        ("POST", "/v1/workout/days/{code}/final-test"), ("POST", "/v1/workout/quizzes"),
        ("POST", "/v1/workout/quizzes/{quiz_id}/answers"), ("POST", "/v1/workout/quizzes/{quiz_id}/finish"),
        ("POST", "/v1/workout/days/{code}/complete"), ("PUT", "/v1/workout/weeks/{week_no}/weekly-check"),
        ("GET", "/v1/workout/lexemes"), ("GET", "/v1/workout/lexemes/{lexeme_id}"),
        ("PATCH", "/v1/workout/lexemes/{lexeme_id}/mark"), ("GET", "/v1/workout/stats"),
        ("GET", "/v1/workout/history"), ("PATCH", "/v1/me/profile"), ("DELETE", "/v1/me"),
    ]:
        assert r in routes, r


# ── DB 사용 ─────────────────────────────────────────────────────────
async def test_settings_partial_update(wapi):
    s = await wapi.req("GET", "/workout/settings")
    assert s["onboarded"] is False and s["gap_factor"] == 1.5
    s = await wapi.req("PUT", "/workout/settings", {"nickname": "민지", "onboarded": True, "tts_rate": 0.8})
    assert s["nickname"] == "민지" and s["onboarded"] and s["tts_rate"] == 0.8
    s = await wapi.req("PUT", "/workout/settings", {"drill_auto": True})
    assert s["nickname"] == "민지" and s["drill_auto"] is True
    assert await wapi.error("PUT", "/workout/settings", {"timezone": "Mars/Base"}, status=422) == "INVALID_INPUT"
    assert await wapi.error("PUT", "/workout/settings", {"tts_rate": 5}, status=422) == "VALIDATION_ERROR"
    bob = await wapi.req("GET", "/workout/settings", user=wapi.bob)
    assert bob["nickname"] is None


async def test_day_access_and_error_codes(wapi):
    home = await wapi.req("GET", "/workout/home")
    assert home["current_day"]["code"] == "W01D1" and home["today"]["next_step"] == "word_sound"
    assert await wapi.error("GET", "/workout/days/W01D2", status=403) == "DAY_LOCKED"
    assert await wapi.error("GET", "/workout/days/W99D1", status=404) == "NOT_FOUND"
    pv = await wapi.req("GET", "/workout/days/W01D2", params={"preview": "true"})
    assert pv["day"]["preview"] is True and pv["dialogue"] is None
    d = await wapi.req("GET", "/workout/days/W01D1")
    assert len(d["steps"]) == 14 and d["steps"][1]["locked"] is True
    start = await wapi.req("POST", "/workout/days/W01D1/start")
    assert (await wapi.req("POST", "/workout/days/W01D1/start"))["started_at"] == start["started_at"]
    assert await wapi.error("PUT", "/workout/days/W01D1/steps/retell", {"state": {}}, status=409) == "STEP_LOCKED"
    assert await wapi.error("PUT", "/workout/days/W01D1/steps/nope", {"state": {}}, status=422) == "VALIDATION_ERROR"
    assert await wapi.error("POST", "/workout/days/W01D1/final-test", status=409) == "STEP_LOCKED"
    assert await wapi.error("POST", "/workout/days/W01D1/complete", {"client_local_date": today()},
                            status=409) == "STEP_INCOMPLETE"
    assert await wapi.error("POST", "/workout/quizzes", {"kind": "srs"}, status=409) == "NOTHING_TO_REVIEW"
    r = await wapi.req("PUT", "/workout/days/W01D1/steps/word_sound", {"state": {"cards": {}}})
    assert r["completed"] is False and len(r["unmet"]) == 3


async def test_full_day_flow(wapi):
    fin = await wapi.play_day("W01D1", until="final_test")
    assert fin == {}
    quiz = await wapi.req("POST", "/workout/days/W01D1/final-test", expect=201)
    assert quiz["kind"] == "daily_final" and quiz["total"] == len(quiz["items"]) == 10
    for item in quiz["items"]:
        assert "correct_index" not in item and len(item["choices"]) == 4
    dialog = [i for i in quiz["items"] if i["qtype"] == "dialogue_response"]
    assert dialog and dialog[0]["audio_text"]
    await wapi.answer_all(quiz)
    fin = await wapi.req("POST", f"/workout/quizzes/{quiz['quiz_id']}/finish")
    assert fin["score"] == 100 and fin["passed"] is True
    assert await wapi.req("POST", f"/workout/quizzes/{quiz['quiz_id']}/finish") == fin  # 멱등

    done = await wapi.complete("W01D1")
    assert done["newly_completed"] and done["next_day_code"] == "W01D2"
    assert done["streak"] == {"current": 1, "longest": 1}
    again = await wapi.complete("W01D1")
    assert again["newly_completed"] is False

    home = await wapi.req("GET", "/workout/home")
    assert home["current_day"]["code"] == "W01D2"
    assert home["last_test"] == {"day_code": "W01D1", "score": 100, "passed": True}
    assert home["dialogue"] == {"week_no": 1, "learned_lines": 3, "total_lines": 10}
    assert any(c["done"] for c in home["week_checks"])

    week = await wapi.req("GET", "/workout/weeks/1")
    assert week["days"][0]["status"] == "done" and week["days"][0]["test_score"] == 100
    assert week["days"][1]["status"] == "current" and week["status"] == "in_progress"
    assert [ln["seq"] for ln in week["dialogue"]["revealed_lines"]] == [1, 2, 3]
    cur = await wapi.req("GET", "/workout/curriculum")
    assert cur["current_week_no"] == 1

    stats = await wapi.req("GET", "/workout/stats")
    assert stats["completed_days"] == 1 and stats["learned_words"] == 3 and stats["test_avg"] == 100
    # 0010: 단어·표현 분리 키 (픽스처 단어는 모두 kind=word)
    assert stats["learned_expressions"] == 0 and stats["mastered_expressions"] == 0
    assert stats["total_words"] >= 3 and stats["total_expressions"] >= 0
    hist = await wapi.req("GET", "/workout/history")
    assert hist["items"][0]["day_code"] == "W01D1"
    assert hist["items"][0]["journal_first_line"].startswith("I like the word")

    # bob에게는 아무것도 안 보인다
    bob_home = await wapi.req("GET", "/workout/home", user=wapi.bob)
    assert bob_home["current_day"]["code"] == "W01D1" and bob_home["last_test"] is None


async def test_other_user_cannot_touch_quiz(wapi):
    await wapi.play_day("W01D1", until="final_test")
    quiz = await wapi.req("POST", "/workout/days/W01D1/final-test", expect=201)
    res = await wapi.req("POST", f"/workout/quizzes/{quiz['quiz_id']}/answers",
                         {"item_id": quiz["items"][0]["id"], "chosen_index": 0}, user=wapi.bob, expect=404)
    assert res["error"]["code"] == "NOT_FOUND"
    res = await wapi.req("POST", f"/workout/quizzes/{quiz['quiz_id']}/finish", user=wapi.bob, expect=404)
    assert res["error"]["code"] == "NOT_FOUND"
    # 같은 문항에 다시 답하면 처음 결과 그대로
    item = quiz["items"][0]
    a1 = await wapi.req("POST", f"/workout/quizzes/{quiz['quiz_id']}/answers",
                        {"item_id": item["id"], "chosen_index": 0})
    a2 = await wapi.req("POST", f"/workout/quizzes/{quiz['quiz_id']}/answers",
                        {"item_id": item["id"], "chosen_index": 1})
    assert a1 == a2 and a1["box_before"] is None


async def test_speaking_log_recall_journal(wapi):
    await wapi.play_day("W01D1", until="example_speak")
    d = await wapi.req("GET", "/workout/days/W01D1")
    lex = [x["id"] for x in d["lexemes"]]
    saved = await wapi.req("PUT", "/workout/days/W01D1/recall",
                           {"items": [{"step": "example_speak", "ref_id": x, "result": "close"} for x in lex]})
    assert saved == {"saved": 3}
    assert await wapi.error("PUT", "/workout/days/W01D1/recall",
                            {"items": [{"step": "word_sets", "ref_id": lex[0], "result": "wrong"}]},
                            status=409) == "STEP_LOCKED"
    log = {"id": "5d0c0b8e-0000-4000-8000-000000000001", "step": "example_speak", "duration_ms": 3000}
    first = await wapi.req("POST", "/workout/days/W01D1/speaking-logs", log, expect=201)
    second = await wapi.req("POST", "/workout/days/W01D1/speaking-logs", {**log, "self_rating": "smooth"},
                            expect=201)
    assert first["created"] is True and second["created"] is False
    assert await wapi.error("POST", "/workout/days/W01D1/speaking-logs", {**log, "duration_ms": 0},
                            status=422) == "VALIDATION_ERROR"
    assert await wapi.error("PUT", "/workout/days/W01D1/journal", {"body_en": "Hi."},
                            status=409) == "STEP_LOCKED"
    d = await wapi.req("GET", "/workout/days/W01D1")
    assert len(d["recall"]) == 3 and d["speaking_logs"][0]["self_rating"] == "smooth"


async def test_journal_counts(wapi):
    await wapi.play_day("W01D1", until="writing")
    res = await wapi.req("PUT", "/workout/days/W01D1/journal",
                         {"body_en": "My name is Tom. Nice to meet you! I'm meeting friends.", "unknown_notes": "x"})
    assert res["sentence_count"] == 3 and len(res["used_lexeme_ids"]) == 3


async def test_invalid_local_date(wapi):
    await wapi.play_day("W01D1")
    code = await wapi.error("POST", "/workout/days/W01D1/complete", {"client_local_date": "2020-01-01"},
                            status=422)
    assert code == "INVALID_LOCAL_DATE"


async def test_weekly_check_flow(wapi):
    for n in range(1, 6):
        await wapi.play_day(f"W01D{n}")
        await wapi.complete(f"W01D{n}")
    home = await wapi.req("GET", "/workout/home")
    assert home["current_day"]["code"] == "W01D6" and home["today"] is None
    d6 = await wapi.req("GET", "/workout/days/W01D6")
    dlg = d6["dialogue"]["id"]
    quiz = await wapi.req("POST", "/workout/quizzes", {"kind": "weekly", "week_no": 1}, expect=201)
    assert quiz["kind"] == "weekly" and quiz["total"] == 15
    body = {"recitation_rating": "smooth", "roleplay_ratings": {"A": "success", "B": "partial"},
            "quiz_id": quiz["quiz_id"], "can_do_results": {"0": True, "1": True}, "next_goal": "더 빨리",
            "client_local_date": today()}
    assert await wapi.error("PUT", "/workout/weeks/1/weekly-check", body, status=409) == "CHECK_INCOMPLETE"
    await wapi.log("W01D6", None, ref_type="dialogue", ref_id=dlg, meta={"role": "B"})
    for r in ("A", "B"):
        await wapi.log("W01D6", None, ref_type="dialogue_role", ref_id=dlg, meta={"role": r})
    for item in quiz["items"]:
        ci = await wapi.correct_index(item["id"])
        ans = await wapi.req("POST", f"/workout/quizzes/{quiz['quiz_id']}/answers",
                             {"item_id": item["id"], "chosen_index": ci})
        assert ans["box_after"] == ans["box_before"] + 1  # weekly = Leitner 반영
    await wapi.req("POST", f"/workout/quizzes/{quiz['quiz_id']}/finish")
    res = await wapi.req("PUT", "/workout/weeks/1/weekly-check", body)
    assert res["day_code"] == "W01D6" and res["newly_completed"] is True
    week = await wapi.req("GET", "/workout/weeks/1")
    assert week["status"] == "done" and week["weekly_check"]["next_goal"] == "더 빨리"
    home = await wapi.req("GET", "/workout/home")
    assert home["current_day"]["code"] == "W02D1" and home["current_day"]["is_ready"] is False
    assert await wapi.error("GET", "/workout/days/W02D1", status=403) == "NOT_READY"
    assert await wapi.error("PUT", "/workout/weeks/2/weekly-check", body, status=403) == "DAY_LOCKED"


async def test_lexemes(wapi):
    page = await wapi.req("GET", "/workout/lexemes", params={"q": "teach"})
    assert page["total"] >= 1 and any(i["text"] == "teacher" for i in page["items"])
    lex_id = next(i["id"] for i in page["items"] if i["text"] == "teacher")
    assert (await wapi.req("PATCH", f"/workout/lexemes/{lex_id}/mark", {"mark": "unknown"}))["self_mark"] == "unknown"
    unknown = await wapi.req("GET", "/workout/lexemes", params={"status": "unknown"})
    assert [i["id"] for i in unknown["items"]] == [lex_id]
    detail = await wapi.req("GET", f"/workout/lexemes/{lex_id}")
    assert detail["state"]["self_mark"] == "unknown" and detail["examples"][0]["is_primary"]
    assert detail["dialogue_lines"] == []  # 아직 배운 대화문 없음
    assert await wapi.error("GET", "/workout/lexemes/00000000-0000-0000-0000-000000000000",
                            status=404) == "NOT_FOUND"
    assert await wapi.error("PATCH", "/workout/lexemes/00000000-0000-0000-0000-000000000000/mark",
                            {"mark": "known"}, status=404) == "NOT_FOUND"
    small = await wapi.req("GET", "/workout/lexemes", params={"page_size": 2, "kind": "word"})
    assert len(small["items"]) == 2 and small["next_page"] == 2


async def test_profile_and_delete_account(wapi):
    p = await wapi.req("PATCH", "/me/profile", {"display_name": "민지"})
    assert p["display_name"] == "민지"
    await wapi.req("PUT", "/workout/settings", {"nickname": "민지"})
    await wapi.req("DELETE", "/me", expect=204)
    assert await wapi.error("GET", "/me/profile", status=404) == "NOT_FOUND"
    s = await wapi.req("GET", "/workout/settings")
    assert s["nickname"] is None  # 설정도 같이 지워짐
    assert (await wapi.req("GET", "/me/profile", user=wapi.bob))["user_id"] == str(wapi.bob)


async def _as_admin(wapi, sql: str) -> None:
    role = (await wapi.conn.execute(text("SELECT current_user"))).scalar_one()
    await wapi.conn.execute(text("RESET ROLE"))
    await wapi.conn.execute(text(sql))
    await wapi.conn.execute(text(f"SET LOCAL ROLE {role}"))


async def test_monthly_assessment_flow(wapi):
    """F22(0008): 평가일은 weekly-check가 아니라 /weeks/{n}/assessment 흐름으로 완료한다."""
    await _as_admin(wapi, "UPDATE workout.days SET type = 'monthly_assessment' WHERE code = 'W01D6'")
    assert await wapi.error("GET", "/workout/weeks/1/assessment", status=403) == "DAY_LOCKED"
    for n in range(1, 6):
        await wapi.play_day(f"W01D{n}")
        await wapi.complete(f"W01D{n}")
    # 0006 임시 규칙 종료
    assert await wapi.error("POST", "/workout/quizzes", {"kind": "weekly", "week_no": 1},
                            status=409) == "NOT_WEEKLY_CHECK"
    a = await wapi.req("GET", "/workout/weeks/1/assessment")
    assert a["status"] == "not_started" and a["kind"] == "monthly" and a["questions"] == []
    a = await wapi.req("POST", "/workout/weeks/1/assessment")
    assert a["status"] == "in_progress" and len(a["questions"]) == 5
    assert [q["kind"] for q in a["questions"]][:3] == ["anchor"] * 3
    assert len(a["quiz_items"]) == a["quiz"]["total"] > 0 and a["answered_item_ids"] == []
    assert all("correct_index" not in i for i in a["quiz_items"])
    assert (await wapi.req("POST", "/workout/weeks/1/assessment"))["quiz"]["quiz_id"] == a["quiz"]["quiz_id"]

    body = {"recitation_rating": "smooth", "roleplay_ratings": {"A": "success", "B": "partial"},
            "rubric": {"fluency": 1, "accuracy": 2, "pronunciation": 1, "interaction": 2},
            "went_well": "끝까지", "to_change": "시제", "next_goal": "길게", "client_local_date": today()}
    assert await wapi.error("PUT", "/workout/weeks/1/assessment", body, status=409) == "CHECK_INCOMPLETE"
    bad = {**body, "rubric": {"fluency": 9, "accuracy": 2, "pronunciation": 1, "interaction": 2}}
    assert await wapi.error("PUT", "/workout/weeks/1/assessment", bad, status=422) == "INVALID_INPUT"

    dlg = (await wapi.req("GET", "/workout/days/W01D6"))["dialogue"]["id"]
    await wapi.log("W01D6", None, ref_type="dialogue", ref_id=dlg, meta={"role": "B"})
    for r in ("A", "B"):
        await wapi.log("W01D6", None, ref_type="dialogue_role", ref_id=dlg, meta={"role": r})
    for q in a["questions"]:
        await wapi.log("W01D6", None, ref_type="question", ref_id=q["id"], ms=30000)
    await wapi.log("W01D6", None, ref_type="segment", ref_id=a["benchmark"]["segment_id"])
    quiz = {"quiz_id": a["quiz"]["quiz_id"], "items": a["quiz_items"]}
    # 이어 풀기: 첫 문항만 먼저
    first = a["quiz_items"][0]
    ans = await wapi.req("POST", f"/workout/quizzes/{quiz['quiz_id']}/answers",
                         {"item_id": first["id"], "chosen_index": 0})
    assert ans["correct_index"] == await wapi.correct_index(first["id"])  # 답한 문항만 바로 공개
    mid = await wapi.req("GET", "/workout/weeks/1/assessment")
    assert mid["answered_item_ids"] == [first["id"]] and mid["quiz"]["answered"] == 1
    quiz["items"] = a["quiz_items"][1:]
    await wapi.answer_all(quiz)
    await wapi.req("POST", f"/workout/quizzes/{quiz['quiz_id']}/finish")

    res = await wapi.req("PUT", "/workout/weeks/1/assessment", body)
    assert res["newly_completed"] is True and res["rubric_avg"] == 1.5 and res["meets_threshold"] is False
    assert res["avg_answer_sec"] == 30.0 and res["graduated"] is False and res["streak"]["current"] >= 1
    done = await wapi.req("GET", "/workout/weeks/1/assessment")
    assert done["status"] == "done" and done["result"]["rubric"]["fluency"] == 1 and done["quiz_items"] == []
    lst = await wapi.req("GET", "/workout/assessments")
    assert [i["week_no"] for i in lst["items"]] == [1] and lst["review_recommended"] is True
    assert lst["items"][0]["quiz_score"] is not None and lst["graduated_at"] is None
    home = await wapi.req("GET", "/workout/home")
    assert home["current_day"]["code"] == "W02D1" and home["review_recommendation"]["week_no"] == 1

    # 다른 사용자는 alice의 평가·퀴즈를 볼 수 없다
    assert (await wapi.req("GET", "/workout/assessments", user=wapi.bob))["items"] == []
    assert await wapi.error_as(wapi.bob, "GET", f"/workout/quizzes/{quiz['quiz_id']}/review", status=404) == "NOT_FOUND"
    assert await wapi.error_as(wapi.bob, "GET", "/workout/weeks/1/assessment", status=403) == "DAY_LOCKED"


async def test_assessment_not_on_weekly_day(wapi):
    for n in range(1, 6):
        await wapi.play_day(f"W01D{n}")
        await wapi.complete(f"W01D{n}")
    assert await wapi.error("POST", "/workout/weeks/1/assessment", status=409) == "NOT_ASSESSMENT"


async def test_quiz_review_only_after_finish(wapi):
    """0009: 답한 문항은 정답 위치를 바로 준다. 전체 정답·해설(다시 보기)은 끝낸 본인 퀴즈만."""
    await wapi.play_day("W01D1", until="final_test")
    quiz = await wapi.req("POST", "/workout/days/W01D1/final-test", expect=201)
    item = quiz["items"][0]
    ci = await wapi.correct_index(item["id"])
    ans = await wapi.req("POST", f"/workout/quizzes/{quiz['quiz_id']}/answers",
                         {"item_id": item["id"], "chosen_index": (ci + 1) % 4})
    assert ans["is_correct"] is False and ans["correct_index"] == ci  # PRD S31: 답하면 바로 정답 표시
    path = f"/workout/quizzes/{quiz['quiz_id']}/review"
    assert await wapi.error("GET", path, status=409) == "QUIZ_NOT_FINISHED"
    await wapi.req("POST", f"/workout/quizzes/{quiz['quiz_id']}/finish")
    rv = await wapi.req("GET", path)
    assert rv["total"] == len(quiz["items"]) == len(rv["items"])
    r0 = rv["items"][0]
    assert r0["chosen_index"] == (ci + 1) % 4 and r0["correct_index"] == ci and r0["is_correct"] is False
    assert r0["correct_text"] == item["choices"][ci] and r0["explanation"]
    assert all(r["chosen_index"] is None for r in rv["items"][1:])  # 안 푼 문항
    assert await wapi.error_as(wapi.bob, "GET", path, status=404) == "NOT_FOUND"
