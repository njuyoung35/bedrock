# bedrock — 변경 기록

> 날짜별 결정과 변경의 연대기다. 최신 항목이 위에 온다. semver 태그와 Conventional Commits,
> 기계적 릴리스 노트는 강제하지 않는다. 대신 "왜 지금 이렇게 생겼는가"를 남긴다. 오래된
> 항목은 지우지 않는다. 현재 상태와 운영 원칙은 [PROJECT.md](PROJECT.md)에 있다.

---

## 연대기

### 2026-12-10 — VERSION 기준 릴리스 자동화

릴리스 절차를 `just release`로 묶었다. `VERSION` 파일이 마지막 발행 버전을 보관하고,
`scripts/release.sh`가 오늘 날짜와 기존 로컬/원격 태그를 확인해 겹치지 않는 다음 버전을
고른다. clean·main·origin/main 조상 조건을 검사하고, VERSION 커밋 → 로컬 태그 → main push →
태그 push 순서로 진행한다. 중간 실패 후 재실행하면 HEAD의 릴리스 커밋/태그를 보고 이어간다.
`just release-plan`은 변경 없이 다음 버전과 커밋만 보여 준다.

### 2026-12-10 — 숫자 선택에 범위·전체·블랙리스트 문법 추가

번호 메뉴에서 `1,3` 외에 `1-4`(범위), `all`(전체), `all,-3`(3 제외), `-3`(전체에서 3 제외)을
받는다. 공백은 무시하고, 범위를 벗어나거나 뒤집힌 범위는 적용하지 않고 다시 묻는다. Gum
다중 선택 경로는 그대로이며, 두 UI 모두 같은 도구 목록과 계획을 만든다.

### 2026-12-10 — tools.toml 계층화, alias 생성, Neovim 시드, 다중 패키지 매니저

**배경.** `[l1.git]`처럼 항목마다 접두사를 붙이는 형식이 반복적이었다. alias와 Neovim 설정이
`tools.toml` 밖에 흩어져 있었고, 설치기는 apt 코드만 가지고 있었다.

**결정.** `catalog/tools.toml`을 `[l1]`·`[l2]` 테이블로 묶는다. L2의 `aliases`·`exec` 필드가
공용 alias의 SSoT가 되고, `scripts/render_aliases.py`가 `aliases.sh`를 생성한다. 패키지 이름은
`catalog/_packages.toml` 캐시에서 매니저별로 파생하며, `toolchains/apt.toml`은 없앴다. apt
경로는 테스트하고, pacman·apk·dnf·brew는 코드만 두되 실행 시 미검증 경고를 출력한다.
Neovim은 `[l1.neovim].config`가 Chezmoi 소스 경로를 가리키고, `seed_home.py`가 정적 설정을
컨테이너 홈으로 복사한다. 계획 필드는 `packages.install/present/unavailable`로 일반화했다.

### 2026-12-10 — apt 기반으로 설치 범위를 넓히고 도구 실패를 격리

**배경.** 설치기가 Debian 12만 허용해서 Ubuntu 22.04.5 LTS 같은 apt 환경에서도 실행되지
않았다. distro 이름은 도구 호환성의 좋은 기준이 아니었다.

**결정.** 실행 가능 여부는 `apt-get`·`apt-cache`·`dpkg-query`의 존재로 판단한다. os-release와
컨테이너 표식은 계획에 표시만 하고 게이트로 쓰지 않는다. 패키지는 한 개씩 설치해 후보가 없거나
설치가 실패한 도구만 격리한다. apt 목록 갱신 실패는 경고 후 기존 목록으로 계속한다. 일부
도구가 실패해도 Bash 설정은 적용하고, 종료 코드로 부분 실패를 알린다.

**검증.** Ubuntu 22.04(jammy)의 `ripgrep`, `fd-find`, `bat` 패키지 이름이 Debian 12와 같음을
Ubuntu 패키지 페이지에서 확인했다. 계획 필드는 `apt.unverified`에서 `apt.unavailable`로 바꿨다.

### 2026-12-10 — Bash 설정에 관리 블록 마커와 재실행 안전성 추가

**배경.** `--bashrc replace`는 전체 파일을 교체하므로, 같은 머신에서 다시 실행하거나 사용자가
`.bashrc`를 고친 뒤 실행하면 사용자 설정을 덮어쓸 수 있었다.

**결정.** Bash 페이로드에 `# >>> BEDROCK >>>` / `# <<< BEDROCK <<<` 마커를 넣고
`--bashrc block`을 추가한다. 기존 파일에 마커가 없으면 블록을 덧붙이고, 있으면 그 구간만
갱신한다. 바깥 내용은 보존하며, 수정 시 백업을 만든다. 마커가 비정상이면 추측하지 않고
`blocked`로 멈춘다. `create`와 `replace`도 같은 마커를 포함하며, 블록 안에는 영문 `DO NOT EDIT` 경고를 둔다.

**영향.** 같은 블록을 다시 적용하면 `unchanged`가 되어 추가 백업이나 쓰기가 없다.
`replace`는 여전히 전체 교체지만, 이후 `block`으로 관리 구간만 갱신할 수 있다.

### 2026-12-10 — 기계 소유 캐시를 `_packages.toml`로 이름 변경

**배경.** `catalog/packages.toml`은 기계가 생성·갱신하는 캐시인데 일반 도구 선언처럼 보였다.

**결정.** `catalog/_packages.toml`로 옮겨 `_` 접두사로 기계 소유임을 표시한다. 재현과 검토를
위해 추적하며, 커밋하지 않는 `_generated/`와는 구분한다. `scripts/catalog.py`,
`scripts/provision.sh`, 문서와 테스트의 경로를 갱신했다.

**영향.** 이전 카탈로그 항목의 `catalog/packages.toml`은 이 파일의 이전 이름이다. 기존 raw
GitHub 주소(`catalog/packages.toml`)는 더 이상 제공되지 않는다.

### 2026-12-10 — 도구 카탈로그 계층화와 릴리스 파이프라인

