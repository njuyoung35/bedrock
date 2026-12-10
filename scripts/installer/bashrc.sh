# The Bash payload is copied as bytes; the POSIX installer never sources it.

plan_bashrc() {
  bashrc_action=keep
  bashrc_path=
  bashrc_signature=
  bashrc_block=
  [ "$bashrc_mode" != keep ] || return 0

  bashrc_action=blocked
  case ${HOME:-} in
    /*) ;;
    *) bashrc_block='절대 경로인 HOME이 필요합니다.'; return 0 ;;
  esac
  if ! home_dir=$(CDPATH= cd -P "$HOME" && pwd -P) || [ "$home_dir" = / ]; then
    bashrc_block='Bash 설정을 적용할 HOME을 확인할 수 없습니다.'
    return 0
  fi
  bashrc_path=$home_dir/.bashrc

  if [ -L "$bashrc_path" ] || { [ -e "$bashrc_path" ] && [ ! -f "$bashrc_path" ]; }; then
    bashrc_block='심볼릭 링크나 일반 파일이 아닌 .bashrc는 변경하지 않습니다.'
  elif [ ! -e "$bashrc_path" ]; then
    bashrc_action=create
  elif bashrc_payload | cmp -s - "$bashrc_path"; then
    bashrc_action=unchanged
  elif [ "$bashrc_mode" = create ]; then
    bashrc_action=keep-existing
  elif bashrc_signature=$(sha256sum <"$bashrc_path"); then
    bashrc_action=replace
  else
    bashrc_block='기존 .bashrc를 읽을 수 없습니다.'
  fi

  case $bashrc_action in
    create|replace)
      if ! bashrc_writable; then
        bashrc_action=blocked
        bashrc_block='현재 사용자가 소유하고 쓸 수 있는 HOME의 .bashrc만 변경합니다.'
      fi ;;
  esac
}

bashrc_writable() {
  [ -w "$home_dir" ] && [ "$(stat -c %u -- "$home_dir")" = "$uid" ] &&
    { [ "$bashrc_action" != replace ] || [ "$(stat -c %u -- "$bashrc_path")" = "$uid" ]; }
}

bashrc_matches_plan() {
  [ -f "$bashrc_path" ] && [ ! -L "$bashrc_path" ] &&
    actual_signature=$(sha256sum <"$bashrc_path") && [ "$actual_signature" = "$bashrc_signature" ]
}

apply_bashrc() (
  case $bashrc_action in create|replace) ;; *) return 0 ;; esac

  if ! current_home=$(CDPATH= cd -P "$home_dir" && pwd -P) || [ "$current_home" != "$home_dir" ] ||
     ! bashrc_writable; then
    die '계획 이후 HOME 경로나 쓰기 권한이 변경되어 Bash 설정을 적용하지 않았습니다.'
  fi
  staged=
  backup=
  backup_ready=no
  cleanup_bashrc() {
    case $staged in "$home_dir"/.bashrc.bedrock-tmp.*) rm -f -- "$staged" ;; esac
    if [ "$backup_ready" = no ]; then
      case $backup in "$home_dir"/.bashrc.bedrock-bak.*) rm -f -- "$backup" ;; esac
    fi
  }
  trap cleanup_bashrc 0
  umask 077
  staged=$(mktemp "$home_dir/.bashrc.bedrock-tmp.XXXXXX") || die 'Bash 설정 임시 파일을 만들지 못했습니다.'
  case $staged in "$home_dir"/.bashrc.bedrock-tmp.*) ;; *) die '예상하지 못한 임시 파일 경로입니다.' ;; esac
  bashrc_payload >"$staged" || die 'Bash 설정 임시 파일을 쓰지 못했습니다.'

  if [ "$bashrc_action" = create ]; then
    # Same-filesystem link publishes the complete file without clobbering a
    # path that appeared between planning and applying. -T is GNU (Debian).
    ln -T -- "$staged" "$bashrc_path" || die 'Bash 설정을 생성하지 못했습니다. 기존 경로는 보존했습니다.'
    note "Bash 설정 생성: $bashrc_path"
    return 0
  fi

  bashrc_matches_plan || die '계획 이후 .bashrc가 바뀌어 교체하지 않았습니다.'
  backup=$(mktemp "$home_dir/.bashrc.bedrock-bak.XXXXXX") || die 'Bash 백업 파일을 만들지 못했습니다.'
  case $backup in "$home_dir"/.bashrc.bedrock-bak.*) ;; *) die '예상하지 못한 Bash 백업 경로입니다.' ;; esac
  if ! cp -pP -- "$bashrc_path" "$backup" || [ -L "$backup" ] ||
     ! bashrc_matches_plan || ! cmp -s "$bashrc_path" "$backup"; then
    die '기존 .bashrc 백업을 확인하지 못해 교체하지 않았습니다.'
  fi
  backup_ready=yes
  note "Bash 설정 백업: $backup"
  mv -fT -- "$staged" "$bashrc_path" || die 'Bash 설정 교체에 실패했습니다. 백업을 확인하세요.'
  note "Bash 설정 교체: $bashrc_path"
)
