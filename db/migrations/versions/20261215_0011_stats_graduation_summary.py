"""통계: 테스트 추이 20 Day, 말하기 녹음 횟수, 페이즈별 Can-do 현황

Revision ID: 0011
Revises: 0010
Create Date: 2026-12-15

공장 규칙 (CLAUDE.md 참고):
- 이미 커밋된 마이그레이션은 고치지 않고 새 번호로 CREATE OR REPLACE 한다.
- 이 파일을 만든 뒤 db/tests에 테스트를 추가한다. (db/tests/test_workout_progress.py)

배경: 기록 탭은 '종합 테스트 점수 추이(최근 20 Day)'라고 쓰는데(PRD 5.6) 0004의 get_stats는 10개만 돌려줬다.
M02 수료 화면(PRD 5.4)과 기록 탭 'Can-do 현황'(페이즈별 달성 수/전체)에 필요한 값도 없었다.
- workout.get_stats(): `recent_tests`를 최근 **20개** Day로(오래된 것부터, 그대로),
  새 키 `speaking_count`(내 말하기 녹음 기록 수), `can_do_by_phase`(페이즈마다 달성한 Can-do 수/전체 Can-do 수,
  점검한 주/전체 주). 시그니처·권한은 그대로(SECURITY INVOKER → RLS로 내 행만).
"""

import importlib.util
from collections.abc import Sequence
from pathlib import Path

from alembic import op

revision: str = "0011"
down_revision: str | Sequence[str] | None = "0010"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def _m0010():
    path = Path(__file__).with_name("20261215_0010_stats_words_expressions_split.py")
    spec = importlib.util.spec_from_file_location("_workout_m0010", path)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def _get_stats_0011() -> str:
    body = _m0010()._get_stats_0010()

    old_limit = "ORDER BY last_at DESC LIMIT 10) t), '[]'))"
    assert old_limit in body
    body = body.replace(old_limit, "ORDER BY last_at DESC LIMIT 20) t), '[]'),")

    # 새 키는 jsonb_build_object 마지막에 덧붙인다(위에서 끝의 ')'를 ','로 바꿨다)
    extra = """
    'speaking_count', (SELECT count(*) FROM workout.user_speaking_logs l WHERE l.user_id = v_uid),
    'can_do_by_phase', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
               'phase_code', ph.code,
               'title', ph.title,
               'achieved', (SELECT count(*)
                            FROM workout.weeks w
                            JOIN workout.weekly_checks c ON c.week_id = w.id AND c.user_id = v_uid
                            CROSS JOIN LATERAL jsonb_each(CASE WHEN jsonb_typeof(c.can_do_results) = 'object'
                                                               THEN c.can_do_results ELSE '{}'::jsonb END) e
                            WHERE w.phase_id = ph.id AND e.value = 'true'::jsonb
                              AND e.key ~ '^[0-9]{1,3}$' AND e.key::int < cardinality(w.can_do)),
               'total', (SELECT coalesce(sum(cardinality(w.can_do)), 0) FROM workout.weeks w
                         WHERE w.phase_id = ph.id),
               'weeks_checked', (SELECT count(*) FROM workout.weekly_checks c
                                 JOIN workout.weeks w ON w.id = c.week_id
                                 WHERE c.user_id = v_uid AND w.phase_id = ph.id),
               'weeks_total', (SELECT count(*) FROM workout.weeks w WHERE w.phase_id = ph.id))
             ORDER BY ph.week_from, ph.code)
      FROM workout.phases ph), '[]'))"""
    anchor = "ORDER BY last_at DESC LIMIT 20) t), '[]'),"
    body = body.replace(anchor, anchor + extra)
    return body


def upgrade() -> None:
    op.execute(_get_stats_0011())


def downgrade() -> None:
    op.execute(_m0010()._get_stats_0010())
