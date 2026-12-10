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

## 호스트 재빌드 요청 (`scripts/host-apply.sh`)

컨테이너는 호스트를 직접 조작할 수 없다. 대신 **강제 명령 하나**로 재빌드를 요청한다.

```bash
bash scripts/host-apply.sh
```

호스트에서 root로 일어나는 일은 정확히 이 순서뿐이다(`bedrock-apply-root`):

1. 체크아웃이 **커밋된 상태**인지 확인 — 아니면 즉시 실패
2. `just check` (`nix flake check`)
3. `nixos-rebuild switch --flake /var/lib/dsh/workspace/bedrock#mantle`

**클라이언트는 인자를 전달할 수 없다.** 호스트의 authorized_keys에
`restrict,command="sudo -n …/bedrock-apply-root"`가 걸려 있어, `ssh`로 무엇을 보내든
이 명령만 실행된다.

준비물은 호스트가 부팅 때 자동 생성하고, 컨테이너에 읽기 전용으로 마운트된다.

| 경로(컨테이너) | 내용 |
| --- | --- |
| `/root/.bedrock-apply/id_ed25519` | 전용 개인키 |
| `/root/.bedrock-apply/known_hosts` | `[172.17.0.1]:22` 호스트 키 |

`172.17.0.1`은 docker bridge gateway라 tailnet ACL과 무관하고, 이 계정을 tailnet에
노출하지 않는다.

### 이 게이트가 막는 것 / 못 막는 것

- **막는다**: 임의 셸, 임의 명령 인자, 포트·에이전트 포워딩, 호스트 파일 읽기.
- **못 막는다: 임의 NixOS 설정.** 컨테이너가 flake를 고쳐 커밋하면 다음 재빌드에서 그
  설정이 root로 적용된다. 즉 저장소 쓰기 권한은 여전히 root와 등가다. 커밋 전 diff
  검토가 유일한 실질 방어선이다.
- 커밋하지 않은 변경이 있으면 게이트가 거부한다(flake는 git 추적 파일만 본다).

## 포트를 호스트로 노출

컨테이너의 네트워크는 호스트와 분리돼 있다. 호스트에서 `127.0.0.1:<port>`로 닿게 하려면
`vars.services`에 항목을 추가하고 `publishFromDsh = true`를 준 뒤 재빌드해야 한다
(포트 매핑은 컨테이너 재생성 시에만 바뀐다).

**바인딩이 핵심이다.** 프로세스는 `0.0.0.0:<port>`에 들어야 한다. `127.0.0.1`에만
바인딩하면 docker가 컨테이너 IP로 DNAT하므로 호스트에서 `Connection refused`가 된다.

```bash
ss -tlnp | grep 18081     # 0.0.0.0:18081 또는 *:18081 이어야 한다
```

외부(tailnet) 노출은 호스트의 `services.tailscale.serve`가 `svc:<subdomain>`
엔드포인트로 담당한다.
[mantle 운영 가이드의 tailnet 노출 절차](../hosts/mantle.md#컨테이너-서비스를-tailnet-도메인으로-노출)를 참고한다.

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
