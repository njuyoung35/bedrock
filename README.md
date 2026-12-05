# bedrock

개인 소프트웨어 설정의 **substrate**. NixOS flake 선언과 (앞으로) chezmoi dotfiles를
한 저장소에 모아, "내 컴퓨터는 무엇으로 이루어져 있는가"를 한 곳에서 답한다.

지금의 범위는 **집에 있는 LG Gram 노트북을 NixOS 홈서버로 전환**하는 것이다. 원래
명세서의 i5-14500 데스크톱이 아니라, 실제 대상은 i5-8265U / 23GB / Wi-Fi only 노트북이며
Windows·데이터와 디스크를 공유한다. 그래서 **파티션 보존 설치**가 이 저장소의 핵심
제약이다. 데스크톱·추가 서비스·chezmoi 투영은 다음 단계다.

- 프로젝트의 큰 흐름과 결정 기록: [`PROJECT.md`](./PROJECT.md)
- 에이전트/사람의 작업 진입점: [`AGENTS.md`](./AGENTS.md). 실행 컨텍스트
  (dsh 컨테이너 / NixOS 호스트 / 워크스테이션)를 먼저 판별하고 해당 가이드로 라우팅한다.
- 버전 관리 방침: semver/keepachangelog/conventional commits를 강제하지 않는다.
  릴리스 태그 대신 `PROJECT.md` 한 문서에서 연대기를 관리한다.

---

## 1. 현재 대상과 경계

| 계층 | 선택 |
| --- | --- |
| 하드웨어 | LG Gram 15ZD990, Intel i5-8265U, 23GB RAM, Wi-Fi only |
| 부팅 | UEFI, **현재 Secure Boot enabled** → 설치 전 BIOS에서 disable 필요 |
| 부트로더 | GRUB (ESP에 EFI 바이너리, 커널/initrd는 ext4 `/boot`) |
| 디스크 | WD Blue SN570 1TB `nvme0n1` 공유. Windows(sda)·데이터(p4)는 불가침 |
| 설치 | **USB NixOS ISO 수동 설치 완료** (2026-12-04, p5를 `mkfs.ext4 -F`로 명시 포맷). 재설치는 §3.4 |
| 네트워크 | NetworkManager(Wi-Fi), Tailscale, Tailscale Serve/Services |
| 시크릿 | sops-nix, 호스트 SSH Ed25519 키에서 age 키 유도 |
| 컨테이너 | Docker + `ghcr.io/smanx/deepseek-harness:devtools-latest` (devtools 변형 추적) |

### 디스크 지도 (절대 지우면 안 되는 것 포함)

| 장치 | 역할 | 이 저장소의 동작 |
| --- | --- | --- |
| `sda` 238.5G | Windows (ESP `sda2`, C: `sda4` 등) | **건드리지 않음** |
| `nvme0n1p1` 1M | 예약/부트 | 건드리지 않음 |
| `nvme0n1p2` 127M | Windows 예약/복구 추정 | 건드리지 않음 |
| `nvme0n1p3` 100M vfat | 기존 Debian ESP (`/boot/efi`) | **포맷하지 않고 그대로 마운트** (GRUB만 추가) |
| `nvme0n1p4` 465.7G NTFS | Windows 데이터(D/E) | **건드리지 않음** |
| `nvme0n1p5` 232.8G ext4 | NixOS 루트 (현재 7.8G/229G 사용) | 재설치 시 **이 파티션만 포맷** |
| `nvme0n1p6` 7.5G swap | Debian swap | **포맷하지 않고 재사용** |

- Windows Boot Manager는 `sda2`(PARTUUID `e949…`)에 있다. `nvme0n1p3`는 Debian ESP이므로
  GRUB를 설치해도 Windows 부팅 파일은 지워지지 않는다.
- 100M ESP에는 68M 여유가 있다. systemd-boot는 커널/initrd를 ESP에 넣어 공간이 빠듯하므로
  **GRUB + ext4 `/boot`**를 쓴다. ESP에는 GRUB EFI 바이너리만 들어간다.

### SSoT(단일 진실 공급원)

| 무엇 | 파일 | 파생되는 것 |
| --- | --- | --- |
| L1 도구 | [`catalog/tools.toml`](./catalog/tools.toml) | `environment.systemPackages` |
| L2 프로필 | [`dots/`](./dots) | chezmoi(dotfiles) + mise(도구) |
| 호스트·서비스 메타데이터 | [`nixos/hosts/mantle/vars.nix`](./nixos/hosts/mantle/vars.nix) | disko 파티션, SSH 키, Tailscale 도메인, Tailscale Serve 엔드포인트, dsh 포트·workspace 경로 |
| 시크릿 | `secrets/mantle.yaml` (sops 암호문, 커밋) | `/run/secrets/{tailscale_authkey,dsh_env,singbox_config}` |

