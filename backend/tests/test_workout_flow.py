"""workout 앱 E2E (HTTP 수준, 테스트 담당).

실제 DB(이미 적재된 시드 콘텐츠)와 실제 회원가입 토큰으로 사용자가 겪는 흐름을 끝까지 따라간다.
`wapi` 픽스처와 달리 rollback하지 않고 **진짜로 커밋**한다. 만든 계정은 끝나면 지운다
(DELETE /v1/me + 안전망으로 관리자 정리).

회원가입 → 온보딩(settings) → home → days/W01D1 → 14스텝(녹음 포함) → 종합 테스트 → complete
→ history·stats·weeks·curriculum 반영 → 두 번째 사용자로 첫 사용자 퀴즈·녹음 id·Day 접근 차단
→ DELETE /v1/me → 재로그인·refresh 불가, DB에서 데이터 삭제 확인.

DB가 없으면 건너뛴다. 실제 시드에 W01D1이 준비되지 않았으면 건너뛴다.
"""

from __future__ import annotations

import uuid
from collections.abc import AsyncIterator
from typing import Any

import httpx
import pytest
from app import db as app_db
from app.main import app
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncConnection, create_async_engine
from sqlalchemy.pool import NullPool

from tests.conftest import Api, _admin_url, today

pytestmark = pytest.mark.anyio

APP_ID = "workout"
EMAIL_PREFIX = "e2eflow-"
PASSWORD = "password123"

USER_TABLES = (
    "user_settings", "user_day_progress", "user_step_progress", "user_lexeme_state",
    "user_speaking_logs", "user_recall_results", "journal_entries", "quiz_sessions",
    "quiz_items", "quiz_answers", "weekly_checks",
)


class RealApi(Api):
    """conftest.Api의 14스텝 진행 도우미를 그대로 쓰되, 토큰은 실제 회원가입으로 받은 것을 쓴다."""

    def __init__(self, client: httpx.AsyncClient, admin: AsyncConnection) -> None:
        super().__init__(client, admin, [uuid.uuid4(), uuid.uuid4()])
        self.tokens: dict[uuid.UUID, str] = {}

    def headers(self, user: uuid.UUID | None = None) -> dict[str, str]:
        return {"Authorization": f"Bearer {self.tokens[user or self.user]}"}

    async def signup(self) -> tuple[uuid.UUID, dict[str, Any]]:
        email = f"{EMAIL_PREFIX}{uuid.uuid4().hex[:10]}@example.com"
        res = await self.client.post("/v1/auth/signup",
                                     json={"app_id": APP_ID, "email": email, "password": PASSWORD})
        assert res.status_code == 201, res.text
        session = res.json()
        uid = uuid.UUID(session["user"]["id"])
        self.tokens[uid] = session["access_token"]
        return uid, {**session, "email": email}

    async def raw(self, method: str, path: str, body: Any = None, *, user: uuid.UUID | None = None,
                  params: dict | None = None) -> httpx.Response:
        return await self.client.request(method, "/v1" + path, json=body, params=params,
                                         headers=self.headers(user))

    async def admin_count(self, sql: str, **params: Any) -> int:
        return (await self.conn.execute(text(sql), params)).scalar_one()


@pytest.fixture
async def real() -> AsyncIterator[RealApi]:
    engine = create_async_engine(_admin_url(), poolclass=NullPool)
    try:
        admin = await engine.connect()
    except OSError as exc:
        pytest.skip(f"로컬 DB에 연결할 수 없어 건너뜀: {exc}")
    await admin.execution_options(isolation_level="AUTOCOMMIT")
    ready = (await admin.execute(text("SELECT is_ready FROM workout.days WHERE code = 'W01D1'"))).scalar()
    if not ready:
        await admin.close()
        await engine.dispose()
        pytest.skip("실제 시드에 W01D1 콘텐츠가 없어 건너뜀 (melos run db:seed)")
    # 앱 전역 엔진의 연결 풀은 다른 이벤트 루프(TestClient)에서 만들어졌을 수 있다 → 새 풀로 시작
    app_db.engine.sync_engine.dispose(close=False)
    app.dependency_overrides.clear()
    try:
        async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://test") as client:
            yield RealApi(client, admin)
    finally:
        await admin.execute(text("DELETE FROM auth.users WHERE app_id = :a AND email LIKE :p"),
                            {"a": APP_ID, "p": f"{EMAIL_PREFIX}%"})
        await admin.close()
        await engine.dispose()
        await app_db.engine.dispose()


