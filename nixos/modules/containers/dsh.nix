{
  config,
  lib,
  pkgs,
  vars,
  ...
}:
let
  svc = vars.services.dsh;
  stateDir = "/var/lib/dsh";

  # dsh 컨테이너 안에서 도는 추가 서비스의 포트. 호스트 루프백에만 내보내고,
  # Tailscale Serve가 svc:<subdomain> 엔드포인트에서 127.0.0.1:<port>로 넘긴다.
  inContainerPorts = lib.mapAttrsToList (_: s: s.port) (
    lib.filterAttrs (_: s: s.publishFromDsh or false) vars.services
  );
in
{
  # 호스트의 운영 명령이 참조하는 저장소 경로. 컨테이너에는 아래의 별도 경로를 준다.
  environment.variables.BEDROCK_DIR = "${vars.workspace.hostPath}/bedrock";

  virtualisation = {
    docker.enable = true;

    oci-containers = {
      backend = "docker";

      containers.dsh = {
        # devtools 변형을 따라가는 floating 태그.
        # `latest`는 더 새 버전이 아니라 devtools가 빠진 별도 변형이다(2026-12-05 확인).
        # 재현성을 최우선으로 하려면 `devtools-<version>` 태그로 고정한다.
        image = "ghcr.io/smanx/deepseek-harness:devtools-latest";

        # 호스트 루프백에만 바인딩. 외부 노출은 Tailscale Serve가 담당한다.
        # 컨테이너 안에서 도는 서비스도 같은 방식으로 내보낸다(양쪽 포트 번호 동일).
        ports =
          [ "127.0.0.1:${toString svc.port}:3080" ]
          ++ map (port: "127.0.0.1:${toString port}:${toString port}") inContainerPorts;

        # 격리 볼륨 두 개 + 재빌드 요청용 키(읽기 전용).
        # 호스트 홈/~/.ssh 는 마운트하지 않는다.
        volumes = [
          "${stateDir}/data:/root/.dsh"
          "${vars.workspace.hostPath}:${vars.workspace.containerPath}"
          # 강제 명령 키. 이 키로 할 수 있는 일은 재빌드 트리거 하나뿐이다.
          "${vars.applyGateway.keyDir}/${vars.applyGateway.user}:/root/.bedrock-apply:ro"
        ];

        environment = {
          BEDROCK_DIR = "${vars.workspace.containerPath}/bedrock";
          BEDROCK_APPLY_HOST = vars.applyGateway.host;
          BEDROCK_APPLY_PORT = toString vars.applyGateway.port;
          BEDROCK_APPLY_USER = vars.applyGateway.user;
          # L2 도구(mise)를 영속 볼륨에 둔다. 컨테이너의 $HOME은 재생성 시 사라진다.
          MISE_DATA_DIR = "/root/.dsh/mise/data";
          MISE_CACHE_DIR = "/root/.dsh/mise/cache";
        };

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

  # ── 호스트 식별자 공개 ───────────────────────────────────────────────────
  # dsh 컨테이너는 호스트의 hostname/machine-id를 볼 수 없다. 공유 workspace 루트에
  # 마커를 남겨 scripts/host-context.sh 가 읽게 한다. 저장소 안이 아니라 workspace
  # 루트에 두므로 git 추적 대상이 아니다.
  systemd.services.dsh-host-context = {
    description = "Publish host identity into the shared dsh workspace";
    wantedBy = [ "multi-user.target" ];
    before = [ "docker-dsh.service" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    path = [ pkgs.coreutils ];
    script = ''
      set -eu
      install -d -m 0755 ${vars.workspace.hostPath}
      # machine-id 원문 대신 12자 해시만 공유한다.
      fingerprint="$(sha256sum /etc/machine-id | cut -c1-12)"
      {
        echo "host_name=${config.networking.hostName}"
        echo "host_kind=nixos-server"
        echo "host_fingerprint=$fingerprint"
        echo "tailnet=${vars.tailnetDomain}"
        echo "host_workspace=${vars.workspace.hostPath}"
        echo "container_workspace=${vars.workspace.containerPath}"
      } > ${vars.workspace.hostPath}/.host-context
      chmod 0644 ${vars.workspace.hostPath}/.host-context
    '';
  };
}
