"""통계: 페이즈별 Can-do 분모를 '주간 점검이 있는 주'로만 센다

Revision ID: 0012
Revises: 0011
Create Date: 2026-12-15

공장 규칙 (CLAUDE.md 참고):
- 이미 커밋된 마이그레이션은 고치지 않고 새 번호로 CREATE OR REPLACE 한다.
- 테스트: db/tests/test_workout_progress.py

배경(에뮬레이터 점검 3차): 0011의 `can_do_by_phase`는 `total`/`weeks_total`에 페이즈의 **모든 주**를 셌다.
그런데 Can-do는 Day 6 **주간 점검**에서만 체크한다. 월간·최종 평가 주(4·8·12·16·20·24주)에는 Can-do 체크가 없어서,
24주를 다 마쳐도 '점검한 주 6/8', 'Can-do 18/24'로 영원히 다 채울 수 없었다.
- workout.get_stats(): `total`(Can-do 수)·`weeks_total`(주 수)을 Day 6이 `weekly_check`인 주로만 센다.
  `achieved`/`weeks_checked`는 그대로(주간 점검 결과 기준). 시그니처·권한 그대로.
"""

import importlib.util
from collections.abc import Sequence
from pathlib import Path

from alembic import op

revision: str = "0012"
down_revision: str | Sequence[str] | None = "0011"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

_CHECK_WEEK = (
    "EXISTS (SELECT 1 FROM workout.days d6 WHERE d6.week_id = w.id AND d6.type = 'weekly_check')"
)


def _m0011():
    path = Path(__file__).with_name("20261215_0011_stats_graduation_summary.py")
    spec = importlib.util.spec_from_file_location("_workout_m0011", path)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def _get_stats_0012() -> str:
    body = _m0011()._get_stats_0011()
    old_total = """               'total', (SELECT coalesce(sum(cardinality(w.can_do)), 0) FROM workout.weeks w
                         WHERE w.phase_id = ph.id),"""
    old_weeks = """               'weeks_total', (SELECT count(*) FROM workout.weeks w WHERE w.phase_id = ph.id))"""
    assert old_total in body and old_weeks in body
    body = body.replace(
        old_total,
        f"""               'total', (SELECT coalesce(sum(cardinality(w.can_do)), 0) FROM workout.weeks w
                         WHERE w.phase_id = ph.id AND {_CHECK_WEEK}),""",
    )
    return body.replace(
        old_weeks,
        f"""               'weeks_total', (SELECT count(*) FROM workout.weeks w
                               WHERE w.phase_id = ph.id AND {_CHECK_WEEK}))""",
    )


def upgrade() -> None:
    op.execute(_get_stats_0012())


def downgrade() -> None:
    op.execute(_m0011()._get_stats_0011())
