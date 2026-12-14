"""F22 월간·최종 말하기 평가 + 퀴즈 오답 다시 보기(정답 공개는 퀴즈를 끝낸 뒤에만)

Revision ID: 0008
Revises: 0007
Create Date: 2026-12-14

공장 규칙 (CLAUDE.md 참고):
- 새 표는 자동으로 RLS가 켜지고 아무 권한도 없다. 필요한 권한만 GRANT로 직접 연다.
- 사용자 데이터 표에는 반드시 user_id 컬럼 + `user_id = auth.uid()` 정책을 만든다.
- 이 파일을 만든 뒤 db/tests에 보안 테스트를 추가한다. (db/tests/test_workout_assessment.py)

무엇을 하나 (PRD 2.10, 5.4 M01/M02, 6.1 assessments, 6.3 인터뷰 출제 규칙)
1. 콘텐츠 표 workout.interview_questions (anchor 3 = 모든 회차 고정 / phase = 페이즈별 은행 / followup = 최종 자유 대화)
   - 로그인한 사용자 SELECT만. 쓰기는 관리자 전용 workout_admin.load_interview_questions(시드 적재기).
2. 사용자 표 workout.assessments (사용자·주차마다 1행). SELECT만, 쓰기는 아래 함수로만.
3. 쓰기 함수(SECURITY DEFINER)
   - workout.start_assessment(week_no)  : 평가 시작(멱등). 인터뷰 질문 출제 + 누적 단어 퀴즈(최대 30문항, kind='monthly') 생성
   - workout.save_assessment(...)        : 5단계 조건 확인 → 루브릭 평균·기준 충족·평균 답변 길이 계산 → Day 6 완료(스트릭)
4. 읽기 함수: workout.get_assessment(week_no) (SECURITY INVOKER: RLS 그대로), workout.benchmark_segment_id()
5. 0006 임시 규칙 종료: create_quiz('weekly')·save_weekly_check는 다시 weekly_check Day에서만 동작한다.
6. 퀴즈 정답 숨김 강화
   - workout.answer_quiz: 퀴즈를 끝내기(finish) 전에는 correct_index를 NULL로 돌려준다(is_correct만).
   - workout.quiz_review(quiz_id): 끝낸 본인 퀴즈만 문항별 내 답·정답·해설을 돌려준다.
     끝나지 않았으면 QUIZ_NOT_FINISHED, 남의 퀴즈면 NOT_FOUND.
   - quiz_items.correct_index 컬럼 권한은 0003 그대로(API 계정 SELECT 불가).
"""

import importlib.util
from collections.abc import Sequence
from pathlib import Path

from alembic import op
from settings import role_name

revision: str = "0008"
down_revision: str | Sequence[str] | None = "0007"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def _m0006():
    """0006의 SQL(임시 규칙 전/후 함수 본문)을 다시 쓴다(복사 대신)."""
    path = Path(__file__).with_name("20261211_0006_assessment_day_as_weekly_check.py")
    spec = importlib.util.spec_from_file_location("_workout_m0006", path)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


