#!/usr/bin/env bash
# L2 사용자 프로필 적용: dotfiles(chezmoi) + 도구(mise).
#
# 호스트(systemd 유닛 bedrock-user-env)와 dsh 컨테이너(수동/에이전트) 양쪽에서
# 같은 스크립트를 쓴다. 컨텍스트에 따라 mise 저장 위치만 다르다.
#
# 사용: bash scripts/user-env.sh
#       DRY_RUN=1 bash scripts/user-env.sh     # chezmoi만 미리보기
#
# 캐시: mise는 설치된 버전을 MISE_DATA_DIR에, 내려받은 아카이브를 MISE_CACHE_DIR에
# 둔다. 두 경로가 유지되면 재실행은 사실상 no-op이다. 호스트는 $HOME/…, 컨테이너는
# /root/.dsh(재생성 후에도 남는 볼륨)에 둔다.

set -euo pipefail

repo="${BEDROCK_DIR:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)}"
source_dir="$repo/home/chezmoi"

if [ ! -d "$source_dir" ]; then
  echo "Chezmoi 소스 디렉터리가 없습니다: $source_dir" >&2
  exit 1
fi

# ── 컨텍스트별 저장 위치 ───────────────────────────────────────────────────
context="${BEDROCK_CONTEXT:-}"
if [ -z "$context" ]; then
  context="$(bash "$repo/scripts/host-context.sh" 2>/dev/null | sed -n 's/^context=//p' || true)"
fi

case "$context" in
  dsh-container)
    # 컨테이너의 $HOME은 재생성 시 사라진다. 영속 볼륨에 둔다.
    export MISE_DATA_DIR="${MISE_DATA_DIR:-/root/.dsh/mise/data}"
    export MISE_CACHE_DIR="${MISE_CACHE_DIR:-/root/.dsh/mise/cache}"
    ;;
  *)
    export MISE_DATA_DIR="${MISE_DATA_DIR:-$HOME/.local/share/mise}"
    export MISE_CACHE_DIR="${MISE_CACHE_DIR:-$HOME/.cache/mise}"
    ;;
esac

need() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "$1 이 없습니다. L1(catalog/tools.toml)을 확인하세요." >&2
    exit 1
  }
}
need chezmoi
need mise

echo "context=$context"
echo "source=$source_dir"
echo "MISE_DATA_DIR=$MISE_DATA_DIR"

# ── dotfiles ──────────────────────────────────────────────────────────────
if [ "${DRY_RUN:-0}" = "1" ]; then
  echo "chezmoi apply --dry-run"
  chezmoi --source="$source_dir" apply --dry-run --verbose
else
  echo "chezmoi apply"
  chezmoi --source="$source_dir" apply --verbose
fi

# ── 도구 ──────────────────────────────────────────────────────────────────
if [ "${DRY_RUN:-0}" = "1" ]; then
  echo "mise install (건너뜀, dry-run)"
else
  echo "mise install"
  mise install
  echo "설치된 도구:"
  mise ls --current || true
fi

echo "done"
