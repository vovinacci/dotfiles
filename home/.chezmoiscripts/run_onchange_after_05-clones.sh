#!/usr/bin/env bash
# Tools that update themselves from their own git checkout, cloned once when
# missing: oh-my-zsh (`omz update`) and tpm (prefix + U in tmux).
# run_onchange: a later apply does not re-check, so re-run it by hand
# (chezmoi state delete-bucket --bucket=entryState) after deleting a clone.
# GIT_CONFIG_GLOBAL=/dev/null drops the https -> ssh insteadOf rewrite, so a
# fresh machine can clone before its ssh keys exist.
set -euo pipefail

clone() {
  local url=$1 dir=$2
  [[ -d "$dir/.git" ]] && return 0
  if [[ -e "$dir" ]]; then
    echo "clones: $dir exists but is not a git checkout; move it aside and re-apply" >&2
    return 1
  fi
  mkdir -p "$(dirname "$dir")"
  GIT_CONFIG_GLOBAL=/dev/null git clone --quiet --depth=1 "$url" "$dir"
}

clone https://github.com/ohmyzsh/ohmyzsh.git "${XDG_DATA_HOME:-$HOME/.local/share}/oh-my-zsh"
clone https://github.com/tmux-plugins/tpm.git "${XDG_CONFIG_HOME:-$HOME/.config}/tmux/plugins/tpm"
