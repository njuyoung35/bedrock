#!/usr/bin/env bash
# bedrock — 실행 컨텍스트 식별자.
#
# 지금 이 저장소가 "어디서" 실행되고 있는지 출력한다. AGENTS.md와 사람이
# 어떤 문서를 읽고 무엇을 할 수 있는지 판단하는 단일 진입점이다.
# 출력은 key=value 한 줄씩이고, 키 이름은 안정적으로 유지한다.
#
# 사용: bash scripts/host-context.sh
#
# 컨텍스트 3종:
#   dsh-container  dsh 컨테이너. 저장소 편집/커밋은 자유, 시스템 적용은 불가.
#   nixos-host     mantle NixOS 호스트. root. 빌드·적용·검증을 여기서 한다.
#   workstation    그 외(개발 머신). 원격 배포만 가능.

set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
# 마커는 저장소 밖 workspace 루트에 있다(git 추적 대상이 아니다).
marker="$(dirname -- "$repo_root")/.host-context"

emit() { printf '%s=%s\n' "$1" "$2"; }

# ── 1. 어디서 실행 중인가 ──────────────────────────────────────────────────
if [ -e /.dockerenv ] || [ -e /run/.containerenv ]; then
  context="dsh-container"
elif [ -e /etc/NIXOS ]; then
  context="nixos-host"
else
  context="workstation"
fi

# ── 2. 이 저장소가 붙은 호스트 (마커) ─────────────────────────────────────
# 컨테이너는 호스트 정보를 직접 볼 수 없다. 호스트가 남긴 마커가 유일한 단서다.
marker_host="unknown"
marker_fingerprint="unknown"
tailnet="unknown"
container_workspace="unknown"

if [ -r "$marker" ]; then
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      '' | '#'*) continue ;;
    esac
    key="${line%%=*}"
    value="${line#*=}"
    case "$key" in
      host_name) marker_host="$value" ;;
      host_fingerprint) marker_fingerprint="$value" ;;
      tailnet) tailnet="$value" ;;
      container_workspace) container_workspace="$value" ;;
    esac
  done <"$marker"
fi

# ── 3. 호스트 위라면 실시간 값이 마커보다 정확하다 ────────────────────────
host_name="$marker_host"
host_fingerprint="$marker_fingerprint"
host_source="marker"

if [ "$context" = "nixos-host" ]; then
  host_name="$(hostname)"
  host_fingerprint="$(sha256sum /etc/machine-id 2>/dev/null | cut -c1-12 || true)"
  host_source="live"
fi

if [ "$host_name" = "unknown" ]; then
  host_match="unknown"
elif [ "$context" = "nixos-host" ] && [ "$marker_host" != "unknown" ] && [ "$marker_host" != "$host_name" ]; then
  # 공유 workspace가 다른 호스트에서 온 경우. 재빌드/배포 대상을 착각하지 않게 한다.
  host_match="no"
else
  host_match="yes"
fi

# ── 4. 이 컨텍스트에서 할 수 있는 일 ──────────────────────────────────────
has() { command -v "$1" >/dev/null 2>&1 && echo yes || echo no; }

case "$context" in
  dsh-container)
    can_rebuild="no (host-only)"
    guide="docs/contexts/container.md"
    ;;
  nixos-host)
    can_rebuild="yes (local)"
    guide="docs/contexts/host.md"
    ;;
  *)
    can_rebuild="no (remote only)"
    guide="docs/contexts/workstation.md"
    ;;
esac

emit context "$context"
emit host_name "$host_name"
emit host_fingerprint "$host_fingerprint"
emit host_source "$host_source"
emit host_match "$host_match"
emit tailnet "$tailnet"
emit repo_root "$repo_root"
if [ "$container_workspace" = "unknown" ]; then
  emit workspace_root "$(dirname -- "$repo_root")"
else
  emit workspace_root "$container_workspace"
fi
emit git_head "$(git -C "$repo_root" rev-parse --short HEAD 2>/dev/null || echo unknown)"
emit git_dirty "$(git -C "$repo_root" status --porcelain 2>/dev/null | head -1 | grep -q . && echo yes || echo no)"
emit can_nix "$(has nix)"
emit can_docker "$(has docker)"
emit can_just "$(has just)"
emit can_ssh "$(has ssh)"
emit can_rebuild "$can_rebuild"
emit guide "$guide"
