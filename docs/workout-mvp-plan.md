# workout 앱 MVP 작업 계획서 (서브에이전트 공통 약속)

> 모든 담당자는 작업 전에 이 문서, 루트 `CLAUDE.md`, `docs/PRD.md`(v1.2)를 읽는다.
> 이 문서는 **담당 범위와 인터페이스 약속**이다. 약속을 바꿔야 하면 바꾼 담당자가 이 문서의 해당 부분을 고치고, 최종 보고에 그 사실을 적는다.

## 0. 이번 MVP 범위

PRD v1.2 중 **핵심 학습 루프**를 만든다.

- **포함**:
  - 웰컴/회원가입/로그인(공장 Auth 사용) → 온보딩
  - 홈(주간 스트릭, 오늘 세션) → 커리큘럼(24주 목록·주차 상세)
  - 하루 세션 3단계 14스텝(S1–S14) → 세션 완료
  - 주간 말하기 점검(Day 6)
  - 단어장·복습 퀴즈(Leitner)
  - 기록 탭(지난 학습 기록 목록 + 통계)
  - 프로필/설정, **계정 삭제**, **개인정보처리방침 문서**
- **이번에는 제외**(PRD에는 있음):
  - ~~월간·최종 말하기 평가(F22)와 수료 화면~~ → 마이그레이션 0008로 추가됨(docs/workout-api.md 6-1절)
  - 녹음 보관함 전용 화면(F25). 녹음 파일 저장·재생은 각 스텝 안에서 한다.
  - Shorebird 릴리스
- 사용자 요청의 "운동 기록 저장 → 지난 기록·통계"는 이 앱에서 **"학습 세션 완료 기록 저장 → 기록 탭(지난 기록·통계)"**를 뜻한다.
- **콘텐츠 범위**: 800단어 전체, 24주 Unit 목록 전체, **1주차 전체**(학습일 5일 + 주간 점검). 2–4주차는 시간이 되면 채운다. 콘텐츠가 없는 Day는 `is_ready=false`("준비 중")로 둔다.

## 1. 공장 규칙 요약 (CLAUDE.md가 우선)

- 공통으로 쓸 수 있는 것은 `packages/`에 둔다.
  - `factory_ui`: 범용 위젯
  - `factory_data`: 범용 데이터 처리(계정 삭제, 프로필 등)
  - `factory_core`: 유틸
- 영어 학습 전용인 것은 `apps/workout/`에 둔다. 앱끼리 서로 참조하지 않는다.
- Python 작업은 모두 루트 uv 가상환경에서 한다. 실행은 `uv run --package factory-api|factory-db ...`이고, melos는 `dart run melos ...`로 부른다.
- 로컬 DB는 `app_factory_postgres`(포트 54329)이고 이미 떠 있다. API 서버는 8080에서 실행 중이다(필요하면 재시작해도 된다).
- 비밀값은 `.env`에만 둔다. `.env`는 이미 채워져 있으니 **읽기만** 한다.
- **git commit/push는 하지 않는다**(코디네이터가 한다). **에뮬레이터는 실행하지 않는다**(코디네이터가 사용자 확인을 받은 뒤에 한다).
- 다른 담당자의 폴더는 건드리지 않는다. 꼭 필요하면 최종 보고에 "요청 사항"으로 적는다.

## 2. 담당과 소유 폴더

| 담당 | 소유(수정 가능) | 산출물 |
|---|---|---|
| **DB·API** | `db/migrations/`, `db/seed_loader.py`(또는 `db/seed/load.py`), `db/tests/test_workout_*.py`(본인 기능 테스트), `backend/`, 루트 `pubspec.yaml`의 `scripts:`(db:seed 등 추가만) | `workout` 스키마, DB 함수, RLS, 시드 적재기, Data API, 서버 테스트 |
| **콘텐츠** | `db/seed/workout/**` (JSON) | 800단어, 24주 Unit, 1주차 콘텐츠(아래 4절 형식) |
| **앱 데이터** | `packages/data/`, `packages/core/`, `apps/workout/lib/src/data/**`, `apps/workout/test/data/**` | 모델, 저장소(Repository), Riverpod provider |
| **앱 화면** | `packages/ui/`, `apps/workout/` 중 `lib/src/data/` 이외 전부(pubspec, android/ios 설정 포함) | 화면, 라우팅, 오디오(TTS·녹음·YouTube) |
| **테스트** | `db/tests/test_security_workout.py`, `backend/tests/test_workout_flow.py`, `apps/workout/integration_test/**` | 교차 보안 테스트, 통합 테스트, 전체 테스트 실행 보고 |
| **문서** | `docs/privacy-policy.md`, `docs/account-deletion.md` | 개인정보처리방침, 계정 삭제 안내 |

