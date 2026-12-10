# bedrock — Bash와 Zsh에서 공유하는 대화형 alias.
if command -v eza >/dev/null 2>&1; then
  alias ls='eza'
  alias l='eza -l --group-directories-first'
  alias lt='eza -l --sort=newest'
  alias llt='eza -l --sort=newest --git --icons'
else
  alias l='ls -lh'
  alias lt='ls -lht'
  alias llt='ls -laht'
fi

if command -v rg >/dev/null 2>&1; then
  alias rgi='rg -i'
fi

# Debian 네이티브 패키지가 다른 이름의 실행 파일만 제공하는 경우.
if ! command -v fd >/dev/null 2>&1 && command -v fdfind >/dev/null 2>&1; then
  alias fd='fdfind'
fi
if ! command -v bat >/dev/null 2>&1 && command -v batcat >/dev/null 2>&1; then
  alias bat='batcat'
fi
