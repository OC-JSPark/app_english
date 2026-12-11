"""workout DB 함수: 진도·순서 잠금·완료 판정·Leitner·스트릭·퀴즈 출제 + 읽기 함수

Revision ID: 0004
Revises: 0003
Create Date: 2026-12-11

공장 규칙 (CLAUDE.md 참고):
- 새 표는 자동으로 RLS가 켜지고 아무 권한도 없다. 필요한 권한만 GRANT로 직접 연다.
- 사용자 데이터 표에는 반드시 user_id 컬럼 + `user_id = auth.uid()` 정책을 만든다.
- 이 파일을 만든 뒤 db/tests에 보안 테스트를 추가한다.

함수 종류
- 쓰기 함수(SECURITY DEFINER): 사용자 표의 유일한 쓰기 경로. 모두 core.require_uid()로 본인 확인 후
  `WHERE user_id = v_uid`를 직접 적는다(정의자 권한은 RLS를 우회하므로).
- 읽기 함수(SECURITY INVOKER, STABLE): 큰 응답(JSON)을 SQL 한 번으로 만든다. API 계정 권한·RLS를 그대로 받는다.
- 내부 함수(이름이 _로 시작): API 계정에 EXECUTE를 주지 않는다(쓰기 함수 안에서만 쓴다).
예외: core.raise_error(코드, 안내) → SQLSTATE P0001, MESSAGE = 코드 (backend/app/errors.py가 HTTP로 바꾼다)

규칙 출처: PRD 2.4(진도), 2.5(14스텝 완료 조건·순서), 2.8(Leitner), 6.1(스트릭), 6.3(S14 출제)
"""

from collections.abc import Sequence

from alembic import op
from settings import role_name

revision: str = "0004"
down_revision: str | Sequence[str] | None = "0003"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

HELPERS = r"""
-- ── 기본 도우미 ──────────────────────────────────────────────────
CREATE FUNCTION workout.steps() RETURNS text[]
LANGUAGE sql IMMUTABLE SET search_path = pg_catalog, pg_temp
AS $$ SELECT ARRAY['word_sound','example_speak','dialogue_mimmem','pattern_drill','ted_shadow',
                   'dialogue_roleplay','retell','five_sentences','impromptu','writing',
                   'word_sets','pattern_overlearn','ted_recall','final_test']::text[] $$;

CREATE FUNCTION workout.step_no(p_step text) RETURNS int
LANGUAGE sql IMMUTABLE SET search_path = pg_catalog, pg_temp
AS $$ SELECT array_position(workout.steps(), p_step) $$;

CREATE FUNCTION workout.step_stage(p_no int) RETURNS int
LANGUAGE sql IMMUTABLE SET search_path = pg_catalog, pg_temp
AS $$ SELECT CASE WHEN p_no <= 5 THEN 1 WHEN p_no <= 10 THEN 2 ELSE 3 END $$;

-- jsonb 숫자 → numeric (숫자가 아니면 0)
CREATE FUNCTION workout._num(j jsonb) RETURNS numeric
LANGUAGE sql IMMUTABLE SET search_path = pg_catalog, pg_temp
AS $$ SELECT CASE WHEN jsonb_typeof(j) = 'number' THEN (j #>> '{}')::numeric ELSE 0 END $$;

-- 문자열 → uuid (형식이 틀리면 NULL)
CREATE FUNCTION workout._uuid(p text) RETURNS uuid
LANGUAGE sql IMMUTABLE SET search_path = pg_catalog, pg_temp
AS $$ SELECT CASE WHEN p ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
                  THEN p::uuid END $$;

-- 사용자 timezone 기준 오늘
CREATE FUNCTION workout._today() RETURNS date
LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp
AS $$
  SELECT (now() AT TIME ZONE coalesce(
    (SELECT s.timezone FROM workout.user_settings s WHERE s.user_id = auth.uid()), 'Asia/Seoul'))::date
$$;

CREATE FUNCTION workout._check_local_date(p date) RETURNS void
LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
  IF p IS NULL OR abs(p - workout._today()) > 1 THEN
    PERFORM core.raise_error('INVALID_LOCAL_DATE', '기기 날짜가 서버 기준 오늘과 하루 넘게 다릅니다.');
  END IF;
END;
$$;

-- 현재 Day = (주차, Day 번호) 순서에서 휴식일을 빼고 아직 완료하지 않은 첫 Day (PRD 2.4)
CREATE FUNCTION workout.current_day_id() RETURNS uuid
LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp
AS $$
  SELECT d.id
  FROM workout.days d JOIN workout.weeks w ON w.id = d.week_id
  WHERE d.type <> 'rest'
    AND NOT EXISTS (SELECT 1 FROM workout.user_day_progress p
                    WHERE p.user_id = auth.uid() AND p.day_id = d.id AND p.completed_at IS NOT NULL)
  ORDER BY w.week_no, d.day_no
  LIMIT 1
$$;

-- Day 상태: done | current | rest | locked
CREATE FUNCTION workout.day_status(p_day_id uuid, p_current uuid) RETURNS text
LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp
AS $$
  SELECT CASE
    WHEN EXISTS (SELECT 1 FROM workout.user_day_progress p
                 WHERE p.user_id = auth.uid() AND p.day_id = p_day_id AND p.completed_at IS NOT NULL)
      THEN 'done'
    WHEN p_day_id = p_current THEN 'current'
    WHEN (SELECT d.type FROM workout.days d WHERE d.id = p_day_id) = 'rest' THEN 'rest'
    ELSE 'locked'
  END
$$;

-- 쓸 수 있는 Day인지 확인(완료한 Day 또는 준비된 현재 Day). 아니면 예외.
CREATE FUNCTION workout._open_day(p_code text) RETURNS workout.days
LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  d workout.days;
  v_status text;
BEGIN
  SELECT * INTO d FROM workout.days x WHERE x.code = p_code;
  IF NOT FOUND THEN
    PERFORM core.raise_error('NOT_FOUND', '없는 Day입니다.');
  END IF;
  v_status := workout.day_status(d.id, workout.current_day_id());
  IF v_status = 'done' THEN
    RETURN d;
  ELSIF v_status = 'current' THEN
    IF NOT d.is_ready THEN
      PERFORM core.raise_error('NOT_READY', '준비 중인 Day입니다.');
    END IF;
    RETURN d;
  END IF;
  PERFORM core.raise_error('DAY_LOCKED', '아직 열리지 않은 Day입니다.');
  RETURN d;
END;
$$;

-- 앞 스텝이 모두 끝났는지 (PRD 2.5 순서 규칙)
CREATE FUNCTION workout._step_locked(p_day_id uuid, p_step text) RETURNS boolean
LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp
AS $$
  SELECT count(*) < workout.step_no(p_step) - 1
  FROM workout.user_step_progress sp
  WHERE sp.user_id = auth.uid() AND sp.day_id = p_day_id AND sp.completed_at IS NOT NULL
    AND workout.step_no(sp.step) < workout.step_no(p_step)
$$;

CREATE FUNCTION workout._require_step_open(p_day_id uuid, p_step text) RETURNS void
LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp
AS $$
BEGIN
  IF workout._step_locked(p_day_id, p_step) THEN
    PERFORM core.raise_error('STEP_LOCKED', '앞 스텝을 먼저 끝내 주세요.');
  END IF;
END;
$$;

CREATE FUNCTION workout._touch_day(p_day_id uuid) RETURNS void
LANGUAGE sql SET search_path = pg_catalog, pg_temp
AS $$
  INSERT INTO workout.user_day_progress (user_id, day_id) VALUES (auth.uid(), p_day_id)
  ON CONFLICT (user_id, day_id) DO NOTHING
$$;

CREATE FUNCTION workout._has_log(p_day_id uuid, p_step text, p_role text, p_min_ms int,
                                 p_ref uuid DEFAULT NULL) RETURNS boolean
LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp
AS $$
  SELECT EXISTS (
    SELECT 1 FROM workout.user_speaking_logs l
    WHERE l.user_id = auth.uid() AND l.day_id = p_day_id AND l.step = p_step
      AND (p_role IS NULL OR l.meta ->> 'role' = p_role)
      AND l.duration_ms >= p_min_ms
      AND (p_ref IS NULL OR l.ref_id = p_ref))
$$;

-- 단어 매칭 정규식: 대소문자 무시, 기본 굴절(-s/-es/-ed/-d/-ing) 허용.
-- "a, an"·"color/colour"처럼 쉼표·빗금으로 나열한 표기는 어느 하나만 맞아도 된다.
CREATE FUNCTION workout._lexeme_regex(p_text text) RETURNS text
LANGUAGE sql IMMUTABLE SET search_path = pg_catalog, pg_temp
AS $$
  SELECT '\m(' || coalesce(string_agg(alt, '|'), 'x\Ax') || ')(s|es|ed|d|ing)?\M'
  FROM (
    SELECT regexp_replace(
             regexp_replace(
               regexp_replace(lower(part), '^[^a-z0-9]+|[^a-z0-9]+$', '', 'g'),
               '([.^$*+?()\[\]{}|\\-])', '\\\1', 'g'),
             '\s+', '\\s+', 'g') AS alt
    FROM regexp_split_to_table(coalesce(p_text, ''), '\s*[,/]\s*') AS part
  ) t
  WHERE alt <> ''
$$;

CREATE FUNCTION workout._sentence_count(p_body text) RETURNS int
LANGUAGE sql IMMUTABLE SET search_path = pg_catalog, pg_temp
AS $$
  SELECT count(*)::int FROM regexp_split_to_table(coalesce(p_body, ''), '[.!?]+') s
  WHERE s ~ '[A-Za-z]'
$$;

CREATE FUNCTION workout._used_lexemes(p_day_id uuid, p_body text) RETURNS uuid[]
LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp
AS $$
  SELECT coalesce(array_agg(l.id ORDER BY dl.sort), '{}')
  FROM workout.day_lexemes dl JOIN workout.lexemes l ON l.id = dl.lexeme_id
  WHERE dl.day_id = p_day_id AND coalesce(p_body, '') ~* workout._lexeme_regex(l.text)
$$;
"""