async def test_signup_to_history_and_stats_then_delete(real: RealApi):
    # ── 1. 회원가입 → 온보딩 ───────────────────────────────────────────
    alice, a_session = await real.signup()
    real.user = alice
    assert (await real.req("GET", "/me/profile"))["user_id"] == str(alice)
    s = await real.req("GET", "/workout/settings")
    assert s["onboarded"] is False and s["timezone"] == "Asia/Seoul"
    s = await real.req("PUT", "/workout/settings", {"nickname": "민지", "onboarded": True})
    assert s["onboarded"] is True and s["onboarded_at"] and s["nickname"] == "민지"

    # ── 2. 홈 → 오늘의 Day ────────────────────────────────────────────
    home = await real.req("GET", "/workout/home")
    assert home["nickname"] == "민지" and home["onboarded"] is True
    assert home["current_day"]["code"] == "W01D1" and home["current_day"]["is_ready"] is True
    assert home["today"]["steps_done"] == 0 and home["today"]["steps_total"] == 14
    assert home["streak"] == {"current": 0, "longest": 0} and home["last_test"] is None
    assert await real.error("GET", "/workout/days/W01D2", status=403) == "DAY_LOCKED"

    d1 = await real.req("GET", "/workout/days/W01D1")
    assert d1["day"]["status"] == "current" and len(d1["steps"]) == 14
    assert d1["lexemes"] and d1["patterns"] and d1["dialogue"]["lines"] and d1["ted"]["segments"]
    await real.req("POST", "/workout/days/W01D1/start")

    # ── 3. 14스텝을 완료 조건대로 저장(녹음 메타 포함) ─────────────────────
    assert await real.play_day("W01D1", until="final_test") == {}
    mid = await real.req("GET", "/workout/home")
    assert mid["today"]["steps_done"] == 13 and mid["today"]["next_step"] == "final_test"
    d1 = await real.req("GET", "/workout/days/W01D1")
    assert d1["speaking_logs"] and d1["journal"] is not None
    assert [s["completed_at"] is not None for s in d1["steps"]] == [True] * 13 + [False]

    # ── 4. 종합 테스트 응시(S14) ───────────────────────────────────────
    quiz = await real.req("POST", "/workout/days/W01D1/final-test", expect=201)
    assert quiz["kind"] == "daily_final" and quiz["total"] == len(quiz["items"]) > 0
    assert all("correct_index" not in i for i in quiz["items"])
    await real.answer_all(quiz)
    fin = await real.req("POST", f"/workout/quizzes/{quiz['quiz_id']}/finish")
    assert fin["score"] == 100 and fin["passed"] is True

    # ── 5. 완료 ───────────────────────────────────────────────────────
    done = await real.complete("W01D1")
    assert done["newly_completed"] is True and done["completed_local_date"] == today()
    assert done["next_day_code"] == "W01D2" and done["streak"] == {"current": 1, "longest": 1}

    # ── 6. 기록 탭: history·stats + 홈·주차·커리큘럼 반영 ───────────────────
    hist = await real.req("GET", "/workout/history")
    assert [i["day_code"] for i in hist["items"]] == ["W01D1"] and hist["next_page"] is None
    item = hist["items"][0]
    assert item["completed_local_date"] == today() and item["test_score"] == 100
    assert item["active_sec"] > 0 and item["journal_first_line"].startswith("I like the word")
    stats = await real.req("GET", "/workout/stats")
    assert stats["streak_current"] == 1 and stats["streak_longest"] == 1
    assert stats["completed_days"] == 1 and stats["completed_dates"] == [today()]
    assert stats["total_active_sec"] >= 14 * 10 - 10  # 스텝마다 10초씩 보냄(S14는 서버 관리)
    assert stats["total_speaking_sec"] > 0
    assert stats["learned_words"] == len(d1["lexemes"]) and stats["test_avg"] == 100
    assert stats["recent_tests"] == [{"day_code": "W01D1", "score": 100}]
    assert stats["speaking_count"] > 0  # 0011: 말하기 녹음 기록 수
    p1 = next(p for p in stats["can_do_by_phase"] if p["phase_code"] == "P1")
    assert p1["achieved"] == 0 and p1["weeks_checked"] == 0 and p1["total"] > 0
    home = await real.req("GET", "/workout/home")
    assert home["current_day"]["code"] == "W01D2" and home["streak"]["current"] == 1
    assert home["last_test"] == {"day_code": "W01D1", "score": 100, "passed": True}
    week = await real.req("GET", "/workout/weeks/1")
    assert week["days"][0]["status"] == "done" and week["days"][1]["status"] == "current"
    cur = await real.req("GET", "/workout/curriculum")
    assert cur["phases"][0]["weeks"][0]["progress_pct"] > 0
    # 완료한 Day는 다시 열 수 있다(재학습). 완료 기록은 그대로
    again = await real.complete("W01D1")
    assert again["newly_completed"] is False and again["completed_at"] == done["completed_at"]

    # 앨리스의 녹음 하나(id를 아는 것) — bob이 재사용을 시도할 대상
    alice_log = str(uuid.uuid4())
    await real.req("POST", "/workout/days/W01D1/speaking-logs",
                   {"id": alice_log, "step": "retell", "duration_ms": 31000, "self_rating": "smooth"}, expect=201)
    # 끝내지 않은 재응시 퀴즈 하나(bob이 노릴 대상)
    open_quiz = await real.req("POST", "/workout/days/W01D1/final-test", expect=201)

    # ── 7. 두 번째 사용자: 첫 사용자 데이터 접근 차단 ──────────────────────
    bob, _ = await real.signup()
    real.user = bob
    for q in (quiz, open_quiz):
        assert await real.error("POST", f"/workout/quizzes/{q['quiz_id']}/answers",
                                {"item_id": q["items"][0]["id"], "chosen_index": 0}, status=404) == "NOT_FOUND"
        assert await real.error("POST", f"/workout/quizzes/{q['quiz_id']}/finish", status=404) == "NOT_FOUND"
    assert await real.error("POST", "/workout/days/W01D1/speaking-logs",
                            {"id": alice_log, "step": "word_sound", "duration_ms": 1000, "self_rating": "fail"},
                            status=409) == "ID_CONFLICT"
    assert await real.error("GET", "/workout/days/W01D2", status=403) == "DAY_LOCKED"
    assert await real.error("POST", "/workout/days/W01D1/complete", {"client_local_date": today()},
                            status=409) == "STEP_INCOMPLETE"
    b_home = await real.req("GET", "/workout/home")
    assert b_home["current_day"]["code"] == "W01D1" and b_home["last_test"] is None
    assert b_home["nickname"] is None and b_home["streak"] == {"current": 0, "longest": 0}
    assert (await real.req("GET", "/workout/history"))["items"] == []
    b_stats = await real.req("GET", "/workout/stats")
    assert b_stats["completed_days"] == 0 and b_stats["total_active_sec"] == 0
    b_d1 = await real.req("GET", "/workout/days/W01D1")
    assert b_d1["speaking_logs"] == [] and b_d1["journal"] is None and b_d1["recall"] == []
    lex_id = d1["lexemes"][0]["id"]
    assert (await real.req("GET", f"/workout/lexemes/{lex_id}"))["state"] is None
    await real.req("PATCH", f"/workout/lexemes/{lex_id}/mark", {"mark": "unknown"})
    assert (await real.req("GET", "/workout/lexemes", params={"status": "learned"}))["total"] == 0
    # 토큰 없이 / 위조 토큰으로는 DB 전에 401
    res = await real.client.get("/v1/workout/history")
    assert res.status_code == 401
    res = await real.client.get("/v1/workout/history", headers={"Authorization": "Bearer x.y.z"})
    assert res.status_code == 401

    # 앨리스 데이터는 그대로
    real.user = alice
    assert (await real.req("GET", "/workout/history"))["items"][0]["test_score"] == 100
    a_d1 = await real.req("GET", "/workout/days/W01D1")
    log = next(x for x in a_d1["speaking_logs"] if x["id"] == alice_log)
    assert log["self_rating"] == "smooth" and log["step"] == "retell"
    assert (await real.req("GET", f"/workout/lexemes/{lex_id}"))["state"]["box"] is not None

    # ── 8. 계정 삭제 → 재로그인·refresh 불가, 데이터 삭제 ──────────────────
    creds = {"app_id": APP_ID, "email": a_session["email"], "password": PASSWORD}
    login = await real.client.post("/v1/auth/login", json=creds)
    assert login.status_code == 200  # 삭제 전에는 로그인 됨
    refresh_token = login.json()["refresh_token"]
    for t in USER_TABLES:
        assert await real.admin_count(f"SELECT count(*) FROM workout.{t} WHERE user_id = :u", u=alice) > 0 \
            or t in ("weekly_checks", "user_recall_results"), t

    await real.req("DELETE", "/me", expect=204)

    res = await real.client.post("/v1/auth/login", json=creds)
    assert res.status_code == 401 and res.json()["error"]["code"] == "INVALID_CREDENTIALS"
    res = await real.client.post("/v1/auth/refresh", json={"refresh_token": refresh_token})
    assert res.status_code == 401
    # 남아 있는 access token(30분 유효)으로도 아무 데이터가 없다
    assert await real.error("GET", "/me/profile", status=404) == "NOT_FOUND"
    assert (await real.req("GET", "/workout/history"))["items"] == []
    assert await real.admin_count("SELECT count(*) FROM auth.users WHERE id = :u", u=alice) == 0
    assert await real.admin_count("SELECT count(*) FROM auth.refresh_tokens WHERE user_id = :u", u=alice) == 0
    assert await real.admin_count("SELECT count(*) FROM core.profiles WHERE user_id = :u", u=alice) == 0
    for t in USER_TABLES:
        assert await real.admin_count(f"SELECT count(*) FROM workout.{t} WHERE user_id = :u", u=alice) == 0, t
    # 같은 이메일로 다시 가입하면 새 계정(이전 기록 없음)
    res = await real.client.post("/v1/auth/signup", json=creds)
    assert res.status_code == 201
    new_id = uuid.UUID(res.json()["user"]["id"])
    assert new_id != alice
    real.tokens[new_id] = res.json()["access_token"]
    assert (await real.req("GET", "/workout/history", user=new_id))["items"] == []

    # bob은 영향 없음 → 정리
    assert await real.admin_count("SELECT count(*) FROM auth.users WHERE id = :u", u=bob) == 1
    await real.req("DELETE", "/me", user=bob, expect=204)
    await real.req("DELETE", "/me", user=new_id, expect=204)
    assert await real.admin_count("SELECT count(*) FROM auth.users WHERE email LIKE :p",
                                  p=f"{EMAIL_PREFIX}%") == 0
