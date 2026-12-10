# 컨텍스트: nixos-host

`context=nixos-host`. mantle NixOS 호스트에서 root(또는 sudo 가능 사용자)로 이 체크아웃을
다루는 경우다. 여기서만 시스템을 실제로 바꿀 수 있다.

체크아웃 위치: `/var/lib/dsh/workspace/bedrock` (`BEDROCK_DIR`).

USB 설치·재설치와 호스트 서비스 운영은 [mantle NixOS 가이드](../hosts/mantle.md)를 참고한다.

## 적용

```bash
cd /var/lib/dsh/workspace/bedrock
just preflight          # vars.nix placeholder/PARTUUID 형식
just check              # nix flake check (평가 포함)
sudo just rebuild       # nixos-rebuild switch --flake .
sudo just secrets-verify
```

`just rebuild`는 justfile 위치로 flake를 잡으므로 `/root/bedrock`에 의존하지 않는다.
호스트 전용 레시피(`host-ready`)는 mantle 여부, root 여부, 저장소 파일시스템이 읽기
전용인지(`ro`/`emergency_ro`)를 확인하고 아니면 즉시 실패한다.

## 검증

```bash
systemctl --failed --no-legend
systemctl status sops-install-secrets docker-dsh tailscaled tailscale-serve
ss -tlnp | grep -E ':(22|3080|80)\b'
sudo tailscale status
curl -fsS -o /dev/null -w '%{http_code}\n' http://127.0.0.1:3080/
```

`just secrets-verify`가 위 중 핵심을 묶어서 확인한다. HTTP는 4xx/5xx에서 실패한다.
재빌드 직후에는 entrypoint가 `dsh web` 준비를 마칠 때까지 3080을 열지 않으므로,
단발 `curl` 대신 `bash scripts/dsh-wait.sh`(또는 `just dsh-wait`)로 최대 180초 기다린다.

## 전원/콘솔 (2026-12-05 추가)

이 호스트는 화면을 보지 않는 서버다. 값은 `vars.nix`의 `console`에 있고
`nixos/modules/power.nix`가 소비한다.

| 항목 | 기본 | 확인/조정 |
| --- | --- | --- |
| 백라이트 | 부팅 후 20% | `cat /sys/class/backlight/*/brightness` |
| VT 블랭킹 | 300초 무입력 | 키 입력으로 즉시 복귀. `cat /proc/cmdline`에 `consoleblank=` |
| 뚜껑 닫기 | 무시(계속 동작) | `grep HandleLid /etc/systemd/logind.conf` |

주의: 뚜껑을 닫으면 방열이 나빠져 온도가 올라간다. 장시간 부하를 걸기 전에
`sensors`(또는 `cat /sys/class/thermal/thermal_zone*/temp`)로 확인한다.

## 컨테이너 재빌드 게이트웨이

dsh 컨테이너가 재빌드를 요청할 수 있는 통로다([apply-gateway.nix](../../nixos/modules/apply-gateway.nix)).
`bedrock-apply` 계정 하나와 전용 키 한 쌍으로 구성된다.

| 무엇 | 경로 |
| --- | --- |
| 개인키/공개키 | `/var/lib/dsh/keys/bedrock-apply/id_ed25519{,.pub}` |
| authorized_keys | `/var/lib/dsh/keys/bedrock-apply/authorized_keys` (restrict + 고정 command) |
| known_hosts | `/var/lib/dsh/keys/bedrock-apply/known_hosts` |
| 실행 스크립트 | `${pkgs.writeShellScriptBin "bedrock-apply-root"}/bin/bedrock-apply-root` |

동작 확인:

```bash
systemctl status bedrock-apply-keygen
sudo cat /var/lib/dsh/keys/bedrock-apply/authorized_keys   # restrict,command=... 확인
sudo ssh -i /var/lib/dsh/keys/bedrock-apply/id_ed25519 \
  -o UserKnownHostsFile=/var/lib/dsh/keys/bedrock-apply/known_hosts \
  -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes \
  bedrock-apply@172.17.0.1 'echo this-is-ignored'
```

마지막 명령은 인자를 무시하고 재빌드를 수행한다. 인자가 무시되는지 확인하려면
`bedrock-apply-root`가 출력하는 배너만 보면 된다.

**키 교체**: `sudo rm -rf /var/lib/dsh/keys/bedrock-apply && sudo systemctl restart
bedrock-apply-keygen docker-dsh` — 컨테이너를 재시작해야 새 키가 마운트된다.

**게이트 비활성화**(의심스러울 때): `sudo systemctl stop bedrock-apply-keygen`은 효과가
없다(이미 생성된 키가 유효). 확실히 막으려면 `sudo rm /var/lib/dsh/keys/bedrock-apply/authorized_keys`.



호스트에는 `programs.nix-ld.enable = true`만 추가돼 있다. VS Code 서버가 요구하는
`/lib64/ld-linux-x86-64.so.2`를 nix-ld shim이 제공한다. `tar`/`gzip`/`bash`는 NixOS
기본 패키지에 이미 있으므로 따로 설치하지 않는다.

클라이언트에서 `ssh njuyoung35@<tailnet-ip-or-mantle>`가 되면 Remote-SSH로 붙는다.
서버 바이너리는 `~/.vscode-server`에 내려간다(호스트 홈).

## 하지 말 것

- 호스트에서 `nix profile install`, `pip install --user`, 수동 systemd 유닛 작성 등
  선언되지 않는 변경. 재설치하면 사라지고 재현도 안 된다. 반드시 저장소를 고친다.
- 다른 경로(`/root/bedrock` 등)에 있는 오래된 체크아웃을 수정하는 것. 심볼릭 링크면
  같은 파일이지만, 실제로 다른 디렉터리라면 어느 것이 배포되는지 먼저 확인한다.
- 시크릿 평문을 셸 히스토리나 임시 파일에 남기는 것.
