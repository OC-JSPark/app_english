# 앱 공장 (App Factory)

여러 앱을 같은 뼈대로 찍어 내는 모노레포. **답변·주석·문서는 항상 한국어로.**
이 파일만 읽고 새 앱을 추가할 수 있어야 한다. 구조나 규칙을 바꾸면 이 파일도 같이 고친다.

## 1. 스택 (2026-12 기준 확인한 버전)

| 영역 | 사용 | 비고 |
|---|---|---|
| 앱 | Flutter 3.50 / Dart 3.14, **`material_ui`** 패키지 | Flutter 3.50부터 Material 위젯은 `package:material_ui/material_ui.dart`로 import (공식 템플릿 기준) |
| 상태관리 | Riverpod 3 (`flutter_riverpod`), `riverpod_lint`(analysis_server_plugin 방식) | 지금은 코드 생성 없이 수동 provider |
| 라우팅 | go_router 18 | |
| 모노레포 | Dart pub workspace + Melos 8 | Melos 설정은 루트 `pubspec.yaml`의 `melos:` 키 (melos.yaml 없음) |
| 서버 | FastAPI 0.167, SQLAlchemy 2.1(async, asyncpg), Pydantic v2, pydantic-settings | `backend/` |
| DB | PostgreSQL 16 (docker), Alembic 1.20 (SQL 직접 작성) | `db/` |
| 인증 | FastAPI 자체 JWT: PyJWT(HS256) + pwdlib(Argon2) + refresh token rotation | |
| Python 환경 | **uv** 워크스페이스, 루트 `.venv` 하나 (Python 3.12) | 모든 Python 작업은 `uv run`으로 |
| 코드 푸시 | Shorebird (`~/.shorebird/bin`) | |

라이브러리 설정을 바꿀 때는 기억이 아니라 **최신 공식 문서**를 확인한다(pub.dev / PyPI 최신 버전 포함).

## 2. 폴더 구조

```
app_english/
├─ pubspec.yaml        Dart 워크스페이스 루트 + melos 명령 모음
├─ pyproject.toml      uv(Python) 워크스페이스 루트 (members: backend, db)
├─ apps/
│  └─ workout/         앱 1호 (영어 공부 앱). 앱마다 폴더 하나
├─ packages/           모든 앱이 같이 쓰는 부품 (앱은 여기만 가져다 쓴다)
│  ├─ core/            factory_core — 환경변수(AppEnv), 에러(AppFailure), 날짜·포맷. 순수 Dart
│  ├─ ui/              factory_ui   — 테마(AppTheme/AppBrand), 색·간격 토큰, 공통 위젯(AppButton, AppCard, EmptyState)
│  └─ data/            factory_data — 로그인(AuthRepository/authControllerProvider), Data API 호출(Dio), 공통 모델
├─ backend/            FastAPI 서버 (Auth API + Data API). 모든 앱이 하나의 서버를 같이 쓴다
│  └─ app/ (main, config, db, deps, security, errors, routers/)
│     └─ routers/<app>/    앱 전용 Data API 패키지 (/v1/<app>/*). schemas.py = 요청·응답 모델(→ /openapi.json)
├─ db/                 DB 설계도
│  ├─ docker-compose.yml   로컬 PostgreSQL 16
│  ├─ migrations/versions/ 표·보안 규칙(RLS)·DB 함수 마이그레이션 (SQL)
│  ├─ seed/<app>/          앱 콘텐츠 시드(JSON). seed_loader.py가 검증 후 적재 (workout: + interview_questions.json)
│  ├─ seed_loader.py       시드 검증·적재기 (melos run db:seed)
│  └─ tests/               DB 보안·함수 테스트 (fixtures/ = 테스트용 최소 시드)
├─ deploy/             운영 서버용 systemd 서비스(factory-api, DB 백업 타이머, 선택: 전용 cloudflared)·백업 스크립트·앱 설치 파일 빌드(build-app.sh)
├─ dist/               (git 제외) build-app.sh가 만든 APK/AAB 모음
├─ install.md          전체 구조(휴대폰 앱 → 도메인 → Cloudflare Tunnel → 이 PC) + 진행 순서 + 새 PC 설치 + 운영 서버 구축·앱 빌드·백업·업데이트 안내서
├─ reboot.md           PC 재부팅 후 다시 켜기 (자동으로 켜지는 것 / 직접 켤 것 / 상태 확인)
└─ docs/               PRD.md(workout 기획서), workout-api.md(API 예시), 개인정보처리방침 등
```

