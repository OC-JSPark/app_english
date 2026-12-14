"""시드 검증·적재기 테스트 (db/seed_loader.py + workout_admin.load_seed)."""

import copy
import json

import psycopg
import pytest
from seed_loader import build_document, main, read_seed, validate
from settings import admin_url, libpq

from tests.workout_support import FIXTURE_DIR


@pytest.fixture
def doc():
    d, errs = read_seed(FIXTURE_DIR)
    assert errs == []
    return d


def test_fixture_is_valid(doc):
    assert validate(doc) == []


def _lex(doc, code):
    return next(x for x in doc["lexemes"] if x["code"] == code)


def _day(doc, code):
    return next(x for x in doc["days"] if x["code"] == code)


@pytest.mark.parametrize("mutate, expect", [
    (lambda d: _lex(d, "fx001")["examples"].clear(), "lexeme fx001: 대표 예문"),
    (lambda d: d["interview_questions"].pop(0), "anchor 질문이 3개가 아님"),
    (lambda d: [w.update(assessment="monthly") for w in d["weeks"]], "P1: 평가 2회에 phase 질문이 4개 이상 필요"),
    (lambda d: _lex(d, "fx002")["examples"].append(dict(_lex(d, "fx002")["examples"][0])), "lexeme fx002: 대표 예문"),
    (lambda d: d["patterns"][0]["cues"].pop(), "pattern FXP01: 큐가 5개 미만"),
    (lambda d: d["patterns"][1].update(source_line_seq=99), "pattern FXP02: 대화문 출처 줄"),
    (lambda d: _day(d, "W01D1")["ted"]["segment_seqs"].pop(), "day W01D1: TED 문장이 10개가 아님"),
    (lambda d: d["dialogues"][0]["lines"].pop(), "W1: Day 1–4 새 줄 배정"),
    (lambda d: d["dialogues"][0]["lines"].extend([dict(d["dialogues"][0]["lines"][0], seq=n) for n in (11, 12, 13)]),
     "dialogue W1: 대화문이 10–12줄이 아님"),
    (lambda d: d["dialogues"][0]["lines"][0]["distractors"].pop(), "dialogue W1 #1: 오답 보기가 3개가 아님"),
    (lambda d: _day(d, "W01D2").update(new_line_seqs=[4, 5]), "W1: Day 1–4 새 줄 배정"),
    (lambda d: [ln.update(text_en="Hello there.") for ln in d["dialogues"][0]["lines"]], "W1: 대화문에 그 주 단어가 8개 미만"),
    (lambda d: _day(d, "W01D3").update(pattern_codes=["FXP01"]), "day W01D3: 패턴이 3개가 아님"),
    (lambda d: _day(d, "W01D3").update(lexeme_codes=["nope"]), "day W01D3: lexeme nope 없음"),
    (lambda d: _day(d, "W01D4")["prompts"].update(retell_keywords=["a"]), "day W01D4: 재구성 키워드"),
    (lambda d: d["weeks"][0].update(phase_code="P9"), "week 1: phase_code P9 없음"),
])
def test_validation_failures(doc, mutate, expect):
    d = copy.deepcopy(doc)
    mutate(d)
    errs = validate(d)
    assert any(expect in e for e in errs), errs


def test_not_ready_day_is_exempt(doc):
    d = copy.deepcopy(doc)
    day = _day(d, "W01D1")
    day["is_ready"] = False
    day["ted"]["segment_seqs"] = [1]
    day["pattern_codes"] = []
    assert not any("W01D1" in e for e in validate(d))


def test_cli_prints_violations(tmp_path, doc, capsys):
    d = copy.deepcopy(doc)
    _lex(d, "fx001")["examples"].clear()
    (tmp_path / "days").mkdir()
    (tmp_path / "dialogues").mkdir()
    for key in ("phases", "weeks", "lexemes", "ted_talks", "patterns"):
        (tmp_path / f"{key}.json").write_text(json.dumps(d[key]), encoding="utf-8")
    for g in d["dialogues"]:
        (tmp_path / "dialogues" / f"W{g['week_no']:02d}.json").write_text(json.dumps(g), encoding="utf-8")
    for x in d["days"]:
        (tmp_path / "days" / f"{x['code']}.json").write_text(json.dumps(x), encoding="utf-8")
    assert main(["--dir", str(tmp_path), "--check"]) == 1
    assert "lexeme fx001" in capsys.readouterr().err
    assert main(["--dir", str(FIXTURE_DIR), "--check"]) == 0


def test_line_assignments(doc):
    days = {x["code"]: x for x in build_document(doc)["days"]}
    assert days["W01D2"]["line_assignments"] == [
        {"seq": s, "is_new": s in (4, 5, 6)} for s in range(1, 7)]
    assert len(days["W01D5"]["line_assignments"]) == 10
    assert not any(a["is_new"] for a in days["W01D6"]["line_assignments"])
    assert "line_assignments" not in days["W01D7"]


def test_load_is_idempotent(doc):
    document = build_document(doc)
    snapshot_sql = """
        SELECT (SELECT count(*) FROM workout.days), (SELECT count(*) FROM workout.lexemes),
               (SELECT count(*) FROM workout.day_lexemes), (SELECT count(*) FROM workout.dialogue_lines),
               (SELECT count(*) FROM workout.pattern_cues), (SELECT count(*) FROM workout.day_dialogue_lines),
               (SELECT count(*) FROM workout.dialogue_distractors),
               (SELECT array_agg(id ORDER BY code) FROM workout.lexemes WHERE code LIKE 'fx%%'),
               (SELECT array_agg(l.id ORDER BY l.seq) FROM workout.dialogue_lines l
                  JOIN workout.dialogues g ON g.id = l.dialogue_id
                  JOIN workout.weeks w ON w.id = g.week_id WHERE w.week_no = 1)
    """
    with psycopg.connect(libpq(admin_url())) as conn:
        try:
            conn.execute("SELECT workout_admin.load_seed(%s::jsonb)", (json.dumps(document),))
            first = conn.execute(snapshot_sql).fetchone()
            conn.execute("SELECT workout_admin.load_seed(%s::jsonb)", (json.dumps(document),))
            second = conn.execute(snapshot_sql).fetchone()
            assert first == second
            assert conn.execute(
                "SELECT count(*) FROM workout.lexeme_examples e JOIN workout.lexemes l ON l.id = e.lexeme_id "
                "WHERE l.code LIKE 'fx%%' AND e.is_primary").fetchone()[0] == 15
        finally:
            conn.rollback()
