# bedrock — 저장소 유지보수와 mantle 운영 진입점.
# host 는 nixos/hosts/mantle/vars.nix 의 hostName 과 일치시킨다.
# TARGET 규칙:
#   deploy     <user>@<host>    (예: root@mantle, njuyoung35@mantle)
# 시크릿 레시피는 mantle root에서 실행한다(root가 아니면 `sudo just ...`).

host := "mantle"
repo := justfile_directory()
flake := repo + "#" + host
sops := "nix --extra-experimental-features 'nix-command flakes' shell nixpkgs#sops -c sops"
admin_age_key := "/root/.config/sops/age/keys.txt"

default:
    @just --list

check:
    nix flake check "{{repo}}"

# 다음 릴리스 버전과 push 대상을 확인한다(VERSION·태그 변경 없음).
release-plan:
    bash "{{repo}}/scripts/release.sh" --plan

# check → VERSION 갱신 커밋 → main/tag push. 마지막에 확인을 묻는다.
release: check
    bash "{{repo}}/scripts/release.sh"

# 확인 없이 릴리스한다(자동화용).
release-yes: check
    bash "{{repo}}/scripts/release.sh" --yes

# 실행 컨텍스트(컨테이너/호스트/워크스테이션)와 읽어야 할 가이드를 출력한다.
# 컨테이너에는 just가 없으므로 어디서든 `bash scripts/host-context.sh`를 쓸 수 있다.
context:
    @bash "{{repo}}/scripts/host-context.sh"

# L2 사용자 프로필 적용: dotfiles(chezmoi) + 도구(mise). 호스트/컨테이너 공용.
user-env:
    bash "{{repo}}/scripts/user-env.sh"

# 단일 Linux 패키지 설치기를 로컬 산출물로 굽는다(호스트에 적용하지 않음).
build-installer:
    python3 "{{repo}}/scripts/bake.py"

# Fake apt와 임시 홈으로 계획·대화형·적용을 시험한다.
test-installer:
    python3 "{{repo}}/tests/test_installer.py"

# L1/L2 인벤토리, mise 목록, 패키지 캐시, 생성 alias의 일치를 검증한다.
check-catalog:
    python3 "{{repo}}/scripts/catalog.py" check

# 캐시 편집기의 줄 보존·검증 동작을 시험한다.
test-catalog:
    python3 "{{repo}}/tests/test_catalog.py"

# tools.toml의 aliases에서 공용 alias 파일을 다시 굽는다.
render-aliases:
    python3 "{{repo}}/scripts/render_aliases.py"

# Chezmoi 소스에서 정적 설정을 대상 홈으로 복사한다(예: just seed-home /root dot_config/nvim).
seed-home target path:
    python3 "{{repo}}/scripts/seed_home.py" --target "{{target}}" --path "{{path}}"

# Chezmoi 시드 변환기를 시험한다.
test-seed:
    python3 "{{repo}}/tests/test_seed_home.py"

# 비 NixOS 호스트/컨테이너 패키지 계획을 출력한다(catalog/_packages.toml).
provision:
    bash "{{repo}}/scripts/provision.sh"

# 실제 설치 (base 레이어).
provision-apply:
    bash "{{repo}}/scripts/provision.sh" --apply

# base + dev + mise/chezmoi 까지. 컨테이너 프로비저닝용.
provision-apply-all:
    bash "{{repo}}/scripts/provision.sh" --apply --all --with-mise

# 호스트 전용 작업. dsh에서는 편집하고, NixOS 적용은 mantle에서 실행한다.
[private]
host-ready:
    #!/usr/bin/env bash
    set -euo pipefail
    if [[ ! -e /etc/NIXOS || "$(hostname)" != "{{host}}" ]]; then
        echo "이 명령은 mantle NixOS 호스트에서 실행하세요. dsh에서는 저장소를 편집하고 호스트에서 sudo just rebuild로 적용합니다." >&2
        exit 1
    fi
    if [[ "$(id -u)" != 0 ]]; then
        echo "호스트에서 sudo just로 실행하세요." >&2
        exit 1
    fi
    mount_options="$(findmnt --noheadings --output OPTIONS --target "{{repo}}")"
    case ",${mount_options}," in
        *,ro,*|*,emergency_ro,*)
            echo "저장소 파일시스템이 읽기 전용입니다. 디스크/파일시스템을 복구한 뒤 다시 실행하세요." >&2
            exit 1
            ;;
    esac

# 현재 체크아웃의 flake로 호스트를 재빌드한다. /root/bedrock에 의존하지 않는다.
rebuild: host-ready
    nixos-rebuild switch --flake "{{flake}}"

