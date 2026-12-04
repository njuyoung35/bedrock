# bedrock — NixOS 서버 부트스트랩 제어면.
# host 는 nixos/hosts/mantle/vars.nix 의 hostName 과 일치시킨다.
# TARGET 규칙:
#   bootstrap  <ip-or-host>     (root@ 를 레시피가 붙인다)
#   deploy     <user>@<host>    (예: root@mantle, njuyoung35@mantle)

host := "mantle"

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

# mantle(호스트 키가 있는 곳)에서 실행한다. sops는 nix shell nixpkgs#sops로.
secrets-edit:
    SOPS_AGE_SSH_PRIVATE_KEY_FILE=/etc/ssh/ssh_host_ed25519_key sops secrets/mantle.yaml
