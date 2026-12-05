#!/usr/bin/env bash
# dsh가 HTTP 요청을 받을 준비가 될 때까지 기다린다.
#
# 이미지의 entrypoint는 `dsh web`이 준비된 뒤에야 프록시(3080)를 연다. 그래서
# `docker-dsh.service`가 active가 된 직후의 단발 curl은 "Connection reset by peer"
# 또는 HTTP 000으로 실패할 수 있다. 이 스크립트는 2xx/3xx가 나올 때까지 재시도한다.
#
# 환경변수:
#   DSH_WAIT_URL      확인할 URL (기본 http://127.0.0.1:3080/)
#   DSH_WAIT_TIMEOUT  최대 대기 초 (기본 180; entrypoint의 dsh 준비 한도 120초보다 길게)
#   DSH_WAIT_INTERVAL 재시도 간격 초 (기본 2)

set -euo pipefail

url="${DSH_WAIT_URL:-http://127.0.0.1:3080/}"
wait_seconds="${DSH_WAIT_TIMEOUT:-180}"
interval="${DSH_WAIT_INTERVAL:-2}"

if ! command -v curl >/dev/null 2>&1; then
  echo "dsh-wait: curl이 없습니다." >&2
  exit 1
fi

deadline=$((SECONDS + wait_seconds))
last_code=""

while ((SECONDS < deadline)); do
  code="$(curl --silent --show-error --max-time 5 --output /dev/null \
    --write-out '%{http_code}' "$url" 2>/dev/null || true)"
  if [[ "$code" =~ ^[23][0-9][0-9]$ ]]; then
    echo "dsh:$code"
    exit 0
  fi
  last_code="$code"
  sleep "$interval"
done

echo "dsh-wait: ${url} 이 ${wait_seconds}초 안에 준비되지 않았습니다 (마지막 코드: ${last_code:-none})" >&2
echo "컨테이너 로그를 확인하세요: docker logs --tail=100 dsh" >&2
exit 1
