#!/usr/bin/env bash
# 다양한 호스트에서 bedrock L1 baseline + L2 프로필을 준비한다.
#
# 설계: OS 패키지 매니저(apt/pacman/yay/brew)를 라우팅하지 않는다. OS별로 다른 일은
# **Nix 설치 단 한 가지**뿐이고, 그 다음은 전부 Nix가 처리한다.
#
#   1) Nix 확보 (OS별 유일한 분기)
#   2) catalog/tools.toml 의 L1 도구를 `nix profile install` 로 설치
#      → Debian/Arch/macOS 어디서든 같은 도구 집합, 같은 버전
#   3) scripts/user-env.sh (chezmoi dotfiles + mise 도구)
#
# 사용:
#   bash scripts/bootstrap-host.sh            # 계획만 출력
#   bash scripts/bootstrap-host.sh --apply    # 실제 실행
#
# 주의: sudo 없이 로그인 사용자로 실행한다. Nix 설치 단계만 sudo가 필요하다.

set -euo pipefail

repo="${BEDROCK_DIR:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)}"
mode="${1:-plan}"
apply=no
case "$mode" in
  --apply|apply) apply=yes ;;
  plan|--plan) apply=no ;;
  *)
    echo "usage: $0 [--apply]" >&2
    exit 2
    ;;
esac

say() { printf '%s\n' "$*"; }
run() {
  if [ "$apply" = "yes" ]; then
    "$@"
  else
    say "  [plan] $*"
  fi
}

if [ "$(id -u)" = "0" ] && [ -n "${SUDO_USER:-}" ]; then
  say "sudo로 실행하지 마세요. Nix 설치 단계만 별도로 sudo를 씁니다." >&2
  exit 1
fi

context="$(bash "$repo/scripts/host-context.sh" 2>/dev/null | sed -n 's/^context=//p' || true)"
say "context=${context:-unknown}"
say "repo=$repo"
say

# ── 1. Nix ────────────────────────────────────────────────────────────────
nix_flags=(--extra-experimental-features "nix-command flakes")

if command -v nix >/dev/null 2>&1; then
  say "[1/3] nix: $(nix --version | head -1)"
else
  say "[1/3] nix 없음 — OS별 설치는 이 한 단계뿐이다."
  if [ -r /etc/os-release ]; then
    . /etc/os-release
  fi
  case "${ID:-}${ID_LIKE:-}" in
    *debian*|*ubuntu*)
      say "  Debian/Ubuntu:  sudo apt-get update && sudo apt-get install -y nix-bin"
      ;;
    *arch*)
      say "  Arch:           sudo pacman -S --needed nix"
      ;;
    *)
      if [ "$(uname -s)" = "Darwin" ]; then
        say "  macOS:          brew install nix   (또는 https://nixos.org/download)"
      else
        say "  기타:           https://nixos.org/download 의 단일 사용자 설치"
      fi
      ;;
  esac
  say
  say "설치 후 다시 실행하세요. (이 단계만 sudo가 필요합니다)"
  exit 1
fi

# ── 2. L1 baseline (catalog) ──────────────────────────────────────────────
say "[2/3] L1 baseline 확인"
nix_attrs="$(
  nix "${nix_flags[@]}" eval --raw --impure --expr "
    let
      catalog = builtins.fromTOML (builtins.readFile "${repo}/catalog/tools.toml");
    in
    builtins.concatStringsSep \"\\n\" (map (t: t.nix) (builtins.attrValues catalog))
  " 2>/dev/null || true
)"
if [ -z "$nix_attrs" ]; then
  # nix가 없을 때를 위해 최소 폴백. catalog와 어긋나면 catalog가 우선이다.
  say "  catalog를 읽지 못했습니다. fallback 목록을 씁니다."
  nix_attrs="git neovim just tmux curl jq tree zsh chezmoi mise"
fi

if [ "$context" = "nixos-host" ]; then
  say "  NixOS: L1은 environment.systemPackages에 이미 있다 — 건너뛴다"
else
  # bash 3.2(macOS 기본)에는 mapfile이 없다.
  attrs=()
  while IFS= read -r a; do
    [ -n "$a" ] && attrs+=("$a")
  done <<<"$nix_attrs"
  install_args=()
  for a in "${attrs[@]}"; do
    [ -n "$a" ] || continue
    install_args+=("nixpkgs#${a}")
  done
  say "  대상: ${attrs[*]}"
  run nix "${nix_flags[@]}" profile install "${install_args[@]}"
fi

# ── 3. L2 프로필 ──────────────────────────────────────────────────────────
say "[3/3] L2 프로필 (chezmoi + mise)"
if [ "$apply" = "yes" ]; then
  # nix profile install 직후 PATH에 프로필이 없을 수 있다.
  export PATH="$HOME/.nix-profile/bin:/nix/var/nix/profiles/default/bin:$PATH"
fi
run bash "$repo/scripts/user-env.sh"

say
if [ "$apply" = "yes" ]; then
  say "완료. 새 셸에서 확인하세요: zsh --version && mise ls"
  say "로그인 셸을 zsh로 바꾸려면: chsh -s \"\$(command -v zsh)\""
else
  say "계획만 출력했습니다. 실제 실행은 --apply 를 붙이세요."
fi
