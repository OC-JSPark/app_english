#!/usr/bin/env bash
# 앱 공장 DB 백업: pg_dump(custom 형식)으로 한 파일을 만들고, 오래된 백업은 지운다.
#   실행: deploy/backup-db.sh                 (기본: ~/backups/app_factory, 14일 보관)
#   바꾸기: BACKUP_DIR=/mnt/usb/backup KEEP_DAYS=30 deploy/backup-db.sh
# 컨테이너 안에서 관리자 계정으로 실행하므로 비밀번호가 필요 없다(컨테이너 내부 소켓 접속).
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="$REPO/db/.env"
CONTAINER="${CONTAINER:-app_factory_postgres}"
BACKUP_DIR="${BACKUP_DIR:-$HOME/backups/app_factory}"
KEEP_DAYS="${KEEP_DAYS:-14}"

# db/.env 에서 값 하나 읽기 (source 하지 않음: 비밀번호의 특수문자 때문에 깨지지 않게)
env_get() { grep -E "^$1=" "$ENV_FILE" | tail -n 1 | cut -d= -f2-; }
DB_USER="$(env_get POSTGRES_ADMIN_USER)"
DB_NAME="$(env_get POSTGRES_DB)"

umask 077
mkdir -p "$BACKUP_DIR"
ts="$(date +%Y%m%d-%H%M%S)"
out="$BACKUP_DIR/app_factory-$ts.dump"

docker exec "$CONTAINER" pg_dump -U "$DB_USER" -d "$DB_NAME" -Fc > "$out.part"
mv "$out.part" "$out"

# 보관 기간이 지난 백업 삭제
find "$BACKUP_DIR" -maxdepth 1 -name 'app_factory-*.dump' -mtime +"$KEEP_DAYS" -delete

echo "백업 완료: $out ($(du -h "$out" | cut -f1))"
