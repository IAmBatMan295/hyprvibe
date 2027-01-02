echo ""
_hv_zsh_cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/hyprvibe/zsh"
_hv_source_cached() {
  local name="$1" bin="$2"; shift 2
  local cache="${_hv_zsh_cache_dir}/${name}.zsh"
  if [[ ! -s "$cache" || ( -n "$bin" && "$bin" -nt "$cache" ) ]]; then
    mkdir -p "$_hv_zsh_cache_dir"
    "$@" >| "${cache}.tmp.$$" 2>/dev/null && mv -f "${cache}.tmp.$$" "$cache" || rm -f "${cache}.tmp.$$"
  fi
  [[ -r "$cache" ]] && source "$cache"
}

POSH_THEME="${XDG_STATE_HOME:-$HOME/.local/state}/hyprvibe/current/zen.toml"
[[ ! -f "$POSH_THEME" ]] && POSH_THEME="$HOME/.config/ohmyposh/zen.toml"
if (( $+commands[oh-my-posh] )); then
  _hv_omp_cache="${_hv_zsh_cache_dir}/oh-my-posh.zsh"
  _hv_omp_meta="${_hv_zsh_cache_dir}/oh-my-posh.theme"
  _hv_omp_target="${POSH_THEME:A}"
  if [[ -s "$_hv_omp_cache" ]]; then
    _hv_omp_prev=""
    [[ -r "$_hv_omp_meta" ]] && _hv_omp_prev="$(<"$_hv_omp_meta")"
    if [[ "$_hv_omp_prev" != "$_hv_omp_target" || ( -e "$POSH_THEME" && "$POSH_THEME" -nt "$_hv_omp_cache" ) ]]; then
      rm -f "$_hv_omp_cache"
    else
      _hv_omp_body="$(<"$_hv_omp_cache")"
      if [[ "$_hv_omp_body" =~ "source \\\$'([^']+)'" && ! -r "${match[1]}" ]]; then
        rm -f "$_hv_omp_cache"
      fi
      unset _hv_omp_body
    fi
    unset _hv_omp_prev
  fi
  if [[ ! -s "$_hv_omp_cache" ]]; then
    mkdir -p "$_hv_zsh_cache_dir"
    printf '%s' "$_hv_omp_target" >| "$_hv_omp_meta"
  fi
  _hv_source_cached oh-my-posh "$commands[oh-my-posh]" oh-my-posh init zsh --config "$POSH_THEME"
  zmodload zsh/datetime 2>/dev/null || true
  export POSH_SESSION_ID="${EPOCHREALTIME:-$SECONDS}-$$"
  unset _hv_omp_cache _hv_omp_meta _hv_omp_target
fi
if (( $+commands[dircolors] )); then
  _hv_source_cached dircolors "$commands[dircolors]" sh -c 'dircolors -b | sed "s/;4[0-9]//g"'
fi

ZINIT_HOME="${XDG_DATA_HOME:-${HOME}/.local/share}/zinit/zinit.git"
[ ! -d "$ZINIT_HOME" ] && mkdir -p "$(dirname "$ZINIT_HOME")"
if [ ! -d "$ZINIT_HOME/.git" ]; then
  GIT_TERMINAL_PROMPT=0 timeout 8 git clone https://github.com/zdharma-continuum/zinit.git "$ZINIT_HOME" 2>/dev/null || true
fi
[[ -r "${ZINIT_HOME}/zinit.zsh" ]] && source "${ZINIT_HOME}/zinit.zsh"

# Load completions BEFORE compinit; turbo-defer OMZ snippets & fzf-tab (0a) before autosuggestions (0b) & syntax-highlighting (0c)
if (( $+functions[zinit] )); then
  zinit light zsh-users/zsh-completions
fi

