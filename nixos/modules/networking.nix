{
  config,
  lib,
  pkgs,
  vars,
  ...
}:
{
  # ── 방화벽: 공인 인터페이스는 SSH만, tailnet은 전부 신뢰 ─────────────────
  networking.firewall = {
    enable = true;
    trustedInterfaces = [ "tailscale0" ];
  };

  # ── Tailscale ───────────────────────────────────────────────────────────
  services.tailscale = {
    enable = true;
    # sops-nix가 /run/secrets/tailscale_authkey 를 만들면 tailscaled가 소비한다.
    authKeyFile = config.sops.secrets.tailscale_authkey.path;
    # subnet router / exit node가 필요해지면 "both"로 올린다.
    # useRoutingFeatures = "both";
  };

  # ── Caddy: vars.services → 가상호스트 자동 생성 ─────────────────────────
  #
  # 전송 구간은 Tailscale(WireGuard)이 암호화한다. Caddy는 loopback(127.0.0.1:80)만
  # 담당하고, 외부 HTTPS가 필요하면 Tailscale Services로
  # `tailscale serve --service=svc:dsh --https=443 http://127.0.0.1:80` 을 건다.
  # (README "Tailscale Services" 절 참고. 이 경우 Caddy가 보는 Host는
  #  dsh.<tailnet> 이고 아래 virtualHost와 그대로 매칭된다.)
  services.caddy = {
    enable = true;

    virtualHosts = lib.mapAttrs' (
      name: svc:
      lib.nameValuePair "http://${svc.subdomain}.${vars.tailnetDomain}" {
        # Caddy는 loopback에만 바인딩한다. tailnet 노출은 Tailscale Serve(443→127.0.0.1:80)가
        # 담당하므로, tailnet 구성원이 Host 헤더를 위조해 서비스 ACL을 우회할 수 없다.
        listenAddresses = [ "127.0.0.1" ];
        extraConfig = ''
          reverse_proxy 127.0.0.1:${toString svc.port}
        '';
      }
    ) vars.services;
  };

  # ── sing-box: 캠퍼스↔홈 우회 클라이언트 ─────────────────────────────────
  systemd.services.sing-box = {
    description = "sing-box (campus/home bypass client)";
    wantedBy = [ "multi-user.target" ];
    wants = [ "network-online.target" ];
    after = [
      "network-online.target"
      "sops-install-secrets.service"
    ];

    # 시크릿이 아직 없으면 실패 루프 대신 조용히 건너뛴다.
    unitConfig.ConditionPathExists = config.sops.secrets.singbox_config.path;

    serviceConfig = {
      ExecStart = "${pkgs.sing-box}/bin/sing-box run -c ${config.sops.secrets.singbox_config.path}";
      Restart = "on-failure";
      RestartSec = "5s";
      # TUN 모드에 필요한 최소 capability. root로 실행하되 bounding set을 좁힌다.
      CapabilityBoundingSet = [
        "CAP_NET_ADMIN"
        "CAP_NET_RAW"
      ];
      NoNewPrivileges = true;
      PrivateTmp = true;
      # ProtectHome/ProtectSystem은 sing-box의 cache/log 쓰기를 막을 수 있어 걸지 않는다.
    };
  };
}
