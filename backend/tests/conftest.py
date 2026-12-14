"""서버 테스트 공통 준비물.

`wapi` (workout API 테스트용):
- DB 연결 하나에서 트랜잭션을 열고 픽스처 콘텐츠(db/tests/fixtures/workout)를 적재한 뒤
  `SET LOCAL ROLE <API 계정>`으로 바꾼다 → 실제 서버와 같은 권한·RLS.
- 앱의 get_user_db/get_service_db를 이 연결(요청마다 SAVEPOINT)로 바꿔 끼운다.
- 끝나면 전부 rollback. 실제 콘텐츠·사용자 데이터는 바뀌지 않는다.
DB가 없으면 건너뛴다.
"""

from __future__ import annotations

import json
import sys
import uuid
from collections.abc import AsyncIterator
from datetime import datetime
from pathlib import Path
from typing import Any
from zoneinfo import ZoneInfo

import httpx
import pytest
from app.config import REPO_DIR, get_settings
from app.db import get_service_db, get_user_db
from app.deps import CurrentUser
from app.main import app
from app.security import create_access_token
from dotenv import dotenv_values
from sqlalchemy import URL, text
from sqlalchemy.ext.asyncio import AsyncConnection, AsyncSession, create_async_engine
from sqlalchemy.pool import NullPool

sys.path.insert(0, str(REPO_DIR / "db"))
from seed_loader import build_document, read_seed, validate

FIXTURE_DIR = REPO_DIR / "db" / "tests" / "fixtures" / "workout"


@pytest.fixture
def anyio_backend() -> str:
    return "asyncio"


def _admin_url() -> URL:
    env = {**dotenv_values(Path(REPO_DIR / "db" / ".env"))}
    s = get_settings()
    return URL.create(
        "postgresql+asyncpg", username=env["POSTGRES_ADMIN_USER"], password=env["POSTGRES_ADMIN_PASSWORD"],
        host=s.postgres_host, port=s.postgres_port, database=s.postgres_db,
    )


def fixture_document() -> dict:
    doc, errs = read_seed(FIXTURE_DIR)
    errs += validate(doc)
    assert errs == [], errs
    return build_document(doc)


def today() -> str:
    return datetime.now(ZoneInfo("Asia/Seoul")).date().isoformat()


