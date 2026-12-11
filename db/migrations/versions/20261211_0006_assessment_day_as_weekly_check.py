"""임시 규칙: 월간·최종 평가일(Day 6)을 주간 말하기 점검 흐름으로 완료

Revision ID: 0006
Revises: 0005
Create Date: 2026-12-11

공장 규칙 (CLAUDE.md 참고):
- 새 표는 자동으로 RLS가 켜지고 아무 권한도 없다. 필요한 권한만 GRANT로 직접 연다.
- 사용자 데이터 표에는 반드시 user_id 컬럼 + `user_id = auth.uid()` 정책을 만든다.
- 이 파일을 만든 뒤 db/tests에 보안 테스트를 추가한다.

F22(월간·최종 말하기 평가)를 만들기 전까지(코디네이터 결정):
- `monthly_assessment`/`final_assessment` 타입 Day 6도 weekly 퀴즈 + save_weekly_check로 완료한다.
  (그대로 두면 4주차 Day 6에서 진도가 영원히 막힌다)
- 바꾸는 함수: workout.create_quiz(weekly), workout.save_weekly_check. 시그니처·권한은 그대로.
- F22를 만들 때 이 마이그레이션의 허용 범위를 다시 weekly_check만으로 좁힌다.
"""

from collections.abc import Sequence

from alembic import op

revision: str = "0006"
down_revision: str | Sequence[str] | None = "0005"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

