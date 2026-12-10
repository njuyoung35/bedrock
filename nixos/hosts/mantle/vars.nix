# [SSoT] mantle의 물리/네트워크/서비스 메타데이터.
#
# 여기 값만 채우면 disko, SSH, Tailscale, Tailscale Serve, dsh 컨테이너가 같은 값을
# 파생해서 따라온다. IP·포트·도메인·디스크 경로를 다른 파일에 다시 적지 않는다.
#
# 이 호스트는 LG Gram 15ZD990(i5-8265U)에 Windows/데이터와 디스크를 공유한다.
# - sda (238.5G SATA): Windows. 절대 건드리지 않는다.
# - nvme0n1: Windows/data와 Debian이 섞여 있다.
#   p1/p2: 건드리지 않음
#   p3: 기존 100M ESP. 포맷하지 않고 /boot/efi로 그대로 마운트
#   p4: NTFS 데이터(D/E). 건드리지 않음
#   p5: Debian 루트. 이 파티션만 포맷
#   p6: 기존 swap. 포맷하지 않고 재사용
#
# 커밋해도 되는 것: 호스트 이름, Tailnet 도메인, SSH *공개*키, 포트, PARTUUID.
# 절대 커밋하면 안 되는 것: SSH 개인키, Tailscale auth key, API 토큰, Wi-Fi PSK.
# 시크릿은 secrets/mantle.yaml(sops 암호화)에만 둔다.
let
  hostName = "mantle";

  # `tailscale status --json | jq -r .MagicDNSSuffix`
  tailnetDomain = "crayfish-heptatonic.ts.net";

  # 서버의 현재 관리자 계정. 새 NixOS에서도 같은 이름을 쓴다.
  adminName = "njuyoung35";
in
{
  inherit hostName tailnetDomain;

  timeZone = "Asia/Seoul";
  locale = "en_US.UTF-8";

  # 같은 workspace를 호스트와 dsh에서 각각 이 경로로 본다.
  # bedrock 체크아웃은 hostPath/bedrock, containerPath/bedrock에 해당한다.
  workspace = {
    hostPath = "/var/lib/dsh/workspace";
    containerPath = "/workspace";
  };

  admin = {
    name = adminName;

    # 현재 Debian의 ~/.ssh/authorized_keys에 있는 ed25519 공개키.
    # 새 시스템의 admin/root authorizedKeys로 들어간다.
    sshKeys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHJt8/P6JETr4evJrbGXxAtMzsBeMWhMajpUjdjHktjq njuyoung35@gmail.com"
    ];
  };

  disk = {
    # nvme0n1 공유 디스크. PARTUUID는 p5를 포맷해도 바뀌지 않는다.
    rootPartition = "/dev/disk/by-partuuid/23bae573-7483-42a6-805d-e24d81398db9"; # nvme0n1p5
    espPartition = "/dev/disk/by-partuuid/6bf1e0d9-08a0-4b28-ae10-1e69f90c63f8"; # nvme0n1p3
    swapPartition = "/dev/disk/by-partuuid/e5844681-8d26-4a33-a402-d4d74b46992f"; # nvme0n1p6
  };

  # 이 노트북은 화면을 보지 않는 서버로 쓴다. nixos/modules/power.nix가 소비한다.
  console = {
    # 부팅 직후 패널 백라이트를 이 비율(%)로 낮춘다. 0이면 건드리지 않는다.
    backlightPercent = 20;
    # 입력이 없을 때 커널이 VT를 비우는 시간(초). 아무 키나 누르면 즉시 복귀.
    # 0이면 블랭킹하지 않는다.
    blankSeconds = 300;
    # 뚜껑을 닫아도 정지/최대절전하지 않는다(서버로 계속 동작).
    ignoreLidSwitch = true;
  };

  # dsh 컨테이너 → 호스트 재빌드 요청 통로(강제 명령 SSH).
  # 컨테이너는 이 키로 "커밋 확인 → just check → nixos-rebuild switch" 한 가지 일만
  # 시킬 수 있다. 임의 셸은 열리지 않는다.
  applyGateway = {
    user = "bedrock-apply";
    keyDir = "/var/lib/dsh/keys";
    # 컨테이너에서 호스트로 붙는 주소. docker bridge gateway를 쓰므로 tailnet ACL과
    # 무관하고, tailnet에 이 서비스를 노출하지 않는다.
    host = "172.17.0.1";
    port = 22;
  };

  # 서비스 포트/서브도메인 맵. 여기에 항목을 추가하면
  #   - Tailscale Serve 가 https://<subdomain>.<tailnetDomain> → 127.0.0.1:<port> 를 광고
  #   - publishFromDsh = true 면 dsh 컨테이너가 같은 포트를 호스트 루프백으로 게시
  # 한다. 리버스 프록시 계층은 두지 않는다(2026-12-05에 Caddy 제거).
  services = {
    dsh = {
      port = 3080;
      # Tailscale Services 이름은 svc:<subdomain> 규칙을 따른다 (docs/hosts/mantle.md).
      subdomain = "dsh";
    };

    # dsh 컨테이너 안에서 직접 도는 서비스.
    # publishFromDsh = true 면 dsh 컨테이너가 호스트 루프백(127.0.0.1:<port>)으로
    # 포트를 내보내고, Tailscale Serve 가 https://qs.<tailnetDomain> → 127.0.0.1:18081 로
    # 넘긴다.
    #
    # 주의: 컨테이너 안 프로세스는 반드시 0.0.0.0:18081 에 바인딩해야 한다.
    # 127.0.0.1 에만 바인딩하면 docker 포트 게시로도 호스트에서 도달할 수 없다.
    qs = {
      port = 18081;
      subdomain = "qs";
      publishFromDsh = true;
    };
  };
}
