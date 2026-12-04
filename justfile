# bedrock — NixOS 서버 부트스트랩 제어면.
# host 는 nixos/hosts/home-server/vars.nix 의 hostName 과 일치시킨다.
# TARGET 규칙:
#   bootstrap  <ip-or-host>     (root@ 를 레시피가 붙인다)
#   deploy     <user>@<host>    (예: root@home-server, njuyoung35@home-server)

host := "home-server"

default:
    @just --list

check:
    nix flake check

# vars.nix placeholder가 남아 있으면 bootstrap을 거부한다(디스크 삭제 사고 방지).
preflight:
    @! grep -qE 'REPLACE-ME|REPLACE-WITH-YOUR-PUBLIC-KEY|tailxxxxx' nixos/hosts/home-server/vars.nix || (echo "vars.nix에 placeholder가 남아 있습니다. 채운 뒤 다시 실행하세요."; exit 1)
    @grep -q 'rootPartition = "/dev/disk/by-partuuid/' nixos/hosts/home-server/vars.nix || (echo "rootPartition은 by-partuuid 파티션이어야 합니다(전체 디스크 금지)."; exit 1)
    @grep -q 'espPartition = "/dev/disk/by-partuuid/' nixos/hosts/home-server/vars.nix || (echo "espPartition은 by-partuuid 파티션이어야 합니다."; exit 1)
    @grep -q 'swapPartition = "/dev/disk/by-partuuid/' nixos/hosts/home-server/vars.nix || (echo "swapPartition은 by-partuuid 파티션이어야 합니다."; exit 1)
    @echo "preflight OK"

bootstrap target: preflight
    nix run github:nix-community/nixos-anywhere -- --flake .#{{host}} root@{{target}}

deploy target:
    nixos-rebuild switch --flake .#{{host}} --target-host {{target}} --use-remote-sudo

secrets-edit:
    sops secrets/home-server.yaml