STEP_RULES = r"""
-- ── 스텝 완료 판정 (PRD 2.5) ─────────────────────────────────────
-- 못 채운 조건 목록을 돌려준다. 빈 배열 = 완료.
CREATE FUNCTION workout._step_unmet(p_day_id uuid, p_step text, p_state jsonb) RETURNS text[]
LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
  s jsonb := CASE WHEN jsonb_typeof(p_state) = 'object' THEN p_state ELSE '{}'::jsonb END;
  u text[] := '{}';
  v_lex uuid[];
  v_pat uuid[];
  v_seg uuid[];
  v_new uuid[];
  v_completion boolean;
  x uuid;
  r text;
  n int;
  m int;
  v_set int;
  ratings_recite text[] := ARRAY['smooth','some_stops','many_stops'];
  ratings_role text[] := ARRAY['success','partial','fail'];
  results text[] := ARRAY['correct','close','wrong'];
BEGIN
  SELECT coalesce(array_agg(dl.lexeme_id ORDER BY dl.sort), '{}') INTO v_lex
    FROM workout.day_lexemes dl WHERE dl.day_id = p_day_id;
  SELECT coalesce(array_agg(dp.pattern_id ORDER BY dp.sort), '{}') INTO v_pat
    FROM workout.day_patterns dp WHERE dp.day_id = p_day_id;
  SELECT coalesce(array_agg(ds.ted_segment_id ORDER BY ds.sort), '{}') INTO v_seg
    FROM workout.day_segments ds WHERE ds.day_id = p_day_id;
  SELECT coalesce(array_agg(ddl.dialogue_line_id), '{}') INTO v_new
    FROM workout.day_dialogue_lines ddl WHERE ddl.day_id = p_day_id AND ddl.is_new;
  v_completion := cardinality(v_new) = 0;

  IF p_step = 'word_sound' THEN
    FOREACH x IN ARRAY v_lex LOOP
      IF workout._num(s #> ARRAY['cards', x::text, 'repeats']) < 3
         OR jsonb_typeof(s #> ARRAY['cards', x::text, 'recalled']) IS DISTINCT FROM 'boolean' THEN
        u := array_append(u, 'card:' || x);
      END IF;
    END LOOP;

  ELSIF p_step = 'example_speak' THEN
    FOREACH x IN ARRAY v_lex LOOP
      IF workout._num(s #> ARRAY['cards', x::text, 'repeats']) < 3
         OR NOT (coalesce(s #>> ARRAY['cards', x::text, 'recall'], '') = ANY (results)
                 OR EXISTS (SELECT 1 FROM workout.user_recall_results rr
                            WHERE rr.user_id = v_uid AND rr.day_id = p_day_id
                              AND rr.step = 'example_speak' AND rr.ref_id = x)) THEN
        u := array_append(u, 'card:' || x);
      END IF;
    END LOOP;

  ELSIF p_step = 'dialogue_mimmem' THEN
    IF (s -> 'listened') IS DISTINCT FROM 'true'::jsonb THEN
      u := array_append(u, 'listened');
    END IF;
    IF v_completion THEN
      FOREACH r IN ARRAY ARRAY['A','B'] LOOP
        IF NOT coalesce(s #>> ARRAY['recited', r], '') = ANY (ratings_recite) THEN
          u := array_append(u, 'recited:' || r);
        END IF;
        IF NOT workout._has_log(p_day_id, p_step, r, 1) THEN
          u := array_append(u, 'recording:' || r);
        END IF;
      END LOOP;
    ELSE
      FOREACH x IN ARRAY v_new LOOP
        IF workout._num(s #> ARRAY['lines', x::text, 'repeats']) < 5
           OR workout._num(s #> ARRAY['lines', x::text, 'fade_level']) < 3 THEN
          u := array_append(u, 'line:' || x);
        END IF;
      END LOOP;
      IF NOT coalesce(s #>> '{recited,B}', '') = ANY (ratings_recite) THEN
        u := array_append(u, 'recited:B');
      END IF;
      IF NOT workout._has_log(p_day_id, p_step, NULL, 1) THEN
        u := array_append(u, 'recording');
      END IF;
    END IF;

  ELSIF p_step = 'pattern_drill' THEN
    FOREACH x IN ARRAY v_pat LOOP
      SELECT count(*) INTO n FROM workout.pattern_cues c WHERE c.pattern_id = x;
      IF workout._num(s #> ARRAY['patterns', x::text, 'repeat']) < 3
         OR workout._num(s #> ARRAY['patterns', x::text, 'cues_done']) < least(5, n)
         OR (s #> ARRAY['patterns', x::text, 'transform']) IS DISTINCT FROM 'true'::jsonb THEN
        u := array_append(u, 'pattern:' || x);
      END IF;
      IF NOT workout._has_log(p_day_id, p_step, NULL, 1, x) THEN
        u := array_append(u, 'recording:' || x);
      END IF;
    END LOOP;

  ELSIF p_step = 'ted_shadow' THEN
    IF workout._num(s -> 'coverage') < 0.9 THEN
      u := array_append(u, 'coverage');
    END IF;
    FOREACH x IN ARRAY v_seg LOOP
      IF workout._num(s #> ARRAY['segments', x::text, 'mimic']) < 3
         OR workout._num(s #> ARRAY['segments', x::text, 'shadow']) < 3 THEN
        u := array_append(u, 'segment:' || x);
      END IF;
    END LOOP;
    IF NOT workout._has_log(p_day_id, p_step, NULL, 1) THEN
      u := array_append(u, 'recording');
    END IF;
    IF (s -> 'self_checked') IS DISTINCT FROM 'true'::jsonb
       AND NOT EXISTS (SELECT 1 FROM workout.user_speaking_logs l
                       WHERE l.user_id = v_uid AND l.day_id = p_day_id AND l.step = p_step
                         AND l.self_scores IS NOT NULL) THEN
      u := array_append(u, 'self_check');
    END IF;

  ELSIF p_step = 'dialogue_roleplay' THEN
    FOREACH r IN ARRAY ARRAY['A','B'] LOOP
      IF NOT coalesce(s #>> ARRAY['roles', r], '') = ANY (ratings_role) THEN
        u := array_append(u, 'role:' || r);
      END IF;
      IF NOT workout._has_log(p_day_id, p_step, r, 1) THEN
        u := array_append(u, 'recording:' || r);
      END IF;
    END LOOP;
    IF v_completion AND coalesce(s ->> 'text_mode', '') <> 'off' THEN
      u := array_append(u, 'text_mode_off');
    END IF;

  ELSIF p_step = 'retell' THEN
    IF NOT workout._has_log(p_day_id, p_step, NULL, 30000) THEN
      u := array_append(u, 'recording_30s');
    END IF;

  ELSIF p_step = 'five_sentences' THEN
    SELECT count(DISTINCT l.ref_id) INTO n FROM workout.user_speaking_logs l
      WHERE l.user_id = v_uid AND l.day_id = p_day_id AND l.step = p_step AND l.ref_id = ANY (v_lex);
    IF n < least(5, cardinality(v_lex)) THEN
      u := array_append(u, 'recordings:' || n || '/' || least(5, cardinality(v_lex)));
    END IF;

  ELSIF p_step = 'impromptu' THEN
    IF NOT workout._has_log(p_day_id, p_step, NULL, 45000) THEN
      u := array_append(u, 'recording_45s');
    END IF;

  ELSIF p_step = 'writing' THEN
    SELECT j.sentence_count, cardinality(j.used_lexeme_ids) INTO n, m
      FROM workout.journal_entries j WHERE j.user_id = v_uid AND j.day_id = p_day_id;
    IF coalesce(n, 0) < 3 THEN
      u := array_append(u, 'sentences');
    END IF;
    IF coalesce(m, 0) < least(3, cardinality(v_lex)) THEN
      u := array_append(u, 'used_words');
    END IF;
    IF NOT workout._has_log(p_day_id, p_step, NULL, 1) THEN
      u := array_append(u, 'recording');
    END IF;

  ELSIF p_step = 'word_sets' THEN
    FOR v_set IN 1..3 LOOP
      FOREACH x IN ARRAY v_lex LOOP
        IF jsonb_typeof(s #> ARRAY['sets', v_set::text, x::text]) IS DISTINCT FROM 'boolean'
           AND NOT EXISTS (SELECT 1 FROM workout.user_recall_results rr
                           WHERE rr.user_id = v_uid AND rr.day_id = p_day_id AND rr.step = 'word_sets'
                             AND rr.ref_id = x AND rr.set_no = v_set) THEN
          u := array_append(u, 'set' || v_set || ':' || x);
        END IF;
      END LOOP;
    END LOOP;

  ELSIF p_step = 'pattern_overlearn' THEN
    FOREACH x IN ARRAY v_pat LOOP
      IF workout._num(s #> ARRAY['counts', x::text]) < 20 THEN
        u := array_append(u, 'count:' || x);
      END IF;
    END LOOP;

  ELSIF p_step = 'ted_recall' THEN
    FOREACH x IN ARRAY v_seg LOOP
      IF NOT (coalesce(s #>> ARRAY['segments', x::text], '') = ANY (results)
              OR EXISTS (SELECT 1 FROM workout.user_recall_results rr
                         WHERE rr.user_id = v_uid AND rr.day_id = p_day_id
                           AND rr.step = 'ted_recall' AND rr.ref_id = x)) THEN
        u := array_append(u, 'segment:' || x);
      END IF;
    END LOOP;

  ELSIF p_step = 'final_test' THEN
    IF NOT EXISTS (SELECT 1 FROM workout.quiz_sessions q
                   WHERE q.user_id = v_uid AND q.day_id = p_day_id AND q.kind = 'daily_final'
                     AND q.finished_at IS NOT NULL) THEN
      u := array_append(u, 'test');
    END IF;
  END IF;

  RETURN u;
END;
$$;

-- 저장된 state로 스텝 완료를 다시 판정 (녹음·회상·글 저장 뒤에 부른다)
CREATE FUNCTION workout._refresh_step(p_day_id uuid, p_step text) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_sp workout.user_step_progress;
BEGIN
  INSERT INTO workout.user_step_progress (user_id, day_id, step) VALUES (v_uid, p_day_id, p_step)
  ON CONFLICT (user_id, day_id, step) DO NOTHING;
  SELECT * INTO v_sp FROM workout.user_step_progress t
    WHERE t.user_id = v_uid AND t.day_id = p_day_id AND t.step = p_step FOR UPDATE;
  IF v_sp.completed_at IS NULL
     AND cardinality(workout._step_unmet(p_day_id, p_step, v_sp.state)) = 0 THEN
    UPDATE workout.user_step_progress t SET completed_at = now(), updated_at = now()
      WHERE t.user_id = v_uid AND t.day_id = p_day_id AND t.step = p_step;
  END IF;
END;
$$;
"""

