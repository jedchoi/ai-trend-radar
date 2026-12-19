#!/bin/bash
# AI Trend Radar Oracle Cloud 서버 배포 스크립트 (iworship 과 같은 서버에 포트 분리로 함께 올릴 때)
set -euo pipefail

RADAR_PORT="${RADAR_PORT:-8001}"

echo "=================================================="
echo "AI Trend Radar 서버 배포 (포트 ${RADAR_PORT})"
echo "=================================================="

# 1. 필요한 도구 설치 (이미 있으면 건너뜀)
if ! command -v docker >/dev/null 2>&1 || ! docker compose version >/dev/null 2>&1; then
    sudo apt update -y
    sudo apt install -y docker.io docker-compose-v2 git iptables-persistent
fi

# 2. 방화벽: 필요한 포트(22, RADAR_PORT)만 허용. 기존 규칙(예: iworship 80, 8000)은 지우지 않는다
for port in 22 "$RADAR_PORT"; do
    if ! sudo iptables -C INPUT -p tcp --dport "$port" -j ACCEPT 2>/dev/null; then
        sudo iptables -I INPUT -p tcp --dport "$port" -j ACCEPT
    fi
done
sudo netfilter-persistent save || true

# 3. 코드 동기화
cd ~
if [ -d "ai-trend-radar" ]; then
    cd ai-trend-radar
    git pull origin main
else
    git clone https://github.com/jedchoi/ai-trend-radar.git
    cd ai-trend-radar
fi
cd deploy/server

# 4. 비밀값 확인: deploy/server/.env 에만 둔다 (화면에 출력하지 않음)
if [ ! -f .env ]; then
    cp .env.example .env
    chmod 600 .env
    if command -v openssl >/dev/null 2>&1; then
        PW="$(openssl rand -hex 24)"
        sed -i "s|^POSTGRES_PASSWORD=.*|POSTGRES_PASSWORD=${PW}|" .env
    fi
    echo "deploy/server/.env 를 만들었습니다."
    echo "INGEST_TOKEN_SHA256 (및 필요시 POSTGRES_PASSWORD) 를 채운 뒤 다시 실행하세요."
    echo "  예) Mac 에서 확인: shasum -a 256 .local/ingest-token"
    exit 1
fi

for key in POSTGRES_PASSWORD INGEST_TOKEN_SHA256; do
    if ! grep -Eq "^${key}=.+" .env; then
        echo "deploy/server/.env 에 ${key} 값이 없습니다. 채운 뒤 다시 실행하세요."
        exit 1
    fi
done

# 5. 컨테이너 재생성 (Caddy 없이 api + db 만 실행, 8001 포트 노출)
sudo docker compose -f docker-compose.ip.yml up -d --build

echo "=================================================="
echo "배포 완료"
echo "헬스체크: http://<서버 주소>:${RADAR_PORT}/api/v1/health"
echo "참고: Oracle Cloud 콘솔 -> VCN -> Subnet -> Security List 에서"
echo "      TCP ${RADAR_PORT} 인그레스 규칙도 허용되어 있어야 외부에서 접속됩니다."
echo "=================================================="