> flake는 **git이 추적하는 파일만** 본다. 새 파일(특히 `secrets/mantle.yaml`)은
> `git add` 후에 `nix flake check`와 배포에 반영된다.

---

## 2. 설치 전제 (하나라도 빠지면 중단)

### 2.1 백업 — **필수**

- 재설치하면 `nvme0n1p5`(현재 NixOS 루트)를 포맷한다. Docker 볼륨(`/var/lib/dsh`),
  홈, `/var/lib` 등 필요한 데이터를 **먼저 백업**한다. 최초 전환 당시 이 파티션은
  Debian 루트였고 211G/229G를 쓰고 있었다(현재는 7.8G/229G).
- `sda`와 `nvme0n1p4`는 건드리지 않지만, 백업 없이 진행하지 않는다.
- 지금은 Debian이 아니라 NixOS가 이 파티션에서 돌고 있다. 백업 대상도 NixOS 상태다
  (dsh 볼륨, `/var/lib/dsh/workspace`의 체크아웃, sops 관리자 age 키).

### 2.2 Secure Boot 끄기 — **필수**

전환 전 이 노트북은 `mokutil --sb-state` → `SecureBoot enabled`였다. NixOS GRUB는
서명되지 않았으므로 **Secure Boot가 켜져 있으면 부팅되지 않는다.**

1. 재부팅 후 BIOS(F2) → Security → Secure Boot → **Disabled**.
2. Windows BitLocker가 켜져 있다면 복구 키를 먼저 확인한다(현재 NTFS로 보아 BitLocker는
   아닌 것으로 보이지만 Windows에서 확인).
3. 저장 후 NixOS 설치를 진행한다. Windows 파티션은 그대로 남는다.

> Secure Boot를 유지해야 한다면 `lanzaboote`(서명된 systemd-boot/UKI)가 필요하다. 100M
> ESP와 68M 여유로는 UKI 1개도 빠듯해 이번 MVP 범위에서는 권장하지 않는다.

### 2.3 설치 네트워크

이 노트북은 Wi-Fi only다. USB ISO로 부팅한 설치 환경에서는 Ethernet, Android USB
테더링, 또는 TTY `nmtui`로 Wi-Fi를 직접 연결한다. 설치 환경은 부팅할 때마다 새로
구성되므로 Wi-Fi 프로필이 남아 있지 않다고 가정한다.

---

## 3. 설치

### 3.1 `vars.nix` 확인

현재 대상 서버의 값이 이미 들어가 있다. 하드웨어/디스크가 바뀌면 여기만 고친다.

| 항목 | 현재 값 | 확인 |
| --- | --- | --- |
| `hostName` | `mantle` | 새 Tailscale 노드 이름. 기존 `njuyoung35`와 다름 |
| `admin.name` | `njuyoung35` | 현재 서버 계정과 동일 |
| `admin.sshKeys` | ed25519 공개키 | 현재 서버 authorized_keys의 키 |
| `disk.rootPartition` | p5 PARTUUID | **포맷 대상** |
| `disk.espPartition` | p3 PARTUUID | **보존 대상** |
| `disk.swapPartition` | p6 PARTUUID | **재사용 대상** |
| `tailnetDomain` | `crayfish-heptatonic.ts.net` | Tailscale MagicDNS suffix |

`vars.nix`의 PARTUUID는 `lsblk -o NAME,PARTUUID`로 확인할 수 있다.

### 3.2 검사

```bash
just preflight
just check
```

`just preflight`는 placeholder/PARTUUID 형식만 검사한다. 현재는 통과해야 한다.
`nix flake check`도 통과해야 한다.

### 3.3 nixos-anywhere 경로 — **제거됨**

초기 설치에는 `nixos-anywhere`를 썼지만, 공유 디스크에서 disko가 p5를 wipefs하지 않고
기존 Debian ext4 위에 NixOS를 덮어 부팅이 깨졌다(PROJECT.md 2026-12-04). 이후
`just bootstrap`과 nixos-anywhere 안내를 저장소에서 제거했고, disko의 `destroy`도
`false`로 내렸다. 설치와 재설치는 **§3.4 하나만** 쓴다.

### 3.4 USB NixOS ISO로 직접 설치 (현재 유일한 경로)

NixOS ISO로 부팅한 뒤(이더넷 또는 `nmtui` Wi-Fi):

