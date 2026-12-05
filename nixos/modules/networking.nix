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

  # ── Tailscale Serve: vars.services → svc:<subdomain> 엔드포인트 ─────────
  #
  # `vars.services`의 각 항목이 tailnet의 https://<subdomain>.<tailnetDomain> 로
  # 노출된다. TLS는 tailscaled가 443에서 종료하고, 평문 HTTP를 127.0.0.1:<port>로
  # 넘긴다. 별도 리버스 프록시 계층은 두지 않는다(2026-12-05에 Caddy 제거).
  #
  # 이 설정은 선언적이다. services.tailscale.serve가 JSON을 만들어
  # `tailscale serve set-config --all`로 적용하므로, 수동 `tailscale serve` 명령이나
  # 설정 유실 문제가 없다. 다만 서비스 정의·호스트 승인·ACL은 여전히 Tailscale
  # 콘솔 수동 작업이다(README "Tailscale Services" 절 참고).
  services.tailscale.serve = {
    enable = true;
    services = lib.mapAttrs' (
      _name: svc:
      lib.nameValuePair svc.subdomain {
        # 대상은 반드시 127.0.0.1: host loopback에만 게시된 포트로 보낸다.
        endpoints."tcp:443" = "http://127.0.0.1:${toString svc.port}";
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
