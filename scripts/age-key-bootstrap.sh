#!/usr/bin/env bash
# Puts the user age key in place on a fresh machine, so the sops templates can
# render. chezmoi runs this as a read-source-state.pre hook (see
# home/.chezmoi.toml.tmpl): templates are rendered while the source state is
# read, before any run_before script could help.
#
# No-op when the key file exists. Otherwise secrets/age-key.sops.yaml, whose
# only recipient is the YubiKey, is decrypted with the YubiKey's identity.
# DOTFILES_BOOTSTRAP_IDENTITY replaces the YubiKey with an identity file (tests).
set -euo pipefail

key=${SOPS_AGE_KEY_FILE:-$HOME/.config/sops/age/keys.txt}
[[ -s "$key" ]] && exit 0

src=$(cd "$(dirname "$0")/.." && pwd)/secrets/age-key.sops.yaml
warn() { echo "age-key-bootstrap: $*; sops templates will fail until $key exists" >&2; }
[[ -f "$src" ]] || {
  warn "$src is missing"
  exit 0
}

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
identity=${DOTFILES_BOOTSTRAP_IDENTITY:-}
if [[ -z "$identity" ]]; then
  identity=$tmp/yubikey-identity.txt
  if ! age-plugin-yubikey --identity >"$identity" 2>/dev/null || [[ ! -s "$identity" ]]; then
    warn "no YubiKey identity found (plug the YubiKey in and retry)"
    exit 0
  fi
fi

umask 077
mkdir -p "$(dirname "$key")"
if ! SOPS_AGE_KEY_FILE=$identity sops --decrypt --extract '["data"]' "$src" >"$tmp/keys.txt"; then
  warn "decrypting $src failed (YubiKey PIN or touch?)"
  exit 0
fi
mv "$tmp/keys.txt" "$key"
echo "age-key-bootstrap: wrote $key" >&2
