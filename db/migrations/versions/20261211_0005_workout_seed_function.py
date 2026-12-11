"""workout 시드 적재 함수 workout_admin.load_seed(jsonb)

Revision ID: 0005
Revises: 0004
Create Date: 2026-12-11

공장 규칙 (CLAUDE.md 참고):
- 새 표는 자동으로 RLS가 켜지고 아무 권한도 없다. 필요한 권한만 GRANT로 직접 연다.
- 사용자 데이터 표에는 반드시 user_id 컬럼 + `user_id = auth.uid()` 정책을 만든다.
- 이 파일을 만든 뒤 db/tests에 보안 테스트를 추가한다.

시드 적재기(db/seed_loader.py)가 JSON 파일을 검증한 뒤 문서 하나(jsonb)로 묶어 이 함수를 부른다.
- 관리자 계정 전용. API 계정은 workout_admin 스키마에 접근할 수 없다.
- `code`(자식 행은 부모 + seq/sort) 기준 upsert → 다시 실행해도 결과(행 수·id)가 같다.
  id가 유지되므로 사용자 기록(단어 상태, 녹음 ref_id 등)이 깨지지 않는다.
- Day의 연결 표(단어·패턴·TED·대화문 줄·프롬프트)는 문서에 있는 Day마다 지우고 다시 넣는다.
- 문서 형식: docs/workout-mvp-plan.md 4절 JSON을 합친 것
  {phases, ted_talks, weeks, lexemes, dialogues, patterns, days}
  days[*].line_assignments = [{seq, is_new}] (적재기가 new_line_seqs로 계산해 넣는다)
"""

from collections.abc import Sequence

from alembic import op

revision: str = "0005"
down_revision: str | Sequence[str] | None = "0004"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

