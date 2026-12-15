#!/usr/bin/env bash
# 운영 서비스 설치: API 서버(factory-api) + 매일 DB 백업(factory-db-backup.timer)
#   실행(저장소 루트에서): sudo deploy/install-services.sh
# 다시 실행해도 된다(파일을 덮어쓰고 재시작).
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
  echo "sudo로 실행하세요: sudo deploy/install-services.sh" >&2
  exit 1
fi

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN_USER="${SUDO_USER:-$(stat -c %U "$REPO")}"

[ -x "$REPO/.venv/bin/fastapi" ] || { echo "먼저 'melos run setup'(uv sync)을 하세요: $REPO/.venv/bin/fastapi 없음" >&2; exit 1; }
[ -f "$REPO/db/.env" ] && [ -f "$REPO/backend/.env" ] || { echo "db/.env 와 backend/.env 를 먼저 만드세요" >&2; exit 1; }

for f in factory-api.service factory-db-backup.service factory-db-backup.timer; do
  sed -e "s|@USER@|$RUN_USER|g" -e "s|@REPO@|$REPO|g" "$REPO/deploy/$f" > "/etc/systemd/system/$f"
  echo "설치: /etc/systemd/system/$f"
done
chmod +x "$REPO/deploy/backup-db.sh"

systemctl daemon-reload
systemctl enable factory-api.service factory-db-backup.timer
systemctl restart factory-api.service
systemctl start factory-db-backup.timer

echo
echo "완료. 확인:"
echo "  systemctl status factory-api --no-pager"
echo "  curl http://127.0.0.1:8080/health"
echo "  systemctl list-timers factory-db-backup.timer"
