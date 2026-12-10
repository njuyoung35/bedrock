# Linux 패키지 설치기

`bedrock.sh` 하나로 도구를 고르고, 원할 때만 Bash 설정을 적용한다. 대상은 Linux이며,
`apt`·`pacman`·`apk`·`dnf`·`brew`를 자동 감지한다. **현재 실제로 검증한 것은 apt 경로뿐**이고,
나머지는 코드는 있으나 테스트되지 않았다. 해당 매니저로 실행하면 실패 가능성이 있다는 경고를
출력한다. distro ID와 컨테이너 표식은 계획에 표시만 하고 게이트로 쓰지 않는다. NixOS 재빌드와
팀 프로젝트 설정은 이 설치기가 맡지 않는다. 홈이 볼륨으로 연결되어 있다면 셸 설정은 그 볼륨에
남으므로 적용 전에 대상 경로를 확인한다. 컨테이너 표식은 정보일 뿐 적용을 막지 않는다.
**호스트에서 실행하면 그 호스트의 패키지와 홈을 바꾸므로**, 먼저 `--plan`으로 `os=`, `uid=`,
`manager=`, `bashrc.path=`를 확인한다.

## 로컬 빌드와 사용

체크아웃에서 Python 3.11 이상으로 굽는다. 설치 대상에는 Python·Bash·mise·Chezmoi·Gum이
필요하지 않다. POSIX `sh`와 해당 패키지 매니저의 기본 명령을 쓴다.

```sh
python3 scripts/bake.py                 # 또는 just build-installer
sh _generated/release/bedrock.sh --help
```

빌드 결과를 대상 Linux로 가져간 다음 아래처럼 실행한다. 계획은 권한 상승 없이 조회할 수 있고,
실제 적용은 대상 환경의 root에서만 한다. 스크립트가 `sudo`를 부르지 않는다.

```sh
# 터미널에서 도구와 Bash 설정을 순서대로 선택
sh bedrock.sh

# 일부만 정해둔 경우: Bash 설정을 묻고, 적용 없이 동일한 계획 출력
sh bedrock.sh --interactive --plan --tools ripgrep,fd,bat

# 질문 없는 계획과 적용. --apply에는 프로필과 도구 목록이 필수다.
sh bedrock.sh --profile container --provider apt --tools ripgrep,fd,bat --bashrc keep --plan
sh bedrock.sh --profile container --provider apt --tools ripgrep,fd,bat --bashrc keep --apply
```

명시한 `--plan`에서는 터미널이 있어도 기본적으로 질문하지 않는다. `--interactive`를 따로
지정하면 빠진 항목만 물을 수 있다. 둘을 함께 지정해도 도구·Bash 설정이 모두 명시되면 터미널
없이 계획을 출력한다. `--non-interactive`는 질문을 금지할 뿐 적용 권한을 주지 않는다. 인자 없는
호출에 터미널이 없거나 `CI`가 비어 있지 않으면 환경 요약과 도움말만 보여준다.

Gum이 이미 있고 터미널에서 쓸 수 있으면 다중 선택과 최종 확인에 사용한다. 그렇지 않으면
번호 메뉴로 **같은 선택**을 할 수 있다. `1,3`, `1-4`, `all`, `all,-3`(3 제외), `-3`
(전체에서 3 제외)처럼 범위·전체·블랙리스트를 조합한다. Gum을 따로 설치하거나
다운로드하지 않는다. 두 UI 모두 스크립트가 들어오는 stdin이 아니라 `/dev/tty`에서 답을 읽고,
최종 확인의 빈 입력과 취소는 모두 미적용이다. 입력 플래그나 메뉴의 답은 같은 계획을 만든다.

## 적용 범위

- 패키지 매니저: `auto`가 `apt` → `pacman` → `apk` → `dnf` → `brew` 순으로 감지한다.
  `--provider`로 강제할 수 있다. **apt만 테스트됐다.** 다른 매니저는 계획과 적용 코드가 있지만
  실행 시 `warning=`과 stderr 경고가 나오고, 실패할 수 있다.
- 도구: `catalog/tools.toml`의 `[l2]` 도구(`ripgrep`, `fd`, `bat`, `fzf`, `eza`, `dust`,
  `zoxide`)를 고를 수 있다. 패키지 이름은 [캐시](../catalog/_packages.toml)에서 매니저별로
  가져오고, 캐시에 없는 조합은 그 매니저에서 건너뛴다. `packages.unavailable`은 **현재의 apt
  목록**에서 후보를 확인하지 못한 항목이다. 계획에서는 인덱스를 갱신하지 않는다. 적용 시
  apt는 `update`를 먼저 시도하고, 실패해도 기존 목록으로 계속한다. 패키지는 **한 개씩**
  설치하므로 후보가 없거나 설치가 실패한 도구만 격리되고 나머지는 계속 진행된다.
  mise의 버전 요청을 배포판 패키지 버전으로 번역하지는 않는다.
