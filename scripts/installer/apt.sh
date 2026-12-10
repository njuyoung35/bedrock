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

  # Distros differ; apt itself is the contract. The container marker and
  # os-release values are reported as context, not used as a gate.
  apt_block=
  if [ "$kernel" != Linux ]; then
    apt_block='Linux에서만 지원합니다.'
  else
    for needed in apt-get apt-cache dpkg-query; do
      if ! command -v "$needed" >/dev/null 2>&1; then
        apt_block="apt 기반 환경이 아닙니다: $needed 없음"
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
  apt_unavailable=
  [ -z "$apt_block" ] || return 0
  while IFS=' ' read -r apt_tool apt_package apt_executable; do
    case ,$tools, in *,"$apt_tool",*) ;; *) continue ;; esac
    if apt_package_present "$apt_package"; then
      apt_present=${apt_present:+$apt_present }$apt_package
    else
      apt_install=${apt_install:+$apt_install }$apt_package
      if ! apt_has_candidate "$apt_package"; then
        apt_unavailable=${apt_unavailable:+$apt_unavailable }$apt_package
      fi
    fi
  done <<EOF_APT_TABLE
$tool_table
EOF_APT_TABLE
}

apply_apt() (
  [ -n "$apt_install" ] || return 0
  status=0
  if ! apt-get -o APT::Update::Error-Mode=any update </dev/null >&2; then
    note 'apt 목록 갱신에 실패했습니다. 기존 목록으로 계속합니다.'
  fi

  # Install one package at a time so one bad tool cannot block the others.
  for package in $apt_install; do
    if apt_package_present "$package"; then
      continue
    fi
    if ! apt_has_candidate "$package"; then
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
  done
  return "$status"
)
