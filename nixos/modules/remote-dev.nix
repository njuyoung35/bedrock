{
  ...
}:
{
  # ── VS Code Remote-SSH ───────────────────────────────────────────────────
  # Remote-SSH는 호스트에 VS Code 서버(node 바이너리)를 내려받아 실행한다. 그
  # 바이너리는 동적 링커를 /lib64/ld-linux-x86-64.so.2 로 하드코딩해 기대하는데
  # NixOS에는 그 경로가 없다. nix-ld가 그 자리에 shim을 놓아 실행되게 한다.
  #
  # 이 한 줄이면 충분하다. tar/gzip/bash/xz는 NixOS corePackages에 이미 있고,
  # glibc와 libstdc++는 nix-ld 기본 라이브러리 집합에 포함된다. 추가 패키지 없음.
  programs.nix-ld.enable = true;
}
