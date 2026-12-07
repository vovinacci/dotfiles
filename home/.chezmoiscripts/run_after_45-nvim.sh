#!/usr/bin/env bash
# Deploys nvim-config. ~/.config/nvim is a clone that only follows main
# (05-clones.sh makes it); work on nvim-config happens in its own checkout.
# Every apply fast-forwards the clone and runs `make bootstrap` when HEAD moved
# since the last bootstrap, so plugins and mason packages match its lockfiles.
# A clone with local changes or off main is left alone, never overwritten.
set -euo pipefail

dir=${XDG_CONFIG_HOME:-$HOME/.config}/nvim
stamp=${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/nvim-head
say() { echo "nvim: $*" >&2; }

if [[ ! -d "$dir/.git" ]]; then
  say "skipped, $dir is not a git checkout"
  exit 0
fi
branch=$(git -C "$dir" symbolic-ref --quiet --short HEAD || true)
if [[ "$branch" != main ]]; then
  say "skipped, $dir is on ${branch:-a detached HEAD}, not main"
  exit 0
fi
if [[ -n "$(git -C "$dir" status --porcelain)" ]]; then
  say "skipped, $dir has local changes"
  exit 0
fi
# Same as 05-clones.sh: no https -> ssh rewrite, so it works before ssh keys.
GIT_CONFIG_GLOBAL=/dev/null git -C "$dir" pull --quiet --ff-only ||
  say "pull failed (offline?); bootstrapping the current checkout"

head=$(git -C "$dir" rev-parse HEAD)
if [[ -f "$stamp" && "$(<"$stamp")" == "$head" ]]; then
  exit 0
fi
if ! command -v nvim >/dev/null; then
  say "skipped bootstrap, nvim is not installed"
  exit 0
fi
make -C "$dir" --no-print-directory bootstrap
mkdir -p "$(dirname "$stamp")"
echo "$head" >"$stamp"
