# bedrock

머신의 기반 설정, 개인 작업 환경, 개발 도구와 프로젝트 진입점을 Git으로 관리하는 저장소다.
같은 호스트를 다시 구성하거나, 다른 호스트·임시 컨테이너에서 필요한 작업 환경만 가져오는
것이 목표다. **mantle은 bedrock으로 운영하는 첫 NixOS 호스트이지, 저장소 전체의 범위는 아니다.**

## 목적별 시작점

| 하고 싶은 일 | 현재 경로 |
| --- | --- |
| 개인 홈 설정과 개발 도구 적용 | [사용자 환경](#사용자-환경) — Chezmoi + mise |
| 비 NixOS 환경에서 기본 패키지 확인·설치 | [비 NixOS 패키지 프로비저닝](#비-nixos-패키지-프로비저닝) |
| mantle 설치·재설치·운영 | [mantle NixOS 가이드](docs/hosts/mantle.md) — USB 설치, 첫 부팅, 시크릿, Tailscale, dsh |
| 저장소 편집·검증·배포 | [작업 규칙과 실행 컨텍스트](AGENTS.md) |

## 사용자 환경

[Chezmoi 소스](dots/)는 셸 등 사용자 홈 설정의 원본이고, [mise 설정](dots/dot_config/mise/config.toml)은
개인 CLI와 버전 요청을 선언한다. 이 도구는 NixOS의 시스템 패키지와 별도로 관리한다.

체크아웃과 `bash`, `chezmoi`, `mise`가 있는 환경에서 실행한다.

```bash
DRY_RUN=1 bash scripts/user-env.sh  # 홈 설정 미리보기, mise 설치는 건너뜀
bash scripts/user-env.sh            # 실제 적용 (just user-env와 같은 경로)
```

## 비 NixOS 패키지 프로비저닝

[배포판별 패키지 목록](catalog/packages.toml)을 읽어 설치 계획을 보여 준다. 영구 호스트에서는
목록을 참고해 직접 설치하고, 반복 생성되는 컨테이너에서는 스크립트를 실행할 수 있다.

```bash
bash scripts/provision.sh               # 계획만 출력 (just provision과 같음)
bash scripts/provision.sh --apply        # base 패키지 설치
```

`--all`은 dev 패키지를 포함하고, `--with-mise`는 mise·Chezmoi 설치를 추가한다. Git 체크아웃이
없다면 `curl`과 `bash`가 준비된 환경에서 계획을 먼저 확인할 수 있다.

```bash
curl -fsSL https://raw.githubusercontent.com/njuyoung35/bedrock/main/scripts/provision.sh | bash
```

이 예시의 `main`은 고정된 버전이 아니다. 목록에는 `apt-get install` 등 패키지 매니저가
받는 설치 이름을 기록한다. Repology를 실행 중에 조회하지 않는 이유는
[패키지 매핑 결정](PROJECT.md#2026-12-06--호스트-프로비저닝-nix-라우터를-접고-선언적-열거로)에 기록했다.
NixOS 호스트의 운영용 도구는 별도 [baseline](catalog/tools.toml)에서 관리한다.

## 저장소 운영

```bash
bash scripts/host-context.sh  # guide= 가 가리키는 문서부터 확인
just --list                   # just가 설치된 개발 환경에서 사용 가능한 작업 확인
```

[justfile](justfile)은 저장소 작업의 진입점이다. 현재 `just check`는 Nix flake 검사이며,
호스트 변경은 [실행 컨텍스트별 절차](AGENTS.md#0-항상-먼저-실행-컨텍스트를-확인한다)를 따른다.
결정의 배경과 변경 이력은 [PROJECT.md](PROJECT.md)에 기록한다.

## 설계 중인 경로

- **임시 컨테이너:** mise 없이 필요한 CLI 몇 개를 고르고, 필요할 때만 Bash 설정을 적용하는 설치기.
- **팀 프로젝트:** 개인 설정을 빼고 도구 선언과 작업 진입점만 배치해, 이후 팀 저장소가 소유하는 번들.

두 경로는 아직 구현·배포되지 않았다.