TABLES = r"""
-- ── 콘텐츠: 인터뷰 질문 은행 ──────────────────────────────────────
CREATE TABLE workout.interview_questions (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code       text NOT NULL UNIQUE,
  phase_id   uuid REFERENCES workout.phases(id) ON DELETE CASCADE,   -- NULL = 공통(anchor·followup)
  kind       text NOT NULL CHECK (kind IN ('anchor','phase','followup')),
  text_en    text NOT NULL CHECK (length(text_en) BETWEEN 1 AND 500),
  text_ko    text NOT NULL CHECK (length(text_ko) BETWEEN 1 AND 500),
  sort       smallint NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (kind <> 'phase' OR phase_id IS NOT NULL)
);

-- ── 사용자: 월간·최종 말하기 평가 (사용자·주차마다 1행) ───────────────
CREATE TABLE workout.assessments (
  id                 uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id            uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  week_id            uuid NOT NULL REFERENCES workout.weeks(id) ON DELETE CASCADE,
  day_id             uuid NOT NULL REFERENCES workout.days(id) ON DELETE CASCADE,
  kind               text NOT NULL CHECK (kind IN ('monthly','final')),
  quiz_session_id    uuid REFERENCES workout.quiz_sessions(id) ON DELETE SET NULL,
  question_ids       uuid[] NOT NULL DEFAULT '{}',        -- 출제한 interview_questions(순서대로)
  recitation_rating  text CHECK (recitation_rating IN ('smooth','some_stops','many_stops')),
  roleplay_ratings   jsonb,                                -- A·B 역할별 success/partial/fail
  benchmark_recorded boolean NOT NULL DEFAULT false,
  rubric             jsonb,                                -- fluency·accuracy·pronunciation·interaction 각 1–4점
  rubric_avg         numeric(3,2),
  threshold          numeric(2,1),                         -- 저장할 때의 페이즈 기준(P1 2.0 / P2 2.5 / P3 3.0)
  meets_threshold    boolean,
  avg_answer_sec     numeric(5,1),
  went_well          text CHECK (length(went_well) <= 500),
  to_change          text CHECK (length(to_change) <= 500),
  next_goal          text CHECK (length(next_goal) <= 200),
  started_at         timestamptz NOT NULL DEFAULT now(),
  completed_at       timestamptz,
  updated_at         timestamptz NOT NULL DEFAULT now(),
  UNIQUE (user_id, week_id)
);
CREATE INDEX assessments_user_idx ON workout.assessments (user_id, completed_at);
"""

GRANTS = r"""
CREATE POLICY interview_questions_read ON workout.interview_questions FOR SELECT TO {api}
  USING (auth.uid() IS NOT NULL);
GRANT SELECT ON workout.interview_questions TO {api};

CREATE POLICY assessments_own ON workout.assessments FOR SELECT TO {api}
  USING (user_id = auth.uid());
GRANT SELECT ON workout.assessments TO {api};
"""

ADMIN = r"""
-- 시드 적재기 전용(관리자 계정): code 기준 upsert, 문서에 없는 질문은 지운다. 적재 후 질문 수를 돌려준다.
CREATE FUNCTION workout_admin.load_interview_questions(p jsonb) RETURNS int
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  e jsonb;
  v_phase uuid;
  v_codes text[] := '{}';
BEGIN
  FOR e IN SELECT * FROM jsonb_array_elements(coalesce(p, '[]'::jsonb)) LOOP
    v_phase := NULL;
    IF e ->> 'phase_code' IS NOT NULL THEN
      SELECT ph.id INTO v_phase FROM workout.phases ph WHERE ph.code = e ->> 'phase_code';
      IF NOT FOUND THEN
        RAISE EXCEPTION '인터뷰 질문 %: phase % 없음', e ->> 'code', e ->> 'phase_code';
      END IF;
    END IF;
    INSERT INTO workout.interview_questions AS t (code, phase_id, kind, text_en, text_ko, sort)
    VALUES (e ->> 'code', v_phase, e ->> 'kind', e ->> 'text_en', e ->> 'text_ko',
            coalesce((e ->> 'sort')::smallint, 0))
    ON CONFLICT (code) DO UPDATE SET phase_id = EXCLUDED.phase_id, kind = EXCLUDED.kind,
      text_en = EXCLUDED.text_en, text_ko = EXCLUDED.text_ko, sort = EXCLUDED.sort, updated_at = now();
    v_codes := v_codes || (e ->> 'code');
  END LOOP;
  DELETE FROM workout.interview_questions q WHERE NOT (q.code = ANY (v_codes));
  RETURN (SELECT count(*) FROM workout.interview_questions);
END;
$$;
REVOKE ALL ON FUNCTION workout_admin.load_interview_questions(jsonb) FROM PUBLIC;
"""

