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
          "${stateDir}/workspace:/workspace"
        ];

        environmentFiles = [ config.sops.secrets.dsh_env.path ];

        # setuid 상승만 막는다. devtools 이미지가 cap을 쓰는 경우가 있어 cap-drop은 하지 않는다.
        extraOptions = [ "--security-opt=no-new-privileges" ];
      };
    };
  };

  systemd.tmpfiles.rules = [
    "d ${stateDir} 0750 root root -"
    "d ${stateDir}/data 0700 root root -"
    "d ${stateDir}/workspace 0755 root root -"
  ];
}