UPGRADE = r"""
CREATE OR REPLACE FUNCTION workout.create_quiz(p_kind text, p_week_no int) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_uid uuid := core.require_uid();
  v_ids uuid[];
  v_week workout.weeks;
  v_d6 workout.days;
  v_q uuid;
  i int;
BEGIN
  IF p_kind = 'srs' THEN
    v_ids := ARRAY(
      SELECT s.lexeme_id FROM workout.user_lexeme_state s
      WHERE s.user_id = v_uid AND s.box IS NOT NULL AND s.next_review_on <= workout._today()
      ORDER BY s.next_review_on, s.box, random() LIMIT 20);
    IF cardinality(v_ids) = 0 THEN
      PERFORM core.raise_error('NOTHING_TO_REVIEW', '오늘 복습할 단어가 없습니다.');
    END IF;
  ELSIF p_kind = 'weekly' THEN
    SELECT * INTO v_week FROM workout.weeks w WHERE w.week_no = p_week_no;
    IF NOT FOUND THEN
      PERFORM core.raise_error('NOT_FOUND', '없는 주차입니다.');
    END IF;
    SELECT * INTO v_d6 FROM workout.days x WHERE x.week_id = v_week.id AND x.day_no = 6
      AND x.type IN ('weekly_check','monthly_assessment','final_assessment');
    IF NOT FOUND THEN
      PERFORM core.raise_error('NOT_WEEKLY_CHECK', '이 주에는 주간 점검이 없습니다.');
    END IF;
    PERFORM workout._open_day(v_d6.code);
    v_ids := ARRAY(
      SELECT t.lexeme_id FROM (
        SELECT dl.lexeme_id, min(x.day_no * 100 + dl.sort) AS o
        FROM workout.day_lexemes dl JOIN workout.days x ON x.id = dl.day_id
        WHERE x.week_id = v_week.id GROUP BY dl.lexeme_id) t
      ORDER BY t.o);
  ELSE
    PERFORM core.raise_error('INVALID_INPUT', 'kind는 srs 또는 weekly입니다.');
  END IF;

  INSERT INTO workout.quiz_sessions (user_id, kind, day_id, week_id)
  VALUES (v_uid, p_kind, v_d6.id, v_week.id) RETURNING id INTO v_q;
  FOR i IN 1..coalesce(cardinality(v_ids), 0) LOOP
    PERFORM workout._lexeme_item(v_q, i, v_ids[i], (ARRAY['meaning','listen','cloze'])[((i - 1) % 3) + 1]);
  END LOOP;
  UPDATE workout.quiz_sessions q SET total = coalesce(cardinality(v_ids), 0) WHERE q.id = v_q;
  RETURN v_q;
END;
$$;

CREATE OR REPLACE FUNCTION workout.save_weekly_check(
  p_week_no int, p_recitation_rating text, p_roleplay_ratings jsonb, p_quiz_id uuid,
  p_can_do_results jsonb, p_next_goal text, p_client_local_date date)
RETURNS TABLE (week_no int, day_code text, completed_at timestamptz, newly_completed boolean)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
#variable_conflict use_column
DECLARE
  v_uid uuid := core.require_uid();
  w workout.weeks;
  d workout.days;
  v_p workout.user_day_progress;
  v_missing text[] := '{}';
  r text;
  i int;
  v_new boolean := false;
BEGIN
  SELECT * INTO w FROM workout.weeks x WHERE x.week_no = p_week_no;
  IF NOT FOUND THEN
    PERFORM core.raise_error('NOT_FOUND', '없는 주차입니다.');
  END IF;
  SELECT * INTO d FROM workout.days x WHERE x.week_id = w.id AND x.day_no = 6;
  IF NOT FOUND OR d.type NOT IN ('weekly_check','monthly_assessment','final_assessment') THEN
    PERFORM core.raise_error('NOT_WEEKLY_CHECK', '이 주의 Day 6은 주간 점검·평가일이 아닙니다.');
  END IF;
  d := workout._open_day(d.code);

  IF p_recitation_rating IS NULL OR p_recitation_rating NOT IN ('smooth','some_stops','many_stops')
     OR jsonb_typeof(p_roleplay_ratings) IS DISTINCT FROM 'object'
     OR coalesce(p_roleplay_ratings ->> 'A', '') NOT IN ('success','partial','fail')
     OR coalesce(p_roleplay_ratings ->> 'B', '') NOT IN ('success','partial','fail')
     OR jsonb_typeof(p_can_do_results) IS DISTINCT FROM 'object'
     OR length(coalesce(p_next_goal, '')) > 200 THEN
    PERFORM core.raise_error('INVALID_INPUT', '주간 점검 입력값이 올바르지 않습니다.');
  END IF;

  IF NOT EXISTS (SELECT 1 FROM workout.user_speaking_logs l
                 WHERE l.user_id = v_uid AND l.day_id = d.id AND l.ref_type = 'dialogue') THEN
    v_missing := array_append(v_missing, 'recitation_recording');
  END IF;
  FOREACH r IN ARRAY ARRAY['A','B'] LOOP
    IF NOT EXISTS (SELECT 1 FROM workout.user_speaking_logs l
                   WHERE l.user_id = v_uid AND l.day_id = d.id AND l.ref_type = 'dialogue_role'
                     AND l.meta ->> 'role' = r) THEN
      v_missing := array_append(v_missing, 'roleplay_recording:' || r);
    END IF;
  END LOOP;
  IF NOT EXISTS (SELECT 1 FROM workout.quiz_sessions q
                 WHERE q.id = p_quiz_id AND q.user_id = v_uid AND q.kind = 'weekly'
                   AND q.week_id = w.id AND q.finished_at IS NOT NULL) THEN
    v_missing := array_append(v_missing, 'quiz');
  END IF;
  FOR i IN 0..cardinality(w.can_do) - 1 LOOP
    IF jsonb_typeof(p_can_do_results -> i::text) IS DISTINCT FROM 'boolean' THEN
      v_missing := array_append(v_missing, 'can_do:' || i);
    END IF;
  END LOOP;
  IF cardinality(v_missing) > 0 THEN
    PERFORM core.raise_error('CHECK_INCOMPLETE',
      '주간 점검을 아직 마치지 않았습니다: ' || array_to_string(v_missing, ', '));
  END IF;

  INSERT INTO workout.weekly_checks AS c
    (user_id, week_id, recitation_rating, roleplay_ratings, quiz_session_id, can_do_results, next_goal)
  VALUES (v_uid, w.id, p_recitation_rating,
          jsonb_build_object('A', p_roleplay_ratings ->> 'A', 'B', p_roleplay_ratings ->> 'B'),
          p_quiz_id, p_can_do_results, p_next_goal)
  ON CONFLICT (user_id, week_id) DO UPDATE SET
    recitation_rating = EXCLUDED.recitation_rating, roleplay_ratings = EXCLUDED.roleplay_ratings,
    quiz_session_id = EXCLUDED.quiz_session_id, can_do_results = EXCLUDED.can_do_results,
    next_goal = EXCLUDED.next_goal, updated_at = now();

  PERFORM workout._touch_day(d.id);
  SELECT * INTO v_p FROM workout.user_day_progress p
    WHERE p.user_id = v_uid AND p.day_id = d.id FOR UPDATE;
  IF v_p.completed_at IS NULL THEN
    PERFORM workout._check_local_date(p_client_local_date);
    UPDATE workout.user_day_progress p
      SET completed_at = now(), completed_local_date = p_client_local_date
      WHERE p.user_id = v_uid AND p.day_id = d.id
      RETURNING * INTO v_p;
    v_new := true;
  END IF;
  RETURN QUERY SELECT w.week_no::int, d.code, v_p.completed_at, v_new;
END;
$$;
"""