- `--bashrc keep`: 홈 파일에 쓰지 않는다(기본값). `create`: 일반 `.bashrc`가 없을 때만
  만든다. `block`: 기존 파일에 `# >>> BEDROCK >>>` / `# <<< BEDROCK <<<` 관리 블록을 추가하거나
  **그 구간만** 갱신한다. 바깥의 사용자 설정은 보존하고, 수정 시
  `.bashrc.bedrock-bak.*`에 백업한다. 같은 블록이 이미 있으면 다시 쓰지 않는다.
  `replace`: 전체 파일을 관리 블록으로 교체한다(백업 후). 블록 안에는 영문
  `DO NOT EDIT — managed by the bedrock installer` 경고가 들어간다.
  현재 실행자가 소유한 홈과 파일만 변경한다. 심볼릭 링크와 일반 파일이 아닌 경로는 변경하지
  않는다. 새 파일은 Bash를 열 때 읽히며, 현재 셸이나 로그인 셸을 바꾸지 않는다.
- `block`은 같은 머신에서 설치기를 다시 실행해도 안전한 기본 선택지다. 마커가 깨져 있으면
  추측해서 고치지 않고 `blocked`로 멈춘다.
- Bash 설정은 도구 설치와 독립적으로 적용된다. 일부 도구가 실패해도 Bash 설정은 계획대로
  반영되고, 종료 코드가 비0이면 어떤 도구가 실패했는지 출력에서 확인한다. **패키지 트랜잭션의
  롤백은 제공하지 않는다.** 적용 중 문제가 생기면 계획과 출력으로 어느 단계가 실패했는지 확인한다.

## Alias와 Neovim 설정

- alias는 [`catalog/tools.toml`](../catalog/tools.toml)의 `[l2]` 항목이 소유한다. `aliases`
  필드에 `"이름=명령"`을 추가하고 `python3 scripts/render_aliases.py`를 실행하면
  [공용 alias 파일](../home/chezmoi/dot_config/shell/aliases.sh)이 다시 생성된다. 이 파일은
  생성물이므로 직접 고치지 않는다. 설치기의 Bash 블록도 같은 데이터에서 만들어진다.
- Neovim 설정의 원본 경로는 `[l1]`의 `neovim.config = "dot_config/nvim"`이다. 컨테이너처럼
  Chezmoi 없이 시작할 때는 정적 파일만 골라 복사한다.

  ```sh
  python3 scripts/seed_home.py --tool neovim --target /root --dry-run
  python3 scripts/seed_home.py --tool neovim --target /root
  ```

  `dot_`·`private_`·`executable_` 접두사는 대상 이름/권한으로 변환하고, `.tmpl`·`run_`·심볼릭
  링크는 추측하지 않고 거부한다. 기존 파일은 `--force` 없이는 덮어쓰지 않는다.

## 배포와 원본 관리

`v*` 태그를 푸시하면 [release 워크플로](../.github/workflows/release.yml)가 테스트를 통과시킨
산출물과 `SHA256SUMS`를 발행하고, 발행된 URL을 `curl`로 다시 받아 `--version`까지 확인한다.
미리보기·대화형은 `curl -fsSL "$BEDROCK_URL" | sh`, 플래그는 `sh -s --` 뒤에 전달한다.
자동화에서는 파일 다운로드 성공과 신뢰하는 릴리스 체크섬을 확인한 뒤 `sh bedrock.sh …`를 실행하는
편이 좋다. 출력의 `build`는 선택을 재현할 때 비교할 식별자이고 `replay`는 동일 계획의 인자다.

- [L2 도구 인벤토리](../catalog/tools.toml)의 `[l2]`와 [mise 선언](../home/chezmoi/dot_config/mise/config.toml)의
  `[tools]`가 일치하는지 검증하고, [패키지 캐시](../catalog/_packages.toml)의 매니저별 이름을
  굽는다. 런타임에 변환 API를 조회하지 않는다.
- [컨테이너 Bash 원본](../home/container/bashrc)은 Chezmoi 홈 적용 범위 밖에 있다.
  [공용 alias 파일](../home/chezmoi/dot_config/shell/aliases.sh)은 생성물이며, 설치기는 같은
  데이터를 빌드에 포함하므로 `.bashrc` 외에 alias용 파일을 따로 쓰지 않는다.
- [생성기](../scripts/bake.py)와 [설치기 원본](../scripts/installer/)을 편집한다.
  `_generated/`는 커밋하지 않는다. 테스트는 `python3 tests/test_installer.py`
  (또는 `just test-installer`)로 실행한다. 패키지와 홈에 대한 변경은 격리된 테스트에서 확인한다.
- 카탈로그 일치는 `python3 scripts/catalog.py check`(또는 `just check-catalog`)로 확인한다.
  [패키지 이름 캐시](../catalog/_packages.toml)는 `_` 접두사로 표시한 기계 소유 파일이다.
  `scripts/catalog.py set`으로 한 키씩 갱신하고 커밋 전에 diff를 검토한다. 이 검사는 [CI](../.github/workflows/ci.yml)에서도 실행된다.
