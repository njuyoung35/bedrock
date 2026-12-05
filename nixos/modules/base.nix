{
  lib,
  pkgs,
  vars,
  ...
}:
let
  # [SSoT] catalog/tools.toml 을 그대로 소비한다. 모듈에 패키지 이름을 다시 쓰지 않는다.
  # 이 파일은 L1(호스트 baseline)만 담는다. 개발 도구는 L2(mise)에 있다.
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

  # ── 셸: zsh ─────────────────────────────────────────────────────────────
  # 셸 자체는 L1(OS)이다. 설정(~/.zshrc, 플러그인, 도구)은 L2(chezmoi + mise)다.
  # /etc/zshrc만 시스템이 제공하고 사용자 홈 파일은 건드리지 않는다.
  programs.zsh = {
    enable = true;
    enableCompletion = true;
  };

  # ── 로케일/시간 ─────────────────────────────────────────────────────────
  time.timeZone = vars.timeZone;
  i18n.defaultLocale = vars.locale;
  console.keyMap = "us";

  # ── 부트로더: 100M ESP를 아끼기 위해 GRUB + ext4 /boot ─────────────────
  # ESP(p3)는 포맷하지 않고 /boot/efi로만 마운트한다. GRUB EFI 바이너리만 ESP에
  # 쓰고, 커널/initrd는 ext4 루트의 /boot에 둔다. Secure Boot는 반드시 꺼야 한다.
  boot.loader = {
    efi.canTouchEfiVariables = true;
    efi.efiSysMountPoint = "/boot/efi";
    timeout = 5;
    grub = {
      enable = true;
      device = "nodev";
      efiSupport = true;
      efiInstallAsRemovable = false;
      configurationLimit = 10;
    };
  };

  # ── 호스트 신원/네트워크 ────────────────────────────────────────────────
  # 이 노트북은 Wi-Fi만 쓴다. NetworkManager가 DHCP/DNS를 담당한다.
  networking = {
    hostName = vars.hostName;
    networkmanager.enable = true;
    useDHCP = false;
  };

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
    shell = pkgs.zsh;
  };

  # 원격 재배포(`just deploy`)와 복구 경로를 root 키로 연결하기 위해 같은 키를 둔다.
  users.users.root.openssh.authorizedKeys.keys = vars.admin.sshKeys;

  # 배포 자동화(`just deploy`)를 위해 wheel은 비밀번호 없이 sudo.
  # 키가 유출되면 root와 동등하므로 SSH 키 관리가 곧 서버 권한 관리다.
  security.sudo.wheelNeedsPassword = false;
}