DOWNGRADE = r"""
CREATE OR REPLACE FUNCTION workout.create_quiz(p_kind text, p_week_no int) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_uid uuid := core.require_uid();
  v_ids uuid[];
  v_week workout.weeks;
  v_d6 workout.days;
  v_q uuid;
  i int;
BEGIN
  IF p_kind = 'srs' THEN
    v_ids := ARRAY(
      SELECT s.lexeme_id FROM workout.user_lexeme_state s
      WHERE s.user_id = v_uid AND s.box IS NOT NULL AND s.next_review_on <= workout._today()
      ORDER BY s.next_review_on, s.box, random() LIMIT 20);
    IF cardinality(v_ids) = 0 THEN
      PERFORM core.raise_error('NOTHING_TO_REVIEW', '오늘 복습할 단어가 없습니다.');
    END IF;
  ELSIF p_kind = 'weekly' THEN
    SELECT * INTO v_week FROM workout.weeks w WHERE w.week_no = p_week_no;
    IF NOT FOUND THEN
      PERFORM core.raise_error('NOT_FOUND', '없는 주차입니다.');
    END IF;
    SELECT * INTO v_d6 FROM workout.days x WHERE x.week_id = v_week.id AND x.type = 'weekly_check';
    IF NOT FOUND THEN
      PERFORM core.raise_error('NOT_WEEKLY_CHECK', '이 주에는 주간 점검이 없습니다.');
    END IF;
    PERFORM workout._open_day(v_d6.code);
    v_ids := ARRAY(
      SELECT t.lexeme_id FROM (
        SELECT dl.lexeme_id, min(x.day_no * 100 + dl.sort) AS o
        FROM workout.day_lexemes dl JOIN workout.days x ON x.id = dl.day_id
        WHERE x.week_id = v_week.id GROUP BY dl.lexeme_id) t
      ORDER BY t.o);
  ELSE
    PERFORM core.raise_error('INVALID_INPUT', 'kind는 srs 또는 weekly입니다.');
  END IF;

  INSERT INTO workout.quiz_sessions (user_id, kind, day_id, week_id)
  VALUES (v_uid, p_kind, v_d6.id, v_week.id) RETURNING id INTO v_q;
  FOR i IN 1..coalesce(cardinality(v_ids), 0) LOOP
    PERFORM workout._lexeme_item(v_q, i, v_ids[i], (ARRAY['meaning','listen','cloze'])[((i - 1) % 3) + 1]);
  END LOOP;
  UPDATE workout.quiz_sessions q SET total = coalesce(cardinality(v_ids), 0) WHERE q.id = v_q;
  RETURN v_q;
END;
$$;

CREATE OR REPLACE FUNCTION workout.save_weekly_check(
  p_week_no int, p_recitation_rating text, p_roleplay_ratings jsonb, p_quiz_id uuid,
  p_can_do_results jsonb, p_next_goal text, p_client_local_date date)
RETURNS TABLE (week_no int, day_code text, completed_at timestamptz, newly_completed boolean)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
#variable_conflict use_column
DECLARE
  v_uid uuid := core.require_uid();
  w workout.weeks;
  d workout.days;
  v_p workout.user_day_progress;
  v_missing text[] := '{}';
  r text;
  i int;
  v_new boolean := false;
BEGIN
  SELECT * INTO w FROM workout.weeks x WHERE x.week_no = p_week_no;
  IF NOT FOUND THEN
    PERFORM core.raise_error('NOT_FOUND', '없는 주차입니다.');
  END IF;
  SELECT * INTO d FROM workout.days x WHERE x.week_id = w.id AND x.day_no = 6;
  IF NOT FOUND OR d.type <> 'weekly_check' THEN
    PERFORM core.raise_error('NOT_WEEKLY_CHECK', '이 주의 Day 6은 주간 점검이 아닙니다.');
  END IF;
  d := workout._open_day(d.code);

  IF p_recitation_rating IS NULL OR p_recitation_rating NOT IN ('smooth','some_stops','many_stops')
     OR jsonb_typeof(p_roleplay_ratings) IS DISTINCT FROM 'object'
     OR coalesce(p_roleplay_ratings ->> 'A', '') NOT IN ('success','partial','fail')
     OR coalesce(p_roleplay_ratings ->> 'B', '') NOT IN ('success','partial','fail')
     OR jsonb_typeof(p_can_do_results) IS DISTINCT FROM 'object'
     OR length(coalesce(p_next_goal, '')) > 200 THEN
    PERFORM core.raise_error('INVALID_INPUT', '주간 점검 입력값이 올바르지 않습니다.');
  END IF;

  IF NOT EXISTS (SELECT 1 FROM workout.user_speaking_logs l
                 WHERE l.user_id = v_uid AND l.day_id = d.id AND l.ref_type = 'dialogue') THEN
    v_missing := array_append(v_missing, 'recitation_recording');
  END IF;
  FOREACH r IN ARRAY ARRAY['A','B'] LOOP
    IF NOT EXISTS (SELECT 1 FROM workout.user_speaking_logs l
                   WHERE l.user_id = v_uid AND l.day_id = d.id AND l.ref_type = 'dialogue_role'
                     AND l.meta ->> 'role' = r) THEN
      v_missing := array_append(v_missing, 'roleplay_recording:' || r);
    END IF;
  END LOOP;
  IF NOT EXISTS (SELECT 1 FROM workout.quiz_sessions q
                 WHERE q.id = p_quiz_id AND q.user_id = v_uid AND q.kind = 'weekly'
                   AND q.week_id = w.id AND q.finished_at IS NOT NULL) THEN
    v_missing := array_append(v_missing, 'quiz');
  END IF;
  FOR i IN 0..cardinality(w.can_do) - 1 LOOP
    IF jsonb_typeof(p_can_do_results -> i::text) IS DISTINCT FROM 'boolean' THEN
      v_missing := array_append(v_missing, 'can_do:' || i);
    END IF;
  END LOOP;
  IF cardinality(v_missing) > 0 THEN
    PERFORM core.raise_error('CHECK_INCOMPLETE',
      '주간 점검을 아직 마치지 않았습니다: ' || array_to_string(v_missing, ', '));
  END IF;

  INSERT INTO workout.weekly_checks AS c
    (user_id, week_id, recitation_rating, roleplay_ratings, quiz_session_id, can_do_results, next_goal)
  VALUES (v_uid, w.id, p_recitation_rating,
          jsonb_build_object('A', p_roleplay_ratings ->> 'A', 'B', p_roleplay_ratings ->> 'B'),
          p_quiz_id, p_can_do_results, p_next_goal)
  ON CONFLICT (user_id, week_id) DO UPDATE SET
    recitation_rating = EXCLUDED.recitation_rating, roleplay_ratings = EXCLUDED.roleplay_ratings,
    quiz_session_id = EXCLUDED.quiz_session_id, can_do_results = EXCLUDED.can_do_results,
    next_goal = EXCLUDED.next_goal, updated_at = now();

  PERFORM workout._touch_day(d.id);
  SELECT * INTO v_p FROM workout.user_day_progress p
    WHERE p.user_id = v_uid AND p.day_id = d.id FOR UPDATE;
  IF v_p.completed_at IS NULL THEN
    PERFORM workout._check_local_date(p_client_local_date);
    UPDATE workout.user_day_progress p
      SET completed_at = now(), completed_local_date = p_client_local_date
      WHERE p.user_id = v_uid AND p.day_id = d.id
      RETURNING * INTO v_p;
    v_new := true;
  END IF;
  RETURN QUERY SELECT w.week_no::int, d.code, v_p.completed_at, v_new;
END;
$$;
"""


def upgrade() -> None:
    op.execute(UPGRADE)


def downgrade() -> None:
    op.execute(DOWNGRADE)
