#!/bin/bash
# Oracle Linux 서버 cron 이 매일 06:00 KST 에 부르는 실행 스크립트.
#   deploy/server/run-daily.sh                  밀린 날 포함 daily 실행
#   deploy/server/run-daily.sh --backfill 30    지난 30일 채우기
#   deploy/server/run-daily.sh --translate 30   지난 30일 번역 채우기
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
LOCAL="$ROOT/.local"
CONFIG="$LOCAL/pipeline.toml"
LOCK="$LOCAL/run.lock"
export PATH="$HOME/.local/bin:/usr/local/bin:/usr/bin:/bin:$PATH"
export PYTHONUNBUFFERED=1

mkdir -p "$LOCAL/logs"
[ -f "$CONFIG" ] || { echo "먼저 deploy/server/setup-pipeline.sh 를 실행하세요"; exit 3; }

if [ -f "$LOCAL/.env" ]; then
  set -a
  # shellcheck disable=SC1091
  . "$LOCAL/.env"
  set +a
fi

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*"; }

for _ in $(seq 1 2880); do
  if mkdir "$LOCK" 2>/dev/null; then echo $$ > "$LOCK/pid"; break; fi
  OWNER="$(cat "$LOCK/pid" 2>/dev/null || true)"
  if [ -n "$OWNER" ] && ! kill -0 "$OWNER" 2>/dev/null; then rm -rf "$LOCK"; continue; fi
  sleep 10
done
[ -d "$LOCK" ] && [ "$(cat "$LOCK/pid" 2>/dev/null)" = "$$" ] || { log "잠금을 얻지 못함"; exit 1; }
trap 'rm -rf "$LOCK"' EXIT

cd "$ROOT/pipeline" || exit 1
if [ "${1:-}" = "--backfill" ]; then
  log "백필 시작 (${2:-30}일)"
  uv run --quiet radar --config "$CONFIG" backfill --days "${2:-30}" 2>&1 | tee -a "$LOCAL/logs/daily.log"
  CODE=${PIPESTATUS[0]}
elif [ "${1:-}" = "--translate" ]; then
  log "번역 채우기 시작 (${2:-30}일, 시간 상한 없음)"
  uv run --quiet radar --config "$CONFIG" translate --days "${2:-30}" --max-minutes 0 2>&1 | tee -a "$LOCAL/logs/translate.log"
  CODE=${PIPESTATUS[0]}
else
  log "매일 실행 시작"
  uv run --quiet radar --config "$CONFIG" daily 2>&1 | tee -a "$LOCAL/logs/daily.log"
  CODE=${PIPESTATUS[0]}
fi
log "끝 (종료 코드 $CODE)"
exit "$CODE"
