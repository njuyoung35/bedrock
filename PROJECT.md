# bedrock — 현재 상태와 원칙

> 이 문서는 **지금**의 bedrock을 설명한다. 범위, 운영 원칙, 다음 마일스톤만 두고 날짜별
> 결정과 변경 이력은 [CHANGELOG.md](CHANGELOG.md)에 누적한다. 호스트 배포 절차는
> [mantle 운영 가이드](docs/hosts/mantle.md#5-운영)를 읽는다.

---

## 지금의 bedrock

머신 기반 설정, 개인 홈 환경, 개발 도구와 프로젝트 진입점을 관리하는 저장소다. 현재 NixOS
호스트 선언, Chezmoi·mise 사용자 환경, 비 NixOS 패키지 프로비저닝을 갖췄다. apt 기반 Linux용
[apt 기반 설치기](docs/installer.md)는 로컬에서 빌드할 수 있고, `v*` 태그를 푸시하면
CI와 [release 워크플로](.github/workflows/release.yml)가 테스트한 단일 산출물과 체크섬을
발행한다. 팀 레포지토리에 설정을 인계하는 경로는 설계 중이다.

- 저장소: <https://github.com/njuyoung35/bedrock>
- 최초 구축일: 2026-12-04 (Asia/Seoul)
- NixOS flake 초기 검증 환경: Linux 컨테이너의 Nix 2.36, nixpkgs `27.05.20261201.c555305` (flake.lock 고정)
- 첫 대상은 **mantle**이다. 원래 명세서의 i5-14500 데스크톱 대신 LG Gram을 NixOS 홈서버로
  전환하고, 공유 디스크를 보존하는 USB 설치를 완료했다(2026-12-04). 장치 제약과 설치·운영
  절차는 [mantle NixOS 가이드](docs/hosts/mantle.md)에 분리했다.

---

## 운영 원칙 (느슨한 규약)

- **커밋**: 한 커밋 = 한 의도. 메시지 형식은 자유. `fix:`, `feat:` 같은 prefix를
  강제하지 않는다. 필요하면 본문에 왜를 적는다.
- **버전/태그**: 릴리스 태그와 semver를 만들지 않는다. 배포 가능 상태 = `main` +
  `just deploy`. 날짜별 기록은 CHANGELOG.md에 남기되 기계적 릴리스 노트는 강제하지 않는다.
- **기록**: 구조/전제/결정이 바뀌면 [CHANGELOG.md](CHANGELOG.md)에 새 날짜 항목을
  추가한다. 오래된 항목은 지우지 않는다(역사가 곧 맥락). 현재 상태가 달라지면 이 문서를
  함께 고친다.
- **비밀**: 평문 시크릿은 어떤 형태로도 커밋하지 않는다. sops 암호문만 커밋한다.
- **SSoT**: 도구 인벤토리는 `catalog/tools.toml`의 `[l1]`·`[l2]`, L2 버전은 mise 설정,
  호스트/서비스 값은 `vars.nix`. 다른 파일에 복제하지 않는다.

---

## 다음 마일스톤

설치는 완료됐다(2026-12-04). nixos-anywhere 경로는 제거했고 재설치는 USB ISO 하나다.

1. **Tailscale 접근 정책 정리** — 관리자 → mantle TCP 22 허용을 `svc:dsh:443`과 별도
   항목으로 명시. 호스트 방화벽은 이미 열려 있으므로 콘솔 정책만 고치면 된다.
2. **시크릿 부트스트랩 자동화** — 호스트 키 사전 주입 또는 1회용 age 키로 첫 부팅부터
   tailscale up. "무접촉" 목표를 실제로 달성. 재설치 시 새 Tailscale 주소를 찾는 절차도 함께.
3. **chezmoi/mise 투영** — `catalog/render.py`로 비-NixOS 머신에 같은 도구 집합 투영,
   dotfiles를 이 저장소로 흡수.
4. **서비스 확장** — QuickSilver 등 추가 컨테이너, Beszel/Homepage 모니터링, 백업.
5. **네트워크 승격** — Tailscale Services 정의·호스트 승인 자동화, ACL 정리.