**배경.** `catalog/tools.toml`에 L1의 `nix` 속성만 있어 L1/L2 도구를 한눈에 볼 수 없었다.
`catalog/packages.toml`은 기계가 갱신할 수 있는지, 사람이 고칠 수 있는지 불명확했다.

**결정.** `tools.toml`을 `[l1]`(Nix baseline)과 `[l2]`(mise 인벤토리)로 나눈다. `[l2]`는
mise `[tools]`와 키가 같아야 하며 `scripts/catalog.py check`가 이를 강제한다. 버전의 실행
기준은 mise 설정에 둔다. `packages.toml`은 사람이 검토하는 배포판 이름 캐시로 선언하고,
`scripts/catalog.py set`이 요청한 키 하나만 주석을 보존해 갱신한다. 런타임에는 Repology를
조회하지 않는다.

**릴리스.** GitHub Actions `ci`가 카탈로그·설치기 테스트·셸 문법·`curl | sh` 실행을 확인한다.
`v*` 태그를 푸시하면 `release`가 같은 테스트를 다시 통과시킨 뒤 `bedrock.sh`와 `SHA256SUMS`를
발행하고, 발행된 URL을 다시 `curl`로 받아 검증한다. README 상단에 `curl` 사용법을 둔다.

### 2026-12-10 — 연대기를 CHANGELOG.md로 분리

**배경.** 날짜별 결정이 PROJECT.md에 쌓이면서 현재 상태·운영 원칙·다음 마일스톤을 찾기
어려워졌다. 문서 하나가 이력과 현재 상태를 겸했다.

**결정.** 날짜별 결정과 변경은 CHANGELOG.md에 누적한다. PROJECT.md는 현재 범위, 운영 원칙,
다음 마일스톤만 유지한다. 2026-12-04의 "버전 관리는 이 문서 하나" 규칙은 이 결정으로 대체한다.
semver 태그, Conventional Commits, 기계적 릴리스 노트 강제는 계속 하지 않는다.

**영향.** README, AGENTS.md, mantle 가이드의 참조를 새 위치로 옮겼다. 과거 항목은 내용을
바꾸지 않고 옮겼다.

### 2026-12-10 — Debian 컨테이너는 단일 POSIX 설치기로 시작

대화형 선택과 플래그를 같은 요청으로 해석하고, 공통 계획을 만든 뒤에만 적용한다. 터미널에서는
Gum이 있으면 사용하고 없으면 번호 메뉴를 쓴다. 둘 다 제어 터미널에서 입력을 받는다.
무인 적용은 명시한 `--profile`, `--tools`, `--apply`에만 반응한다. 설치기 자체는 POSIX `sh`이고,
컨테이너에 mise·Chezmoi·Gum을 설치하지 않는다.

`toolchains/apt.toml`은 개인 mise 선언의 일부를 apt 이름에 대응시킨다. [생성기](scripts/bake.py)가
Bash 원본과 공용 alias를 포함한 단일 스크립트를 `_generated/`에 굽는다. 생성 파일은 커밋하지
않는다. Chezmoi 소스는 `home/chezmoi/`로 이동했고, 선택 사항인 Bash 원본은 `home/container/`에
격리했다. 기존 NixOS flake 및 범용 `provision.sh` 경로는 유지한다. 로컬 사용·검증은
[컨테이너 설치기 안내](docs/installer.md)를 참고한다. 공개 Release는 별도 단계다.

### 2026-12-10 — bedrock 안내와 mantle 운영 절차를 분리

루트 [README](README.md)는 bedrock의 범위와 사용 목적별 진입점을 안내한다. mantle의
장치별 설치·재설치, 검증, 시크릿·Tailscale·dsh 운영 절차는
[호스트 가이드](docs/hosts/mantle.md)로 옮겼다. 컨텍스트 문서에서 상세 운영 절차를
연결하며, 이번 변경으로 호스트 설정이나 배포 동작은 바뀌지 않는다.

### 2026-12-06 — 호스트 프로비저닝: Nix 라우터를 접고 선언적 열거로

**배경.** 전날의 "Nix을 중앙 라우터로" 결정을 폐기했다. Nix은 무겁고, 비 NixOS 호스트에
Nix를 심는 비용이 얻는 것보다 크다. 남는 요구는 둘이었다: (1) NixOS가 아닌 호스트는
**목록만 보고 사람이 설치**, (2) 컨테이너처럼 반복 생성되는 환경은 **clone 없이 한 줄로**.

**통합 레지스트리 실측.** "apt/pacman 라우팅 대신 통합 API로 패키지 이름을 해석하면 되지
않나"를 Repology API로 확인했고, 실패했다. Debian에서 `eza`의 source 이름이 `rust-eza`로
내려와 `apt install rust-eza`가 성립하지 않고, `tree`는 프로젝트 조회 결과가 `[]`였다.
Debian madison API는 정확했지만(`eza`, `du-dust`, `tree` 확인) 배포판별 API를 다시
라우팅해야 해서 원래 문제로 돌아간다. 결론: **이름 해석은 런타임이 아니라 작성 시점에
한 번** 한다.

**구현.** `catalog/packages.toml`에 도구별 배포판 바이너리 패키지 이름을 적었다
(layer = base | dev, 바이너리명이 다른 경우는 note). `scripts/provision.sh`는 이 표를 읽어
감지된 패키지 매니저(apt/pacman/apk/dnf/brew)로 설치한다. 기본은 계획만 출력하고
`--apply`에서만 실행하며, 표에 없는 조합은 조용히 넘어가지 않고 "건너뜀"으로 보고한다.
raw GitHub에서 받아 쓰므로 clone이 필요 없고, `--with-mise`로 mise·chezmoi 공식 설치까지
붙는다. `bootstrap-host.sh`(Nix 라우터)는 삭제했다.

**남는 규칙.** NixOS는 `catalog/tools.toml`(L1) + mise(L2)를 그대로 쓴다. 비 NixOS 호스트용
표는 `catalog/packages.toml` 하나뿐이고, 여기에 Nix나 mise를 다시 넣지 않는다.

