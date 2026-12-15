# 설치·운영 안내서 (install.md)

이 문서는 **개발자가 아니어도** 순서대로 따라 하면 되도록 썼다.
회색 상자 안의 명령은 터미널(Ctrl+Alt+T)에 **그대로 복사해 붙여 넣고 Enter**를 누르면 된다.
각 단계 끝의 **"확인"** 을 해 보고, 예상과 다르면 맨 아래 [7. 문제 해결](#7-문제-해결)을 본다.

> 문서 안의 `example.com`은 **내가 산 도메인**으로 바꿔 읽는다. (예: `myenglish.com`이면 `api.example.com` → `api.myenglish.com`)
> 경로 `~/src_claude/app_english`는 이 저장소 위치다. 다른 곳에 받았다면 그 경로로 바꾼다.

작성 기준일: 2026-12-15. Cloudflare 화면 메뉴 이름은 자주 바뀐다. 다르면 각 절의 **공식 문서 링크**를 먼저 본다.

---

## 1. 전체 그림

```
[휴대폰 앱]
   │  https://api.example.com/v1/...   (HTTPS 암호화)
   ▼
[Cloudflare]  ← 도메인·인증서(HTTPS)·보안(요청 횟수 제한 등)을 맡는 회사
   │  Cloudflare Tunnel (이 PC가 먼저 Cloudflare에 바깥으로 연결해 둔 통로)
   ▼
[이 PC]  cloudflared 프로그램
   │  http://localhost:8080   (PC 안에서만)
   ▼
[이 PC]  API 서버 (FastAPI, 127.0.0.1:8080)  ← systemd 서비스 factory-api
   │  127.0.0.1:54329
   ▼
[이 PC]  데이터베이스 PostgreSQL 16 (docker 컨테이너 app_factory_postgres)
```

- **공유기 포트포워딩·고정 IP가 필요 없다.** 이 PC가 Cloudflare 쪽으로 **나가는** 연결만 만들기 때문이다.
  그래서 방화벽은 "들어오는 연결 전부 막기"로 둬도 된다.
- API 서버와 DB는 **이 PC 안(127.0.0.1)에서만** 접속을 받는다. 인터넷에서 직접 들어올 수 없다.

### 비용

| 항목 | 비용 | 비고 |
|---|---|---|
| 도메인 (Cloudflare Registrar) | `.com` 기준 **1년 약 10~11달러(약 1만 5천 원)** | Cloudflare는 도매가 그대로 받는다. 정확한 값은 구매 화면 가격을 본다. 매년 자동 갱신(기본 켜짐) |
| Cloudflare 계정·DNS·HTTPS 인증서 | 무료 (Free 요금제) | |
| Cloudflare Tunnel | 무료 | |
| 이 PC 전기료·인터넷 | 기존 비용 | PC를 24시간 켜 둬야 한다 |
| (별도) Google Play 개발자 등록 | 1회 25달러 | 앱 출시할 때 |

---

## 2. 새 PC에 처음부터 설치하기 (개발 도구)

> 이 PC에는 이미 다 설치돼 있다. **새 PC로 옮기거나 다시 설치할 때만** 이 절을 따른다.
> 대상: Ubuntu 22.04/24.04 (이 PC는 Ubuntu 22.04, 커널 6.8)

### 2-1. 기본 도구

```bash
sudo apt-get update
sudo apt-get install -y git curl unzip xz-utils zip libglu1-mesa clang cmake ninja-build pkg-config openssl
```

### 2-2. Docker (DB를 돌리는 프로그램)

공식 문서: https://docs.docker.com/engine/install/ubuntu/ (apt 저장소 방식)

```bash
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo $VERSION_CODENAME) stable" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
sudo apt-get update
sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
sudo usermod -aG docker $USER     # sudo 없이 docker 쓰기 (https://docs.docker.com/engine/install/linux-postinstall/)
sudo systemctl enable --now docker   # PC 켜질 때 docker 자동 시작
```

**로그아웃 후 다시 로그인**(또는 재부팅)해야 docker 그룹이 적용된다.
확인: `docker run --rm hello-world` → "Hello from Docker!"가 나오면 성공.

### 2-3. uv (Python 도구)

공식 문서: https://docs.astral.sh/uv/getting-started/installation/

```bash
curl -LsSf https://astral.sh/uv/install.sh | sh
```

터미널을 새로 연 뒤 확인: `uv --version`

### 2-4. JDK 17, Flutter, Android SDK

공식 문서: https://docs.flutter.dev/get-started/install/linux/android

1. **JDK 17** — `~/.local/jdk-17`에 둔다 (이 PC 방식). 예: Eclipse Temurin 17 압축 파일을 받아 풀기
   ```bash
   mkdir -p ~/.local && cd ~/.local
   curl -L -o jdk17.tar.gz "https://api.adoptium.net/v3/binary/latest/17/ga/linux/x64/jdk/hotspot/normal/eclipse"
   mkdir jdk-17 && tar -xzf jdk17.tar.gz -C jdk-17 --strip-components=1 && rm jdk17.tar.gz
   ```
2. **Flutter** — `~/development/flutter` (stable 채널)
   ```bash
   mkdir -p ~/development && cd ~/development
   git clone -b stable https://github.com/flutter/flutter.git
   ```
3. **Android SDK** — Android Studio를 설치해 SDK를 `~/Android/Sdk`에 받거나, 공식 문서의 명령줄 도구 방식을 따른다.
   SDK 패키지 설치는 새 `android` CLI를 쓴다(sdkmanager는 더 이상 권장되지 않음):
   ```bash
   ~/Android/Sdk/cmdline-tools/latest/bin/android sdk install "platform-tools" "platforms;android-36" "build-tools;36.0.0" "emulator" "system-images;android-36;google_apis;x86_64" "cmake;3.22.1"
   ```
4. **PATH 등록** — 아래를 `~/.bashrc` 맨 끝에 붙인다
   ```bash
   cat >> ~/.bashrc <<'EOF'
   # 앱 공장 도구
   export JAVA_HOME="$HOME/.local/jdk-17"
   export ANDROID_HOME="$HOME/Android/Sdk"
   export PATH="$HOME/development/flutter/bin:$HOME/.pub-cache/bin:$HOME/.local/bin:$HOME/.shorebird/bin:$JAVA_HOME/bin:$ANDROID_HOME/platform-tools:$PATH"
   EOF
   source ~/.bashrc
   flutter config --jdk-dir="$HOME/.local/jdk-17" --android-sdk="$HOME/Android/Sdk"
   flutter doctor --android-licenses     # 질문마다 y
   ```
   `~/.pub-cache/bin`은 `melos` 명령이 들어가는 곳이다.
5. **에뮬레이터(AVD) 만들기** — 이름은 꼭 `factory_pixel` (`melos run emulator`가 이 이름을 쓴다)
   ```bash
   ~/Android/Sdk/cmdline-tools/latest/bin/avdmanager create avd -n factory_pixel -k "system-images;android-36;google_apis;x86_64" -d pixel_8
   ```

확인: `flutter doctor` → Flutter, Android toolchain 항목이 초록색 체크.

### 2-5. melos, gh, Shorebird

```bash
dart pub global activate melos        # melos 명령 (~/.pub-cache/bin)
melos --version

# GitHub CLI (https://github.com/cli/cli/blob/trunk/docs/install_linux.md)
sudo apt-get install -y gh   # 안 되면 위 문서의 apt 저장소 추가 방법을 따른다
gh auth login

# Shorebird (코드 푸시, https://docs.shorebird.dev/)
curl --proto '=https' --tlsv1.2 https://raw.githubusercontent.com/shorebirdtech/install/main/install.sh -sSf | bash
shorebird --version
```

### 2-6. 저장소 받기와 개발 환경 확인

```bash
mkdir -p ~/src_claude && cd ~/src_claude
gh repo clone <깃허브계정>/app_english
cd app_english
```

이후는 `CLAUDE.md` 4절의 **"처음 세팅 순서"** 를 그대로 따른다. 이 PC 특유의 문제 두 가지:

- **빌드가 `.../.pyenv/bin/cmake`를 못 찾아 실패** → `melos run workout:run`으로 실행한다(SDK CMake를 PATH 앞에 둠). 직접 `flutter run`할 때는
  `PATH="$HOME/Android/Sdk/cmake/3.22.1/bin:$PATH"`를 앞에 붙이고, 한 번 실패했다면 `rm -rf ~/.pub-cache/hosted/pub.dev/jni-*/android/.cxx`
- **에뮬레이터가 앱 실행 직후 꺼짐** → GPU 문제. `melos run emulator`(소프트웨어 그래픽 `-gpu swiftshader_indirect`)로 켠다.

---

## 3. 운영 서버 만들기 (이 PC)

### 3-1. 운영용 비밀값 준비

비밀값 파일 두 개를 만든다. **이 파일들은 절대 git에 올리지 않는다**(`.gitignore`에 이미 들어 있음).

```bash
cd ~/src_claude/app_english
[ -f db/.env ] || cp db/.env.example db/.env
[ -f backend/.env ] || cp backend/.env.example backend/.env
```

강한 무작위 값 만들기 (실행할 때마다 새 값이 나온다. 각각 복사해 둔다):

```bash
openssl rand -hex 24   # DB 관리자 비밀번호용
openssl rand -hex 24   # DB API 계정 비밀번호용
openssl rand -hex 32   # JWT_SECRET 용 (64글자)
```

> 비밀번호는 위처럼 **영문·숫자만** 쓰는 게 안전하다(특수문자는 일부 스크립트에서 문제가 될 수 있음).

**`db/.env`** (편집: `nano db/.env`, 저장 Ctrl+O → Enter, 나가기 Ctrl+X)

| 키 | 운영 값 |
|---|---|
| `POSTGRES_HOST` | `localhost` |
| `POSTGRES_PORT` | `54329` |
| `POSTGRES_DB` | `app_factory` |
| `POSTGRES_ADMIN_USER` | `factory_admin` |
| `POSTGRES_ADMIN_PASSWORD` | 위에서 만든 값 1 |
| `APP_API_DB_USER` | `factory_api` |
| `APP_API_DB_PASSWORD` | 위에서 만든 값 2 |

**`backend/.env`**

| 키 | 운영 값 |
|---|---|
| `JWT_SECRET` | 위에서 만든 64글자 값. **바꾸면 모든 사용자가 다시 로그인해야 한다** |
| `JWT_ACCESS_TTL_MINUTES` | `30` |
| `JWT_REFRESH_TTL_DAYS` | `30` |
| `ALLOWED_APP_IDS` | `workout` (앱이 늘면 `workout,diary` 처럼 쉼표로) |
| `ENABLE_DOCS` | **`false`** — API 문서(`/docs`, `/redoc`, `/openapi.json`)를 끈다(404). 개발 PC에서는 `true`(기본값) |

파일 권한을 나만 읽게:

```bash
chmod 600 db/.env backend/.env
```

> ⚠️ **이미 DB를 만든 뒤에 비밀번호를 바꾸는 경우** — `.env`만 고치면 적용되지 않는다. DB 안의 비밀번호도 같이 바꿔야 한다.
> (DB 관리자 비밀번호는 컨테이너를 **처음** 만들 때만, API 계정 비밀번호는 첫 마이그레이션 때만 쓰인다.)
> ```bash
> # 예: API 계정 비밀번호를 새 값으로 (작은따옴표 안에 새 비밀번호)
> docker exec -it app_factory_postgres psql -U factory_admin -d app_factory -c "ALTER ROLE factory_api PASSWORD '새비밀번호'"
> # 예: 관리자 비밀번호
> docker exec -it app_factory_postgres psql -U factory_admin -d app_factory -c "ALTER ROLE factory_admin PASSWORD '새비밀번호'"
> ```
> 그다음 `db/.env`를 같은 값으로 고치고 `sudo systemctl restart factory-api`.
>
> 참고: 2026-12-15 현재 이 PC의 `db/.env`, `backend/.env`는 이미 예시값이 아닌 무작위 값으로 바뀌어 있다.

### 3-2. DB 켜기·표 만들기·콘텐츠 넣기

```bash
cd ~/src_claude/app_english
melos run setup        # 처음 한 번 (의존성 설치)
melos run db:up        # DB 컨테이너 켜기
melos run db:migrate   # 표·보안 규칙 만들기 (여러 번 해도 안전)
melos run db:seed      # 학습 콘텐츠 넣기 (여러 번 해도 결과 같음)
```

확인:
```bash
docker ps --format '{{.Names}}  {{.Status}}  {{.Ports}}' | grep app_factory
```
→ `app_factory_postgres  Up ... (healthy)  127.0.0.1:54329->5432/tcp` 이면 성공.
`127.0.0.1:`로 시작하면 이 PC 안에서만 접속된다는 뜻이다(안전).

DB 자동 시작: `db/docker-compose.yml`에 `restart: unless-stopped`가 있어서 **PC를 켜면 docker가 DB를 알아서 다시 켠다**
(단, `melos run db:down`으로 직접 끈 경우는 다시 `melos run db:up` 해야 함).

### 3-3. API 서버를 운영 모드로 상시 실행 (systemd 서비스)

개발할 때 쓰는 `melos run api:dev`(`fastapi dev`)는 **코드가 바뀌면 자동 재시작하는 개발용**이고 `0.0.0.0`(모든 네트워크)에서 받는다.
운영에서는 대신 `fastapi run`(자동 재시작 없음, 작업자 2개)을 **127.0.0.1에서만** 받게 하고, systemd가 다음을 맡는다.

- PC가 켜지면 **로그인하지 않아도** 자동 시작
- 서버가 죽으면 5초 뒤 자동 재시작
- 로그는 `journalctl`로 본다

서비스 파일은 저장소에 있다:

| 파일 | 하는 일 |
|---|---|
| `deploy/factory-api.service` | API 서버 서비스 (127.0.0.1:8080, `--proxy-headers --forwarded-allow-ips 127.0.0.1`) |
| `deploy/factory-db-backup.service` + `.timer` | 매일 새벽 4시 DB 백업 (6-1절) |
| `deploy/backup-db.sh` | 백업 스크립트 |
| `deploy/install-services.sh` | 위 파일들을 이 PC 경로·사용자에 맞춰 설치 |
| `deploy/cloudflared-appfactory.service` | (선택) 앱 공장 전용 터널을 따로 만들 때만 (4-3절 B) |

설치 전에 개발 서버가 켜져 있으면 끈다(같은 8080 포트를 쓰기 때문). 개발 서버를 띄운 터미널에서 Ctrl+C.

```bash
cd ~/src_claude/app_english
sudo deploy/install-services.sh
```

확인:
```bash
systemctl status factory-api --no-pager     # "active (running)" 초록색
curl http://127.0.0.1:8080/health           # {"status":"ok"}
```

자주 쓰는 명령:

| 하고 싶은 것 | 명령 |
|---|---|
| 로그 실시간 보기 (Ctrl+C로 나가기) | `journalctl -u factory-api -f` |
| 최근 1시간 로그 | `journalctl -u factory-api --since "1 hour ago"` |
| 재시작 (코드·.env 바꾼 뒤) | `sudo systemctl restart factory-api` |
| 멈추기 / 켜기 | `sudo systemctl stop factory-api` / `sudo systemctl start factory-api` |
| 부팅 시 자동 시작 끄기 | `sudo systemctl disable factory-api` |

**왜 `--proxy-headers --forwarded-allow-ips 127.0.0.1` 인가**: 인터넷 요청은 같은 PC의 cloudflared가 대신 전달하므로, 서버 입장에서는 모든 요청이 127.0.0.1에서 온 것처럼 보인다.
cloudflared는 실제 접속자 IP와 `https` 여부를 `X-Forwarded-For`/`X-Forwarded-Proto` 머리글에 담아 넘긴다. 이 두 옵션은 "127.0.0.1(=cloudflared)이 보낸 머리글만 믿어라"는 뜻이다.
그래서 로그에 실제 접속자 IP가 찍힌다. (공식 문서: https://fastapi.tiangolo.com/deployment/https/ , https://fastapi.tiangolo.com/advanced/behind-a-proxy/ , 작업자: https://fastapi.tiangolo.com/deployment/server-workers/)

> **개발과 운영이 같은 PC·같은 DB다.** 운영 서비스가 켜져 있으면 에뮬레이터 앱(`http://10.0.2.2:8080`)도 운영 서버에 붙는다.
> 서버 코드를 고치며 `melos run api:dev`를 쓰고 싶으면: `sudo systemctl stop factory-api` → 개발 → 끝나면 `sudo systemctl start factory-api`.
> `melos run db:test`, `melos run api:test`는 트랜잭션을 되돌려(rollback) 실제 데이터를 바꾸지 않게 만들어져 있지만, 출시 뒤에는 테스트 전에 백업을 한 번 받아 두는 것을 권한다.

---

## 4. Cloudflare 설정 (도메인 + 터널 + HTTPS + 보안)

### 4-1. Cloudflare 가입과 도메인 구매

공식 문서: https://developers.cloudflare.com/registrar/get-started/register-domain/

1. https://dash.cloudflare.com/sign-up 에서 가입한다. **가입 이메일 인증을 꼭 끝낸다**(인증 안 하면 도메인을 못 산다).
2. 대시보드 왼쪽 메뉴에서 **Domain Registration → Register Domains**(도메인 등록) 화면으로 간다.
3. 원하는 이름(예: `myenglish`)을 입력 → **Search**.
4. 마음에 드는 도메인 옆 **Purchase**(구매)를 누른다.
5. **Payment option**에서 기간(1년)을 고른다. 가격이 바뀌는 것을 확인한다.
6. 연락처를 **영문(ASCII)** 으로 입력한다: 이름·성(각 2글자 이상), 이메일, 국가번호 포함 전화번호(+82), 주소, 도시, 도/시, 국가(South Korea), 우편번호.
   (공개 WHOIS에는 Cloudflare가 기본으로 개인정보를 가려 준다.)
7. **Payment**에 카드 등 결제 수단을 넣는다.
8. 약관 확인 후 **Complete purchase**.
9. 자동 갱신(Auto-renew)은 기본으로 켜져 있다. **끄지 않는다** — 도메인이 만료되면 앱이 서버에 접속할 수 없다.

확인: 대시보드 첫 화면(계정 홈)의 도메인 목록에 새 도메인이 보이고, 상태가 **Active** 가 된다(몇 분~최대 몇 시간).
Cloudflare에서 산 도메인은 DNS도 자동으로 Cloudflare가 맡으므로 따로 "사이트 추가"를 할 필요가 없다.

### 4-2. HTTPS(SSL/TLS) 설정

1. 대시보드에서 도메인 선택 → **SSL/TLS → Overview**.
   암호화 모드는 **Automatic SSL/TLS(자동, 권장)** 를 그대로 둔다.
   터널로 들어오는 요청은 Cloudflare와 cloudflared 사이가 **이 설정과 별개로 항상 암호화**된다.
   (https://developers.cloudflare.com/ssl/origin-configuration/ssl-modes/ , https://developers.cloudflare.com/tunnel/troubleshooting/https-origins/)
2. **SSL/TLS → Edge Certificates** 에서
   - **Always Use HTTPS**: 켜기 (http로 오면 https로 돌려보냄)
   - **Minimum TLS Version**: `TLS 1.2`
   - **Automatic HTTPS Rewrites**: 켜기(기본)

### 4-3. Cloudflare Tunnel 만들기

공식 문서: https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/get-started/create-remote-tunnel/

> ⚠️ **이 PC에는 이미 다른 프로젝트의 터널(`cloudflared.service`, 실행 중)이 하나 있다.** (2026-12-15 확인, cloudflared 2026.11.1 apt 패키지)
> - **A. 그 터널이 같은 Cloudflare 계정에 있다면(권장, 가장 쉬움)**: 새 터널을 만들지 말고 그 터널에 **경로만 추가**한다 → 4-4절로 바로 간다.
> - **B. 다른 계정이거나 따로 관리하고 싶다면**: 아래 "B 방법"을 따른다. 이때 대시보드가 보여 주는 `sudo cloudflared service install ...` 명령은 **실행하지 않는다**
>   (이미 있는 `cloudflared.service`와 이름이 겹쳐 실패하거나 기존 터널을 건드릴 수 있음).
> - **새 PC(터널 없음)**: 아래 "새 PC" 방법을 따른다.

#### cloudflared 설치 (새 PC만. 이 PC는 이미 설치됨)

공식 저장소: https://pkg.cloudflare.com/

```bash
sudo mkdir -p --mode=0755 /usr/share/keyrings
curl -fsSL https://pkg.cloudflare.com/cloudflare-main.gpg | sudo tee /usr/share/keyrings/cloudflare-main.gpg >/dev/null
echo "deb [signed-by=/usr/share/keyrings/cloudflare-main.gpg] https://pkg.cloudflare.com/cloudflared $(. /etc/os-release && echo $VERSION_CODENAME) main" | sudo tee /etc/apt/sources.list.d/cloudflared.list
sudo apt-get update && sudo apt-get install -y cloudflared
cloudflared --version
```

apt로 설치했으므로 업데이트는 OS 업데이트(`sudo apt upgrade`)로 같이 된다.

#### 터널 만들기 (대시보드)

1. Cloudflare 대시보드 → **Networking → Tunnels** (일부 계정은 **Zero Trust → Networks → Tunnels**).
2. **Create a tunnel** → 종류는 **Cloudflared** → 이름 `app-factory` → **Create Tunnel**(Save tunnel).
3. 운영체제 **Debian**(64-bit) 선택. 화면에 설치 명령과 `sudo cloudflared service install eyJ...` 명령이 보인다.
   - **새 PC**: 마지막의 `sudo cloudflared service install eyJ...` 명령을 복사해 터미널에서 실행한다.
     → `cloudflared.service`가 만들어지고 부팅 시 자동 시작된다.
   - **B 방법(이 PC에 터널이 이미 있음)**: `eyJ`로 시작하는 **토큰 부분만** 복사한 뒤
     ```bash
     sudo mkdir -p /etc/cloudflared
     sudo nano /etc/cloudflared/appfactory.token      # 토큰 한 줄 붙여넣기 → 저장
     sudo chmod 600 /etc/cloudflared/appfactory.token
     sudo cp ~/src_claude/app_english/deploy/cloudflared-appfactory.service /etc/systemd/system/
     sudo systemctl daemon-reload
     sudo systemctl enable --now cloudflared-appfactory
     ```
     토큰은 비밀값이다. 저장소나 메신저에 붙여 넣지 않는다.
4. 대시보드에서 연결 상태가 **Connected/Healthy**가 되면 **Next/Continue**.

확인:
```bash
systemctl status cloudflared --no-pager              # 새 PC
systemctl status cloudflared-appfactory --no-pager   # B 방법
```
→ `active (running)`, 로그에 `Registered tunnel connection`이 보이면 성공.
(회사 등 방화벽이 심한 곳이면 바깥으로 나가는 7844 포트가 열려 있어야 한다.)

### 4-4. 공개 주소 `api.example.com` 연결

1. **Networking → Tunnels** → 사용할 터널 이름 클릭 (A 방법이면 기존 터널, 아니면 `app-factory`).
2. **Routes** 탭(옛 화면: **Public Hostname** 탭) → **Add route** → **Published application**(옛 화면: **Add a public hostname**).
3. 입력:
   - **Subdomain**: `api`
   - **Domain**: 산 도메인 선택 (`example.com`)
   - **Path**: 비움
   - **Service URL**: `http://localhost:8080` (옛 화면: Type `HTTP`, URL `localhost:8080`)
4. **Add route**(Save). DNS 레코드(`api` CNAME → 터널)는 자동으로 만들어진다.

확인 (휴대폰 데이터망이나 아무 PC에서):
```bash
curl https://api.example.com/health
```
→ `{"status":"ok"}` 이면 **인터넷에서 서버에 접속되는 것**이다. 브라우저로 `https://api.example.com/health`를 열어 봐도 된다.

> 주소 하나(`api.`)만 쓰는 이유: 하위 도메인이 두 단계(`a.b.example.com`)이면 유료 인증서가 필요하다.

### 4-5. 권장 보안 설정

#### (1) 로그인 API 요청 횟수 제한 (무료 1개 규칙)

비밀번호를 마구 대입하는 공격을 늦춘다. 공식 문서: https://developers.cloudflare.com/waf/rate-limiting-rules/
무료 요금제 조건: 규칙 1개, 기준은 IP, 측정 시간 10초, 차단 시간 10초.

1. 도메인 선택 → **Security → Security rules**(옛 화면: **Security → WAF → Rate limiting rules**) → **Create rule → Rate limiting rule**.
2. 이름: `auth-rate-limit`
3. 조건(If incoming requests match): **Field** `URI Path`, **Operator** `starts with`, **Value** `/v1/auth/`
   (또는 Edit expression: `starts_with(http.request.uri.path, "/v1/auth/")`)
4. **With the same characteristics**: IP (무료는 고정)
5. **When rate exceeds**: Requests `10`, Period `10 seconds`
6. **Then take action**: `Block`, Duration `10 seconds`
7. **Deploy**.

확인: 아래를 실행하면 마지막 몇 줄에서 `429`가 나온다(정상 사용자는 10초에 10번 로그인하지 않는다).
```bash
for i in $(seq 1 15); do curl -s -o /dev/null -w "%{http_code}\n" -X POST https://api.example.com/v1/auth/login -H 'content-type: application/json' -d '{}'; done
```

#### (2) 운영에서 API 문서(`/docs`) 숨기기

**1차 방어 — 서버에서 끄기**: 운영 `backend/.env`에 `ENABLE_DOCS=false`를 넣는다(3-1절). 그러면 서버가 `/docs`, `/redoc`, `/openapi.json`을 아예 만들지 않아 **404**가 된다.
(앱은 이 주소들을 쓰지 않는다. 문서를 보고 싶으면 개발 PC에서 `ENABLE_DOCS=true`(기본값)로 `melos run api:dev`를 띄워 본다.)

```bash
grep ENABLE_DOCS ~/src_claude/app_english/backend/.env      # → ENABLE_DOCS=false
sudo systemctl restart factory-api
curl -s -o /dev/null -w "%{http_code}\n" http://127.0.0.1:8080/docs   # → 404
```

**2차 방어 — Cloudflare 규칙**: 설정 실수로 서버 쪽이 켜져도 바깥에서는 못 보도록 아래 규칙도 **같이** 둔다.
공식 문서: https://developers.cloudflare.com/waf/custom-rules/ (무료 요금제 5개 규칙)

1. **Security → Security rules → Create rule → Custom rule**(옛 화면: **WAF → Custom rules**).
2. 이름: `hide-api-docs`
3. **Edit expression**에 붙여넣기:
   ```
   (http.host eq "api.example.com" and (http.request.uri.path in {"/docs" "/docs/oauth2-redirect" "/redoc" "/openapi.json"}))
   ```
   (`api.example.com`을 내 주소로 바꾼다)
4. Action: **Block** → **Deploy**.

확인: `curl -s -o /dev/null -w "%{http_code}\n" https://api.example.com/docs` → `403`.

#### (3) Bot Fight Mode — 켜지 않는다

Bot Fight Mode는 사람이 아닌 프로그램 요청에 확인 과제를 내는데, **휴대폰 앱의 API 요청도 막힐 수 있다**. API 전용 도메인에서는 끈 상태로 둔다.
(https://developers.cloudflare.com/bots/get-started/bot-fight-mode/)

---

## 5. 앱을 운영 서버에 연결해 출시용으로 빌드

### 5-1. 운영용 앱 환경값 파일

`apps/workout/.env`는 개발용(에뮬레이터 → `http://10.0.2.2:8080`)으로 둔다. 운영용은 **별도 파일 `apps/workout/.env.prod`** 를 만든다.
(`.env.*`는 `.gitignore`로 커밋되지 않는다. 다만 이 값들은 앱 안에 그대로 들어가 누구나 볼 수 있는 **공개값**이다. 비밀값은 넣지 않는다.)

```bash
cd ~/src_claude/app_english/apps/workout
cat > .env.prod <<'EOF'
APP_ID=workout
AUTH_URL=https://api.example.com/v1/auth
DATA_API_URL=https://api.example.com/v1
PRIVACY_POLICY_URL=https://oc-jspark.github.io/app_english/privacy-policy.html
ACCOUNT_DELETION_URL=https://oc-jspark.github.io/app_english/account-deletion.html
EOF
```

`example.com`을 내 도메인으로 바꾼다. 개인정보처리방침·계정 삭제 안내 주소(GitHub Pages)는 실제로 열리는지 브라우저에서 확인한다.

### 5-2. 출시 빌드

공식 문서: https://docs.flutter.dev/deployment/android

#### 출시 서명 키 만들기 (처음 한 번만)

Google Play에 올리는 앱은 **나만 가진 서명 키(업로드 키)** 로 서명해야 한다.
`apps/workout/android/app/build.gradle.kts`는 이미 준비돼 있어서, **`apps/workout/android/key.properties` 파일이 있으면 그 키로 서명**한다.
이 파일이 없어도 빌드는 되지만 개발용 디버그 키로 서명된다(그 파일은 **Google Play에 올릴 수 없다**).
공식 문서: https://docs.flutter.dev/deployment/android#sign-the-app

1. **키 파일 만들기** — 터미널에 아래를 그대로 붙여넣는다(`keytool`은 JDK 17에 들어 있다).
   ```bash
   ~/.local/jdk-17/bin/keytool -genkey -v -keystore ~/upload-keystore.jks -keyalg RSA \
           -storetype JKS -keysize 2048 -validity 10000 -alias upload
   ```
   - 다른 PC라 이 경로에 없으면 `flutter doctor -v`에서 `Java binary at:` 뒤 경로의 마지막 `java`를 `keytool`로 바꿔 쓴다.
   - **keystore 비밀번호**를 두 번 묻는다 → `openssl rand -hex 16`으로 만든 영문·숫자 값을 쓰고 비밀번호 관리자에 적어 둔다.
   - 이름·조직·도시 등을 묻는다 → 아무 값이나 넣어도 된다(앱 사용자에게 보이지 않는다). 마지막 `[no]:` 질문에는 `yes`.
   - 키 비밀번호를 따로 물으면 그냥 Enter(= keystore 비밀번호와 같게).
   - 결과: 홈 폴더에 `upload-keystore.jks` 파일이 생긴다. **이 파일은 저장소 폴더 안에 두지 않는다.**
2. **설정 파일 만들기**
   ```bash
   cd ~/src_claude/app_english/apps/workout/android
   cp key.properties.example key.properties
   nano key.properties      # 저장 Ctrl+O → Enter, 나가기 Ctrl+X
   chmod 600 key.properties ~/upload-keystore.jks
   ```
   내용(꺾쇠 `<>` 없이):
   ```properties
   storePassword=1번에서 정한 비밀번호
   keyPassword=1번에서 정한 비밀번호
   keyAlias=upload
   storeFile=/home/jspark/upload-keystore.jks
   ```
   `storeFile`은 **전체 경로**로 쓴다(`~` 쓰지 않음. 내 홈 경로는 `echo $HOME`으로 확인).
3. **확인** — 어떤 키로 서명되는지 본다(빌드 없이 몇십 초):
   ```bash
   cd ~/src_claude/app_english/apps/workout/android
   JAVA_HOME=~/.local/jdk-17 ./gradlew -q :app:signingReport | grep -A3 "Variant: release$"
   ```
   `Config: release`, `Alias: upload`가 나오면 내 키다. `Config: debug`면 `key.properties`가 없거나 위치가 틀린 것이다.
   (이때 Gradle은 `경고: android/key.properties가 없어 ...`를 출력한다. `flutter build`는 평소 Gradle 로그를 숨기므로 `-v`를 붙여야 보인다.)
   빌드한 뒤 결과 파일로도 확인할 수 있다:
   `~/.local/jdk-17/bin/keytool -printcert -jarfile ../build/app/outputs/bundle/release/app-release.aab` → 소유자(Owner)가 1번에서 넣은 이름.
4. **백업** — `upload-keystore.jks`와 비밀번호를 **PC 밖 안전한 곳 두 군데 이상**(비밀번호 관리자, 암호화한 USB 등)에 보관한다.
   잃어버리면 같은 앱의 업데이트를 올릴 수 없다(Play App Signing을 쓰면 Play Console에서 업로드 키 재설정을 요청할 수 있지만 며칠 걸린다).
   `key.properties`, `*.jks`, `*.keystore`는 `.gitignore`에 있어 git에 올라가지 않는다. **메신저·이메일·클라우드 공유 폴더에도 올리지 않는다.**

> 처음 Play Console에 앱을 만들 때 **Play App Signing**(기본값, 권장)을 쓴다. 그러면 Google이 실제 배포 키를 보관하고, 내 키는 "업로드 키" 역할만 한다.

#### 빌드

Shorebird(나중에 코드 푸시로 고칠 수 있게) 출시 빌드 — 권장:

```bash
cd ~/src_claude/app_english/apps/workout
PATH="$HOME/Android/Sdk/cmake/3.22.1/bin:$PATH" shorebird release android -- --dart-define-from-file=.env.prod
```

Shorebird 없이 일반 빌드:

```bash
cd ~/src_claude/app_english/apps/workout
PATH="$HOME/Android/Sdk/cmake/3.22.1/bin:$PATH" flutter build appbundle --release --dart-define-from-file=.env.prod
```

결과 파일: `apps/workout/build/app/outputs/bundle/release/app-release.aab` → Google Play Console에 올린다.

나중에 Dart 코드만 고쳐 배포(패치)할 때도 **같은 파일**을 넘긴다:
`shorebird patch android -- --dart-define-from-file=.env.prod`

### 5-3. http 허용은 개발용에만

`apps/workout/android/app/src/debug/AndroidManifest.xml`에만 `usesCleartextTraffic="true"`가 있다.
**release 빌드에는 들어가지 않으므로** 출시 앱은 `https://`로만 통신한다. `src/main/AndroidManifest.xml`에 이 설정을 넣지 않는다.

확인: 출시 빌드를 휴대폰에 설치해(내부 테스트 트랙 등) **와이파이를 끄고 데이터망으로** 회원가입·로그인이 되는지 본다.

---

## 6. 운영

### 6-1. 백업

`install-services.sh`가 **매일 새벽 4시 자동 백업**을 켠다. PC가 그 시각에 꺼져 있었으면 켜진 뒤 한 번 실행한다.

- 저장 위치: `~/backups/app_factory/app_factory-날짜-시각.dump`
- 보관: 14일 지난 파일은 자동 삭제
- 형식: `pg_dump` custom 형식(압축됨). 회원 정보(이메일·비밀번호 해시)가 들어 있으니 **개인정보로 취급**한다(폴더 권한은 나만 읽기).

```bash
sudo systemctl start factory-db-backup         # 지금 바로 백업
journalctl -u factory-db-backup -n 20          # 결과 ("백업 완료: ...")
ls -lh ~/backups/app_factory/                  # 파일 목록
systemctl list-timers factory-db-backup.timer  # 다음 실행 시각
```

**PC 밖에도 보관한다** (PC 디스크가 고장 나면 같은 PC의 백업도 함께 사라진다). 최소 주 1회:
- USB 외장 디스크: `cp ~/backups/app_factory/*.dump /media/$USER/<USB이름>/`
- 클라우드에 올릴 때는 **암호화해서**: `gpg -c 파일.dump` → 생긴 `.gpg` 파일만 올린다(비밀번호는 따로 보관).

**복구 연습 (한 달에 한 번 권장)** — 백업이 진짜 되살아나는지 임시 DB에 풀어 본다. 운영 데이터는 건드리지 않는다.

```bash
cd ~/src_claude/app_english
LATEST=$(ls -t ~/backups/app_factory/*.dump | head -1); echo "$LATEST"
docker exec app_factory_postgres createdb -U factory_admin restore_test
docker exec -i app_factory_postgres pg_restore -U factory_admin -d restore_test --exit-on-error < "$LATEST" && echo "복구 성공"
docker exec app_factory_postgres psql -U factory_admin -d restore_test -c "SELECT count(*) AS users FROM auth.users"
docker exec app_factory_postgres dropdb -U factory_admin restore_test     # 연습용 DB 지우기
```

**실제 사고로 복구해야 할 때** (DB가 망가졌을 때. 반드시 먼저 현재 상태를 한 번 더 백업해 둔다):

```bash
sudo systemctl stop factory-api
docker exec app_factory_postgres dropdb -U factory_admin app_factory
docker exec app_factory_postgres createdb -U factory_admin app_factory
docker exec -i app_factory_postgres pg_restore -U factory_admin -d app_factory --exit-on-error < 복구할파일.dump
sudo systemctl start factory-api
curl http://127.0.0.1:8080/health
```

새 PC로 옮기는 경우: 2절 설치 → `db/.env`, `backend/.env`를 옛 PC와 **같은 값**으로 → `melos run db:up` → `melos run db:migrate`(API 계정 생성) → 위 "실제 사고 복구" 명령.

### 6-2. 업데이트 (새 코드 반영)

```bash
cd ~/src_claude/app_english
sudo systemctl start factory-db-backup && journalctl -u factory-db-backup -n 3   # 1) 먼저 백업
git pull                                   # 2) 새 코드 받기
uv sync --all-packages                     # 3) Python 의존성 맞추기
melos run db:migrate                       # 4) DB 변경 적용
melos run db:seed                          # 5) 콘텐츠가 바뀌었으면
sudo systemctl restart factory-api         # 6) 서버 재시작
curl https://api.example.com/health        # 7) 확인
journalctl -u factory-api -n 50            # 8) 에러 없는지
```

`deploy/` 안의 서비스 파일이 바뀌었으면 `sudo deploy/install-services.sh`를 다시 실행한다.

### 6-3. 상태 확인·감시

| 무엇 | 명령 / 방법 |
|---|---|
| 바깥에서 서버 살아 있나 | `curl https://api.example.com/health` |
| API 서버 | `systemctl status factory-api --no-pager` |
| 터널 | `systemctl status cloudflared --no-pager` + 대시보드 **Networking → Tunnels** 상태 Healthy |
| DB | `docker ps \| grep app_factory` → `(healthy)` |
| 디스크 남은 공간 | `df -h ~` (80% 넘으면 오래된 백업·로그 정리) |

**자동 알림(권장, 무료)**: UptimeRobot 같은 외부 감시 서비스에 `https://api.example.com/health`를 5분 간격으로 등록하면, 서버가 죽었을 때 이메일로 알려 준다.

로그 보관 기간 정하기: 서버 로그(접속 IP 포함)는 journald에 쌓인다. 개인정보처리방침의 "서버 로그 보관 기간"과 맞추려면 예를 들어 30일로:
```bash
sudo mkdir -p /etc/systemd/journald.conf.d
printf '[Journal]\nMaxRetentionSec=30day\n' | sudo tee /etc/systemd/journald.conf.d/retention.conf
sudo systemctl restart systemd-journald
```

### 6-4. PC가 꺼지거나 잠들면

**이 PC가 꺼지거나 절전(잠자기)에 들어가면 앱이 서버에 접속할 수 없다.** 사용자는 로그인·학습 기록 저장이 안 된다.

1. **절전·최대 절전 끄기**
   ```bash
   sudo systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target
   ```
   확인: `systemctl status suspend.target` → `masked`.
   화면 설정(설정 → 전원)에서 "자동 절전"도 끔으로 둔다. 화면 끄기(화면 보호기)는 괜찮다.
2. **정전 뒤 자동 켜짐**: PC BIOS/UEFI 설정에서 "Restore on AC Power Loss" / "AC Power Recovery"를 **Power On**으로(메인보드마다 이름 다름).
3. **재부팅 뒤 자동 복구 확인**: 한 번 `sudo reboot` 해 보고, **로그인하지 않은 상태로** 다른 기기에서 `curl https://api.example.com/health`가 되는지 본다.
   (docker → DB, factory-api, cloudflared 모두 부팅 시 자동 시작으로 설정돼 있다.)
4. **알아 둘 한계**: 가정용 인터넷이 끊기거나 정전이 길면 그동안 서비스가 멈춘다. OS 업데이트로 재부팅하는 동안(1~2분)도 멈춘다.
   사용자가 많아지거나 끊김 없는 운영이 필요해지면 클라우드 서버로 옮기는 것을 검토한다(이 구조 그대로 옮길 수 있다).

### 6-5. 보안 점검표

- [ ] **OS 자동 보안 업데이트**
  ```bash
  sudo apt-get install -y unattended-upgrades
  sudo dpkg-reconfigure -plow unattended-upgrades     # "Yes"
  ```
- [ ] **방화벽: 들어오는 연결 모두 막기** (터널은 나가는 연결만 쓰므로 영향 없음)
  ```bash
  sudo ufw default deny incoming
  sudo ufw default allow outgoing
  # 다른 PC에서 SSH로 이 PC에 접속한다면 이 줄도:  sudo ufw allow OpenSSH
  sudo ufw enable
  sudo ufw status verbose
  ```
  ⚠️ **docker는 ufw를 우회한다.** `0.0.0.0:포트`로 열린 컨테이너는 ufw를 켜도 같은 와이파이/공유기 안에서 접속될 수 있다.
  앱 공장 DB는 `127.0.0.1:54329`라 안전하지만, 이 PC의 **다른 프로젝트 컨테이너**(15432, 5434, 55432, 56379 포트)는 `0.0.0.0`으로 열려 있다(2026-12-15 확인).
  그 프로젝트들의 docker 설정에서 `"127.0.0.1:포트:..."` 형태로 바꾸는 것을 권한다.
  확인: `docker ps --format '{{.Names}} {{.Ports}}'`
- [ ] **비밀값**: `db/.env`, `backend/.env`, 터널 토큰, 앱 서명 keystore는 git·메신저·클라우드에 올리지 않는다. `chmod 600`. 따로 안전한 곳(비밀번호 관리자 등)에 사본 보관.
- [ ] `JWT_SECRET`은 64글자 무작위 값. 유출이 의심되면 새 값으로 바꾸고 재시작(모든 사용자 재로그인).
- [ ] API 서버는 `127.0.0.1:8080`에서만 받는지: `ss -ltnp | grep 8080` → `127.0.0.1:8080`
- [ ] Cloudflare 계정에 **2단계 인증** 켜기(대시보드 → My Profile → Authentication). 도메인·터널이 모두 이 계정에 달려 있다.
- [ ] 운영 `backend/.env`에 `ENABLE_DOCS=false`(3-1) + `/docs` 바깥 접근 차단(4-5 (2)), 로그인 요청 횟수 제한(4-5 (1)).
- [ ] 백업이 매일 생기는지, PC 밖 사본이 있는지, 복구 연습을 했는지(6-1).
- [ ] 도메인 자동 갱신 켜짐, 결제 카드 유효기간 확인.

---

## 7. 문제 해결

| 증상 | 원인 / 해결 |
|---|---|
| `curl https://api.example.com/health` 가 **502 / 1033 에러** | 터널은 됐는데 서버가 꺼져 있거나 터널이 안 붙음. `systemctl status factory-api`, `systemctl status cloudflared`(또는 `cloudflared-appfactory`). 대시보드 터널 상태가 Healthy인지, 경로의 Service URL이 `http://localhost:8080`인지 확인 |
| `curl` 이 **Could not resolve host** | DNS 아직 반영 전(몇 분 대기) 또는 4-4절 경로를 안 만듦. 대시보드 **DNS → Records**에 `api` CNAME이 있는지 |
| `factory-api` 가 계속 재시작 (`activating (auto-restart)`) | `journalctl -u factory-api -n 50`으로 에러 확인. 흔한 원인: DB 꺼짐(`melos run db:up`), `.env` 값 오류, `.venv` 없음(`melos run setup`) |
| 로그에 `password authentication failed for user "factory_api"` | `db/.env`의 `APP_API_DB_PASSWORD`와 DB 안 비밀번호가 다름 → 3-1절 `ALTER ROLE` |
| `address already in use` (8080) | 개발 서버(`melos run api:dev`)가 켜져 있음. 그 터미널에서 Ctrl+C 후 `sudo systemctl restart factory-api`. 누가 쓰는지: `ss -ltnp \| grep 8080` |
| 앱에서 로그인 시 `UNKNOWN_APP`/앱 오류 | `backend/.env`의 `ALLOWED_APP_IDS`에 앱 이름이 없음 → 추가 후 `sudo systemctl restart factory-api` |
| 출시 앱이 서버에 **아예 연결 안 됨** | 빌드할 때 `--dart-define-from-file=.env.prod`를 빠뜨림(개발용 `10.0.2.2` 주소로 빌드됨) 또는 주소가 `http://`. 반드시 `https://api.<도메인>` |
| 로그인할 때 가끔 **429** | 4-5 (1) 요청 횟수 제한에 걸림. 10초 뒤 다시 시도. 정상 사용자가 자주 걸리면 숫자를 늘린다 |
| `docker ps`에 DB가 없음 (재부팅 후) | `melos run db:down`으로 끈 적이 있으면 자동 시작 안 됨 → `melos run db:up`. docker 자체 확인: `systemctl status docker` |
| `cloudflared service install` 이 **already installed** 오류 | 이 PC엔 이미 `cloudflared.service`가 있다. 4-3절 A(기존 터널에 경로 추가) 또는 B(`cloudflared-appfactory.service`) |
| 백업 실패 `permission denied ... docker.sock` | 백업 사용자가 docker 그룹이 아님: `sudo usermod -aG docker $USER` 후 재부팅 |
| 빌드가 `.pyenv/bin/cmake` 때문에 실패 | 2-6절. `PATH="$HOME/Android/Sdk/cmake/3.22.1/bin:$PATH"`를 앞에 붙이고 `rm -rf ~/.pub-cache/hosted/pub.dev/jni-*/android/.cxx` |
| release 빌드가 `GeneratedPluginRegistrant.java: package dev.flutter.plugins.integration_test does not exist`로 실패 | `GeneratedPluginRegistrant.java`가 debug/통합 테스트용(개발 의존성 integration_test 포함)으로 남아 있음. 대개 **같은 앱을 동시에 다른 빌드(예: `flutter test integration_test`)와 함께 빌드**해서 생긴다. 빌드는 한 번에 하나만 하고, `cd apps/workout && flutter clean` 후 다시 빌드(release 빌드는 이 파일을 개발 의존성 없이 다시 만든다) |
| release 빌드가 `:webview_flutter_android:lintVitalAnalyzeRelease` … `NoSuchMethodError 'List.removeLast()'`로 실패 | AGP 9.3의 lint가 JDK 17에서 플러그인 소스를 분석하다 죽는 lint 버그(lint 내부가 JDK 21 API 사용). `apps/<앱>/android/app/build.gradle.kts`에 `lint { checkReleaseBuilds = false }`(release 때 lintVital 생략)가 있어야 한다. 새 앱도 workout 것을 복사 |
| 에뮬레이터가 앱 켜자마자 꺼짐 | `melos run emulator`로 켠다(`-gpu swiftshader_indirect`) |
| PC가 밤에 잠들어 서버가 끊김 | 6-4절 절전 끄기 |

---

### 참고한 공식 문서

- Cloudflare 도메인 구매: https://developers.cloudflare.com/registrar/get-started/register-domain/
- Cloudflare Tunnel 만들기(대시보드): https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/get-started/create-remote-tunnel/
- cloudflared 실행 옵션·systemd: https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/configure-tunnels/cloudflared-parameters/run-parameters/
- cloudflared apt 저장소: https://pkg.cloudflare.com/
- SSL/TLS 암호화 모드: https://developers.cloudflare.com/ssl/origin-configuration/ssl-modes/ · 터널과 HTTPS: https://developers.cloudflare.com/tunnel/troubleshooting/https-origins/
- 요청 횟수 제한: https://developers.cloudflare.com/waf/rate-limiting-rules/ · 사용자 지정 규칙: https://developers.cloudflare.com/waf/custom-rules/
- Bot Fight Mode: https://developers.cloudflare.com/bots/get-started/bot-fight-mode/
- FastAPI 배포: https://fastapi.tiangolo.com/deployment/https/ · https://fastapi.tiangolo.com/deployment/server-workers/ · https://fastapi.tiangolo.com/advanced/behind-a-proxy/
- Docker 설치: https://docs.docker.com/engine/install/ubuntu/ · https://docs.docker.com/engine/install/linux-postinstall/
- uv 설치: https://docs.astral.sh/uv/getting-started/installation/
- Flutter 설치·Android 출시: https://docs.flutter.dev/get-started/install/linux/android · https://docs.flutter.dev/deployment/android
- Shorebird: https://docs.shorebird.dev/