```bash
# 1) 네트워크 (nmtui 또는 Ethernet)
nmtui

# 2) p5만 강제 포맷 (기존 ext4가 있어도 -F 필수)
sudo mkfs.ext4 -F /dev/disk/by-partuuid/23bae573-7483-42a6-805d-e24d81398db9
sudo mount /dev/disk/by-partuuid/23bae573-7483-42a6-805d-e24d81398db9 /mnt
sudo mkdir -p /mnt/boot/efi
sudo mount /dev/disk/by-partuuid/6bf1e0d9-08a0-4b28-ae10-1e69f90c63f8 /mnt/boot/efi

# 3) 공개 레포에서 바로 설치 (또는 clone 후 .#mantle)
sudo nixos-install --flake github:njuyoung35/bedrock#mantle --no-root-passwd --root /mnt
```

설치 후 재부팅하면 GRUB가 p3 ESP에 추가되어 있고, 커널/initrd는 p5의 `/boot`에 있다.

### 3.5 첫 부팅 — Wi-Fi, 호스트 키, 시크릿

첫 부팅 직후 접속은 **LAN IP**로 한다. 아직 Tailscale 인증 전이라 `mantle`/`100.x`는 없다.

```bash
ssh njuyoung35@<LAN-IP>    # 또는 ssh root@<LAN-IP>
# 콘솔 비밀번호가 필요하면: ssh -t root@<LAN-IP> passwd njuyoung35
```

첫 부팅은 sops 시크릿이 없고, 호스트 키도 이제 막 생성된 상태다. **LAN/TTY로 들어가서**
다음을 진행한다.

1. TTY에서 Wi-Fi 연결 (NetworkManager).

   ```bash
   nmtui
   # 또는: nmcli device wifi connect "Sagrada F_5G" password '...'
   ```

2. 호스트 키 확인 후 `.sops.yaml`에 공개키 추가.

   ```bash
   cat /etc/ssh/ssh_host_ed25519_key.pub
   ```

3. 시크릿 생성/암호화/커밋 (개발 머신에서).

   ```bash
   cp secrets/mantle.example.yaml secrets/mantle.yaml
   $EDITOR secrets/mantle.yaml
   sops --encrypt --in-place secrets/mantle.yaml
   git add secrets/mantle.yaml
   ```

4. 재배포.

   ```bash
   just deploy njuyoung35@<host>    # 또는 root@<host>
   ```

5. Tailscale이 sops auth key 없이 내려가 있으면, TTY에서 수동으로 올리고 폰으로 승인.

   ```bash
   sudo tailscale up
   # 출력된 URL/QR을 폰에서 승인
   ```

6. `dsh_env`는 mantle에서 호스트 키로 직접 채운다(개발 머신에 개인키를 복사하지 않는다).

   ```bash
   ssh root@<LAN-IP>
   mkdir -p /var/lib/dsh/workspace
   git clone https://github.com/njuyoung35/bedrock /var/lib/dsh/workspace/bedrock
   cd /var/lib/dsh/workspace/bedrock
   nix shell nixpkgs#sops -c env EDITOR=nvim sops secrets/mantle.yaml
   # dsh_env 블록에 KEY=VALUE 추가 → 저장하면 sops가 재암호화
   git add secrets/mantle.yaml && git commit -m "fill dsh_env" && git push
   just rebuild
   ```

   또는 시크릿 반영 후 `sudo systemctl restart sops-install-secrets
   tailscaled-autoconnect docker-dsh`.

> **호스트 키 타이밍.** sops는 `Before=sysinit.target`, 호스트 키는 multi-user의
> `sshd-keygen`에서 생성된다. 그래서 **시크릿을 미리 커밋해도 첫 부팅에서는 복호화가
> 실패**한다. 첫 부팅은 항상 시크릿 없이 TTY/LAN으로 들어간다. 첫 부팅부터 Tailscale을
> 살리려면 설치 전에 호스트 SSH 키를 파티션에 미리 심어두는 별도 절차가 필요하다.

### 3.6 접속

**A. Tailscale Services (권장, HTTPS 자동)**

1. Tailscale 관리 콘솔 → **DNS**에서 **HTTPS Certificates** 활성화.
2. **Services** → `dsh` 서비스 정의 (`tcp:443`).
3. 새 노드가 **tag 기반 identity**를 쓰도록 auth key에 `tag:server`를 붙인다.
4. 서비스 호스트 승인(또는 autoApprovers).
5. `https://dsh.crayfish-heptatonic.ts.net` 접속.

광고는 [networking.nix](./nixos/modules/networking.nix)의 `services.tailscale.serve`가
선언적으로 처리한다. `vars.services`의 각 항목이 `svc:<subdomain>` → `tcp:443` →
`http://127.0.0.1:<port>`로 등록되고, `tailscale serve set-config --all`로 적용된다.
수동 `tailscale serve` 명령은 필요 없다.

