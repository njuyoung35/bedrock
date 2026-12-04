{
  lib,
  pkgs,
  vars,
  ...
}:
let
  # [SSoT] catalog/tools.toml 을 그대로 소비한다. 모듈에 패키지 이름을 다시 쓰지 않는다.
  # 순수 평가(pure eval)에서도 읽히도록 flake 소스에 포함(커밋)된 파일이어야 한다.
  catalog = builtins.fromTOML (builtins.readFile ../../catalog/tools.toml);

  catalogPackages = lib.mapAttrsToList (_name: tool: pkgs.${tool.nix}) (
    lib.filterAttrs (_name: tool: tool ? nix) catalog
  );
in
{
  # ── Nix ──────────────────────────────────────────────────────────────────
  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    trusted-users = [
      "root"
      "@wheel"
    ];
    auto-optimise-store = true;
  };

  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };

  # ── 패키지: catalog 로부터 파생 ──────────────────────────────────────────
  environment.systemPackages = catalogPackages;

  # ── 로케일/시간 ─────────────────────────────────────────────────────────
  time.timeZone = vars.timeZone;
  i18n.defaultLocale = vars.locale;
  console.keyMap = "us";

  # ── 부트로더 ────────────────────────────────────────────────────────────
  boot.loader.systemd-boot.enable = true;
  boot.loader.systemd-boot.configurationLimit = 10;
  boot.loader.efi.canTouchEfiVariables = true;

  # ── 호스트 신원 ─────────────────────────────────────────────────────────
  networking.hostName = vars.hostName;
  networking.useDHCP = lib.mkDefault true;

  # ── SSH: 키 기반만, root는 비밀번호 금지 ────────────────────────────────
  services.openssh = {
    enable = true;
    openFirewall = true;

    # sops-nix가 이 호스트 키에서 age 키를 유도한다. ed25519만 선언해 경로를 고정.
    hostKeys = [
      {
        path = "/etc/ssh/ssh_host_ed25519_key";
        type = "ed25519";
      }
    ];

    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "prohibit-password";
      X11Forwarding = false;
    };
  };

  # ── 관리자 ──────────────────────────────────────────────────────────────
  users.users.${vars.admin.name} = {
    isNormalUser = true;
    extraGroups = [ "wheel" ];
    openssh.authorizedKeys.keys = vars.admin.sshKeys;
  };

  # nixos-anywhere / 원격 재배포가 root 키로 이어질 수 있게 같은 키를 둔다.
  users.users.root.openssh.authorizedKeys.keys = vars.admin.sshKeys;

  # 배포 자동화(`just deploy`)를 위해 wheel은 비밀번호 없이 sudo.
  # 키가 유출되면 root와 동등하므로 SSH 키 관리가 곧 서버 권한 관리다.
  security.sudo.wheelNeedsPassword = false;
}
