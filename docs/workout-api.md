# workout Data API 예시 (요청·응답 JSON)

> 최종 계약은 서버의 `/openapi.json`(http://localhost:8080/openapi.json, 문서 `/docs`)이다. 이 문서는 예시와 규칙 설명이다.
> 모델 정의: `backend/app/routers/workout/schemas.py`. DB 규칙(완료 판정·순서·Leitner·스트릭): `db/migrations/versions/*_0004_workout_functions.py`.

## 0. 공통

- 모든 경로는 로그인 필수: `Authorization: Bearer <access_token>`. 토큰이 없으면 DB에 가기 전에 401.
- 공통 API는 `/v1`, workout 전용은 `/v1/workout`.
- 에러 형식: `{"error": {"code": "STEP_LOCKED", "message": "앞 스텝을 먼저 끝내 주세요."}}`
- 날짜 `client_local_date`는 `YYYY-MM-DD`(기기 로컬 날짜). 서버는 사용자 timezone(설정, 기본 `Asia/Seoul`) 기준 오늘과 ±1일 이내인지 확인한다.
- id는 모두 uuid 문자열. 시각은 ISO-8601(UTC, `...Z` 또는 `+00:00`).
- 모든 쓰기는 멱등(같은 요청을 다시 보내도 결과가 같음)이다. 단 `POST /days/{code}/final-test`, `POST /quizzes`는 호출할 때마다 새 퀴즈를 만든다.

### 에러 코드

| HTTP | code | 언제 |
|---|---|---|
| 401 | `UNAUTHORIZED`, `INVALID_TOKEN`, `UNAUTHENTICATED` | 토큰 없음/만료 |
| 403 | `DAY_LOCKED` | 아직 열리지 않은(미래) Day, 휴식일 |
| 403 | `NOT_READY` | 지금 차례지만 콘텐츠가 준비 중(`is_ready=false`)인 Day |
| 404 | `NOT_FOUND` | 없는 Day 코드/주차/단어/퀴즈/문항 |
| 409 | `STEP_LOCKED` | 앞 스텝을 끝내지 않고 뒤 스텝을 저장·녹음·출제하려 함 |
| 409 | `STEP_INCOMPLETE` | 14스텝을 다 끝내지 않고 `/complete` |
| 409 | `NOT_STUDY_DAY` | 학습일이 아닌 Day에 스텝 저장·완료 요청 |
| 409 | `NOT_WEEKLY_CHECK` | 그 주 Day 6이 주간 점검이 아님(월간·최종 평가일 포함 → 6-1절 평가 흐름으로) |
| 409 | `NOT_ASSESSMENT` | 그 주 Day 6이 월간·최종 평가일이 아님 |
| 409 | `CHECK_INCOMPLETE` | 주간 점검·평가 조건 미충족(녹음·퀴즈·인터뷰 답변). message에 빠진 항목 |
| 409 | `QUIZ_FINISHED` | 이미 끝낸 퀴즈에 답 제출 |
| 409 | `QUIZ_NOT_FINISHED` | 끝내지 않은 퀴즈의 다시 보기(정답) 요청 |
| 409 | `NOTHING_TO_REVIEW` | 복습할 단어가 없음(srs 퀴즈) |
| 409 | `ID_CONFLICT` | 녹음 id가 다른 사용자/다른 Day 것과 겹침 |
| 422 | `VALIDATION_ERROR`, `INVALID_INPUT`, `INVALID_LOCAL_DATE` | 입력값 오류 |

### step 값 (순서 = S1–S14)

| no | step | 단계 |
|---|---|---|
| 1 | `word_sound` | 1 |
| 2 | `example_speak` | 1 |
| 3 | `dialogue_mimmem` | 1 |
| 4 | `pattern_drill` | 1 |
| 5 | `ted_shadow` | 1 |
| 6 | `dialogue_roleplay` | 2 |
| 7 | `retell` | 2 |
| 8 | `five_sentences` | 2 |
| 9 | `impromptu` | 2 |
| 10 | `writing` | 2 |
| 11 | `word_sets` | 3 |
| 12 | `pattern_overlearn` | 3 |
| 13 | `ted_recall` | 3 |
| 14 | `final_test` | 3 |

**순서 잠금**: S(n)은 S1…S(n-1)이 모두 완료돼야 열린다(단계 순서도 자동으로 지켜진다). 끝낸 스텝은 다시 열어 저장해도 완료가 풀리지 않는다. 잠긴 스텝에 대한 스텝 저장·녹음 등록·회상 저장·글 저장·S14 출제는 409 `STEP_LOCKED`.

---

## 1. 공통 API

### PATCH /v1/me/profile
요청 `{"display_name": "민지"}` → 200
```json
{"user_id": "7c2e…", "display_name": "민지"}
```
(DB 함수 `core.update_my_profile` 경유. 1–40자)

### DELETE /v1/me
→ 204 (본문 없음). 계정과 모든 학습 데이터 영구 삭제. 앱은 토큰·로컬 녹음을 지우고 웰컴 화면으로.

---

## 2. 설정

### GET /v1/workout/settings
설정 행이 없으면 기본값을 준다.
```json
{"nickname": null, "subtitle_pref": "auto", "tts_rate": 1.0, "drill_auto": false,
 "gap_factor": 1.5, "timezone": "Asia/Seoul", "onboarded": false, "onboarded_at": null}
```

### PUT /v1/workout/settings
**보낸 필드만 바뀐다.** 온보딩 완료:
```json
{"nickname": "민지", "onboarded": true}
```
범위: nickname 1–12자, subtitle_pref `auto|ko|en|off`, tts_rate 0.5–2.0, gap_factor 1.0–3.0, timezone은 IANA 이름(`Asia/Seoul`). `onboarded:true`면 `onboarded_at`이 처음 한 번 기록되고, `false`면 지워진다. 응답은 GET과 같은 모양.

---

## 3. 홈·커리큘럼·주차

### GET /v1/workout/home
```json
{
  "nickname": "민지",
  "onboarded": true,
  "current_day": {"code": "W01D2", "week_no": 1, "day_no": 2, "type": "study", "is_ready": true,
                  "unit_title": "인사·자기소개", "phase_code": "P1"},
  "week_checks": [{"date": "2026-12-07", "done": false}, {"date": "2026-12-08", "done": true},
                  "… 월~일 7개"],
  "streak": {"current": 1, "longest": 1},
  "today": {"day_code": "W01D2", "steps_done": 6, "steps_total": 14, "next_step": "retell",
            "stages": [{"stage": 1, "done": 5, "total": 5}, {"stage": 2, "done": 1, "total": 5},
                       {"stage": 3, "done": 0, "total": 4}]},
  "review_due_count": 12,
  "ted": {"title": "Try something new for 30 days", "speaker": "Matt Cutts", "youtube_id": "UNP03fDSj1U"},
  "today_words": [{"id": "…", "text": "name", "meaning_ko": "이름"}],
  "last_test": {"day_code": "W01D1", "score": 86, "passed": true},
  "dialogue": {"week_no": 1, "learned_lines": 3, "total_lines": 12},
  "review_recommendation": null
}
```
- `review_recommendation` = 최근 7일 안에 끝낸 월간 평가가 페이즈 기준 미달이면 `{"week_no": 4, "completed_at": "…", "until": "…"}`(홈 복습 추천 카드). 아니면 `null`.
- `current_day` = 아직 끝내지 않은 첫 Day(휴식일 건너뜀). 모두 끝냈으면 `null`. `is_ready=false`면 "준비 중"으로 막힌 상태.
- `today`는 현재 Day가 학습일일 때만 값이 있다(주간 점검 Day면 `null`, `current_day.type`으로 버튼을 바꾼다).
- `dialogue.learned_lines` = 이번 주에 완료한 Day까지 배운 줄 수.

### GET /v1/workout/curriculum
```json
{
  "current_week_no": 1,
  "phases": [
    {"code": "P1", "title": "생존 회화 기초", "description": "…", "target_level": "A1→A2",
     "can_do": ["…", "…", "…"], "week_from": 1, "week_to": 8,
     "weeks": [
       {"week_no": 1, "unit_title": "인사·자기소개", "ted_title": "Try something new for 30 days",
        "status": "in_progress", "progress_pct": 17, "assessment": "none", "is_ready": true},
       {"week_no": 4, "unit_title": "좋아하는 것·취미", "ted_title": null,
        "status": "locked", "progress_pct": 0, "assessment": "monthly", "is_ready": false}
     ]}
  ]
}
```
`progress_pct` = 그 주의 휴식일 아닌 Day 중 완료한 비율(0–100).

### GET /v1/workout/weeks/{week_no}
```json
{
  "week_no": 1, "phase_code": "P1", "unit_title": "인사·자기소개", "situation_ko": "…",
  "can_do": ["처음 만난 사람에게 이름과 직업을 말할 수 있다", "…"],
  "assessment": "none", "status": "in_progress", "progress_pct": 17,
  "ted": {"id": "…", "code": "T01", "title": "…", "speaker": "…", "youtube_id": "…", "duration_sec": 207, "level": 1},
  "days": [
    {"code": "W01D1", "day_no": 1, "type": "study", "status": "done", "is_ready": true,
     "steps_done": 14, "test_score": 86, "completed_at": "2026-12-10T11:02:00Z"},
    {"code": "W01D2", "day_no": 2, "type": "study", "status": "current", "is_ready": true,
     "steps_done": 6, "test_score": null, "completed_at": null},
    {"code": "W01D7", "day_no": 7, "type": "rest", "status": "rest", "is_ready": true,
     "steps_done": 0, "test_score": null, "completed_at": null}
  ],
  "dialogue": {"title": "…", "situation_ko": "…", "total_lines": 12,
               "revealed_lines": [{"id": "…", "seq": 1, "speaker": "A", "text_en": "Hi, I'm Tom.", "text_ko": "안녕, 난 톰이야."}]},
  "weekly_check": null
}
```
- Day `status`: `done` | `current` | `locked` | `rest`.
- `revealed_lines` = 완료한 Day에서 배운 줄만(미래 줄 텍스트는 주지 않음).
- `weekly_check`: 주간 점검을 마쳤으면 `{completed_at, recitation_rating, roleplay_ratings, can_do_results, next_goal}`.

---

## 4. 하루 세션

### GET /v1/workout/days/{code}[?preview=true]
- 볼 수 있는 Day: 완료한 Day(재학습) 또는 현재 Day. 미래 Day는 403 `DAY_LOCKED`, 현재 Day인데 준비 중이면 403 `NOT_READY`.
- `preview=true`면 잠긴 Day도 단어·패턴만 담아 200(`day.preview=true`, 나머지는 `null`/빈 목록).

```json
{
  "day": {"id": "…", "code": "W01D1", "week_no": 1, "day_no": 1, "type": "study", "is_ready": true,
          "status": "current", "unit_title": "인사·자기소개", "situation_ko": "…", "phase_code": "P1",
          "subtitle_default": "ko", "completion_mode": false, "roleplay_text_mode": "full",
          "started_at": "2026-12-11T09:00:00Z", "completed_at": null, "preview": false},
  "lexemes": [
    {"id": "…", "code": "w0001", "kind": "word", "text": "name", "ipa": "neɪm", "pos": "noun",
     "meaning_ko": "이름", "is_new": true, "example": {"en": "My name is Tom.", "ko": "내 이름은 톰이야."},
     "self_mark": null, "box": null}
  ],
  "patterns": [
    {"id": "…", "code": "P-W01-1", "template_en": "I'm {job}.", "meaning_ko": "나는 ~이다",
     "structure_note_ko": "I'm = I am …", "model_en": "I'm a teacher.", "model_ko": "나는 선생님이야.",
     "question_en": "Are you a teacher?", "question_ko": "…", "negative_en": "I'm not a teacher.", "negative_ko": "…",
     "source_line": {"id": "…", "seq": 2, "speaker": "B", "text_en": "…", "text_ko": "…"},
     "cues": [{"id": "…", "cue_en": "student", "answer_en": "I'm a student.", "answer_ko": "…", "lexeme_id": "…"}]}
  ],
  "dialogue": {"id": "…", "title": "…", "situation_ko": "…", "role_a_name": "Tom", "role_a_desc_ko": "…",
               "role_b_name": "Mina", "role_b_desc_ko": "…", "total_lines": 12,
               "lines": [{"id": "…", "seq": 1, "speaker": "A", "text_en": "…", "text_ko": "…",
                          "buildup_chunks": ["to the station", "go to the station"], "is_new": true}]},
  "ted": {"talk": {"id": "…", "code": "T01", "title": "…", "speaker": "…", "youtube_id": "…", "duration_sec": 207, "level": 1},
          "listen_start_ms": 0, "listen_end_ms": 60000,
          "segments": [{"id": "…", "seq": 1, "start_ms": 0, "end_ms": 4200, "hint_ko": "…"}]},
  "prompts": {"pronunciation_tip_ko": "th 발음", "retell_keywords": ["…"], "retell_guide_ko": "…",
              "impromptu_topic_en": "…", "impromptu_topic_ko": "…", "writing_prompt_ko": "…", "writing_prompt_en": null},
  "steps": [
    {"step": "word_sound", "no": 1, "stage": 1, "state": {}, "active_sec": 0, "completed_at": null, "locked": false},
    {"step": "example_speak", "no": 2, "stage": 1, "state": {}, "active_sec": 0, "completed_at": null, "locked": true}
  ],
  "journal": null,
  "recall": [{"step": "word_sets", "ref_id": "…", "set_no": 1, "result": "correct"}],
  "speaking_logs": [{"id": "…", "step": "dialogue_mimmem", "ref_type": "dialogue", "ref_id": "…",
                     "meta": {"role": "B"}, "duration_ms": 21000, "self_rating": "some_stops",
                     "recorded_at": "2026-12-11T09:20:00Z"}]
}
```
- `dialogue.lines` = 오늘까지 공개된 줄(누적) + 오늘 새 줄(`is_new=true`). Day 5는 새 줄 없이 전체(`completion_mode=true`).
- `journal`, `recall`, `speaking_logs`는 중간에 나갔다 들어왔을 때 이어서 하기 위한 값.
- 주간 점검 Day(W01D6)도 이 API로 연다(`steps`는 빈 목록, 대화문 전체가 `lines`에 있다).

### POST /v1/workout/days/{code}/start
멱등. → `{"day_code": "W01D1", "started_at": "…", "completed_at": null}`

### PUT /v1/workout/days/{code}/steps/{step}
요청: 스텝의 **state 전체**(덮어쓰기) + 이번에 쌓인 체류 시간(초)
```json
{"state": {"cards": {"<lexeme_id>": {"repeats": 3, "recalled": true}}},
 "active_sec_delta": 95, "client_local_date": "2026-12-11"}
```
응답:
```json
{"step": "word_sound", "completed": true, "completed_at": "2026-12-11T09:08:00Z",
 "state": {"cards": {"…": {"repeats": 3, "recalled": true}}}, "active_sec": 95, "unmet": []}
```
`unmet`은 아직 못 채운 조건 목록(디버그·안내용, 예: `"card:<lexeme_id>"`, `"recording"`). 잠긴 스텝이면 409 `STEP_LOCKED`.
`final_test`의 state는 서버가 관리한다(보낸 state는 무시, 체류 시간만 반영).

#### 완료 조건 (서버 판정, PRD 2.5)
"녹음"은 같은 Day·스텝으로 등록한 speaking-log(`POST …/speaking-logs`)를 센다. "판정"은 state 또는 `PUT …/recall` 어느 쪽이든 인정한다.

| step | 앱이 보내는 state | 완료 조건 |
|---|---|---|
| word_sound | `{"cards": {"<lexeme_id>": {"repeats": 3, "recalled": true}}}` | 오늘의 단어 전부 `repeats≥3` + `recalled`(true/false) 있음. `recalled`로 `self_mark`(known/unknown)가 갱신됨 |
| example_speak | `{"cards": {"<lexeme_id>": {"repeats": 3, "recall": "correct"}}}` | 전부 `repeats≥3` + 판정(`recall` 또는 recall 표 `example_speak`) |
| dialogue_mimmem | `{"listened": true, "lines": {"<line_id>": {"repeats": 5, "fade_level": 3}}, "recited": {"B": "some_stops"}}` | `listened=true` + 오늘 새 줄 전부 `repeats≥5`·`fade_level≥3` + `recited.B` + 녹음 1개 이상. **완성 모드(Day 5)**: `listened` + `recited.A`·`recited.B` + `meta.role`이 A인 녹음과 B인 녹음 각각 1개 이상 |
| pattern_drill | `{"patterns": {"<pattern_id>": {"note_seen": true, "repeat": 3, "cues_done": 5, "transform": true}}}` | 패턴마다 `repeat≥3`, `cues_done≥min(5, 큐 수)`, `transform=true` + 그 패턴 `ref_id`로 녹음 1개 이상(`ref_type:"pattern"`) |
| ted_shadow | `{"coverage": 0.93, "watched_ranges": [[0,95000]], "segments": {"<seg_id>": {"mimic": 3, "shadow": 3}}, "self_checked": true}` | `coverage≥0.9` + 10문장 모두 `mimic≥3`·`shadow≥3` + 녹음 1개 이상 + 자기 체크(`self_checked=true` 또는 녹음에 `self_scores`) |
| dialogue_roleplay | `{"roles": {"B": "success", "A": "partial"}, "text_mode": "meaning"}` | `roles.A`·`roles.B`(success/partial/fail) + `meta.role` A·B 녹음 각각 1개 이상. 완성 모드면 `text_mode:"off"` 필수 |
| retell | `{"best_duration_ms": 48000}`(선택) | 30초(30000ms) 이상 녹음 1개 |
| five_sentences | `{"lexeme_ids": […]}`(선택) | `ref_type:"lexeme"`, `ref_id`=오늘의 단어인 녹음이 서로 다른 단어 min(5, 단어 수)개 |
| impromptu | `{"attempts": 2, "best_duration_ms": 58000}`(선택) | 45초 이상 녹음 1개 |
| writing | `{"saved": true, "read_aloud": true}`(선택) | 글(`PUT …/journal`) 문장 3개 이상 + 오늘의 단어 min(3, 단어 수)개 이상 사용 + 낭독 녹음 1개 |
| word_sets | `{"sets": {"1": {"<lexeme_id>": true}, "2": {…}, "3": {…}}}` | 3세트 × 오늘의 단어 전부 판정(state 또는 recall 표 `word_sets`, `set_no` 1–3) |
| pattern_overlearn | `{"counts": {"<pattern_id>": 20}}` | 오늘 패턴 전부 `counts≥20` |
| ted_recall | `{"segments": {"<seg_id>": "close"}}` | 10문장 모두 판정(state 또는 recall 표 `ted_recall`) |
| final_test | (서버 관리) `{"attempts": 1, "best_score": 85, "passed": true}` | 종합 테스트를 1회 이상 `finish` |

녹음·회상·글 저장 뒤에는 서버가 그 스텝의 완료를 다시 판정한다(그래서 retell처럼 state가 필요 없는 스텝은 녹음만 등록해도 완료될 수 있다). 그래도 스텝 화면을 나갈 때 `PUT steps`를 한 번 보내 체류 시간과 결과를 받는 것을 권장한다.

### POST /v1/workout/days/{code}/speaking-logs
녹음 메타데이터(파일은 기기에만). `id` 기준 멱등: 같은 id를 다시 보내면 `self_rating`/`self_scores`/`text_en`/`meta`만 갱신된다(녹음 후 판정을 나중에 보내도 됨).
```json
{"id": "5d0c0b8e-…", "step": "dialogue_roleplay", "ref_type": "dialogue_role", "ref_id": "<dialogue_id>",
 "meta": {"role": "A", "text_mode": "meaning"}, "duration_ms": 41000, "self_rating": "partial",
 "self_scores": null, "text_en": null, "recorded_at": "2026-12-11T10:01:00Z"}
```
→ 201 `{"id": "5d0c0b8e-…", "created": true}`

태그 규칙:
| 녹음 | step | ref_type | ref_id | meta |
|---|---|---|---|---|
| S3 누적 암송 | dialogue_mimmem | dialogue | dialogue id | `{"role":"B"}` (Day 5는 A·B 각각) |
| S4 내 문장 | pattern_drill | pattern | pattern id | |
| S5 녹음·비교 | ted_shadow | segment | segment id | self_scores `{"intonation":2,"speed":3,"pronunciation":2}` |
| S6 롤플레이 | dialogue_roleplay | dialogue_role | dialogue id | `{"role":"A","text_mode":"off"}` (role = 내가 맡은 역할) |
| S7 재구성 | retell | none | null | |
| S8 5문장 | five_sentences | lexeme | lexeme id | |
| S9 즉흥 | impromptu | none | null | `{"attempt":2}` |
| S10 낭독 | writing | none | null | |
| 주간 점검 암송 | **null** (Day=W01D6) | dialogue | dialogue id | `{"role":"B"}` |
| 주간 점검 롤플레이 | **null** (Day=W01D6) | dialogue_role | dialogue id | `{"role":"A"}` / `{"role":"B"}` |
| 평가 암송·롤플레이 | **null** (Day=W04D6 등) | dialogue / dialogue_role | dialogue id | 주간 점검과 같음 |
| 평가 인터뷰 답변 | **null** | question | 인터뷰 질문 id | `{"seq":1,"kind":"anchor"}` (20초 이상이어야 인정) |
| 평가 기준 문장 | **null** | segment | `benchmark.segment_id` | |

학습일 Day에는 `step` 필수(잠긴 스텝이면 409). 주간 점검·평가 Day에는 `step`을 비운다(context는 서버가 `weekly_check`/`assessment`로 정한다).

### PUT /v1/workout/days/{code}/recall
S2/S3/S11/S13 자기 판정 일괄 저장(같은 키는 덮어쓰기).
```json
{"items": [{"step": "word_sets", "ref_id": "<lexeme_id>", "set_no": 2, "result": "wrong"},
           {"step": "ted_recall", "ref_id": "<segment_id>", "set_no": 1, "result": "close"}]}
```
→ `{"saved": 2}`. ref_id: example_speak·word_sets = 오늘의 단어 id, dialogue_mimmem = 오늘 대화문 줄 id, ted_recall = 오늘 segment id. `word_sets` 결과로 `self_mark`가 갱신된다(correct → known, 그 외 → unknown).

### PUT /v1/workout/days/{code}/journal
S10 글(덮어쓰기). `writing` 스텝이 열려 있어야 한다.
```json
{"body_en": "My name is Mina. I am a nurse. I like my job.", "unknown_notes": "colleague", "ted_notes": null}
```
→ `{"sentence_count": 3, "used_lexeme_ids": ["…", "…"]}` (단어 매칭: 대소문자 무시, -s/-es/-ed/-d/-ing 허용)

### POST /v1/workout/days/{code}/final-test
S14 문항 생성(S1–S13 완료 필요, 아니면 409 `STEP_LOCKED`). 호출할 때마다 새 퀴즈(재응시 = 보기 순서 다시 섞임).
```json
{"quiz_id": "…", "kind": "daily_final", "total": 21,
 "items": [
   {"id": "…", "seq": 1, "item_type": "lexeme", "qtype": "meaning", "ref_id": "<lexeme_id>",
    "prompt": "name", "prompt_ko": null, "audio_text": null, "choices": ["이름", "학생", "나라", "직업"]},
   {"id": "…", "seq": 2, "item_type": "lexeme", "qtype": "listen", "ref_id": "…",
    "prompt": "들리는 단어를 고르세요", "prompt_ko": null, "audio_text": "student", "choices": ["…", "…", "…", "…"]},
   {"id": "…", "seq": 3, "item_type": "lexeme", "qtype": "cloze", "ref_id": "…",
    "prompt": "I'm from ____.", "prompt_ko": "나는 한국 출신이야.", "audio_text": null, "choices": ["…"]},
   {"id": "…", "seq": 16, "item_type": "pattern", "qtype": "pattern_question", "ref_id": "<pattern_id>",
    "prompt": "I'm a teacher.", "prompt_ko": "알맞은 의문문을 고르세요", "audio_text": null, "choices": ["…"]},
   {"id": "…", "seq": 19, "item_type": "segment", "qtype": "ted_meaning", "ref_id": "<segment_id>",
    "prompt": "구간을 듣고 알맞은 뜻을 고르세요", "prompt_ko": null, "audio_text": null, "choices": ["…"]},
   {"id": "…", "seq": 21, "item_type": "dialogue_line", "qtype": "dialogue_response", "ref_id": "<B line id>",
    "prompt": "상대의 말을 듣고 알맞은 대답을 고르세요", "prompt_ko": null, "audio_text": "Nice to meet you. What do you do?",
    "choices": ["…", "…", "…", "…"]}
 ]}
```
- 정답 위치는 응답에 없다. 답을 낼 때마다 서버가 채점한다.
- `ted_meaning`: 앱이 `ref_id` segment의 `start_ms~end_ms` 구간을 재생한다(`GET /days/{code}`의 `ted.segments`).
- `audio_text`가 있으면 TTS로 읽어 준다(듣기·대화 응답).

### POST /v1/workout/days/{code}/complete
```json
{"client_local_date": "2026-12-11"}
```
→ 200
```json
{"day_code": "W01D1", "completed_at": "…", "completed_local_date": "2026-12-11",
 "newly_completed": true, "next_day_code": "W01D2", "streak": {"current": 1, "longest": 1}}
```
14스텝 미완료면 409 `STEP_INCOMPLETE`. 이미 완료한 Day면 처음 완료 기록을 그대로 돌려준다(`newly_completed:false`, 진도·스트릭 변화 없음).

---

## 5. 퀴즈 (S14·복습·주간)

### POST /v1/workout/quizzes
```json
{"kind": "srs"}
```
```json
{"kind": "weekly", "week_no": 1}
```
→ 201, 모양은 final-test와 같다(`kind`가 `srs`/`weekly`). srs = 오늘 복습할 단어(최대 20개, `next_review_on ≤ 오늘`). 없으면 409 `NOTHING_TO_REVIEW`. weekly = 그 주 단어 전체(그 주 Day 6이 열려 있어야 함, 아니면 403 `DAY_LOCKED`).

### POST /v1/workout/quizzes/{id}/answers
```json
{"item_id": "…", "chosen_index": 2}
```
→ `{"item_id": "…", "is_correct": false, "correct_index": 0, "box_before": 2, "box_after": 1}`
- `correct_index` = **방금 답한 이 문항의 정답 위치**(PRD S31, 마이그레이션 0009). 앱은 정답 보기를 초록, 고른 오답을 빨강으로 바로 보여 준다.
  안 푼 문항의 정답은 어디로도 나오지 않는다(`quiz_items.correct_index` 컬럼 권한 없음, 다시 보기는 끝낸 퀴즈만).
- 같은 문항에 다시 답하면 처음 결과를 그대로 준다(멱등, 채점·box 변화 없음).
- srs/weekly/monthly 퀴즈의 단어 문항은 답하는 즉시 Leitner 반영(맞으면 box+1, 틀리면 box=1, box 5에서 맞히면 완전히 익힘). daily_final은 `box_before/after`가 `null`(box는 finish에서 처음 정해짐).

### POST /v1/workout/quizzes/{id}/finish
→ `{"quiz_id": "…", "total": 21, "correct": 18, "score": 86, "passed": true}` (안 푼 문항은 오답, 80점 이상 통과, 멱등)
- daily_final: S14 완료, Day 최고 점수·통과 기록. **그 Day의 첫 finish**일 때만 오늘의 신규 단어 box 처음 결정(맞힘 box 1, 틀림 box 0, 다음 복습 = 내일). S11에서 3세트 중 2번 이상 틀린 단어는 box 0.

### GET /v1/workout/quizzes/{id}/review
끝낸 **본인** 퀴즈의 문항별 내 답·정답·해설(오답 다시 보기). 끝내지 않았으면 409 `QUIZ_NOT_FINISHED`, 남의 퀴즈는 404.
```json
{"quiz_id": "…", "kind": "daily_final", "total": 21, "correct": 18, "score": 86,
 "items": [{"item_id": "…", "seq": 1, "item_type": "lexeme", "qtype": "meaning", "ref_id": "…", "prompt": "name",
            "prompt_ko": null, "audio_text": null, "choices": ["나이", "이름", "집", "일"],
            "chosen_index": 0, "is_correct": false, "correct_index": 1, "correct_text": "이름",
            "explanation": "name — 이름\n예) My name is Tom. (내 이름은 톰이야.)"}]}
```
- `chosen_index`가 `null`이면 안 푼 문항. 앱은 틀린(안 푼) 문항 목록을 보여 주고, 누르면 정답·해설을 펼친다.
- `explanation`: 단어 = 뜻 + 대표 예문, 패턴 = 틀 + 뜻 + 구조 노트, 대화 = 정답 줄의 뜻, TED = 문장 위치.

---

## 6. 주간 말하기 점검 (Day 6)

> 0006의 임시 규칙(평가일도 주간 점검으로 완료)은 **0008에서 끝났다**. `type`이 `monthly_assessment`/`final_assessment`인 Day 6은 아래 6-1절 평가 흐름으로만 완료되고, 주간 점검 API는 409 `NOT_WEEKLY_CHECK`.

순서: ① `GET /days/W01D6`(대화문 전체) → ② 암송·롤플레이 녹음을 `POST /days/W01D6/speaking-logs`(step 없이, 태그 규칙 표 참고) → ③ `POST /quizzes {"kind":"weekly","week_no":1}` → answers → finish → ④ 아래 저장.

### PUT /v1/workout/weeks/{week_no}/weekly-check
```json
{"recitation_rating": "some_stops", "roleplay_ratings": {"A": "success", "B": "partial"},
 "quiz_id": "…", "can_do_results": {"0": true, "1": false}, "next_goal": "롤플레이를 텍스트 없이",
 "client_local_date": "2026-12-12"}
```
→ `{"week_no": 1, "day_code": "W01D6", "completed_at": "…", "newly_completed": true, "streak": {"current": 6, "longest": 6}}`
- 조건: Day 6이 현재 Day이거나 완료됨, 암송 녹음(`ref_type:"dialogue"`) 1개 이상 + 롤플레이 녹음 A·B 각각, `quiz_id`가 이 주 weekly 퀴즈이고 finish됨, `can_do_results`에 그 주 Can-do 인덱스 전부. 못 채우면 409 `CHECK_INCOMPLETE`(message에 빠진 항목).
- 저장하면 Day 6이 완료되고 스트릭에 체크된다. 다시 보내면 내용만 갱신(완료 날짜는 그대로).

---

## 6-1. 월간·최종 말하기 평가 (F22, ★ 주차 Day 6)

순서(PRD 2.10): ① `POST /weeks/{n}/assessment`(시작) → ② 암송·롤플레이 녹음 → ③ 누적 단어 퀴즈(`quiz_items`로 answers → finish)
→ ④ 질문마다 20–90초 답변 녹음 → ⑤ 기준 문장 녹음 → ⑥ `PUT /weeks/{n}/assessment`(루브릭·메모, Day 6 완료).
녹음은 모두 `POST /days/{평가 Day}/speaking-logs`(step 없음, 4절 태그 규칙 표).

### GET /v1/workout/weeks/{week_no}/assessment · POST(시작, 멱등)
```json
{"week_no": 4, "day_code": "W04D6", "unit_title": "좋아하는 것·취미", "kind": "monthly", "phase_code": "P1",
 "threshold": 2.0, "status": "in_progress", "day_completed": false,
 "started_at": "…", "completed_at": null,
 "questions": [{"id": "…", "seq": 1, "code": "iq_anchor_01", "kind": "anchor", "text_en": "Can you tell me…",
                "text_ko": "…", "answer_sec": 32.5, "previous_day_code": null}],
 "quiz": {"quiz_id": "…", "total": 30, "answered": 12, "finished": false, "correct": null, "score": null},
 "quiz_items": [{"id": "…", "seq": 1, "item_type": "lexeme", "qtype": "meaning", "…": "final-test와 같은 모양"}],
 "answered_item_ids": ["…"],
 "benchmark": {"segment_id": "…", "seq": 1, "start_ms": 0, "end_ms": 4800, "hint_ko": "…",
               "talk_title": "Try something new for 30 days", "speaker": "Matt Cutts", "youtube_id": "…"},
 "recorded": {"recitation": true, "roleplay_a": true, "roleplay_b": false, "benchmark": false},
 "result": null,
 "previous": {"week_no": 4, "day_code": "W04D6", "kind": "monthly", "rubric": {"…": 2}, "rubric_avg": 2.25,
              "meets_threshold": true, "completed_at": "…"}}
```
- `status`: `not_started`(GET만 한 상태, `questions`·`quiz`가 비어 있음) | `in_progress` | `done`(`result`에 저장한 값).
- 시작 때 출제: 인터뷰 = anchor 3(매 회차 같음) + 그 주 페이즈 phase 질문 중 이전 회차에 안 나온 2개, 최종은 + followup 3(3분 자유 대화).
  퀴즈 = 완료한 Day의 단어 중 무작위 최대 30문항(`kind: "monthly"`, 단어 문항은 Leitner 반영).
- `quiz_items`/`answered_item_ids`는 퀴즈를 끝내기 전만 채워진다(이어 풀기). 문항에 정답 위치는 없다(답하면 answers 응답으로 그 문항만).
- `previous_day_code`: 같은 질문이 나온 지난 회차 Day(기기 로컬 녹음으로 비교 재생). `previous`: 이 주 이전 마지막 완료 회차.
- 평가 Day가 아니면 409 `NOT_ASSESSMENT`, 아직 못 여는 Day면 403 `DAY_LOCKED`, 질문 은행이 비었으면(POST) 403 `NOT_READY`.

### PUT /v1/workout/weeks/{week_no}/assessment
```json
{"recitation_rating": "some_stops", "roleplay_ratings": {"A": "success", "B": "partial"},
 "rubric": {"fluency": 2, "accuracy": 2, "pronunciation": 3, "interaction": 2},
 "went_well": "끝까지 말함", "to_change": "시제", "next_goal": "답을 더 길게", "client_local_date": "2026-12-14"}
```
→ `{"week_no": 4, "day_code": "W04D6", "kind": "monthly", "completed_at": "…", "newly_completed": true,
   "rubric_avg": 2.25, "threshold": 2.0, "meets_threshold": true, "avg_answer_sec": 41.3, "graduated": false,
   "streak": {"current": 6, "longest": 6}}`
- 조건(못 채우면 409 `CHECK_INCOMPLETE`, message에 빠진 항목): `recitation_recording`, `roleplay_recording:A|B`, `quiz`(finish),
  `interview:<n>`(n번째 질문에 20초 이상 답변 녹음), `benchmark_recording`(기준 구간이 콘텐츠에 있을 때), 시작 전이면 `not_started`.
- 루브릭 4항목은 각 1–4 정수(아니면 422 `INVALID_INPUT`). `rubric_avg` = 평균, `meets_threshold` = 평균 ≥ 페이즈 기준(진도는 막지 않음).
- 저장하면 Day 6 완료 + 스트릭. 다시 보내면 내용만 갱신(완료 시각 그대로). 최종 평가면 `graduated: true`(수료).

### GET /v1/workout/assessments
→ `{"items": [{"week_no": 4, "day_code": "W04D6", "kind": "monthly", "phase_code": "P1", "unit_title": "…",
   "started_at": "…", "completed_at": "…", "rubric": {…}, "rubric_avg": 2.25, "threshold": 2.0, "meets_threshold": true,
   "avg_answer_sec": 41.3, "quiz_score": 87}], "graduated_at": null, "review_recommended": false}` (주차 순, 기록 탭 S41)

---

## 7. 단어장

### GET /v1/workout/lexemes?kind=&level=&status=&q=&page=1&page_size=50
- `kind`: word|expression, `level`: 1|2|3, `status`: `new`(안 배움) | `learned`(box 있음) | `unknown`(모름 표시) | `mastered`(box ≥ 3) | `due`(오늘 복습), `q`: 영어·한국어 부분 검색
```json
{"items": [{"id": "…", "code": "w0001", "kind": "word", "text": "name", "meaning_ko": "이름", "pos": "noun",
            "level": 1, "box": 1, "self_mark": "known", "next_review_on": "2026-12-12", "status": "learning"}],
 "total": 800, "page": 1, "next_page": 2}
```

### GET /v1/workout/lexemes/{id}
```json
{"id": "…", "code": "w0001", "kind": "word", "text": "name", "ipa": "neɪm", "pos": "noun", "meaning_ko": "이름",
 "level": 1, "freq_rank": 120, "topic": "people",
 "examples": [{"en": "My name is Tom.", "ko": "내 이름은 톰이야.", "is_primary": true}],
 "state": {"box": 1, "self_mark": "known", "first_learned_on": "2026-12-11", "last_reviewed_on": "2026-12-11",
           "next_review_on": "2026-12-12", "fully_mastered": false, "correct_count": 1, "wrong_count": 0},
 "dialogue_lines": [{"week_no": 1, "seq": 1, "speaker": "A", "text_en": "What's your name?", "text_ko": "…"}]}
```

### PATCH /v1/workout/lexemes/{id}/mark
`{"mark": "unknown"}` → `{"lexeme_id": "…", "self_mark": "unknown"}`

---

## 8. 기록

### GET /v1/workout/stats
```json
{"streak_current": 3, "streak_longest": 5, "total_active_sec": 18230, "total_speaking_sec": 1450,
 "mastered_words": 12, "learned_words": 45, "mastered_expressions": 0, "learned_expressions": 8,
 "total_words": 800, "total_expressions": 480, "overlearn_total": 180, "dialogues_memorized": 1,
 "completed_days": 6, "test_avg": 84.5, "test_pass_rate": 0.8,
 "completed_dates": ["2026-12-07", "2026-12-08"],
 "recent_tests": [{"day_code": "W01D1", "score": 86}],
 "speaking_count": 57,
 "can_do_by_phase": [{"phase_code": "P1", "title": "생존 회화", "achieved": 3, "total": 20,
                      "weeks_checked": 2, "weeks_total": 8}]}
```
- 0010부터 `*_words`는 단어(kind=word)만, `*_expressions`는 표현(kind=expression)만 센다. `total_*`는 콘텐츠 전체 개수(분모).
- 0011부터 `recent_tests`는 최근 **20개** Day(오래된 것부터). `speaking_count` = 말하기 녹음 기록 수,
  `can_do_by_phase` = 페이즈별 Can-do 현황(주간 점검에서 '예'로 체크한 수 / 그 페이즈 주차들의 Can-do 전체 수).

### GET /v1/workout/history?page=1
```json
{"items": [{"day_code": "W01D2", "week_no": 1, "day_no": 2, "type": "study", "unit_title": "인사·자기소개",
            "completed_at": "…", "completed_local_date": "2026-12-11", "active_sec": 6900, "test_score": 90,
            "journal_first_line": "My name is Mina."}],
 "page": 1, "next_page": null}
```
최근 완료 순, 페이지당 20개. 주간 점검 Day도 포함(`type:"weekly_check"`, `test_score`는 null).

---

## 9. 스트릭·진도 규칙 요약
- 현재 Day = (주차, Day 번호) 순서로 휴식일을 빼고 아직 완료하지 않은 첫 Day. `is_ready=false`면 거기서 막힌다(`NOT_READY`).
- 스트릭 날짜 = Day 완료(`/complete`, 주간 점검 저장) 때 보낸 `client_local_date`. 오늘(또는 어제)부터 끊기지 않은 날 수가 현재 스트릭. 날짜 하나가 비어도 바로 앞 날짜에 Day 6을 완료했으면(휴식일) 이어진 것으로 본다.
- Leitner 간격: 다음 복습일 = 마지막 복습일 + `[1,1,2,4,7,14][box]`일.
