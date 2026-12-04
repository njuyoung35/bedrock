# bedrock

개인 소프트웨어 설정의 **substrate**. NixOS flake 선언과 (앞으로) chezmoi dotfiles를
한 저장소에 모아, "내 컴퓨터는 무엇으로 이루어져 있는가"를 한 곳에서 답한다.

지금의 범위는 **홈서버 1대를 `nixos-anywhere`로 무접촉 설치하고, Tailscale 위에서
dsh 컨테이너를 안정적으로 띄우는 MVP**다. 데스크톱·추가 셀프호스팅 서비스·chezmoi
투영은 다음 단계다.

- 프로젝트의 큰 흐름과 결정 기록: [`PROJECT.md`](./PROJECT.md)
- 버전 관리 방침: semver/keepachangelog/conventional commits를 강제하지 않는다.
  릴리스 태그 대신 `PROJECT.md` 한 문서에서 연대기를 관리한다.

---

## 1. 현재 구성

| 계층 | 선택 |
| --- | --- |
| 하드웨어 | Intel i5-14500, GPU 미사용, NVMe + UEFI (예시) |
| 설치 | `nixos-anywhere` + disko (GPT / EFI 1G / ext4 루트) |
| 네트워크 | Tailscale (tailnet), Caddy (loopback HTTP), Tailscale Serve/Services (HTTPS, 선택) |
| 시크릿 | sops-nix, 호스트 SSH Ed25519 키에서 age 키 유도 |
| 컨테이너 | Docker + `ghcr.io/smanx/deepseek-harness:devtools-0.2.2-rc.5` (고정 태그) |
| 접근 경계 | 컨테이너 포트는 `127.0.0.1`만, 공인 인터페이스는 SSH만, `tailscale0`은 신뢰 |

### SSoT(단일 진실 공급원)

| 무엇 | 파일 | 파생되는 것 |
| --- | --- | --- |
| 도구 목록 | [`catalog/tools.toml`](./catalog/tools.toml) | `environment.systemPackages` (base.nix가 TOML을 직접 파싱) |
| 호스트·서비스 메타데이터 | [`nixos/hosts/home-server/vars.nix`](./nixos/hosts/home-server/vars.nix) | disko 디스크, SSH 공개키, Tailscale 도메인, Caddy 가상호스트, dsh 포트 |
| 시크릿 | `secrets/home-server.yaml` (sops 암호문, 커밋) | `/run/secrets/{tailscale_authkey,dsh_env,singbox_config}` |

> 패키지 이름을 Nix 모듈에 다시 쓰지 않는다. 새 도구는 `catalog/tools.toml`에만 추가한다.
> 포트/도메인을 `containers/dsh.nix`나 `networking.nix`에 다시 쓰지 않는다. `vars.nix`에서만 바꾼다.
>
> flake는 **git이 추적하는 파일만** 본다. 새 파일(특히 `secrets/home-server.yaml`)은
> `git add` 후에 `nix flake check`와 배포에 반영된다.

### 디렉터리

```text
bedrock/
├── flake.nix                  # nixpkgs / disko / sops-nix 입력, nixosConfigurations 진입점
├── flake.lock                 # 입력 고정 (커밋)
├── justfile                   # check / bootstrap / deploy / secrets-edit
├── .sops.yaml                 # age 수신자 규칙
├── .gitignore
├── catalog/
│   └── tools.toml             # [SSoT] 도구 카탈로그
├── nixos/
│   ├── hosts/home-server/
│   │   ├── vars.nix           # [SSoT] 디스크/SSH/Tailnet/서비스 포트·서브도메인
│   │   ├── disko.nix
│   │   ├── hardware.nix
│   │   └── default.nix        # 호스트 모듈 조합 + stateVersion
│   └── modules/
│       ├── base.nix           # SSH 강화, Nix 설정, tools.toml 소비
│       ├── networking.nix     # Tailscale, Caddy, sing-box
│       ├── sops.nix           # 시크릿 슬롯
│       └── containers/dsh.nix
├── secrets/
│   └── home-server.example.yaml
├── PROJECT.md                 # 단일 연대기/의사결정 문서
└── README.md
```

---

## 2. 시작하기

### 2.0 준비물

