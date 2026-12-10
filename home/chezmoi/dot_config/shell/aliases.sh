# Shared interactive Bash/Zsh aliases for bedrock.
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

# Debian's native package may only provide a differently named executable.
if ! command -v fd >/dev/null 2>&1 && command -v fdfind >/dev/null 2>&1; then
  alias fd='fdfind'
fi
if ! command -v bat >/dev/null 2>&1 && command -v batcat >/dev/null 2>&1; then
  alias bat='batcat'
fi
