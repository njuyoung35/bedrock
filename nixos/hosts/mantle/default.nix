{
  lib,
  vars,
  ...
}:
let
  placeholders =
    lib.optional (lib.hasInfix "REPLACE" vars.disk.rootPartition) "disk.rootPartition"
    ++ lib.optional (lib.hasInfix "REPLACE" vars.disk.espPartition) "disk.espPartition"
    ++ lib.optional (lib.hasInfix "REPLACE" vars.disk.swapPartition) "disk.swapPartition"
    ++ lib.optionals (lib.any (key: lib.hasInfix "REPLACE" key) vars.admin.sshKeys) [
      "admin.sshKeys"
    ]
    ++ lib.optional (lib.hasInfix "tailxxxxx" vars.tailnetDomain) "tailnetDomain";
in
{
  imports = [
    ./hardware.nix
    ./disko.nix

    ../../modules/base.nix
    ../../modules/networking.nix
    ../../modules/sops.nix
    ../../modules/power.nix
    ../../modules/remote-dev.nix
    ../../modules/apply-gateway.nix
    ../../modules/user-env.nix
    ../../modules/containers/dsh.nix
  ];

  # 새로 설치한 NixOS 릴리스에 맞춰 한 번 정하고, 업그레이드해도 바꾸지 않는다.
  system.stateVersion = "26.11";

  # p6: Debian이 쓰던 swap을 포맷하지 않고 그대로 재사용한다.
  swapDevices = [ { device = vars.disk.swapPartition; } ];

  # 하드 실패는 아니지만, eval/빌드 때마다 눈에 띄게 경고한다.
  warnings = lib.optional (placeholders != [ ]) (
    "vars.nix placeholder가 남아 있습니다: ${lib.concatStringsSep ", " placeholders}"
  );
}
