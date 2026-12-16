# 컴퓨터를 껐다 켠 뒤 (재부팅 후 다시 켜기)

PC를 다시 켜면 **저절로 켜지는 것**과 **직접 켜야 하는 것**이 있습니다.
모든 명령은 터미널에서 프로젝트 폴더로 이동한 뒤 실행합니다.

```bash
cd ~/src_claude/app_english
```

> `melos: command not found`가 나오면 `melos run ...` 대신 `dart run melos run ...`으로 실행하세요.
> (영구 해결: `echo 'export PATH="$HOME/.pub-cache/bin:$PATH"' >> ~/.bashrc` 후 터미널을 새로 열기)

---

## 1. 무엇이 저절로 켜지나

| 구성 | 재부팅 후 | 이유 |
|---|---|---|
| Docker | ✅ 자동 | 시스템 서비스로 등록됨 |
| DB (PostgreSQL, `app_factory_postgres`, 포트 54329) | ✅ 자동 | 컨테이너가 `restart: unless-stopped` (단, 끄기 전에 `db:down`으로 직접 껐다면 ❌ → 2-1) |
| Cloudflare 터널 (`cloudflared`) | ✅ 자동 | 시스템 서비스로 등록됨 |
| **API 서버 (포트 8080)** | ❌ **직접 켜야 함** | 운영 서비스(`factory-api`)를 아직 설치하지 않았음 → 2-2 |
| 에뮬레이터·앱 실행 (개발할 때만) | ❌ 직접 | 2-3 |

즉 **지금은 API 서버만 켜 주면** 휴대폰 앱(`https://engedu.aivem.xyz`)이 다시 동작합니다.

---

## 2. 켜는 순서

### 2-1. DB 확인 (보통 이미 켜져 있음)

```bash
docker ps --format '{{.Names}} {{.Status}}' | grep app_factory
```

- `app_factory_postgres Up ... (healthy)`가 보이면 OK.
- 아무것도 안 나오면 켜기:
  ```bash
  melos run db:up
  ```

### 2-2. API 서버 켜기

```bash
melos run api:dev
```

- 이 터미널 창은 **켜 둔 채로** 두세요(창을 닫으면 서버도 꺼집니다).
- 확인 (다른 터미널에서):
  ```bash
  curl http://localhost:8080/health              # 이 PC 안에서
  curl https://engedu.aivem.xyz/health           # 인터넷(휴대폰이 보는 주소)
  ```
  둘 다 `{"status":"ok"...}` 같은 응답이 오면 휴대폰 앱이 동작합니다.
- `Address already in use`가 나오면 이미 켜져 있는 것입니다(그대로 두면 됨).

### 2-3. (개발할 때만) 에뮬레이터와 앱

```bash
melos run emulator          # 에뮬레이터 켜기 (1~2분 기다림)
adb devices                 # emulator-5554 device 가 보이면 준비 완료
melos run workout:run       # 앱 실행
```

---

## 3. 한 번에 상태 확인

```bash
docker ps --format '{{.Names}} {{.Status}}' | grep app_factory   # DB
curl -s http://localhost:8080/health; echo                       # API (이 PC)
curl -s https://engedu.aivem.xyz/health; echo                    # API (인터넷)
systemctl is-active cloudflared                                  # 터널 → active
```

| 증상 | 원인 → 해결 |
|---|---|
| DB 줄이 안 보임 | `melos run db:up` |
| localhost:8080 응답 없음 | `melos run api:dev` |
| localhost는 되는데 engedu.aivem.xyz가 502 | 터널은 살아 있는데 API에 못 닿음 → API가 켜져 있는지, Cloudflare 터널 Service URL이 맞는지 확인 (install.md 5-0절) |
| engedu.aivem.xyz가 아예 접속 안 됨 | `systemctl status cloudflared` 확인, 꺼져 있으면 `sudo systemctl start cloudflared` |

---

## 4. 재부팅해도 API까지 자동으로 켜지게 하려면 (권장, 한 번만)

지금은 재부팅할 때마다 2-2를 해야 합니다. 운영 서비스를 설치하면 **PC만 켜면 전부 자동**이 됩니다
(매일 새벽 4시 DB 자동 백업도 같이 켜짐). 자세한 내용은 install.md 5-0절.

1. Cloudflare 화면 → Networking → Tunnels → 기존 터널 → Routes → `engedu.aivem.xyz` 편집 →
   Service URL을 `http://localhost:8080`으로 변경 (**이걸 먼저** 안 하면 502)
2. `backend/.env`에 `ENABLE_DOCS=false` 추가
3. `api:dev`를 켜 둔 창이 있으면 `Ctrl+C`로 끄기
4. 설치:
   ```bash
   sudo deploy/install-services.sh
   ```
5. 확인:
   ```bash
   systemctl is-active factory-api factory-db-backup.timer   # 둘 다 active
   curl https://engedu.aivem.xyz/health
   ```

설치 후에는:
- 재부팅 후 할 일 = **없음** (DB·API·터널·백업 모두 자동). 3절 명령으로 확인만 하면 됩니다.
- 서버 재시작: `sudo systemctl restart factory-api` / 로그 보기: `journalctl -u factory-api -f`
- ⚠️ `melos run api:dev`는 같은 8080 포트를 쓰므로 함께 켜지 마세요. 개발 서버가 필요하면
  `sudo systemctl stop factory-api` 후 `api:dev`, 끝나면 `sudo systemctl start factory-api`.