**B. Tailscale Services 없이 (SSH 터널)**

```bash
ssh -N -L 3080:127.0.0.1:3080 njuyoung35@<LAN-IP>
# 브라우저에서 http://localhost:3080
```

기존 Tailscale 노드 `njuyoung35`는 offline으로 남는다. 새 노드는 `mantle`이므로
관리 콘솔에서 기존 노드를 삭제하고 새 주소를 확인한다.

---

## 4. 검증

```bash
# 1) 전체 평가/체크
nix flake check

# 2) 디스크 대상: root만 destroy=true, ESP는 false
nix eval --json .#nixosConfigurations.mantle.config.disko.devices.disk \
  --apply 'd: builtins.mapAttrs (n: v: { inherit (v) device destroy; }) d'

# 3) 파일시스템: / 와 /boot/efi
nix eval --json .#nixosConfigurations.mantle.config.fileSystems \
  --apply 'fs: builtins.mapAttrs (n: v: { inherit (v) device fsType; }) fs'

# 4) 부트로더
nix eval --json .#nixosConfigurations.mantle.config.boot.loader \
  --apply 'l: { grub = l.grub.enable; efiMount = l.efi.efiSysMountPoint; }'

# 5) 카탈로그 패키지
nix eval --json .#nixosConfigurations.mantle.config.environment.systemPackages \
  --apply 'ps: map (p: p.name) ps' | jq -r '.[]' | grep -E '^(git|neovim|ripgrep|fd|fzf|just|tmux|curl|jq)-'

# 6) dsh 컨테이너
nix eval --json .#nixosConfigurations.mantle.config.virtualisation.oci-containers.containers.dsh \
  --apply 'c: { inherit (c) image ports volumes environmentFiles extraOptions; }'

# 7) Tailscale Serve 엔드포인트 (svc:<subdomain> → tcp:443 → 127.0.0.1:<port>)
nix eval --json .#nixosConfigurations.mantle.config.services.tailscale.serve.services \
  --apply 's: builtins.mapAttrs (n: v: v.endpoints) s'

# 8) 평문 시크릿 점검
#    age1... 은 *공개* 수신자라 커밋해도 된다(.sops.yaml). 여기서는 개인키/토큰만 찾는다.
git grep -nE 'tskey-auth-[A-Za-z0-9]{8,}|BEGIN (OPENSSH|RSA|EC) PRIVATE KEY|AGE-SECRET-KEY-1[A-Z0-9]{10,}'
```

기대 결과:

- `nix flake check` → `all checks passed!`
- 2) → `root.destroy=true`, `esp.destroy=false`
- 3) → `/` ext4, `/boot/efi` vfat
- 4) → `grub=true`, `efiMount="/boot/efi"`
- 7) → `svc:dsh`/`svc:qs` 가 각각 `tcp:443` → `http://127.0.0.1:<port>`

---

## 5. 운영

| 명령 | 설명 |
| --- | --- |
| `just check` | `nix flake check` |
| `just context` | 실행 컨텍스트와 읽어야 할 가이드 출력 |
| `just preflight` | vars placeholder/PARTUUID 검사 |
| `sudo just workspace-migrate` | 기존 체크아웃을 공유 workspace로 이동, 이전 위치는 심볼릭 링크로 유지 |
| `sudo just rebuild` | 현재 체크아웃의 flake로 mantle 호스트 재빌드 |
| `just deploy <user>@<host>` | `nixos-rebuild switch` 원격 배포 |
| `sudo just secrets-edit` | mantle root. sops 편집 (저장 시 자동 재암호화) |
| `sudo just secrets-check` | 암호문 여부 + 실제 복호화 + `nix flake check` + 공백 검사 |
| `just secrets-commit [msg]` | `secrets/mantle.yaml`만 커밋 (sudo 불필요) |
| `sudo just secrets-deploy` | `just rebuild`와 같은 호스트 재빌드 |
| `sudo just secrets-verify` | sops 서비스, `/run/secrets`, docker-dsh, dsh HTTP 확인 |
| `sudo just secrets-apply [msg]` | check → commit → deploy → verify 일괄 |

- 서버의 공유 체크아웃에서 수정한 내용은 **호스트에서 `sudo just rebuild`**로 적용한다.
  개발 머신에서는 `just deploy <user>@<host>`를 쓸 수 있다. GitHub 동기화는 별도
  `git commit`/`git push`로 수행한다. 릴리스 태그/버전 파일은 두지 않는다.