LEITNER = r"""
-- ── Leitner (PRD 2.8) ────────────────────────────────────────────
-- 다음 복습일 = 마지막 복습일 + [1,1,2,4,7,14][box]
CREATE FUNCTION workout.leitner_interval(p_box int) RETURNS int
LANGUAGE sql IMMUTABLE SET search_path = pg_catalog, pg_temp
AS $$ SELECT (ARRAY[1,1,2,4,7,14])[p_box + 1] $$;

-- 복습 퀴즈(srs/weekly) 1문항 결과 반영: 맞으면 box+1, 틀리면 box 1. box 5에서 맞히면 완전히 익힘.
CREATE FUNCTION workout._leitner_review(p_lexeme_id uuid, p_ok boolean)
RETURNS TABLE (box_before int, box_after int)
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $$
#variable_conflict use_column
DECLARE
  v_uid uuid := auth.uid();
  v_today date := workout._today();
  v_before int;
  v_after int;
  v_next date;
  v_mastered timestamptz;
BEGIN
  SELECT s.box INTO v_before FROM workout.user_lexeme_state s
    WHERE s.user_id = v_uid AND s.lexeme_id = p_lexeme_id FOR UPDATE;
  IF p_ok THEN
    IF v_before = 5 THEN
      v_after := 5; v_next := NULL; v_mastered := now();
    ELSE
      v_after := least(coalesce(v_before, 0) + 1, 5);
      v_next := v_today + workout.leitner_interval(v_after);
    END IF;
  ELSE
    v_after := 1;
    v_next := v_today + workout.leitner_interval(1);
  END IF;
  INSERT INTO workout.user_lexeme_state AS s
    (user_id, lexeme_id, box, first_learned_on, last_reviewed_on, next_review_on, mastered_at,
     correct_count, wrong_count)
  VALUES (v_uid, p_lexeme_id, v_after, v_today, v_today, v_next, v_mastered,
          p_ok::int, (NOT p_ok)::int)
  ON CONFLICT (user_id, lexeme_id) DO UPDATE SET
    box = EXCLUDED.box,
    first_learned_on = coalesce(s.first_learned_on, EXCLUDED.first_learned_on),
    last_reviewed_on = EXCLUDED.last_reviewed_on,
    next_review_on = EXCLUDED.next_review_on,
    mastered_at = EXCLUDED.mastered_at,
    correct_count = s.correct_count + EXCLUDED.correct_count,
    wrong_count = s.wrong_count + EXCLUDED.wrong_count,
    updated_at = now();
  RETURN QUERY SELECT v_before, v_after;
END;
$$;

-- S14 첫 응시 결과로 오늘의 신규 단어 처음 상태 결정: 맞힘 box 1, 틀림 box 0, 다음 복습 = 내일.
-- S11에서 3세트 중 2번 이상 틀린 단어는 box 0. 이미 box가 있는 단어는 건드리지 않는다.
CREATE FUNCTION workout._leitner_initial(p_day_id uuid, p_quiz_id uuid) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_today date := workout._today();
  v_sets jsonb;
BEGIN
  SELECT sp.state INTO v_sets FROM workout.user_step_progress sp
    WHERE sp.user_id = v_uid AND sp.day_id = p_day_id AND sp.step = 'word_sets';
  v_sets := coalesce(v_sets -> 'sets', '{}'::jsonb);

  INSERT INTO workout.user_lexeme_state AS s
    (user_id, lexeme_id, box, first_learned_on, last_reviewed_on, next_review_on,
     correct_count, wrong_count)
  SELECT v_uid, dl.lexeme_id,
         CASE WHEN coalesce(a.is_correct, false) AND w.n < 2 THEN 1 ELSE 0 END,
         v_today, v_today, v_today + 1,
         coalesce(a.is_correct, false)::int, (NOT coalesce(a.is_correct, false))::int
  FROM workout.day_lexemes dl
  LEFT JOIN workout.quiz_items i
    ON i.quiz_session_id = p_quiz_id AND i.item_type = 'lexeme' AND i.ref_id = dl.lexeme_id
  LEFT JOIN workout.quiz_answers a ON a.quiz_item_id = i.id
  CROSS JOIN LATERAL (
    SELECT count(*) AS n FROM generate_series(1, 3) AS g(n)
    WHERE coalesce(
      (SELECT rr.result = 'wrong' FROM workout.user_recall_results rr
        WHERE rr.user_id = v_uid AND rr.day_id = p_day_id AND rr.step = 'word_sets'
          AND rr.ref_id = dl.lexeme_id AND rr.set_no = g.n),
      (v_sets #> ARRAY[g.n::text, dl.lexeme_id::text]) = 'false'::jsonb,
      false)
  ) w
  WHERE dl.day_id = p_day_id AND dl.is_new
  ON CONFLICT (user_id, lexeme_id) DO UPDATE SET
    box = EXCLUDED.box,
    first_learned_on = EXCLUDED.first_learned_on,
    last_reviewed_on = EXCLUDED.last_reviewed_on,
    next_review_on = EXCLUDED.next_review_on,
    correct_count = s.correct_count + EXCLUDED.correct_count,
    wrong_count = s.wrong_count + EXCLUDED.wrong_count,
    updated_at = now()
  WHERE s.box IS NULL;
END;
$$;
"""

STREAK = r"""
-- ── 스트릭 (PRD 6.1) ─────────────────────────────────────────────
-- 완료 날짜(completed_local_date)를 이어 붙인다. 날짜 하나가 비어도 바로 앞 날짜에 Day 6을
-- 완료했다면(그다음 날 = 휴식일) 이어진 것으로 본다. 현재 스트릭은 오늘·어제(휴식일 규칙 포함)까지 이어진 것.
CREATE FUNCTION workout.streak() RETURNS TABLE (current_streak int, longest_streak int)
LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp
AS $$
#variable_conflict use_column
DECLARE
  v_uid uuid := core.require_uid();
  v_today date := workout._today();
  r record;
  v_prev date;
  v_prev_d6 boolean := false;
  v_run int := 0;
  v_best int := 0;
BEGIN
  FOR r IN
    SELECT p.completed_local_date AS dt, bool_or(d.day_no = 6) AS d6
    FROM workout.user_day_progress p JOIN workout.days d ON d.id = p.day_id
    WHERE p.user_id = v_uid AND p.completed_local_date IS NOT NULL
    GROUP BY p.completed_local_date
    ORDER BY p.completed_local_date
  LOOP
    IF v_prev IS NOT NULL AND (r.dt = v_prev + 1 OR (r.dt = v_prev + 2 AND v_prev_d6)) THEN
      v_run := v_run + 1;
    ELSE
      v_run := 1;
    END IF;
    v_best := greatest(v_best, v_run);
    v_prev := r.dt;
    v_prev_d6 := r.d6;
  END LOOP;

  IF v_prev IS NULL THEN
    RETURN QUERY SELECT 0, 0;
  ELSIF v_prev >= v_today - 1 OR (v_prev = v_today - 2 AND v_prev_d6) THEN
    RETURN QUERY SELECT v_run, v_best;
  ELSE
    RETURN QUERY SELECT 0, v_best;
  END IF;
END;
$$;
"""

