{
  config,
  vars,
  ...
}:
let
  svc = vars.services.dsh;
  stateDir = "/var/lib/dsh";
in
{
  # 호스트의 운영 명령이 참조하는 저장소 경로. 컨테이너에는 아래의 별도 경로를 준다.
  environment.variables.BEDROCK_DIR = "${vars.workspace.hostPath}/bedrock";

  virtualisation = {
    docker.enable = true;

    oci-containers = {
      backend = "docker";

      containers.dsh = {
        # 버전 고정. latest / admin-* 태그 금지.
        image = "ghcr.io/smanx/deepseek-harness:devtools-0.2.2-rc.5";

        # 호스트 루프백에만 바인딩. 외부 노출은 Caddy/Tailscale이 담당한다.
        ports = [ "127.0.0.1:${toString svc.port}:3080" ];

        # 격리 볼륨 두 개만. 호스트 홈/~/.ssh 는 마운트하지 않는다.
        volumes = [
          "${stateDir}/data:/root/.dsh"
          "${vars.workspace.hostPath}:${vars.workspace.containerPath}"
        ];

        environment.BEDROCK_DIR = "${vars.workspace.containerPath}/bedrock";

        environmentFiles = [ config.sops.secrets.dsh_env.path ];

        # setuid 상승만 막는다. devtools 이미지가 cap을 쓰는 경우가 있어 cap-drop은 하지 않는다.
        extraOptions = [
          "--security-opt=no-new-privileges"
          "--workdir=${vars.workspace.containerPath}"
        ];
      };
    };
  };

  systemd.tmpfiles.rules = [
    "d ${stateDir} 0750 root root -"
    "d ${stateDir}/data 0700 root root -"
    "d ${vars.workspace.hostPath} 0755 root root -"
  ];
}
