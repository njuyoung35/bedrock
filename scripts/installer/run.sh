# Public CLI and the shared plan/apply path used by both UIs.

note() { printf '%s\n' "$*" >&2; }
die() { note "오류: $*"; exit 1; }
usage_error() { note "사용법: $* (--help 참고)"; exit 2; }

usage() {
  printf 'bedrock · %s\n' "$build_id"
  printf '%s\n' \
    '동작 범위: apt 기반 Linux(Debian·Ubuntu 등). 적용은 대상 환경의 root에서만.' \
    '' \
    '인자 없이 실행하면 터미널이 있는 경우 대화형 메뉴를 엽니다.' \
    '  --profile container    apt 기반 Linux용 프로필 (적용 시 명시)' \
    '  --provider auto|apt|pacman|apk|dnf|brew  자동 감지(기본) 또는 강제' \
    '  --tools ID,ID          설치할 도구 ID, 예: ripgrep,fd,bat' \
    '  --bashrc keep|create|block|replace  유지(기본) / 없을 때 생성 / 관리 블록 갱신 / 전체 교체' \
    '  --plan                 변경 없이 선택과 계획 출력' \
    '  --apply                명시한 프로필/도구를 질문 없이 적용' \
    '  --interactive          지정하지 않은 항목만 질문 (--plan과 조합 가능)' \
    '  --non-interactive      질문 금지; 적용 권한을 주지 않음' \
    '  --help / --version     도움말 / 빌드 식별자'
}

parse_args() {
  while [ "$#" -gt 0 ]; do
    case $1 in
      -h|--help) usage; exit 0 ;;
      --version) printf 'bedrock %s\n' "$build_id"; exit 0 ;;
      --profile|--provider|--tools|--bashrc)
        opt=$1 val=${2-}
        shift
        case $val in ''|--*) usage_error "$opt 값이 필요합니다." ;; esac
        shift ;;
      --profile=*|--provider=*|--tools=*|--bashrc=*)
        opt=${1%%=*} val=${1#*=}
        [ -n "$val" ] || usage_error "$opt 값이 필요합니다."
        shift ;;
      --plan|--apply)
        requested_action=${1#--}
        [ -z "$action" ] || [ "$action" = "$requested_action" ] ||
          usage_error '--plan과 --apply는 함께 쓸 수 없습니다.'
        action=$requested_action
        shift
        continue ;;
      --interactive) interactive=yes; shift; continue ;;
      --non-interactive) non_interactive=yes; shift; continue ;;
      *) usage_error "알 수 없는 옵션: $1" ;;
    esac
    case $opt in
      --profile) profile=$val ;;
      --provider) provider=$val ;;
      --tools) tools_input=$val ;;
      --bashrc) bashrc_mode=$val ;;
    esac
  done

  case $profile in ''|container) ;; *) usage_error "지원하지 않는 프로필: $profile" ;; esac
  case $provider in auto|apt|pacman|apk|dnf|brew) ;; *) usage_error "지원하지 않는 공급자: $provider" ;; esac
  case $bashrc_mode in ''|keep|create|block|replace) ;; *) usage_error "지원하지 않는 Bash 설정: $bashrc_mode" ;; esac
  if [ "$interactive" = yes ] && { [ "$non_interactive" = yes ] || [ "$action" = apply ]; }; then
    usage_error '--interactive는 --non-interactive 또는 --apply와 함께 쓸 수 없습니다.'
  fi
  if [ "$action" = apply ] && { [ -z "$profile" ] || [ -z "$tools_input" ]; }; then
    usage_error '--apply에는 --profile container와 --tools 목록을 명시하세요.'
  fi
}

normalize_tools() (
  case $1 in ''|,*|*,|*,,*|*[!a-z0-9,-]*) usage_error "도구 ID를 쉼표로 구분하세요: $1" ;; esac
  remaining=$1
  while :; do
    selected_id=${remaining%%,*}
    case " $tool_ids " in *" $selected_id "*) ;; *) usage_error "지원하지 않는 도구: $selected_id" ;; esac
    case $remaining in *,*) remaining=${remaining#*,} ;; *) break ;; esac
  done

  # Canonical order: a Gum answer and CLI flags resolve to one plan.
  normalized=
  for allowed_id in $tool_ids; do
    case ,$1, in *,"$allowed_id",*) normalized=${normalized:+$normalized,}$allowed_id ;; esac
  done
  printf '%s\n' "$normalized"
)