## 3. DB 원칙 (DB·API 담당)

- 앱 전용 표는 `workout` 스키마에 둔다. 마이그레이션은 `0002` 이후 번호로 만들고, `db/migrations/script.py.mako` 템플릿을 따른다.
- **콘텐츠 표**(phases, weeks, days, lexemes, dialogues, patterns, ted …):
  - RLS 정책은 `USING (auth.uid() IS NOT NULL)`이다(로그인한 사람만 읽기).
  - API 계정에는 `GRANT SELECT`만 준다. 쓰기는 시드 적재기(관리자 계정)만 한다.
- **사용자 표**(progress, lexeme_state, speaking_logs, recall, journal, quiz, weekly_checks, settings …):
  - RLS 정책은 `USING (user_id = auth.uid())`이다. API 계정에는 **`GRANT SELECT`만** 준다.
  - **INSERT/UPDATE/DELETE 권한은 주지 않는다.** 저장은 `workout.*` DB 함수(SECURITY DEFINER, `SET search_path`, 내부에서 `auth.uid()`로 본인 확인 + 입력값 검증 + 완료 판정 + 순서 규칙)로만 한다.
  - API 계정에는 그 함수들의 `EXECUTE`만 준다.
- 기존 `core.profiles`에 있는 직접 UPDATE 권한은 회수한다. 대신 `core.update_my_profile(display_name)` 함수를 만든다.
- **계정 삭제**: `auth.delete_my_account()` 함수(SECURITY DEFINER)가 `auth.uid()` 본인의 `auth.users` 행을 지운다. 관련 데이터는 cascade로 함께 지워진다.
- 완료 판정, 단계 순서, Leitner, 스트릭 규칙은 PRD 2.5, 2.8, 6.1을 따른다. 판정은 DB 함수가 하고, 서버는 결과를 그대로 전달한다.

## 4. 시드 JSON 형식 (콘텐츠 ↔ DB·API 약속)

위치는 `db/seed/workout/`이다. 모든 `code`는 유일하고, 다른 파일은 `code`로 참조한다.

```
phases.json     [{code:"P1", title, description, week_from, week_to, target_level, can_do:[..3], rubric_threshold, subtitle_default:"ko|en|off"}]
weeks.json      [{week_no, phase_code, unit_title, situation_ko, can_do:[2-3], ted_talk_code|null, assessment:"none|monthly|final"}]   # 24개
lexemes.json    [{code:"w0001", kind:"word|expression", text, ipa|null, pos|null, meaning_ko, level:1|2|3|null, freq_rank|null, topic|null,
                  examples:[{sentence_en, sentence_ko, is_primary:true}]}]                                                       # 단어 800(w0001–w0800) + 표현 480(x0001–x0480, kind=expression, pos="phrase", level=null, 13–24주 학습일 8개씩). 대표 예문 정확히 1개(표현은 예문에 표현 그대로 포함 — 빈칸 문제용)
ted_talks.json  [{code, title, speaker, youtube_id, duration_sec, level,
                  segments:[{seq, start_ms, end_ms, hint_ko, is_benchmark}]}]
dialogues/W01.json {week_no, title, situation_ko, role_a_name, role_a_desc_ko, role_b_name, role_b_desc_ko,
                    lines:[{seq, speaker:"A|B", text_en, text_ko, buildup_chunks:[..]|null, distractors:[3개]}]}             # 10–12줄
interview_questions.json [{code, phase_code|null, kind:"anchor|phase|followup", text_en, text_ko, sort}]          # anchor 정확히 3, 평가 회차당 phase 2개 이상, 최종이 있으면 followup 3
patterns.json   [{code, template_en, meaning_ko, source_week, source_line_seq, structure_note_ko, model_en, model_ko,
                  question_en, question_ko, negative_en, negative_ko,
                  cues:[{cue_en, answer_en, answer_ko, lexeme_code|null}]}]                                                   # 큐 5개 이상
days/W01D1.json {code, week_no, day_no, type:"study|weekly_check|monthly_assessment|final_assessment|rest", is_ready,
                 lexeme_codes:[..], new_line_seqs:[..], pattern_codes:[3개],
                 ted:{talk_code, listen_start_ms, listen_end_ms, segment_seqs:[10개]},
                 prompts:{pronunciation_tip_ko, retell_keywords:[5-8], retell_guide_ko, impromptu_topic_en, impromptu_topic_ko,
                          writing_prompt_ko, writing_prompt_en|null}}
```

