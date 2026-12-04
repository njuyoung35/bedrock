# 컨텍스트: dsh-container

`context=dsh-container`. dsh가 mantle의 Docker 컨테이너 안에서 이 체크아웃을 보고 있다.
호스트의 `/var/lib/dsh/workspace`가 컨테이너의 `/workspace`로 마운트돼 있다.

## 할 수 있는 것

- 저장소 파일 읽기/쓰기/실행. `bash`, `git`, `python3`, `jq`, `curl`, `ssh`, `tar`이 있다.
- 커밋. (push는 자격증명이 없어 실패한다 — 6절 참고)
- `bash scripts/*.sh` 실행, `bash -n` 문법 검사, 문서 편집.
- tailnet DNS 조회와 HTTPS egress. MagicDNS가 동작한다.

## 할 수 없는 것

| 없는 것 | 결과 | 대안 |
| --- | --- | --- |
| `nix` / `nixos-rebuild` | flake 평가·빌드 불가 | 옵션 이름은 고정 rev의 nixpkgs 소스로 확인하고, 최종 평가는 호스트가 한다 |
| `systemctl` | 서비스 상태 확인 불가 | 호스트에서 `sudo just secrets-verify`, `systemctl --failed` |
| `docker` / 소켓 | 컨테이너 조작 불가 | 호스트에서 `docker ps` |
| sops 관리자 age 키 | 시크릿 복호화·편집 불가 | 호스트에서 `sudo just secrets-edit` |
| 호스트 SSH 키 | 호스트 셸 접근 없음 | 5절 참고 |

## 변경을 적용하는 방법

**직접 적용할 수 없다.** 컨테이너에는 호스트를 바꿀 수단이 없다. 대신:

1. 저장소를 고치고 커밋한다.
2. 호스트에서 실행할 명령을 사람에게 정확히 알려준다.

```bash
cd /var/lib/dsh/workspace/bedrock
just preflight
just check
sudo just rebuild
sudo just secrets-verify
```

명령을 뭉뚱그리지 말고, 필요한 것만 순서대로 적는다. `just check`가 실패하면 그 출력을
받아 고친다.

## 시크릿

`secrets/mantle.yaml`은 암호문이다. 이 컨텍스트에서는 값을 읽거나 쓸 수 없고, 읽으려
시도하지도 않는다. 필요한 값이 있으면 호스트에서 채운다. 평문을 파일로 떨어뜨리는
우회(복호화 후 임시 저장)는 금지다.

## 호스트로 SSH — 현재 차단, 옵션은 결정 사항

컨테이너에서 `mantle`의 tailnet 주소로 22번이 **열려 있지 않다**. 실측:

```
getent hosts mantle        → 100.91.2.122 (MagicDNS 동작)
/dev/tcp/mantle/22          → timeout
/dev/tcp/172.17.0.1/22      → timeout (docker bridge gateway)
```

즉 이름 해석은 되지만 TCP는 막힌다. 열려면 **키를 컨테이너에 넣어야 하고**, 그 키는
호스트 root와 동등하다(wheel NOPASSWD). 그래서 다음 중 하나를 **사람이 고른 뒤에만**
구현한다.

| 방식 | 얻는 것 | 대가 |
| --- | --- | --- |
| A. 전용 키 + `sudo` 가능 사용자 | 자유로운 호스트 셸 | 컨테이너 침해 = 호스트 root. 격리 사실상 해제 |
| B. `authorized_keys` forced command | 화이트리스트 명령만 (예: `bedrock-apply`) | 재빌드 외 작업은 여전히 사람 몫 |
| C. 자동 트리거 없음(현행) | 사람이 유일한 게이트 | 매번 수동 재빌드 |

권장은 **B**다. 재빌드 한 가지만 자동화하면 편의의 대부분을 얻고, 임의 명령 실행은
막을 수 있다. 어떤 방식을 택하든 `AGENTS.md` 3절의 "게이트" 서술을 함께 고친다.

## git

커밋은 되고 push는 안 된다. 원격 동기화는 호스트나 개발 머신에서 한다.

```bash
git -C /var/lib/dsh/workspace/bedrock push origin main
```

## 참고

- 호스트 신원은 `/workspace/.host-context` 마커에서 읽는다(`scripts/host-context.sh`).
  마커가 `unknown`이면 호스트 관련 단정을 하지 않는다.
- 저장소에서 한 커밋은 **다음 재빌드에서 root가 될 수 있는 변경**이다. 커밋 전에 diff를
  본다.
