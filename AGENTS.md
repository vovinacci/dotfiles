# dotfiles

chezmoi source for the user configuration of the NixOS hosts. The README
explains the layout, secrets and bootstrap; this file adds what an agent needs.

## Stack

- chezmoi (`.chezmoiroot` = `home/`; minimum version in `home/.chezmoiversion`)
- bash for scripts, zsh for the shell config
- SOPS + age (+ age-plugin-yubikey) for `secrets/`; Bitwarden CLI through
  `bin/dotsecrets` for credentials
- check tools pinned in `mise.toml`

## Build and test

```shell
prek run --all-files   # hooks: whitespace, yaml/toml/json, shellcheck, shfmt -i 2, actionlint, rumdl, taplo, gitleaks
tests/run.sh           # renders every host from hosts.yaml into a scratch home; no network, no vault
```

Both run in CI (`.github/workflows/pr.yml`). `chezmoi diff` is the read-only
check against the live home.

Done includes docs: the README or doc that describes the changed behaviour is
updated in the same change, or the summary says none was needed. Docs name the
file that holds a value rather than copying the value.

## Conventions

- The checkout is the live configuration of the machine: never run
  `chezmoi apply` or `chezmoi init` without the user's word for that run.
- The repository is public. Bitwarden account labels stay neutral (`personal`,
  `work1`, ...); real account, employer and project names go only into the
  sops key `bitwarden_accounts` or other encrypted values.
- Never decrypt, print or re-encrypt `secrets/`, never read an age identity,
  never run `dotsecrets cat`/`pull`/`login`/`gpg-push`/`gpg-import`, never
  read `~/.ssh/keys`, and never render a secret template with real keys.
  Hand such steps to the user as exact commands. Fixtures under
  `tests/fixtures/` are synthetic and the only keys an agent may use.
- Host differences go into `home/.chezmoidata/hosts.yaml` as a role or a host
  setting; templates never compare `.chezmoi.hostname` themselves.
- Scripts in `home/.chezmoiscripts/` are `run_onchange_`, idempotent, and
  keyed on what they depend on. The exception is `run_after_45-nvim.sh`: it
  depends on a remote repository, so it runs on every apply and keeps its own
  stamp.
- A file that a program rewrites itself (GTK settings, docker config) is a
  `create_` seed.
- Tool versions: Renovate (`renovate.json`) bumps the check tools in
  `mise.toml` and the Actions in one monthly PR; chezmoi stays at the nixpkgs
  version. The everyday tools in `home/dot_config/mise/config.toml` are locked
  in `locks/mise-global.lock` (`~/.config/mise/mise.lock` links to it):
  `mise upgrade` moves them, then commit the lock.
- Plasma global shortcuts live in `home/.chezmoidata/plasma-shortcuts.yaml`
  and nowhere else; `plasma-shortcuts apply` sets them (file and running
  kglobalaccel), `plasma-shortcuts check` reports drift and clashes. Never
  write `kglobalshortcutsrc` directly: a running session saves over it.
- No hardcoded paths: `.chezmoi.homeDir`, `.chezmoi.workingTree`, XDG
  variables.
- Linux only; macOS was dropped.
- A change to behaviour that nixos-config also sets (zsh, tmux, git) names
  nixos-config in the summary.

## Rejected Findings

- `bitwarden-cli` missing from a package list -- packages come from
  nixos-config, not from this repository.