- Nix (flakes 활성화) — 로컬 또는 배포용 머신
- `nixos-rebuild` — 배포 머신에 필요 (NixOS 기본, 비-NixOS면 nixpkgs에서 설치)
- `sops` ≥ 3.10 — 시크릿 편집 (SSH 공개키를 age 수신자로 쓰는 기능)
- 대상 서버: UEFI 부팅, 이더넷, NixOS 설치 ISO로 부팅 가능한 상태
- Tailscale 계정과 tailnet
- (선택) `just`

### 2.1 `vars.nix` 채우기 — **필수**

`nixos/hosts/home-server/vars.nix`의 placeholder를 실제 값으로 바꾼다.

| 항목 | 확인 방법 | 비고 |
| --- | --- | --- |
| `disk.device` | `ls -l /dev/disk/by-id/ \| grep -E 'nvme\|ata'` | by-id 경로. **disko가 이 디스크를 전부 지운다.** |
| `admin.sshKeys` | `cat ~/.ssh/id_ed25519.pub` | 비우면 설치 후 SSH 접속 불가 |
| `admin.name` | 원하는 계정명 | 마지막에 바꿔도 되지만 SSH 재접속 필요 |
| `tailnetDomain` | `tailscale status --json \| jq -r .MagicDNSSuffix` | 예: `tail1234.ts.net` |
| `services.dsh.subdomain` | 기본 `dsh` | Tailscale Services 이름과 맞춘다 |

`tailxxxxx.ts.net`, `/dev/disk/by-id/REPLACE-ME`, `ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAI... REPLACE-WITH-YOUR-PUBLIC-KEY`가 남아 있으면
아직 배포하면 안 된다.

### 2.2 부트스트랩 (디스크 전체 삭제)

대상 서버를 NixOS 설치 ISO로 부팅하고, 설치 ISO에서 sshd를 켜고 root 접속 수단
(임시 비밀번호 또는 authorized key)을 준비한다. 그다음 **로컬**에서 실행한다.

```bash
just check
just preflight
just bootstrap 192.168.0.42        # 내부적으로 root@192.168.0.42
```

또는 직접:

```bash
nix run github:nix-community/nixos-anywhere -- \
  --flake .#home-server root@192.168.0.42
```

내부 동작: 대상에서 kexec → disko로 `vars.disk.device` 파티셔닝 → flake 설치 → 재부팅.
**대상 디스크의 모든 데이터가 사라진다.** 처음 설치할 때만 실행한다.

이 시점에는 sops 시크릿이 아직 없다. 그래서 첫 부팅 직후에는 **SSH만** 기대하고,
Tailscale/dsh는 시크릿을 넣고 재배포한 뒤 올린다. sops 설치는 systemd unit으로
동작하므로 시크릿이 없어도 부팅을 막지 않는다(해당 unit만 degraded).

> **호스트 키 타이밍(중요).** sops는 `Before=sysinit.target`에 실행되고, 호스트 SSH 키는
> 그보다 늦은 multi-user 단계(`sshd-keygen`)에서 만들어진다. 따라서 **시크릿을 미리
> 커밋해 두어도 첫 부팅에서는 호스트 키가 없어 복호화가 실패**한다. 첫 부팅은 항상
> '시크릿 없음' 상태이며, LAN 또는 물리 콘솔 접근이 필요하다. 첫 부팅부터 Tailscale을
> 살리려면 아래 2.3의 '호스트 키 사전 주입'이 필요하다.

### 2.3 첫 부팅 후 — 호스트 키 → 시크릿 → 재배포

sops 수신자가 **호스트 SSH 키**이므로, 호스트가 한 번 부팅해 키를 만든 뒤 시크릿을
암호화한다. 순서를 지킨다.

1. 호스트 공개키를 읽는다.

   ```bash
   ssh root@192.168.0.42 cat /etc/ssh/ssh_host_ed25519_key.pub
   ```

2. `.sops.yaml`의 주석을 풀고 위 공개키를 넣는다. 관리자 age 키가 있으면 함께 넣는다.