- 13주차 이후 학습일의 `lexeme_codes`는 신규 표현 8개 + 복습 단어(최대 7개)이고, 복습 단어는 `review_lexeme_codes`에도 넣어 `is_new=false`로 적재한다.
- 학습일이 아닌 Day는 `lexeme_codes`, `ted`, `prompts`를 생략할 수 있다.
- `days/`에는 **24주 × 7일 = 168개 파일을 모두** 만든다. 콘텐츠가 없는 Day는 `is_ready:false`와 최소 필드(code, week_no, day_no, type)만 넣는다.
- **저작권**:
  - `ref/` PDF의 예문을 그대로 베끼지 않는다. 단어 목록과 뜻은 교육과정 기본 어휘를 쓰고, 예문은 직접 쓴다.
  - TED 스크립트 원문은 저장하지 않는다. 한국어 의미 힌트만 직접 쓴다.
  - `youtube_id`는 TED 공식 채널에서 웹으로 **확인한 값만** 쓴다. 확인하지 못하면 `null`로 두고 보고한다.

## 5. Data API 약속 (DB·API ↔ 앱 데이터)

- 공통 API는 `/v1`이고, workout 전용 API는 `/v1/workout`이다. 에러 형식은 `{"error":{"code","message"}}`이다.
- 정확한 요청·응답 모양은 DB·API 담당이 만든 FastAPI `/openapi.json`이 최종 기준이다. 앱 데이터 담당은 먼저 아래 약속대로 만들고, 서버가 나오면 `/openapi.json`과 맞춘다.

**공통 API**

| 메서드 | 경로 | 응답·설명 |
|---|---|---|
| PATCH | `/v1/me/profile` | `{display_name}` → `ProfileOut` (DB 함수 경유로 변경) |
| DELETE | `/v1/me` | 204. 계정과 데이터 영구 삭제. 앱은 토큰을 지우고 웰컴 화면으로 |

**workout 전용 API** (`/v1/workout`. 실제 구현 기준 — 요청·응답 예시 전체는 `docs/workout-api.md`)

