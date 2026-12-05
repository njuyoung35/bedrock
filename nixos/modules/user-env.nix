{
  pkgs,
  vars,
  ...
}:
let
  repo = "${vars.workspace.hostPath}/bedrock";
in
{
  # ── L2 사용자 프로필 적용 ────────────────────────────────────────────────
  # 재빌드(와 부팅) 때 dotfiles와 mise 도구를 한 번 적용한다. 실패해도 스위치나
  # 부팅을 막지 않는다 — 네트워크·GitHub 일시 장애로 시스템이 못 뜨는 편이 더
  # 나쁘다. 실패는 systemctl --failed와 journalctl로 보인다.
  #
  # 캐시: mise가 MISE_DATA_DIR에 설치본을, MISE_CACHE_DIR에 아카이브를 남기므로
  # 재실행은 사실상 no-op이다. 두 경로 모두 $HOME 아래(영속)다.
  systemd.services.bedrock-user-env = {
    description = "Apply bedrock L2 profile (chezmoi + mise) for ${vars.admin.name}";
    wantedBy = [ "multi-user.target" ];
    wants = [ "network-online.target" ];
    after = [
      "network-online.target"
      "nix-daemon.service"
      "sops-install-secrets.service"
    ];

    path = with pkgs; [
      bash
      coreutils
      gnused
      git
    ];

    serviceConfig = {
      Type = "oneshot";
      User = vars.admin.name;
      Group = "users";
      WorkingDirectory = repo;
      # 첫 실행은 도구 다운로드 때문에 수 분 걸릴 수 있다. 기본 90초로는 부족하다.
      TimeoutStartSec = "15min";
    };

    script = ''
      export PATH=/run/current-system/sw/bin:$PATH
      export BEDROCK_DIR=${repo}
      exec ${pkgs.bash}/bin/bash ${repo}/scripts/user-env.sh
    '';
  };
}
