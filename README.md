# bedrock

머신의 기반 설정, 개인 작업 환경, 개발 도구와 프로젝트 진입점을 Git으로 관리하는 저장소다.
같은 호스트를 다시 구성하거나, 다른 호스트·임시 컨테이너에서 필요한 작업 환경만 가져오는
것이 목표다. **mantle은 bedrock으로 운영하는 첫 NixOS 호스트이지, 저장소 전체의 범위는 아니다.**

## 한 줄로 시작

Linux(apt/pacman/apk/dnf/brew)에서는 릴리스된 설치기를 `curl`로 바로 실행한다. apt 경로만 검증됐고 나머지는 경고와 함께 시도한다. 터미널에서 인자 없이
실행하면 도구와 Bash 설정을 묻고, 자동화에서는 플래그를 `sh -s --` 뒤에 넘긴다.

```sh
curl -fsSL https://github.com/njuyoung35/bedrock/releases/latest/download/bedrock.sh | sh

curl -fsSL https://github.com/njuyoung35/bedrock/releases/latest/download/bedrock.sh \
  | sh -s -- --profile container --tools ripgrep,fd,bat --bashrc keep --plan
```

`latest`는 움직이는 주소다. 재현이 필요하면 릴리스 태그를 고정하고 `SHA256SUMS`를 확인한다.
릴리스 태그를 푸시하면 [release 워크플로](.github/workflows/release.yml)가 같은 산출물과
체크섬을 발행한다. 아직 릴리스가 없다면 [로컬에서 빌드](docs/installer.md#로컬-빌드와-사용)한다.

## 목적별 시작점

| 하고 싶은 일 | 현재 경로 |
| --- | --- |
| 개인 홈 설정과 개발 도구 적용 | [사용자 환경](#사용자-환경) — Chezmoi + mise |
| Linux에 도구 몇 개 설치 | [패키지 설치기](docs/installer.md) — POSIX `sh`, 텍스트 메뉴 또는 플래그 |
| 비 NixOS 환경에서 기본 패키지 확인·설치 | [비 NixOS 패키지 프로비저닝](#비-nixos-패키지-프로비저닝) |
| mantle 설치·재설치·운영 | [mantle NixOS 가이드](docs/hosts/mantle.md) — USB 설치, 첫 부팅, 시크릿, Tailscale, dsh |
| 저장소 편집·검증·배포 | [작업 규칙과 실행 컨텍스트](AGENTS.md) |

## 사용자 환경

[Chezmoi 소스](home/chezmoi/)는 셸 등 사용자 홈 설정의 원본이고, [mise 설정](home/chezmoi/dot_config/mise/config.toml)은
개인 CLI와 버전 요청을 선언한다. 이 도구는 NixOS의 시스템 패키지와 별도로 관리한다.

체크아웃과 `bash`, `chezmoi`, `mise`가 있는 환경에서 실행한다.

```bash
DRY_RUN=1 bash scripts/user-env.sh  # 홈 설정 미리보기, mise 설치는 건너뜀
bash scripts/user-env.sh            # 실제 적용 (just user-env와 같은 경로)
```

## 비 NixOS 패키지 프로비저닝

[배포판별 패키지 목록](catalog/_packages.toml)을 읽는 기존 경로다. 영구 호스트에서는 목록을
참고해 직접 설치한다. Linux에서 도구를 고르고 Bash 설정을 적용하려면
[새 패키지 설치기](docs/installer.md)를 사용한다.

```bash
bash scripts/provision.sh               # 계획만 출력 (just provision과 같음)
bash scripts/provision.sh --apply        # base 패키지 설치
```

`--all`은 dev 패키지를 포함하고, `--with-mise`는 mise·Chezmoi 설치를 추가한다. 목록에는
`apt-get install` 등 패키지 매니저가 받는 설치 이름을 기록한다. Repology를 실행 중에 조회하지 않는 이유는
[패키지 매핑 결정](CHANGELOG.md#2026-12-06--호스트-프로비저닝-nix-라우터를-접고-선언적-열거로)에 기록했다.
목록은 기계가 생성·갱신하는 캐시(`_packages.toml`)이며, 사람은 `python3 scripts/catalog.py set`으로
한 항목씩 고치고 diff를 검토한다. L1·L2 도구 인벤토리는 [catalog/tools.toml](catalog/tools.toml)에 있다.

## 릴리스

`VERSION`이 마지막으로 발행한 버전의 기준이다. 호스트에서 먼저 계획을 보고, 확인 후 실행한다.

```bash
just release-plan   # 다음 vYYYY.MM.DD[.N], push할 커밋만 출력 (nix check 없음)
just release        # nix flake check → VERSION 커밋 → main/tag push
```

`just release`는 기존 태그와 겹치지 않는 다음 버전을 고르고, 실패 후 재실행하면 로컬 태그를
기준으로 이어간다. 태그가 원격에 올라가면 릴리스 워크플로가 산출물과 체크섬을 발행한다.

## 저장소 운영

```bash
bash scripts/host-context.sh  # guide= 가 가리키는 문서부터 확인
just --list                   # just가 설치된 개발 환경에서 사용 가능한 작업 확인
just check-catalog            # 도구 인벤토리와 mise·apt 매핑 일치 검증
```

[justfile](justfile)은 저장소 작업의 진입점이다. 현재 `just check`는 Nix flake 검사이며,
호스트 변경은 [실행 컨텍스트별 절차](AGENTS.md#0-항상-먼저-실행-컨텍스트를-확인한다)를 따른다.
결정의 배경과 변경 이력은 [CHANGELOG.md](CHANGELOG.md), 현재 상태와 다음 마일스톤은
[PROJECT.md](PROJECT.md)에 기록한다.

## 설계 중인 경로

- **팀 프로젝트:** 개인 설정을 빼고 도구 선언과 작업 진입점만 배치해, 이후 팀 저장소가 소유하는 번들.

[Linux 패키지 설치기](docs/installer.md)는 로컬 빌드와 `v*` 태그 릴리스 경로를 모두 지원한다.
첫 릴리스는 아직 태그를 푸시하지 않아 발행 전이다.