## 3. 절대 규칙

1. **앱은 `packages/`만 참조한다. 앱끼리(`apps/a` → `apps/b`) 절대 참조하지 않는다.**
   두 앱이 같은 코드가 필요하면 `packages/`로 옮긴다.
2. **비밀값은 `.env`로만** 관리하고 git에 올리지 않는다. `.env.example`은 항상 최신으로 유지·커밋한다.
   - `apps/<앱>/.env` — 앱 바이너리에 그대로 들어간다(`--dart-define-from-file`). **공개돼도 되는 값만**: `APP_ID`, `AUTH_URL`, `DATA_API_URL`
   - `db/.env` — **DB 주소·계정은 여기에만.** (관리자 계정 = 마이그레이션용, API 계정 = 서버용)
   - `backend/.env` — 서버 비밀값(`JWT_SECRET`)과 `ALLOWED_APP_IDS`, `ENABLE_DOCS`(API 문서. 운영은 `false`). 서버는 DB 접속 정보를 `db/.env`에서 읽는다
3. **DB 보안**
   - 모든 표는 RLS가 켜지고 강제된다(FORCE). 이벤트 트리거가 **새 표를 만들면 자동으로 잠근다.**
   - 새 표에는 아무 권한도 없다(`ALTER DEFAULT PRIVILEGES ... REVOKE`). **필요한 권한만 `GRANT`로 직접** 연다.
   - 사용자 데이터 표 = `user_id uuid` 컬럼 + `FOR SELECT ... USING (user_id = auth.uid())` 정책 + **`GRANT SELECT`만**.
     **INSERT/UPDATE/DELETE 권한은 주지 않는다.** 모든 쓰기는 `SECURITY DEFINER` DB 함수로만 한다:
     `SET search_path = pg_catalog, pg_temp`, 이름은 스키마까지 완전 표기, 첫 줄에서 `core.require_uid()`(로그인 없으면 예외),
     정의자 권한은 RLS를 우회하므로 SQL에 `WHERE user_id = v_uid`를 직접 쓴다. 입력 검증·규칙 판정도 함수 안에서. API 계정에는 그 함수의 `EXECUTE`만.
   - 콘텐츠(읽기 전용) 표 = `USING (auth.uid() IS NOT NULL)` 정책 + `GRANT SELECT`. 쓰기는 시드 적재기(관리자 계정)만.
   - 사용자에게 미리 보이면 안 되는 컬럼(예: 퀴즈 정답)은 컬럼 단위 `GRANT SELECT (...)`에서 뺀다.
     공개 시점이 있으면 그 조건을 확인하는 `SECURITY DEFINER` 함수로만 돌려준다. 퀴즈 정답 규칙:
     답한 문항은 `workout.answer_quiz`가 **그 문항의 정답만** 바로 돌려주고(PRD S31), 안 푼 문항의 정답·해설은
     퀴즈를 끝낸 뒤 본인만 `workout.quiz_review`로 본다. 남의 퀴즈는 NOT_FOUND.
   - DB 함수의 에러는 `core.raise_error('CODE', '한국어 안내')`(SQLSTATE P0001)로 던진다. 서버가 `backend/app/errors.py`의 `DB_ERROR_STATUS`로 HTTP 상태를 정한다(새 코드는 거기에 추가).
   - 공통 계정 기능도 함수로만: 프로필 변경 `core.update_my_profile(name)`, 계정 삭제 `auth.delete_my_account()`(본인 `auth.users` 삭제 → 앱 표는 `REFERENCES auth.users(id) ON DELETE CASCADE`로 함께 삭제).
   - 서버는 RLS를 우회할 수 없는 `APP_API_DB_USER` 계정으로만 접속한다. 비밀번호 해시·토큰 표는 직접 못 보고 `auth.*` DB 함수로만 다룬다.
   - 마이그레이션을 추가하면 `db/tests/`에 보안 테스트도 추가한다. `melos run db:test`가 통과해야 한다.