WRITES = r"""
-- ── 쓰기 함수 (SECURITY DEFINER) ─────────────────────────────────

CREATE FUNCTION workout.save_settings(
  p_nickname text, p_subtitle_pref text, p_tts_rate numeric, p_drill_auto boolean,
  p_gap_factor numeric, p_timezone text, p_onboarded boolean)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_uid uuid := core.require_uid();
BEGIN
  IF p_nickname IS NOT NULL AND length(btrim(p_nickname)) NOT BETWEEN 1 AND 12 THEN
    PERFORM core.raise_error('INVALID_INPUT', '닉네임은 1–12자로 입력해 주세요.');
  END IF;
  IF p_subtitle_pref IS NOT NULL AND p_subtitle_pref NOT IN ('auto','ko','en','off') THEN
    PERFORM core.raise_error('INVALID_INPUT', '자막 설정 값이 올바르지 않습니다.');
  END IF;
  IF p_tts_rate IS NOT NULL AND p_tts_rate NOT BETWEEN 0.5 AND 2.0 THEN
    PERFORM core.raise_error('INVALID_INPUT', 'TTS 속도는 0.5–2.0입니다.');
  END IF;
  IF p_gap_factor IS NOT NULL AND p_gap_factor NOT BETWEEN 1.0 AND 3.0 THEN
    PERFORM core.raise_error('INVALID_INPUT', 'gap 배율은 1.0–3.0입니다.');
  END IF;
  IF p_timezone IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM pg_catalog.pg_timezone_names z WHERE z.name = p_timezone) THEN
    PERFORM core.raise_error('INVALID_INPUT', '알 수 없는 timezone입니다.');
  END IF;

  INSERT INTO workout.user_settings (user_id) VALUES (v_uid) ON CONFLICT (user_id) DO NOTHING;
  UPDATE workout.user_settings s SET
    nickname = coalesce(btrim(p_nickname), s.nickname),
    subtitle_pref = coalesce(p_subtitle_pref, s.subtitle_pref),
    tts_rate = coalesce(round(p_tts_rate, 2), s.tts_rate),
    drill_auto = coalesce(p_drill_auto, s.drill_auto),
    gap_factor = coalesce(round(p_gap_factor, 2), s.gap_factor),
    timezone = coalesce(p_timezone, s.timezone),
    onboarded_at = CASE WHEN p_onboarded IS NULL THEN s.onboarded_at
                        WHEN p_onboarded THEN coalesce(s.onboarded_at, now())
                        ELSE NULL END,
    updated_at = now()
  WHERE s.user_id = v_uid;
END;
$$;

CREATE FUNCTION workout.start_day(p_day_code text)
RETURNS TABLE (day_code text, started_at timestamptz, completed_at timestamptz)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
#variable_conflict use_column
DECLARE
  v_uid uuid := core.require_uid();
  d workout.days := workout._open_day(p_day_code);
BEGIN
  PERFORM workout._touch_day(d.id);
  RETURN QUERY
    SELECT d.code, p.started_at, p.completed_at FROM workout.user_day_progress p
    WHERE p.user_id = v_uid AND p.day_id = d.id;
END;
$$;

CREATE FUNCTION workout.save_step(
  p_day_code text, p_step text, p_state jsonb, p_active_sec_delta int, p_client_local_date date)
RETURNS TABLE (step text, completed boolean, completed_at timestamptz, state jsonb,
               active_sec int, unmet text[])
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
#variable_conflict use_column
DECLARE
  v_uid uuid := core.require_uid();
  d workout.days := workout._open_day(p_day_code);
  v_delta int := coalesce(p_active_sec_delta, 0);
  v_state jsonb := coalesce(p_state, '{}'::jsonb);
  v_sp workout.user_step_progress;
  v_unmet text[];
BEGIN
  IF d.type <> 'study' THEN
    PERFORM core.raise_error('NOT_STUDY_DAY', '학습일이 아닙니다.');
  END IF;
  IF workout.step_no(p_step) IS NULL THEN
    PERFORM core.raise_error('INVALID_INPUT', '알 수 없는 스텝입니다.');
  END IF;
  IF jsonb_typeof(v_state) <> 'object' OR length(v_state::text) > 100000 THEN
    PERFORM core.raise_error('INVALID_INPUT', 'state는 100KB 이하 JSON 객체여야 합니다.');
  END IF;
  IF v_delta NOT BETWEEN 0 AND 3600 THEN
    PERFORM core.raise_error('INVALID_INPUT', 'active_sec_delta는 0–3600입니다.');
  END IF;
  IF p_client_local_date IS NOT NULL THEN
    PERFORM workout._check_local_date(p_client_local_date);
  END IF;
  PERFORM workout._require_step_open(d.id, p_step);
  PERFORM workout._touch_day(d.id);

  INSERT INTO workout.user_step_progress AS t (user_id, day_id, step, state, active_sec)
  VALUES (v_uid, d.id, p_step, CASE WHEN p_step = 'final_test' THEN '{}'::jsonb ELSE v_state END, v_delta)
  ON CONFLICT (user_id, day_id, step) DO UPDATE SET
    state = CASE WHEN p_step = 'final_test' THEN t.state ELSE EXCLUDED.state END,
    active_sec = t.active_sec + EXCLUDED.active_sec,
    updated_at = now()
  RETURNING * INTO v_sp;

  UPDATE workout.user_day_progress p SET total_active_sec = p.total_active_sec + v_delta
    WHERE p.user_id = v_uid AND p.day_id = d.id;

  -- S1 떠올림 체크 → self_mark (PRD 2.8)
  IF p_step = 'word_sound' THEN
    INSERT INTO workout.user_lexeme_state AS s (user_id, lexeme_id, self_mark)
    SELECT v_uid, dl.lexeme_id,
           CASE WHEN (v_sp.state #> ARRAY['cards', dl.lexeme_id::text, 'recalled']) = 'true'::jsonb
                THEN 'known' ELSE 'unknown' END
    FROM workout.day_lexemes dl
    WHERE dl.day_id = d.id
      AND jsonb_typeof(v_sp.state #> ARRAY['cards', dl.lexeme_id::text, 'recalled']) = 'boolean'
    ON CONFLICT (user_id, lexeme_id) DO UPDATE SET self_mark = EXCLUDED.self_mark, updated_at = now();
  END IF;

  v_unmet := workout._step_unmet(d.id, p_step, v_sp.state);
  IF v_sp.completed_at IS NULL AND cardinality(v_unmet) = 0 THEN
    UPDATE workout.user_step_progress t SET completed_at = now()
      WHERE t.user_id = v_uid AND t.day_id = d.id AND t.step = p_step
      RETURNING t.completed_at INTO v_sp.completed_at;
  END IF;

  RETURN QUERY SELECT p_step, v_sp.completed_at IS NOT NULL, v_sp.completed_at, v_sp.state,
    v_sp.active_sec, CASE WHEN v_sp.completed_at IS NOT NULL THEN '{}'::text[] ELSE v_unmet END;
END;
$$;

CREATE FUNCTION workout.log_speaking(
  p_id uuid, p_day_code text, p_step text, p_ref_type text, p_ref_id uuid, p_meta jsonb,
  p_duration_ms int, p_self_rating text, p_self_scores jsonb, p_text_en text,
  p_recorded_at timestamptz)
RETURNS TABLE (id uuid, created boolean)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
#variable_conflict use_column
DECLARE
  v_uid uuid := core.require_uid();
  d workout.days := workout._open_day(p_day_code);
  v_context text;
  v_step text := p_step;
  v_old workout.user_speaking_logs;
  v_created boolean;
BEGIN
  IF p_id IS NULL THEN
    PERFORM core.raise_error('INVALID_INPUT', '녹음 id가 필요합니다.');
  END IF;
  IF d.type = 'study' THEN
    IF workout.step_no(v_step) IS NULL OR v_step = 'final_test' THEN
      PERFORM core.raise_error('INVALID_INPUT', '학습일 녹음에는 step이 필요합니다.');
    END IF;
    PERFORM workout._require_step_open(d.id, v_step);
    v_context := 'step';
  ELSIF d.type = 'weekly_check' THEN
    v_context := 'weekly_check';
    v_step := NULL;
  ELSE
    v_context := 'assessment';
    v_step := NULL;
  END IF;
  IF p_ref_type IS NOT NULL
     AND p_ref_type NOT IN ('lexeme','pattern','segment','dialogue','dialogue_role','question','none') THEN
    PERFORM core.raise_error('INVALID_INPUT', 'ref_type 값이 올바르지 않습니다.');
  END IF;
  IF p_self_rating IS NOT NULL
     AND p_self_rating NOT IN ('smooth','some_stops','many_stops','success','partial','fail') THEN
    PERFORM core.raise_error('INVALID_INPUT', 'self_rating 값이 올바르지 않습니다.');
  END IF;
  IF p_duration_ms IS NULL OR p_duration_ms NOT BETWEEN 1 AND 600000 THEN
    PERFORM core.raise_error('INVALID_INPUT', '녹음 길이는 1ms–10분입니다.');
  END IF;
  IF (p_meta IS NOT NULL AND jsonb_typeof(p_meta) <> 'object')
     OR (p_self_scores IS NOT NULL AND jsonb_typeof(p_self_scores) <> 'object')
     OR length(coalesce(p_meta::text, '') || coalesce(p_self_scores::text, '')) > 4000
     OR length(coalesce(p_text_en, '')) > 2000 THEN
    PERFORM core.raise_error('INVALID_INPUT', 'meta/self_scores/text_en 값이 올바르지 않습니다.');
  END IF;

  SELECT * INTO v_old FROM workout.user_speaking_logs l WHERE l.id = p_id FOR UPDATE;
  IF FOUND THEN
    IF v_old.user_id <> v_uid OR v_old.day_id IS DISTINCT FROM d.id THEN
      PERFORM core.raise_error('ID_CONFLICT', '이미 다른 곳에 쓰인 녹음 id입니다.');
    END IF;
    UPDATE workout.user_speaking_logs l SET
      self_rating = coalesce(p_self_rating, l.self_rating),
      self_scores = coalesce(p_self_scores, l.self_scores),
      text_en = coalesce(p_text_en, l.text_en),
      meta = coalesce(p_meta, l.meta)
    WHERE l.id = p_id;
    v_created := false;
  ELSE
    INSERT INTO workout.user_speaking_logs
      (id, user_id, day_id, week_id, context, step, ref_type, ref_id, meta, duration_ms,
       self_rating, self_scores, text_en, recorded_at)
    VALUES (p_id, v_uid, d.id, d.week_id, v_context, v_step, p_ref_type, p_ref_id, p_meta,
            p_duration_ms, p_self_rating, p_self_scores, p_text_en, coalesce(p_recorded_at, now()));
    v_created := true;
  END IF;

  PERFORM workout._touch_day(d.id);
  IF v_context = 'step' THEN
    PERFORM workout._refresh_step(d.id, v_step);
  END IF;
  RETURN QUERY SELECT p_id, v_created;
END;
$$;

CREATE FUNCTION workout.save_recall(p_day_code text, p_items jsonb)
RETURNS int
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_uid uuid := core.require_uid();
  d workout.days := workout._open_day(p_day_code);
  e jsonb;
  v_step text;
  v_ref uuid;
  v_set int;
  v_result text;
  v_ok boolean;
  n int := 0;
BEGIN
  IF d.type <> 'study' THEN
    PERFORM core.raise_error('NOT_STUDY_DAY', '학습일이 아닙니다.');
  END IF;
  IF jsonb_typeof(p_items) IS DISTINCT FROM 'array' OR jsonb_array_length(p_items) > 300 THEN
    PERFORM core.raise_error('INVALID_INPUT', 'items는 300개 이하 배열이어야 합니다.');
  END IF;

  FOR e IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    v_step := e ->> 'step';
    v_ref := workout._uuid(e ->> 'ref_id');
    v_set := CASE WHEN jsonb_typeof(e -> 'set_no') = 'number' THEN (e ->> 'set_no')::numeric::int
                  WHEN e -> 'set_no' IS NULL THEN 1 END;
    v_result := e ->> 'result';
    IF v_step NOT IN ('example_speak','dialogue_mimmem','word_sets','ted_recall') OR v_step IS NULL
       OR v_ref IS NULL OR v_set IS NULL OR v_set NOT BETWEEN 1 AND 3
       OR v_result IS NULL OR v_result NOT IN ('correct','close','wrong') THEN
      PERFORM core.raise_error('INVALID_INPUT', '회상 결과 형식이 올바르지 않습니다.');
    END IF;
    v_ok := CASE v_step
      WHEN 'dialogue_mimmem' THEN EXISTS (SELECT 1 FROM workout.day_dialogue_lines x
                                          WHERE x.day_id = d.id AND x.dialogue_line_id = v_ref)
      WHEN 'ted_recall' THEN EXISTS (SELECT 1 FROM workout.day_segments x
                                     WHERE x.day_id = d.id AND x.ted_segment_id = v_ref)
      ELSE EXISTS (SELECT 1 FROM workout.day_lexemes x WHERE x.day_id = d.id AND x.lexeme_id = v_ref)
    END;
    IF NOT v_ok THEN
      PERFORM core.raise_error('INVALID_INPUT', '오늘 콘텐츠가 아닌 ref_id입니다.');
    END IF;
    PERFORM workout._require_step_open(d.id, v_step);

    INSERT INTO workout.user_recall_results AS r (user_id, day_id, step, ref_id, set_no, result)
    VALUES (v_uid, d.id, v_step, v_ref, v_set, v_result)
    ON CONFLICT (user_id, day_id, step, ref_id, set_no)
      DO UPDATE SET result = EXCLUDED.result, updated_at = now();

    IF v_step = 'word_sets' THEN
      INSERT INTO workout.user_lexeme_state AS s (user_id, lexeme_id, self_mark)
      VALUES (v_uid, v_ref, CASE WHEN v_result = 'correct' THEN 'known' ELSE 'unknown' END)
      ON CONFLICT (user_id, lexeme_id) DO UPDATE SET self_mark = EXCLUDED.self_mark, updated_at = now();
    END IF;
    n := n + 1;
  END LOOP;

  PERFORM workout._touch_day(d.id);
  FOR v_step IN SELECT DISTINCT x ->> 'step' FROM jsonb_array_elements(p_items) x LOOP
    PERFORM workout._refresh_step(d.id, v_step);
  END LOOP;
  RETURN n;
END;
$$;

CREATE FUNCTION workout.save_journal(
  p_day_code text, p_body_en text, p_unknown_notes text, p_ted_notes text)
RETURNS TABLE (sentence_count int, used_lexeme_ids uuid[])
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
#variable_conflict use_column
DECLARE
  v_uid uuid := core.require_uid();
  d workout.days := workout._open_day(p_day_code);
  v_count int;
  v_used uuid[];
BEGIN
  IF d.type <> 'study' THEN
    PERFORM core.raise_error('NOT_STUDY_DAY', '학습일이 아닙니다.');
  END IF;
  PERFORM workout._require_step_open(d.id, 'writing');
  IF p_body_en IS NULL OR length(p_body_en) > 5000
     OR length(coalesce(p_unknown_notes, '')) > 2000 OR length(coalesce(p_ted_notes, '')) > 2000 THEN
    PERFORM core.raise_error('INVALID_INPUT', '글이 너무 깁니다.');
  END IF;
  v_count := workout._sentence_count(p_body_en);
  v_used := workout._used_lexemes(d.id, p_body_en);

  INSERT INTO workout.journal_entries AS j
    (user_id, day_id, body_en, unknown_notes, ted_notes, sentence_count, used_lexeme_ids)
  VALUES (v_uid, d.id, p_body_en, p_unknown_notes, p_ted_notes, v_count, v_used)
  ON CONFLICT (user_id, day_id) DO UPDATE SET
    body_en = EXCLUDED.body_en, unknown_notes = EXCLUDED.unknown_notes,
    ted_notes = EXCLUDED.ted_notes, sentence_count = EXCLUDED.sentence_count,
    used_lexeme_ids = EXCLUDED.used_lexeme_ids, updated_at = now();

  PERFORM workout._touch_day(d.id);
  PERFORM workout._refresh_step(d.id, 'writing');
  RETURN QUERY SELECT v_count, v_used;
END;
$$;

CREATE FUNCTION workout.complete_day(p_day_code text, p_client_local_date date)
RETURNS TABLE (day_code text, completed_at timestamptz, completed_local_date date,
               newly_completed boolean)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
#variable_conflict use_column
DECLARE
  v_uid uuid := core.require_uid();
  d workout.days := workout._open_day(p_day_code);
  v_p workout.user_day_progress;
  n int;
BEGIN
  IF d.type <> 'study' THEN
    PERFORM core.raise_error('NOT_STUDY_DAY', '학습일이 아닙니다. 주간 점검은 weekly-check로 완료합니다.');
  END IF;
  PERFORM workout._touch_day(d.id);
  SELECT * INTO v_p FROM workout.user_day_progress p
    WHERE p.user_id = v_uid AND p.day_id = d.id FOR UPDATE;
  IF v_p.completed_at IS NOT NULL THEN
    RETURN QUERY SELECT d.code, v_p.completed_at, v_p.completed_local_date, false;
    RETURN;
  END IF;
  PERFORM workout._check_local_date(p_client_local_date);
  SELECT count(*) INTO n FROM workout.user_step_progress sp
    WHERE sp.user_id = v_uid AND sp.day_id = d.id AND sp.completed_at IS NOT NULL;
  IF n < 14 THEN
    PERFORM core.raise_error('STEP_INCOMPLETE', '14스텝을 모두 끝내야 완료할 수 있습니다.');
  END IF;
  UPDATE workout.user_day_progress p
    SET completed_at = now(), completed_local_date = p_client_local_date
    WHERE p.user_id = v_uid AND p.day_id = d.id
    RETURNING * INTO v_p;
  RETURN QUERY SELECT d.code, v_p.completed_at, v_p.completed_local_date, true;
END;
$$;

CREATE FUNCTION workout.mark_lexeme(p_lexeme_id uuid, p_mark text)
RETURNS TABLE (lexeme_id uuid, self_mark text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
#variable_conflict use_column
DECLARE
  v_uid uuid := core.require_uid();
BEGIN
  IF p_mark IS NULL OR p_mark NOT IN ('known','unknown') THEN
    PERFORM core.raise_error('INVALID_INPUT', 'mark는 known 또는 unknown입니다.');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM workout.lexemes l WHERE l.id = p_lexeme_id) THEN
    PERFORM core.raise_error('NOT_FOUND', '없는 단어입니다.');
  END IF;
  INSERT INTO workout.user_lexeme_state AS s (user_id, lexeme_id, self_mark)
  VALUES (v_uid, p_lexeme_id, p_mark)
  ON CONFLICT (user_id, lexeme_id) DO UPDATE SET self_mark = EXCLUDED.self_mark, updated_at = now();
  RETURN QUERY SELECT p_lexeme_id, p_mark;
END;
$$;
"""

