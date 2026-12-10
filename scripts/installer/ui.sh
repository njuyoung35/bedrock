# Only these prompts read fd 3; presentation goes to fd 4. Neither is the
# pipe that supplied the installer itself.

tty_available() { (: </dev/tty) 2>/dev/null; }

select_ui() {
  use_gum=no
  if [ "${TERM:-dumb}" != dumb ] && command -v gum >/dev/null 2>&1 &&
     gum choose --help >/dev/null 2>&1 && gum confirm --help >/dev/null 2>&1; then
    use_gum=yes
  fi
}

choose_tools() (
  printf '\n설치할 도구를 고르세요.\n' >&4
  number=0
  menu_ids=
  while IFS='	' read -r menu_id menu_pm menu_package menu_executable; do
    [ "$menu_pm" = "$pm" ] || continue
    number=$((number + 1))
    menu_ids="$menu_ids $menu_id"
    printf '  %s) %s → %s (실행: %s)\n' "$number" "$menu_id" "$menu_package" "$menu_executable" >&4
  done <<EOF_MENU_TABLE
$tool_table
EOF_MENU_TABLE

  if [ "$use_gum" = yes ]; then
    unset GUM_CHOOSE_OUTPUT_DELIMITER GUM_CHOOSE_SELECTED GUM_CHOOSE_TIMEOUT
    selected=$(gum choose --no-limit --header '설치할 도구 (Tab: 선택)' -- $menu_ids <&3 2>&4) || return "$?"
    [ -n "$selected" ] || return 1
    printf '%s' "$selected" | tr '\n' ','
    return 0
  fi

  menu_count=$number
  has_number() {
    case " $2 " in *" $1 "*) return 0 ;; esac
    return 1
  }

  while :; do
    printf '번호 (1,3 / 1-4 / all / all,-3; q: 취소): ' >&4
    IFS= read -r answer <&3 || return 1
    answer=$(printf '%s' "$answer" | tr -d '[:space:]')
    case $answer in
      '') printf '번호를 입력하세요.\n' >&4; continue ;;
      q|Q) return 1 ;;
      *[!0-9a-zA-Z,-]*) printf '번호, 범위, all, 제외(-N)만 쓸 수 있습니다.\n' >&4; continue ;;
    esac

    old_ifs=$IFS
    IFS=,
    set -- $answer
    IFS=$old_ifs
    wanted=
    excluded=
    select_all=no
    valid=yes
    for token do
      case $token in
        all|ALL|All) select_all=yes ;;
        -*)
          spec=${token#-}
          case $spec in
            *-*)
              start=${spec%%-*}
              finish=${spec#*-}
              case $start in ''|*[!0-9]*) valid=no; break ;; esac
              case $finish in ''|*[!0-9]*) valid=no; break ;; esac
              if [ "$start" -lt 1 ] || [ "$finish" -gt "$menu_count" ] ||
                 [ "$start" -gt "$finish" ]; then
                valid=no
                break
              fi
              number=$start
              while [ "$number" -le "$finish" ]; do
                has_number "$number" "$excluded" || excluded="${excluded:+$excluded }$number"
                number=$((number + 1))
              done ;;
            *)
              case $spec in ''|*[!0-9]*) valid=no; break ;; esac
              if [ "$spec" -lt 1 ] || [ "$spec" -gt "$menu_count" ]; then
                valid=no
                break
              fi
              has_number "$spec" "$excluded" || excluded="${excluded:+$excluded }$spec" ;;
          esac ;;
        *-*)
          start=${token%%-*}
          finish=${token#*-}
          case $start in ''|*[!0-9]*) valid=no; break ;; esac
          case $finish in ''|*[!0-9]*) valid=no; break ;; esac
          if [ "$start" -lt 1 ] || [ "$finish" -gt "$menu_count" ] ||
             [ "$start" -gt "$finish" ]; then
            valid=no
            break
          fi
          number=$start
          while [ "$number" -le "$finish" ]; do
            has_number "$number" "$wanted" || wanted="${wanted:+$wanted }$number"
            number=$((number + 1))
          done ;;
        *)
          case $token in ''|*[!0-9]*) valid=no; break ;; esac
          if [ "$token" -lt 1 ] || [ "$token" -gt "$menu_count" ]; then
            valid=no
            break
          fi
          has_number "$token" "$wanted" || wanted="${wanted:+$wanted }$token" ;;
      esac
    done

    if [ "$valid" != yes ]; then
      printf '메뉴 번호와 범위를 확인하세요(1-%s).\n' "$menu_count" >&4
      continue
    fi
    # A bare blacklist ("-3") means all except 3.
    if [ "$select_all" = no ] && [ -z "$wanted" ] && [ -n "$excluded" ]; then
      select_all=yes
    fi

    selected=
    found=no
    number=0
    for menu_id in $menu_ids; do
      number=$((number + 1))
      has_number "$number" "$excluded" && continue
      if [ "$select_all" = yes ] || has_number "$number" "$wanted"; then
        selected=${selected:+$selected,}$menu_id
        found=yes
      fi
    done
    if [ "$found" = yes ]; then printf '%s\n' "$selected"; return 0; fi
    printf '도구를 하나 이상 선택하세요.\n' >&4
  done
)