- `catalog/tools.toml`은 **L1(호스트 baseline)만** 담는다. 개발 도구는 `dots/dot_config/mise/config.toml`(L2)에 있다.
  L1에 넣을지 판단하는 기준은 그 파일 머리말에 있다.
- `vars.services`에 서비스를 추가하면 Tailscale Serve 엔드포인트가 자동으로 등록된다.
  dsh 컨테이너 안에서 도는 서비스는 `publishFromDsh = true`를 주면 호스트 루프백으로
  포트가 열린다(`vars.services.qs` 참고). 아래 "컨테이너 서비스를 tailnet 도메인으로
  노출" 참고.
- 시크릿 갱신은 mantle root에서 `just secrets-edit` → `just secrets-apply`.
  - root가 아니면 `sudo just ...` (레시피 내부에는 sudo가 없다).
  - sops는 `/root/.config/sops/age/keys.txt`(관리자 age 키)를 사용하고, `nix shell nixpkgs#sops`로 실행한다.
  - `secrets-apply`는 check → commit → deploy → verify를 순서대로 실행한다.
  - GitHub 반영은 암호문을 개발 머신으로 복사해 push하거나 서버에 git 인증을 설정한다.
  `sops.secrets.*.restartUnits`가 dsh/tailscale을 재시작한다(sing-box 서비스는 제거됨).
- 재설치하면 호스트 SSH 키가 바뀐다. `.sops.yaml` 수신자를 새 키로 갱신하고 시크릿을
  다시 암호화해야 한다.

### 공유 workspace와 bedrock 위치

| 무엇 | mantle 호스트 | dsh 컨테이너 |
| --- | --- | --- |
| 공유 workspace | `/var/lib/dsh/workspace` | `/workspace` |
| bedrock 체크아웃 (`BEDROCK_DIR`) | `/var/lib/dsh/workspace/bedrock` | `/workspace/bedrock` |
| dsh 설정·상태 | `/var/lib/dsh/data` | `/root/.dsh` |

`vars.workspace`가 양쪽 workspace 경로를 선언한다. dsh는 `/workspace`를 작업
디렉터리로 시작한다. **dsh에서 `/workspace/bedrock`을 편집하고, mantle 호스트에서
`sudo just rebuild`로 적용한다.** 컨테이너에는 호스트의 Nix 데몬·Docker 소켓·SSH 키를
추가로 연결하지 않으므로, 재빌드 명령은 호스트에서 실행한다.

기존 `/root/bedrock` 설치를 옮길 때는 변경된 파일을 기존 체크아웃에 먼저 반영한 뒤,
호스트에서 실행한다. 대상 폴더가 이미 있으면 덮어쓰지 않는다. `.git`과 커밋하지 않은
파일도 체크아웃 전체와 함께 이동하며, `/root/bedrock`에는 호환 심볼릭 링크를 남긴다.

```bash
cd /root/bedrock
sudo just workspace-migrate
cd /var/lib/dsh/workspace/bedrock
sudo just rebuild
sudo just secrets-verify
```

`justfile`은 자신의 위치로부터 flake 경로를 계산하므로, 이후에는 `/root/bedrock`에
의존하지 않는다. 관리자 age 키는 기존 `/root/.config/sops/age/keys.txt`에 유지한다.
호스트 전용 수정 명령은 mantle 여부·root 권한·읽기 전용 파일시스템을 검사한다.
HTTP 검증은 4xx/5xx를 실패로 처리하므로, 컨테이너만 살아 있고 dsh 백엔드가 내려간
502 상태를 성공으로 표시하지 않는다.

### 계층: L1(OS) / L2(사용자 프로필)

| 계층 | 무엇 | 위치 | 적용 방법 |
| --- | --- | --- | --- |
| L0 | 부팅·디스크·네트워크·서비스·시크릿 | `nixos/`, `vars.nix` | `sudo just rebuild` |
| L1 | 호스트 baseline 도구(셸·복구·운영) | `catalog/tools.toml` | rebuild |
| L2 | dotfiles + 개발 도구 | `dots/` | rebuild 시 자동 또는 `just user-env` |
| L3 | 컨테이너 이미지 | `vars.services.dsh` | 이미지 태그 교체 |

L2는 **Nix 밖에** 있다. 같은 `dots/`를 NixOS가 아닌 배포판·macOS에도 그대로 적용하는 것이 목적이다.