| 메서드 | 경로 | 응답·설명 |
|---|---|---|
| GET/PUT | `/settings` | `{nickname, subtitle_pref:"auto\|ko\|en\|off", tts_rate, drill_auto, gap_factor, timezone, onboarded, onboarded_at}`. PUT은 **보낸 필드만** 바뀐다(`onboarded:true`로 온보딩 완료) |
| GET | `/home` | `{nickname, onboarded, current_day:{code,week_no,day_no,type,is_ready,unit_title,phase_code}\|null, week_checks:[{date,done}×7(월–일)], streak:{current,longest}, today:{day_code,steps_done,steps_total:14,next_step,stages:[{stage,done,total}]}\|null, review_due_count, ted:{title,speaker,youtube_id}\|null, today_words:[{id,text,meaning_ko}], last_test:{day_code,score,passed}\|null, dialogue:{week_no,learned_lines,total_lines}\|null}` |
| GET | `/curriculum` | `{current_week_no, phases:[{code,title,description,target_level,can_do,week_from,week_to,weeks:[{week_no,unit_title,ted_title,status:"locked\|in_progress\|done",progress_pct,assessment,is_ready}]}]}` |
| GET | `/weeks/{week_no}` | `{week_no,phase_code,unit_title,situation_ko,can_do,assessment,status,progress_pct,ted, days:[{code,day_no,type,status:"done\|current\|locked\|rest",is_ready,steps_done,test_score,completed_at}], dialogue:{title,situation_ko,total_lines,revealed_lines:[..]}\|null, weekly_check:{..}\|null}` |
| GET | `/days/{code}[?preview=true]` | `{day:{id,code,week_no,day_no,type,is_ready,status,unit_title,situation_ko,phase_code,subtitle_default,completion_mode,roleplay_text_mode,started_at,completed_at,preview}, lexemes:[{id,code,kind,text,ipa,pos,meaning_ko,is_new,example:{en,ko},self_mark,box}], patterns:[{id,code,template_en,…,source_line,cues:[..]}], dialogue:{id,title,…,total_lines,lines:[{id,seq,speaker,text_en,text_ko,buildup_chunks,is_new}]}, ted:{talk,listen_start_ms,listen_end_ms,segments:[{id,seq,start_ms,end_ms,hint_ko}]}, prompts, steps:[{step,no,stage,state,active_sec,completed_at,locked}], journal, recall:[..], speaking_logs:[..]}`. `dialogue.lines`는 **오늘까지 공개된 줄만**(`unlocked` 필드 없음). 미래 Day 403 `DAY_LOCKED`, 준비 중 403 `NOT_READY` |
| POST | `/days/{code}/start` | 멱등 → `{day_code,started_at,completed_at}` |
| PUT | `/days/{code}/steps/{step}` | `{state, active_sec_delta, client_local_date?}` → `{step,completed,completed_at,state,active_sec,unmet:[..]}`. 순서 위반 409 `STEP_LOCKED` |
| POST | `/days/{code}/speaking-logs` | `{id(uuid), step, ref_type, ref_id, meta, duration_ms, self_rating, self_scores, text_en, recorded_at}` → 201 `{id, created}`. 멱등(같은 id면 판정만 갱신). 주간 점검 Day는 `step: null` |
| PUT | `/days/{code}/recall` | `{items:[{step,ref_id,set_no,result:"correct\|close\|wrong"}]}` → `{saved}` |
| PUT | `/days/{code}/journal` | `{body_en,unknown_notes,ted_notes}` → `{sentence_count,used_lexeme_ids}` |
| POST | `/days/{code}/final-test` | 201 `{quiz_id, kind:"daily_final", total, items:[{id,seq,item_type,qtype,ref_id,prompt,prompt_ko,audio_text,choices:[4]}]}` (정답 위치 없음) |
| POST | `/quizzes` | `{kind:"srs\|weekly", week_no?}` → 201, 위와 같은 모양. 복습할 단어 없으면 409 `NOTHING_TO_REVIEW` |
| POST | `/quizzes/{id}/answers` | `{item_id, chosen_index}` → `{item_id,is_correct,correct_index,box_before,box_after}` (멱등. `correct_index` = 답한 그 문항의 정답 위치만) |
| POST | `/quizzes/{id}/finish` | `{quiz_id,total,correct,score,passed}` (멱등) |
| GET | `/quizzes/{id}/review` | 끝낸 본인 퀴즈의 `{items:[{item_id,prompt,choices,chosen_index,is_correct,correct_index,correct_text,explanation}]}`. 안 끝났으면 409 `QUIZ_NOT_FINISHED` |
| GET/POST/PUT | `/weeks/{n}/assessment` | 월간·최종 평가 화면 데이터 / 시작(멱등) / 루브릭 저장·Day 6 완료. 409 `NOT_ASSESSMENT`·`CHECK_INCOMPLETE` |
| GET | `/assessments` | 평가 회차 목록 + `graduated_at` + `review_recommended` |
| POST | `/days/{code}/complete` | `{client_local_date}` → `{day_code,completed_at,completed_local_date,newly_completed,next_day_code,streak}`. 14스텝 미완료면 409 `STEP_INCOMPLETE` |
| PUT | `/weeks/{week_no}/weekly-check` | `{recitation_rating, roleplay_ratings:{A,B}, quiz_id, can_do_results, next_goal, client_local_date}` → `{week_no,day_code,completed_at,newly_completed,streak}`. 조건 미충족 409 `CHECK_INCOMPLETE` |
| GET | `/lexemes?kind&level&status&q&page&page_size` | status = `new\|learned\|unknown\|mastered\|due` → `{items:[{id,code,kind,text,meaning_ko,pos,level,box,self_mark,next_review_on,status}], total, page, next_page}` |
| GET | `/lexemes/{id}` | `{…, examples:[{en,ko,is_primary}], state:{box,self_mark,first_learned_on,last_reviewed_on,next_review_on,fully_mastered,correct_count,wrong_count}\|null, dialogue_lines:[..]}` |
| PATCH | `/lexemes/{id}/mark` | `{mark:"known\|unknown"}` → `{lexeme_id,self_mark}` |
| GET | `/stats` | `{streak_current, streak_longest, total_active_sec, total_speaking_sec, mastered_words, learned_words, overlearn_total, dialogues_memorized, completed_days, test_avg, test_pass_rate, completed_dates:[..], recent_tests:[{day_code,score}]}` |
| GET | `/history?page` | `{items:[{day_code,week_no,day_no,type,unit_title,completed_at,completed_local_date,active_sec,test_score,journal_first_line}], page, next_page}` (페이지당 20) |

**step 값**: `word_sound, example_speak, dialogue_mimmem, pattern_drill, ted_shadow, dialogue_roleplay, retell, five_sentences, impromptu, writing, word_sets, pattern_overlearn, ted_recall, final_test`

## 6. 완료 기준 (담당별 공통)

- 자기 영역의 테스트를 추가하고 통과시킨다.
  - Dart: `dart run melos run analyze`, `dart run melos run test`
  - DB: `dart run melos run db:test`
  - 서버: `dart run melos run api:test`
- 최종 보고는 한국어로 쓴다. 담을 내용은 만든 것, 바꾼 파일, 테스트 결과(명령과 통과 수), 남은 문제, 다른 담당에게 요청할 것이다.