3. 예시 파일을 복사해 실제 시크릿을 만들고 암호화한다.

   ```bash
   cp secrets/home-server.example.yaml secrets/home-server.yaml
   $EDITOR secrets/home-server.yaml          # tailscale auth key / dsh env / sing-box
   sops --encrypt --in-place secrets/home-server.yaml
   git add secrets/home-server.yaml          # 암호문은 커밋한다
   ```

4. 재배포한다.

   ```bash
   git add -A && git commit -m "chore: connect home-server secrets"
   just deploy root@192.168.0.42                    # 또는 mjuyoung35@192.168.0.42
   ```

5. 시크릿이 반영된 뒤 서비스가 자동으로 살아나지 않으면 재부팅하거나 개별 재시작한다.

   ```bash
   ssh root@192.168.0.42 'systemctl restart sops-install-secrets tailscaled-autoconnect docker-dsh'
   # 또는: ssh root@192.168.0.42 reboot
   ```

> **왜 두 단계인가.** sops는 `/etc/ssh/ssh_host_ed25519_key`에서 age 키를 유도한다.
> 첫 부팅 전에는 이 키가 없어 암호화 대상(수신자)을 정할 수 없다. 첫 부팅 → 키 확인 →
> 암호화/커밋 → 재배포가 가장 단순하고 안전한 순서다. 이 과정을 자동화하는 것은
> `PROJECT.md`의 다음 마일스톤이다.
>
> **호스트 키 사전 주입(선택).** LAN/콘솔 접근이 없거나 첫 부팅부터 tailnet에 붙이고
> 싶다면, 설치 전에 호스트 ed25519 키를 생성해 `.sops.yaml`에 넣고 시크릿을 암호화한 뒤
> `nixos-anywhere --extra-files`로 개인키를 `/etc/ssh/ssh_host_ed25519_key`에 심는다.
> 그러면 첫 부팅에서 sops가 복호화하고 tailscale-autoconnect까지 이어진다. 단, 새 노드는
> **새 Tailscale IP**를 받으며 기존 Tailscale IP는 사라진다. 이 경로는 아직 자동화되어
> 있지 않다(수동).

### 2.4 접속

**A. Tailscale Services (권장, HTTPS 자동)**

1. Tailscale 관리 콘솔 → **DNS**에서 **HTTPS Certificates**를 활성화한다(ts.net 인증서 발급).
2. **Services** → `dsh` 서비스 정의 (endpoint `tcp:443`).
3. 서버가 **tag 기반 identity**를 쓰도록 auth key 생성 시 `tag:server`를 붙인다.
4. 필요하면 서비스 호스트를 승인한다(또는 autoApprovers).
5. 서버에서 한 번 광고한다.

   ```bash
   ssh root@192.168.0.42 'tailscale serve --service=svc:dsh --https=443 http://127.0.0.1:80'
   ```

6. `https://dsh.<tailnetDomain>` 접속.

구조: `Tailscale Serve`가 TLS를 끝내고 → Caddy `127.0.0.1:80` → `127.0.0.1:3080` (dsh).
Caddy의 `virtualHosts`는 `vars.services`에서 자동 생성되며 **loopback에만 bind**한다.
따라서 tailnet 구성원이 Host 헤더를 위조해 `:80`으로 직접 들어와 서비스 ACL을 우회할 수
없다. ingress는 Tailscale Serve(또는 SSH 터널)뿐이다.

**B. Tailscale Services 없이 확인 (SSH 터널)**

```bash
ssh -N -L 3080:127.0.0.1:3080 root@192.168.0.42
# 브라우저에서 http://localhost:3080
```

> dsh 포트는 `127.0.0.1`에만 바인딩되므로 터널 없이 외부에서 직접 접근할 수 없다(의도).

## 3. 검증

```bash
# 1) 전체 평가/체크
nix flake check

# 2) 카탈로그가 systemPackages로 반영됐는지
nix eval --json .#nixosConfigurations.home-server.config.environment.systemPackages \
  --apply 'ps: map (p: p.name) ps' | jq -r '.[]' | grep -E '^(git|neovim|ripgrep|fd|fzf|just|tmux|curl|jq)-'

# 3) dsh 이미지/포트/볼륨
nix eval --json .#nixosConfigurations.home-server.config.virtualisation.oci-containers.containers.dsh \
  --apply 'c: { inherit (c) image ports volumes environmentFiles; }'

# 4) Caddy 가상호스트 자동 생성 (listenAddresses가 127.0.0.1인지 확인)
nix eval --json .#nixosConfigurations.home-server.config.services.caddy.virtualHosts

# 5) 평문 시크릿이 없는지 (수동 점검)
git grep -nE 'tskey-auth-[A-Za-z0-9]{8,}|BEGIN (OPENSSH|RSA|EC) PRIVATE KEY|age1[a-z0-9]{20,}'
```

