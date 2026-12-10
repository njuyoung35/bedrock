# Built into bedrock.sh. Do not execute this fragment on its own.

os_release_token() (
  token=$1
  case $token in
    \"*\") token=${token#\"}; token=${token%\"} ;;
    \'*\') token=${token#\'}; token=${token%\'} ;;
  esac
  case $token in
    ''|*[!a-zA-Z0-9._-]*) printf '%s\n' unknown ;;
    *) printf '%s\n' "$token" ;;
  esac
)

detect_environment() {
  kernel=$(uname -s)
  architecture=$(uname -m)
  uid=$(id -u)
  os_id=unknown
  os_version=unknown
  container=unknown
  if [ -e /.dockerenv ] || [ -e /run/.containerenv ]; then
    container=detected
  fi

  os_release=/etc/os-release
  if [ ! -r "$os_release" ]; then os_release=/usr/lib/os-release; fi
  if [ -r "$os_release" ]; then
    # os-release is data, not shell code to execute.
    while IFS= read -r os_line || [ -n "$os_line" ]; do
      case $os_line in
        ID=*) os_id=$(os_release_token "${os_line#ID=}") ;;
        VERSION_ID=*) os_version=$(os_release_token "${os_line#VERSION_ID=}") ;;
      esac
    done <"$os_release"
  fi

  pm=
  pm_block=
  pm_warning=
  case $provider in
    auto)
      if command -v apt-get >/dev/null 2>&1 && command -v apt-cache >/dev/null 2>&1 &&
         command -v dpkg-query >/dev/null 2>&1; then
        pm=apt
      elif command -v pacman >/dev/null 2>&1; then
        pm=pacman
      elif command -v apk >/dev/null 2>&1; then
        pm=apk
      elif command -v dnf >/dev/null 2>&1 && command -v rpm >/dev/null 2>&1; then
        pm=dnf
      elif command -v brew >/dev/null 2>&1; then
        pm=brew
      fi ;;
    *) pm=$provider ;;
  esac

  if [ "$kernel" != Linux ]; then
    pm_block='Linux에서만 지원합니다.'
    pm=
  elif [ -z "$pm" ]; then
    pm_block='지원하는 패키지 매니저를 찾지 못했습니다(apt/pacman/apk/dnf/brew).'
  else
    case $pm in
      apt)
        for needed in apt-get apt-cache dpkg-query; do
          command -v "$needed" >/dev/null 2>&1 || {
            pm_block="apt 기반 환경이 아닙니다: $needed 없음"
            pm=
            break
          }
        done ;;
      pacman) command -v pacman >/dev/null 2>&1 || { pm_block='pacman이 없습니다.'; pm=; } ;;
      apk) command -v apk >/dev/null 2>&1 || { pm_block='apk가 없습니다.'; pm=; } ;;
      dnf)
        command -v dnf >/dev/null 2>&1 && command -v rpm >/dev/null 2>&1 ||
          { pm_block='dnf 또는 rpm이 없습니다.'; pm=; } ;;
      brew) command -v brew >/dev/null 2>&1 || { pm_block='brew가 없습니다.'; pm=; } ;;
    esac
    if [ -n "$pm" ] && [ "$pm" != apt ]; then
      pm_warning="경고: $pm 지원은 아직 테스트되지 않았습니다. 실패할 수 있습니다."
    fi
  fi
}

pkg_present() (
  case $pm in
    apt)
      status=$(LC_ALL=C dpkg-query -W -f='${Status}' -- "$1" 2>/dev/null) || return 1
      case $status in
        'install ok installed'|'hold ok installed') return 0 ;;
        *) return 1 ;;
      esac ;;
    pacman) pacman -Q -- "$1" >/dev/null 2>&1 ;;
    apk) apk info -e "$1" >/dev/null 2>&1 ;;
    dnf) rpm -q "$1" >/dev/null 2>&1 ;;
    brew) brew list --versions "$1" >/dev/null 2>&1 ;;
    *) return 1 ;;
  esac
)

apt_has_candidate() (
  # Disable the writable binary caches even if the caller is root.
  policy=$(LC_ALL=C apt-cache -o Dir::Cache::pkgcache= -o Dir::Cache::srcpkgcache= policy -- "$1" 2>/dev/null) || return 1
  printf '%s\n' "$policy" | awk '$1 == "Candidate:" && $2 != "(none)" && NF >= 2 { found=1 } END { exit !found }'
)

pkg_has_candidate() {
  [ "$pm" = apt ] || return 0
  apt_has_candidate "$1"
}

plan_packages() {
  pkg_install=
  pkg_present_list=
  pkg_unavailable=
  [ -z "$pm_block" ] || return 0
  while IFS='	' read -r row_tool row_pm row_package row_exec; do
    [ "$row_pm" = "$pm" ] || continue
    case ,$tools, in *,"$row_tool",*) ;; *) continue ;; esac
    if pkg_present "$row_package"; then
      pkg_present_list=${pkg_present_list:+$pkg_present_list }$row_package
    else
      pkg_install=${pkg_install:+$pkg_install }$row_package
      if ! pkg_has_candidate "$row_package"; then
        pkg_unavailable=${pkg_unavailable:+$pkg_unavailable }$row_package
      fi
    fi
  done <<EOF_PACKAGE_TABLE
$tool_table
EOF_PACKAGE_TABLE
}

apply_packages() (
  [ -n "$pkg_install" ] || return 0
  [ -z "$pm_warning" ] || note "$pm_warning"
  status=0
  case $pm in
    apt)
      if ! apt-get -o APT::Update::Error-Mode=any update </dev/null >&2; then
        note 'apt 목록 갱신에 실패했습니다. 기존 목록으로 계속합니다.'
      fi
      for package in $pkg_install; do
        pkg_present "$package" && continue
        if ! pkg_has_candidate "$package"; then
          note "건너뜀(후보 없음): $package"
          status=1
          continue
        fi
        note "설치: $package"
        if ! DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends --no-remove \
          -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold \
          -- "$package" </dev/null >&2; then
          note "실패: $package (다른 도구는 계속)"
          status=1
        fi
      done ;;
    pacman)
      pacman -Sy --noconfirm </dev/null >&2 || note 'pacman 동기화에 실패했습니다. 계속 시도합니다.'
      for package in $pkg_install; do
        pkg_present "$package" && continue
        note "설치: $package"
        pacman -S --needed --noconfirm -- "$package" </dev/null >&2 ||
          { note "실패: $package (다른 도구는 계속)"; status=1; }
      done ;;
    apk)
      for package in $pkg_install; do
        pkg_present "$package" && continue
        note "설치: $package"
        apk add --no-cache -- "$package" </dev/null >&2 ||
          { note "실패: $package (다른 도구는 계속)"; status=1; }
      done ;;
    dnf)
      for package in $pkg_install; do
        pkg_present "$package" && continue
        note "설치: $package"
        dnf install -y -- "$package" </dev/null >&2 ||
          { note "실패: $package (다른 도구는 계속)"; status=1; }
      done ;;
    brew)
      for package in $pkg_install; do
        pkg_present "$package" && continue
        note "설치: $package"
        brew install "$package" </dev/null >&2 ||
          { note "실패: $package (다른 도구는 계속)"; status=1; }
      done ;;
  esac
  return "$status"
)