### 2026-12-05 — dsh 재빌드 직후 HTTP 검증 경합

**증상.** `sudo just rebuild` 후 `sudo just secrets-verify`가
`curl: (56) Recv failure: Connection reset by peer`, `dsh:000`으로 실패했다.
`docker ps`에는 컨테이너가 Up으로 보였지만 생성된 지 1초도 안 된 상태였다.

**원인.** 이미지 entrypoint는 `dsh web`이 준비된 뒤에야 프록시(3080)를 연다.
`docker-dsh.service`는 컨테이너 프로세스가 시작되면 active가 되므로, 단발 curl은
프록시 포트가 열리기 전에 요청하고 reset을 받는다. 이미지/데이터 문제가 아니다.

**수정.** `scripts/dsh-wait.sh`가 2xx/3xx가 나올 때까지 최대 180초 재시도한다.
`just secrets-verify`와 `just dsh-wait`가 이 스크립트를 쓴다. 실패하면 마지막 HTTP
코드와 `docker logs --tail=100 dsh` 확인 안내를 출력한다.

### 2026-12-05 — dsh 이미지 태그: `devtools-latest`

**배경.** 이미지를 `devtools-0.2.2-rc.5`로 고정해 두었는데, "`latest`로 바꾸자"는 요청이
있었다. 레지스트리를 확인해 보니 `latest`는 더 새 버전이 아니라 **devtools가 빠진 별도
변형**이었다. 두 태그 모두 DSH `0.2.2-rc.5`이고, `latest`에는 devtools 레이어
(python3·vim·tmux·htop·pnpm·uv·build-essential 등)가 없다. `latest`로 바꾸면 지금
컨테이너에서 쓰는 도구가 사라진다.

**결정.** devtools 변형을 따라가되 버전은 고정하지 않는 `devtools-latest`를 쓴다.
현재 `devtools-latest`는 `devtools-0.2.2-rc.5`와 같은 manifest digest를 가리키므로
지금 재빌드해도 이미지 내용은 같고, 다음 devtools 빌드부터 새 버전을 받을 수 있다.
재현성을 최우선으로 되돌리려면 `devtools-<version>`으로 고정하면 된다.

**주의.** floating 태그는 `nixos-rebuild`만으로 새 digest를 받지 않는다. 로컬에 같은
태그의 이미지가 있으면 Docker가 그 이미지를 재사용한다. 새 빌드를 적용할 때는 먼저
`sudo docker pull ghcr.io/smanx/deepseek-harness:devtools-latest` 후 재빌드/재시작한다.

**데이터 호환.** 이미지의 DSH 홈과 workspace 경로는 그대로다. 기존 볼륨 매핑
`/var/lib/dsh/data:/root/.dsh`, `/var/lib/dsh/workspace:/workspace`,
`/var/lib/dsh/keys/bedrock-apply:/root/.bedrock-apply:ro`를 유지한다. 이미지 교체만으로
세션·프로필·체크아웃이 바뀌지 않는다.

### 2026-12-05 — bedrock 공유 workspace 운영 경로

**구현 변경.** 기존 dsh workspace 볼륨 안에 bedrock 체크아웃을 두기로 했다. 호스트는
`/var/lib/dsh/workspace/bedrock`, dsh는 `/workspace/bedrock`으로 같은 파일을 본다.
`vars.workspace`에서 양쪽 workspace 경로를 선언하고 각 환경에 `BEDROCK_DIR`을 준다.
dsh의 시작 작업 디렉터리는 `/workspace`다.

`just rebuild`는 justfile의 실제 위치를 기준으로 flake를 선택한다. `just workspace-migrate`는
기존 체크아웃 전체를 같은 파일시스템의 workspace로 옮기고 이전 위치에 호환 심볼릭 링크를
남긴다. 대상이 존재하면 덮어쓰지 않는다. dsh는 파일을 편집하고, 호스트에서 root로 NixOS를
재빌드한다. 관리자 age 키는 공유 workspace 밖의 기존 경로에 유지한다.

**운영 검사 보완.** 호스트 전용 수정 명령은 mantle/root 여부와 `ro`/`emergency_ro`를
검사한다. dsh HTTP 검증은 4xx/5xx에서 실패하도록 바꿨다. `svc:dsh:443` 접근 허용과
호스트 SSH 22번의 Tailscale 접근 정책은 별도임을 README에 명시했다.

**실서버에서 관찰한 상태.** Wi-Fi LAN `192.168.219.134`의 SSH는 접속 가능했고, SSH는
모든 주소의 22번에서 수신 중이며 호스트 방화벽도 허용했다. Tailscale에 내려온 필터는
dsh 서비스의 443번만 허용했다. 01:15경 NVMe controller internal error와 쓰기 I/O 오류,
ext4 journal abort가 발생해 루트에 `emergency_ro`가 표시됐고 dsh는 502를 반환했다.
이 항목은 진단 기록이며, 파일 이동·재빌드·디스크 복구가 완료됐다는 의미는 아니다.

