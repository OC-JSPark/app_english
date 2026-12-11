"""workout 스키마: 콘텐츠 표 + 사용자 학습 표 + RLS·권한

Revision ID: 0003
Revises: 0002
Create Date: 2026-12-11

공장 규칙 (CLAUDE.md 참고):
- 새 표는 자동으로 RLS가 켜지고 아무 권한도 없다. 필요한 권한만 GRANT로 직접 연다.
- 사용자 데이터 표에는 반드시 user_id 컬럼 + `user_id = auth.uid()` 정책을 만든다.
- 이 파일을 만든 뒤 db/tests에 보안 테스트를 추가한다.

권한 원칙 (docs/workout-mvp-plan.md 3절)
- 콘텐츠 표: 로그인한 사용자만 읽기(USING auth.uid() IS NOT NULL), API 계정은 SELECT만.
  쓰기는 시드 적재기(관리자 계정, workout_admin.load_seed)만 한다.
- 사용자 표: 본인 행만 읽기(USING user_id = auth.uid()), API 계정은 SELECT만.
  INSERT/UPDATE/DELETE 권한은 없다. 저장은 workout.* SECURITY DEFINER 함수(0004)로만 한다.
- quiz_items.correct_index(정답 위치)는 컬럼 권한에서 빼서 API 계정이 미리 볼 수 없다.
"""

from collections.abc import Sequence

from alembic import op
from settings import role_name

revision: str = "0003"
down_revision: str | Sequence[str] | None = "0002"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

CONTENT_TABLES = (
    "phases",
    "ted_talks",
    "ted_segments",
    "weeks",
    "days",
    "dialogues",
    "dialogue_lines",
    "day_dialogue_lines",
    "dialogue_distractors",
    "lexemes",
    "lexeme_examples",
    "day_lexemes",
    "patterns",
    "pattern_cues",
    "day_patterns",
    "day_ted",
    "day_segments",
    "day_prompts",
)

# quiz_items는 컬럼 권한을 따로 준다(정답 제외).
USER_TABLES = (
    "user_settings",
    "user_day_progress",
    "user_step_progress",
    "user_lexeme_state",
    "user_speaking_logs",
    "user_recall_results",
    "journal_entries",
    "quiz_sessions",
    "quiz_items",
    "quiz_answers",
    "weekly_checks",
)

STEPS = (
    "'word_sound','example_speak','dialogue_mimmem','pattern_drill','ted_shadow',"
    "'dialogue_roleplay','retell','five_sentences','impromptu','writing',"
    "'word_sets','pattern_overlearn','ted_recall','final_test'"
)


