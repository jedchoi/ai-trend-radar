#!/bin/bash
# Oracle 서버에 pipeline (uv + Gemini API + 매일 06:00 KST cron) 을 설정한다.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
LOCAL="$ROOT/.local"
mkdir -p "$LOCAL/logs" "$LOCAL/pipeline-data"
chmod 700 "$LOCAL"

export PATH="$HOME/.local/bin:/usr/local/bin:/usr/bin:/bin:$PATH"

# 1. uv 설치 및 파이프라인 의존성 동기화
if ! command -v uv >/dev/null 2>&1; then
  curl -LsSf https://astral.sh/uv/install.sh | sh
  export PATH="$HOME/.local/bin:$PATH"
fi
cd "$ROOT/pipeline"
uv sync --frozen

# 2. 비밀값 확인 (.local/ingest-token, .local/.env 의 GEMINI_API_KEY)
if [ ! -f "$LOCAL/ingest-token" ]; then
  echo "오류: $LOCAL/ingest-token 이 없습니다. Mac 에서 scp 로 복사하세요."
  exit 1
fi
chmod 600 "$LOCAL/ingest-token"

if [ ! -f "$LOCAL/.env" ] || ! grep -Eq '^GEMINI_API_KEY=.+' "$LOCAL/.env"; then
  touch "$LOCAL/.env"
  chmod 600 "$LOCAL/.env"
  echo "오류: $LOCAL/.env 에 GEMINI_API_KEY=<키> 를 넣은 뒤 다시 실행하세요."
  exit 1
fi
chmod 600 "$LOCAL/.env"

# 3. pipeline.toml 생성 (없을 때만)
RADAR_PORT="${RADAR_PORT:-8001}"
if [ ! -f "$LOCAL/pipeline.toml" ]; then
  cat > "$LOCAL/pipeline.toml" <<TOML
[server]
url = "http://127.0.0.1:${RADAR_PORT}"
allow_http = true
token_env = "RADAR_INGEST_TOKEN"
token_file = "${LOCAL}/ingest-token"

[ai]
provider = "gemini"
model = "gemini-3.1-flash-lite"
api_key_env = "GEMINI_API_KEY"
timeout_s = 120

[paths]
data_dir = "${LOCAL}/pipeline-data"
TOML
  echo "생성: $LOCAL/pipeline.toml"
fi

# 4. 매일 06:00 KST cron 등록 (UTC 서버면 21:00 UTC)
TZ_NAME="$(date +%Z)"
if [ "$TZ_NAME" = "KST" ]; then
  CRON_EXPR="0 6 * * *"
else
  CRON_EXPR="0 21 * * *"
fi
CRON_CMD="$ROOT/deploy/server/run-daily.sh >> $LOCAL/logs/cron.log 2>&1"
EXISTING="$(crontab -l 2>/dev/null || true)"
if ! echo "$EXISTING" | grep -qF "deploy/server/run-daily.sh"; then
  (echo "$EXISTING"; echo "$CRON_EXPR $CRON_CMD") | grep -v '^$' | crontab -
  echo "cron 등록 완료 ($CRON_EXPR, 서버 시간대: $TZ_NAME)"
else
  echo "cron 이미 등록됨"
fi

echo "설정 완료! 지금 밀린 날짜를 바로 채우려면:"
echo "  $ROOT/deploy/server/run-daily.sh"