FUNCTIONS = r"""
-- 기준 문장(PRD 2.10 4단계): is_benchmark 구간 중 가장 앞 주차 TED의 첫 구간. 없으면 NULL
CREATE FUNCTION workout.benchmark_segment_id() RETURNS uuid
LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp
AS $$
  SELECT s.id
  FROM workout.ted_segments s JOIN workout.ted_talks t ON t.id = s.ted_talk_id
  WHERE s.is_benchmark
  ORDER BY (SELECT min(w.week_no) FROM workout.weeks w WHERE w.ted_talk_id = t.id) NULLS LAST,
           t.code, s.seq
  LIMIT 1
$$;

-- ── 평가 시작 (멱등) ─────────────────────────────────────────────
-- 인터뷰 출제(PRD 6.3): anchor 3(고정) + 그 주 페이즈 phase 질문 중 이전 회차에 안 나온 2개
--                     (+ 최종이면 followup 3 = 3분 자유 대화)
-- 누적 단어 퀴즈: 완료한 Day의 단어 중 무작위 30문항(없으면 이 주까지의 단어). kind='monthly'
CREATE FUNCTION workout.start_assessment(p_week_no int) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_uid uuid := core.require_uid();
  w workout.weeks;
  d workout.days;
  v_id uuid;
  v_kind text;
  v_anchor uuid[];
  v_phase uuid[];
  v_follow uuid[] := '{}';
  v_used uuid[];
  v_ids uuid[];
  v_q uuid;
  i int;
BEGIN
  SELECT * INTO w FROM workout.weeks x WHERE x.week_no = p_week_no;
  IF NOT FOUND THEN
    PERFORM core.raise_error('NOT_FOUND', '없는 주차입니다.');
  END IF;
  SELECT * INTO d FROM workout.days x
    WHERE x.week_id = w.id AND x.day_no = 6 AND x.type IN ('monthly_assessment','final_assessment');
  IF NOT FOUND THEN
    PERFORM core.raise_error('NOT_ASSESSMENT', '이 주에는 월간·최종 평가가 없습니다.');
  END IF;
  d := workout._open_day(d.code);

  SELECT a.id INTO v_id FROM workout.assessments a WHERE a.user_id = v_uid AND a.week_id = w.id;
  IF FOUND THEN
    RETURN v_id;
  END IF;

  v_kind := CASE WHEN d.type = 'final_assessment' THEN 'final' ELSE 'monthly' END;
  v_anchor := ARRAY(SELECT q.id FROM workout.interview_questions q
                    WHERE q.kind = 'anchor' ORDER BY q.sort, q.code LIMIT 3);
  IF cardinality(v_anchor) = 0 THEN
    PERFORM core.raise_error('NOT_READY', '인터뷰 질문이 아직 준비되지 않았습니다.');
  END IF;
  v_used := ARRAY(SELECT DISTINCT u.qid FROM workout.assessments a, unnest(a.question_ids) AS u(qid)
                  WHERE a.user_id = v_uid);
  v_phase := ARRAY(SELECT q.id FROM workout.interview_questions q
                   WHERE q.kind = 'phase' AND q.phase_id = w.phase_id
                   ORDER BY (q.id = ANY (v_used)), random() LIMIT 2);
  IF v_kind = 'final' THEN
    v_follow := ARRAY(SELECT q.id FROM workout.interview_questions q
                      WHERE q.kind = 'followup' ORDER BY q.sort, q.code LIMIT 3);
  END IF;

  INSERT INTO workout.quiz_sessions (user_id, kind, day_id, week_id)
  VALUES (v_uid, 'monthly', d.id, w.id) RETURNING id INTO v_q;
  v_ids := ARRAY(
    SELECT t.lexeme_id FROM (
      SELECT DISTINCT dl.lexeme_id FROM workout.day_lexemes dl
      JOIN workout.user_day_progress p
        ON p.day_id = dl.day_id AND p.user_id = v_uid AND p.completed_at IS NOT NULL) t
    ORDER BY random() LIMIT 30);
  IF cardinality(v_ids) = 0 THEN
    v_ids := ARRAY(
      SELECT t.lexeme_id FROM (
        SELECT DISTINCT dl.lexeme_id FROM workout.day_lexemes dl
        JOIN workout.days x ON x.id = dl.day_id JOIN workout.weeks wk ON wk.id = x.week_id
        WHERE wk.week_no <= w.week_no) t
      ORDER BY random() LIMIT 30);
  END IF;
  FOR i IN 1..coalesce(cardinality(v_ids), 0) LOOP
    PERFORM workout._lexeme_item(v_q, i, v_ids[i], (ARRAY['meaning','listen','cloze'])[((i - 1) % 3) + 1]);
  END LOOP;
  UPDATE workout.quiz_sessions q SET total = coalesce(cardinality(v_ids), 0)
    WHERE q.id = v_q AND q.user_id = v_uid;

  PERFORM workout._touch_day(d.id);
  INSERT INTO workout.assessments (user_id, week_id, day_id, kind, quiz_session_id, question_ids)
  VALUES (v_uid, w.id, d.id, v_kind, v_q, v_anchor || v_phase || v_follow)
  ON CONFLICT (user_id, week_id) DO NOTHING
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN  -- 동시에 두 번 시작한 경우: 먼저 만든 것을 쓴다
    SELECT a.id INTO v_id FROM workout.assessments a WHERE a.user_id = v_uid AND a.week_id = w.id;
  END IF;
  RETURN v_id;
END;
$$;

-- ── 평가 저장·완료 (PRD 2.10) ─────────────────────────────────────
-- 조건: 암송 녹음(ref_type dialogue) + 롤플레이 A·B 녹음 + 퀴즈 finish + 질문마다 20초 이상 답변 녹음
--      (ref_type question, ref_id = 질문 id) + 기준 문장 녹음(ref_type segment, ref_id = 기준 구간. 콘텐츠에 있을 때)
-- 못 채우면 CHECK_INCOMPLETE(message에 빠진 항목). 다시 보내면 내용만 갱신(완료 시각 그대로).
CREATE FUNCTION workout.save_assessment(
  p_week_no int, p_recitation_rating text, p_roleplay_ratings jsonb, p_rubric jsonb,
  p_went_well text, p_to_change text, p_next_goal text, p_client_local_date date)
RETURNS TABLE (week_no int, day_code text, kind text, completed_at timestamptz, newly_completed boolean,
               rubric_avg numeric, threshold numeric, meets_threshold boolean, avg_answer_sec numeric,
               graduated boolean)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
#variable_conflict use_column
DECLARE
  v_uid uuid := core.require_uid();
  w workout.weeks;
  ph workout.phases;
  d workout.days;
  a workout.assessments;
  v_p workout.user_day_progress;
  v_bench uuid := workout.benchmark_segment_id();
  v_missing text[] := '{}';
  v_keys text[] := ARRAY['fluency','accuracy','pronunciation','interaction'];
  k text;
  r text;
  i int;
  v_sum numeric := 0;
  v_avg numeric;
  v_meets boolean;
  v_ans numeric;
  v_new boolean := false;
BEGIN
  SELECT * INTO w FROM workout.weeks x WHERE x.week_no = p_week_no;
  IF NOT FOUND THEN
    PERFORM core.raise_error('NOT_FOUND', '없는 주차입니다.');
  END IF;
  SELECT * INTO d FROM workout.days x
    WHERE x.week_id = w.id AND x.day_no = 6 AND x.type IN ('monthly_assessment','final_assessment');
  IF NOT FOUND THEN
    PERFORM core.raise_error('NOT_ASSESSMENT', '이 주에는 월간·최종 평가가 없습니다.');
  END IF;
  d := workout._open_day(d.code);
  SELECT * INTO ph FROM workout.phases x WHERE x.id = w.phase_id;

  IF p_recitation_rating IS NULL OR p_recitation_rating NOT IN ('smooth','some_stops','many_stops')
     OR jsonb_typeof(p_roleplay_ratings) IS DISTINCT FROM 'object'
     OR coalesce(p_roleplay_ratings ->> 'A', '') NOT IN ('success','partial','fail')
     OR coalesce(p_roleplay_ratings ->> 'B', '') NOT IN ('success','partial','fail')
     OR jsonb_typeof(p_rubric) IS DISTINCT FROM 'object'
     OR length(coalesce(p_went_well, '')) > 500 OR length(coalesce(p_to_change, '')) > 500
     OR length(coalesce(p_next_goal, '')) > 200 THEN
    PERFORM core.raise_error('INVALID_INPUT', '평가 입력값이 올바르지 않습니다.');
  END IF;
  FOREACH k IN ARRAY v_keys LOOP
    IF jsonb_typeof(p_rubric -> k) IS DISTINCT FROM 'number'
       OR (p_rubric ->> k)::numeric NOT IN (1, 2, 3, 4) THEN
      PERFORM core.raise_error('INVALID_INPUT', '루브릭 ' || k || '는 1–4점입니다.');
    END IF;
    v_sum := v_sum + (p_rubric ->> k)::numeric;
  END LOOP;

  SELECT * INTO a FROM workout.assessments x WHERE x.user_id = v_uid AND x.week_id = w.id FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM core.raise_error('CHECK_INCOMPLETE', '평가를 아직 시작하지 않았습니다: not_started');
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
                 WHERE q.id = a.quiz_session_id AND q.user_id = v_uid AND q.finished_at IS NOT NULL) THEN
    v_missing := array_append(v_missing, 'quiz');
  END IF;
  FOR i IN 1..coalesce(cardinality(a.question_ids), 0) LOOP
    IF NOT EXISTS (SELECT 1 FROM workout.user_speaking_logs l
                   WHERE l.user_id = v_uid AND l.day_id = d.id AND l.ref_type = 'question'
                     AND l.ref_id = a.question_ids[i] AND l.duration_ms >= 20000) THEN
      v_missing := array_append(v_missing, 'interview:' || i);
    END IF;
  END LOOP;
  IF v_bench IS NOT NULL AND NOT EXISTS (
       SELECT 1 FROM workout.user_speaking_logs l
       WHERE l.user_id = v_uid AND l.day_id = d.id AND l.ref_type = 'segment' AND l.ref_id = v_bench) THEN
    v_missing := array_append(v_missing, 'benchmark_recording');
  END IF;
  IF cardinality(v_missing) > 0 THEN
    PERFORM core.raise_error('CHECK_INCOMPLETE',
      '평가를 아직 마치지 않았습니다: ' || array_to_string(v_missing, ', '));
  END IF;

  v_avg := round(v_sum / 4, 2);
  v_meets := ph.rubric_threshold IS NULL OR v_avg >= ph.rubric_threshold;
  SELECT round(avg(t.m) / 1000.0, 1) INTO v_ans FROM (
    SELECT max(l.duration_ms) AS m FROM workout.user_speaking_logs l
    WHERE l.user_id = v_uid AND l.day_id = d.id AND l.ref_type = 'question'
      AND l.ref_id = ANY (a.question_ids)
    GROUP BY l.ref_id) t;

  UPDATE workout.assessments x SET
    recitation_rating = p_recitation_rating,
    roleplay_ratings = jsonb_build_object('A', p_roleplay_ratings ->> 'A', 'B', p_roleplay_ratings ->> 'B'),
    rubric = jsonb_build_object('fluency', (p_rubric ->> 'fluency')::int,
                                'accuracy', (p_rubric ->> 'accuracy')::int,
                                'pronunciation', (p_rubric ->> 'pronunciation')::int,
                                'interaction', (p_rubric ->> 'interaction')::int),
    rubric_avg = v_avg, threshold = ph.rubric_threshold, meets_threshold = v_meets,
    avg_answer_sec = v_ans, benchmark_recorded = v_bench IS NOT NULL,
    went_well = nullif(btrim(p_went_well), ''), to_change = nullif(btrim(p_to_change), ''),
    next_goal = nullif(btrim(p_next_goal), ''),
    completed_at = coalesce(x.completed_at, now()), updated_at = now()
  WHERE x.id = a.id AND x.user_id = v_uid
  RETURNING * INTO a;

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
  RETURN QUERY SELECT w.week_no::int, d.code, a.kind, a.completed_at, v_new, a.rubric_avg,
                      a.threshold::numeric, a.meets_threshold, a.avg_answer_sec, a.kind = 'final';
END;
$$;

-- ── 평가 화면 데이터 (SECURITY INVOKER: API 계정 권한 + RLS 그대로) ──────
CREATE FUNCTION workout.get_assessment(p_week_no int) RETURNS jsonb
LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  v_uid uuid := core.require_uid();
  w record;
  d workout.days;
  a workout.assessments;
  v_status text;
  v_bench uuid := workout.benchmark_segment_id();
  j_q jsonb := '[]';
  j_quiz jsonb;
  j_bench jsonb;
  j_rec jsonb;
  j_prev jsonb;
  j_result jsonb;
BEGIN
  SELECT x.id, x.week_no, x.unit_title, x.phase_id, ph.code AS phase_code, ph.rubric_threshold INTO w
  FROM workout.weeks x JOIN workout.phases ph ON ph.id = x.phase_id WHERE x.week_no = p_week_no;
  IF NOT FOUND THEN
    PERFORM core.raise_error('NOT_FOUND', '없는 주차입니다.');
  END IF;
  SELECT * INTO d FROM workout.days x
    WHERE x.week_id = w.id AND x.day_no = 6 AND x.type IN ('monthly_assessment','final_assessment');
  IF NOT FOUND THEN
    PERFORM core.raise_error('NOT_ASSESSMENT', '이 주에는 월간·최종 평가가 없습니다.');
  END IF;
  v_status := workout.day_status(d.id, workout.current_day_id());
  IF v_status = 'current' AND NOT d.is_ready THEN
    PERFORM core.raise_error('NOT_READY', '준비 중인 Day입니다.');
  ELSIF v_status NOT IN ('done', 'current') THEN
    PERFORM core.raise_error('DAY_LOCKED', '아직 열리지 않은 Day입니다.');
  END IF;

  SELECT * INTO a FROM workout.assessments x WHERE x.user_id = v_uid AND x.week_id = w.id;
  IF a.id IS NOT NULL THEN
    SELECT coalesce(jsonb_agg(jsonb_build_object(
        'id', q.id, 'seq', u.o, 'code', q.code, 'kind', q.kind, 'text_en', q.text_en, 'text_ko', q.text_ko,
        'answer_sec', (SELECT round(max(l.duration_ms) / 1000.0, 1) FROM workout.user_speaking_logs l
                       WHERE l.user_id = v_uid AND l.day_id = d.id AND l.ref_type = 'question'
                         AND l.ref_id = q.id),
        'previous_day_code', (SELECT pd.code FROM workout.assessments pa
                              JOIN workout.days pd ON pd.id = pa.day_id
                              WHERE pa.user_id = v_uid AND pa.week_id <> w.id AND q.id = ANY (pa.question_ids)
                              ORDER BY pa.started_at DESC LIMIT 1)) ORDER BY u.o), '[]')
    INTO j_q
    FROM unnest(a.question_ids) WITH ORDINALITY AS u(qid, o)
    JOIN workout.interview_questions q ON q.id = u.qid;

    SELECT jsonb_build_object('quiz_id', s.id, 'total', coalesce(s.total, 0),
      'answered', (SELECT count(*) FROM workout.quiz_answers qa WHERE qa.quiz_session_id = s.id),
      'finished', s.finished_at IS NOT NULL, 'correct', s.correct, 'score', s.score)
    INTO j_quiz
    FROM workout.quiz_sessions s WHERE s.id = a.quiz_session_id AND s.user_id = v_uid;

    IF a.completed_at IS NOT NULL THEN
      j_result := jsonb_build_object('recitation_rating', a.recitation_rating,
        'roleplay_ratings', a.roleplay_ratings, 'rubric', a.rubric, 'rubric_avg', a.rubric_avg,
        'threshold', a.threshold, 'meets_threshold', a.meets_threshold,
        'avg_answer_sec', a.avg_answer_sec, 'benchmark_recorded', a.benchmark_recorded,
        'went_well', a.went_well, 'to_change', a.to_change, 'next_goal', a.next_goal);
    END IF;
  END IF;

  SELECT jsonb_build_object('segment_id', s.id, 'seq', s.seq, 'start_ms', s.start_ms, 'end_ms', s.end_ms,
                            'hint_ko', s.hint_ko, 'talk_title', t.title, 'speaker', t.speaker,
                            'youtube_id', t.youtube_id)
  INTO j_bench
  FROM workout.ted_segments s JOIN workout.ted_talks t ON t.id = s.ted_talk_id WHERE s.id = v_bench;

  j_rec := jsonb_build_object(
    'recitation', EXISTS (SELECT 1 FROM workout.user_speaking_logs l
                          WHERE l.user_id = v_uid AND l.day_id = d.id AND l.ref_type = 'dialogue'),
    'roleplay_a', EXISTS (SELECT 1 FROM workout.user_speaking_logs l
                          WHERE l.user_id = v_uid AND l.day_id = d.id AND l.ref_type = 'dialogue_role'
                            AND l.meta ->> 'role' = 'A'),
    'roleplay_b', EXISTS (SELECT 1 FROM workout.user_speaking_logs l
                          WHERE l.user_id = v_uid AND l.day_id = d.id AND l.ref_type = 'dialogue_role'
                            AND l.meta ->> 'role' = 'B'),
    'benchmark', EXISTS (SELECT 1 FROM workout.user_speaking_logs l
                         WHERE l.user_id = v_uid AND l.day_id = d.id AND l.ref_type = 'segment'
                           AND l.ref_id = v_bench));

  SELECT jsonb_build_object('week_no', pw.week_no, 'day_code', pd.code, 'kind', pa.kind,
                            'rubric', pa.rubric, 'rubric_avg', pa.rubric_avg,
                            'meets_threshold', pa.meets_threshold, 'completed_at', pa.completed_at)
  INTO j_prev
  FROM workout.assessments pa JOIN workout.weeks pw ON pw.id = pa.week_id
  JOIN workout.days pd ON pd.id = pa.day_id
  WHERE pa.user_id = v_uid AND pa.completed_at IS NOT NULL AND pw.week_no < w.week_no
  ORDER BY pw.week_no DESC LIMIT 1;

  RETURN jsonb_build_object(
    'week_no', w.week_no, 'day_code', d.code, 'unit_title', w.unit_title,
    'kind', CASE WHEN d.type = 'final_assessment' THEN 'final' ELSE 'monthly' END,
    'phase_code', w.phase_code, 'threshold', w.rubric_threshold,
    'status', CASE WHEN a.id IS NULL THEN 'not_started'
                   WHEN a.completed_at IS NULL THEN 'in_progress' ELSE 'done' END,
    'day_completed', v_status = 'done',
    'started_at', a.started_at, 'completed_at', a.completed_at,
    'questions', j_q, 'quiz', j_quiz, 'benchmark', j_bench, 'recorded', j_rec,
    'result', j_result, 'previous', j_prev);
END;
$$;

-- ── 퀴즈 채점: 끝내기 전에는 정답 위치를 돌려주지 않는다 ─────────────────
CREATE OR REPLACE FUNCTION workout.answer_quiz(p_quiz_id uuid, p_item_id uuid, p_chosen_index int)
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
  SELECT * INTO v_i FROM workout.quiz_items i
    WHERE i.id = p_item_id AND i.quiz_session_id = p_quiz_id AND i.user_id = v_uid;
  IF NOT FOUND THEN
    PERFORM core.raise_error('NOT_FOUND', '없는 문항입니다.');
  END IF;
  SELECT * INTO v_a FROM workout.quiz_answers a WHERE a.quiz_item_id = p_item_id AND a.user_id = v_uid;
  IF FOUND THEN
    RETURN QUERY SELECT v_i.id, v_a.is_correct,
                        CASE WHEN v_s.finished_at IS NOT NULL THEN v_i.correct_index::int END,
                        v_a.box_before::int, v_a.box_after::int;
    RETURN;
  END IF;
  IF v_s.finished_at IS NOT NULL THEN
    PERFORM core.raise_error('QUIZ_FINISHED', '이미 끝낸 퀴즈입니다.');
  END IF;
  IF p_chosen_index IS NULL OR p_chosen_index < 0 OR p_chosen_index >= cardinality(v_i.choices) THEN
    PERFORM core.raise_error('INVALID_INPUT', '보기 번호가 올바르지 않습니다.');
  END IF;
  v_ok := p_chosen_index = v_i.correct_index;
  IF v_s.kind IN ('srs','weekly','monthly') AND v_i.item_type = 'lexeme' THEN
    SELECT lr.box_before, lr.box_after INTO v_before, v_after
      FROM workout._leitner_review(v_i.ref_id, v_ok) lr;
  END IF;
  INSERT INTO workout.quiz_answers
    (quiz_session_id, quiz_item_id, user_id, chosen_index, is_correct, box_before, box_after)
  VALUES (p_quiz_id, p_item_id, v_uid, p_chosen_index, v_ok, v_before, v_after);
  -- 아직 끝나지 않은 퀴즈: 정답 위치는 숨긴다(NULL). 끝낸 뒤 quiz_review로 확인한다.
  RETURN QUERY SELECT v_i.id, v_ok, NULL::int, v_before, v_after;
END;
$$;

-- ── 퀴즈 다시 보기: 끝낸 본인 퀴즈만 정답·해설 공개 ─────────────────────
CREATE FUNCTION workout.quiz_review(p_quiz_id uuid)
RETURNS TABLE (item_id uuid, seq int, item_type text, qtype text, ref_id uuid, prompt text,
               prompt_ko text, audio_text text, choices text[], chosen_index int, is_correct boolean,
               correct_index int, correct_text text, explanation text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
AS $$
#variable_conflict use_column
DECLARE
  v_uid uuid := core.require_uid();
  v_s workout.quiz_sessions;
BEGIN
  SELECT * INTO v_s FROM workout.quiz_sessions q WHERE q.id = p_quiz_id AND q.user_id = v_uid;
  IF NOT FOUND THEN
    PERFORM core.raise_error('NOT_FOUND', '없는 퀴즈입니다.');
  END IF;
  IF v_s.finished_at IS NULL THEN
    PERFORM core.raise_error('QUIZ_NOT_FINISHED', '퀴즈를 끝낸 뒤에 정답을 볼 수 있습니다.');
  END IF;
  RETURN QUERY
  SELECT i.id, i.seq::int, i.item_type, i.qtype, i.ref_id, i.prompt, i.prompt_ko, i.audio_text, i.choices,
         a.chosen_index::int, coalesce(a.is_correct, false), i.correct_index::int,
         i.choices[i.correct_index + 1],
         CASE i.item_type
           WHEN 'lexeme' THEN (
             SELECT l.text || ' — ' || l.meaning_ko
                    || coalesce(E'\n예) ' || e.sentence_en || ' (' || e.sentence_ko || ')', '')
             FROM workout.lexemes l
             LEFT JOIN workout.lexeme_examples e ON e.lexeme_id = l.id AND e.is_primary
             WHERE l.id = i.ref_id)
           WHEN 'pattern' THEN (
             SELECT p.template_en || ' — ' || p.meaning_ko || coalesce(E'\n' || p.structure_note_ko, '')
             FROM workout.patterns p WHERE p.id = i.ref_id)
           WHEN 'segment' THEN (
             SELECT 'TED ' || t.title || ' · ' || s.seq || '번째 문장'
             FROM workout.ted_segments s JOIN workout.ted_talks t ON t.id = s.ted_talk_id
             WHERE s.id = i.ref_id)
           WHEN 'dialogue_line' THEN (
             SELECT '뜻: ' || dl.text_ko FROM workout.dialogue_lines dl WHERE dl.id = i.ref_id)
         END
  FROM workout.quiz_items i
  LEFT JOIN workout.quiz_answers a ON a.quiz_item_id = i.id AND a.user_id = v_uid
  WHERE i.quiz_session_id = p_quiz_id AND i.user_id = v_uid
  ORDER BY i.seq;
END;
$$;
"""

