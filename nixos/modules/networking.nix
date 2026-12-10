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
    # nixpkgs 기본값과 같다("loose"). 동작 변화는 없고, 진단 중 의도를 남긴다.
    # strict로 올리면 비대칭 라우팅(docker/tailscale)에서 패킷이 드롭될 수 있다.
    checkReversePath = "loose";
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
  # 콘솔 수동 작업이다(docs/hosts/mantle.md의 tailnet 노출 절차 참고).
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
}
