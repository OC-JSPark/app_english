#!/usr/bin/env bash
# 앱 설치 파일(APK/AAB) 만들기 (기본 workout. 다른 앱은 APP=<앱> 을 앞에) — install.md 2절·6절
#
# 사용법 (저장소 루트에서):
#   deploy/build-app.sh --host <서버 주소> [apk|aab|both] [--dry-run]
#       예) deploy/build-app.sh --host engedu.aivem.xyz both   → APK + AAB (이 PC의 실제 설정)
#       주소를 적힌 그대로 쓴다: 앱이 https://<서버 주소>/v1 에 접속 (api. 를 붙이지 않음).
#       이미 가진 도메인의 하위 주소(engedu.aivem.xyz 같은)를 쓸 때는 이 방법. install.md 5-0절
#   deploy/build-app.sh <도메인> [apk|aab|both] [--dry-run]
#       예) deploy/build-app.sh example.com both     → APK + AAB (기본값 apk)
#       새로 산 도메인(맨 위 주소)용: 앱이 https://api.<도메인>/v1 서버에 접속.
#   두 방법 모두 apps/workout/.env.prod를 만들고 release 빌드한다.
#   deploy/build-app.sh --lan <PC의 LAN IP> [--dry-run]
#       예) deploy/build-app.sh --lan 192.168.0.10
#       도메인 없이 같은 와이파이에서 시험하는 debug APK (http://<IP>:8080). apps/workout/.env.lan 사용.
#   --dry-run : 실제로 빌드하지 않고 무엇을 할지만 보여 준다(.env 파일도 만들지 않음).
#
# melos로: melos run workout:build -- --host engedu.aivem.xyz both
#          melos run workout:build -- example.com both
#          melos run workout:build -- --lan 192.168.0.10
#
# 결과는 저장소 맨 위 dist/ 폴더에 복사된다 (git에 올라가지 않음).
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="${APP:-workout}"   # 다른 앱이면: APP=diary deploy/build-app.sh ...
APP_DIR="$REPO/apps/$APP"
DIST="$REPO/dist"
CMAKE_BIN="$HOME/Android/Sdk/cmake/3.22.1/bin"

usage() {
  sed -n '2,22p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
  exit "${1:-1}"
}

# ── 인자 읽기 ─────────────────────────────────────────────
DRY_RUN=0
MODE=""        # prod | lan
HOST=""        # 앱이 접속할 서버 주소 (예: engedu.aivem.xyz, api.example.com)
LAN_IP=""
KIND=""
args=()
for a in "$@"; do
  case "$a" in
    --dry-run) DRY_RUN=1 ;;
    -h|--help) usage 0 ;;
    *) args+=("$a") ;;
  esac
done
set -- ${args[@]+"${args[@]}"}

