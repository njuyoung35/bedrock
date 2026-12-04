#!/usr/bin/env bash
# dsh 컨테이너에서 호스트 재빌드를 요청한다.
#
# 호스트의 bedrock-apply 계정은 강제 명령(restrict,command=...)으로 고정돼 있어서,
# 이 스크립트로는 "커밋 확인 → just check → nixos-rebuild switch" 한 가지만 일어난다.
# 임의 명령을 전달할 수 없다(전달해도 무시된다).
#
# 사용: bash scripts/host-apply.sh
#
# 이 스크립트는 컨테이너 전용이다. 호스트에서는 `sudo just rebuild`를 그대로 쓴다.

set -euo pipefail

key="${BEDROCK_APPLY_KEY:-/root/.bedrock-apply/id_ed25519}"
known="${BEDROCK_APPLY_KNOWN_HOSTS:-/root/.bedrock-apply/known_hosts}"
host="${BEDROCK_APPLY_HOST:-172.17.0.1}"
port="${BEDROCK_APPLY_PORT:-22}"
user="${BEDROCK_APPLY_USER:-bedrock-apply}"

if [ ! -r "$key" ]; then
  cat >&2 <<MSG
호스트 재빌드 키가 없습니다: $key

이 호스트에 apply-gateway가 아직 배포되지 않았을 수 있습니다.
호스트에서 한 번 배포한 뒤 다시 시도하세요:

  cd /var/lib/dsh/workspace/bedrock
  sudo just rebuild
MSG
  exit 1
fi

if [ ! -r "$known" ]; then
  echo "known_hosts가 없습니다: $known" >&2
  exit 1
fi

# ServerAliveInterval: 빌드가 길어도 세션이 끊기지 않게 한다.
exec ssh -i "$key" -p "$port" \
  -o IdentitiesOnly=yes \
  -o BatchMode=yes \
  -o StrictHostKeyChecking=yes \
  -o UserKnownHostsFile="$known" \
  -o ConnectTimeout=10 \
  -o ServerAliveInterval=15 \
  "${user}@${host}"