def upgrade() -> None:
    api = role_name("APP_API_DB_USER")

    # ── 스키마 ────────────────────────────────────────────────
    op.execute(
        f"""
        CREATE SCHEMA workout;
        REVOKE ALL ON SCHEMA workout FROM PUBLIC;
        GRANT USAGE ON SCHEMA workout TO {api};
        """
    )

    # ── 콘텐츠 표 (시드로 적재, 읽기 전용) ──────────────────────
    op.execute(
        """
        CREATE TABLE workout.phases (
          id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
          code             text NOT NULL UNIQUE CHECK (code ~ '^P[0-9]+$'),
          title            text NOT NULL,
          description      text,
          week_from        smallint NOT NULL CHECK (week_from BETWEEN 1 AND 24),
          week_to          smallint NOT NULL CHECK (week_to BETWEEN 1 AND 24),
          target_level     text,
          can_do           text[] NOT NULL DEFAULT '{}',
          rubric_threshold numeric(2,1),
          subtitle_default text NOT NULL DEFAULT 'ko' CHECK (subtitle_default IN ('ko','en','off')),
          created_at       timestamptz NOT NULL DEFAULT now(),
          updated_at       timestamptz NOT NULL DEFAULT now(),
          CHECK (week_from <= week_to)
        );

        CREATE TABLE workout.ted_talks (
          id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
          code          text NOT NULL UNIQUE,
          title         text NOT NULL,
          speaker       text NOT NULL,
          youtube_id    text,
          duration_sec  int CHECK (duration_sec > 0),
          level         smallint,
          thumbnail_url text,
          created_at    timestamptz NOT NULL DEFAULT now(),
          updated_at    timestamptz NOT NULL DEFAULT now()
        );

        CREATE TABLE workout.ted_segments (
          id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
          ted_talk_id  uuid NOT NULL REFERENCES workout.ted_talks(id) ON DELETE CASCADE,
          seq          int NOT NULL CHECK (seq >= 1),
          start_ms     int NOT NULL CHECK (start_ms >= 0),
          end_ms       int NOT NULL,
          hint_ko      text NOT NULL CHECK (length(hint_ko) > 0),
          is_benchmark boolean NOT NULL DEFAULT false,
          created_at   timestamptz NOT NULL DEFAULT now(),
          updated_at   timestamptz NOT NULL DEFAULT now(),
          UNIQUE (ted_talk_id, seq),
          CHECK (end_ms > start_ms)
        );

        CREATE TABLE workout.weeks (
          id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
          week_no      smallint NOT NULL UNIQUE CHECK (week_no BETWEEN 1 AND 24),
          phase_id     uuid NOT NULL REFERENCES workout.phases(id) ON DELETE CASCADE,
          unit_title   text NOT NULL,
          situation_ko text,
          can_do       text[] NOT NULL DEFAULT '{}',
          ted_talk_id  uuid REFERENCES workout.ted_talks(id) ON DELETE SET NULL,
          assessment   text NOT NULL DEFAULT 'none' CHECK (assessment IN ('none','monthly','final')),
          created_at   timestamptz NOT NULL DEFAULT now(),
          updated_at   timestamptz NOT NULL DEFAULT now()
        );

        CREATE TABLE workout.days (
          id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
          code       text NOT NULL UNIQUE CHECK (code ~ '^W[0-9]{2}D[1-7]$'),
          week_id    uuid NOT NULL REFERENCES workout.weeks(id) ON DELETE CASCADE,
          day_no     smallint NOT NULL CHECK (day_no BETWEEN 1 AND 7),
          type       text NOT NULL CHECK (type IN
                       ('study','weekly_check','monthly_assessment','final_assessment','rest')),
          is_ready   boolean NOT NULL DEFAULT false,
          created_at timestamptz NOT NULL DEFAULT now(),
          updated_at timestamptz NOT NULL DEFAULT now(),
          UNIQUE (week_id, day_no)
        );

        CREATE TABLE workout.dialogues (
          id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
          week_id        uuid NOT NULL UNIQUE REFERENCES workout.weeks(id) ON DELETE CASCADE,
          title          text NOT NULL,
          situation_ko   text,
          role_a_name    text,
          role_a_desc_ko text,
          role_b_name    text,
          role_b_desc_ko text,
          created_at     timestamptz NOT NULL DEFAULT now(),
          updated_at     timestamptz NOT NULL DEFAULT now()
        );

        CREATE TABLE workout.dialogue_lines (
          id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
          dialogue_id    uuid NOT NULL REFERENCES workout.dialogues(id) ON DELETE CASCADE,
          seq            smallint NOT NULL CHECK (seq BETWEEN 1 AND 20),
          speaker        text NOT NULL CHECK (speaker IN ('A','B')),
          text_en        text NOT NULL,
          text_ko        text NOT NULL,
          buildup_chunks text[],
          created_at     timestamptz NOT NULL DEFAULT now(),
          updated_at     timestamptz NOT NULL DEFAULT now(),
          UNIQUE (dialogue_id, seq)
        );

        CREATE TABLE workout.day_dialogue_lines (
          day_id           uuid NOT NULL REFERENCES workout.days(id) ON DELETE CASCADE,
          dialogue_line_id uuid NOT NULL REFERENCES workout.dialogue_lines(id) ON DELETE CASCADE,
          is_new           boolean NOT NULL DEFAULT false,
          PRIMARY KEY (day_id, dialogue_line_id)
        );

        CREATE TABLE workout.dialogue_distractors (
          id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
          dialogue_line_id uuid NOT NULL REFERENCES workout.dialogue_lines(id) ON DELETE CASCADE,
          sort             smallint NOT NULL,
          text_en          text NOT NULL,
          UNIQUE (dialogue_line_id, sort)
        );

        CREATE TABLE workout.lexemes (
          id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
          code       text NOT NULL UNIQUE,
          kind       text NOT NULL CHECK (kind IN ('word','expression')),
          text       text NOT NULL,
          ipa        text,
          pos        text,
          meaning_ko text NOT NULL,
          level      smallint CHECK (level IN (1,2,3)),
          freq_rank  int,
          topic      text,
          created_at timestamptz NOT NULL DEFAULT now(),
          updated_at timestamptz NOT NULL DEFAULT now()
        );
        CREATE INDEX lexemes_text_idx ON workout.lexemes (lower(text));

        CREATE TABLE workout.lexeme_examples (
          id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
          lexeme_id   uuid NOT NULL REFERENCES workout.lexemes(id) ON DELETE CASCADE,
          sort        smallint NOT NULL,
          sentence_en text NOT NULL,
          sentence_ko text NOT NULL,
          is_primary  boolean NOT NULL DEFAULT false,
          created_at  timestamptz NOT NULL DEFAULT now(),
          updated_at  timestamptz NOT NULL DEFAULT now(),
          UNIQUE (lexeme_id, sort)
        );
        -- 단어마다 대표 예문은 최대 1개(정확히 1개인지는 시드 검증이 확인)
        CREATE UNIQUE INDEX lexeme_examples_one_primary
          ON workout.lexeme_examples (lexeme_id) WHERE is_primary;

        CREATE TABLE workout.day_lexemes (
          day_id    uuid NOT NULL REFERENCES workout.days(id) ON DELETE CASCADE,
          lexeme_id uuid NOT NULL REFERENCES workout.lexemes(id) ON DELETE CASCADE,
          sort      smallint NOT NULL,
          is_new    boolean NOT NULL DEFAULT true,
          PRIMARY KEY (day_id, lexeme_id)
        );

        CREATE TABLE workout.patterns (
          id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
          code              text NOT NULL UNIQUE,
          template_en       text NOT NULL,
          meaning_ko        text NOT NULL,
          source_line_id    uuid REFERENCES workout.dialogue_lines(id) ON DELETE SET NULL,
          structure_note_ko text,
          model_en          text NOT NULL,
          model_ko          text NOT NULL,
          question_en       text NOT NULL,
          question_ko       text NOT NULL,
          negative_en       text NOT NULL,
          negative_ko       text NOT NULL,
          created_at        timestamptz NOT NULL DEFAULT now(),
          updated_at        timestamptz NOT NULL DEFAULT now()
        );

        CREATE TABLE workout.pattern_cues (
          id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
          pattern_id uuid NOT NULL REFERENCES workout.patterns(id) ON DELETE CASCADE,
          sort       smallint NOT NULL,
          cue_en     text NOT NULL,
          answer_en  text NOT NULL,
          answer_ko  text NOT NULL,
          lexeme_id  uuid REFERENCES workout.lexemes(id) ON DELETE SET NULL,
          UNIQUE (pattern_id, sort)
        );

        CREATE TABLE workout.day_patterns (
          day_id     uuid NOT NULL REFERENCES workout.days(id) ON DELETE CASCADE,
          pattern_id uuid NOT NULL REFERENCES workout.patterns(id) ON DELETE CASCADE,
          sort       smallint NOT NULL,
          PRIMARY KEY (day_id, pattern_id)
        );

        CREATE TABLE workout.day_ted (
          day_id          uuid PRIMARY KEY REFERENCES workout.days(id) ON DELETE CASCADE,
          ted_talk_id     uuid NOT NULL REFERENCES workout.ted_talks(id) ON DELETE CASCADE,
          listen_start_ms int NOT NULL CHECK (listen_start_ms >= 0),
          listen_end_ms   int NOT NULL,
          CHECK (listen_end_ms > listen_start_ms)
        );

        CREATE TABLE workout.day_segments (
          day_id         uuid NOT NULL REFERENCES workout.days(id) ON DELETE CASCADE,
          ted_segment_id uuid NOT NULL REFERENCES workout.ted_segments(id) ON DELETE CASCADE,
          sort           smallint NOT NULL,
          PRIMARY KEY (day_id, ted_segment_id)
        );

        CREATE TABLE workout.day_prompts (
          day_id                uuid PRIMARY KEY REFERENCES workout.days(id) ON DELETE CASCADE,
          pronunciation_tip_ko  text,
          retell_keywords       text[] NOT NULL DEFAULT '{}',
          retell_guide_ko       text,
          impromptu_topic_en    text,
          impromptu_topic_ko    text,
          writing_prompt_ko     text,
          writing_prompt_en     text
        );
        """
    )

    # ── 사용자 학습 표 ───────────────────────────────────────────
    op.execute(
        f"""
        CREATE TABLE workout.user_settings (
          user_id       uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
          nickname      text CHECK (length(nickname) BETWEEN 1 AND 12),
          subtitle_pref text NOT NULL DEFAULT 'auto' CHECK (subtitle_pref IN ('auto','ko','en','off')),
          tts_rate      numeric(3,2) NOT NULL DEFAULT 1.00 CHECK (tts_rate BETWEEN 0.50 AND 2.00),
          drill_auto    boolean NOT NULL DEFAULT false,
          gap_factor    numeric(3,2) NOT NULL DEFAULT 1.50 CHECK (gap_factor BETWEEN 1.00 AND 3.00),
          timezone      text NOT NULL DEFAULT 'Asia/Seoul',
          onboarded_at  timestamptz,
          created_at    timestamptz NOT NULL DEFAULT now(),
          updated_at    timestamptz NOT NULL DEFAULT now()
        );

        CREATE TABLE workout.user_day_progress (
          user_id              uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
          day_id               uuid NOT NULL REFERENCES workout.days(id) ON DELETE CASCADE,
          started_at           timestamptz NOT NULL DEFAULT now(),
          completed_at         timestamptz,
          completed_local_date date,
          total_active_sec     int NOT NULL DEFAULT 0,
          best_test_score      smallint,
          test_passed          boolean NOT NULL DEFAULT false,
          PRIMARY KEY (user_id, day_id)
        );
        CREATE INDEX user_day_progress_date_idx
          ON workout.user_day_progress (user_id, completed_local_date);

        CREATE TABLE workout.user_step_progress (
          user_id      uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
          day_id       uuid NOT NULL REFERENCES workout.days(id) ON DELETE CASCADE,
          step         text NOT NULL CHECK (step IN ({STEPS})),
          state        jsonb NOT NULL DEFAULT '{{}}',
          active_sec   int NOT NULL DEFAULT 0,
          completed_at timestamptz,
          updated_at   timestamptz NOT NULL DEFAULT now(),
          PRIMARY KEY (user_id, day_id, step)
        );

        CREATE TABLE workout.user_lexeme_state (
          user_id          uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
          lexeme_id        uuid NOT NULL REFERENCES workout.lexemes(id) ON DELETE CASCADE,
          box              smallint CHECK (box BETWEEN 0 AND 5),   -- NULL = 아직 배우지 않음(표시만 함)
          first_learned_on date,
          last_reviewed_on date,
          next_review_on   date,                                  -- NULL = 복습 대상 아님
          mastered_at      timestamptz,                           -- box 5에서 맞힘 = 완전히 익힘
          self_mark        text CHECK (self_mark IN ('known','unknown')),
          correct_count    int NOT NULL DEFAULT 0,
          wrong_count      int NOT NULL DEFAULT 0,
          updated_at       timestamptz NOT NULL DEFAULT now(),
          PRIMARY KEY (user_id, lexeme_id)
        );
        CREATE INDEX user_lexeme_state_due_idx
          ON workout.user_lexeme_state (user_id, next_review_on);

        CREATE TABLE workout.user_speaking_logs (
          id          uuid PRIMARY KEY,                 -- 기기 recordings.id (멱등 키)
          user_id     uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
          day_id      uuid REFERENCES workout.days(id) ON DELETE CASCADE,
          week_id     uuid REFERENCES workout.weeks(id) ON DELETE CASCADE,
          context     text NOT NULL CHECK (context IN ('step','weekly_check','assessment')),
          step        text CHECK (step IN ({STEPS})),
          ref_type    text CHECK (ref_type IN
                        ('lexeme','pattern','segment','dialogue','dialogue_role','question','none')),
          ref_id      uuid,
          meta        jsonb,
          duration_ms int NOT NULL CHECK (duration_ms BETWEEN 1 AND 600000),
          self_rating text CHECK (self_rating IN
                        ('smooth','some_stops','many_stops','success','partial','fail')),
          self_scores jsonb,
          text_en     text CHECK (length(text_en) <= 2000),
          recorded_at timestamptz NOT NULL DEFAULT now(),
          created_at  timestamptz NOT NULL DEFAULT now()
        );
        CREATE INDEX user_speaking_logs_day_idx
          ON workout.user_speaking_logs (user_id, day_id, step);

        CREATE TABLE workout.user_recall_results (
          user_id    uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
          day_id     uuid NOT NULL REFERENCES workout.days(id) ON DELETE CASCADE,
          step       text NOT NULL CHECK (step IN
                       ('example_speak','dialogue_mimmem','word_sets','ted_recall')),
          ref_id     uuid NOT NULL,
          set_no     smallint NOT NULL DEFAULT 1 CHECK (set_no BETWEEN 1 AND 3),
          result     text NOT NULL CHECK (result IN ('correct','close','wrong')),
          updated_at timestamptz NOT NULL DEFAULT now(),
          PRIMARY KEY (user_id, day_id, step, ref_id, set_no)
        );

        CREATE TABLE workout.journal_entries (
          id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
          user_id         uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
          day_id          uuid NOT NULL REFERENCES workout.days(id) ON DELETE CASCADE,
          body_en         text NOT NULL CHECK (length(body_en) <= 5000),
          unknown_notes   text CHECK (length(unknown_notes) <= 2000),
          ted_notes       text CHECK (length(ted_notes) <= 2000),
          retell_outline  text CHECK (length(retell_outline) <= 2000),
          sentence_count  int NOT NULL DEFAULT 0,
          used_lexeme_ids uuid[] NOT NULL DEFAULT '{{}}',
          created_at      timestamptz NOT NULL DEFAULT now(),
          updated_at      timestamptz NOT NULL DEFAULT now(),
          UNIQUE (user_id, day_id)
        );

        CREATE TABLE workout.quiz_sessions (
          id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
          user_id     uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
          kind        text NOT NULL CHECK (kind IN ('daily_final','srs','weekly','monthly')),
          day_id      uuid REFERENCES workout.days(id) ON DELETE CASCADE,
          week_id     uuid REFERENCES workout.weeks(id) ON DELETE CASCADE,
          started_at  timestamptz NOT NULL DEFAULT now(),
          finished_at timestamptz,
          total       int,
          correct     int,
          score       smallint,
          passed      boolean
        );
        CREATE INDEX quiz_sessions_user_idx ON workout.quiz_sessions (user_id, kind, day_id);

        -- 출제한 문항. correct_index(0부터)는 API 계정이 SELECT할 수 없다(컬럼 권한 제외).
        CREATE TABLE workout.quiz_items (
          id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
          quiz_session_id uuid NOT NULL REFERENCES workout.quiz_sessions(id) ON DELETE CASCADE,
          user_id         uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
          seq             smallint NOT NULL,
          item_type       text NOT NULL CHECK (item_type IN ('lexeme','pattern','segment','dialogue_line')),
          ref_id          uuid NOT NULL,
          qtype           text NOT NULL CHECK (qtype IN ('meaning','listen','cloze','pattern_question',
                            'pattern_negative','ted_meaning','dialogue_response')),
          prompt          text NOT NULL,
          prompt_ko       text,
          audio_text      text,
          choices         text[] NOT NULL,
          correct_index   smallint NOT NULL,
          UNIQUE (quiz_session_id, seq)
        );

        CREATE TABLE workout.quiz_answers (
          id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
          quiz_session_id uuid NOT NULL REFERENCES workout.quiz_sessions(id) ON DELETE CASCADE,
          quiz_item_id    uuid NOT NULL UNIQUE REFERENCES workout.quiz_items(id) ON DELETE CASCADE,
          user_id         uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
          chosen_index    smallint NOT NULL,
          is_correct      boolean NOT NULL,
          box_before      smallint,
          box_after       smallint,
          answered_at     timestamptz NOT NULL DEFAULT now()
        );

        CREATE TABLE workout.weekly_checks (
          user_id           uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
          week_id           uuid NOT NULL REFERENCES workout.weeks(id) ON DELETE CASCADE,
          recitation_rating text NOT NULL CHECK (recitation_rating IN ('smooth','some_stops','many_stops')),
          roleplay_ratings  jsonb NOT NULL,
          quiz_session_id   uuid REFERENCES workout.quiz_sessions(id) ON DELETE SET NULL,
          can_do_results    jsonb NOT NULL DEFAULT '{{}}',
          next_goal         text CHECK (length(next_goal) <= 200),
          completed_at      timestamptz NOT NULL DEFAULT now(),
          updated_at        timestamptz NOT NULL DEFAULT now(),
          PRIMARY KEY (user_id, week_id)
        );
        """
    )

    # ── RLS 정책 + 권한 ──────────────────────────────────────────
    stmts = []
    for t in CONTENT_TABLES:
        stmts.append(
            f"CREATE POLICY {t}_read ON workout.{t} FOR SELECT TO {api} "
            f"USING (auth.uid() IS NOT NULL);"
        )
        stmts.append(f"GRANT SELECT ON workout.{t} TO {api};")
    for t in USER_TABLES:
        stmts.append(
            f"CREATE POLICY {t}_own ON workout.{t} FOR SELECT TO {api} "
            f"USING (user_id = auth.uid());"
        )
        if t != "quiz_items":
            stmts.append(f"GRANT SELECT ON workout.{t} TO {api};")
    stmts.append(
        "GRANT SELECT (id, quiz_session_id, user_id, seq, item_type, ref_id, qtype, prompt, "
        f"prompt_ko, audio_text, choices) ON workout.quiz_items TO {api};"
    )
    op.execute("\n".join(stmts))


def downgrade() -> None:
    op.execute("DROP SCHEMA IF EXISTS workout CASCADE;")