# 기존 체크아웃을 이미 공유 중인 workspace로 이동한다. 이전 위치는 호환 심볼릭 링크.
workspace-migrate: host-ready
    #!/usr/bin/env bash
    set -euo pipefail
    source_dir="$(readlink -f -- "{{repo}}")"
    destination="$(nix eval --raw "{{repo}}#nixosConfigurations.{{host}}.config.environment.variables.BEDROCK_DIR")"
    if [[ "${source_dir}" == "${destination}" ]]; then
        echo "이미 공유 workspace에 있습니다: ${destination}"
        exit 0
    fi
    if [[ -e "${destination}" || -L "${destination}" ]]; then
        echo "대상이 이미 존재해 이동하지 않습니다: ${destination}" >&2
        exit 1
    fi
    mkdir -p -- "$(dirname -- "${destination}")"
    if [[ "$(stat -c %d -- "${source_dir}")" != "$(stat -c %d -- "$(dirname -- "${destination}")")" ]]; then
        echo "원본과 workspace가 다른 파일시스템입니다. 별도 복사/검증이 필요합니다." >&2
        exit 1
    fi
    mv -T -- "${source_dir}" "${destination}"
    if ! ln -s -- "${destination}" "${source_dir}"; then
        mv -T -- "${destination}" "${source_dir}"
        exit 1
    fi
    echo "호스트: ${destination}"
    echo "이전 경로: ${source_dir} → ${destination}"
    echo "호스트에서 cd \"${destination}\" 후 sudo just rebuild를 실행하세요."

# vars.nix placeholder/PARTUUID 형식을 검사한다(설치 전 실수 방지).
preflight:
    @! grep -qE 'REPLACE-ME|REPLACE-WITH-YOUR-PUBLIC-KEY|tailxxxxx' nixos/hosts/mantle/vars.nix || (echo "vars.nix에 placeholder가 남아 있습니다. 채운 뒤 다시 실행하세요."; exit 1)
    @grep -q 'rootPartition = "/dev/disk/by-partuuid/' nixos/hosts/mantle/vars.nix || (echo "rootPartition은 by-partuuid 파티션이어야 합니다(전체 디스크 금지)."; exit 1)
    @grep -q 'espPartition = "/dev/disk/by-partuuid/' nixos/hosts/mantle/vars.nix || (echo "espPartition은 by-partuuid 파티션이어야 합니다."; exit 1)
    @grep -q 'swapPartition = "/dev/disk/by-partuuid/' nixos/hosts/mantle/vars.nix || (echo "swapPartition은 by-partuuid 파티션이어야 합니다."; exit 1)
    @echo "preflight OK"

deploy target:
    nixos-rebuild switch --flake "{{flake}}" --target-host "{{target}}" --use-remote-sudo

# ── 시크릿(mantle.yaml) ──────────────────────────────────────────────────────
# mantle root에서 실행한다. sops 편집기는 저장할 때 자동으로 재암호화한다.
# sops CLI는 nix shell로 실행하므로 시스템에 sops가 없어도 된다.
secrets-edit: host-ready
    env EDITOR=nvim SOPS_AGE_KEY_FILE={{admin_age_key}} {{sops}} secrets/mantle.yaml

# 암호문 여부 → 실제 복호화 → flake 평가 → 공백 검사
secrets-check: host-ready
    @grep -q '^sops:' secrets/mantle.yaml
    env SOPS_AGE_KEY_FILE={{admin_age_key}} {{sops}} --decrypt secrets/mantle.yaml >/dev/null
    nix flake check "{{repo}}"
    git diff --check

secrets-commit msg="chore: update mantle secrets":
    git add secrets/mantle.yaml
    git -c user.name="njuyoung35" -c user.email="njuyoung35@gmail.com" commit -m "{{msg}}"

secrets-deploy: rebuild

secrets-verify: host-ready
    systemctl is-active sops-install-secrets
    systemctl --failed --no-legend
    test -s /run/secrets/dsh_env && echo "dsh_env OK"
    test -s /run/secrets/tailscale_authkey && echo "tailscale_authkey OK"
    test -s /run/secrets/singbox_config && echo "singbox_config OK"
    systemctl is-active docker-dsh
    docker ps
    bash "{{repo}}/scripts/dsh-wait.sh"

# dsh 컨테이너가 HTTP를 받을 준비가 될 때까지 기다린다.
dsh-wait:
    bash "{{repo}}/scripts/dsh-wait.sh"

# 수정 후 한 번에: check → commit → deploy → verify
secrets-apply msg="chore: update mantle secrets":
    just secrets-check
    just secrets-commit "{{msg}}"
    just secrets-deploy
    just secrets-verify
