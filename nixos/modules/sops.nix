{
  lib,
  ...
}:
let
  # 실제 시크릿(암호화)은 커밋 대상이다. 아직 없을 때는 예시 파일로 평가만 통과시키고,
  # 파일이 생기면 해시 검증과 sops 메타데이터 assertion을 켠다.
  # (예시 파일은 절대 복호화 대상이 아니다.)
  encryptedSecrets = ../../secrets/mantle.yaml;
  exampleSecrets = ../../secrets/mantle.example.yaml;
  hasEncryptedSecrets = builtins.pathExists encryptedSecrets;
in
{
  assertions = [
    {
      assertion = !hasEncryptedSecrets || lib.hasInfix "sops:" (builtins.readFile encryptedSecrets);
      message = ''
        secrets/mantle.yaml 이 존재하지만 sops 메타데이터가 없습니다.
        `sops --encrypt --in-place secrets/mantle.yaml` 로 암호화한 뒤 커밋하세요.
      '';
    }
  ];

  sops = {
    defaultSopsFile = if hasEncryptedSecrets then encryptedSecrets else exampleSecrets;
    defaultSopsFormat = "yaml";

    # 파일이 없을 때는 해시할 대상이 없으므로 끈다. 파일이 생기면 자동으로 켜진다.
    validateSopsFiles = hasEncryptedSecrets;

    # activation script 대신 sysinit systemd unit으로 설치한다.
    # 첫 부팅에 시크릿이 아직 없을 때(sops 파일이 example로 fallback) activation 전체가
    # 실패해 부팅이 막히는 것을 피하고, 실패한 unit만 degraded 상태로 남긴다.
    useSystemdActivation = true;

    # 호스트 SSH Ed25519 키에서 age 수신자/복호화 키를 유도한다.
    # 수동 age 키 복사 없이 호스트 키와 시크릿을 연결하는 기본 경로.
    age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];

    secrets = {
      tailscale_authkey = {
        mode = "0400";
        restartUnits = [ "tailscaled-autoconnect.service" ];
      };

      # dsh 컨테이너의 환경변수 파일 (KEY=VALUE). docker --env-file 로 주입된다.
      dsh_env = {
        mode = "0400";
        restartUnits = [ "docker-dsh.service" ];
      };

      # sing-box 설정 JSON. 2026-12-05에 systemd 서비스를 제거해 지금은 소비자가 없다.
      # 설정 자체는 보존한다(되살릴 때 그대로 쓴다). restartUnits는 유닛이 사라지면
      # 의미가 없거나 빈 유닛을 만들 수 있으므로 비워 둔다.
      singbox_config = {
        mode = "0400";
      };
    };
  };
}