- dotfiles: chezmoi가 `dots/`를 `$HOME`에 적용
- 도구: mise가 `dots/dot_config/mise/config.toml`대로 설치 (NixOS systemPackages에 넣지 않는다)
- 캐시: 설치본은 `MISE_DATA_DIR`, 아카이브는 `MISE_CACHE_DIR`. 호스트는 `$HOME` 아래, 컨테이너는 `/root/.dsh`(영속 볼륨)
- 적용: `bash scripts/user-env.sh`. 호스트에서는 `bedrock-user-env.service`가 재빌드·부팅 때 자동 실행하고, 컨테이너에는 systemd가 없어 수동/에이전트 실행이다
- 실패해도 스위치·부팅을 막지 않는다. `systemctl --failed`, `journalctl -u bedrock-user-env`로 확인한다

### 다른 호스트 부트스트랩 (NixOS가 아닌 호스트)

**OS 패키지 매니저를 라우팅하지 않는다.** OS마다 다른 일은 **Nix 설치 단 하나**이고,
그 다음은 Nix가 처리한다.

```bash
bash scripts/bootstrap-host.sh            # 계획만 출력
bash scripts/bootstrap-host.sh --apply    # 실제 실행 (sudo 없이)
# 호스트에 just가 있으면: just bootstrap-host / just bootstrap-host --apply
```

| 단계 | 하는 일 | OS 분기 |
| --- | --- | --- |
| 1 | Nix 확보 | ✅ **유일한 분기** (apt / pacman / brew / 공식 설치 안내) |
| 2 | `catalog/tools.toml`의 L1을 `nix profile install` | 없음 |
| 3 | `scripts/user-env.sh` (chezmoi + mise) | 없음 |

NixOS 호스트에서는 2단계를 건너뛴다(L1이 이미 `environment.systemPackages`에 있다).

**mise만으로 L2를 덮지 않는 이유**: mise는 버전 관리자다. 릴리스 아티팩트가 있는 도구는
잘 다루지만 `zsh`·`tree`처럼 배포판 패키지로 존재하는 것은 다루지 못한다. 그 구멍을 Nix가
메운다 — macOS(x86_64/aarch64)와 임의의 Linux에서 같은 nixpkgs를 쓰므로, 호스트마다 다른
패키지 매니저를 부르는 코드가 필요 없다.

로그인 셸 변경은 자동화하지 않는다(계정 속성이라 sudo가 필요하다).

```bash
chsh -s "$(command -v zsh)"
```

### 실행 컨텍스트 식별

dsh는 호스트 정보를 직접 볼 수 없다. 호스트의 `dsh-host-context.service`가 공유
workspace 루트에 마커를 남기고(`/var/lib/dsh/workspace/.host-context`, 컨테이너에서는
`/workspace/.host-context`), `scripts/host-context.sh`가 그 파일과 런타임을 함께 보고
컨텍스트를 판정한다.

```bash
bash scripts/host-context.sh     # 컨테이너에는 just가 없으므로 이 형태로 쓴다
just context                     # 호스트/워크스테이션에서는 이 형태도 가능
```

| 출력 키 | 의미 |
| --- | --- |
| `context` | `dsh-container` / `nixos-host` / `workstation` |
| `host_name`, `host_fingerprint` | 공유 workspace를 소유한 호스트. machine-id는 12자 해시만 |
| `host_match` | 마커의 호스트와 현재 호스트가 일치하는지 |
| `can_rebuild` | 현재 컨텍스트에서 재빌드가 가능한지 |
| `guide` | 읽어야 할 문서 경로 (`docs/contexts/*.md`) |

마커는 저장소 밖(workspace 루트)에 있으므로 git에 들어가지 않는다. 마커가 없으면
`unknown`이 되고, 그 경우 호스트 신원에 의존하는 판단을 하지 않는다.

### 컨테이너 → 호스트 재빌드 게이트웨이

dsh 컨테이너는 호스트를 직접 조작할 수 없다. 재빌드만 예외로, **강제 명령 SSH**로
한 가지 동작을 요청할 수 있다([apply-gateway.nix](./nixos/modules/apply-gateway.nix)).

```bash
# 컨테이너 안에서
bash scripts/host-apply.sh
```

호스트의 `bedrock-apply-root`가 root로 하는 일은 고정돼 있다: **커밋 확인 →
`just check` → `nixos-rebuild switch`**. 클라이언트가 보낸 인자는 무시된다
(`restrict,command=`).

| 구성 | 값 |
| --- | --- |
| 계정 | `bedrock-apply` (`vars.applyGateway.user`) |
| 키 | `/var/lib/dsh/keys/bedrock-apply/` — 부팅 시 자동 생성 |
| 접속 주소 | `172.17.0.1:22` (docker bridge gateway, tailnet에 노출하지 않음) |
| sudoers | `bedrock-apply-root` 한 파일만 NOPASSWD |