[ $# -ge 1 ] || usage 1
if [ "$1" = "--lan" ]; then
  MODE=lan
  LAN_IP="${2:-}"
  [ $# -le 2 ] || { echo "오류: --lan 뒤에는 IP 하나만 씁니다." >&2; exit 1; }
  if ! [[ "$LAN_IP" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then
    echo "오류: PC의 LAN IP를 주세요. 예) deploy/build-app.sh --lan 192.168.0.10" >&2
    echo "      이 PC의 IP 확인: hostname -I   (보통 192.168.x.x 또는 10.x.x.x)" >&2
    exit 1
  fi
  KIND=apk
else
  MODE=prod
  clean_name() {   # 소문자로, https:// 와 끝의 / 는 떼어 준다
    local n="${1,,}"
    n="${n#https://}"; n="${n#http://}"; n="${n%/}"
    printf '%s' "$n"
  }
  if [ "$1" = "--host" ]; then
    # 주소를 적힌 그대로 사용 (api. 를 붙이지 않음)
    [ $# -ge 2 ] || { echo "오류: --host 뒤에 서버 주소를 주세요. 예) --host engedu.aivem.xyz" >&2; exit 1; }
    HOST="$(clean_name "$2")"
    KIND="${3:-apk}"
    [ $# -le 3 ] || { echo "오류: 인자가 너무 많습니다." >&2; usage 1; }
    NAME_HINT="예: engedu.aivem.xyz — https:// 없이"
  else
    # 도메인 방식: api.<도메인>
    DOMAIN="$(clean_name "$1")"
    DOMAIN="${DOMAIN#api.}"   # 실수로 api.까지 넣어도 받아 준다
    HOST="api.$DOMAIN"
    KIND="${2:-apk}"
    [ $# -le 2 ] || { echo "오류: 인자가 너무 많습니다." >&2; usage 1; }
    NAME_HINT="예: example.com — https://, api. 없이. 하위 주소를 그대로 쓰려면 --host"
    # 점이 2개 이상(예: engedu.aivem.xyz)이면 api.engedu.aivem.xyz 는 두 단계 하위 주소라
    # Cloudflare 무료 인증서가 덮지 않는다 → --host 를 쓰라고 알려 준다.
    # (example.co.kr 처럼 원래 점이 2개인 도메인도 있으므로 멈추지는 않고 경고만)
    if [[ "$DOMAIN" == *.*.* ]]; then
      echo "⚠️  경고: '$DOMAIN' 이(가) 하위 주소라면 api.$DOMAIN 은 Cloudflare 무료 인증서가 덮지 않습니다." >&2
      echo "    하위 주소를 그대로 쓰려면:  deploy/build-app.sh --host $DOMAIN $KIND   (example.co.kr 같은 도메인이면 무시)" >&2
    fi
  fi
  if ! [[ "$HOST" =~ ^([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,}$ ]]; then
    echo "오류: 서버 주소 형식이 아닙니다: '$HOST'  ($NAME_HINT)" >&2
    exit 1
  fi
  case "$KIND" in apk|aab|both) ;; *) echo "오류: 종류는 apk, aab, both 중 하나: '$KIND'" >&2; exit 1 ;; esac
fi

# ── 준비물 확인 ───────────────────────────────────────────
if ! command -v flutter >/dev/null 2>&1; then
  if [ -x "$HOME/development/flutter/bin/flutter" ]; then
    export PATH="$HOME/development/flutter/bin:$PATH"
  elif [ "$DRY_RUN" -eq 0 ]; then
    echo "오류: flutter 명령을 찾을 수 없습니다 (install.md 3-4절 PATH 등록)." >&2
    exit 1
  fi
fi
[[ "$APP" =~ ^[a-z][a-z0-9_]*$ ]] && [ -d "$APP_DIR" ] || { echo "오류: 앱 폴더가 없습니다: apps/$APP" >&2; exit 1; }
[ -f "$APP_DIR/.env.example" ] || { echo "오류: $APP_DIR/.env.example 없음" >&2; exit 1; }

# 버전: pubspec.yaml의 version (예: 0.1.0+1 → 파일 이름에는 0.1.0-1)
VERSION="$(sed -n 's/^version:[[:space:]]*//p' "$APP_DIR/pubspec.yaml" | head -1 | tr -d '[:space:]')"
VERSION="${VERSION:-0.0.0}"
VERSION_FILE="${VERSION//+/-}"

# 서명 키: android/key.properties가 있으면 업로드 키, 없으면 디버그 키 (build.gradle.kts 참고)
if [ -f "$APP_DIR/android/key.properties" ]; then
  SIGN_DESC="업로드 키 (android/key.properties) — Google Play에 올릴 수 있음"
else
  SIGN_DESC="디버그 키 (android/key.properties 없음) — 직접 설치·시험용. Google Play에는 올릴 수 없음"
fi

# ── 환경값 파일 만들기 (.env.example을 바탕으로 서버 주소만 바꾼다) ──
if [ "$MODE" = prod ]; then
  ENV_FILE="$APP_DIR/.env.prod"
  BASE_URL="https://$HOST/v1"
else
  ENV_FILE="$APP_DIR/.env.lan"
  BASE_URL="http://$LAN_IP:8080/v1"
fi
ENV_NAME="$(basename "$ENV_FILE")"

make_env() {
  sed -e "s|^AUTH_URL=.*|AUTH_URL=$BASE_URL/auth|" \
      -e "s|^DATA_API_URL=.*|DATA_API_URL=$BASE_URL|" \
      -e "s|^# 안드로이드 에뮬레이터에서.*|# deploy/build-app.sh가 자동으로 만든 파일. 직접 고치지 말고 스크립트를 다시 실행한다.|" \
      "$APP_DIR/.env.example"
}

run() {
  echo "+ $*"
  if [ "$DRY_RUN" -eq 0 ]; then "$@"; fi
}

echo "════════════════════════════════════════════"
if [ "$MODE" = prod ]; then
  echo " 출시용 빌드: $KIND   서버: https://$HOST"
else
  echo " LAN 시험용 debug APK   서버: http://$LAN_IP:8080"
fi
echo " 앱 버전: $VERSION"
[ "$MODE" = prod ] && echo " 서명: $SIGN_DESC"
[ "$DRY_RUN" -eq 1 ] && echo " (--dry-run: 실제로는 아무것도 하지 않음)"
echo "════════════════════════════════════════════"

echo
echo "1) 환경값 파일: apps/$APP/$ENV_NAME"
make_env | sed 's/^/   | /'
make_env | grep -qxF "AUTH_URL=$BASE_URL/auth" || { echo "오류: .env.example에 AUTH_URL 줄이 없습니다." >&2; exit 1; }
make_env | grep -qxF "DATA_API_URL=$BASE_URL" || { echo "오류: .env.example에 DATA_API_URL 줄이 없습니다." >&2; exit 1; }
make_env | grep -q '^APP_ID=' || { echo "오류: .env.example에 APP_ID 줄이 없습니다." >&2; exit 1; }
if [ "$DRY_RUN" -eq 0 ]; then
  make_env > "$ENV_FILE"
  echo "   → 저장함 (.gitignore의 .env.* 규칙으로 git에 올라가지 않음. 들어 있는 값은 모두 공개값)"
fi

# ── 빌드 ─────────────────────────────────────────────────
# PATH 앞에 Android SDK의 CMake를 둔다 (pyenv의 가짜 cmake 때문에 빌드가 깨지는 것 방지, CLAUDE.md 8절)
export PATH="$CMAKE_BIN:$PATH"
echo
echo "2) 빌드 (apps/$APP 에서, PATH 앞에 $CMAKE_BIN)"
echo "   ※ 같은 앱을 다른 빌드/테스트와 동시에 빌드하지 마세요 (install.md 문제 해결 참고)."
cd "$APP_DIR"

outputs=()   # "원본|복사본" 목록
if [ "$MODE" = lan ]; then
  run flutter build apk --debug --dart-define-from-file="$ENV_NAME"
  outputs+=("$APP_DIR/build/app/outputs/flutter-apk/app-debug.apk|$DIST/$APP-lan-debug.apk")
else
  if [ "$KIND" = apk ] || [ "$KIND" = both ]; then
    run flutter build apk --release --dart-define-from-file="$ENV_NAME"
    outputs+=("$APP_DIR/build/app/outputs/flutter-apk/app-release.apk|$DIST/$APP-$VERSION_FILE-$HOST.apk")
  fi
  if [ "$KIND" = aab ] || [ "$KIND" = both ]; then
    run flutter build appbundle --release --dart-define-from-file="$ENV_NAME"
    outputs+=("$APP_DIR/build/app/outputs/bundle/release/app-release.aab|$DIST/$APP-$VERSION_FILE-$HOST.aab")
  fi
fi

# ── dist/로 복사 ─────────────────────────────────────────
echo
echo "3) 결과 파일을 dist/로 복사"
run mkdir -p "$DIST"
for pair in "${outputs[@]}"; do
  src="${pair%%|*}"; dst="${pair##*|}"
  if [ "$DRY_RUN" -eq 1 ]; then
    echo "+ cp ${src#"$REPO"/} ${dst#"$REPO"/}"
    continue
  fi
  [ -f "$src" ] || { echo "오류: 빌드 결과가 없습니다: $src" >&2; exit 1; }
  cp "$src" "$dst"
done

echo
echo "════════════════════════════════════════════"
if [ "$DRY_RUN" -eq 1 ]; then
  echo " (--dry-run) 만들어질 파일:"
  for pair in "${outputs[@]}"; do echo "   ${pair##*|}"; done
else
  echo " 완료:"
  for pair in "${outputs[@]}"; do
    dst="${pair##*|}"
    echo "   $dst  ($(du -h "$dst" | cut -f1))"
  done
fi
if [ "$MODE" = prod ]; then
  echo " 서명: $SIGN_DESC"
  echo " 앱이 접속할 서버: https://$HOST  — 휴대폰 브라우저로 https://$HOST/health 가 열리는지 먼저 확인"
else
  echo " 서명: 디버그 키 (debug 빌드 — 시험 전용)"
  echo " 앱이 접속할 서버: http://$LAN_IP:8080  — 개발 서버(melos run api:dev)가 켜져 있고"
  echo " 휴대폰 브라우저로 http://$LAN_IP:8080/health 가 열려야 한다 (install.md 6절)"
fi
echo " 휴대폰에 설치: adb install -r <파일.apk>  또는 파일을 휴대폰으로 보내서 열기 (install.md 2절)"
echo "════════════════════════════════════════════"
