#!/usr/bin/env bash
# Git checkouts cloned once when missing: oh-my-zsh (`omz update`), tpm
# (prefix + U in tmux) and nvim-config, which 45-nvim.sh keeps on main.
# run_onchange: a later apply does not re-check, so re-run it by hand
# (chezmoi state delete-bucket --bucket=entryState) after deleting a clone.
# GIT_CONFIG_GLOBAL=/dev/null keeps the user's git config (signing, url
# rewrites) out of these clones, so a fresh machine clones before its keys exist.
set -euo pipefail

clone() {
  local url=$1 dir=$2
  shift 2
  [[ -d "$dir/.git" ]] && return 0
  if [[ -e "$dir" ]]; then
    echo "clones: $dir exists but is not a git checkout; move it aside and re-apply" >&2
    return 1
  fi
  mkdir -p "$(dirname "$dir")"
  GIT_CONFIG_GLOBAL=/dev/null git clone --quiet "$@" "$url" "$dir"
}

clone https://github.com/ohmyzsh/ohmyzsh.git "${XDG_DATA_HOME:-$HOME/.local/share}/oh-my-zsh" --depth=1
clone https://github.com/tmux-plugins/tpm.git "${XDG_CONFIG_HOME:-$HOME/.config}/tmux/plugins/tpm" --depth=1
# Full history: `git log` in the deployed config shows what an update brought.
clone https://github.com/vovinacci/nvim-config.git "${XDG_CONFIG_HOME:-$HOME/.config}/nvim"