prepare_plan() {
  tools=$(normalize_tools "$tools_input") || exit "$?"
  case $bashrc_mode in keep|create|block|replace) ;; *) usage_error 'Bash 설정 선택이 유효하지 않습니다.' ;; esac
  plan_packages
  blocked=$pm_block
  if [ -z "$pm_block" ]; then
    plan_bashrc
    blocked=$bashrc_block
    if [ -z "$blocked" ] && [ "$uid" != 0 ]; then
      blocked='적용에는 대상 환경의 root가 필요합니다. sudo를 자동 호출하지 않습니다.'
    fi
  else
    bashrc_action=blocked
    bashrc_path=
  fi
}

render_plan() {
  printf '%s\n' \
    "build=$build_id" "profile=$profile" "provider=$provider" "manager=$pm" \
    "os=$kernel/$os_id/$os_version" "arch=$architecture" "container=$container" "uid=$uid" \
    "tools=$tools" "packages.install=$pkg_install" "packages.present=$pkg_present_list" \
    "packages.unavailable=$pkg_unavailable" "bashrc.mode=$bashrc_mode" "bashrc.action=$bashrc_action"
  if [ -n "$pm_warning" ]; then printf 'warning=%s\n' "$pm_warning"; fi
  if [ -n "$pkg_install" ]; then printf '%s\n' 'packages.dependencies=resolved-on-apply'; fi
  if [ -n "$bashrc_path" ]; then printf 'bashrc.path=%s\n' "$bashrc_path"; fi
  if [ -n "$blocked" ]; then printf 'blocked=%s\n' "$blocked"; fi
  printf 'replay=--profile %s --provider %s --tools %s --bashrc %s --plan\n' \
    "$profile" "$provider" "$tools" "$bashrc_mode"
}

apply_plan() {
  [ -z "$blocked" ] || die "$blocked"
  pm_status=0
  # Bash settings are independent of any one tool. Apply them even if a
  # package is unavailable or fails, then report the partial failure.
  apply_packages || pm_status=$?
  apply_bashrc
  if [ "$pm_status" -ne 0 ]; then
    note '일부 도구를 설치하지 못했습니다. 성공한 도구와 Bash 설정은 반영됐습니다.'
    exit "$pm_status"
  fi
  note '적용을 마쳤습니다.'
}

main() {
  action= profile= provider=auto tools_input= bashrc_mode=
  interactive=no non_interactive=no
  argc=$#
  parse_args "$@"
  # Reject malformed explicit choices before any platform or UI probes.
  if [ -n "$tools_input" ]; then tools_input=$(normalize_tools "$tools_input") || exit "$?"; fi
  profile=${profile:-container}
  detect_environment

  if [ "$interactive" = yes ] &&
     ! { [ "$action" = plan ] && [ -n "$tools_input" ] && [ -n "$bashrc_mode" ]; }; then
    tty_available || die '대화형 모드에 제어 터미널이 없습니다. 플래그와 --plan 또는 --apply를 사용하세요.'
    wizard 3</dev/tty 4>/dev/tty
    return "$?"
  fi
  if [ "$argc" -eq 0 ]; then
    if [ -z "${CI:-}" ] && tty_available; then
      wizard 3</dev/tty 4>/dev/tty
    else
      note "감지: $kernel/$os_id/$os_version · $architecture · 컨테이너 $container. 변경하지 않았습니다."
      usage
    fi
    return "$?"
  fi

  # Without --apply this is only a preview of the available tools.
  tools_input=${tools_input:-$tool_ids_csv}
  bashrc_mode=${bashrc_mode:-keep}
  prepare_plan
  render_plan
  if [ "$action" = apply ]; then apply_plan; fi
}