기대 결과:

- `nix flake check` → `all checks passed!`
- 2) → `curl-…`, `fd-…`, `fzf-…`, `git-…`, `jq-…`, `just-…`, `neovim-…`, `ripgrep-…`, `tmux-…`
- 3) → `image`가 `devtools-0.2.2-rc.5`, `ports`가 `127.0.0.1:3080:3080`
- 4) → `http://dsh.<tailnetDomain>` 키, `listenAddresses = ["127.0.0.1"]`

---

## 4. 운영

| 명령 | 설명 |
| --- | --- |
| `just check` | `nix flake check` |
| `just preflight` | vars.nix placeholder 검사 (bootstrap이 자동 호출) |
| `just bootstrap <ip>` | 최초 설치 (디스크 삭제, root@) |
| `just deploy <user>@<host>` | `nixos-rebuild switch` 원격 배포 |
| `just secrets-edit` | `sops secrets/home-server.yaml` |

- **배포 = git push + `just deploy`.** 별도 릴리스 태그/버전 파일은 두지 않는다.
- `catalog/tools.toml`에 도구를 추가하면 다음 배포에 자동 반영된다.
- `vars.services`에 서비스를 추가하면 Caddy 가상호스트가 자동으로 생긴다.
  컨테이너 모듈은 같은 `vars.services.<name>.port`를 참조한다.
- 시크릿 갱신: `just secrets-edit` → 커밋 → `just deploy`.
  `sops.secrets.*.restartUnits` 덕분에 dsh/tailscale/sing-box 유닛이 재시작된다.
- 서버를 재설치하면 호스트 SSH 키가 바뀐다. `.sops.yaml`의 수신자를 새 공개키로 갱신하고
  시크릿을 다시 암호화해야 한다(위 2.3의 첫 부팅 절차를 다시 탄다).
- 이미지 업데이트: `containers/dsh.nix`의 태그를 새 고정 버전으로 바꾸고 커밋.

### 보안 메모

- SSH는 키 인증만. `PermitRootLogin = "prohibit-password"`, 비밀번호 로그인 금지.
- `wheel`은 비밀번호 없이 sudo — SSH 키가 곧 root 권한이다. 키를 안전하게 관리한다.
- root SSH 키는 복구 경로다. 평상시 배포/운영은 admin 계정 + sudo를 쓴다.
- dsh 컨테이너는 호스트 홈/`~/.ssh`를 마운트하지 않고, 전용 디렉터리 두 개만 쓴다.
- 컨테이너 포트는 loopback에만 바인딩하고, 공인 인터페이스는 SSH 외 차단한다.
- 이미지 태그는 버전 고정. `latest`/`admin-*`를 쓰지 않는다.
- dsh 내장 Basic Auth는 쓰지 않는다. 접근 제어는 Tailscale ACL이 담당하고 Caddy는
  loopback에서 라우팅만 한다(tailnet 직접 :80 접근 불가).

---

## 5. 다음 단계

- 실제 하드웨어 값 채우고 첫 설치/부팅 검증
- 시크릿 부트스트랩 자동화 (호스트 키 사전 주입 → 첫 부팅부터 tailscale up)
- 재설치/호스트 키 교체 시 새 노드의 Tailscale IP·MagicDNS 이름 정리 절차 문서화
- chezmoi dotfiles 및 `catalog/render.py`(비-NixOS 투영), mise/metapac 연동
- 추가 서비스(QuickSilver 등)와 모니터링(Beszel/Homepage) 모듈
- 필요 시 Caddy TLS 승격(caddy-tailscale 플러그인 또는 실제 도메인 + DNS-01)

자세한 배경·결정·열린 질문은 [`PROJECT.md`](./PROJECT.md)에 이어서 기록한다.
