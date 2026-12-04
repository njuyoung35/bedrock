{
  config,
  lib,
  pkgs,
  vars,
  ...
}:
# dsh 컨테이너 → 호스트 재빌드 게이트웨이.
#
# 컨테이너는 호스트를 직접 조작할 수 없지만, 저장소는 자유롭게 고칠 수 있다. 그 결과를
# 적용하려면 호스트에서 root로 nixos-rebuild를 돌려야 한다. 이 모듈은 그 한 동작만
# 원격에서 트리거할 수 있게 한다.
#
# 경계:
#   - 인증은 전용 ed25519 키 하나. 키는 호스트가 부팅 때 생성해 컨테이너에 ro로 준다.
#   - authorized_keys에 restrict + command= 를 걸어 임의 인자/셸/포워딩을 막는다.
#   - sudoers는 bedrock-apply-root **한 파일**만 NOPASSWD로 허용한다.
#   - bedrock-apply-root는 커밋된 트리에서만 just check → nixos-rebuild switch를 한다.
#
# 한계(문서화된 트레이드오프): 강제 명령은 "임의 셸"을 막지만 "임의 NixOS 설정"은 막지
# 못한다. 컨테이너가 flake를 고쳐 커밋하면 다음 재빌드에서 그 설정이 root로 적용된다.
# 즉 이 게이트는 편의를 위한 것이지, 저장소 쓰기 권한을 root에서 분리해 주지 않는다.
let
  gw = vars.applyGateway;
  keyDir = "${gw.keyDir}/${gw.user}";
  repoDir = "${vars.workspace.hostPath}/bedrock";

  # 강제 명령이 실행하는 유일한 스크립트. root 권한으로 돈다.
  # 경로/호스트 이름은 SSoT(vars, config)에서 온다.
  applyRoot = pkgs.writeShellScriptBin "bedrock-apply-root" ''
    set -eu
    export PATH=/run/current-system/sw/bin:/run/current-system/sw/sbin:$PATH

    repo=${lib.escapeShellArg repoDir}

    if [ ! -d "$repo/.git" ]; then
      echo "bedrock-apply: 체크아웃이 없습니다: $repo" >&2
      exit 1
    fi

    # flake는 git이 추적하는 파일만 본다. 커밋되지 않은 변경이 있으면 실제 적용 결과가
    # 기대와 달라지므로 먼저 거부한다.
    if [ -n "$(git -C "$repo" status --porcelain)" ]; then
      echo "bedrock-apply: 커밋되지 않은 변경이 있습니다. 먼저 커밋하세요." >&2
      git -C "$repo" status --short >&2
      exit 1
    fi

    cd "$repo"
    echo "bedrock-apply: just check"
    ${pkgs.just}/bin/just check

    echo "bedrock-apply: nixos-rebuild switch"
    exec /run/current-system/sw/bin/nixos-rebuild switch --flake "$repo#${config.networking.hostName}"
  '';
in
{
  users.users.${gw.user} = {
    isNormalUser = true;
    description = "dsh → host forced-command rebuild gateway";
    # 비밀번호 없음. 인증은 아래 authorized_keys 하나뿐이고 강제 명령으로 고정된다.
  };

  # bedrock-apply는 정확히 이 스크립트 하나만 root로 실행할 수 있다.
  security.sudo.extraRules = [
    {
      users = [ gw.user ];
      commands = [
        {
          command = "${applyRoot}/bin/bedrock-apply-root";
          options = [ "NOPASSWD" ];
        }
      ];
    }
  ];

  # 기본 후보(%h/.ssh/authorized_keys, /etc/ssh/authorized_keys.d/%u)는 그대로 두고,
  # 런타임에 생성한 키를 읽는 경로를 하나 더한다. 디렉터리는 root 0700이다.
  services.openssh.authorizedKeysFiles = lib.mkAfter [ "${gw.keyDir}/%u/authorized_keys" ];

  systemd.services.bedrock-apply-keygen = {
    description = "Generate the dsh → host forced-command key";
    wantedBy = [ "multi-user.target" ];
    # 호스트 SSH 키가 생긴 뒤에 known_hosts를 만들고, sshd/컨테이너보다 먼저 끝낸다.
    after = [ "sshd-keygen.service" ];
    before = [
      "sshd.service"
      "docker-dsh.service"
    ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    path = [
      pkgs.coreutils
      pkgs.openssh
    ];
    script = ''
      set -eu
      install -d -m 0700 ${gw.keyDir}
      install -d -m 0700 ${keyDir}

      if [ ! -s ${keyDir}/id_ed25519 ]; then
        rm -f ${keyDir}/id_ed25519 ${keyDir}/id_ed25519.pub
        ssh-keygen -q -t ed25519 -N "" -C "bedrock-apply@${config.networking.hostName}" -f ${keyDir}/id_ed25519
      fi
      chmod 0600 ${keyDir}/id_ed25519
      chmod 0644 ${keyDir}/id_ed25519.pub

      # restrict + 고정 command. 클라이언트가 보낸 인자는 실행되지 않는다.
      (
        umask 077
        {
          printf 'restrict,command="%s" ' ${lib.escapeShellArg "${config.security.sudo.package}/bin/sudo -n ${applyRoot}/bin/bedrock-apply-root"}
          cat ${keyDir}/id_ed25519.pub
        } > ${keyDir}/authorized_keys
      )

      # 컨테이너가 호스트 키를 검증할 수 있게 known_hosts를 만든다.
      # ssh는 기본 포트(22)면 "host", 그 외에는 "[host]:port" 로 찾는다. 포트를 바꿔도
      # 그대로 동작하도록 두 형태를 모두 적는다.
      hostpub="$(cat /etc/ssh/ssh_host_ed25519_key.pub)"
      {
        echo "${gw.host} $hostpub"
        echo "[${gw.host}]:${toString gw.port} $hostpub"
      } > ${keyDir}/known_hosts
      chmod 0644 ${keyDir}/known_hosts
    '';
  };
}