QUIZ = r"""
-- ── 퀴즈 출제·채점 (PRD 6.3, 2.8) ────────────────────────────────

-- 문항 저장: 보기를 섞고 정답 위치(correct_index)를 기록한다.
CREATE FUNCTION workout._insert_item(
  p_session uuid, p_seq int, p_item_type text, p_ref uuid, p_qtype text, p_prompt text,
  p_prompt_ko text, p_audio text, p_correct text, p_distractors text[])
RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_choices text[];
BEGIN
  SELECT array_agg(c ORDER BY random()) INTO v_choices
  FROM unnest(array_prepend(p_correct, coalesce(p_distractors[1:3], '{}'))) c;
  INSERT INTO workout.quiz_items
    (quiz_session_id, user_id, seq, item_type, ref_id, qtype, prompt, prompt_ko, audio_text,
     choices, correct_index)
  VALUES (p_session, auth.uid(), p_seq, p_item_type, p_ref, p_qtype, p_prompt, p_prompt_ko, p_audio,
          v_choices, array_position(v_choices, p_correct) - 1);
END;
$$;

-- 단어 문항: meaning(영어 → 뜻) / listen(듣고 단어) / cloze(대표 예문 빈칸, 못 만들면 meaning)
CREATE FUNCTION workout._lexeme_item(p_session uuid, p_seq int, p_lexeme_id uuid, p_qtype text)
RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  l workout.lexemes;
  v_q text := p_qtype;
  v_en text;
  v_ko text;
  v_blank text;
  v_d text[];
BEGIN
  SELECT * INTO l FROM workout.lexemes x WHERE x.id = p_lexeme_id;
  IF v_q = 'cloze' THEN
    SELECT e.sentence_en, e.sentence_ko INTO v_en, v_ko
      FROM workout.lexeme_examples e WHERE e.lexeme_id = l.id AND e.is_primary;
    v_blank := regexp_replace(coalesce(v_en, ''), workout._lexeme_regex(l.text), '____', 'i');
    IF v_en IS NULL OR v_blank = v_en THEN
      v_q := 'meaning';
    END IF;
  END IF;

  IF v_q = 'meaning' THEN
    SELECT array_agg(t.m) INTO v_d FROM (
      SELECT x.meaning_ko AS m FROM workout.lexemes x
      WHERE x.id <> l.id AND x.meaning_ko <> l.meaning_ko
      GROUP BY x.meaning_ko
      ORDER BY bool_or(x.kind = l.kind) DESC, random() LIMIT 3) t;
    PERFORM workout._insert_item(p_session, p_seq, 'lexeme', l.id, 'meaning', l.text, NULL, NULL,
                                 l.meaning_ko, v_d);
  ELSE
    SELECT array_agg(t.m) INTO v_d FROM (
      SELECT min(x.text) AS m FROM workout.lexemes x
      WHERE x.id <> l.id AND lower(x.text) <> lower(l.text)
      GROUP BY lower(x.text)
      ORDER BY bool_or(x.kind = l.kind) DESC, random() LIMIT 3) t;
    IF v_q = 'listen' THEN
      PERFORM workout._insert_item(p_session, p_seq, 'lexeme', l.id, 'listen',
                                   '들리는 단어를 고르세요', NULL, l.text, l.text, v_d);
    ELSE
      PERFORM workout._insert_item(p_session, p_seq, 'lexeme', l.id, 'cloze', v_blank, v_ko, NULL,
                                   l.text, v_d);
    END IF;
  END IF;
END;
$$;

-- 패턴 오답 보기: 조동사·시제 바꾸기, 어순 바꾸기 + 다른 변환형(p_extra)
CREATE FUNCTION workout._pattern_distractors(p_correct text, p_extra text[]) RETURNS text[]
LANGUAGE plpgsql IMMUTABLE SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_words text[] := regexp_split_to_array(btrim(p_correct), '\s+');
  v_tmp text[];
  v_core text;
  v_rep text;
  v_c1 text;
  v_c2 text;
  w1 text;
  w2 text;
  i int;
BEGIN
  FOR i IN 1..coalesce(cardinality(v_words), 0) LOOP
    v_core := lower(regexp_replace(v_words[i], '[^A-Za-z'']', '', 'g'));
    v_rep := CASE v_core
      WHEN 'do' THEN 'did' WHEN 'does' THEN 'did' WHEN 'did' THEN 'does'
      WHEN 'is' THEN 'was' WHEN 'are' THEN 'were' WHEN 'am' THEN 'was'
      WHEN 'was' THEN 'is' WHEN 'were' THEN 'are'
      WHEN 'can' THEN 'could' WHEN 'could' THEN 'can' WHEN 'will' THEN 'would'
      WHEN 'would' THEN 'will' WHEN 'have' THEN 'had' WHEN 'has' THEN 'had'
      WHEN 'don''t' THEN 'didn''t' WHEN 'doesn''t' THEN 'didn''t' WHEN 'didn''t' THEN 'don''t'
      WHEN 'isn''t' THEN 'wasn''t' WHEN 'aren''t' THEN 'weren''t' WHEN 'can''t' THEN 'couldn''t'
      WHEN 'won''t' THEN 'wouldn''t' WHEN 'wasn''t' THEN 'isn''t'
      ELSE NULL END;
    IF v_rep IS NOT NULL THEN
      IF v_words[i] ~ '^[A-Z]' THEN
        v_rep := upper(left(v_rep, 1)) || substr(v_rep, 2);
      END IF;
      v_tmp := v_words;
      v_tmp[i] := regexp_replace(v_words[i], '[A-Za-z'']+', v_rep);
      v_c1 := array_to_string(v_tmp, ' ');
      EXIT;
    END IF;
  END LOOP;

  IF coalesce(cardinality(v_words), 0) >= 3 THEN
    v_tmp := v_words;
    w1 := v_words[1];
    w2 := v_words[2];
    v_tmp[1] := upper(left(w2, 1)) || substr(w2, 2);
    v_tmp[2] := CASE WHEN w1 ~ '^I(\M|'')' THEN w1 ELSE lower(left(w1, 1)) || substr(w1, 2) END;
    v_c2 := array_to_string(v_tmp, ' ');
  END IF;

  RETURN ARRAY(
    SELECT DISTINCT ON (lower(btrim(c))) btrim(c)
    FROM unnest(ARRAY[v_c1, v_c2] || coalesce(p_extra, '{}')) WITH ORDINALITY AS u(c, o)
    WHERE c IS NOT NULL AND btrim(c) <> '' AND lower(btrim(c)) <> lower(btrim(p_correct))
    ORDER BY lower(btrim(c)), o);
END;
$$;

CREATE FUNCTION workout._pattern_item(p_session uuid, p_seq int, p_pattern_id uuid) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  p workout.patterns;
  v_question boolean := random() < 0.5;
  v_correct text;
  v_d text[];
BEGIN
  SELECT * INTO p FROM workout.patterns x WHERE x.id = p_pattern_id;
  v_correct := CASE WHEN v_question THEN p.question_en ELSE p.negative_en END;
  v_d := workout._pattern_distractors(v_correct,
           ARRAY[CASE WHEN v_question THEN p.negative_en ELSE p.question_en END, p.model_en]);
  IF cardinality(v_d) < 3 THEN
    v_d := v_d || ARRAY(
      SELECT t.c FROM (
        SELECT DISTINCT CASE WHEN v_question THEN x.question_en ELSE x.negative_en END AS c
        FROM workout.patterns x WHERE x.id <> p.id) t
      WHERE lower(t.c) <> lower(v_correct) AND NOT (t.c = ANY (v_d))
      ORDER BY random() LIMIT 3 - cardinality(v_d));
  END IF;
  PERFORM workout._insert_item(p_session, p_seq, 'pattern', p.id,
    CASE WHEN v_question THEN 'pattern_question' ELSE 'pattern_negative' END,
    p.model_en, CASE WHEN v_question THEN '알맞은 의문문을 고르세요' ELSE '알맞은 부정문을 고르세요' END,
    NULL, v_correct, v_d);
END;
$$;

-- TED 문항: 구간을 듣고 한국어 의미 고르기. 오답 = 다른 문장의 hint_ko(오늘 문장 우선)
CREATE FUNCTION workout._ted_item(p_session uuid, p_seq int, p_segment_id uuid, p_day_id uuid)
RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_hint text;
  v_d text[];
BEGIN
  SELECT s.hint_ko INTO v_hint FROM workout.ted_segments s WHERE s.id = p_segment_id;
  SELECT array_agg(t.h) INTO v_d FROM (
    SELECT s.hint_ko AS h FROM workout.ted_segments s
    WHERE s.id <> p_segment_id AND s.hint_ko <> v_hint
    GROUP BY s.hint_ko
    ORDER BY bool_or(s.id IN (SELECT ds.ted_segment_id FROM workout.day_segments ds
                              WHERE ds.day_id = p_day_id)) DESC, random()
    LIMIT 3) t;
  PERFORM workout._insert_item(p_session, p_seq, 'segment', p_segment_id, 'ted_meaning',
                               '구간을 듣고 알맞은 뜻을 고르세요', NULL, NULL, v_hint, v_d);
END;
$$;

-- 대화 응답 문항: 앞의 A 줄을 듣고 알맞은 B 줄 고르기. 오답 = dialogue_distractors
CREATE FUNCTION workout._dialogue_item(p_session uuid, p_seq int, p_line_id uuid) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  l workout.dialogue_lines;
  v_prev text;
  v_d text[];
BEGIN
  SELECT * INTO l FROM workout.dialogue_lines x WHERE x.id = p_line_id;
  SELECT x.text_en INTO v_prev FROM workout.dialogue_lines x
    WHERE x.dialogue_id = l.dialogue_id AND x.seq = l.seq - 1;
  v_d := ARRAY(SELECT dd.text_en FROM workout.dialogue_distractors dd
               WHERE dd.dialogue_line_id = l.id AND lower(dd.text_en) <> lower(l.text_en)
               ORDER BY dd.sort);
  IF cardinality(v_d) < 3 THEN
    v_d := v_d || ARRAY(
      SELECT x.text_en FROM workout.dialogue_lines x
      WHERE x.dialogue_id = l.dialogue_id AND x.id <> l.id AND x.speaker = 'B'
        AND lower(x.text_en) <> lower(l.text_en) AND NOT (x.text_en = ANY (v_d))
      ORDER BY random() LIMIT 3 - cardinality(v_d));
  END IF;
  PERFORM workout._insert_item(p_session, p_seq, 'dialogue_line', l.id, 'dialogue_response',
                               '상대의 말을 듣고 알맞은 대답을 고르세요', NULL, v_prev, l.text_en, v_d);
END;
$$;

-- S14 종합 테스트 출제 (PRD 6.3): 단어마다 1(meaning/listen/cloze 순환) + 패턴마다 1 + TED 3 + 대화 응답 3
CREATE FUNCTION workout.create_final_test(p_day_code text) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_uid uuid := core.require_uid();
  d workout.days := workout._open_day(p_day_code);
  v_q uuid;
  v_seq int := 0;
  r record;
BEGIN
  IF d.type <> 'study' THEN
    PERFORM core.raise_error('NOT_STUDY_DAY', '학습일이 아닙니다.');
  END IF;
  PERFORM workout._require_step_open(d.id, 'final_test');
  PERFORM workout._touch_day(d.id);

  INSERT INTO workout.quiz_sessions (user_id, kind, day_id, week_id)
  VALUES (v_uid, 'daily_final', d.id, d.week_id) RETURNING id INTO v_q;

  FOR r IN SELECT dl.lexeme_id, row_number() OVER (ORDER BY dl.sort) AS rn
           FROM workout.day_lexemes dl WHERE dl.day_id = d.id ORDER BY dl.sort LOOP
    v_seq := v_seq + 1;
    PERFORM workout._lexeme_item(v_q, v_seq, r.lexeme_id,
      (ARRAY['meaning','listen','cloze'])[((r.rn - 1) % 3) + 1]);
  END LOOP;
  FOR r IN SELECT dp.pattern_id FROM workout.day_patterns dp
           WHERE dp.day_id = d.id ORDER BY dp.sort LOOP
    v_seq := v_seq + 1;
    PERFORM workout._pattern_item(v_q, v_seq, r.pattern_id);
  END LOOP;
  FOR r IN SELECT ds.ted_segment_id FROM workout.day_segments ds
           WHERE ds.day_id = d.id ORDER BY random() LIMIT 3 LOOP
    v_seq := v_seq + 1;
    PERFORM workout._ted_item(v_q, v_seq, r.ted_segment_id, d.id);
  END LOOP;
  FOR r IN SELECT l.id FROM workout.day_dialogue_lines x
           JOIN workout.dialogue_lines l ON l.id = x.dialogue_line_id
           JOIN workout.dialogue_lines prev
             ON prev.dialogue_id = l.dialogue_id AND prev.seq = l.seq - 1 AND prev.speaker = 'A'
           WHERE x.day_id = d.id AND l.speaker = 'B'
           ORDER BY random() LIMIT 3 LOOP
    v_seq := v_seq + 1;
    PERFORM workout._dialogue_item(v_q, v_seq, r.id);
  END LOOP;

  UPDATE workout.quiz_sessions q SET total = v_seq WHERE q.id = v_q;
  RETURN v_q;
END;
$$;

-- 복습 퀴즈: srs = 오늘 복습할 단어(최대 20) / weekly = 그 주 단어 전체
CREATE FUNCTION workout.create_quiz(p_kind text, p_week_no int) RETURNS uuid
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

CREATE FUNCTION workout.answer_quiz(p_quiz_id uuid, p_item_id uuid, p_chosen_index int)
RETURNS TABLE (item_id uuid, is_correct boolean, correct_index int, box_before int, box_after int)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
#variable_conflict use_column
DECLARE
  v_uid uuid := core.require_uid();
  v_s workout.quiz_sessions;
  v_i workout.quiz_items;
  v_a workout.quiz_answers;
  v_ok boolean;
  v_before int;
  v_after int;
BEGIN
  SELECT * INTO v_s FROM workout.quiz_sessions q WHERE q.id = p_quiz_id AND q.user_id = v_uid FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM core.raise_error('NOT_FOUND', '없는 퀴즈입니다.');
  END IF;
  SELECT * INTO v_i FROM workout.quiz_items i WHERE i.id = p_item_id AND i.quiz_session_id = p_quiz_id;
  IF NOT FOUND THEN
    PERFORM core.raise_error('NOT_FOUND', '없는 문항입니다.');
  END IF;
  SELECT * INTO v_a FROM workout.quiz_answers a WHERE a.quiz_item_id = p_item_id;
  IF FOUND THEN
    RETURN QUERY SELECT v_i.id, v_a.is_correct, v_i.correct_index::int, v_a.box_before::int,
                        v_a.box_after::int;
    RETURN;
  END IF;
  IF v_s.finished_at IS NOT NULL THEN
    PERFORM core.raise_error('QUIZ_FINISHED', '이미 끝낸 퀴즈입니다.');
  END IF;
  IF p_chosen_index IS NULL OR p_chosen_index < 0 OR p_chosen_index >= cardinality(v_i.choices) THEN
    PERFORM core.raise_error('INVALID_INPUT', '보기 번호가 올바르지 않습니다.');
  END IF;
  v_ok := p_chosen_index = v_i.correct_index;
  IF v_s.kind IN ('srs','weekly') AND v_i.item_type = 'lexeme' THEN
    SELECT lr.box_before, lr.box_after INTO v_before, v_after
      FROM workout._leitner_review(v_i.ref_id, v_ok) lr;
  END IF;
  INSERT INTO workout.quiz_answers
    (quiz_session_id, quiz_item_id, user_id, chosen_index, is_correct, box_before, box_after)
  VALUES (p_quiz_id, p_item_id, v_uid, p_chosen_index, v_ok, v_before, v_after);
  RETURN QUERY SELECT v_i.id, v_ok, v_i.correct_index::int, v_before, v_after;
END;
$$;

CREATE FUNCTION workout.finish_quiz(p_quiz_id uuid)
RETURNS TABLE (total int, correct int, score int, passed boolean)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
#variable_conflict use_column
DECLARE
  v_uid uuid := core.require_uid();
  v_s workout.quiz_sessions;
  v_total int;
  v_correct int;
  v_score int;
  v_passed boolean;
  v_first boolean;
  v_att int;
  v_best int;
  v_any boolean;
BEGIN
  SELECT * INTO v_s FROM workout.quiz_sessions q WHERE q.id = p_quiz_id AND q.user_id = v_uid FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM core.raise_error('NOT_FOUND', '없는 퀴즈입니다.');
  END IF;
  IF v_s.finished_at IS NOT NULL THEN
    RETURN QUERY SELECT v_s.total, v_s.correct, v_s.score::int, v_s.passed;
    RETURN;
  END IF;

  SELECT count(*) INTO v_total FROM workout.quiz_items i WHERE i.quiz_session_id = p_quiz_id;
  SELECT count(*) INTO v_correct FROM workout.quiz_answers a
    WHERE a.quiz_session_id = p_quiz_id AND a.is_correct;
  v_score := CASE WHEN v_total = 0 THEN 0 ELSE round(100.0 * v_correct / v_total)::int END;
  v_passed := v_score >= 80;
  v_first := v_s.kind = 'daily_final' AND NOT EXISTS (
    SELECT 1 FROM workout.quiz_sessions q
    WHERE q.user_id = v_uid AND q.day_id = v_s.day_id AND q.kind = 'daily_final'
      AND q.finished_at IS NOT NULL);

  UPDATE workout.quiz_sessions q SET finished_at = now(), total = v_total, correct = v_correct,
    score = v_score, passed = v_passed WHERE q.id = p_quiz_id;

  IF v_s.kind = 'daily_final' THEN
    SELECT count(*), max(q.score), bool_or(q.passed) INTO v_att, v_best, v_any
      FROM workout.quiz_sessions q
      WHERE q.user_id = v_uid AND q.day_id = v_s.day_id AND q.kind = 'daily_final'
        AND q.finished_at IS NOT NULL;
    INSERT INTO workout.user_step_progress AS t (user_id, day_id, step, state, completed_at)
    VALUES (v_uid, v_s.day_id, 'final_test',
            jsonb_build_object('attempts', v_att, 'best_score', v_best, 'passed', v_any), now())
    ON CONFLICT (user_id, day_id, step) DO UPDATE SET
      state = EXCLUDED.state, completed_at = coalesce(t.completed_at, now()), updated_at = now();
    PERFORM workout._touch_day(v_s.day_id);
    UPDATE workout.user_day_progress p SET best_test_score = v_best, test_passed = v_any
      WHERE p.user_id = v_uid AND p.day_id = v_s.day_id;
    IF v_first THEN
      PERFORM workout._leitner_initial(v_s.day_id, p_quiz_id);
    END IF;
  END IF;

  RETURN QUERY SELECT v_total, v_correct, v_score, v_passed;
END;
$$;

-- 주간 말하기 점검 (PRD 2.9): 4단계 조건 확인 후 저장 + Day 6 완료(스트릭)
CREATE FUNCTION workout.save_weekly_check(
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

READS = r"""
-- ── 읽기 함수 (SECURITY INVOKER: API 계정 권한 + RLS 그대로) ─────────