**nixos-anywhere 경로 제거.** USB ISO 설치가 확정됐으므로 `just bootstrap`과
nixos-anywhere 안내를 저장소에서 걷어냈다. 남은 설치 경로는
[USB ISO 수동 설치](docs/hosts/mantle.md#34-usb-nixos-iso로-직접-설치-현재-유일한-경로) 하나다.
disko는 fileSystems(`/`, `/boot/efi`) 선언 용도로만 남기고 `destroy`를 모두 `false`로 내렸다.
이제 저장소 어디에도 실행 중인 p5를 wipefs할 설정은 없다.

**Tailscale 22번 SSH 접근 진단.** tailnet 주소로 mantle의 22번 SSH가 안 되는 원인은
호스트 방화벽이 아니라 tailnet 접근 정책이다. `trustedInterfaces = ["tailscale0"]`과
`openFirewall = true`로 호스트는 이미 전부 허용하고 있고, 내려온 필터가
`svc:dsh:443`만 허용하기 때문이다(위 "실서버에서 관찰한 상태"). 즉 **NixOS 재빌드로는
해결되지 않는다.** 콘솔 ACL에 관리자 → mantle `22`를 추가하면 서버 재빌드 없이 즉시
적용된다. 진단 절차와 grants 예시는 [Tailscale SSH 접근](docs/hosts/mantle.md#tailscale-ssh-접근--22번이-막힐-때)을
참고한다.

**실행 컨텍스트 라우팅.** dsh는 컨테이너라 호스트를 직접 볼 수 없다. 호스트의
`dsh-host-context.service`가 공유 workspace 루트에 `.host-context` 마커(hostname,
machine-id 12자 해시, tailnet, 경로)를 남기고, `scripts/host-context.sh`가
컨테이너/호스트/워크스테이션을 판정해 `guide=`로 문서를 돌려준다. `AGENTS.md`가 진입점이고
실제 절차는 `docs/contexts/{container,host,workstation}.md`에 있다. 컨텍스트 조건을
문서마다 복제하지 않고 한 곳에서 판정하는 것이 목적이다.

**노트북을 서버로 쓰기.** `vars.console` + `power.nix`로 부팅 후 백라이트를 20%로 낮추고,
`consoleblank=300`으로 5분 무입력 시 VT를 비운다(아무 키로 복귀). systemd-logind의
`HandleLidSwitch=ignore`/`IdleAction=ignore`로 뚜껑을 닫아도 계속 돈다. 백라이트는
`systemd-backlight@` 저장값 복원 뒤에 덮어쓰고, 백라이트가 없는 하드웨어에서는 실패하지 않고
넘어간다.

**VS Code Remote-SSH는 nix-ld 한 줄.** 서버 바이너리가 동적 링커를
`/lib64/ld-linux-x86-64.so.2`로 하드코딩해 기대하므로 NixOS에서 그대로는 실행되지 않는다.
`programs.nix-ld.enable = true`가 shim을 제공하고, `tar`/`gzip`/`bash`/`xz`는 corePackages에
이미 있어 추가 패키지가 없다.

**컨테이너→호스트 SSH 진단과 결정.** 처음 측정에서는 MagicDNS(`mantle` → 100.91.2.122)는
되는데 컨테이너에서 22번 TCP가 timeout이었다. ACL 수정 후 재측정하니 tailnet 22번과
docker bridge(`172.17.0.1:22`) 모두 붙었다. 선택지 (A) 전용 키 + sudo, (B) forced command
화이트리스트, (C) 수동 유지 중 **B를 선택했다.**

**강제 명령 게이트웨이(B) 구현.** 컨테이너는 `bedrock-apply` 계정으로 `172.17.0.1:22`에
붙고, authorized_keys에 `restrict,command="sudo -n …/bedrock-apply-root"`로 고정돼 있다.
root 스크립트는 **커밋 여부 확인 → `just check` → `nixos-rebuild switch`**만 한다. 키는
부팅 시 생성해 `/var/lib/dsh/keys/bedrock-apply/`에 두고 컨테이너에 읽기 전용으로
마운트한다. sudoers는 그 스크립트 한 파일만 NOPASSWD다. 기본 sshd authorized_keys 경로는
건드리지 않고 `authorizedKeysFiles`에 한 경로만 `mkAfter`로 추가했다.

남는 한계는 그대로다. 게이트는 임의 셸을 막지만 임의 NixOS 설정은 막지 못한다. 저장소에
쓸 수 있는 주체는 여전히 다음 재빌드에서 root를 얻는다. 첫 배포는 게이트가 아직 없으므로
호스트에서 사람이 한 번 `sudo just rebuild`를 해야 하고, 그때 dsh 컨테이너 정의(볼륨/환경)
가 바뀌어 컨테이너가 재생성된다.

**컨테이너 서비스 노출(qs).** `vars.services`에 `qs`(port 18081, subdomain `qs`)를 추가했다.
`publishFromDsh = true`인 항목은 dsh 컨테이너가 호스트 루프백으로 포트를 게시하고,
Tailscale Serve 엔드포인트는 `vars.services`에서 자동 생성된다. docker 포트 게시는 컨테이너 IP로
DNAT하므로, 컨테이너 안 프로세스가 `127.0.0.1`에만 바인딩하면 호스트에서 닿지 않는다.
이 함정을 README와 container.md에 적었다. tailnet 노출(`svc:qs`)은 콘솔 서비스 정의·호스트
승인과 `tailscale serve`가 필요해 수동이다.

**Caddy 제거, Tailscale Serve 선언화.** 12-04의 결정 2(Caddy loopback HTTP + Tailscale
Serve TLS)를 폐기했다. 서비스마다 Tailscale Service가 자기 443을 갖기 때문에 Host 기준
라우팅을 위한 리버스 프록시 계층은 필요 없고, 홉과 실패 지점만 늘린다. `services.caddy`와
vhost 생성 코드를 삭제하고 `vars.services`를 nixpkgs의 `services.tailscale.serve`로 직접
매핑했다. 그 모듈은 JSON을 만들어 `tailscale serve set-config --all`로 적용하므로, 수동
`tailscale serve --service=...` 명령이 사라지고 재부팅/재배포에서 설정이 유지된다.
dsh와 qs 모두 `tcp:443 → http://127.0.0.1:<port>`로 선언된다. 서비스 정의·호스트 승인·ACL은
콘솔 수동 작업 그대로다.

**결정: sing-box 서비스 제거.** sing-box systemd 서비스를 저장소에서 제거했다(의도적
결정). 이 서비스는 처음부터 "골격만" 있는 상태였다 — 실제 campus↔home 우회 설정과
라우팅 정책이 정해지지 않은 채, TUN용 capability(CAP_NET_ADMIN/CAP_NET_RAW)를 가진
유닛이 부팅마다 올라오고 있었다. TUN 모드는 라우팅을 가져갈 수 있어 tailnet·컨테이너
접근을 끊을 수 있는데, 실제 설정은 sops에만 있어 이 저장소에서는 검증할 수 없다.
**검증할 수 없는 네트워크 경로 변경 권한을 상시 켜 두는 대가가, 지금 단계에서 얻는 것보다
크다**고 판단했다.

제거하면서 `sops.nix`의 `restartUnits = [ "sing-box.service" ]`도 지웠다. 유닛이 없는
상태에서 이 값을 두면 systemd `restartTriggers`가 빈 유닛을 만들거나 시크릿 갱신 시
재시작이 실패한다 — 실제로 남아 있던 지뢰였고, `just secrets-apply` 때 터졌을 것이다.

**시크릿 `singbox_config`는 보존했다.** 설계를 폐기한 것이 아니라 지금 켜 두지 않는
것이다. 되살리는 순서:

1. 서비스 정의를 복원한다(제거 커밋 `129cf65`의 부모 버전에서 그대로 가져온다).
2. `sops.nix`의 `singbox_config`에 `restartUnits = [ "sing-box.service" ]`를 다시 건다.
3. 실제 우회 설정을 `just secrets-edit`로 sops에 채운다(예시 설정은 문법 검증용 mixed
   프록시일 뿐이다).
4. `sudo just rebuild`.

`networking.firewall.checkReversePath = "loose"`도 명시했다. nixpkgs 기본값과 같아 동작
변화는 없고, 진단 중 의도를 남긴 기록이다.

**계층 분리: L1(OS) / L2(사용자 프로필).** 개발 도구를 NixOS `systemPackages`에 두면
OS 세대에 묶이고, 다른 배포판·맥·컨테이너로 가져갈 수 없다. 그래서 도구를 두 층으로
나눴다. **L1**은 `catalog/tools.toml`(git, neovim, just, tmux, curl, jq, tree, zsh,
chezmoi, mise)로 `environment.systemPackages`에 들어가고, **L2**는 `dots/`(chezmoi
dotfiles + `dots/dot_config/mise/config.toml`의 mise 도구)로 Nix 밖에서 관리한다.
무엇을 L1에 두는지는 catalog 머리말의 판단 기준에 적었다.

L2 적용은 `scripts/user-env.sh` 하나로 통일했다. 호스트에서는
`bedrock-user-env.service`가 재빌드·부팅 때 관리자 사용자로 실행하고, dsh 컨테이너에는
systemd가 없어 수동/에이전트가 실행한다. 적용 실패가 스위치나 부팅을 막지 않도록
oneshot으로 분리했고(TimeoutStartSec=15min), 실패는 `systemctl --failed`로 드러난다.

**캐시는 mise가 담당한다.** 설치본은 `MISE_DATA_DIR`, 내려받은 아카이브는
`MISE_CACHE_DIR`에 남고 둘 다 영속 경로다(호스트는 `$HOME` 아래, 컨테이너는
`/root/.dsh`). 컨테이너의 `$HOME`은 재생성 시 사라지므로 `dsh.nix`가 두 변수를 영속
볼륨으로 주입한다. 같은 버전이 이미 있으면 `mise install`은 사실상 no-op이다.

**셸은 zsh.** `programs.zsh`로 셸을 제공하고 관리자 로그인 셸을 zsh로 바꿨다.
`.zshrc`·p10k·zinit 플러그인은 L2 소유라 NixOS가 아닌 환경에서도 같은 파일이 쓰인다.
zinit은 첫 실행에 GitHub clone이 필요하므로, 실패해도 셸이 뜨도록 모든 단계를 가드했다.
GUI/세션 의존 항목(xdg-open, wl-paste, secret-tool, 프린터)은 공통 dotfile에서 제외했다.

이전 결정과의 관계: `catalog/tools.toml`은 이제 **L1 카탈로그**다. ripgrep/fd/fzf/eza/
dust/bat/zoxide 같은 개발 도구를 다시 여기 넣지 않는다.

**L2의 구멍을 Nix로 메운다.** mise는 버전 관리자이지 패키지 관리자가 아니다. zsh·tree처럼
배포판 패키지로 존재하는 것은 mise에 없고, 그래서 "dotfiles + mise"만으로는 호스트를 온전히
재현할 수 없다. OS 패키지 매니저(apt/pacman/yay/brew)를 라우팅하는 대신 **Nix을 중앙
라우터로** 쓰기로 했다. OS마다 다른 일은 Nix 설치 단 한 단계로 줄고, 그 다음은
`catalog/tools.toml`의 L1을 `nix profile install`로 설치하면 Debian·Arch·macOS에서 같은
도구 집합이 나온다.

`scripts/bootstrap-host.sh`가 그 순서를 담는다: ① Nix 확보(유일한 OS 분기, 계획만 출력하고
`--apply`에서만 실행) ② L1을 `nix profile install`(NixOS는 systemPackages가 이미 하므로
건너뜀) ③ `user-env.sh`. 로그인 셸 변경만 sudo가 필요해 자동화하지 않고 안내한다.

이 결정으로 층의 의미가 조금 바뀐다. L1은 "NixOS 전용"이 아니라 **Nix로 재현되는 baseline**
이고, NixOS에서는 그중 일부를 systemPackages로 미리 깔아 두는 것이다.
**이 결정은 다음 날 뒤집혔다 — 아래 2026-12-06 항목 참고.**

**보안 모델 명시.** 컨테이너는 호스트를 직접 조작할 수 없지만, 저장소에 쓸 수 있는 주체는
다음 재빌드에서 root를 얻는다. 격리는 즉시성과 실수 반경을 줄이는 것이지 권한을 없애는
것이 아니다. `AGENTS.md`에 이 점과 "재빌드 게이트를 우회하는 장치를 스스로 만들지 않는다"를
적었다.

### 2026-12-04 — 서버 부트스트랩 MVP

**배경.** NixOS 선언과 dotfiles가 흩어져 있었다. 홈서버를 새로 세우면서, 앞으로의
모든 개인 소프트웨어 설정을 받아낼 "substrate"를 먼저 만든다. 이번 목표는 기능을
많이 넣는 것이 아니라 **재현 가능한 최소 기준선**이다: 디스크를 선언적으로 파티셔닝하고,
SSH/Tailscale로 원격 제어하고, 컨테이너 하나를 안전하게 띄운다.

**만든 것.**

- `flake.nix` — nixpkgs(nixos-unstable) / disko / sops-nix. `nixosConfigurations.mantle`
  하나. 호스트 이름은 `vars.nix`에서 가져오며, justfile의 `host` 변수와 일치시킨다.
- `catalog/tools.toml` — git, neovim, ripgrep, fd, fzf, just, tmux, curl, jq.
  `base.nix`가 `builtins.fromTOML`로 직접 읽어 `environment.systemPackages`를 만든다.
- `nixos/hosts/mantle/` — `vars.nix`(SSoT, PARTUUID·공개키·tailnet),
  `disko.nix`(공유 디스크 보존: p5만 포맷, p3 ESP는 destroy=false로 마운트만),
  `hardware.nix`(i5-8265U/wi-fi 펌웨어), `default.nix`(swap p6 재사용, stateVersion 26.11).
- `nixos/modules/base.nix` — GRUB(ESP는 /boot/efi, 커널은 ext4 /boot), NetworkManager,
  SSH 키 전용, root는 prohibit-password, 관리자/root authorizedKeys를 vars에서 주입,
  wheel NOPASSWD sudo.
- `nixos/modules/networking.nix` — 방화벽(tailscale0 신뢰, SSH만 공인 허용), Tailscale
  authKeyFile(sops), Caddy 가상호스트를 `vars.services` 서비스 맵에서 `lib.mapAttrs'`로 생성,
  sing-box systemd 서비스(sops 설정 경로, TUN용 capability).
- `nixos/modules/sops.nix` — 호스트 SSH Ed25519 키에서 age 유도, `tailscale_authkey`,
  `dsh_env`, `singbox_config` 슬롯.
- `nixos/modules/containers/dsh.nix` — Docker backend, 고정 태그
  `devtools-0.2.2-rc.5`, `127.0.0.1:3080:3080`, 전용 볼륨 2개, `environmentFiles`.
- `justfile`, `.sops.yaml`, `secrets/mantle.example.yaml`, README, 이 문서.

**검증한 것.**

| 항목 | 결과 |
| --- | --- |
| `nix flake check` | `all checks passed!` (NixOS config 전체 평가 포함) |
| `systemPackages` | 카탈로그 9개가 모두 `pkgs.<nix>`로 반영됨 |
| dsh | `image=…devtools-0.2.2-rc.5`, `ports=["127.0.0.1:3080:3080"]`, 볼륨 2개 |
| Caddy | `http://dsh.<tailnetDomain>` vhost 자동 생성, `reverse_proxy 127.0.0.1:3080` |
| Caddy 경계 | `listenAddresses=["127.0.0.1"]`, 생성 Caddyfile에 `bind 127.0.0.1` 확인 |
| sops 변경 반영 | manifest에 `restartUnits`(docker-dsh/tailscaled-autoconnect/sing-box) 포함 |
| sops 평문 가드 | 평문 파일을 넣으면 `sops:` assertion으로 `nix flake check` 실패 확인 |
| placeholder 가드 | `just preflight`가 placeholder 상태에서 실패하는 것 확인 |
| disko | p5만 `destroy=true`, p3 ESP는 `destroy=false`; 생성 스크립트가 p5만 wipe 확인 |
| 파일시스템 | `/` ext4(p5), `/boot/efi` vfat(p3), p6 swap 재사용 |
| 부트로더 | GRUB + `/boot/efi` ESP, Secure Boot off 전제 |
| 네트워크 | NetworkManager(Wi-Fi) + Tailscale |
| 이미지 | `ghcr.io` manifest에 amd64/arm64 존재 확인 |
| 평문 시크릿 | 저장소 내 실제 토큰/개인키 없음(placeholder만) |

**실제 대상 재정렬(같은 날).** 100.96.140.8의 Debian을 확인한 결과, 원래 명세서와
전제가 크게 달랐다.

- 실제 하드웨어는 i5-14500 데스크톱이 아니라 **LG Gram 15ZD990(i5-8265U, 23GB, Wi-Fi)**.
- `nvme0n1`은 Windows/데이터와 공유한다. `sda`(Windows), `nvme p1/p2/p4`, `p3` ESP,
  `p6` swap을 지우면 안 된다. 기존 disko의 "GPT + 100% 루트"는 전체 디스크를 지우므로
  **사용 불가**였다.
- `p3`는 Debian ESP(100M, 68M 여유), Windows Boot Manager는 `sda2`에 있음을 PARTUUID로
  확인했다. 그래서 p3는 포맷하지 않고 `/boot/efi`로 마운트하고, 100M ESP 공간 때문에
  커널을 ESP에 넣는 systemd-boot 대신 **GRUB + ext4 /boot**를 선택했다.
- Secure Boot가 켜져 있다. NixOS GRUB는 서명되지 않아 **BIOS에서 Secure Boot를 꺼야**
  부팅된다. BitLocker 여부는 Windows에서 확인해야 한다.
- 현재 Debian은 root SSH가 막혀 있고 sudo에 비밀번호가 필요하다. `nixos-anywhere`를
  쓰려면 root 키를 한 번 심어야 한다. USB NixOS ISO 직접 설치 경로도 문서화했다.
- Wi-Fi only라 kexec 후 NixOS 설치 환경의 네트워크가 끊길 수 있다. USB-C Ethernet,
  USB 테더링, 또는 USB ISO 설치를 전제로 한다. NetworkManager와 TTY `nmtui`로 첫 부팅
  Wi-Fi 연결이 가능하다.

**2026-12-04 설치 실패와 교훈.** nixos-anywhere가 kexec/install/reboot까지 완료했지만,
disko가 p5를 wipefs하지 않았다. `disk-deactivate.jq`가 top-level disk만 순회해 파티션
p5를 처리하지 않았고, filesystem `_create`도 기존 ext4를 보고 `mkfs`를 건너뛰었다.
NixOS가 Debian 루트 위에 덮여 `/usr/lib/systemd/systemd-sulogin-shell` 같은 Debian
동적 바이너리를 실행하려다 실패했고, 부팅/네트워크가 깨졌다.

- p5 외 파티션(sda, p4, p3 ESP, p6 swap)은 디스크 포맷 관점에서 보존됐다. p3에는 GRUB가
  추가됐다. p5는 Debian 데이터가 일부 덮였지만 백업이 있다.
- 복구는 USB NixOS ISO에서 p5를 `mkfs.ext4 -F`로 강제 포맷하고 `nixos-install`로
  재설치한다. `nixos-anywhere`/disko 경로는 이 호스트에서 비활성화했다.
- 교훈: 공유 디스크에서 파티션을 disko `disk`로 다루면 destroy가 동작하지 않는다.
  파티션 설치는 **명시적 mkfs + nixos-install**이 안전하다. disko partition 지원은 후속 과제.

**2026-12-04 USB 재설치 성공.** NixOS minimal ISO로 부팅해 p5를 `mkfs.ext4 -F`로 강제
포맷하고 `nixos-install --flake github:...#mantle`로 설치했다. `mantle`이 부팅했고
Ethernet `192.168.219.125`에서 admin/root SSH가 동작한다. p5는 새 ext4, p3 ESP는
`/boot/efi`로 유지, p4/sda는 그대로다.

sops는 호스트 SSH 키에서 유도한 **age 수신자**(`age12ch6...`)와 mantle 관리자 age
키(`age19zu...`) 두 개로 암호화했다. sops-nix 서비스는 host-derived age로 복호화하고,
sops CLI는 관리자 age 키(`/root/.config/sops/age/keys.txt`)로 편집한다. SSH 공개키를
직접 recipient로 쓰면 sops-nix 서비스가 복호화하지 못한다. `.sops.yaml`/
`secrets/mantle.yaml` 반영 후 `sops-install-secrets`가 active가 됐고
`systemctl --failed`는 비었다. `sing-box`, `caddy`, `docker-dsh`가 active이며
`docker-dsh`는 이미지 pull 중이다. `dsh_env`는 주석만 두었고 사용자가 mantle에서
호스트 키로 편집해 채운다. 콘솔 비밀번호는 없어서(SSH 키 전용) 콘솔 로그인은 별도
`passwd` 설정이 필요하다.

**사전 리뷰(같은 날).** 설치 전 독립 리뷰에서 다음을 지적했고 반영했다.

- Caddy가 모든 인터페이스 `:80`에 열려 있으면 tailnet 구성원이 Host 헤더로 서비스 ACL을
  우회할 수 있다 → `listenAddresses = [ "127.0.0.1" ]`로 loopback에만 bind.
- `dsh_env`/`tailscale_authkey`를 바꿔도 컨테이너/autoconnect 유닛이 재시작되지 않는다
  → `sops.secrets.*.restartUnits` 추가.
- `validateSopsFiles`는 파일 해시만 갱신하고 복호화 가능성은 검증하지 않는다
  → `secrets/mantle.yaml`에 `sops:` 메타데이터가 없으면 eval이 실패하는 assertion 추가.
- placeholder 상태로 `just bootstrap`을 실행하면 디스크만 지우고 로그인 불가가 될 수 있다
  → `just preflight`가 placeholder를 감지하면 bootstrap을 거부.
- sops unit은 호스트 키 생성(`sshd-keygen`, multi-user)보다 먼저(sysinit) 실행된다
  → 첫 부팅은 구조적으로 시크릿을 복호화할 수 없다. 첫 부팅은 LAN/콘솔로 들어가고,
  첫 부팅부터 tailnet에 붙이려면 호스트 키를 `nixos-anywhere --extra-files`로 사전 주입한다.

**중요한 결정.**

1. **Nix 평가 시점의 SSoT 소비.** 도구 목록은 TOML을 `readFile`로 읽고, 호스트/서비스
   값은 `specialArgs.vars`로 넘긴다. Nix 모듈에 값을 복제하지 않는다. 대신 flake 소스에
   실제로 포함되도록 파일을 커밋해야 한다(특히 암호화된 시크릿).
2. **시크릿은 호스트 SSH 키에서 유도.** 별도 age 키를 복사하지 않아도 되지만, 첫 부팅
   전에는 호스트 키가 없어 sops 파일을 만들 수 없다. 그래서 "설치 → 호스트 키 확인 →
   sops 암호화/커밋 → 재배포"의 2단계 부트스트랩을 택했다. 암호화 파일이 없을 때는
   예시 파일로 평가만 통과시키고, 실제 파일이 생기면 `validateSopsFiles`(해시)와
   `sops:` 메타데이터 assertion이 켜진다. 대가: 첫 부팅에서 tailscale/dsh가 내려가
   있을 수 있고, 시크릿 변경 시에는 `restartUnits`로 관련 유닛을 재시작한다.
3. **root도 같은 SSH 키, wheel은 NOPASSWD sudo.** `nixos-anywhere`와 `nixos-rebuild
   --use-remote-sudo`를 마찰 없이 쓰기 위한 선택. 대신 SSH 키가 곧 root 권한이라는
   점을 README 보안 메모에 명시했다.
4. **버전 관리는 이 문서 하나.** 도구/서비스가 늘 때마다 CHANGELOG 항목을 기계적으로
   쪼개는 대신, 큰 결정과 다음 방향을 여기에 누적한다.
5. **입력 고정.** `flake.lock`을 커밋하고, 컨테이너 이미지는 버전 태그로 고정한다.
   `latest`/`admin-*` 금지. (2026-12-05에 한해 완화: devtools 변형을 추적하는
   `devtools-latest`를 쓴다. `latest`는 devtools 레이어가 빠진 별도 변형이라 여전히
   금지 — 위 2026-12-05 항목 참고.)
6. **공유 디스크는 파티션 단위로만 다룬다.** disko의 `disk` 타입을 파티션 경로에 적용하고,
   p5만 `destroy=true`, p3는 `destroy=false`(기존 vfat이라 `_create`도 skip)로 둔다.
   파티션 테이블·sda·p4·p6은 disko 설정에 등장하지 않는다. PARTUUID를 써서 포맷 후에도
   경로가 안정적이고, 디스크 serial을 공개 저장소에 남기지 않는다.
7. **100M ESP에는 GRUB.** systemd-boot는 커널/initrd를 ESP에 넣어 68M 여유로는 롤백
   세대가 빠듯하다. GRUB EFI만 ESP에 두고 커널은 ext4 `/boot`에 둔다. 대신 Secure Boot는
   꺼야 한다(서명 없음). 켜야 하면 lanzaboote/UKI를 별도 설계한다.

**알려진 한계 / 열린 질문.**

- Tailscale Services 정의·호스트 승인은 관리 콘솔 수동 작업이다. Nix로 완전히 선언하지
  않았다. `tailscale serve` 광고도 수동 한 줄이다. 자동화하려면 서비스 정의/승인 API와
  tag identity가 필요하다.
- 첫 부팅 전 시크릿 문제. sops unit(`Before=sysinit.target`)이 호스트 키 생성(multi-user)
  보다 먼저 실행되므로, 시크릿을 미리 커밋해도 첫 부팅에서는 복호화할 수 없다. 첫 부팅은
  LAN/콘솔 접근이 전제다. 호스트 키를 설치 전에 파티션에 심으면 1단계 설치만으로
  tailscale up까지 가능하다. 다음 마일스톤 후보.
- **tailnet 주소로 22번 SSH가 막혀 있다.** 호스트 방화벽이 아니라 tailnet 접근 정책이
  `svc:dsh:443`만 허용하기 때문이다. 콘솔 ACL 수정이 필요하고 재빌드로는 해결되지 않는다
  (2026-12-05 항목, [Tailscale SSH 접근](docs/hosts/mantle.md#tailscale-ssh-접근--22번이-막힐-때)).
- 재설치하면 Tailscale 노드 identity가 바뀌어 IP가 바뀐다(기존 노드는 offline으로 남음).
  새 hostname은 `mantle`; 기존 `njuyoung35`는 삭제 대상. `dsh.<tailnet>` 서비스
  이름은 유지되지만, SSH는 새 MagicDNS 이름/IP로 해야 한다.
- Secure Boot가 켜져 있으면 GRUB가 부팅되지 않는다. BIOS에서 끄거나 lanzaboote가 필요하다.
- Wi-Fi only 환경이라 설치·복구 모두 USB Ethernet/테더링/ISO 부팅을 전제로 한다.
  첫 부팅 Wi-Fi 프로필은 TTY `nmtui` 또는 NM keyfile 복사로 해결한다.
- HTTPS는 Tailscale Services 의존. Tailscale 없이 LAN에서 HTTPS로 접근하는 경로는
  아직 없다.
- 관리자 계정에 콘솔 비밀번호가 없다(SSH 키 전용). 비상 접근 절차(물리 콘솔, 복구 키)는
  아직 문서화하지 않았다.
- sing-box는 의도적으로 제거했다(2026-12-05). sops 설정은 남아 있고, 실제
  campus↔home 우회 설정과 라우팅 정책은 여전히 미정이다. 되살리는 절차는 위 항목 참고.
- 백업/모니터링 없음.

---

## 날짜별 요약

- 2026-12-04 — 저장소 최초 구축. NixOS 서버 부트스트랩 MVP, 문서 체계 수립.
- 2026-12-05 — dsh 공유 workspace 경로와 호스트 rebuild/secrets 레시피. nixos-anywhere
  경로 제거 및 disko destroy 비활성화. 문서의 설치 상태 드리프트 정정. 실행 컨텍스트
  라우팅(AGENTS.md + host-context), 콘솔 백라이트/블랭킹, 뚜껑 닫기 무시, nix-ld.
  컨테이너→호스트 재빌드 게이트웨이(강제 명령 SSH, B안). 컨테이너 서비스(qs) 포트 게시.
  Caddy 제거 및 Tailscale Serve 선언화(dsh/qs). L1/L2 계층 분리, zsh 전환,
  bedrock-user-env.service(chezmoi+mise).
- 2026-12-06 — 비 NixOS 호스트 프로비저닝: 선언적 열거(packages.toml) +
  provision.sh. Nix 라우터 안은 폐기.
- 2026-12-10 — 루트 안내를 사용 목적별로 개편하고 mantle 설치·운영 절차를 별도 가이드로 분리.
- 2026-12-10 — Debian 12 컨테이너용 단일 POSIX 설치기와 대화형/무인 공통 계획 도입.
- 2026-12-10 — 연대기를 CHANGELOG.md로 분리하고 PROJECT.md를 현재 상태·원칙·마일스톤으로 축소.
- 2026-12-10 — 도구 인벤토리 L1/L2 계층화, 패키지 캐시 편집기, CI·릴리스·curl 배포 경로 추가.
- 2026-12-10 — 기계 소유 패키지 캐시를 `catalog/_packages.toml`로 이름 변경.
- 2026-12-10 — `.bashrc` 관리 블록 마커와 `--bashrc block` 추가로 재실행 시 사용자 설정 보존.
- 2026-12-10 — apt 기반 Linux로 설치 범위를 넓히고, 패키지별 실패를 격리.
- 2026-12-10 — tools.toml 계층 테이블·alias 생성·Neovim 시드·다중 패키지 매니저 경로 추가.
- 2026-12-10 — 도구 번호 선택에 1-4 범위, all, -N 블랙리스트 문법 추가.
- 2026-12-10 — VERSION 기준 `just release-plan`/`just release` 릴리스 자동화 추가.
