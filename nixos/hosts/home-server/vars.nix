# [SSoT] home-server의 물리/네트워크/서비스 메타데이터.
#
# 여기 값만 채우면 disko, SSH, Tailscale, Caddy, dsh 컨테이너가 같은 값을
# 파생해서 따라온다. IP·포트·도메인·디스크 경로를 다른 파일에 다시 적지 않는다.
#
# 커밋해도 되는 것: 호스트 이름, Tailnet 도메인, SSH *공개*키, 포트.
# 절대 커밋하면 안 되는 것: SSH 개인키, Tailscale auth key, API 토큰, sing-box 설정.
# 시크릿은 secrets/home-server.yaml(sops 암호화)에만 둔다.
let
  hostName = "home-server";

  # `tailscale status --json | jq -r .MagicDNSSuffix`
  tailnetDomain = "tailxxxxx.ts.net";

  adminName = "mjuyoung35";
in
{
  inherit hostName tailnetDomain;

  timeZone = "Asia/Seoul";
  locale = "en_US.UTF-8";

  admin = {
    name = adminName;

    # `cat ~/.ssh/id_ed25519.pub` 결과. 이 값을 채우지 않으면 설치 후 SSH가
    # 잠기므로 bootstrap 전에 반드시 실제 공개키로 교체한다.
    sshKeys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAI... REPLACE-WITH-YOUR-PUBLIC-KEY"
    ];
  };

  disk = {
    # `ls -l /dev/disk/by-id/ | grep -E 'nvme|ata'`
    # by-id 경로를 쓰는 이유: 재부팅/디스크 추가에도 커널 이름(nvme0n1)이 바뀌지 않는다.
    device = "/dev/disk/by-id/REPLACE-ME";
  };

  # 서비스 포트/서브도메인 맵. 여기에 항목을 추가하면
  #   - Caddy 가 http://<subdomain>.<tailnetDomain> → 127.0.0.1:<port> 가상호스트를 자동 생성
  #   - 해당 서비스의 컨테이너 모듈이 같은 port 를 참조
  # 한다. 지금은 dsh 하나.
  services = {
    dsh = {
      port = 3080;
      # Tailscale Services 이름은 svc:<subdomain> 규칙을 따른다 (README 참고).
      subdomain = "dsh";
    };
  };
}