choose_bashrc() (
  printf '\nBash 설정: 1) 유지  2) 없을 때 생성  3) 관리 블록 추가·갱신  4) 전체 교체\n' >&4
  if [ "$use_gum" = yes ]; then
    unset GUM_CHOOSE_OUTPUT_DELIMITER GUM_CHOOSE_SELECTED GUM_CHOOSE_TIMEOUT
    gum choose --header 'Bash 설정' -- keep create block replace <&3 2>&4
    return "$?"
  fi
  while :; do
    printf '선택 [1] (q: 취소): ' >&4
    IFS= read -r answer <&3 || return 1
    case $answer in
      ''|1) printf '%s\n' keep; return 0 ;;
      2) printf '%s\n' create; return 0 ;;
      3) printf '%s\n' block; return 0 ;;
      4) printf '%s\n' replace; return 0 ;;
      q|Q) return 1 ;;
      *) printf '1, 2, 3, 4 중에서 고르세요.\n' >&4 ;;
    esac
  done
)

confirm_apply() (
  if [ "$use_gum" = yes ]; then
    gum confirm --default=false --timeout=0s '이 계획을 적용할까요?' <&3 >&4 2>&4
    return "$?"
  fi
  printf '\n이 계획을 적용할까요? [y/N, r: 선택 수정]: ' >&4
  IFS= read -r answer <&3 || return 1
  case $answer in
    y|Y|yes|YES) return 0 ;;
    r|R) return 3 ;;
    *) return 1 ;;
  esac
)

wizard() {
  [ -z "$pm_block" ] || die "$pm_block"
  select_ui
  fixed_tools=$tools_input
  fixed_bashrc=$bashrc_mode
  printf '%s %s / %s · 컨테이너 · apt\n' "$os_id" "$os_version" "$architecture" >&4
  while :; do
    tools_input=$fixed_tools
    bashrc_mode=$fixed_bashrc
    if [ -z "$tools_input" ]; then
      tools_input=$(choose_tools) || { note '선택을 취소했습니다.'; return 0; }
    fi
    if [ -z "$bashrc_mode" ]; then
      bashrc_mode=$(choose_bashrc) || { note '선택을 취소했습니다.'; return 0; }
    fi
    prepare_plan
    render_plan
    [ "$action" != plan ] || return 0
    if [ -n "$blocked" ]; then note '적용 가능한 계획이 아닙니다.'; return 1; fi
    # If stdout is redirected, give the interactive user a copy to review.
    if [ ! -t 1 ]; then render_plan >&4; fi
    if confirm_apply; then
      apply_plan
      return 0
    else
      choice_status=$?
      if [ "$choice_status" = 3 ] && [ "$use_gum" = no ] &&
         { [ -z "$fixed_tools" ] || [ -z "$fixed_bashrc" ]; }; then
        continue
      fi
      note '적용하지 않았습니다.'
      return 0
    fi
  done
}
