#!/usr/bin/env bash
# Release gate: check state, bump VERSION from today's date, commit, tag, push.
# Run through `just release` on the host; `just release-plan` only previews.

set -euo pipefail

repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo"

plan=no
yes=no
while [ "$#" -gt 0 ]; do
  case "$1" in
    --plan) plan=yes ;;
    --yes|-y) yes=yes ;;
    -h|--help)
      sed -n '2,6p' "${BASH_SOURCE[0]}"
      exit 0 ;;
    *) printf 'release: 알 수 없는 옵션: %s\n' "$1" >&2; exit 2 ;;
  esac
  shift
done

die() { printf 'release: %s\n' "$*" >&2; exit 1; }
note() { printf '%s\n' "$*" >&2; }

git rev-parse --git-dir >/dev/null 2>&1 || die 'git 저장소가 아닙니다.'
[ -f VERSION ] || die 'VERSION 파일이 없습니다.'
current=$(tr -d '[:space:]' <VERSION)
[ -n "$current" ] || die 'VERSION 파일이 비어 있습니다.'

split_version() {
  if [[ $1 =~ ^([0-9]{4}\.[0-9]{2}\.[0-9]{2})(\.([0-9]+))?$ ]]; then
    ver_date=${BASH_REMATCH[1]}
    ver_rev=${BASH_REMATCH[3]:-0}
  else
    die "VERSION 형식이 잘못됐습니다(YYYY.MM.DD[.N]): $1"
  fi
}
format_version() {
  if [ "$2" -eq 0 ]; then printf '%s' "$1"; else printf '%s.%s' "$1" "$2"; fi
}
version_gt() {
  split_version "$1"; local left_date=$ver_date left_rev=$ver_rev
  split_version "$2"
  if [[ $left_date > $ver_date ]]; then return 0; fi
  if [[ $left_date < $ver_date ]]; then return 1; fi
  [ "$left_rev" -gt "$ver_rev" ]
}
tag_at() { git rev-parse -q --verify "refs/tags/$1^{commit}" 2>/dev/null || true; }
tag_exists() { git rev-parse -q --verify "refs/tags/$1" >/dev/null 2>&1; }

branch=$(git symbolic-ref --short HEAD 2>/dev/null || true)
[ "$branch" = main ] || die "main 브랜치에서 실행하세요(현재: ${branch:-detached})."
[ -z "$(git status --porcelain)" ] || die '작업 트리가 깨끗하지 않습니다. 먼저 정리하세요.'

note 'origin의 main과 태그를 갱신합니다.'
git fetch --quiet origin main --tags || die 'git fetch에 실패했습니다.'

git merge-base --is-ancestor origin/main HEAD ||
  die 'origin/main이 HEAD의 조상이 아닙니다. pull/rebase 후 다시 실행하세요.'
ahead=$(git rev-list --count origin/main..HEAD)
[ "$ahead" -gt 0 ] || die 'push할 커밋이 없습니다.'

split_version "$current"
cur_date=$ver_date
cur_rev=$ver_rev
today=$(TZ=Asia/Seoul date +%Y.%m.%d)
if [[ $today > $cur_date ]]; then
  cand_date=$today
  cand_rev=0
else
  cand_date=$cur_date
  cand_rev=$((cur_rev + 1))
fi

limit=0
while :; do
  limit=$((limit + 1))
  [ "$limit" -le 1000 ] || die '버전 후보를 찾지 못했습니다.'
  candidate=$(format_version "$cand_date" "$cand_rev")
  if ! version_gt "$candidate" "$current"; then
    cand_rev=$((cand_rev + 1))
    continue
  fi
  tag_exists "v$candidate" || break
  cand_rev=$((cand_rev + 1))
done

resume=no
head_subject=$(git log -1 --format=%s)
if existing=$(tag_at "v$current") && [ -n "$existing" ] &&
   [ "$existing" = "$(git rev-parse HEAD)" ]; then
  resume=yes
  candidate=$current
  note "이미 HEAD에 v$current 태그가 있습니다. push만 다시 시도합니다."
elif [ "$head_subject" = "release: v$current" ] && ! tag_exists "v$current"; then
  resume=yes
  candidate=$current
  note "HEAD가 v$current 릴리스 커밋입니다. 태그와 push를 이어갑니다."
fi

note "branch: main"
note "origin/main..HEAD: $ahead commit(s)"
note "VERSION: $current"
note "next: v$candidate (VERSION ${candidate#v})"
note "commits:"
git log --oneline origin/main..HEAD | sed 's/^/  /' >&2

if [ "$plan" = yes ]; then
  note '계획만 출력했습니다. 실제 push는 `just release`에서 합니다.'
  exit 0
fi
if [ "$resume" = no ] && [ "$yes" = no ]; then
  [ -t 0 ] || die '비대화형 실행에는 --yes가 필요합니다.'
  printf 'v%s를 발행할까요? [y/N]: ' "$candidate" >&2
  IFS= read -r answer || die '입력을 읽지 못했습니다.'
  case $answer in
    y|Y|yes|YES) ;;
    *) die '취소했습니다.' ;;
  esac
fi

if [ "$resume" = no ]; then
  printf '%s\n' "$candidate" >VERSION
  git add -- VERSION
  git commit -m "release: v$candidate" || die 'VERSION 커밋에 실패했습니다.'
fi
if ! tag_exists "v$candidate"; then
  git tag -a "v$candidate" -m "bedrock v$candidate" || die '태그 생성에 실패했습니다.'
fi

git push origin main || die 'main push에 실패했습니다. 태그는 로컬에 있으니 재실행하면 이어갑니다.'
git push origin "v$candidate" || die '태그 push에 실패했습니다. 재실행하면 이어갑니다.'

note "완료: v$candidate"
note "https://github.com/njuyoung35/bedrock/releases/tag/v$candidate"
