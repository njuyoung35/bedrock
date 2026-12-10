# 컨텍스트: workstation

`context=workstation`. mantle도 dsh 컨테이너도 아닌 머신(개발용 노트북 등)에서 이
저장소를 다루는 경우다. 원격 호스트의 설치·복구는 [mantle NixOS 가이드](../hosts/mantle.md)를
참고한다.

## 할 수 있는 것

- 저장소 편집, `nix flake check`, `nix build` (nix가 있는 경우).
- 원격 배포: SSH가 되면 `just deploy <user>@<host>`.
- 시크릿 암호문 커밋/푸시.

```bash
just check
just deploy root@mantle        # 또는 njuyoung35@mantle
```

`deploy`는 `nixos-rebuild switch --flake .#mantle --target-host ... --use-remote-sudo`를
실행한다. 대상 호스트에 root 또는 sudo 가능 사용자로 SSH가 열려 있어야 한다.

## 주의

- 공유 workspace(`/var/lib/dsh/workspace/bedrock`)를 직접 마운트하지 않는다면, 여기서
  고친 내용은 **호스트 체크아웃과 별개**다. 커밋 → push → 호스트에서 pull이 필요하다.
- 컨테이너 안의 dsh 상태(`/var/lib/dsh/data`)는 이 컨텍스트에서 보이지 않는다.
- 시크릿을 복호화하려면 관리자 age 키가 필요하다. 이 키는 mantle의
  `/root/.config/sops/age/keys.txt`에 있고, 개발 머신으로 복사하지 않는 것을 권장한다.
