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
├─ db/                 DB 설계도
│  ├─ docker-compose.yml   로컬 PostgreSQL 16
│  ├─ migrations/versions/ 표·보안 규칙(RLS)·DB 함수 마이그레이션 (SQL)
│  └─ tests/               DB 보안 테스트
└─ docs/PRD.md         workout 앱 기획서
```

## 3. 절대 규칙

1. **앱은 `packages/`만 참조한다. 앱끼리(`apps/a` → `apps/b`) 절대 참조하지 않는다.**
   두 앱이 같은 코드가 필요하면 `packages/`로 옮긴다.
2. **비밀값은 `.env`로만** 관리하고 git에 올리지 않는다. `.env.example`은 항상 최신으로 유지·커밋한다.
   - `apps/<앱>/.env` — 앱 바이너리에 그대로 들어간다(`--dart-define-from-file`). **공개돼도 되는 값만**: `APP_ID`, `AUTH_URL`, `DATA_API_URL`
   - `db/.env` — **DB 주소·계정은 여기에만.** (관리자 계정 = 마이그레이션용, API 계정 = 서버용)
   - `backend/.env` — 서버 비밀값(`JWT_SECRET`)과 `ALLOWED_APP_IDS`. 서버는 DB 접속 정보를 `db/.env`에서 읽는다
3. **DB 보안**
   - 모든 표는 RLS가 켜지고 강제된다(FORCE). 이벤트 트리거가 **새 표를 만들면 자동으로 잠근다.**
   - 새 표에는 아무 권한도 없다(`ALTER DEFAULT PRIVILEGES ... REVOKE`). **필요한 권한만 `GRANT`로 직접** 연다.
   - 사용자 데이터 표 = `user_id uuid` 컬럼 + `USING (user_id = auth.uid())` 정책 + 필요한 최소 GRANT.
   - 서버는 RLS를 우회할 수 없는 `APP_API_DB_USER` 계정으로만 접속한다. 비밀번호 해시·토큰 표는 직접 못 보고 `auth.*` DB 함수로만 다룬다.
   - 마이그레이션을 추가하면 `db/tests/`에 보안 테스트도 추가한다. `melos run db:test`가 통과해야 한다.
4. **Data API** 라우터는 반드시 `UserDb` 의존성을 쓴다(로그인 필수 + 트랜잭션마다 `app.user_id` 설정 → RLS).
   로그인 없는 요청은 DB에 가기 전에 401(`{"error":{"code","message"}}`).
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
| `melos run db:up` / `db:down` | 로컬 PostgreSQL 켜기/끄기 (포트 54329) |
| `melos run db:migrate` | 마이그레이션 최신 적용 |
| `melos run db:new -- "설명"` | 새 마이그레이션 파일 생성 |
| `melos run db:test` | DB 보안 테스트 (RLS·권한·새 표 자동 잠금) |
| `melos run api:dev` | API 서버 실행 (http://localhost:8080, 문서: /docs) |
| `melos run api:test` | 서버 테스트 (DB가 떠 있으면 회원가입~로그아웃 전체 흐름까지) |

처음 세팅 순서: `cp db/.env.example db/.env`(비밀번호 수정) → `cp backend/.env.example backend/.env`(`openssl rand -hex 32`로 JWT_SECRET) → `cp apps/workout/.env.example apps/workout/.env` → `melos run setup` → `melos run db:up` → `melos run db:migrate` → `melos run api:dev` → `melos run emulator` → `melos run workout:run`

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
7. **서버에 앱 등록** — `backend/.env`와 `backend/.env.example`의 `ALLOWED_APP_IDS`에 `,<app>` 추가 → 서버 재시작
8. **melos 실행 명령** — 루트 `pubspec.yaml`의 `scripts:`에 `workout:run`을 복사해 `<app>:run` 추가(경로만 바꿈)
9. **앱 전용 DB 표가 필요하면** (11번 참고) 스키마 `<app>`를 만드는 마이그레이션 + 보안 테스트
10. **확인** — `melos bootstrap` → `melos run analyze` → `melos run test` → `melos run <app>:run`
11. **Shorebird** — `cd apps/<app> && shorebird init` (로그인 필요: `shorebird login`). 생성된 `shorebird.yaml`은 커밋한다(비밀값 아님)

## 6. DB 표 추가하는 방법

1. `melos run db:new -- "create diary schema"` → `db/migrations/versions/`에 파일 생성
2. `upgrade()`에 SQL 작성. 템플릿:
   ```sql
   CREATE SCHEMA diary;                       -- 앱 전용 표는 앱 이름 스키마에
   REVOKE ALL ON SCHEMA diary FROM PUBLIC;
   GRANT USAGE ON SCHEMA diary TO {api};      -- {api} = role_name("APP_API_DB_USER")

   CREATE TABLE diary.entries (               -- RLS는 자동으로 켜진다(이벤트 트리거)
     id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
     user_id uuid NOT NULL DEFAULT auth.uid() REFERENCES auth.users(id) ON DELETE CASCADE,
     body text NOT NULL,
     created_at timestamptz NOT NULL DEFAULT now()
   );
   CREATE POLICY entries_own ON diary.entries
     FOR ALL TO {api} USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());
   GRANT SELECT, INSERT, UPDATE, DELETE ON diary.entries TO {api};   -- 필요한 것만
   ```
   `downgrade()`에는 되돌리는 SQL(`DROP SCHEMA diary CASCADE`)을 쓴다.
3. `db/tests/`에 테스트 추가: 남의 행이 안 보이는지, 로그인 없이 0행인지. `test_security.py`의 `APP_SCHEMAS`에 새 스키마 추가
4. `melos run db:migrate && melos run db:test`
5. Data API: `backend/app/routers/<app>.py`를 `routers/profile.py` 모양대로 만들고(`UserDb` 사용) `main.py`에 등록 → `backend/tests/`에 테스트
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
- **에뮬레이터가 앱 실행 직후 꺼짐**: 이 PC의 GPU 가속 문제. `-gpu swiftshader_indirect`로 켠다(`melos run emulator`가 그렇게 함)
- Android SDK 관리는 새 `android` CLI 사용: `~/Android/Sdk/cmdline-tools/latest/bin/android sdk install <패키지>` (sdkmanager는 deprecated)
- 다른 프로젝트의 Postgres가 5432/5434/15432를 쓰고 있어서 이 공장은 **54329**, API 서버는 **8080**을 쓴다.
- Shorebird 릴리스/패치는 `.env`를 같이 넘긴다: `shorebird release android -- --dart-define-from-file=.env`, `shorebird patch android -- --dart-define-from-file=.env`