CREATE FUNCTION workout.get_day(p_code text, p_preview boolean DEFAULT false) RETURNS jsonb
LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_uid uuid := core.require_uid();
  d record;
  v_status text;
  v_full boolean;
  v_prog workout.user_day_progress;
  v_completion boolean;
  j_lex jsonb;
  j_pat jsonb;
  j_dlg jsonb;
  j_ted jsonb;
  j_prompts jsonb;
  j_steps jsonb := '[]';
  j_journal jsonb;
  j_recall jsonb := '[]';
  j_logs jsonb := '[]';
BEGIN
  SELECT x.id, x.code, x.week_id, x.day_no, x.type, x.is_ready, w.week_no, w.unit_title,
         w.situation_ko, ph.code AS phase_code, ph.subtitle_default
  INTO d
  FROM workout.days x JOIN workout.weeks w ON w.id = x.week_id
  JOIN workout.phases ph ON ph.id = w.phase_id
  WHERE x.code = p_code;
  IF NOT FOUND THEN
    PERFORM core.raise_error('NOT_FOUND', '없는 Day입니다.');
  END IF;
  v_status := workout.day_status(d.id, workout.current_day_id());
  v_full := v_status = 'done' OR (v_status = 'current' AND d.is_ready);
  IF NOT v_full AND NOT coalesce(p_preview, false) THEN
    IF v_status = 'current' THEN
      PERFORM core.raise_error('NOT_READY', '준비 중인 Day입니다.');
    END IF;
    PERFORM core.raise_error('DAY_LOCKED', '아직 열리지 않은 Day입니다.');
  END IF;
  SELECT * INTO v_prog FROM workout.user_day_progress p WHERE p.user_id = v_uid AND p.day_id = d.id;
  v_completion := d.type = 'study' AND NOT EXISTS (
    SELECT 1 FROM workout.day_dialogue_lines x WHERE x.day_id = d.id AND x.is_new);

  SELECT coalesce(jsonb_agg(jsonb_build_object(
      'id', l.id, 'code', l.code, 'kind', l.kind, 'text', l.text, 'ipa', l.ipa, 'pos', l.pos,
      'meaning_ko', l.meaning_ko, 'is_new', dl.is_new,
      'example', CASE WHEN e.id IS NULL THEN NULL
                      ELSE jsonb_build_object('en', e.sentence_en, 'ko', e.sentence_ko) END,
      'self_mark', s.self_mark, 'box', s.box) ORDER BY dl.sort), '[]')
  INTO j_lex
  FROM workout.day_lexemes dl JOIN workout.lexemes l ON l.id = dl.lexeme_id
  LEFT JOIN workout.lexeme_examples e ON e.lexeme_id = l.id AND e.is_primary
  LEFT JOIN workout.user_lexeme_state s ON s.lexeme_id = l.id AND s.user_id = v_uid
  WHERE dl.day_id = d.id;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
      'id', p.id, 'code', p.code, 'template_en', p.template_en, 'meaning_ko', p.meaning_ko,
      'structure_note_ko', p.structure_note_ko, 'model_en', p.model_en, 'model_ko', p.model_ko,
      'question_en', p.question_en, 'question_ko', p.question_ko,
      'negative_en', p.negative_en, 'negative_ko', p.negative_ko,
      'source_line', CASE WHEN sl.id IS NULL THEN NULL ELSE jsonb_build_object(
          'id', sl.id, 'seq', sl.seq, 'speaker', sl.speaker, 'text_en', sl.text_en,
          'text_ko', sl.text_ko) END,
      'cues', (SELECT coalesce(jsonb_agg(jsonb_build_object(
                  'id', c.id, 'cue_en', c.cue_en, 'answer_en', c.answer_en,
                  'answer_ko', c.answer_ko, 'lexeme_id', c.lexeme_id)
                ORDER BY coalesce(c.lexeme_id IN (SELECT dl2.lexeme_id FROM workout.day_lexemes dl2
                                                  WHERE dl2.day_id = d.id), false) DESC, c.sort), '[]')
               FROM workout.pattern_cues c WHERE c.pattern_id = p.id)
    ) ORDER BY dp.sort), '[]')
  INTO j_pat
  FROM workout.day_patterns dp JOIN workout.patterns p ON p.id = dp.pattern_id
  LEFT JOIN workout.dialogue_lines sl ON sl.id = p.source_line_id
  WHERE dp.day_id = d.id;

  IF v_full THEN
    SELECT jsonb_build_object(
        'id', g.id, 'title', g.title, 'situation_ko', g.situation_ko,
        'role_a_name', g.role_a_name, 'role_a_desc_ko', g.role_a_desc_ko,
        'role_b_name', g.role_b_name, 'role_b_desc_ko', g.role_b_desc_ko,
        'total_lines', (SELECT count(*) FROM workout.dialogue_lines z WHERE z.dialogue_id = g.id),
        'lines', coalesce((SELECT jsonb_agg(jsonb_build_object(
            'id', l.id, 'seq', l.seq, 'speaker', l.speaker, 'text_en', l.text_en,
            'text_ko', l.text_ko, 'buildup_chunks', to_jsonb(l.buildup_chunks), 'is_new', x.is_new)
            ORDER BY l.seq)
          FROM workout.day_dialogue_lines x JOIN workout.dialogue_lines l ON l.id = x.dialogue_line_id
          WHERE x.day_id = d.id AND l.dialogue_id = g.id), '[]'))
    INTO j_dlg
    FROM workout.dialogues g WHERE g.week_id = d.week_id;

    SELECT jsonb_build_object(
        'talk', jsonb_build_object('id', t.id, 'code', t.code, 'title', t.title, 'speaker', t.speaker,
                                   'youtube_id', t.youtube_id, 'duration_sec', t.duration_sec,
                                   'level', t.level),
        'listen_start_ms', dt.listen_start_ms, 'listen_end_ms', dt.listen_end_ms,
        'segments', coalesce((SELECT jsonb_agg(jsonb_build_object(
            'id', s.id, 'seq', s.seq, 'start_ms', s.start_ms, 'end_ms', s.end_ms, 'hint_ko', s.hint_ko)
            ORDER BY ds.sort)
          FROM workout.day_segments ds JOIN workout.ted_segments s ON s.id = ds.ted_segment_id
          WHERE ds.day_id = d.id), '[]'))
    INTO j_ted
    FROM workout.day_ted dt JOIN workout.ted_talks t ON t.id = dt.ted_talk_id
    WHERE dt.day_id = d.id;

    SELECT jsonb_build_object(
        'pronunciation_tip_ko', p.pronunciation_tip_ko, 'retell_keywords', to_jsonb(p.retell_keywords),
        'retell_guide_ko', p.retell_guide_ko, 'impromptu_topic_en', p.impromptu_topic_en,
        'impromptu_topic_ko', p.impromptu_topic_ko, 'writing_prompt_ko', p.writing_prompt_ko,
        'writing_prompt_en', p.writing_prompt_en)
    INTO j_prompts
    FROM workout.day_prompts p WHERE p.day_id = d.id;

    IF d.type = 'study' THEN
      SELECT jsonb_agg(jsonb_build_object(
          'step', st.step, 'no', st.no, 'stage', workout.step_stage(st.no::int),
          'state', coalesce(sp.state, '{}'::jsonb), 'active_sec', coalesce(sp.active_sec, 0),
          'completed_at', sp.completed_at,
          'locked', (SELECT count(*) FROM workout.user_step_progress z
                     WHERE z.user_id = v_uid AND z.day_id = d.id AND z.completed_at IS NOT NULL
                       AND workout.step_no(z.step) < st.no) < st.no - 1)
        ORDER BY st.no)
      INTO j_steps
      FROM unnest(workout.steps()) WITH ORDINALITY AS st(step, no)
      LEFT JOIN workout.user_step_progress sp
        ON sp.user_id = v_uid AND sp.day_id = d.id AND sp.step = st.step;
    END IF;

    SELECT jsonb_build_object('body_en', j.body_en, 'unknown_notes', j.unknown_notes,
        'ted_notes', j.ted_notes, 'sentence_count', j.sentence_count,
        'used_lexeme_ids', to_jsonb(j.used_lexeme_ids), 'updated_at', j.updated_at)
    INTO j_journal
    FROM workout.journal_entries j WHERE j.user_id = v_uid AND j.day_id = d.id;

    SELECT coalesce(jsonb_agg(jsonb_build_object('step', r.step, 'ref_id', r.ref_id,
        'set_no', r.set_no, 'result', r.result) ORDER BY r.step, r.set_no, r.ref_id), '[]')
    INTO j_recall
    FROM workout.user_recall_results r WHERE r.user_id = v_uid AND r.day_id = d.id;

    SELECT coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'step', l.step, 'ref_type', l.ref_type,
        'ref_id', l.ref_id, 'meta', l.meta, 'duration_ms', l.duration_ms,
        'self_rating', l.self_rating, 'recorded_at', l.recorded_at) ORDER BY l.recorded_at, l.id), '[]')
    INTO j_logs
    FROM workout.user_speaking_logs l WHERE l.user_id = v_uid AND l.day_id = d.id;
  END IF;

  RETURN jsonb_build_object(
    'day', jsonb_build_object(
      'id', d.id, 'code', d.code, 'week_no', d.week_no, 'day_no', d.day_no, 'type', d.type,
      'is_ready', d.is_ready, 'status', v_status, 'unit_title', d.unit_title,
      'situation_ko', d.situation_ko, 'phase_code', d.phase_code,
      'subtitle_default', d.subtitle_default, 'completion_mode', v_completion,
      'roleplay_text_mode', CASE WHEN d.day_no <= 2 THEN 'full' WHEN d.day_no <= 4 THEN 'meaning'
                                 ELSE 'off' END,
      'started_at', v_prog.started_at, 'completed_at', v_prog.completed_at, 'preview', NOT v_full),
    'lexemes', j_lex, 'patterns', j_pat, 'dialogue', j_dlg, 'ted', j_ted, 'prompts', j_prompts,
    'steps', coalesce(j_steps, '[]'::jsonb), 'journal', j_journal, 'recall', j_recall,
    'speaking_logs', j_logs);