autoload -Uz compinit
if [[ -n ${ZDOTDIR:-$HOME}/.zcompdump(#qN.mh+24) || ! -f ${ZDOTDIR:-$HOME}/.zcompdump ]]; then
  compinit
else
  compinit -C
fi

if (( $+functions[zinit] )); then
  if [[ -o interactive ]]; then
    zinit ice wait"0a" lucid
    zinit snippet OMZP::git
    zinit ice wait"0a" lucid
    zinit snippet OMZP::archlinux
    zinit ice wait"0a" lucid
    zinit snippet OMZP::sudo
    zinit ice wait"0a" lucid
    zinit light Aloxaf/fzf-tab
  else
    zinit snippet OMZP::git
    zinit snippet OMZP::archlinux
    zinit snippet OMZP::sudo
    zinit light Aloxaf/fzf-tab
  fi
fi

# Show hidden files in completions
setopt globdots

bindkey -e
bindkey '^j' history-search-backward
bindkey '^k' history-search-forward

# Stop word movement/selection cleanly at path and flag separators
WORDCHARS='*?_[]~=&;!#$%^(){}<>'

# Match zsh selection highlight to active foot selection colors (pure zsh, zero forks)
if [[ -r "${XDG_STATE_HOME:-$HOME/.local/state}/hyprvibe/current/foot.ini" ]]; then
  _hv_foot="$(<"${XDG_STATE_HOME:-$HOME/.local/state}/hyprvibe/current/foot.ini")"
  [[ "$_hv_foot" =~ 'selection-foreground=([0-9a-fA-F]{6})' ]] && _hv_sfg="#${match[1]}"
  [[ "$_hv_foot" =~ 'selection-background=([0-9a-fA-F]{6})' ]] && _hv_sbg="#${match[1]}"
  [[ -n "$_hv_sbg" && -n "$_hv_sfg" ]] && zle_highlight=(region:bg=${_hv_sbg},fg=${_hv_sfg})
  unset _hv_foot _hv_sfg _hv_sbg
else
  zle_highlight=(region:bg=8,fg=0)
fi

_zle_region_move() {
  if [[ "$WIDGET" == *select* ]]; then
    (( REGION_ACTIVE )) || zle set-mark-command
  else
    REGION_ACTIVE=0
  fi
  case "$WIDGET" in
    *char_left)  zle backward-char ;;
    *char_right) zle forward-char ;;
    *word_left)  zle backward-word ;;
    *word_right) zle forward-word ;;
    *line_up)    zle up-line ;;
    *line_down)  zle down-line ;;
    *hist_up)    zle up-line-or-history ;;
    *hist_down)  zle down-line-or-history ;;
    *home)       zle beginning-of-line ;;
    *end)        zle end-of-line ;;
  esac
}

_zle_region_delete() {
  if (( REGION_ACTIVE )); then
    zle kill-region
  elif [[ "$WIDGET" == *word_backspace* ]]; then
    zle backward-kill-word
  elif [[ "$WIDGET" == *backspace* ]]; then
    zle backward-delete-char
  else
    zle delete-char
  fi
}

for _w in _zle_select_char_left _zle_select_char_right _zle_select_word_left _zle_select_word_right \
          _zle_select_line_up _zle_select_line_down _zle_move_char_left _zle_move_char_right \
          _zle_move_word_left _zle_move_word_right _zle_move_hist_up _zle_move_hist_down \
          _zle_move_home _zle_move_end; do
  zle -N "$_w" _zle_region_move
done
zle -N _zle_backspace      _zle_region_delete
zle -N _zle_word_backspace _zle_region_delete
zle -N _zle_delete         _zle_region_delete
unset _w

# Word navigation & Home/End (all clear selection)
bindkey '^[[1;5D' _zle_move_word_left   # Ctrl+Left
bindkey '^[[1;5C' _zle_move_word_right  # Ctrl+Right
bindkey '^[[D'    _zle_move_char_left   # Left
bindkey '^[OD'    _zle_move_char_left
bindkey '^[[C'    _zle_move_char_right  # Right
bindkey '^[OC'    _zle_move_char_right
bindkey '^[[A'    _zle_move_hist_up     # Up
bindkey '^[OA'    _zle_move_hist_up
bindkey '^[[B'    _zle_move_hist_down   # Down
bindkey '^[OB'    _zle_move_hist_down
bindkey '^[[H'    _zle_move_home        # Home
bindkey '^[OH'    _zle_move_home
bindkey '^[[F'    _zle_move_end         # End
bindkey '^[OF'    _zle_move_end
bindkey '^[[3;5~' kill-word             # Ctrl+Delete

# Selection: Shift+Left/Right (char), Ctrl+Shift+Left/Right (word), Ctrl+Up/Down (line)
bindkey '^[[1;2D' _zle_select_char_left
bindkey '^[[1;2C' _zle_select_char_right
bindkey '^[[1;6D' _zle_select_word_left
bindkey '^[[1;6C' _zle_select_word_right
bindkey '^[[1;5A' _zle_select_line_up
bindkey '^[[1;5B' _zle_select_line_down

# Delete: Backspace (char/selection), Ctrl+Backspace (word), Ctrl+Shift+Backspace (^U via foot: line), Delete
bindkey '^?'      _zle_backspace
bindkey '^H'      _zle_word_backspace
bindkey '^[[3~'   _zle_delete

