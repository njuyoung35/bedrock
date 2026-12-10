#!/usr/bin/env bash
# 비 NixOS 호스트/컨테이너에 catalog/_packages.toml 의 패키지를 설치한다.
#
# 저장소 clone 없이도 동작한다:
#   curl -fsSL https://raw.githubusercontent.com/njuyoung35/bedrock/main/scripts/provision.sh | bash
#   curl -fsSL .../provision.sh | bash -s -- --apply
#
# 옵션:
#   --apply        실제 설치 (기본은 계획만 출력)
#   --all          dev 레이어까지 (기본은 base만)
#   --with-mise    mise + chezmoi 를 공식 설치 스크립트로 함께 설치
#   --layer NAME   base | dev | all
#
# 설계: OS 패키지 매니저 라우팅을 피하려고 Nix를 쓰지 않는다(무겁다). 대신 패키지
# 이름을 catalog/_packages.toml 에 배포판별로 미리 적어 둔다. 표에 없는 조합은
# "수동 확인"으로 보고하고 건너뛴다. 조용히 실패하지 않는다.

set -euo pipefail

RAW_BASE="${BEDROCK_RAW:-https://raw.githubusercontent.com/njuyoung35/bedrock/main}"
apply=no
layer="base"
with_mise=no

while [ $# -gt 0 ]; do
  case "$1" in
    --apply) apply=yes ;;
    --all) layer="all" ;;
    --layer) shift; layer="${1:-base}" ;;
    --with-mise) with_mise=yes ;;
    -h|--help) sed -n '2,18p' "${BASH_SOURCE[0]:-$0}" 2>/dev/null || true; exit 0 ;;
    *) echo "알 수 없는 옵션: $1" >&2; exit 2 ;;
  esac
  shift
done

say() { printf '%s\n' "$*"; }
warn() { printf '%s\n' "$*" >&2; }

# ── 패키지 목록 가져오기 ───────────────────────────────────────────────────
load_packages() {
  if [ -n "${BEDROCK_PACKAGES_FILE:-}" ] && [ -r "$BEDROCK_PACKAGES_FILE" ]; then
    cat "$BEDROCK_PACKAGES_FILE"; return
  fi
  local here
  here="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" 2>/dev/null && pwd || true)"
  if [ -n "$here" ] && [ -r "$here/../catalog/_packages.toml" ]; then
    cat "$here/../catalog/_packages.toml"; return
  fi
  if [ -r "${PWD}/catalog/_packages.toml" ]; then
    cat "${PWD}/catalog/_packages.toml"; return
  fi
  curl -fsSL "${RAW_BASE}/catalog/_packages.toml"
}

# TOML 부분집합 파서: [name] / key = "value" 만 처리한다.
# 출력: name<TAB>key<TAB>value
parse_toml() {
  awk '
    /^[[:space:]]*#/ { next }
    /^[[:space:]]*\[[^]]+\][[:space:]]*$/ {
      n = $0; sub(/^[[:space:]]*\[/, "", n); sub(/\][[:space:]]*$/, "", n);
      cur = n; next
    }
    /^[[:space:]]*[A-Za-z_]+[[:space:]]*=/ {
      line = $0; sub(/^[[:space:]]*/, "", line);
      k = line; sub(/[[:space:]]*=.*$/, "", k);
      v = line; sub(/^[^=]*=[[:space:]]*/, "", v);
      gsub(/^"|"[[:space:]]*$/, "", v);
      if (cur != "") print cur "\t" k "\t" v
    }
  '
}

# ── 패키지 매니저 감지 ─────────────────────────────────────────────────────
sudo_prefix=""
if [ "$(id -u)" != "0" ] && command -v sudo >/dev/null 2>&1; then
  sudo_prefix="sudo "
fi

pm=""
if command -v apt-get >/dev/null 2>&1; then pm="apt"
elif command -v pacman >/dev/null 2>&1; then pm="pacman"
elif command -v apk >/dev/null 2>&1; then pm="apk"
elif command -v dnf >/dev/null 2>&1; then pm="dnf"
elif command -v brew >/dev/null 2>&1; then pm="brew"
fi

say "host: $(uname -s) $(uname -m)"
say "package manager: ${pm:-없음}"
if [ -r /etc/os-release ]; then
  . /etc/os-release
  say "os: ${PRETTY_NAME:-unknown}"
fi
say "layer: $layer"
say

