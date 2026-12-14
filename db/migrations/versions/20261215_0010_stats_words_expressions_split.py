"""통계·퀴즈: 단어(word)와 표현(expression)을 나눠 센다

Revision ID: 0010
Revises: 0009
Create Date: 2026-12-15

공장 규칙 (CLAUDE.md 참고):
- 이미 커밋된 마이그레이션은 고치지 않고 새 번호로 CREATE OR REPLACE 한다.
- 이 파일을 만든 뒤 db/tests에 테스트를 추가한다. (db/tests/test_workout_progress.py)

배경: 공식 800단어 + 표현 480개(kind='expression')가 같은 lexemes 표에 있다.
0004의 get_stats는 종류를 가리지 않고 세서 '익힌 단어 N/800'이 800을 넘을 수 있었다.
- workout.get_stats(): `mastered_words`/`learned_words`는 **단어만**, 새 키 `mastered_expressions`/`learned_expressions`,
  분모로 쓸 `total_words`/`total_expressions`(콘텐츠 표 기준 개수)를 더한다. 시그니처·권한은 그대로.
- workout._lexeme_item(): 듣기 문항 안내를 종류에 맞게('들리는 단어를…' / '들리는 표현을…'). 내부 함수(권한 변화 없음).
"""

import importlib.util
from collections.abc import Sequence
from pathlib import Path

from alembic import op

revision: str = "0010"
down_revision: str | Sequence[str] | None = "0009"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def _m0004():
    path = Path(__file__).with_name("20261211_0004_workout_functions.py")
    spec = importlib.util.spec_from_file_location("_workout_m0004", path)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def _cut(src: str, start: str, end: str) -> str:
    i = src.index(start)
    j = src.index(end, i)
    return src[i:j]


def _get_stats_0004() -> str:
    body = _cut(_m0004().READS, "CREATE FUNCTION workout.get_stats()", "\n$$;\n") + "\n$$;\n"
    return body.replace("CREATE FUNCTION", "CREATE OR REPLACE FUNCTION", 1)


def _lexeme_item_0004() -> str:
    body = _cut(_m0004().QUIZ, "CREATE FUNCTION workout._lexeme_item(", "\n$$;\n") + "\n$$;\n"
    return body.replace("CREATE FUNCTION", "CREATE OR REPLACE FUNCTION", 1)


def _get_stats_0010() -> str:
    body = _get_stats_0004()
    old = """    'mastered_words', (SELECT count(*) FROM workout.user_lexeme_state s
                       WHERE s.user_id = v_uid AND s.box >= 3),
    'learned_words', (SELECT count(*) FROM workout.user_lexeme_state s
                      WHERE s.user_id = v_uid AND s.box IS NOT NULL),"""
    new = """    'mastered_words', (SELECT count(*) FROM workout.user_lexeme_state s
                       JOIN workout.lexemes x ON x.id = s.lexeme_id
                       WHERE s.user_id = v_uid AND s.box >= 3 AND x.kind = 'word'),
    'learned_words', (SELECT count(*) FROM workout.user_lexeme_state s
                      JOIN workout.lexemes x ON x.id = s.lexeme_id
                      WHERE s.user_id = v_uid AND s.box IS NOT NULL AND x.kind = 'word'),
    'mastered_expressions', (SELECT count(*) FROM workout.user_lexeme_state s
                             JOIN workout.lexemes x ON x.id = s.lexeme_id
                             WHERE s.user_id = v_uid AND s.box >= 3 AND x.kind = 'expression'),
    'learned_expressions', (SELECT count(*) FROM workout.user_lexeme_state s
                            JOIN workout.lexemes x ON x.id = s.lexeme_id
                            WHERE s.user_id = v_uid AND s.box IS NOT NULL AND x.kind = 'expression'),
    'total_words', (SELECT count(*) FROM workout.lexemes x WHERE x.kind = 'word'),
    'total_expressions', (SELECT count(*) FROM workout.lexemes x WHERE x.kind = 'expression'),"""
    assert old in body
    return body.replace(old, new)


def _lexeme_item_0010() -> str:
    body = _lexeme_item_0004()
    old = "'들리는 단어를 고르세요'"
    assert old in body
    return body.replace(
        old, "CASE WHEN l.kind = 'expression' THEN '들리는 표현을 고르세요' ELSE '들리는 단어를 고르세요' END"
    )


def upgrade() -> None:
    op.execute(_get_stats_0010())
    op.execute(_lexeme_item_0010())


def downgrade() -> None:
    op.execute(_get_stats_0004())
    op.execute(_lexeme_item_0004())