# 0004의 원래 answer_quiz (downgrade용)
ANSWER_QUIZ_0004 = r"""
CREATE OR REPLACE FUNCTION workout.answer_quiz(p_quiz_id uuid, p_item_id uuid, p_chosen_index int)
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
"""

NEW_FUNCS = (
    "workout.benchmark_segment_id()",
    "workout.start_assessment(int)",
    "workout.save_assessment(int, text, jsonb, jsonb, text, text, text, date)",
    "workout.get_assessment(int)",
    "workout.quiz_review(uuid)",
)


def upgrade() -> None:
    api = role_name("APP_API_DB_USER")
    op.execute(TABLES)
    op.execute(GRANTS.format(api=api))
    op.execute(ADMIN)
    op.execute(FUNCTIONS)
    # 0006 임시 규칙 종료: 주간 점검 함수는 다시 weekly_check Day에서만(0006 이전 본문)
    op.execute(_m0006().DOWNGRADE)
    funcs = ", ".join(NEW_FUNCS)
    op.execute(
        f"""
        REVOKE ALL ON FUNCTION {funcs} FROM PUBLIC;
        GRANT EXECUTE ON FUNCTION {funcs} TO {api};
        """
    )


def downgrade() -> None:
    op.execute(_m0006().UPGRADE)
    op.execute(ANSWER_QUIZ_0004)
    op.execute(
        f"""
        DROP FUNCTION IF EXISTS {', '.join(NEW_FUNCS)};
        DROP FUNCTION IF EXISTS workout_admin.load_interview_questions(jsonb);
        DROP TABLE IF EXISTS workout.assessments;
        DROP TABLE IF EXISTS workout.interview_questions;
        """
    )
