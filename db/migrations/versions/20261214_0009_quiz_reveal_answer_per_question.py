"""퀴즈: 답한 문항의 정답 위치를 바로 공개 (PRD S31 "답을 고르면 즉시 정답/오답")

Revision ID: 0009
Revises: 0008
Create Date: 2026-12-14

공장 규칙 (CLAUDE.md 참고):
- 새 표는 자동으로 RLS가 켜지고 아무 권한도 없다. 필요한 권한만 GRANT로 직접 연다.
- 사용자 데이터 표에는 반드시 user_id 컬럼 + `user_id = auth.uid()` 정책을 만든다.
- 이 파일을 만든 뒤 db/tests에 보안 테스트를 추가한다. (db/tests/test_workout_assessment.py)

사용자 결정(2026-12-14): 0008은 퀴즈를 끝내기 전 correct_index를 항상 숨겼다.
이제 workout.answer_quiz는 **방금 답한(또는 이미 답한) 그 문항의 correct_index만** 돌려준다.
- 답하지 않은 문항의 정답은 여전히 어디로도 나오지 않는다
  (quiz_items.correct_index 컬럼 권한 없음, quiz_review는 끝낸 퀴즈만, answer_quiz는 문항마다 답해야 함).
- 같은 문항에 다시 답하면 처음 결과 그대로(멱등), 끝낸 퀴즈에 새 답은 QUIZ_FINISHED — 규칙은 그대로.
- 남의 퀴즈는 NOT_FOUND(본인 확인 그대로). 시그니처·권한은 0008과 같다.
"""

import importlib.util
from collections.abc import Sequence
from pathlib import Path

from alembic import op

revision: str = "0009"
down_revision: str | Sequence[str] | None = "0008"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def _answer_quiz_0008() -> str:
    """0008의 answer_quiz 본문(복사 대신 그대로 읽는다)."""
    path = Path(__file__).with_name("20261214_0008_workout_assessments_and_quiz_review.py")
    spec = importlib.util.spec_from_file_location("_workout_m0008", path)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    src: str = mod.FUNCTIONS
    start = src.index("CREATE OR REPLACE FUNCTION workout.answer_quiz")
    end = src.index("-- ── 퀴즈 다시 보기")
    return src[start:end]


def _answer_quiz_0009() -> str:
    body = _answer_quiz_0008()
    old_replay = "CASE WHEN v_s.finished_at IS NOT NULL THEN v_i.correct_index::int END,"
    old_new = (
        "  -- 아직 끝나지 않은 퀴즈: 정답 위치는 숨긴다(NULL). 끝낸 뒤 quiz_review로 확인한다.\n"
        "  RETURN QUERY SELECT v_i.id, v_ok, NULL::int, v_before, v_after;"
    )
    assert old_replay in body and old_new in body
    return body.replace(old_replay, "v_i.correct_index::int,").replace(
        old_new,
        "  -- 답한 이 문항의 정답 위치만 바로 공개한다(PRD S31). 다른 문항은 답해야 알 수 있다.\n"
        "  RETURN QUERY SELECT v_i.id, v_ok, v_i.correct_index::int, v_before, v_after;",
    )


def upgrade() -> None:
    op.execute(_answer_quiz_0009())


def downgrade() -> None:
    op.execute(_answer_quiz_0008())
