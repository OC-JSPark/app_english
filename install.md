# 설치·운영 안내서 (install.md)

이 문서는 **개발자가 아니어도** 순서대로 따라 하면 되도록 썼다.
회색 상자 안의 명령은 터미널(Ctrl+Alt+T)에 **그대로 복사해 붙여 넣고 Enter**를 누르면 된다.
각 단계 끝의 **"확인"** 을 해 보고, 예상과 다르면 맨 아래 [8. 문제 해결](#8-문제-해결)을 본다.

> **이 문서는 웹사이트를 만드는 안내가 아니다.**
> 만드는 것은 **안드로이드 휴대폰에 설치하는 앱(APK 파일)** 과, 그 앱이 인터넷으로 접속하는 **서버(이 PC)** 다.
> 중간에 Cloudflare 웹사이트(대시보드)에 들어가는 단계가 있지만, 그건 **처음 설정할 때 한 번만** 쓰는 관리 화면이다.
> 앱 사용자는 웹 화면을 전혀 보지 않는다. 휴대폰 앱만 쓴다.

> **이 PC(운영자)의 실제 서버 주소는 `engedu.aivem.xyz` 이다.** 이미 가진 도메인 `aivem.xyz`의 하위 주소를 쓰므로
> **도메인을 새로 사지 않는다.** → 먼저 [5-0절 "이 PC의 실제 설정"](#5-0-이-pc의-실제-설정-engeduaivemxyz)을 본다.
> 문서 곳곳의 `api.example.com`은 **`engedu.aivem.xyz`로 바꿔 읽는다.** (`api.`를 붙이지 않는다 — 5-0절 인증서 설명)
>
> (일반 안내) 도메인을 새로 사는 경우에는 `example.com`을 **내가 산 도메인**으로 바꿔 읽는다. (예: `myenglish.com`이면 `api.example.com` → `api.myenglish.com`)
> 경로 `~/src_claude/app_english`는 이 저장소 위치다. 다른 곳에 받았다면 그 경로로 바꾼다.

작성 기준일: 2026-12-15. Cloudflare 화면 메뉴 이름은 자주 바뀐다. 다르면 각 절의 **공식 문서 링크**를 먼저 본다.

---

## 1. 전체 구조 — 무엇이 어디서 돌아가나

```
 ┌───────────────────────────────┐
 │ 휴대폰 (안드로이드)            │
 │  workout 앱  ← APK 파일로 설치 │
 │  · 녹음 파일은 여기에만 저장   │──── 개인정보처리방침·계정 삭제 안내 열기 ───▶ GitHub Pages
 └──────────────┬────────────────┘     (https://oc-jspark.github.io/app_english/…, 무료 정적 문서)
                │ https://engedu.aivem.xyz/v1/...   (HTTPS = 암호화된 인터넷 통신)
                ▼
 ┌───────────────────────────────┐
 │ Cloudflare (인터넷 회사)       │  도메인 주인 확인, HTTPS 인증서, 공격 막기(요청 횟수 제한 등)
 │  "engedu.aivem.xyz" 입구       │
 └──────────────┬────────────────┘
                │ Cloudflare Tunnel  — 이 PC가 먼저 Cloudflare 쪽으로 "나가는" 통로를 열어 두고,
                │                      요청은 그 통로를 거꾸로 타고 들어온다 (공유기 설정 필요 없음)
 ═══════════════╪══════════════════ 여기부터 이 PC 안 ═══════════════════════════
                ▼
   cloudflared 프로그램 (터널 담당, systemd 서비스)
                │ http://localhost:8080   (PC 안에서만)
                ▼
   API 서버 FastAPI  127.0.0.1:8080   (systemd 서비스 factory-api, 부팅 시 자동 시작)
                │ 127.0.0.1:54329   (PC 안에서만)
                ▼
   데이터베이스 PostgreSQL 16  (docker 컨테이너 app_factory_postgres, 매일 새벽 4시 백업)
```

**휴대폰** — 사용자는 앱(APK)을 설치해 쓴다. 앱 안에는 "서버 주소는 `https://engedu.aivem.xyz`"라는 정보가 빌드할 때 들어간다(6절).
앱이 로그인·학습 기록 저장 같은 일을 할 때마다 이 주소로 요청을 보낸다.
**말하기 연습 녹음 파일은 휴대폰 안에만 저장**되고 서버로 보내지 않는다(서버에는 녹음 길이·시각 같은 정보만 간다).
로그인 정보(토큰)도 휴대폰의 보안 저장소에 둔다.

**Cloudflare** — 도메인(`aivem.xyz`)의 DNS를 맡고, `engedu.aivem.xyz`로 온 요청을 이 PC로 넘겨 주는 회사다. (새로 시작하는 경우에는 여기서 도메인도 산다)
HTTPS 인증서를 무료로 붙여 주고, 비밀번호 마구 대입 같은 공격을 앞에서 막는다.
이 PC는 Cloudflare Tunnel로 Cloudflare에 **먼저 연결해 두기만** 하므로, 공유기 포트포워딩·고정 IP가 필요 없고 방화벽은 "들어오는 연결 전부 막기"로 둬도 된다.

**이 PC** — 실제 서버다. cloudflared(터널), API 서버(FastAPI), 데이터베이스(PostgreSQL, docker)가 모두 여기서 24시간 돈다.
API 서버와 DB는 **이 PC 안(127.0.0.1)에서만** 접속을 받는다. 인터넷에서는 Cloudflare 터널을 거쳐서만 API 서버에 닿고, DB에는 직접 닿을 수 없다.
회원 정보(이메일, 비밀번호는 해시로만), 학습 기록, 녹음 메타데이터가 이 DB에 저장된다.

**GitHub Pages** — Google Play가 요구하는 "개인정보처리방침", "계정 삭제 안내" 문서를 공개하는 무료 정적 페이지다.
앱의 설정 화면에서 이 주소를 연다. 서버(이 PC)와는 관계없고, 이 PC가 꺼져 있어도 열린다.

> **웹 화면(대시보드)은 처음 설정 때 한 번만 쓰고, 실제 사용은 휴대폰 앱에서 합니다.**
> Cloudflare 대시보드(dash.cloudflare.com)는 터널 연결·보안 규칙을 정할 때(새로 시작하면 도메인 구매도) 나(운영자)만 들어간다.
> 서버에는 사용자가 보는 웹페이지가 없다. 브라우저로 `https://engedu.aivem.xyz/health`를 여는 것은 "서버가 살아 있나" 확인용일 뿐이다.

### 무엇이 어디에 저장되나

| 정보 | 저장 위치 | 인터넷으로 나가나 |
|---|---|---|
| 녹음 음성 파일, 녹음 목록 | 휴대폰(앱 전용 공간) | 안 나감 |
| 로그인 토큰 | 휴대폰 보안 저장소 (서버에는 해시만) | 로그인할 때 HTTPS로 |
| 회원 정보·학습 기록·녹음 메타데이터 | 이 PC의 DB (+ 매일 백업 `~/backups/app_factory/`) | 앱 ↔ 서버 사이 HTTPS로만 |
| 서버 비밀값(`db/.env`, `backend/.env`), 터널 토큰, 앱 서명 키 | 이 PC (git에 안 올림) | 안 나감 |
| 개인정보처리방침 문서 | GitHub Pages | 공개 문서 |

### 비용

| 항목 | 비용 | 비고 |
|---|---|---|
| 도메인 | **이 PC: 추가 비용 없음** (이미 가진 `aivem.xyz`의 하위 주소 `engedu` 사용) | (새로 살 때) Cloudflare Registrar `.com` 기준 1년 약 10~11달러. 매년 자동 갱신(기본 켜짐) |
| Cloudflare 계정·DNS·HTTPS 인증서 | 무료 (Free 요금제) | |
| Cloudflare Tunnel | 무료 | |
| GitHub Pages | 무료 | |
| 이 PC 전기료·인터넷 | 기존 비용 | PC를 24시간 켜 둬야 한다 |
| APK 직접 설치(나·친구 휴대폰) | 무료 | 2-2절 |
| (선택) Google Play 개발자 등록 | 1회 25달러 | Play 스토어에 올릴 때만 (2-3절) |

---

## 2. 전체 진행 순서 (처음부터 "내 휴대폰 앱이 도메인으로 동작"까지)

### 2-1. 체크리스트

위에서부터 하나씩 한다. 각 줄의 절에 자세한 방법이 있다.

> **이 PC는 2·3번 대부분이 이미 되어 있다**(2026-12-15 확인): `aivem.xyz`가 Cloudflare에 있고, 기존 터널에 `engedu.aivem.xyz` 주소가 연결돼
> `https://engedu.aivem.xyz/health`가 열린다. 남은 일은 [5-0절](#5-0-이-pc의-실제-설정-engeduaivemxyz)의 "해야 할 일"만 하면 된다.

- [ ] **0. (선택) 인터넷 연결 전에 집 와이파이로 먼저 시험** — [6-5절 LAN 테스트용 APK](#6-5-lan-테스트용-apk-도메인-사기-전-같은-와이파이에서-시험)
- [ ] **1. 서버 준비 (이 PC)** — 운영용 비밀값 → DB 켜기·표 만들기·콘텐츠 넣기 → API 서버 상시 실행 ([4절](#4-운영-서버-만들기-이-pc))
      확인: `curl http://127.0.0.1:8080/health` → `{"status":"ok"}`
- [ ] **2. Cloudflare·도메인** — **이 PC: 건너뜀**(`aivem.xyz` 이미 있음) → HTTPS 설정만 확인 ([5-2](#5-2-httpsssltls-설정)).
      (새로 시작하는 경우: 가입·도메인 구매 [5-1](#5-1-cloudflare-가입과-도메인-구매))
- [ ] **3. 터널 연결** — **이 PC: [5-0절](#5-0-이-pc의-실제-설정-engeduaivemxyz)대로 기존 터널의 `engedu.aivem.xyz` 주소만 확인·수정** → **보안 규칙** ([5-5](#5-5-권장-보안-설정))
      (새로 시작하는 경우: [5-3](#5-3-cloudflare-tunnel-만들기) → [5-4](#5-4-공개-주소-apiexamplecom-연결))
- [ ] **4. 휴대폰 브라우저로 서버 확인** — 휴대폰 **와이파이를 끄고(데이터망으로)** Chrome에서 `https://engedu.aivem.xyz/health` 열기
      → 화면에 `{"status":"ok"}` 글자만 보이면 성공. (이건 확인용이다. 앱 사용자가 이 화면을 볼 일은 없다)
- [ ] **5. 앱 빌드 (서버 주소를 넣어서)** — 이 PC에서:
      ```bash
      cd ~/src_claude/app_english
      melos run workout:build -- --host engedu.aivem.xyz both
      # 결과: dist/workout-<버전>-engedu.aivem.xyz.apk  (+ .aab)
      ```
      ([6-1절](#6-1-한-번에-빌드하기-deploybuild-appsh). Play 스토어에 올릴 거면 먼저 서명 키 [6-2절](#6-2-출시-서명-키-만들기-처음-한-번만))
- [ ] **6. 휴대폰에 APK 설치** — USB 케이블(`adb install`) 또는 파일 보내기 → "알 수 없는 앱 설치" 허용 → Play 프로텍트 경고 넘기기 ([2-2절](#2-2-휴대폰에-apk-설치하기))
- [ ] **7. 앱에서 회원가입·로그인** — 와이파이를 끈 상태(데이터망)에서 가입 → 학습 몇 개 진행 → 앱을 껐다 켜도 기록이 남아 있는지 본다
- [ ] **8. 서버 쪽 확인** — 이 PC에서 `journalctl -u factory-api -n 20` → `POST /v1/auth/signup ... 201` 같은 줄이 보이면 휴대폰 요청이 PC까지 온 것
- [ ] **9. 운영 준비** — 백업 확인·PC 절전 끄기·보안 점검표 ([7절](#7-운영))
- [ ] **10. (선택) 친구에게 나눠 주기 / Play 스토어 출시** ([2-3절](#2-3-apk와-aab-무엇을-쓰나))

### 2-2. 휴대폰에 APK 설치하기

APK는 안드로이드 앱 설치 파일이다. Play 스토어를 거치지 않고 직접 설치하는 것을 "사이드로드"라고 한다.
두 방법 중 하나를 고른다.

#### 방법 A. USB 케이블로 설치 (`adb install`, 가장 확실함)

1. 휴대폰에서 **개발자 옵션** 켜기: **설정 → 휴대전화 정보 → 소프트웨어 정보 → "빌드번호"를 7번 연속 누르기**
   (삼성 기준. 다른 휴대폰은 설정 → 휴대전화 정보 → 빌드 번호)
2. **설정 → 개발자 옵션 → USB 디버깅** 켜기
3. USB 케이블로 PC에 연결 → 휴대폰에 "USB 디버깅을 허용하시겠습니까?" → **허용** ("이 컴퓨터에서 항상 허용" 체크)
4. PC 터미널에서:
   ```bash
   adb devices                                       # 목록에 기기 하나가 "device"로 보여야 한다
   cd ~/src_claude/app_english
   adb install -r dist/workout-0.1.0-1-engedu.aivem.xyz.apk   # 파일 이름은 ls dist/ 로 확인
   ```
   `Success`가 나오면 휴대폰 앱 목록에 workout이 생긴다. (`-r` = 이미 있으면 데이터는 두고 새 버전으로 바꾸기)
   - `unauthorized`로 보이면 휴대폰 화면의 허용 창을 누른다. 에뮬레이터가 켜져 있으면 기기가 두 개라 `adb -d install ...`(`-d` = 실제 USB 기기)로 한다.
   - 이 방법은 Play 프로텍트 경고나 "알 수 없는 앱" 설정이 필요 없다.

#### 방법 B. 파일을 휴대폰으로 보내서 설치 (케이블 없이, 친구에게 줄 때)

1. `dist/` 안의 `.apk` 파일을 **Google Drive**에 올리거나 이메일에 첨부한다.
   (카카오톡은 APK 파일 전송을 막는 경우가 있다. 막히면 Google Drive를 쓴다.)
2. 휴대폰에서 Drive 앱(또는 "내 파일" 앱의 다운로드 폴더)으로 그 파일을 눌러 연다.
3. **"출처를 알 수 없는 앱 설치" 허용** — 처음 한 번 "보안을 위해 이 출처의 알 수 없는 앱을 설치할 수 없습니다" 창이 뜬다 → **설정** → 지금 쓰는 앱(Drive, 내 파일, Chrome 등)의 **"이 출처 허용"** 켜기 → 뒤로 가기 → **설치**.
   (삼성: 설정 → 애플리케이션 → 오른쪽 위 ⋮ → 특별한 접근 → 출처를 알 수 없는 앱 설치. 설치가 끝나면 다시 꺼 두는 것을 권한다.)
4. **Play 프로텍트 경고** — "Play 프로텍트에서 차단함 / 안전하지 않은 앱일 수 있습니다"가 뜰 수 있다.
   Google이 모르는 개발자(나)가 서명한 앱이라 뜨는 **일반적인 경고**다(바이러스가 있다는 뜻이 아니다).
   **세부정보 더보기 → 무시하고 설치**(문구는 기기마다 조금 다름)를 누른다. "앱 검사를 위해 보내기"는 보내지 않아도 된다.
   > 참고: Google은 2026년부터 나라별로 단계적으로 "개발자 인증(developer verification)"이 안 된 앱의 직접 설치를 제한하고 있다.
   > 작성일 기준 한국은 아직 대상이 아닌 것으로 알려져 있지만, 설치가 막히면 https://developer.android.com/developer-verification 최신 안내를 보고,
   > 내 휴대폰은 방법 A(`adb install`)로 설치한다.

#### 업데이트·재설치할 때 주의

- 새로 빌드한 APK는 같은 방법으로 설치하면 **기존 데이터(녹음 포함)를 유지한 채 업데이트**된다. 단 **같은 서명 키로 서명된 APK끼리만** 그렇다.
- 서명 키가 다른 APK(예: 디버그 키 APK ↔ 업로드 키 APK, 내가 직접 설치한 앱 ↔ Play 스토어에서 받은 앱)로 바꾸려면
  "기존 패키지와 충돌" 오류가 나며, **앱을 먼저 지워야 한다. 이때 휴대폰에만 있는 녹음 파일도 같이 지워진다.** (서버의 계정·학습 기록은 남는다)
- 앱 버전을 올리려면 `apps/workout/pubspec.yaml`의 `version: 0.1.0+1`에서 `+` 뒤 숫자를 하나 올린다(Play 스토어는 이 숫자가 꼭 커져야 받는다).

### 2-3. APK와 AAB, 무엇을 쓰나

| | **APK** (`.apk`) | **AAB** (`.aab`, App Bundle) |
|---|---|---|
| 무엇 | 휴대폰에 **바로 설치**되는 파일 | **Google Play에 올리는 전용** 파일. 휴대폰에 직접 설치할 수 없다 |
| 언제 | 내 휴대폰 시험, 친구 몇 명에게 파일로 나눠 주기 | Play 스토어 출시(내부 테스트 트랙 포함) |
| 필요한 것 | 없음 (서명 키 없으면 디버그 키로 서명돼도 설치는 됨) | **업로드 키**(6-2절) + **Play Console 개발자 계정(1회 25달러)** |
| 업데이트 | 새 APK를 다시 보내 설치해야 함 | Play 스토어가 자동 업데이트 |
| 빌드 | `melos run workout:build -- --host engedu.aivem.xyz apk` | `melos run workout:build -- --host engedu.aivem.xyz aab` (둘 다: `both`) |

- Play 스토어의 **내부 테스트**(최대 100명, 심사 대기 거의 없음)로 지인에게 배포하면 Play 프로텍트 경고 없이 설치된다.
  새 개인 개발자 계정은 **정식 출시 전에 비공개 테스트(일정 인원·기간)를 거쳐야 한다**는 규칙이 있으니 Play Console 안내를 따른다.
  (https://support.google.com/googleplay/android-developer/answer/14151465)
- Play 스토어 앱과 직접 설치한 APK는 서명이 달라 서로 덮어 설치되지 않는다(2-2절 주의).

---

## 3. 새 PC에 처음부터 설치하기 (개발 도구)

> 이 PC에는 이미 다 설치돼 있다. **새 PC로 옮기거나 다시 설치할 때만** 이 절을 따른다.
> 대상: Ubuntu 22.04/24.04 (이 PC는 Ubuntu 22.04, 커널 6.8)

### 3-1. 기본 도구

```bash
sudo apt-get update
sudo apt-get install -y git curl unzip xz-utils zip libglu1-mesa clang cmake ninja-build pkg-config openssl
```

### 3-2. Docker (DB를 돌리는 프로그램)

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

### 3-3. uv (Python 도구)

공식 문서: https://docs.astral.sh/uv/getting-started/installation/

```bash
curl -LsSf https://astral.sh/uv/install.sh | sh
```

터미널을 새로 연 뒤 확인: `uv --version`

### 3-4. JDK 17, Flutter, Android SDK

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

### 3-5. melos, gh, Shorebird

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

### 3-6. 저장소 받기와 개발 환경 확인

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

## 4. 운영 서버 만들기 (이 PC)

### 4-1. 운영용 비밀값 준비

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

### 4-2. DB 켜기·표 만들기·콘텐츠 넣기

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

### 4-3. API 서버를 운영 모드로 상시 실행 (systemd 서비스)

개발할 때 쓰는 `melos run api:dev`(`fastapi dev`)는 **코드가 바뀌면 자동 재시작하는 개발용**이고 `0.0.0.0`(모든 네트워크)에서 받는다.
운영에서는 대신 `fastapi run`(자동 재시작 없음, 작업자 2개)을 **127.0.0.1에서만** 받게 하고, systemd가 다음을 맡는다.

- PC가 켜지면 **로그인하지 않아도** 자동 시작
- 서버가 죽으면 5초 뒤 자동 재시작
- 로그는 `journalctl`로 본다

서비스 파일은 저장소에 있다:

| 파일 | 하는 일 |
|---|---|
| `deploy/factory-api.service` | API 서버 서비스 (127.0.0.1:8080, `--proxy-headers --forwarded-allow-ips 127.0.0.1`) |
| `deploy/factory-db-backup.service` + `.timer` | 매일 새벽 4시 DB 백업 (7-1절) |
| `deploy/backup-db.sh` | 백업 스크립트 |
| `deploy/install-services.sh` | 위 파일들을 이 PC 경로·사용자에 맞춰 설치 |
| `deploy/cloudflared-appfactory.service` | (선택) 앱 공장 전용 터널을 따로 만들 때만 (5-3절 B) |
| `deploy/build-app.sh` | (서버와 별개) 휴대폰에 설치할 앱 파일(APK/AAB) 만들기 → `dist/` (6절) |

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

## 5. Cloudflare 설정 (도메인 + 터널 + HTTPS + 보안)

> **이 PC는 5-0절만 보면 된다.** 5-1(도메인 구매)·5-3(터널 만들기)·5-4는 **새로 시작하는 경우**의 일반 안내다.
> 5-2(HTTPS)·5-5(보안 규칙)는 이 PC도 한다(도메인 자리에 `aivem.xyz`를 고른다).

### 5-0. 이 PC의 실제 설정 (`engedu.aivem.xyz`)

**왜 `api.engedu.aivem.xyz`가 아니라 `engedu.aivem.xyz` 인가 — 무료 HTTPS 인증서 범위**

Cloudflare 무료 인증서(Universal SSL)는 **맨 위 주소(`aivem.xyz`)와 한 단계 하위 주소(`*.aivem.xyz`, 예: `engedu.aivem.xyz`)만** 덮는다.
`api.engedu.aivem.xyz`처럼 **두 단계** 하위 주소는 "덮지 않으며 올바른 인증서를 내보내지 않는다"고 공식 문서에 적혀 있다(유료 Advanced Certificate Manager가 필요).
공식 문서: https://developers.cloudflare.com/ssl/edge-certificates/universal-ssl/limitations/ (2026-12-15 확인)
그래서 **API 서버 주소 = `engedu.aivem.xyz` 그 자체**로 한다. 앱이 접속하는 주소:

| 값 | 주소 |
|---|---|
| `AUTH_URL` | `https://engedu.aivem.xyz/v1/auth` |
| `DATA_API_URL` | `https://engedu.aivem.xyz/v1` |
| 개인정보처리방침·계정 삭제 안내 | 그대로 GitHub Pages (`https://oc-jspark.github.io/app_english/...`) — 서버 주소와 무관 |

**현재 상태 (2026-12-15, 이 PC에서 읽기만 해서 확인)**

- `aivem.xyz`는 이미 Cloudflare에 있다 → **도메인 구매(5-1) 필요 없음.**
- 이 PC의 `cloudflared.service`(실행 중)는 **대시보드에서 관리하는 터널**(토큰 방식)이다. 그래서 PC에는 `config.yml`이 없고,
  공개 주소 목록은 **대시보드**에 있다. 이 터널에 이미 다음 주소가 연결돼 있다:

  | 공개 주소 | 넘겨주는 곳 (Service URL) |
  |---|---|
  | `aivem.xyz` | `http://10.10.40.53:80` (다른 프로젝트) |
  | `engedu.aivem.xyz` | `http://10.10.40.53:8080` ← 앱 공장 API |
  | (그 밖 모두) | `http_status:404` (맨 마지막 "나머지 전부" 규칙) |

- `curl https://engedu.aivem.xyz/health` → `{"status":"ok"}`, 인증서 정상. **즉 인터넷 연결은 이미 된다.**

**해야 할 일 (손으로, 대시보드에서)**

1. **Service URL을 `http://localhost:8080`으로 바꾸기 (중요)**
   지금 값 `http://10.10.40.53:8080`은 개발 서버(`melos run api:dev`, 모든 네트워크에서 받음)일 때만 된다.
   운영 서비스 `factory-api`(4-3절)는 **127.0.0.1에서만** 받으므로, 그대로 두면 운영 서비스로 바꾸는 순간 **502 오류**가 난다.
   또 서버가 "127.0.0.1(=cloudflared)이 보낸 머리글만 믿는다"(4-3절)로 설정돼 있어서, localhost로 받아야 로그에 실제 접속자 IP가 찍힌다.
   - Cloudflare 대시보드 → **Networking → Tunnels**(또는 **Zero Trust → Networks → Tunnels**) → 이 PC의 터널 이름 클릭
   - **Routes** 탭(옛 화면: **Public Hostname**) → `engedu.aivem.xyz` 줄의 **⋯ → Edit**
   - **Service URL**: `http://localhost:8080` (옛 화면: Type `HTTP`, URL `localhost:8080`), Path는 비움 → **Save**
   - 대시보드에서 바꾼 값은 터널이 몇 초 안에 스스로 받아 간다. **cloudflared를 재시작할 필요 없다.**
   - `aivem.xyz` 줄(다른 프로젝트)은 건드리지 않는다.
2. **확인** (이 PC 또는 휴대폰 데이터망에서):
   ```bash
   curl https://engedu.aivem.xyz/health        # → {"status":"ok"}
   ```
   운영 서비스로 바꾼 뒤(4-3절 `sudo deploy/install-services.sh`)에도 한 번 더 확인한다.
3. **보안 규칙** — 5-5절. 도메인 선택 화면에서 **`aivem.xyz`** 를 고른다.
   **주의: 규칙은 `aivem.xyz` 전체(다른 프로젝트 사이트 포함)에 걸린다.**
   - 요청 횟수 제한: 무료 요금제는 조건에 **경로(Path)만** 쓸 수 있고(주소 이름으로 구분 불가) **규칙이 1개뿐**이다.
     `/v1/auth/`로 시작하는 경로에만 걸리므로 다른 사이트에는 보통 영향이 없다.
     이미 `aivem.xyz`에 요청 횟수 제한 규칙이 1개 있다면 새로 못 만든다 → 그 규칙 조건에 `/v1/auth/`를 **OR로 추가**한다.
   - `/docs` 숨기기 규칙은 `http.host eq "engedu.aivem.xyz"` 로 쓴다(다른 사이트에는 영향 없음).
   - HTTPS 설정(5-2절)의 Always Use HTTPS·최소 TLS 1.2도 `aivem.xyz` 전체에 적용된다. 다른 사이트가 http만 쓰는 게 아니라면 그대로 켜도 된다.
4. **앱 빌드**:
   ```bash
   cd ~/src_claude/app_english
   melos run workout:build -- --host engedu.aivem.xyz both
   ```
   `--host`는 주소를 **적힌 그대로** 쓴다(`api.`를 붙이지 않음). 결과: `dist/workout-<버전>-engedu.aivem.xyz.apk` / `.aab` (6-1절)

> 참고 — 대시보드 대신 **설정 파일(`config.yml`)로 관리하는 터널**이라면(이 PC는 아님), `ingress:` 목록에서
> 맨 마지막 `- service: http_status:404`(나머지 전부) **보다 위에** 아래 두 줄을 넣고 `sudo systemctl restart cloudflared` 한다.
> 규칙은 위에서부터 차례로 맞춰 보기 때문에, 404 규칙 아래에 넣으면 절대 닿지 않는다.
> ```yaml
>   - hostname: engedu.aivem.xyz
>     service: http://localhost:8080
> ```
> 그리고 DNS는 `cloudflared tunnel route dns <터널이름> engedu.aivem.xyz`로 만든다.
> (공식 문서: https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/configure-tunnels/local-management/configuration-file/)

### 5-1. Cloudflare 가입과 도메인 구매

> **이 PC는 건너뛴다** — `aivem.xyz`가 이미 있다(5-0절). 도메인을 새로 사는 경우에만 본다.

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

### 5-2. HTTPS(SSL/TLS) 설정

1. 대시보드에서 도메인 선택 → **SSL/TLS → Overview**.
   암호화 모드는 **Automatic SSL/TLS(자동, 권장)** 를 그대로 둔다.
   터널로 들어오는 요청은 Cloudflare와 cloudflared 사이가 **이 설정과 별개로 항상 암호화**된다.
   (https://developers.cloudflare.com/ssl/origin-configuration/ssl-modes/ , https://developers.cloudflare.com/tunnel/troubleshooting/https-origins/)
2. **SSL/TLS → Edge Certificates** 에서
   - **Always Use HTTPS**: 켜기 (http로 오면 https로 돌려보냄)
   - **Minimum TLS Version**: `TLS 1.2`
   - **Automatic HTTPS Rewrites**: 켜기(기본)

### 5-3. Cloudflare Tunnel 만들기

공식 문서: https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/get-started/create-remote-tunnel/

> ⚠️ **이 PC에는 이미 다른 프로젝트의 터널(`cloudflared.service`, 실행 중)이 하나 있다.** (2026-12-15 확인, cloudflared 2026.11.1 apt 패키지)
> - **이 PC는 A 방법으로 이미 되어 있다**: 그 터널에 `engedu.aivem.xyz`가 연결돼 있다 → **5-0절만 하면 되고 이 절은 건너뛴다.**
> - **A. 그 터널이 같은 Cloudflare 계정에 있다면(권장, 가장 쉬움)**: 새 터널을 만들지 말고 그 터널에 **경로만 추가**한다 → 5-4절로 바로 간다.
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

### 5-4. 공개 주소 `api.example.com` 연결

> **이 PC는 5-0절**(`engedu.aivem.xyz`, Subdomain `engedu` / Domain `aivem.xyz`). 아래는 도메인을 새로 산 경우의 일반 안내다.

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
→ `{"status":"ok"}` 이면 **인터넷에서 서버에 접속되는 것**이다. 휴대폰 브라우저로 `https://api.example.com/health`를 열어 봐도 된다(2-1 체크리스트 4번).
이 주소는 확인용이다. 서버에는 사람이 보는 웹페이지가 없고, 실제 사용은 휴대폰 앱이 이 주소로 요청을 보내는 방식이다.

> 주소 하나(`api.`)만 쓰는 이유: 하위 도메인이 두 단계(`a.b.example.com`)이면 유료 인증서가 필요하다
> (https://developers.cloudflare.com/ssl/edge-certificates/universal-ssl/limitations/).
> 그래서 이미 하위 주소인 `engedu.aivem.xyz` 같은 경우에는 `api.`를 붙이지 않고 그 주소를 그대로 쓴다(5-0절, 빌드는 `--host`).

### 5-5. 권장 보안 설정

#### (1) 로그인 API 요청 횟수 제한 (무료 1개 규칙)

비밀번호를 마구 대입하는 공격을 늦춘다. 공식 문서: https://developers.cloudflare.com/waf/rate-limiting-rules/
무료 요금제 조건: 규칙 1개, 기준은 IP, 측정 시간 10초, 차단 시간 10초.

1. 도메인 선택(**이 PC: `aivem.xyz`**) → **Security → Security rules**(옛 화면: **Security → WAF → Rate limiting rules**) → **Create rule → Rate limiting rule**.
   (무료 요금제는 조건에 경로만 쓸 수 있어 `aivem.xyz` 아래 모든 주소의 `/v1/auth/` 경로에 걸린다 — 5-0절 3번)
2. 이름: `auth-rate-limit`
3. 조건(If incoming requests match): **Field** `URI Path`, **Operator** `starts with`, **Value** `/v1/auth/`
   (또는 Edit expression: `starts_with(http.request.uri.path, "/v1/auth/")`)
4. **With the same characteristics**: IP (무료는 고정)
5. **When rate exceeds**: Requests `10`, Period `10 seconds`
6. **Then take action**: `Block`, Duration `10 seconds`
7. **Deploy**.

확인: 아래를 실행하면 마지막 몇 줄에서 `429`가 나온다(정상 사용자는 10초에 10번 로그인하지 않는다).
```bash
for i in $(seq 1 15); do curl -s -o /dev/null -w "%{http_code}\n" -X POST https://engedu.aivem.xyz/v1/auth/login -H 'content-type: application/json' -d '{}'; done
```

#### (2) 운영에서 API 문서(`/docs`) 숨기기

**1차 방어 — 서버에서 끄기**: 운영 `backend/.env`에 `ENABLE_DOCS=false`를 넣는다(4-1절). 그러면 서버가 `/docs`, `/redoc`, `/openapi.json`을 아예 만들지 않아 **404**가 된다.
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
   (http.host eq "engedu.aivem.xyz" and (http.request.uri.path in {"/docs" "/docs/oauth2-redirect" "/redoc" "/openapi.json"}))
   ```
   (이 PC의 주소. 도메인을 새로 산 경우에는 `api.example.com` 같은 내 주소로 바꾼다)
4. Action: **Block** → **Deploy**.

확인: `curl -s -o /dev/null -w "%{http_code}\n" https://engedu.aivem.xyz/docs` → `403`.

#### (3) Bot Fight Mode — 켜지 않는다

Bot Fight Mode는 사람이 아닌 프로그램 요청에 확인 과제를 내는데, **휴대폰 앱의 API 요청도 막힐 수 있다**. API 전용 도메인에서는 끈 상태로 둔다.
(https://developers.cloudflare.com/bots/get-started/bot-fight-mode/)

---

## 6. 앱 빌드해서 휴대폰에 넣기

앱(APK/AAB)을 만들 때 **"어느 서버에 접속할지"가 앱 안에 박힌다.** 그래서 서버 주소를 정한 뒤 빌드한다. (이 PC: `engedu.aivem.xyz`)

| 파일 | 서버 주소 | 쓰는 곳 |
|---|---|---|
| `apps/workout/.env` | `http://10.0.2.2:8080` (에뮬레이터 → 이 PC) | 개발: `melos run workout:run` |
| `apps/workout/.env.prod` | `https://engedu.aivem.xyz` (이 PC) | 휴대폰용 출시 빌드 (6-1) — 스크립트가 자동으로 만든다 |
| `apps/workout/.env.lan` | `http://<PC의 LAN IP>:8080` | 같은 와이파이 시험용 debug APK (6-5) — 스크립트가 자동으로 만든다 |

(`.env.*`는 `.gitignore`로 커밋되지 않는다. 다만 이 값들은 앱 안에 그대로 들어가 누구나 볼 수 있는 **공개값**이다. 비밀값은 넣지 않는다.)

### 6-1. 한 번에 빌드하기 (`deploy/build-app.sh`)

**이 PC (서버 주소 `engedu.aivem.xyz`):**
```bash
cd ~/src_claude/app_english
melos run workout:build -- --host engedu.aivem.xyz apk     # 휴대폰 설치용 APK
melos run workout:build -- --host engedu.aivem.xyz aab     # Play 스토어용 AAB
melos run workout:build -- --host engedu.aivem.xyz both    # 둘 다
# melos 없이 직접: deploy/build-app.sh --host engedu.aivem.xyz both
```

주소를 넣는 방법은 두 가지다:

| 쓰는 법 | 앱이 접속하는 주소 | 언제 |
|---|---|---|
| `--host engedu.aivem.xyz` | `https://engedu.aivem.xyz/v1` (적힌 그대로) | 이미 가진 도메인의 하위 주소를 쓸 때 (**이 PC**) |
| `example.com` | `https://api.example.com/v1` (앞에 `api.`를 붙임) | 도메인을 새로 사서 맨 위 주소를 넣을 때 |

`engedu.aivem.xyz`처럼 이미 하위 주소인 것을 `--host` 없이 넣으면 `api.engedu.aivem.xyz`가 되어 무료 인증서가 안 맞는다는 **경고**가 나온다(5-0절).

스크립트가 하는 일:

1. `apps/workout/.env.example`을 바탕으로 `apps/workout/.env.prod`를 만든다.
   `AUTH_URL=https://engedu.aivem.xyz/v1/auth`, `DATA_API_URL=https://engedu.aivem.xyz/v1`로 바꾸고, `APP_ID`와 개인정보처리방침·계정 삭제 안내 주소(GitHub Pages)는 그대로 둔다.
2. `flutter build apk --release` / `flutter build appbundle --release`를 `--dart-define-from-file=.env.prod`로 실행한다
   (pyenv 가짜 cmake 문제를 피하려고 SDK CMake를 PATH 앞에 둔다).
3. 결과를 저장소 맨 위 **`dist/`** 폴더에 `workout-<버전>-<서버 주소>.apk` / `.aab` 이름(예: `workout-0.1.0-1-engedu.aivem.xyz.apk`)으로 복사하고, 크기와 **어떤 키로 서명했는지** 보여 준다.
   - `apps/workout/android/key.properties`가 있으면 **업로드 키**(Play 스토어에 올릴 수 있음)
   - 없으면 **디버그 키**(내 휴대폰·친구에게 직접 설치는 되지만 Play 스토어에는 못 올림)
   - `dist/`는 git에 올라가지 않는다.

빌드 전에 무엇을 할지만 보고 싶으면 끝에 `--dry-run`을 붙인다(아무것도 만들지 않음):
`melos run workout:build -- --host engedu.aivem.xyz both --dry-run`

빌드는 몇 분 걸린다. **같은 앱을 다른 빌드·테스트(에뮬레이터 실행 포함)와 동시에 빌드하지 않는다**(8절 `GeneratedPluginRegistrant` 오류).
끝나면 [2-2절](#2-2-휴대폰에-apk-설치하기)대로 휴대폰에 설치한다.

확인: 휴대폰 **와이파이를 끄고(데이터망으로)** 앱에서 회원가입·로그인이 되는지 본다. 개인정보처리방침 링크(설정 화면)가 열리는지도 본다.

### 6-2. 출시 서명 키 만들기 (처음 한 번만)

공식 문서: https://docs.flutter.dev/deployment/android#sign-the-app

Google Play에 올리는 앱은 **나만 가진 서명 키(업로드 키)** 로 서명해야 한다.
`apps/workout/android/app/build.gradle.kts`는 이미 준비돼 있어서, **`apps/workout/android/key.properties` 파일이 있으면 그 키로 서명**한다.
이 파일이 없어도 빌드는 되지만 개발용 디버그 키로 서명된다(그 파일은 **Google Play에 올릴 수 없다**).

> 직접 설치(APK)만 할 거라도 처음부터 업로드 키로 서명해 두면, 나중에 키를 바꿀 때 앱을 지웠다 다시 깔 일(2-2절 주의)이 없다.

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
   (`deploy/build-app.sh`도 시작할 때 "서명: 업로드 키 / 디버그 키"를 보여 준다.)
   빌드한 뒤 결과 파일로도 확인할 수 있다:
   `~/.local/jdk-17/bin/keytool -printcert -jarfile dist/workout-<버전>-engedu.aivem.xyz.aab` → 소유자(Owner)가 1번에서 넣은 이름.
4. **백업** — `upload-keystore.jks`와 비밀번호를 **PC 밖 안전한 곳 두 군데 이상**(비밀번호 관리자, 암호화한 USB 등)에 보관한다.
   잃어버리면 같은 앱의 업데이트를 올릴 수 없다(Play App Signing을 쓰면 Play Console에서 업로드 키 재설정을 요청할 수 있지만 며칠 걸린다).
   `key.properties`, `*.jks`, `*.keystore`는 `.gitignore`에 있어 git에 올라가지 않는다. **메신저·이메일·클라우드 공유 폴더에도 올리지 않는다.**

> 처음 Play Console에 앱을 만들 때 **Play App Signing**(기본값, 권장)을 쓴다. 그러면 Google이 실제 배포 키를 보관하고, 내 키는 "업로드 키" 역할만 한다.

### 6-3. (선택) Shorebird로 출시 빌드 — 나중에 코드 푸시로 고칠 수 있게

Play 스토어에 올릴 AAB를 Shorebird로 만들면, 나중에 Dart 코드만 고친 수정은 스토어 심사 없이 "패치"로 보낼 수 있다.
먼저 6-1의 스크립트를 한 번 실행해 `apps/workout/.env.prod`를 만들어 둔 뒤:

```bash
cd ~/src_claude/app_english/apps/workout
PATH="$HOME/Android/Sdk/cmake/3.22.1/bin:$PATH" shorebird release android -- --dart-define-from-file=.env.prod
```

결과 파일: `apps/workout/build/app/outputs/bundle/release/app-release.aab` → Google Play Console에 올린다.
나중에 패치할 때도 **같은 파일**을 넘긴다: `shorebird patch android -- --dart-define-from-file=.env.prod`

### 6-4. http 허용은 개발용(debug)에만

`apps/workout/android/app/src/debug/AndroidManifest.xml`에만 `usesCleartextTraffic="true"`(암호화 안 된 `http://` 허용)가 있다.
**release 빌드에는 들어가지 않으므로** 출시 앱은 `https://`로만 통신한다. `src/main/AndroidManifest.xml`에 이 설정을 넣지 않는다.
그래서 6-5의 LAN 시험용 앱(`http://`)은 **debug 빌드로만** 만들 수 있다.

### 6-5. LAN 테스트용 APK (도메인 사기 전, 같은 와이파이에서 시험)

도메인·Cloudflare 없이, **휴대폰과 이 PC가 같은 와이파이(공유기)에 있을 때만** 내 휴대폰에서 앱을 써 보는 방법이다.

```
휴대폰 (같은 와이파이) ── http://192.168.0.10:8080 ──▶ 이 PC 개발 서버 (melos run api:dev, 0.0.0.0:8080) ──▶ DB
```

1. **이 PC의 LAN IP 확인**
   ```bash
   hostname -I      # 맨 앞 값. 보통 192.168.x.x 또는 10.x.x.x (172.17~ 로 시작하는 건 docker용이라 아님)
   ```
2. **개발 서버 켜기** — 운영 서비스는 `127.0.0.1`에서만 받아서 휴대폰이 닿지 않는다. 운영 서비스를 멈추고 개발 서버(`0.0.0.0` = 모든 네트워크)를 켠다.
   ```bash
   sudo systemctl stop factory-api          # 운영 서비스를 설치한 경우만
   cd ~/src_claude/app_english
   melos run api:dev                        # 이 터미널은 켜 둔다
   ```
3. **방화벽에서 8080을 같은 와이파이에만 열기** (`sudo ufw status`가 `inactive`면 건너뛴다)
   ```bash
   sudo ufw allow from 192.168.0.0/24 to any port 8080 proto tcp   # 1번 IP의 앞 세 자리 + .0/24
   ```
4. **휴대폰 브라우저로 확인** — 휴대폰을 같은 와이파이에 연결하고 Chrome에서 `http://192.168.0.10:8080/health`
   → `{"status":"ok"}`면 성공. 안 열리면: IP 오타, 방화벽, 공유기의 "AP 격리/게스트 와이파이"(기기끼리 통신 차단) 설정을 확인한다.
5. **APK 만들기** (PC에서, 다른 터미널)
   ```bash
   cd ~/src_claude/app_english
   melos run workout:build -- --lan 192.168.0.10       # 결과: dist/workout-lan-debug.apk
   ```
   `apps/workout/.env.lan`(서버 주소 `http://192.168.0.10:8080`)을 만들고 `flutter build apk --debug`로 빌드한다.
6. **설치** — [2-2절](#2-2-휴대폰에-apk-설치하기)과 같다. 앱에서 회원가입·로그인해 본다.
7. **시험이 끝나면 되돌리기**
   ```bash
   # 개발 서버 터미널에서 Ctrl+C
   sudo ufw delete allow from 192.168.0.0/24 to any port 8080 proto tcp
   sudo systemctl start factory-api          # 운영 서비스를 쓰는 경우
   ```

알아 둘 점:

- **운영 서비스(127.0.0.1:8080)로 바꾸면 이 APK는 더 이상 접속되지 않는다.** 집 밖(데이터망)에서도 안 된다. 시험 전용이다.
- PC의 IP가 바뀌면(공유기가 새로 나눠 줌) 다시 빌드해야 한다.
- debug 빌드라 파일이 크고(수십~백 MB 이상) 화면이 조금 느릴 수 있다. 실제 속도는 출시 빌드(6-1)로 본다.
- 개발 서버도 **운영과 같은 DB**를 쓴다. 시험으로 만든 계정·기록은 그대로 남는다(필요하면 앱 설정에서 회원 탈퇴).
- 개발 서버는 API 문서(`/docs`)가 켜져 있고 암호화(HTTPS)가 없다. 믿을 수 있는 집 와이파이에서만 쓰고, 끝나면 7번대로 닫는다.
- 이 APK와 출시 APK는 서명 키가 같을 때만(업로드 키 없이 둘 다 디버그 키) 덮어 설치된다. 아니면 지우고 다시 설치(2-2절 주의).

---

## 7. 운영

### 7-1. 백업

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

새 PC로 옮기는 경우: 3절 설치 → `db/.env`, `backend/.env`를 옛 PC와 **같은 값**으로 → `melos run db:up` → `melos run db:migrate`(API 계정 생성) → 위 "실제 사고 복구" 명령.

### 7-2. 업데이트 (새 코드 반영)

```bash
cd ~/src_claude/app_english
sudo systemctl start factory-db-backup && journalctl -u factory-db-backup -n 3   # 1) 먼저 백업
git pull                                   # 2) 새 코드 받기
uv sync --all-packages                     # 3) Python 의존성 맞추기
melos run db:migrate                       # 4) DB 변경 적용
melos run db:seed                          # 5) 콘텐츠가 바뀌었으면
sudo systemctl restart factory-api         # 6) 서버 재시작
curl https://engedu.aivem.xyz/health       # 7) 확인
journalctl -u factory-api -n 50            # 8) 에러 없는지
```

`deploy/` 안의 서비스 파일이 바뀌었으면 `sudo deploy/install-services.sh`를 다시 실행한다.

**앱(휴대폰 쪽) 코드가 바뀌었으면** 서버 업데이트와 별개로 앱을 다시 빌드해 설치해야 휴대폰에 반영된다:
`pubspec.yaml`의 버전 `+` 뒤 숫자를 올리고 → `melos run workout:build -- --host engedu.aivem.xyz apk` → 2-2절대로 설치(덮어 설치, 데이터 유지).

### 7-3. 상태 확인·감시

| 무엇 | 명령 / 방법 |
|---|---|
| 바깥에서 서버 살아 있나 | `curl https://engedu.aivem.xyz/health` |
| API 서버 | `systemctl status factory-api --no-pager` |
| 터널 | `systemctl status cloudflared --no-pager` + 대시보드 **Networking → Tunnels** 상태 Healthy |
| DB | `docker ps \| grep app_factory` → `(healthy)` |
| 디스크 남은 공간 | `df -h ~` (80% 넘으면 오래된 백업·로그 정리) |

**자동 알림(권장, 무료)**: UptimeRobot 같은 외부 감시 서비스에 `https://engedu.aivem.xyz/health`를 5분 간격으로 등록하면, 서버가 죽었을 때 이메일로 알려 준다.

로그 보관 기간 정하기: 서버 로그(접속 IP 포함)는 journald에 쌓인다. 개인정보처리방침의 "서버 로그 보관 기간"과 맞추려면 예를 들어 30일로:
```bash
sudo mkdir -p /etc/systemd/journald.conf.d
printf '[Journal]\nMaxRetentionSec=30day\n' | sudo tee /etc/systemd/journald.conf.d/retention.conf
sudo systemctl restart systemd-journald
```

### 7-4. PC가 꺼지거나 잠들면

**이 PC가 꺼지거나 절전(잠자기)에 들어가면 앱이 서버에 접속할 수 없다.** 사용자는 로그인·학습 기록 저장이 안 된다.

1. **절전·최대 절전 끄기**
   ```bash
   sudo systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target
   ```
   확인: `systemctl status suspend.target` → `masked`.
   화면 설정(설정 → 전원)에서 "자동 절전"도 끔으로 둔다. 화면 끄기(화면 보호기)는 괜찮다.
2. **정전 뒤 자동 켜짐**: PC BIOS/UEFI 설정에서 "Restore on AC Power Loss" / "AC Power Recovery"를 **Power On**으로(메인보드마다 이름 다름).
3. **재부팅 뒤 자동 복구 확인**: 한 번 `sudo reboot` 해 보고, **로그인하지 않은 상태로** 다른 기기에서 `curl https://engedu.aivem.xyz/health`가 되는지 본다.
   (docker → DB, factory-api, cloudflared 모두 부팅 시 자동 시작으로 설정돼 있다.)
4. **알아 둘 한계**: 가정용 인터넷이 끊기거나 정전이 길면 그동안 서비스가 멈춘다. OS 업데이트로 재부팅하는 동안(1~2분)도 멈춘다.
   사용자가 많아지거나 끊김 없는 운영이 필요해지면 클라우드 서버로 옮기는 것을 검토한다(이 구조 그대로 옮길 수 있다).

### 7-5. 보안 점검표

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
- [ ] 운영 `backend/.env`에 `ENABLE_DOCS=false`(4-1) + `/docs` 바깥 접근 차단(5-5 (2)), 로그인 요청 횟수 제한(5-5 (1)).
- [ ] 백업이 매일 생기는지, PC 밖 사본이 있는지, 복구 연습을 했는지(7-1).
- [ ] 도메인 자동 갱신 켜짐, 결제 카드 유효기간 확인.

---

## 8. 문제 해결

| 증상 | 원인 / 해결 |
|---|---|
| `curl https://engedu.aivem.xyz/health` 가 **502 / 1033 에러** | 터널은 됐는데 서버가 꺼져 있거나 터널이 안 붙음. `systemctl status factory-api`, `systemctl status cloudflared`(또는 `cloudflared-appfactory`). 대시보드 터널 상태가 Healthy인지, 경로의 Service URL이 `http://localhost:8080`인지 확인 (이 PC: `http://10.10.40.53:8080`으로 남아 있으면 운영 서비스에서는 502 → 5-0절 1번) |
| `curl` 이 **Could not resolve host** | DNS 아직 반영 전(몇 분 대기) 또는 경로를 안 만듦(5-0/5-4절). 대시보드 **DNS → Records**에 `engedu`(새 도메인이면 `api`) CNAME이 있는지 |
| `factory-api` 가 계속 재시작 (`activating (auto-restart)`) | `journalctl -u factory-api -n 50`으로 에러 확인. 흔한 원인: DB 꺼짐(`melos run db:up`), `.env` 값 오류, `.venv` 없음(`melos run setup`) |
| 로그에 `password authentication failed for user "factory_api"` | `db/.env`의 `APP_API_DB_PASSWORD`와 DB 안 비밀번호가 다름 → 4-1절 `ALTER ROLE` |
| `address already in use` (8080) | 개발 서버(`melos run api:dev`)가 켜져 있음. 그 터미널에서 Ctrl+C 후 `sudo systemctl restart factory-api`. 누가 쓰는지: `ss -ltnp \| grep 8080` |
| 앱에서 로그인 시 `UNKNOWN_APP`/앱 오류 | `backend/.env`의 `ALLOWED_APP_IDS`에 앱 이름이 없음 → 추가 후 `sudo systemctl restart factory-api` |
| 출시 앱이 서버에 **아예 연결 안 됨** | ① 휴대폰 브라우저로 `https://engedu.aivem.xyz/health`가 열리는지 먼저 본다(안 열리면 서버·터널 문제 → 위 줄들). ② 열리는데 앱만 안 되면 빌드할 때 주소가 틀렸거나 `--dart-define-from-file=.env.prod`를 빠뜨림(개발용 `10.0.2.2` 주소로 빌드됨). `melos run workout:build -- --host engedu.aivem.xyz both`로 다시 빌드. `--host` 없이 `engedu.aivem.xyz`만 넣으면 `api.engedu.aivem.xyz`(인증서 안 맞음)가 되니 주의 |
| 휴대폰에서 APK가 **설치되지 않음** / "기존 패키지와 충돌" | 서명 키가 다른 같은 앱이 이미 있다(디버그 키 ↔ 업로드 키, 직접 설치 ↔ Play 스토어). 앱을 지우고 다시 설치(녹음 파일도 지워짐). 2-2절 |
| "보안을 위해 … 알 수 없는 앱을 설치할 수 없습니다" | 파일을 연 앱(Drive·내 파일·Chrome)에 "출처를 알 수 없는 앱 설치" 허용. 2-2절 방법 B |
| "Play 프로텍트에서 차단함" | 내가 서명한 앱이라 뜨는 일반 경고. 세부정보 더보기 → 무시하고 설치. 또는 USB `adb install`(2-2절 방법 A) |
| `adb devices`에 기기가 없음 / `unauthorized` | USB 디버깅 켜기·휴대폰 화면의 허용 누르기·케이블이 충전 전용이 아닌지 확인. 기기가 여러 개면 `adb -d install ...` |
| LAN 시험 APK가 연결 안 됨 | 휴대폰 브라우저로 `http://<PC IP>:8080/health` 확인. 개발 서버(`melos run api:dev`)가 켜져 있는지, 방화벽(`sudo ufw status`), 같은 와이파이인지, PC IP가 바뀌지 않았는지. 운영 서비스(127.0.0.1)로는 접속 불가. 6-5절 |
| 로그인할 때 가끔 **429** | 5-5 (1) 요청 횟수 제한에 걸림. 10초 뒤 다시 시도. 정상 사용자가 자주 걸리면 숫자를 늘린다 |
| `docker ps`에 DB가 없음 (재부팅 후) | `melos run db:down`으로 끈 적이 있으면 자동 시작 안 됨 → `melos run db:up`. docker 자체 확인: `systemctl status docker` |
| 브라우저·앱에서 **인증서 오류**(`api.engedu.aivem.xyz` 등) | 두 단계 하위 주소는 Cloudflare 무료 인증서가 덮지 않는다. `engedu.aivem.xyz`를 그대로 쓰고 `--host`로 다시 빌드(5-0절) |
| `cloudflared service install` 이 **already installed** 오류 | 이 PC엔 이미 `cloudflared.service`가 있다. 5-3절 A(기존 터널에 경로 추가) 또는 B(`cloudflared-appfactory.service`) |
| 백업 실패 `permission denied ... docker.sock` | 백업 사용자가 docker 그룹이 아님: `sudo usermod -aG docker $USER` 후 재부팅 |
| 빌드가 `.pyenv/bin/cmake` 때문에 실패 | 3-6절. `PATH="$HOME/Android/Sdk/cmake/3.22.1/bin:$PATH"`를 앞에 붙이고 `rm -rf ~/.pub-cache/hosted/pub.dev/jni-*/android/.cxx` |
| release 빌드가 `GeneratedPluginRegistrant.java: package dev.flutter.plugins.integration_test does not exist`로 실패 | `GeneratedPluginRegistrant.java`가 debug/통합 테스트용(개발 의존성 integration_test 포함)으로 남아 있음. 대개 **같은 앱을 동시에 다른 빌드(예: `flutter test integration_test`)와 함께 빌드**해서 생긴다. 빌드는 한 번에 하나만 하고, `cd apps/workout && flutter clean` 후 다시 빌드(release 빌드는 이 파일을 개발 의존성 없이 다시 만든다) |
| release 빌드가 `:webview_flutter_android:lintVitalAnalyzeRelease` … `NoSuchMethodError 'List.removeLast()'`로 실패 | AGP 9.3의 lint가 JDK 17에서 플러그인 소스를 분석하다 죽는 lint 버그(lint 내부가 JDK 21 API 사용). `apps/<앱>/android/app/build.gradle.kts`에 `lint { checkReleaseBuilds = false }`(release 때 lintVital 생략)가 있어야 한다. 새 앱도 workout 것을 복사 |
| 에뮬레이터가 앱 켜자마자 꺼짐 | `melos run emulator`로 켠다(`-gpu swiftshader_indirect`) |
| PC가 밤에 잠들어 서버가 끊김 | 7-4절 절전 끄기 |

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
- 안드로이드 개발자 옵션·USB 디버깅: https://developer.android.com/studio/debug/dev-options · adb: https://developer.android.com/tools/adb
- Android 개발자 인증(직접 설치 제한): https://developer.android.com/developer-verification
- Shorebird: https://docs.shorebird.dev/
