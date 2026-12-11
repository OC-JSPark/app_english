"""workout DB 테스트 도우미 (test_workout_*.py 공용).

테스트마다 관리자 연결 하나에서 트랜잭션을 열고
  1) 픽스처 콘텐츠(db/tests/fixtures/workout)를 workout_admin.load_seed로 적재
  2) 테스트 사용자 2명 생성
  3) `SET LOCAL ROLE <API 계정>` → 이후 모든 SQL은 실제 API 서버와 같은 권한·RLS로 실행
끝나면 전부 되돌린다(rollback). 실제 콘텐츠·사용자 데이터는 바뀌지 않는다.
"""

from __future__ import annotations

import json
import uuid
from collections.abc import Iterator
from contextlib import contextmanager
from pathlib import Path
from typing import Any

import psycopg
from psycopg import errors
from seed_loader import build_document, read_seed, validate
from settings import admin_url, libpq, role_name

FIXTURE_DIR = Path(__file__).resolve().parent / "fixtures" / "workout"
TEST_APP = "dbtest"


def fixture_document() -> dict:
    doc, errs = read_seed(FIXTURE_DIR)
    errs += validate(doc)
    assert errs == [], errs
    return build_document(doc)


class WorkoutDb:
    def __init__(self, conn: psycopg.Connection, users: list[uuid.UUID]) -> None:
        self.conn = conn
        self.alice, self.bob = users
        self.api = role_name("APP_API_DB_USER")

    # ── 기본 ─────────────────────────────────────────────
    def act(self, user: uuid.UUID | None) -> None:
        self.conn.execute(
            "SELECT set_config('app.user_id', %s, true)", (str(user) if user else "",)
        )

    def q(self, sql: str, params: Any = None) -> list[tuple]:
        cur = self.conn.execute(sql, params)
        return cur.fetchall() if cur.description else []

    def one(self, sql: str, params: Any = None) -> Any:
        return self.q(sql, params)[0][0]

    @contextmanager
    def as_admin(self) -> Iterator[None]:
        self.conn.execute("RESET ROLE")
        try:
            yield
        finally:
            self.conn.execute(f"SET LOCAL ROLE {self.api}")

    def error(self, sql: str, params: Any = None) -> str:
        """SQL이 core.raise_error로 실패해야 한다. 에러 코드(MESSAGE)를 돌려준다."""
        try:
            with self.conn.transaction():
                self.conn.execute(sql, params)
        except errors.RaiseException as exc:
            return exc.diag.message_primary or ""
        raise AssertionError(f"예외가 나야 하는데 성공함: {sql}")

    def today(self) -> str:
        return str(self.one("SELECT workout._today()"))

    def day(self, code: str) -> dict:
        return self.one("SELECT workout.get_day(%s)", (code,))

    # ── 쓰기 함수 호출 ────────────────────────────────────
    def save_step(self, code: str, step: str, state: dict, delta: int = 10) -> dict:
        row = self.q(
            "SELECT * FROM workout.save_step(%s, %s, %s::jsonb, %s, NULL)",
            (code, step, json.dumps(state), delta),
        )[0]
        return {"step": row[0], "completed": row[1], "completed_at": row[2], "state": row[3],
                "active_sec": row[4], "unmet": row[5]}

    def log(self, code: str, step: str | None, *, ref_type: str = "none", ref_id: Any = None,
            meta: dict | None = None, ms: int = 5000, rating: str | None = None,
            scores: dict | None = None) -> uuid.UUID:
        lid = uuid.uuid4()
        self.q(
            "SELECT * FROM workout.log_speaking(%s, %s, %s, %s, %s, %s::jsonb, %s, %s, %s::jsonb, NULL, NULL)",
            (lid, code, step, ref_type, ref_id, json.dumps(meta) if meta else None, ms, rating,
             json.dumps(scores) if scores else None),
        )
        return lid

    def recall(self, code: str, items: list[dict]) -> int:
        return self.one("SELECT workout.save_recall(%s, %s::jsonb)", (code, json.dumps(items)))

    def correct_index(self, item_id: Any) -> int:
        with self.as_admin():
            return self.one("SELECT correct_index FROM workout.quiz_items WHERE id = %s", (item_id,))

    def quiz_items(self, quiz_id: Any) -> list[tuple]:
        return self.q(
            "SELECT id, item_type, qtype, ref_id, choices FROM workout.quiz_items "
            "WHERE quiz_session_id = %s ORDER BY seq", (quiz_id,))

    def answer_all(self, quiz_id: Any, correct: bool | dict = True) -> None:
        """correct=True면 전부 정답, dict면 ref_id별로 정답 여부."""
        for item_id, _t, _q, ref_id, choices in self.quiz_items(quiz_id):
            ok = correct.get(str(ref_id), True) if isinstance(correct, dict) else correct
            ci = self.correct_index(item_id)
            chosen = ci if ok else (ci + 1) % len(choices)
            self.q("SELECT * FROM workout.answer_quiz(%s, %s, %s)", (quiz_id, item_id, chosen))

    # ── 하루 14스텝 전부 진행 ────────────────────────────────
    def play_steps(self, code: str, until: str | None = None, quiz_correct: bool | dict = True) -> dict:
        """code Day의 스텝을 순서대로 완료 조건을 채워 저장한다. until 스텝 직전에서 멈춘다."""
        d = self.day(code)
        lex = [x["id"] for x in d["lexemes"]]
        pats = [p["id"] for p in d["patterns"]]
        segs = [s["id"] for s in d["ted"]["segments"]]
        new_lines = [ln["id"] for ln in d["dialogue"]["lines"] if ln["is_new"]]
        dlg = d["dialogue"]["id"]
        completion = d["day"]["completion_mode"]
        words = [x["text"] for x in d["lexemes"]]
        res: dict = {}

        def step(name: str, state: dict) -> bool:
            if name == until:
                return False
            r = self.save_step(code, name, state)
            assert r["completed"], (name, r["unmet"])
            res[name] = r
            return True

        if not step("word_sound", {"cards": {x: {"repeats": 3, "recalled": True} for x in lex}}):
            return res
        if not step("example_speak", {"cards": {x: {"repeats": 3, "recall": "correct"} for x in lex}}):
            return res
        if until == "dialogue_mimmem":
            return res
        if completion:
            self.log(code, "dialogue_mimmem", ref_type="dialogue", ref_id=dlg, meta={"role": "A"})
            self.log(code, "dialogue_mimmem", ref_type="dialogue", ref_id=dlg, meta={"role": "B"})
        else:
            self.log(code, "dialogue_mimmem", ref_type="dialogue", ref_id=dlg, meta={"role": "B"})
        step("dialogue_mimmem", {"listened": True,
                                 "lines": {x: {"repeats": 5, "fade_level": 3} for x in new_lines},
                                 "recited": {"A": "smooth", "B": "some_stops"}})
        if until == "pattern_drill":
            return res
        for p in pats:
            self.log(code, "pattern_drill", ref_type="pattern", ref_id=p)
        step("pattern_drill", {"patterns": {p: {"note_seen": True, "repeat": 3, "cues_done": 5,
                                                "transform": True} for p in pats}})
        if until == "ted_shadow":
            return res
        self.log(code, "ted_shadow", ref_type="segment", ref_id=segs[0],
                 scores={"intonation": 2, "speed": 2, "pronunciation": 2})
        step("ted_shadow", {"coverage": 0.95,
                            "segments": {s: {"mimic": 3, "shadow": 3} for s in segs},
                            "self_checked": True})
        if until == "dialogue_roleplay":
            return res
        for role in ("A", "B"):
            self.log(code, "dialogue_roleplay", ref_type="dialogue_role", ref_id=dlg,
                     meta={"role": role, "text_mode": "off"}, rating="success")
        step("dialogue_roleplay", {"roles": {"A": "success", "B": "partial"}, "text_mode": "off"})
        if until == "retell":
            return res
        self.log(code, "retell", ms=31000)
        step("retell", {})
        if until == "five_sentences":
            return res
        for x in lex:
            self.log(code, "five_sentences", ref_type="lexeme", ref_id=x)
        step("five_sentences", {"lexeme_ids": lex})
        if until == "impromptu":
            return res
        self.log(code, "impromptu", ms=46000)
        step("impromptu", {"attempts": 1})
        if until == "writing":
            return res
        body = " ".join(f"I use the word {w} here." for w in words)
        self.q("SELECT * FROM workout.save_journal(%s, %s, NULL, NULL)", (code, body))
        self.log(code, "writing", ms=20000)
        step("writing", {"saved": True, "read_aloud": True})
        if until == "word_sets":
            return res
        step("word_sets", {"sets": {str(n): {x: True for x in lex} for n in (1, 2, 3)}})
        if not step("pattern_overlearn", {"counts": {p: 20 for p in pats}}):
            return res
        if not step("ted_recall", {"segments": {s: "correct" for s in segs}}):
            return res
        if until == "final_test":
            return res
        quiz = self.one("SELECT workout.create_final_test(%s)", (code,))
        self.answer_all(quiz, quiz_correct)
        res["finish"] = self.q("SELECT * FROM workout.finish_quiz(%s)", (quiz,))[0]
        res["quiz_id"] = quiz
        return res

    def complete_day(self, code: str) -> tuple:
        return self.q("SELECT * FROM workout.complete_day(%s, %s::date)", (code, self.today()))[0]

    def finish_week1_study(self) -> None:
        for n in range(1, 6):
            self.play_steps(f"W01D{n}")
            self.complete_day(f"W01D{n}")


def open_workout_db() -> Iterator[WorkoutDb]:
    doc = fixture_document()
    api = role_name("APP_API_DB_USER")
    with psycopg.connect(libpq(admin_url())) as conn:
        conn.execute("SELECT workout_admin.load_seed(%s::jsonb)", (json.dumps(doc),))
        users = [
            conn.execute(
                "SELECT auth.create_user(%s, %s, 'not-a-real-hash')",
                (TEST_APP, f"wk-{name}-{uuid.uuid4().hex[:8]}@example.com"),
            ).fetchone()[0]
            for name in ("alice", "bob")
        ]
        conn.execute(f"SET LOCAL ROLE {api}")
        w = WorkoutDb(conn, users)
        w.act(w.alice)
        try:
            yield w
        finally:
            conn.rollback()