기본 sshd authorized_keys 경로는 그대로 두고 `services.openssh.authorizedKeysFiles`에
`/var/lib/dsh/keys/%u/authorized_keys`만 `mkAfter`로 추가한다. 디렉터리는 root 0700이다.

**한계**: 임의 셸은 막지만 **임의 NixOS 설정은 막지 못한다.** 컨테이너가 flake를 고쳐
커밋하면 그 설정이 다음 재빌드에서 root로 적용된다. 저장소 쓰기 권한은 여전히 root와
등가이고, 커밋 전 diff 검토가 실질 방어선이다.

### 콘솔·전원 (노트북을 서버로 쓸 때)

`vars.console`이 SSoT이고 [power.nix](./nixos/modules/power.nix)가 소비한다.

| 항목 | 기본값 | 동작 |
| --- | --- | --- |
| `backlightPercent` | 20 | 부팅 후 패널 밝기를 20%로 낮춘다 |
| `blankSeconds` | 300 | 5분 무입력 시 VT를 비운다. 아무 키로 복귀 |
| `ignoreLidSwitch` | true | 뚜껑을 닫아도 suspend하지 않는다 |

- 백라이트 조정은 `console-backlight.service`가 `systemd-backlight@`(저장값 복원) 뒤에
  수행한다. 백라이트가 없는 하드웨어에서는 조용히 넘어간다.
- VT 블랭킹은 커널 파라미터 `consoleblank=`로 처리하므로 `setterm` 같은 런타임 도구가
  필요 없다. 0이면 블랭킹하지 않는다.
- 뚜껑을 닫으면 방열이 나빠진다. 장시간 부하 전에는 온도를 확인한다.

### VS Code Remote-SSH

호스트에는 [remote-dev.nix](./nixos/modules/remote-dev.nix)의 `programs.nix-ld.enable = true`
한 줄만 추가했다. VS Code 서버가 `/lib64/ld-linux-x86-64.so.2`를 요구하는데 NixOS에는 그
경로가 없어서, nix-ld shim이 그 자리를 대신한다. `tar`/`gzip`/`bash`는 NixOS 기본
패키지(corePackages)에 이미 있으므로 추가로 설치하지 않는다.

```bash
ssh njuyoung35@<tailnet-ip>     # 또는 mantle (MagicDNS)
# VS Code → Remote-SSH → 위 호스트
```

서버 바이너리는 호스트 홈의 `~/.vscode-server`에 내려간다.

### 컨테이너 서비스를 tailnet 도메인으로 노출

게이트가 두 개다. 둘 다 뚫어야 밖에서 닿는다.

1. **컨테이너 → 호스트**: docker 포트 게시. `vars.services.<name>.publishFromDsh = true`면
   dsh 컨테이너가 `127.0.0.1:<port>`로 내보낸다(호스트 루프백에만, LAN 비노출).
2. **호스트 → tailnet**: `services.tailscale.serve`가 `svc:<subdomain>` → `tcp:443` →
   `http://127.0.0.1:<port>` 엔드포인트를 **선언적으로** 등록한다. 서비스 정의·호스트
   승인·ACL은 콘솔 수동 작업이다.

> **바인딩 주의.** docker의 포트 게시는 컨테이너 IP로 DNAT한다. 컨테이너 안 프로세스가
> `127.0.0.1:<port>`에만 바인딩하면 게시해도 호스트에서 `Connection refused`가 된다.
> 반드시 `0.0.0.0:<port>`(또는 컨테이너 IP)에 바인딩한다.

현재 구성:

| 무엇 | 값 |
| --- | --- |
| `vars.services` | `dsh` 3080, `qs` 18081 |
| 컨테이너 게시 | `127.0.0.1:3080:3080`, `127.0.0.1:18081:18081` |
| Tailscale Serve | `svc:dsh` → `http://127.0.0.1:3080`, `svc:qs` → `http://127.0.0.1:18081` |
| 공개 이름 | `https://dsh.<tailnetDomain>`, `https://qs.<tailnetDomain>` |

새 서비스를 추가하는 순서:

1. `vars.nix`의 `services`에 항목 추가(포트·서브도메인, 컨테이너 안이면 `publishFromDsh`).
2. 재빌드. Serve 엔드포인트 등록은 자동이고, 포트 게시는 컨테이너 재생성이 필요하다.
3. 콘솔에서 서비스 정의(`tcp:443`)와 호스트 승인.

확인:

```bash
sudo tailscale serve status
curl -fsS -o /dev/null -w 'qs:%{http_code}\n' http://127.0.0.1:18081/
```

### Tailscale SSH 접근 — 22번이 막힐 때

