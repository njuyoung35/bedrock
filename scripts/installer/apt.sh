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

  apt_block=
  if [ "$kernel" != Linux ] || [ -e /etc/NIXOS ] || [ "$os_id" != debian ] || [ "$os_version" != 12 ]; then
    apt_block='Debian 12 컨테이너만 지원합니다.'
  elif [ "$container" != detected ]; then
    apt_block='Docker/Podman 컨테이너 표식을 찾지 못했습니다.'
  else
    for needed in apt-get apt-cache dpkg-query; do
      if ! command -v "$needed" >/dev/null 2>&1; then
        apt_block="필수 명령이 없습니다: $needed"
        break
      fi
    done
  fi
}

apt_package_present() (
  status=$(LC_ALL=C dpkg-query -W -f='${Status}' -- "$1" 2>/dev/null) || return 1
  case $status in
    'install ok installed'|'hold ok installed') return 0 ;;
    *) return 1 ;;
  esac
)

apt_has_candidate() (
  # Disable the writable binary caches even if the caller is root.
  policy=$(LC_ALL=C apt-cache -o Dir::Cache::pkgcache= -o Dir::Cache::srcpkgcache= policy -- "$1" 2>/dev/null) || return 1
  printf '%s\n' "$policy" | awk '$1 == "Candidate:" && $2 != "(none)" && NF >= 2 { found=1 } END { exit !found }'
)

plan_apt() {
  apt_install=
  apt_present=
  apt_unverified=
  [ -z "$apt_block" ] || return 0
  while IFS=' ' read -r apt_tool apt_package apt_executable; do
    case ,$tools, in *,"$apt_tool",*) ;; *) continue ;; esac
    if apt_package_present "$apt_package"; then
      apt_present=${apt_present:+$apt_present }$apt_package
    else
      apt_install=${apt_install:+$apt_install }$apt_package
      if ! apt_has_candidate "$apt_package"; then
        apt_unverified=${apt_unverified:+$apt_unverified }$apt_package
      fi
    fi
  done <<EOF_APT_TABLE
$tool_table
EOF_APT_TABLE
}

apply_apt() (
  [ -n "$apt_install" ] || return 0
  apt-get -o APT::Update::Error-Mode=any update </dev/null >&2 || die 'apt 목록 갱신에 실패했습니다. 도구나 홈 설정을 적용하지 않았습니다.'

  # Recheck against the refreshed indexes before installing anything. Never
  # silently substitute another provider, package, or subset.
  set --
  for package in $apt_install; do
    if ! apt_package_present "$package"; then
      apt_has_candidate "$package" || die "현재 apt 저장소에 설치 후보가 없습니다: $package"
      set -- "$@" "$package"
    fi
  done
  [ "$#" -gt 0 ] || return 0

  DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends --no-remove \
    -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold \
    -- "$@" </dev/null >&2 || die 'apt 설치에 실패했습니다. 패키지가 일부 변경됐을 수 있으며 Bash 설정은 적용하지 않았습니다.'
)