HISTSIZE=10000
HISTFILE=~/.zshrc_history
SAVEHIST=10000
setopt appendhistory
setopt sharehistory
setopt hist_ignore_space
setopt hist_ignore_all_dups
setopt hist_save_no_dups
setopt hist_find_no_dups

zstyle ':completion:*' matcher-list 'm:{a-z}={A-Za-z}'
zstyle ':completion:*' menu no
zstyle ':completion:*' list-colors "${(s.:.)LS_COLORS}"

# fzf-tab configuration - show hidden files & syntax-highlighted file previews
zstyle ':fzf-tab:complete:cd:*' fzf-preview 'if command -v eza >/dev/null 2>&1; then eza -a --color=always --icons=auto --group-directories-first "$realpath"; else ls -A --color "$realpath"; fi'
zstyle ':fzf-tab:complete:*:*' fzf-preview 'if [[ -d "$realpath" ]]; then if command -v eza >/dev/null 2>&1; then eza -a --color=always --icons=auto --group-directories-first "$realpath"; else ls -A --color "$realpath"; fi; elif [[ -f "$realpath" ]]; then if command -v bat >/dev/null 2>&1; then bat --color=always --style=numbers --line-range=:200 "$realpath"; else head -n 100 "$realpath"; fi; else echo "$realpath"; fi'

# Include hidden files in fzf completion
if (( $+commands[fd] )); then
  export FZF_DEFAULT_COMMAND='fd --hidden --exclude .git'
else
  export FZF_DEFAULT_COMMAND='find . -type f -o -type d'
fi
export FZF_CTRL_T_COMMAND="$FZF_DEFAULT_COMMAND"
export BAT_THEME="ansi"

if (( $+commands[fzf] )); then
  _hv_source_cached fzf "$commands[fzf]" fzf --zsh
fi
if (( $+commands[zoxide] )); then
  _hv_source_cached zoxide "$commands[zoxide]" zoxide init zsh
fi

# Dynamic FZF Theme Integration
FZF_THEME="${XDG_STATE_HOME:-$HOME/.local/state}/hyprvibe/current/fzf.zsh"
[[ -f "$FZF_THEME" ]] && source "$FZF_THEME"

if (( $+commands[eza] )); then
  alias ls='eza --icons=auto --group-directories-first'
  alias ll='eza -la --icons=auto --group-directories-first'
  alias la='eza -a --icons=auto --group-directories-first'
else
  alias ls='ls --color'
fi
alias zshrc='nvim ~/.zshrc'

# Yazi wrapper: cd into last visited directory on quit
y() {
  local tmp="$(mktemp -t "yazi-cwd.XXXXXX")" cwd
  yazi "$@" --cwd-file="$tmp"
  IFS= read -r -d '' cwd < "$tmp"
  [ -n "$cwd" ] && [ "$cwd" != "$PWD" ] && builtin cd -- "$cwd"
  rm -f -- "$tmp"
}

# Modular Zsh helpers (CMake + Ninja workflow)
_hv_cmake_helpers="${XDG_CONFIG_HOME:-$HOME/.config}/zsh/cmake-helpers.zsh"
if [[ -r "$_hv_cmake_helpers" ]]; then
  source "$_hv_cmake_helpers"
fi
unset _hv_cmake_helpers


# Load autosuggestions (0b) & syntax-highlighting (0c) AFTER custom ZLE widgets & wait"0a" fzf-tab
if (( $+functions[zinit] )); then
  if [[ -o interactive ]]; then
    zinit ice wait"0b" lucid atload"!_zsh_autosuggest_start"
    zinit light zsh-users/zsh-autosuggestions
    zinit ice wait"0c" lucid
    zinit light zsh-users/zsh-syntax-highlighting
  else
    zinit light zsh-users/zsh-autosuggestions
    zinit light zsh-users/zsh-syntax-highlighting
  fi
fi

# Deduplicate PATH & QML_IMPORT_PATH entries cleanly
typeset -U path PATH
[[ ":$PATH:" != *":$HOME/.local/bin:"* ]] && export PATH="$HOME/.local/bin:$PATH"
[[ ":${QML_IMPORT_PATH:-}:" != *":$HOME/.config/quickshell/Launcher:"* ]] && export QML_IMPORT_PATH="$HOME/.config/quickshell/Launcher${QML_IMPORT_PATH:+:$QML_IMPORT_PATH}"

unset _hv_zsh_cache_dir
unfunction _hv_source_cached 2>/dev/null || true

# Optional machine-local overrides (untracked by git)
if [[ -r "$HOME/.zshrc.local" ]]; then
  source "$HOME/.zshrc.local"
fi