class Api:
    """테스트 클라이언트 + 사용자 2명(alice, bob)."""

    def __init__(self, client: httpx.AsyncClient, conn: AsyncConnection, users: list[uuid.UUID]) -> None:
        self.client = client
        self.conn = conn
        self.alice, self.bob = users
        self.user = self.alice

    def headers(self, user: uuid.UUID | None = None) -> dict[str, str]:
        token, _ = create_access_token(user or self.user, "workout")
        return {"Authorization": f"Bearer {token}"}

    async def req(self, method: str, path: str, body: Any = None, *, expect: int | None = 200,
                  user: uuid.UUID | None = None, params: dict | None = None) -> Any:
        res = await self.client.request(method, "/v1" + path, json=body, params=params,
                                        headers=self.headers(user))
        if expect is not None:
            assert res.status_code == expect, (method, path, res.status_code, res.text)
        return res.json() if res.content else None

    async def error(self, method: str, path: str, body: Any = None, *, status: int) -> str:
        data = await self.req(method, path, body, expect=status)
        return data["error"]["code"]

    async def error_as(self, user: uuid.UUID, method: str, path: str, body: Any = None, *, status: int) -> str:
        data = await self.req(method, path, body, expect=status, user=user)
        return data["error"]["code"]

    async def correct_index(self, item_id: str) -> int:
        """정답 위치(API 계정은 못 보는 컬럼)를 관리자 권한으로 잠깐 읽는다."""
        role = (await self.conn.execute(text("SELECT current_user"))).scalar_one()
        await self.conn.execute(text("RESET ROLE"))
        try:
            return (await self.conn.execute(
                text("SELECT correct_index FROM workout.quiz_items WHERE id = :i"), {"i": item_id}
            )).scalar_one()
        finally:
            await self.conn.execute(text(f"SET LOCAL ROLE {role}"))

    async def answer_all(self, quiz: dict, correct: bool = True) -> None:
        for item in quiz["items"]:
            ci = await self.correct_index(item["id"])
            chosen = ci if correct else (ci + 1) % len(item["choices"])
            res = await self.req("POST", f"/workout/quizzes/{quiz['quiz_id']}/answers",
                                 {"item_id": item["id"], "chosen_index": chosen})
            assert res["is_correct"] is correct

    async def log(self, code: str, step: str | None, **kw: Any) -> None:
        body = {"id": str(uuid.uuid4()), "step": step, "duration_ms": kw.pop("ms", 5000), **kw}
        await self.req("POST", f"/workout/days/{code}/speaking-logs", body, expect=201)

    async def step(self, code: str, step: str, state: dict) -> dict:
        res = await self.req("PUT", f"/workout/days/{code}/steps/{step}",
                             {"state": state, "active_sec_delta": 10, "client_local_date": today()})
        assert res["completed"], (step, res["unmet"])
        return res

    async def play_day(self, code: str, until: str | None = None) -> dict:
        """14스텝을 HTTP로 순서대로 완료한다(until 스텝 직전에서 멈춤). 마지막 S14 결과를 돌려준다."""
        d = await self.req("GET", f"/workout/days/{code}")
        lex = [x["id"] for x in d["lexemes"]]
        pats = [p["id"] for p in d["patterns"]]
        segs = [s["id"] for s in d["ted"]["segments"]]
        dlg = d["dialogue"]["id"]
        new = [ln["id"] for ln in d["dialogue"]["lines"] if ln["is_new"]]
        roles = ["A", "B"] if d["day"]["completion_mode"] else ["B"]
        plan: list[tuple[str, Any]] = [
            ("word_sound", {"cards": {x: {"repeats": 3, "recalled": True} for x in lex}}),
            ("example_speak", {"cards": {x: {"repeats": 3, "recall": "correct"} for x in lex}}),
            ("dialogue_mimmem", {"listened": True, "lines": {x: {"repeats": 5, "fade_level": 3} for x in new},
                                 "recited": {"A": "smooth", "B": "smooth"}}),
            ("pattern_drill", {"patterns": {p: {"repeat": 3, "cues_done": 5, "transform": True} for p in pats}}),
            ("ted_shadow", {"coverage": 0.95, "segments": {s: {"mimic": 3, "shadow": 3} for s in segs},
                            "self_checked": True}),
            ("dialogue_roleplay", {"roles": {"A": "success", "B": "success"}, "text_mode": "off"}),
            ("retell", {}), ("five_sentences", {}), ("impromptu", {}), ("writing", {}),
            ("word_sets", {"sets": {str(n): {x: True for x in lex} for n in (1, 2, 3)}}),
            ("pattern_overlearn", {"counts": {p: 20 for p in pats}}),
            ("ted_recall", {"segments": {s: "correct" for s in segs}}),
        ]
        for name, state in plan:
            if name == until:
                return {}
            if name == "dialogue_mimmem":
                for r in roles:
                    await self.log(code, name, ref_type="dialogue", ref_id=dlg, meta={"role": r})
            elif name == "pattern_drill":
                for p in pats:
                    await self.log(code, name, ref_type="pattern", ref_id=p)
            elif name == "ted_shadow":
                await self.log(code, name, ref_type="segment", ref_id=segs[0])
            elif name == "dialogue_roleplay":
                for r in ("A", "B"):
                    await self.log(code, name, ref_type="dialogue_role", ref_id=dlg, meta={"role": r})
            elif name == "retell":
                await self.log(code, name, ms=31000)
            elif name == "five_sentences":
                for x in lex:
                    await self.log(code, name, ref_type="lexeme", ref_id=x)
            elif name == "impromptu":
                await self.log(code, name, ms=46000)
            elif name == "writing":
                words = " ".join(f"I like the word {x['text']}." for x in d["lexemes"])
                await self.req("PUT", f"/workout/days/{code}/journal", {"body_en": words})
                await self.log(code, name)
            await self.step(code, name, state)
        if until == "final_test":
            return {}
        quiz = await self.req("POST", f"/workout/days/{code}/final-test", expect=201)
        await self.answer_all(quiz)
        return await self.req("POST", f"/workout/quizzes/{quiz['quiz_id']}/finish")

    async def complete(self, code: str) -> dict:
        return await self.req("POST", f"/workout/days/{code}/complete", {"client_local_date": today()})


@pytest.fixture
async def wapi() -> AsyncIterator[Api]:
    engine = create_async_engine(_admin_url(), poolclass=NullPool)
    try:
        conn = await engine.connect()
    except OSError as exc:
        pytest.skip(f"로컬 DB에 연결할 수 없어 건너뜀: {exc}")
    api_role = get_settings().app_api_db_user
    trans = await conn.begin()
    try:
        doc = fixture_document()
        questions = doc.pop("interview_questions", [])
        await conn.execute(text("SELECT workout_admin.load_seed(CAST(:d AS jsonb))"), {"d": json.dumps(doc)})
        await conn.execute(text("SELECT workout_admin.load_interview_questions(CAST(:d AS jsonb))"),
                           {"d": json.dumps(questions)})
        users = [
            (await conn.execute(
                text("SELECT auth.create_user('workout', :e, 'not-a-real-hash')"),
                {"e": f"apitest-{n}-{uuid.uuid4().hex[:8]}@example.com"},
            )).scalar_one()
            for n in ("alice", "bob")
        ]
        await conn.execute(text(f"SET LOCAL ROLE {api_role}"))

        async def user_db(user: CurrentUser) -> AsyncIterator[AsyncSession]:
            async with AsyncSession(bind=conn, join_transaction_mode="create_savepoint",
                                    expire_on_commit=False) as session, session.begin():
                await session.execute(text("SELECT set_config('app.user_id', :u, true)"),
                                      {"u": str(user.user_id)})
                yield session

        async def service_db() -> AsyncIterator[AsyncSession]:
            async with AsyncSession(bind=conn, join_transaction_mode="create_savepoint",
                                    expire_on_commit=False) as session, session.begin():
                await session.execute(text("SELECT set_config('app.user_id', '', true)"))
                yield session

        app.dependency_overrides[get_user_db] = user_db
        app.dependency_overrides[get_service_db] = service_db
        async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://test") as client:
            yield Api(client, conn, users)
    finally:
        app.dependency_overrides.clear()
        await trans.rollback()
        await conn.close()
        await engine.dispose()