4. **Data API** 라우터는 반드시 `UserDb` 의존성을 쓴다(로그인 필수 + 트랜잭션마다 `app.user_id` 설정 → RLS).
   로그인 없는 요청은 DB에 가기 전에 401(`{"error":{"code","message"}}`). 쓰기는 반드시 DB 함수 호출(`SELECT schema.fn(...)`).
   `UserDb`/`ServiceDb`는 `Depends(..., scope="function")`이라 **응답을 보내기 전에 커밋**한다(기본값이면 응답 뒤 커밋 → 바로 이은 요청이 앞 쓰기를 못 보는 경쟁 상태). `Depends(get_user_db)`를 직접 쓰지 말고 별칭을 쓴다.
   응답은 Pydantic 모델로 정확히 정의한다 — `/openapi.json`이 앱과의 계약이다.
5. 커밋 전: `melos run analyze`, `melos run test`, (DB를 바꿨다면) `melos run db:test`.

## 4. 명령 (루트에서 실행. melos가 PATH에 없으면 `dart run melos ...`)

| 명령 | 하는 일 |
|---|---|
| `melos run setup` | 처음 한 번: `melos bootstrap` + `uv sync --all-packages` |
| `melos bootstrap` | Dart/Flutter 의존성 설치 (루트 `pubspec.lock` 하나) |
| `melos run analyze` | 정적 분석: Dart/Flutter(`--fatal-infos`) + Python(ruff) |
| `melos run test` | Dart·Flutter 테스트 + 서버 테스트 |
| `melos run emulator` | 안드로이드 에뮬레이터(`factory_pixel`) 켜기 |
| `melos run workout:run` | workout 앱 실행 (`apps/workout/.env` 주입) |
| `melos run workout:build -- --host engedu.aivem.xyz [apk\|aab\|both]` | 휴대폰 설치용 출시 빌드 → `dist/` (`apps/workout/.env.prod` 자동 생성, 서버 `https://engedu.aivem.xyz` — 운영 주소. `--host`는 주소를 그대로 쓴다. `-- <도메인>`이면 `https://api.<도메인>`. 두 단계 하위 주소는 Cloudflare 무료 인증서가 안 덮으므로 `api.engedu...` 금지). `-- --lan <PC IP>` = 같은 와이파이 시험용 debug APK. 끝에 `--dry-run`이면 미리보기만 (install.md 6절) |
| `melos run db:up` / `db:down` | 로컬 PostgreSQL 켜기/끄기 (포트 54329) |
| `melos run db:migrate` | 마이그레이션 최신 적용 |
| `melos run db:new -- "설명"` | 새 마이그레이션 파일 생성 |
| `melos run db:seed` | 콘텐츠 시드(`db/seed/workout/`) 검증 후 적재. 위반이 있으면 목록 출력 후 실패. 여러 번 실행해도 결과 같음 |
| `melos run db:test` | DB 보안·함수 테스트 (RLS·권한·새 표 자동 잠금·앱 규칙) |
| `melos run api:dev` | API 서버 실행 (http://localhost:8080, 문서: /docs) |
| `melos run api:test` | 서버 테스트 (DB가 떠 있으면 회원가입~로그아웃 전체 흐름까지) |

운영 서버(이 PC + Cloudflare Tunnel + 도메인)·백업·업데이트·새 PC 설치는 **`install.md`** 를 따른다(운영 API는 systemd `factory-api`가 127.0.0.1:8080에서 실행 — 켜져 있으면 `api:dev`와 포트가 겹친다).

처음 세팅 순서: `cp db/.env.example db/.env`(비밀번호 수정) → `cp backend/.env.example backend/.env`(`openssl rand -hex 32`로 JWT_SECRET) → `cp apps/workout/.env.example apps/workout/.env` → `melos run setup` → `melos run db:up` → `melos run db:migrate` → `melos run db:seed` → `melos run api:dev` → `melos run emulator` → `melos run workout:run`

## 5. 새 앱 추가하는 방법 (예: `diary`)

앱 이름(`<app>`)은 소문자·숫자·밑줄, 영문 소문자로 시작. 이 이름이 폴더명 = Dart 패키지명 = `APP_ID`.

1. **앱 만들기** (루트에서)
   ```bash
   flutter create --org dev.appfactory --project-name <app> --platforms android,ios --empty apps/<app>
   rm -f apps/<app>/pubspec.lock apps/<app>/*.iml
   ```
2. **`apps/<app>/pubspec.yaml`** — `apps/workout/pubspec.yaml`을 복사해 `name`, `description`만 바꾼다.
   반드시 `resolution: workspace`, `publish_to: none`, 의존성은 `material_ui`, `flutter_riverpod`, `go_router`, `factory_core/ui/data`(path: `../../packages/...`).
   루트 `pubspec.yaml`의 `workspace:`는 `apps/*` glob이라 따로 등록하지 않아도 된다.
3. **`apps/<app>/analysis_options.yaml`** — workout 것을 그대로 복사.
4. **코드 뼈대** — `apps/workout/lib/`(main.dart, src/app.dart, src/brand.dart, src/router.dart, src/home_page.dart)와 `test/`를 복사하고
   - `src/brand.dart`: `AppBrand(name: '<앱 표시 이름>', seedColor: Color(0xFF......))` — 앱마다 다른 건 이것뿐
   - import 경로의 `package:workout/` → `package:<app>/`
5. **환경값** — `apps/<app>/.env.example` 만들고 `.env`로 복사: `APP_ID=<app>`, `AUTH_URL=http://10.0.2.2:8080/v1/auth`, `DATA_API_URL=http://10.0.2.2:8080/v1`
6. **안드로이드 개발용 http 허용** — `apps/<app>/android/app/src/debug/AndroidManifest.xml`에 `<application android:usesCleartextTraffic="true" />` (workout 것 복사. debug 빌드에만 적용)
   **출시 서명** — workout의 `android/app/build.gradle.kts` 서명 부분(`key.properties` 읽기·`signingConfigs`·release `signingConfig`)과 `android/key.properties.example`을 복사(키 만들기는 install.md 6-2절. 없으면 디버그 키로 서명 + 경고)
7. **서버에 앱 등록** — `backend/.env`와 `backend/.env.example`의 `ALLOWED_APP_IDS`에 `,<app>` 추가 → 서버 재시작
8. **melos 실행 명령** — 루트 `pubspec.yaml`의 `scripts:`에 `workout:run`을 복사해 `<app>:run` 추가(경로만 바꿈).
   설치 파일 빌드는 `workout:build`를 복사해 `<app>:build`, `run: APP=<app> deploy/build-app.sh`
9. **앱 전용 DB 표·API가 필요하면** (6절 참고) 스키마 `<app>` 마이그레이션(표 + SELECT 권한 + 쓰기 함수) + `db/tests/test_<app>_*.py`
   + `backend/app/routers/<app>/` 패키지(`schemas.py` + 라우터들, `main.py`에 등록) + `backend/tests/test_<app>_*.py`.
   콘텐츠가 있으면 `db/seed/<app>/` + 적재 함수(`<app>_admin.load_seed`) + `seed_loader.py`/melos `db:seed` 확장
10. **확인** — `melos bootstrap` → `melos run analyze` → `melos run test` → `melos run <app>:run`
11. **Shorebird** — `cd apps/<app> && shorebird init` (로그인 필요: `shorebird login`). 생성된 `shorebird.yaml`은 커밋한다(비밀값 아님)

## 6. DB 표 추가하는 방법

1. `melos run db:new -- "create diary schema"` → `db/migrations/versions/`에 파일 생성
2. `upgrade()`에 SQL 작성 (Python 문자열 안의 SQL. 예: `db/migrations/versions/*_0003_workout_tables.py`, `*_0004_workout_functions.py`). 템플릿:
   ```sql
   CREATE SCHEMA diary;                       -- 앱 전용 표는 앱 이름 스키마에
   REVOKE ALL ON SCHEMA diary FROM PUBLIC;
   GRANT USAGE ON SCHEMA diary TO {api};      -- {api} = role_name("APP_API_DB_USER")

   CREATE TABLE diary.entries (               -- RLS는 자동으로 켜진다(이벤트 트리거)
     id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
     user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,   -- 계정 삭제 시 함께 삭제
     body text NOT NULL CHECK (length(body) <= 5000),
     created_at timestamptz NOT NULL DEFAULT now()
   );
   CREATE POLICY entries_own ON diary.entries FOR SELECT TO {api} USING (user_id = auth.uid());
   GRANT SELECT ON diary.entries TO {api};    -- 읽기만. 쓰기 권한은 주지 않는다

   -- 쓰기는 함수로만 (SECURITY DEFINER = 표 소유자 권한으로 실행 → RLS를 우회하므로 user_id 조건을 직접 쓴다)
   CREATE FUNCTION diary.save_entry(p_body text) RETURNS uuid
   LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
   AS $$
   DECLARE
     v_uid uuid := core.require_uid();        -- 로그인 없으면 UNAUTHENTICATED
     v_id uuid;
   BEGIN
     IF length(coalesce(p_body, '')) NOT BETWEEN 1 AND 5000 THEN
       PERFORM core.raise_error('INVALID_INPUT', '1–5000자로 써 주세요.');   -- → HTTP 422
     END IF;
     INSERT INTO diary.entries (user_id, body) VALUES (v_uid, p_body) RETURNING id INTO v_id;
     RETURN v_id;
   END;
   $$;
   REVOKE ALL ON FUNCTION diary.save_entry(text) FROM PUBLIC;
   GRANT EXECUTE ON FUNCTION diary.save_entry(text) TO {api};
   ```
   - 내부 도우미 함수(이름 `_`로 시작)는 API 계정에 EXECUTE를 주지 않는다.
   - 콘텐츠 표는 `USING (auth.uid() IS NOT NULL)` + `GRANT SELECT`, 쓰기는 관리자 전용 적재 함수(`<app>_admin` 스키마)로.
   - 큰 읽기 응답은 SECURITY INVOKER(기본) STABLE 함수가 jsonb 하나로 만들어도 된다(RLS 그대로 적용).
   `downgrade()`에는 되돌리는 SQL(`DROP SCHEMA diary CASCADE`)을 쓴다. 이미 커밋된 마이그레이션은 고치지 말고 새 번호로 `CREATE OR REPLACE` 한다.
3. `db/tests/`에 테스트 추가: 남의 행이 안 보이는지, 로그인 없이 0행·함수는 `UNAUTHENTICATED`인지, **API 계정이 INSERT/UPDATE/DELETE를 못 하는지**,
   함수 규칙이 맞는지. `test_security.py`의 `APP_SCHEMAS`에 새 스키마 추가(`SECURITY DEFINER` search_path 검사는 자동)
4. `melos run db:migrate && melos run db:test`
5. Data API: `backend/app/routers/<app>/` 패키지(`__init__.py`에서 `APIRouter(prefix="/<app>")`로 묶기, `schemas.py`에 모델)를 만들고 `main.py`에 등록.
   모든 라우트는 `UserDb`, 쓰기는 `SELECT diary.save_entry(:body)`처럼 DB 함수 호출. 새 에러 코드는 `errors.py`의 `DB_ERROR_STATUS`에 추가 → `backend/tests/`에 테스트
   (DB 쓰는 테스트는 `backend/tests/conftest.py`의 `wapi`처럼 한 트랜잭션 안에서 하고 rollback)
6. 앱: `packages/data`에 공통이면 저장소(Repository)를 추가, 그 앱에서만 쓰면 `apps/<app>/lib/src/data/`에 만든다

## 7. 동작 구조 (요약)

- **로그인**: 앱 → `POST /v1/auth/signup|login` (`app_id`, email, password) → access token(JWT, 30분) + refresh token(30일, DB에는 SHA-256 해시만).
  `packages/data`가 토큰을 기기 보안 저장소에 보관하고, Data API 요청에 자동으로 붙이며, 401이면 한 번 refresh 후 재시도한다.
  refresh token은 쓸 때마다 교체되고, 이미 쓴 토큰이 다시 오면 그 사용자의 토큰을 모두 폐기한다.
- **계정은 앱별**: `auth.users`는 `(app_id, email)`이 유일. 같은 이메일도 앱이 다르면 다른 계정.
- **Data API**: `UserDb` → `SET LOCAL app.user_id = <JWT sub>` → DB 정책 `user_id = auth.uid()`가 자기 데이터만 보이게 한다.

## 8. 이 PC 환경 메모 / 문제 해결

- Flutter: `~/development/flutter` (stable). Android SDK: `~/Android/Sdk`, JDK 17: `~/.local/jdk-17` (`flutter config`에 등록됨). AVD: `factory_pixel` (Android 16 / API 36)
- **빌드가 `.../.pyenv/bin/cmake`를 못 찾아 실패**: pyenv의 가짜 cmake가 PATH에 먼저 잡혀서다. `melos run <app>:run`은 SDK CMake(`~/Android/Sdk/cmake/3.22.1/bin`)를 PATH 앞에 둔다.
  직접 `flutter run` 할 때도 같은 PATH를 앞에 붙이고, 실패한 적이 있으면 `~/.pub-cache/hosted/pub.dev/jni-*/android/.cxx`를 지운다.
  (`android/local.properties`의 `cmake.dir`은 flutter가 매번 덮어써서 소용없음)
- **release 빌드가 lintVital에서 실패**(`:webview_flutter_android:lintVitalAnalyzeRelease`, `NoSuchMethodError 'List.removeLast()'`): 이 PC의 flutter jdk-dir은 JDK 17인데 AGP 9.3 lint가 내부에서 JDK 21 API를 불러 죽는다.
  `apps/<app>/android/app/build.gradle.kts`의 `lint { checkReleaseBuilds = false }`로 release 때 lintVital을 건너뛴다(새 앱도 workout 것을 복사).
- **release 빌드가 `GeneratedPluginRegistrant.java: package dev.flutter.plugins.integration_test does not exist`**: debug/통합 테스트용 생성 파일이 남은 것.
  같은 앱을 동시에 두 개 빌드하지 말고(통합 테스트 실행 중 release 빌드 등), `flutter clean` 후 다시 빌드한다.
- **에뮬레이터가 앱 실행 직후 꺼짐**: 이 PC의 GPU 가속 문제. `-gpu swiftshader_indirect`로 켠다(`melos run emulator`가 그렇게 함)
- Android SDK 관리는 새 `android` CLI 사용: `~/Android/Sdk/cmdline-tools/latest/bin/android sdk install <패키지>` (sdkmanager는 deprecated)
- 다른 프로젝트의 Postgres가 5432/5434/15432를 쓰고 있어서 이 공장은 **54329**, API 서버는 **8080**을 쓴다.
- Shorebird 릴리스/패치는 `.env`를 같이 넘긴다: `shorebird release android -- --dart-define-from-file=.env`, `shorebird patch android -- --dart-define-from-file=.env`