LOAD_SEED = r"""
CREATE SCHEMA workout_admin;
REVOKE ALL ON SCHEMA workout_admin FROM PUBLIC;

CREATE FUNCTION workout_admin._arr(j jsonb) RETURNS text[]
LANGUAGE sql IMMUTABLE SET search_path = pg_catalog, pg_temp
AS $$ SELECT CASE WHEN jsonb_typeof(j) = 'array'
                  THEN ARRAY(SELECT jsonb_array_elements_text(j)) END $$;

CREATE FUNCTION workout_admin.load_seed(p jsonb) RETURNS jsonb
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp
AS $$
DECLARE
  e jsonb;
  x jsonb;
  v_id uuid;
  v_ref uuid;
  v_ref2 uuid;
  v_n int;
BEGIN
  -- phases
  FOR e IN SELECT * FROM jsonb_array_elements(coalesce(p -> 'phases', '[]')) LOOP
    INSERT INTO workout.phases AS t (code, title, description, week_from, week_to, target_level,
                                     can_do, rubric_threshold, subtitle_default)
    VALUES (e ->> 'code', e ->> 'title', e ->> 'description', (e ->> 'week_from')::smallint,
            (e ->> 'week_to')::smallint, e ->> 'target_level',
            coalesce(workout_admin._arr(e -> 'can_do'), '{}'), (e ->> 'rubric_threshold')::numeric,
            coalesce(e ->> 'subtitle_default', 'ko'))
    ON CONFLICT (code) DO UPDATE SET title = EXCLUDED.title, description = EXCLUDED.description,
      week_from = EXCLUDED.week_from, week_to = EXCLUDED.week_to,
      target_level = EXCLUDED.target_level, can_do = EXCLUDED.can_do,
      rubric_threshold = EXCLUDED.rubric_threshold, subtitle_default = EXCLUDED.subtitle_default,
      updated_at = now();
  END LOOP;

  -- ted_talks + segments
  FOR e IN SELECT * FROM jsonb_array_elements(coalesce(p -> 'ted_talks', '[]')) LOOP
    INSERT INTO workout.ted_talks AS t (code, title, speaker, youtube_id, duration_sec, level, thumbnail_url)
    VALUES (e ->> 'code', e ->> 'title', e ->> 'speaker', e ->> 'youtube_id',
            (e ->> 'duration_sec')::int, (e ->> 'level')::smallint, e ->> 'thumbnail_url')
    ON CONFLICT (code) DO UPDATE SET title = EXCLUDED.title, speaker = EXCLUDED.speaker,
      youtube_id = EXCLUDED.youtube_id, duration_sec = EXCLUDED.duration_sec,
      level = EXCLUDED.level, thumbnail_url = EXCLUDED.thumbnail_url, updated_at = now()
    RETURNING id INTO v_id;
    FOR x IN SELECT * FROM jsonb_array_elements(coalesce(e -> 'segments', '[]')) LOOP
      INSERT INTO workout.ted_segments AS t (ted_talk_id, seq, start_ms, end_ms, hint_ko, is_benchmark)
      VALUES (v_id, (x ->> 'seq')::int, (x ->> 'start_ms')::int, (x ->> 'end_ms')::int,
              x ->> 'hint_ko', coalesce((x ->> 'is_benchmark')::boolean, false))
      ON CONFLICT (ted_talk_id, seq) DO UPDATE SET start_ms = EXCLUDED.start_ms,
        end_ms = EXCLUDED.end_ms, hint_ko = EXCLUDED.hint_ko,
        is_benchmark = EXCLUDED.is_benchmark, updated_at = now();
    END LOOP;
    DELETE FROM workout.ted_segments s WHERE s.ted_talk_id = v_id
      AND s.seq NOT IN (SELECT (y ->> 'seq')::int FROM jsonb_array_elements(coalesce(e -> 'segments', '[]')) y);
  END LOOP;

  -- weeks
  FOR e IN SELECT * FROM jsonb_array_elements(coalesce(p -> 'weeks', '[]')) LOOP
    SELECT id INTO v_ref FROM workout.phases WHERE code = e ->> 'phase_code';
    IF v_ref IS NULL THEN
      RAISE EXCEPTION 'week %: phase % 없음', e ->> 'week_no', e ->> 'phase_code';
    END IF;
    v_ref2 := NULL;
    IF e ->> 'ted_talk_code' IS NOT NULL THEN
      SELECT id INTO v_ref2 FROM workout.ted_talks WHERE code = e ->> 'ted_talk_code';
      IF v_ref2 IS NULL THEN
        RAISE EXCEPTION 'week %: ted_talk % 없음', e ->> 'week_no', e ->> 'ted_talk_code';
      END IF;
    END IF;
    INSERT INTO workout.weeks AS t (week_no, phase_id, unit_title, situation_ko, can_do, ted_talk_id, assessment)
    VALUES ((e ->> 'week_no')::smallint, v_ref, e ->> 'unit_title', e ->> 'situation_ko',
            coalesce(workout_admin._arr(e -> 'can_do'), '{}'), v_ref2, coalesce(e ->> 'assessment', 'none'))
    ON CONFLICT (week_no) DO UPDATE SET phase_id = EXCLUDED.phase_id,
      unit_title = EXCLUDED.unit_title, situation_ko = EXCLUDED.situation_ko,
      can_do = EXCLUDED.can_do, ted_talk_id = EXCLUDED.ted_talk_id,
      assessment = EXCLUDED.assessment, updated_at = now();
  END LOOP;

  -- lexemes + examples
  FOR e IN SELECT * FROM jsonb_array_elements(coalesce(p -> 'lexemes', '[]')) LOOP
    INSERT INTO workout.lexemes AS t (code, kind, text, ipa, pos, meaning_ko, level, freq_rank, topic)
    VALUES (e ->> 'code', coalesce(e ->> 'kind', 'word'), e ->> 'text', e ->> 'ipa', e ->> 'pos',
            e ->> 'meaning_ko', (e ->> 'level')::smallint, (e ->> 'freq_rank')::int, e ->> 'topic')
    ON CONFLICT (code) DO UPDATE SET kind = EXCLUDED.kind, text = EXCLUDED.text, ipa = EXCLUDED.ipa,
      pos = EXCLUDED.pos, meaning_ko = EXCLUDED.meaning_ko, level = EXCLUDED.level,
      freq_rank = EXCLUDED.freq_rank, topic = EXCLUDED.topic, updated_at = now()
    RETURNING id INTO v_id;
    -- 대표 예문 부분 유니크 인덱스 충돌을 피하려고 먼저 모두 내린다
    UPDATE workout.lexeme_examples SET is_primary = false WHERE lexeme_id = v_id AND is_primary;
    v_n := 0;
    FOR x IN SELECT * FROM jsonb_array_elements(coalesce(e -> 'examples', '[]')) LOOP
      v_n := v_n + 1;
      INSERT INTO workout.lexeme_examples AS t (lexeme_id, sort, sentence_en, sentence_ko, is_primary)
      VALUES (v_id, v_n, x ->> 'sentence_en', x ->> 'sentence_ko',
              coalesce((x ->> 'is_primary')::boolean, false))
      ON CONFLICT (lexeme_id, sort) DO UPDATE SET sentence_en = EXCLUDED.sentence_en,
        sentence_ko = EXCLUDED.sentence_ko, is_primary = EXCLUDED.is_primary, updated_at = now();
    END LOOP;
    DELETE FROM workout.lexeme_examples WHERE lexeme_id = v_id AND sort > v_n;
  END LOOP;

  -- dialogues + lines + distractors
  FOR e IN SELECT * FROM jsonb_array_elements(coalesce(p -> 'dialogues', '[]')) LOOP
    SELECT id INTO v_ref FROM workout.weeks WHERE week_no = (e ->> 'week_no')::int;
    IF v_ref IS NULL THEN
      RAISE EXCEPTION 'dialogue: week % 없음', e ->> 'week_no';
    END IF;
    INSERT INTO workout.dialogues AS t (week_id, title, situation_ko, role_a_name, role_a_desc_ko,
                                        role_b_name, role_b_desc_ko)
    VALUES (v_ref, e ->> 'title', e ->> 'situation_ko', e ->> 'role_a_name', e ->> 'role_a_desc_ko',
            e ->> 'role_b_name', e ->> 'role_b_desc_ko')
    ON CONFLICT (week_id) DO UPDATE SET title = EXCLUDED.title, situation_ko = EXCLUDED.situation_ko,
      role_a_name = EXCLUDED.role_a_name, role_a_desc_ko = EXCLUDED.role_a_desc_ko,
      role_b_name = EXCLUDED.role_b_name, role_b_desc_ko = EXCLUDED.role_b_desc_ko, updated_at = now()
    RETURNING id INTO v_id;
    FOR x IN SELECT * FROM jsonb_array_elements(coalesce(e -> 'lines', '[]')) LOOP
      INSERT INTO workout.dialogue_lines AS t (dialogue_id, seq, speaker, text_en, text_ko, buildup_chunks)
      VALUES (v_id, (x ->> 'seq')::smallint, x ->> 'speaker', x ->> 'text_en', x ->> 'text_ko',
              workout_admin._arr(x -> 'buildup_chunks'))
      ON CONFLICT (dialogue_id, seq) DO UPDATE SET speaker = EXCLUDED.speaker,
        text_en = EXCLUDED.text_en, text_ko = EXCLUDED.text_ko,
        buildup_chunks = EXCLUDED.buildup_chunks, updated_at = now()
      RETURNING id INTO v_ref2;
      v_n := 0;
      FOR v_ref IN SELECT NULL::uuid FROM jsonb_array_elements(coalesce(x -> 'distractors', '[]')) LOOP
        v_n := v_n + 1;
        INSERT INTO workout.dialogue_distractors AS t (dialogue_line_id, sort, text_en)
        VALUES (v_ref2, v_n, x -> 'distractors' ->> (v_n - 1))
        ON CONFLICT (dialogue_line_id, sort) DO UPDATE SET text_en = EXCLUDED.text_en;
      END LOOP;
      DELETE FROM workout.dialogue_distractors WHERE dialogue_line_id = v_ref2 AND sort > v_n;
    END LOOP;
    DELETE FROM workout.dialogue_lines l WHERE l.dialogue_id = v_id
      AND l.seq NOT IN (SELECT (y ->> 'seq')::int FROM jsonb_array_elements(coalesce(e -> 'lines', '[]')) y);
  END LOOP;

  -- patterns + cues
  FOR e IN SELECT * FROM jsonb_array_elements(coalesce(p -> 'patterns', '[]')) LOOP
    SELECT l.id INTO v_ref FROM workout.dialogue_lines l
      JOIN workout.dialogues g ON g.id = l.dialogue_id JOIN workout.weeks w ON w.id = g.week_id
      WHERE w.week_no = (e ->> 'source_week')::int AND l.seq = (e ->> 'source_line_seq')::int;
    INSERT INTO workout.patterns AS t (code, template_en, meaning_ko, source_line_id, structure_note_ko,
      model_en, model_ko, question_en, question_ko, negative_en, negative_ko)
    VALUES (e ->> 'code', e ->> 'template_en', e ->> 'meaning_ko', v_ref, e ->> 'structure_note_ko',
            e ->> 'model_en', e ->> 'model_ko', e ->> 'question_en', e ->> 'question_ko',
            e ->> 'negative_en', e ->> 'negative_ko')
    ON CONFLICT (code) DO UPDATE SET template_en = EXCLUDED.template_en,
      meaning_ko = EXCLUDED.meaning_ko, source_line_id = EXCLUDED.source_line_id,
      structure_note_ko = EXCLUDED.structure_note_ko, model_en = EXCLUDED.model_en,
      model_ko = EXCLUDED.model_ko, question_en = EXCLUDED.question_en,
      question_ko = EXCLUDED.question_ko, negative_en = EXCLUDED.negative_en,
      negative_ko = EXCLUDED.negative_ko, updated_at = now()
    RETURNING id INTO v_id;
    v_n := 0;
    FOR x IN SELECT * FROM jsonb_array_elements(coalesce(e -> 'cues', '[]')) LOOP
      v_n := v_n + 1;
      v_ref := NULL;
      IF x ->> 'lexeme_code' IS NOT NULL THEN
        SELECT id INTO v_ref FROM workout.lexemes WHERE code = x ->> 'lexeme_code';
      END IF;
      INSERT INTO workout.pattern_cues AS t (pattern_id, sort, cue_en, answer_en, answer_ko, lexeme_id)
      VALUES (v_id, v_n, x ->> 'cue_en', x ->> 'answer_en', x ->> 'answer_ko', v_ref)
      ON CONFLICT (pattern_id, sort) DO UPDATE SET cue_en = EXCLUDED.cue_en,
        answer_en = EXCLUDED.answer_en, answer_ko = EXCLUDED.answer_ko, lexeme_id = EXCLUDED.lexeme_id;
    END LOOP;
    DELETE FROM workout.pattern_cues WHERE pattern_id = v_id AND sort > v_n;
  END LOOP;

  -- days + 연결 표
  FOR e IN SELECT * FROM jsonb_array_elements(coalesce(p -> 'days', '[]')) LOOP
    SELECT id INTO v_ref FROM workout.weeks WHERE week_no = (e ->> 'week_no')::int;
    IF v_ref IS NULL THEN
      RAISE EXCEPTION 'day %: week % 없음', e ->> 'code', e ->> 'week_no';
    END IF;
    INSERT INTO workout.days AS t (code, week_id, day_no, type, is_ready)
    VALUES (e ->> 'code', v_ref, (e ->> 'day_no')::smallint, e ->> 'type',
            coalesce((e ->> 'is_ready')::boolean, false))
    ON CONFLICT (code) DO UPDATE SET week_id = EXCLUDED.week_id, day_no = EXCLUDED.day_no,
      type = EXCLUDED.type, is_ready = EXCLUDED.is_ready, updated_at = now()
    RETURNING id INTO v_id;

    DELETE FROM workout.day_lexemes WHERE day_id = v_id;
    DELETE FROM workout.day_patterns WHERE day_id = v_id;
    DELETE FROM workout.day_segments WHERE day_id = v_id;
    DELETE FROM workout.day_ted WHERE day_id = v_id;
    DELETE FROM workout.day_dialogue_lines WHERE day_id = v_id;
    DELETE FROM workout.day_prompts WHERE day_id = v_id;

    INSERT INTO workout.day_lexemes (day_id, lexeme_id, sort, is_new)
    SELECT v_id, l.id, c.ord, NOT coalesce(c.code = ANY (workout_admin._arr(e -> 'review_lexeme_codes')), false)
    FROM jsonb_array_elements_text(coalesce(e -> 'lexeme_codes', '[]')) WITH ORDINALITY AS c(code, ord)
    JOIN workout.lexemes l ON l.code = c.code
    ON CONFLICT DO NOTHING;

    INSERT INTO workout.day_patterns (day_id, pattern_id, sort)
    SELECT v_id, pt.id, c.ord
    FROM jsonb_array_elements_text(coalesce(e -> 'pattern_codes', '[]')) WITH ORDINALITY AS c(code, ord)
    JOIN workout.patterns pt ON pt.code = c.code
    ON CONFLICT DO NOTHING;

    IF jsonb_typeof(e -> 'ted') = 'object' THEN
      SELECT id INTO v_ref2 FROM workout.ted_talks WHERE code = e -> 'ted' ->> 'talk_code';
      IF v_ref2 IS NULL THEN
        RAISE EXCEPTION 'day %: ted_talk % 없음', e ->> 'code', e -> 'ted' ->> 'talk_code';
      END IF;
      INSERT INTO workout.day_ted (day_id, ted_talk_id, listen_start_ms, listen_end_ms)
      VALUES (v_id, v_ref2, (e -> 'ted' ->> 'listen_start_ms')::int, (e -> 'ted' ->> 'listen_end_ms')::int);
      INSERT INTO workout.day_segments (day_id, ted_segment_id, sort)
      SELECT v_id, s.id, c.ord
      FROM jsonb_array_elements_text(coalesce(e -> 'ted' -> 'segment_seqs', '[]')) WITH ORDINALITY AS c(seq, ord)
      JOIN workout.ted_segments s ON s.ted_talk_id = v_ref2 AND s.seq = c.seq::int
      ON CONFLICT DO NOTHING;
    END IF;

    INSERT INTO workout.day_dialogue_lines (day_id, dialogue_line_id, is_new)
    SELECT v_id, l.id, coalesce((a ->> 'is_new')::boolean, false)
    FROM jsonb_array_elements(coalesce(e -> 'line_assignments', '[]')) a
    JOIN workout.dialogue_lines l ON l.seq = (a ->> 'seq')::int
    JOIN workout.dialogues g ON g.id = l.dialogue_id AND g.week_id = v_ref
    ON CONFLICT DO NOTHING;

    IF jsonb_typeof(e -> 'prompts') = 'object' THEN
      INSERT INTO workout.day_prompts (day_id, pronunciation_tip_ko, retell_keywords, retell_guide_ko,
        impromptu_topic_en, impromptu_topic_ko, writing_prompt_ko, writing_prompt_en)
      VALUES (v_id, e -> 'prompts' ->> 'pronunciation_tip_ko',
              coalesce(workout_admin._arr(e -> 'prompts' -> 'retell_keywords'), '{}'),
              e -> 'prompts' ->> 'retell_guide_ko', e -> 'prompts' ->> 'impromptu_topic_en',
              e -> 'prompts' ->> 'impromptu_topic_ko', e -> 'prompts' ->> 'writing_prompt_ko',
              e -> 'prompts' ->> 'writing_prompt_en');
    END IF;
  END LOOP;

  RETURN jsonb_build_object(
    'phases', (SELECT count(*) FROM workout.phases),
    'weeks', (SELECT count(*) FROM workout.weeks),
    'days', (SELECT count(*) FROM workout.days),
    'ready_days', (SELECT count(*) FROM workout.days WHERE is_ready),
    'lexemes', (SELECT count(*) FROM workout.lexemes),
    'lexeme_examples', (SELECT count(*) FROM workout.lexeme_examples),
    'dialogues', (SELECT count(*) FROM workout.dialogues),
    'dialogue_lines', (SELECT count(*) FROM workout.dialogue_lines),
    'patterns', (SELECT count(*) FROM workout.patterns),
    'pattern_cues', (SELECT count(*) FROM workout.pattern_cues),
    'ted_talks', (SELECT count(*) FROM workout.ted_talks),
    'ted_segments', (SELECT count(*) FROM workout.ted_segments));
END;
$$;

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA workout_admin FROM PUBLIC;
"""


def upgrade() -> None:
    op.execute(LOAD_SEED)


def downgrade() -> None:
    op.execute("DROP SCHEMA IF EXISTS workout_admin CASCADE;")