END;
$$;

CREATE FUNCTION workout.get_home() RETURNS jsonb
LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_uid uuid := core.require_uid();
  v_cur uuid := workout.current_day_id();
  v_today date := workout._today();
  v_monday date;
  v_set workout.user_settings;
  c record;
  v_streak record;
  j_cur jsonb;
  j_checks jsonb;
  j_today jsonb;
  j_ted jsonb;
  j_words jsonb := '[]';
  j_dlg jsonb;
  j_last jsonb;
  v_due int;
BEGIN
  SELECT * INTO v_set FROM workout.user_settings s WHERE s.user_id = v_uid;
  v_monday := v_today - (extract(isodow FROM v_today)::int - 1);
  SELECT jsonb_agg(jsonb_build_object('date', g.dt, 'done', EXISTS (
           SELECT 1 FROM workout.user_day_progress p
           WHERE p.user_id = v_uid AND p.completed_local_date = g.dt)) ORDER BY g.dt)
  INTO j_checks
  FROM (SELECT v_monday + k AS dt FROM generate_series(0, 6) k) g;
  SELECT * INTO v_streak FROM workout.streak();

  IF v_cur IS NOT NULL THEN
    SELECT x.id, x.code, x.week_id, x.day_no, x.type, x.is_ready, w.week_no, w.unit_title,
           w.ted_talk_id, ph.code AS phase_code
    INTO c
    FROM workout.days x JOIN workout.weeks w ON w.id = x.week_id
    JOIN workout.phases ph ON ph.id = w.phase_id WHERE x.id = v_cur;
    j_cur := jsonb_build_object('code', c.code, 'week_no', c.week_no, 'day_no', c.day_no,
      'type', c.type, 'is_ready', c.is_ready, 'unit_title', c.unit_title, 'phase_code', c.phase_code);

    IF c.type = 'study' THEN
      WITH st AS (
        SELECT s.step, s.no, workout.step_stage(s.no::int) AS stage, sp.completed_at
        FROM unnest(workout.steps()) WITH ORDINALITY AS s(step, no)
        LEFT JOIN workout.user_step_progress sp
          ON sp.user_id = v_uid AND sp.day_id = c.id AND sp.step = s.step)
      SELECT jsonb_build_object('day_code', c.code,
        'steps_done', (SELECT count(st.completed_at) FROM st), 'steps_total', 14,
        'next_step', (SELECT st.step FROM st WHERE st.completed_at IS NULL ORDER BY st.no LIMIT 1),
        'stages', (SELECT jsonb_agg(jsonb_build_object('stage', z.stage, 'done', z.done, 'total', z.total)
                                    ORDER BY z.stage)
                   FROM (SELECT st.stage, count(st.completed_at) AS done, count(*) AS total
                         FROM st GROUP BY st.stage) z))
      INTO j_today;
    END IF;

    SELECT jsonb_build_object('title', t.title, 'speaker', t.speaker, 'youtube_id', t.youtube_id)
    INTO j_ted
    FROM workout.ted_talks t
    WHERE t.id = coalesce((SELECT dt.ted_talk_id FROM workout.day_ted dt WHERE dt.day_id = c.id),
                          c.ted_talk_id);

    SELECT coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'text', l.text, 'meaning_ko', l.meaning_ko)
                              ORDER BY dl.sort), '[]')
    INTO j_words
    FROM workout.day_lexemes dl JOIN workout.lexemes l ON l.id = dl.lexeme_id
    WHERE dl.day_id = c.id;

    SELECT jsonb_build_object('week_no', c.week_no,
      'learned_lines', (SELECT count(DISTINCT x.dialogue_line_id)
                        FROM workout.day_dialogue_lines x
                        JOIN workout.days dd ON dd.id = x.day_id
                        JOIN workout.user_day_progress p
                          ON p.day_id = dd.id AND p.user_id = v_uid AND p.completed_at IS NOT NULL
                        WHERE dd.week_id = c.week_id),
      'total_lines', (SELECT count(*) FROM workout.dialogue_lines z WHERE z.dialogue_id = g.id))
    INTO j_dlg
    FROM workout.dialogues g WHERE g.week_id = c.week_id;
  END IF;

  SELECT count(*) INTO v_due FROM workout.user_lexeme_state s
    WHERE s.user_id = v_uid AND s.box IS NOT NULL AND s.next_review_on <= v_today;

  SELECT jsonb_build_object('day_code', x.code, 'score', q.score, 'passed', q.passed)
  INTO j_last
  FROM workout.quiz_sessions q JOIN workout.days x ON x.id = q.day_id
  WHERE q.user_id = v_uid AND q.kind = 'daily_final' AND q.finished_at IS NOT NULL
  ORDER BY q.finished_at DESC LIMIT 1;

  RETURN jsonb_build_object(
    'nickname', v_set.nickname, 'onboarded', v_set.onboarded_at IS NOT NULL,
    'current_day', j_cur, 'week_checks', j_checks,
    'streak', jsonb_build_object('current', v_streak.current_streak, 'longest', v_streak.longest_streak),
    'today', j_today, 'review_due_count', v_due, 'ted', j_ted, 'today_words', j_words,
    'last_test', j_last, 'dialogue', j_dlg);
END;
$$;

-- 주차별 요약 (커리큘럼·주차 상세 공용)
CREATE FUNCTION workout.week_summaries()
RETURNS TABLE (week_id uuid, week_no int, phase_id uuid, n_days int, n_done int, ready boolean,
               status text, progress_pct int)
LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp
AS $$
  WITH cur AS (
    SELECT w.week_no FROM workout.days d JOIN workout.weeks w ON w.id = d.week_id
    WHERE d.id = workout.current_day_id()),
  agg AS (
    SELECT w.id, w.week_no, w.phase_id,
      count(d.id) FILTER (WHERE d.type <> 'rest')::int AS n_days,
      count(p.day_id) FILTER (WHERE d.type <> 'rest' AND p.completed_at IS NOT NULL)::int AS n_done,
      coalesce(bool_or(d.is_ready AND d.type <> 'rest'), false) AS ready
    FROM workout.weeks w
    LEFT JOIN workout.days d ON d.week_id = w.id
    LEFT JOIN workout.user_day_progress p ON p.day_id = d.id AND p.user_id = auth.uid()
    GROUP BY w.id)
  SELECT a.id, a.week_no::int, a.phase_id, a.n_days, a.n_done, a.ready,
    CASE WHEN a.n_days > 0 AND a.n_done = a.n_days THEN 'done'
         WHEN a.week_no = (SELECT cur.week_no FROM cur) THEN 'in_progress'
         ELSE 'locked' END,
    CASE WHEN a.n_days = 0 THEN 0 ELSE (100 * a.n_done / a.n_days) END
  FROM agg a
$$;

CREATE FUNCTION workout.get_curriculum() RETURNS jsonb
LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_uid uuid := core.require_uid();
  v_cur_week int;
  j jsonb;
BEGIN
  SELECT w.week_no INTO v_cur_week FROM workout.days d JOIN workout.weeks w ON w.id = d.week_id
    WHERE d.id = workout.current_day_id();
  WITH ws AS (SELECT * FROM workout.week_summaries())
  SELECT coalesce(jsonb_agg(jsonb_build_object(
      'code', ph.code, 'title', ph.title, 'description', ph.description,
      'target_level', ph.target_level, 'can_do', to_jsonb(ph.can_do),
      'week_from', ph.week_from, 'week_to', ph.week_to,
      'weeks', (SELECT coalesce(jsonb_agg(jsonb_build_object(
                    'week_no', w.week_no, 'unit_title', w.unit_title, 'ted_title', t.title,
                    'status', ws.status, 'progress_pct', ws.progress_pct,
                    'assessment', w.assessment, 'is_ready', ws.ready) ORDER BY w.week_no), '[]')
                FROM workout.weeks w JOIN ws ON ws.week_id = w.id
                LEFT JOIN workout.ted_talks t ON t.id = w.ted_talk_id
                WHERE w.phase_id = ph.id)) ORDER BY ph.week_from, ph.code), '[]')
  INTO j
  FROM workout.phases ph;
  RETURN jsonb_build_object('current_week_no', v_cur_week, 'phases', j);
END;
$$;

CREATE FUNCTION workout.get_week(p_week_no int) RETURNS jsonb
LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_uid uuid := core.require_uid();
  v_cur uuid := workout.current_day_id();
  w record;
  j_days jsonb;
  j_ted jsonb;
  j_dlg jsonb;
  j_check jsonb;
BEGIN
  SELECT x.*, ph.code AS phase_code, ws.status, ws.progress_pct INTO w
  FROM workout.weeks x JOIN workout.phases ph ON ph.id = x.phase_id
  JOIN workout.week_summaries() ws ON ws.week_id = x.id
  WHERE x.week_no = p_week_no;
  IF NOT FOUND THEN
    PERFORM core.raise_error('NOT_FOUND', '없는 주차입니다.');
  END IF;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
      'code', d.code, 'day_no', d.day_no, 'type', d.type,
      'status', workout.day_status(d.id, v_cur), 'is_ready', d.is_ready,
      'steps_done', (SELECT count(*) FROM workout.user_step_progress sp
                     WHERE sp.user_id = v_uid AND sp.day_id = d.id AND sp.completed_at IS NOT NULL),
      'test_score', p.best_test_score, 'completed_at', p.completed_at) ORDER BY d.day_no), '[]')
  INTO j_days
  FROM workout.days d
  LEFT JOIN workout.user_day_progress p ON p.day_id = d.id AND p.user_id = v_uid
  WHERE d.week_id = w.id;

  SELECT jsonb_build_object('id', t.id, 'code', t.code, 'title', t.title, 'speaker', t.speaker,
                            'youtube_id', t.youtube_id, 'duration_sec', t.duration_sec, 'level', t.level)
  INTO j_ted FROM workout.ted_talks t WHERE t.id = w.ted_talk_id;

  SELECT jsonb_build_object('title', g.title, 'situation_ko', g.situation_ko,
    'total_lines', (SELECT count(*) FROM workout.dialogue_lines z WHERE z.dialogue_id = g.id),
    'revealed_lines', coalesce((
      SELECT jsonb_agg(jsonb_build_object('id', l.id, 'seq', l.seq, 'speaker', l.speaker,
                                          'text_en', l.text_en, 'text_ko', l.text_ko) ORDER BY l.seq)
      FROM workout.dialogue_lines l
      WHERE l.dialogue_id = g.id AND EXISTS (
        SELECT 1 FROM workout.day_dialogue_lines x
        JOIN workout.user_day_progress p
          ON p.day_id = x.day_id AND p.user_id = v_uid AND p.completed_at IS NOT NULL
        WHERE x.dialogue_line_id = l.id)), '[]'))
  INTO j_dlg FROM workout.dialogues g WHERE g.week_id = w.id;

  SELECT jsonb_build_object('completed_at', c.completed_at, 'recitation_rating', c.recitation_rating,
    'roleplay_ratings', c.roleplay_ratings, 'can_do_results', c.can_do_results, 'next_goal', c.next_goal)
  INTO j_check FROM workout.weekly_checks c WHERE c.user_id = v_uid AND c.week_id = w.id;

  RETURN jsonb_build_object('week_no', w.week_no, 'phase_code', w.phase_code,
    'unit_title', w.unit_title, 'situation_ko', w.situation_ko, 'can_do', to_jsonb(w.can_do),
    'assessment', w.assessment, 'status', w.status, 'progress_pct', w.progress_pct,
    'ted', j_ted, 'days', j_days, 'dialogue', j_dlg, 'weekly_check', j_check);
END;
$$;

CREATE FUNCTION workout.get_stats() RETURNS jsonb
LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_uid uuid := core.require_uid();
  v_streak record;
  j jsonb;
BEGIN
  SELECT * INTO v_streak FROM workout.streak();
  SELECT jsonb_build_object(
    'streak_current', v_streak.current_streak,
    'streak_longest', v_streak.longest_streak,
    'total_active_sec', (SELECT coalesce(sum(sp.active_sec), 0) FROM workout.user_step_progress sp
                         WHERE sp.user_id = v_uid),
    'total_speaking_sec', (SELECT coalesce(sum(l.duration_ms), 0) / 1000 FROM workout.user_speaking_logs l
                           WHERE l.user_id = v_uid),
    'mastered_words', (SELECT count(*) FROM workout.user_lexeme_state s
                       WHERE s.user_id = v_uid AND s.box >= 3),
    'learned_words', (SELECT count(*) FROM workout.user_lexeme_state s
                      WHERE s.user_id = v_uid AND s.box IS NOT NULL),
    'overlearn_total', (SELECT coalesce(sum(workout._num(e.value)), 0)::int
                        FROM workout.user_step_progress sp,
                             jsonb_each(CASE WHEN jsonb_typeof(sp.state -> 'counts') = 'object'
                                             THEN sp.state -> 'counts' ELSE '{}'::jsonb END) e
                        WHERE sp.user_id = v_uid AND sp.step = 'pattern_overlearn'),
    'dialogues_memorized', (SELECT count(*) FROM workout.user_day_progress p
                            JOIN workout.days d ON d.id = p.day_id
                            WHERE p.user_id = v_uid AND p.completed_at IS NOT NULL
                              AND d.type = 'study' AND d.day_no = 5),
    'completed_days', (SELECT count(*) FROM workout.user_day_progress p
                       WHERE p.user_id = v_uid AND p.completed_at IS NOT NULL),
    'test_avg', (SELECT round(avg(p.best_test_score), 1) FROM workout.user_day_progress p
                 WHERE p.user_id = v_uid AND p.best_test_score IS NOT NULL),
    'test_pass_rate', (SELECT round(avg(p.test_passed::int), 3) FROM workout.user_day_progress p
                       WHERE p.user_id = v_uid AND p.best_test_score IS NOT NULL),
    'completed_dates', coalesce((SELECT jsonb_agg(DISTINCT p.completed_local_date)
                                 FROM workout.user_day_progress p
                                 WHERE p.user_id = v_uid AND p.completed_local_date IS NOT NULL), '[]'),
    'recent_tests', coalesce((
      SELECT jsonb_agg(jsonb_build_object('day_code', t.code, 'score', t.score) ORDER BY t.last_at)
      FROM (SELECT d.code, p.best_test_score AS score,
                   (SELECT max(q.finished_at) FROM workout.quiz_sessions q
                    WHERE q.user_id = v_uid AND q.day_id = d.id AND q.kind = 'daily_final') AS last_at
            FROM workout.user_day_progress p JOIN workout.days d ON d.id = p.day_id
            WHERE p.user_id = v_uid AND p.best_test_score IS NOT NULL
            ORDER BY last_at DESC LIMIT 10) t), '[]'))
  INTO j;
  RETURN j;
END;
$$;
"""

PUBLIC_WRITES = (
    "workout.save_settings(text, text, numeric, boolean, numeric, text, boolean)",
    "workout.start_day(text)",
    "workout.save_step(text, text, jsonb, int, date)",
    "workout.log_speaking(uuid, text, text, text, uuid, jsonb, int, text, jsonb, text, timestamptz)",
    "workout.save_recall(text, jsonb)",
    "workout.save_journal(text, text, text, text)",
    "workout.complete_day(text, date)",
    "workout.mark_lexeme(uuid, text)",
    "workout.create_final_test(text)",
    "workout.create_quiz(text, int)",
    "workout.answer_quiz(uuid, uuid, int)",
    "workout.finish_quiz(uuid)",
    "workout.save_weekly_check(int, text, jsonb, uuid, jsonb, text, date)",
)
PUBLIC_READS = (
    "workout.get_day(text, boolean)",
    "workout.get_home()",
    "workout.get_curriculum()",
    "workout.get_week(int)",
    "workout.get_stats()",
    "workout.streak()",
    "workout.week_summaries()",
    "workout.current_day_id()",
    "workout.day_status(uuid, uuid)",
    "workout.steps()",
    "workout.step_no(text)",
    "workout.step_stage(int)",
    "workout.leitner_interval(int)",
    "workout._today()",
    "workout._num(jsonb)",
)


def upgrade() -> None:
    api = role_name("APP_API_DB_USER")
    op.execute(HELPERS)
    op.execute(STEP_RULES)
    op.execute(LEITNER)
    op.execute(STREAK)
    op.execute(WRITES)
    op.execute(QUIZ)
    op.execute(READS)
    funcs = ", ".join(PUBLIC_WRITES + PUBLIC_READS)
    op.execute(
        f"""
        REVOKE ALL ON ALL FUNCTIONS IN SCHEMA workout FROM PUBLIC;
        GRANT EXECUTE ON FUNCTION {funcs} TO {api};
        """
    )


def downgrade() -> None:
    op.execute(
        """
        DO $$
        DECLARE f record;
        BEGIN
          FOR f IN SELECT p.oid::regprocedure AS sig FROM pg_proc p
                   JOIN pg_namespace n ON n.oid = p.pronamespace WHERE n.nspname = 'workout'
          LOOP
            EXECUTE 'DROP FUNCTION ' || f.sig || ' CASCADE';
          END LOOP;
        END $$;
        """
    )
