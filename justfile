# bedrock — NixOS 서버 부트스트랩 제어면.
# host 는 nixos/hosts/mantle/vars.nix 의 hostName 과 일치시킨다.
# TARGET 규칙:
#   bootstrap  <ip-or-host>     (root@ 를 레시피가 붙인다)
#   deploy     <user>@<host>    (예: root@mantle, njuyoung35@mantle)
# 시크릿 레시피는 mantle에서 root(또는 sudo just ...)로 실행한다.

host := "mantle"
sops := "nix --extra-experimental-features 'nix-command flakes' shell nixpkgs#sops -c sops"
admin_age_key := "/root/.config/sops/age/keys.txt"

default:
    @just --list

check:
    nix flake check

# vars.nix placeholder가 남아 있으면 bootstrap을 거부한다(디스크 삭제 사고 방지).
preflight:
    @! grep -qE 'REPLACE-ME|REPLACE-WITH-YOUR-PUBLIC-KEY|tailxxxxx' nixos/hosts/mantle/vars.nix || (echo "vars.nix에 placeholder가 남아 있습니다. 채운 뒤 다시 실행하세요."; exit 1)
    @grep -q 'rootPartition = "/dev/disk/by-partuuid/' nixos/hosts/mantle/vars.nix || (echo "rootPartition은 by-partuuid 파티션이어야 합니다(전체 디스크 금지)."; exit 1)
    @grep -q 'espPartition = "/dev/disk/by-partuuid/' nixos/hosts/mantle/vars.nix || (echo "espPartition은 by-partuuid 파티션이어야 합니다."; exit 1)
    @grep -q 'swapPartition = "/dev/disk/by-partuuid/' nixos/hosts/mantle/vars.nix || (echo "swapPartition은 by-partuuid 파티션이어야 합니다."; exit 1)
    @echo "preflight OK"

# nixos-anywhere 경로는 이 호스트에서 비활성화한다.
# 공유 디스크의 p5가 partition이라 disko destroy가 wipefs를 건너뛰고 기존 ext4 위에
# 설치하는 사고가 확인됐다. USB NixOS ISO로 README 3.4의 수동 설치를 사용한다.
bootstrap target:
    @echo "이 호스트는 nixos-anywhere 대신 USB NixOS ISO 수동 설치를 사용하세요 (README 3.4)."; exit 1

deploy target:
    nixos-rebuild switch --flake .#{{host}} --target-host {{target}} --use-remote-sudo

# ── 시크릿(mantle.yaml) ──────────────────────────────────────────────────────
# mantle에서 root(또는 sudo just ...)로 실행한다.
# sops 편집기는 저장할 때 자동으로 재암호화한다.
secrets-edit:
    sudo env EDITOR=nvim SOPS_AGE_KEY_FILE={{admin_age_key}} {{sops}} secrets/mantle.yaml

# 암호문 여부 → 실제 복호화 → flake 평가 → 공백 검사
secrets-check:
    @grep -q '^sops:' secrets/mantle.yaml
    sudo env SOPS_AGE_KEY_FILE={{admin_age_key}} {{sops}} --decrypt secrets/mantle.yaml >/dev/null
    nix flake check
    git diff --check

secrets-commit msg="chore: update mantle secrets":
    git add secrets/mantle.yaml
    git -c user.name="njuyoung35" -c user.email="njuyoung35@gmail.com" commit -m "{{msg}}"

secrets-deploy:
    sudo nixos-rebuild switch --flake .#{{host}}

secrets-verify:
    sudo systemctl is-active sops-install-secrets
    sudo systemctl --failed --no-legend
    sudo test -s /run/secrets/dsh_env && echo "dsh_env OK"
    sudo test -s /run/secrets/tailscale_authkey && echo "tailscale_authkey OK"
    sudo test -s /run/secrets/singbox_config && echo "singbox_config OK"
    sudo systemctl is-active docker-dsh
    sudo docker ps
    curl -s -o /dev/null -w 'dsh:%{http_code}\n' http://127.0.0.1:3080/

# 수정 후 한 번에: check → commit → deploy → verify
secrets-apply msg="chore: update mantle secrets":
    just secrets-check
    just secrets-commit "{{msg}}"
    just secrets-deploy
    just secrets-verify