if [ -z "$pm" ]; then
  warn "지원하는 패키지 매니저를 찾지 못했습니다(apt/pacman/apk/dnf/brew)."
  warn "catalog/_packages.toml 의 목록을 보고 수동으로 설치하세요."
  exit 1
fi

# 패키지 매니저별 키 이름
case "$pm" in
  apt) key="apt" ;;
  pacman) key="pacman" ;;
  apk) key="apk" ;;
  dnf) key="dnf" ;;
  brew) key="brew" ;;
  *) key="" ;;
esac

# ── 목록 구성 ─────────────────────────────────────────────────────────────
table="$(load_packages | parse_toml)"

names=()
while IFS=$'\t' read -r name k v; do
  [ "$k" = "layer" ] && continue
  [ -n "$name" ] || continue
  names+=("$name")
done <<<"$table"
# 중복 제거 (순서 유지). bash 3.2(macOS)에는 mapfile이 없다.
if [ "${#names[@]}" -gt 0 ]; then
  deduped=()
  while IFS= read -r n; do
    [ -n "$n" ] && deduped+=("$n")
  done < <(printf '%s\n' "${names[@]}" | awk '!seen[$0]++')
  names=("${deduped[@]}")
fi

install_list=()
missing=()
notes=()
for n in "${names[@]}"; do
  l="$(printf '%s\n' "$table" | awk -F'\t' -v n="$n" '$1==n && $2=="layer"{print $3; exit}')"
  if [ "$layer" != "all" ] && [ "$l" != "$layer" ]; then continue; fi

  pkg="$(printf '%s\n' "$table" | awk -F'\t' -v n="$n" -v k="$key" '$1==n && $2==k{print $3; exit}')"
  note="$(printf '%s\n' "$table" | awk -F'\t' -v n="$n" '$1==n && $2=="note"{print $3; exit}')"
  if [ -n "$pkg" ]; then
    install_list+=("$pkg")
    [ -n "$note" ] && notes+=("$n: $note")
  else
    missing+=("$n")
  fi
done

if [ "${#install_list[@]}" -gt 0 ]; then
  say "설치 대상 (${#install_list[@]}): ${install_list[*]}"
else
  say "설치 대상: 없음"
fi
if [ "${#missing[@]}" -gt 0 ]; then
  say "표에 이름이 없어 건너뜀 (${#missing[@]}): ${missing[*]}"
fi
if [ "${#notes[@]}" -gt 0 ]; then
  say "참고:"
  for x in "${notes[@]}"; do say "  - $x"; done
fi
say

if [ "$apply" != "yes" ]; then
  say "계획만 출력했습니다. 실제 설치는 --apply 를 붙이세요."
  exit 0
fi

# ── 설치 ──────────────────────────────────────────────────────────────────
if [ "${#install_list[@]}" -gt 0 ]; then
  case "$pm" in
    apt)
      ${sudo_prefix}apt-get update -y
      ${sudo_prefix}DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "${install_list[@]}"
      ;;
    pacman)
      ${sudo_prefix}pacman -Sy --needed --noconfirm "${install_list[@]}"
      ;;
    apk)
      ${sudo_prefix}apk add --no-cache "${install_list[@]}"
      ;;
    dnf)
      ${sudo_prefix}dnf install -y "${install_list[@]}"
      ;;
    brew)
      brew install "${install_list[@]}"
      ;;
  esac
fi

# ── mise + chezmoi (선택) ─────────────────────────────────────────────────
if [ "$with_mise" = "yes" ]; then
  say
  say "mise / chezmoi 설치 (공식 설치 스크립트)"
  if ! command -v mise >/dev/null 2>&1; then
    say "  mise: https://mise.run | sh"
    curl -fsSL https://mise.run | sh
  else
    say "  mise: 이미 있음"
  fi
  if ! command -v chezmoi >/dev/null 2>&1; then
    say "  chezmoi: https://get.chezmoi.io"
    sh -c "$(curl -fsLS get.chezmoi.io)" -- -b "$HOME/.local/bin"
  else
    say "  chezmoi: 이미 있음"
  fi
  say "  PATH에 \$HOME/.local/bin 이 필요합니다."
fi

say
say "완료. 셸을 다시 열고 확인하세요: zsh --version && tree --version"
say "바이너리 이름이 다른 경우: alias fd=fdfind, alias bat=batcat (Debian)"