호스트 쪽은 이미 열려 있다. `networking.firewall.trustedInterfaces = [ "tailscale0" ]`가
tailscale0을 통째로 신뢰하고, `services.openssh.openFirewall = true`가 22번을 모든
인터페이스에 허용한다. 그래서 **재빌드로는 해결되지 않는다.** 막는 계층은 Tailscale의
패킷 필터(접근 정책)다.

mantle 안에서 진단한다.

```bash
ss -tlnp | grep ':22'                          # sshd가 전 주소 :22에 listen하는지
sudo tailscale ip -4                           # 접속에 쓸 tailnet 주소
sudo nft list ruleset | grep -A4 tailscale     # 'iifname "tailscale0" accept' 확인
sudo tailscale ping <client>                   # TSMP. 응답해도 TCP 22 허용은 아니다
```

`tailscale ping`은 되는데 TCP 22가 안 되면 접근 정책 문제다. 관리 콘솔 →
**Access Controls**에서 관리자 → mantle의 22번을 허용한다.

```jsonc
{
  "grants": [
    // dsh 웹(TLS는 Tailscale Serve가 종료)
    { "src": ["autogroup:admin"], "dst": ["tag:server"], "ip": ["443"] },
    // 호스트 SSH — svc:dsh:443과 별개 항목이다
    { "src": ["autogroup:admin"], "dst": ["tag:server"], "ip": ["22"] }
  ]
}
```

mantle에 `tag:server`가 없으면 `"dst"`를 `["mantle"]` 또는 `["*"]`로 바꾼다. 정책은
서버에서 즉시 적용되므로 **재빌드도, tailscaled 재시작도 필요 없다.** 갱신 후
클라이언트에서 `tailscale status`로 mantle 주소를 확인하고 접속한다.

증상 구분: `Connection timed out`은 필터 드롭, `Connection refused`는 필터를 통과한
뒤 sshd가 없거나 포트가 닫힌 경우다. 일반 OpenSSH를 쓰므로 `tailscale up --ssh`
(Tailscale SSH)를 켤 필요는 없다.

### 보안 메모

- SSH는 키 인증만. `PermitRootLogin = "prohibit-password"`, 비밀번호 로그인 금지.
- `wheel`은 비밀번호 없이 sudo — SSH 키가 곧 root 권한이다. 키를 안전하게 관리한다.
- root SSH 키는 복구 경로다. 평상시 배포/운영은 admin 계정 + sudo를 쓴다.
- **관리자/root는 콘솔 비밀번호가 없다(SSH 키 전용).** 콘솔 로그인이 필요하면
  `ssh -t root@<host> passwd njuyoung35`로 별도 설정한다.
- mantle의 관리자 age 키 `/root/.config/sops/age/keys.txt`는 백업한다. 잃으면
  sops CLI 편집이 불가능해진다(서비스 복호화는 호스트 키로 계속 가능).
- dsh 컨테이너는 호스트 홈/`~/.ssh`를 마운트하지 않고, 전용 디렉터리 두 개만 쓴다.
- 컨테이너 포트는 loopback에만 바인딩하고, 공인 인터페이스는 SSH 외 차단한다.
- 이미지 태그는 `devtools-latest`(devtools 변형 추적). `latest`/`admin-*`는 금지 —
  `latest`는 devtools 레이어가 빠진 별도 변형이다(PROJECT.md 2026-12-05).
- dsh 내장 Basic Auth는 쓰지 않는다. 접근 제어는 Tailscale ACL이 담당한다. 각 서비스는
  443에서 Tailscale Serve가 TLS를 끝내고 호스트 루프백 포트로만 넘긴다.
- **Secure Boot는 꺼져 있어야 한다.** 켜야 하면 lanzaboote/서명 키 설계가 별도로 필요하다.

---

## 6. 다음 단계

설치는 끝났다(§3.4, 2026-12-04). 남은 일은 다음과 같다.

- **Tailscale 접근 정책 정리** — 관리자 → mantle TCP 22 허용을 `svc:dsh:443`과 별도
  항목으로 명시. 호스트 방화벽은 이미 열려 있으므로 콘솔 정책만 고치면 된다
  (위 "Tailscale SSH 접근 — 22번이 막힐 때").
- 첫 부팅부터 tailnet에 붙는 호스트 키 사전 주입 자동화
- chezmoi dotfiles 및 `catalog/render.py`(비-NixOS 투영), mise/metapac 연동
- 추가 서비스(QuickSilver 등), 모니터링(Beszel/Homepage), 백업
- Secure Boot를 유지해야 할 경우 lanzaboote/UKI 설계

자세한 배경·결정·열린 질문은 [`PROJECT.md`](./PROJECT.md)에 이어서 기록한다.
