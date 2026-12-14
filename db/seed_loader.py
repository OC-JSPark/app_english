"""workout 시드 검증·적재기.

사용:
  melos run db:seed                          # db/seed/workout/ 검증 후 적재
  cd db && uv run --package factory-db python seed_loader.py --check        # 검증만
  cd db && uv run --package factory-db python seed_loader.py --dir <폴더>   # 다른 폴더

- 파일 형식: docs/workout-mvp-plan.md 4절
- 검증(PRD 7장 '출시 전 공통 완료 기준'): 하나라도 어기면 적재하지 않고 위반 목록을 출력한 뒤 종료 코드 1.
  `is_ready=false` Day는 검증에서 빠진다(그 Day만 쓰는 대화문 검사도 빠진다).
- 적재: 관리자 계정으로 workout_admin.load_seed(문서) 호출(마이그레이션 0005)
  + interview_questions.json은 workout_admin.load_interview_questions(배열)(0008).
  code 기준 upsert라 여러 번 실행해도 결과가 같다.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path
from typing import Any

DB_DIR = Path(__file__).resolve().parent
DEFAULT_DIR = DB_DIR / "seed" / "workout"

DAY_TYPES = {"study", "weekly_check", "monthly_assessment", "final_assessment", "rest"}
ASSESSMENTS = {"none", "monthly", "final"}
SUBTITLES = {"ko", "en", "off"}

Doc = dict[str, Any]


# ── 읽기 ────────────────────────────────────────────────────────────
def _read_json(path: Path, errors: list[str]) -> Any:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        errors.append(f"{path.name}: JSON을 읽을 수 없음 ({exc})")
        return None


def read_seed(seed_dir: Path) -> tuple[Doc, list[str]]:
    """폴더의 JSON 파일을 문서 하나로 합친다. (문서, 읽기 오류 목록)"""
    errors: list[str] = []
    doc: Doc = {k: [] for k in ("phases", "ted_talks", "weeks", "lexemes", "dialogues", "patterns", "days",
                                "interview_questions")}
    if not seed_dir.is_dir():
        return doc, [f"시드 폴더가 없습니다: {seed_dir}"]
    for key, name in (
        ("phases", "phases.json"),
        ("weeks", "weeks.json"),
        ("lexemes", "lexemes.json"),
        ("ted_talks", "ted_talks.json"),
        ("patterns", "patterns.json"),
        ("interview_questions", "interview_questions.json"),
    ):
        path = seed_dir / name
        if path.exists():
            data = _read_json(path, errors)
            if data is not None:
                if isinstance(data, list):
                    doc[key] = data
                else:
                    errors.append(f"{name}: 배열이어야 함")
    for key, sub in (("dialogues", "dialogues"), ("days", "days")):
        for path in sorted((seed_dir / sub).glob("*.json")):
            data = _read_json(path, errors)
            if isinstance(data, dict):
                data.setdefault("_file", f"{sub}/{path.name}")
                doc[key].append(data)
            elif data is not None:
                errors.append(f"{sub}/{path.name}: 객체여야 함")
    return doc, errors


# ── 단어 매칭 (DB의 workout._lexeme_regex와 같은 규칙) ───────────────────
def lexeme_pattern(text: str) -> re.Pattern[str] | None:
    alts = []
    for part in re.split(r"\s*[,/]\s*", text or ""):
        core = re.sub(r"^[^a-z0-9]+|[^a-z0-9]+$", "", part.lower())
        if core:
            alts.append(r"\s+".join(re.escape(w) for w in core.split()))
    if not alts:
        return None
    return re.compile(r"\b(" + "|".join(alts) + r")(s|es|ed|d|ing)?\b", re.IGNORECASE)


def uses_lexeme(sentence: str, text: str) -> bool:
    pat = lexeme_pattern(text)
    return bool(pat and pat.search(sentence or ""))


# ── 검증 ────────────────────────────────────────────────────────────
def _dupes(values: list[Any]) -> list[Any]:
    seen, out = set(), []
    for v in values:
        if v in seen and v not in out:
            out.append(v)
        seen.add(v)
    return out


def validate(doc: Doc) -> list[str]:
    err: list[str] = []
    phases = {p.get("code"): p for p in doc["phases"]}
    talks = {t.get("code"): t for t in doc["ted_talks"]}
    weeks = {w.get("week_no"): w for w in doc["weeks"]}
    lexemes = {lx.get("code"): lx for lx in doc["lexemes"]}
    patterns = {p.get("code"): p for p in doc["patterns"]}
    dialogues = {d.get("week_no"): d for d in doc["dialogues"]}

    for label, key, items in (
        ("phase", "code", doc["phases"]),
        ("TED", "code", doc["ted_talks"]),
        ("week", "week_no", doc["weeks"]),
        ("lexeme", "code", doc["lexemes"]),
        ("pattern", "code", doc["patterns"]),
        ("day", "code", doc["days"]),
        ("dialogue", "week_no", doc["dialogues"]),
    ):
        for d in _dupes([i.get(key) for i in items]):
            err.append(f"{label} {key} 중복: {d}")

    for p in doc["phases"]:
        if p.get("subtitle_default", "ko") not in SUBTITLES:
            err.append(f"phase {p.get('code')}: subtitle_default는 ko|en|off")

    for t in doc["ted_talks"]:
        segs = t.get("segments") or []
        for d in _dupes([s.get("seq") for s in segs]):
            err.append(f"TED {t.get('code')}: segment seq 중복 {d}")
        for s in segs:
            if not (s.get("hint_ko") or "").strip():
                err.append(f"TED {t.get('code')} #{s.get('seq')}: hint_ko 없음")
            if not isinstance(s.get("start_ms"), int) or not isinstance(s.get("end_ms"), int) \
                    or s["end_ms"] <= s["start_ms"]:
                err.append(f"TED {t.get('code')} #{s.get('seq')}: start_ms/end_ms 오류")

    for w in doc["weeks"]:
        n = w.get("week_no")
        if w.get("phase_code") not in phases:
            err.append(f"week {n}: phase_code {w.get('phase_code')} 없음")
        if w.get("ted_talk_code") is not None and w.get("ted_talk_code") not in talks:
            err.append(f"week {n}: ted_talk_code {w.get('ted_talk_code')} 없음")
        if w.get("assessment", "none") not in ASSESSMENTS:
            err.append(f"week {n}: assessment 값 오류")

    for lx in doc["lexemes"]:
        c = lx.get("code")
        if lx.get("kind", "word") not in ("word", "expression"):
            err.append(f"lexeme {c}: kind는 word|expression")
        if not (lx.get("text") or "").strip() or not (lx.get("meaning_ko") or "").strip():
            err.append(f"lexeme {c}: text/meaning_ko 없음")
        primary = [e for e in lx.get("examples") or [] if e.get("is_primary")]
        if len(primary) != 1:
            err.append(f"lexeme {c}: 대표 예문(is_primary)이 정확히 1개가 아님({len(primary)}개)")

    for dlg in doc["dialogues"]:
        n = dlg.get("week_no")
        lines = dlg.get("lines") or []
        if n not in weeks:
            err.append(f"dialogue W{n}: week 없음")
        if not 10 <= len(lines) <= 12:
            err.append(f"dialogue W{n}: 대화문이 10–12줄이 아님({len(lines)}줄)")
        if sorted(ln.get("seq") for ln in lines) != list(range(1, len(lines) + 1)):
            err.append(f"dialogue W{n}: seq가 1부터 연속이 아님")
        for ln in lines:
            if ln.get("speaker") not in ("A", "B"):
                err.append(f"dialogue W{n} #{ln.get('seq')}: speaker는 A|B")
            if not (ln.get("text_en") or "").strip() or not (ln.get("text_ko") or "").strip():
                err.append(f"dialogue W{n} #{ln.get('seq')}: text_en/text_ko 없음")
            if len(ln.get("distractors") or []) != 3:
                err.append(f"dialogue W{n} #{ln.get('seq')}: 오답 보기가 3개가 아님")

    for p in doc["patterns"]:
        c = p.get("code")
        if len(p.get("cues") or []) < 5:
            err.append(f"pattern {c}: 큐가 5개 미만")
        dlg = dialogues.get(p.get("source_week"))
        if not dlg or p.get("source_line_seq") not in {ln.get("seq") for ln in dlg.get("lines") or []}:
            err.append(f"pattern {c}: 대화문 출처 줄(source_week/source_line_seq) 없음")
        for q in ("template_en", "meaning_ko", "model_en", "model_ko", "question_en", "question_ko",
                  "negative_en", "negative_ko"):
            if not (p.get(q) or "").strip():
                err.append(f"pattern {c}: {q} 없음")
        for cue in p.get("cues") or []:
            if cue.get("lexeme_code") is not None and cue["lexeme_code"] not in lexemes:
                err.append(f"pattern {c}: 큐 lexeme_code {cue['lexeme_code']} 없음")

    day_keys = []
    ready_study_by_week: dict[int, list[dict]] = {}
    for d in doc["days"]:
        c, wn, dn, typ = d.get("code"), d.get("week_no"), d.get("day_no"), d.get("type")
        day_keys.append((wn, dn))
        if wn not in weeks:
            err.append(f"day {c}: week {wn} 없음")
        if typ not in DAY_TYPES:
            err.append(f"day {c}: type 값 오류")
        if not isinstance(dn, int) or not 1 <= dn <= 7:
            err.append(f"day {c}: day_no는 1–7")
        elif isinstance(wn, int) and c != f"W{wn:02d}D{dn}":
            err.append(f"day {c}: code가 W{wn:02d}D{dn} 형식과 다름")
        if not d.get("is_ready") or typ != "study":
            continue
        ready_study_by_week.setdefault(wn, []).append(d)
        codes = d.get("lexeme_codes") or []
        if not codes:
            err.append(f"day {c}: 오늘의 단어 없음")
        for lc in codes:
            if lc not in lexemes:
                err.append(f"day {c}: lexeme {lc} 없음")
        pcs = d.get("pattern_codes") or []
        if len(pcs) != 3:
            err.append(f"day {c}: 패턴이 3개가 아님({len(pcs)}개)")
        for pc in pcs:
            if pc not in patterns:
                err.append(f"day {c}: pattern {pc} 없음")
        ted = d.get("ted")
        if not isinstance(ted, dict):
            err.append(f"day {c}: ted 없음")
        else:
            talk = talks.get(ted.get("talk_code"))
            seqs = ted.get("segment_seqs") or []
            if not talk:
                err.append(f"day {c}: TED {ted.get('talk_code')} 없음")
            else:
                have = {s.get("seq") for s in talk.get("segments") or []}
                for s in seqs:
                    if s not in have:
                        err.append(f"day {c}: TED 문장 seq {s} 없음")
            if len(seqs) != 10:
                err.append(f"day {c}: TED 문장이 10개가 아님({len(seqs)}개)")
            if not isinstance(ted.get("listen_start_ms"), int) or not isinstance(ted.get("listen_end_ms"), int) \
                    or ted["listen_end_ms"] <= ted["listen_start_ms"]:
                err.append(f"day {c}: listen_start_ms/listen_end_ms 오류")
        prompts = d.get("prompts")
        if not isinstance(prompts, dict):
            err.append(f"day {c}: prompts 없음")
        elif not 5 <= len(prompts.get("retell_keywords") or []) <= 8:
            err.append(f"day {c}: 재구성 키워드가 5–8개가 아님")
        dlg = dialogues.get(wn)
        if not dlg:
            err.append(f"day {c}: W{wn} 대화문 없음")
        else:
            have = {ln.get("seq") for ln in dlg.get("lines") or []}
            for s in d.get("new_line_seqs") or []:
                if s not in have:
                    err.append(f"day {c}: 새 줄 seq {s}가 대화문에 없음")
    for k in _dupes(day_keys):
        err.append(f"day 중복 (week_no, day_no): {k}")

    err += validate_interview_questions(doc)

    # 주 단위: 준비된 학습일이 있는 주만
    for wn, days in sorted(ready_study_by_week.items(), key=lambda kv: kv[0] or 0):
        dlg = dialogues.get(wn)
        if not dlg:
            continue
        all_seqs = sorted(ln.get("seq") for ln in dlg.get("lines") or [])
        assigned = [s for d in sorted(doc["days"], key=lambda x: x.get("day_no") or 0)
                    if d.get("week_no") == wn and d.get("type") == "study" and (d.get("day_no") or 0) <= 4
                    for s in d.get("new_line_seqs") or []]
        if sorted(assigned) != all_seqs:
            err.append(f"W{wn}: Day 1–4 새 줄 배정이 대화문 전체를 정확히 한 번씩 덮지 않음 "
                       f"(배정 {sorted(assigned)}, 대화문 {all_seqs})")
        if isinstance(wn, int) and wn <= 12:
            week_codes = {lc for d in doc["days"] if d.get("week_no") == wn for lc in d.get("lexeme_codes") or []}
            text = " ".join(ln.get("text_en") or "" for ln in dlg.get("lines") or [])
            used = [lc for lc in week_codes if lc in lexemes and uses_lexeme(text, lexemes[lc].get("text", ""))]
            if len(used) < 8:
                err.append(f"W{wn}: 대화문에 그 주 단어가 8개 미만({len(used)}개)")
    return err


def validate_interview_questions(doc: Doc) -> list[str]:
    """인터뷰 질문 은행(PRD 2.10, 6.3): anchor 정확히 3개, 평가 주차 수만큼 페이즈 질문(회차당 2개, 안 겹치게),
    최종 평가가 있으면 followup 3개 이상."""
    err: list[str] = []
    qs = doc.get("interview_questions") or []
    phases = {p.get("code") for p in doc["phases"]}
    for d in _dupes([q.get("code") for q in qs]):
        err.append(f"interview_question code 중복: {d}")
    for q in qs:
        c = q.get("code")
        if q.get("kind") not in ("anchor", "phase", "followup"):
            err.append(f"interview_question {c}: kind는 anchor|phase|followup")
        if q.get("kind") == "phase" and q.get("phase_code") not in phases:
            err.append(f"interview_question {c}: phase 질문의 phase_code {q.get('phase_code')} 없음")
        if q.get("phase_code") is not None and q.get("phase_code") not in phases:
            err.append(f"interview_question {c}: phase_code {q.get('phase_code')} 없음")
        if not (q.get("text_en") or "").strip() or not (q.get("text_ko") or "").strip():
            err.append(f"interview_question {c}: text_en/text_ko 없음")
    anchors = [q for q in qs if q.get("kind") == "anchor"]
    if len(anchors) != 3:
        err.append(f"anchor 질문이 3개가 아님({len(anchors)}개)")
    sessions: dict[str, int] = {}
    for w in doc["weeks"]:
        if w.get("assessment") in ("monthly", "final"):
            sessions[w.get("phase_code")] = sessions.get(w.get("phase_code"), 0) + 1
    for pc, n in sorted(sessions.items(), key=lambda kv: str(kv[0])):
        have = sum(1 for q in qs if q.get("kind") == "phase" and q.get("phase_code") == pc)
        if have < 2 * n:
            err.append(f"{pc}: 평가 {n}회에 phase 질문이 {2 * n}개 이상 필요({have}개)")
    if any(w.get("assessment") == "final" for w in doc["weeks"]) \
            and sum(1 for q in qs if q.get("kind") == "followup") < 3:
        err.append("최종 평가용 followup 질문이 3개 미만")
    return err


# ── 적재 문서 ─────────────────────────────────────────────────────────
def build_document(doc: Doc) -> Doc:
    """DB 함수에 넘길 문서. Day마다 대화문 줄 배정(누적 + 오늘 새 줄)을 계산해 넣는다."""
    out = {k: v for k, v in doc.items()}
    days = []
    for d in doc["days"]:
        d = {k: v for k, v in d.items() if k != "_file"}
        wn, dn, typ = d.get("week_no"), d.get("day_no") or 0, d.get("type")
        if typ != "rest":
            earlier = [s for x in doc["days"] if x.get("week_no") == wn and x.get("type") == "study"
                       and (x.get("day_no") or 0) <= dn for s in x.get("new_line_seqs") or []]
            new = set(d.get("new_line_seqs") or []) if typ == "study" else set()
            d["line_assignments"] = [{"seq": s, "is_new": s in new} for s in sorted(set(earlier))]
        days.append(d)
    out["days"] = days
    out["dialogues"] = [{k: v for k, v in g.items() if k != "_file"} for g in doc["dialogues"]]
    return out


def load(conn: Any, document: Doc) -> dict:
    """psycopg 연결(관리자)로 적재. 호출한 쪽이 commit 한다."""
    content = {k: v for k, v in document.items() if k != "interview_questions"}
    counts = conn.execute("SELECT workout_admin.load_seed(%s::jsonb)", (json.dumps(content),)).fetchone()[0]
    if "interview_questions" in document:  # 마이그레이션 0008
        counts["interview_questions"] = conn.execute(
            "SELECT workout_admin.load_interview_questions(%s::jsonb)",
            (json.dumps(document["interview_questions"]),),
        ).fetchone()[0]
    return counts


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="workout 시드 검증·적재")
    parser.add_argument("--dir", type=Path, default=DEFAULT_DIR, help="시드 폴더 (기본: db/seed/workout)")
    parser.add_argument("--check", action="store_true", help="검증만 하고 적재하지 않음")
    args = parser.parse_args(argv)

    doc, errors = read_seed(args.dir)
    errors += validate(doc)
    if errors:
        print(f"시드 검증 실패: {len(errors)}건", file=sys.stderr)
        for e in errors:
            print(f"  - {e}", file=sys.stderr)
        return 1
    print(f"시드 검증 통과: {args.dir}")
    if args.check:
        return 0

    import psycopg
    from settings import admin_url, libpq

    with psycopg.connect(libpq(admin_url())) as conn:
        counts = load(conn, build_document(doc))
        conn.commit()
    print("적재 완료: " + ", ".join(f"{k}={v}" for k, v in counts.items()))
    return 0


if __name__ == "__main__":
    sys.exit(main())
