# dotfiles

User configuration for the NixOS hosts, managed with
[chezmoi](https://chezmoi.io). The programs come from the system configuration
([vovinacci/nixos-config](https://github.com/vovinacci/nixos-config)); this
repository only configures them.

## New machine

1. Plug in the YubiKey: it decrypts the age key, which decrypts everything in
   `secrets/`.

2. Clone, log in to every Bitwarden account, apply:

   ```shell
   chezmoi init vovinacci                          # clone into ~/.local/share/chezmoi
   ~/.local/share/chezmoi/bin/dotsecrets login     # per account: email, master password, authenticator code
   chezmoi apply
   ```

`dotsecrets login` restores the age key from the YubiKey, reads the private
account map (see [Bitwarden](#bitwarden)), points each account at its server
and logs in. The apply renders the secrets, writes the ssh keys, clones
oh-my-zsh, tpm and nvim-config, clones agents-home and runs `agents install`,
runs `mise install`, and bootstraps Neovim (`make bootstrap` in
`~/.config/nvim`). The clones of public repositories use https with the global
git config off; the private agents-home comes over ssh, with the keys the same
apply wrote first.

Nothing here is a dependency of the way in: the master passwords are
memorised, the authenticator seeds are on the phone, the recovery codes on
paper, and the age key needs only the YubiKey.

## Daily use

```shell
chezmoi diff          # what would change
chezmoi apply         # write it
chezmoi edit <file>   # edit the source of a managed file
chezmoi update        # pull, then apply
chezmoi cd            # a shell in the source
```

Tool versions: `mise upgrade` updates the everyday tools and writes the lock
through `~/.config/mise/mise.lock` into `locks/mise-global.lock`; commit it so
the other host installs the same versions. Renovate keeps the check tools in
`mise.toml` and the CI Actions current with one PR a month.

## Hosts

`home/.chezmoidata/hosts.yaml` says what each host is. Templates ask for a
role, never for a hostname:

| Role | Effect |
|------|--------|
| `sway` | the sway session: its config, helper units, udiskie, cursor theme |
| `desk-monitor` | `monitor-input` switches the shared Dell G3223Q to the other such host |

A host not listed gets no roles. Per-host settings (`trayHide`,
`monitorInput`, `displayScale`) sit next to the roles.

Plasma global shortcuts are one table, `home/.chezmoidata/plasma-shortcuts.yaml`.
`plasma-shortcuts check` compares the running session with it.

## Secrets

| Kind | Store |
|------|-------|
| Credentials: access keys, tokens, ssh private keys | Bitwarden, synced by `dotsecrets` |
| Private, not credentials: identity, ssh hosts, local shell settings, the account map | SOPS in `secrets/` |
| Everything else | plain in git |

### Bitwarden

`home/.chezmoidata/bitwarden.yaml` maps each credential file (path relative
to `$HOME`) to an account label: `personal`, `work1`, and so on. The labels
are neutral on purpose; the sops key `bitwarden_accounts` maps each one to its
CLI data dir (`~/.config/bw/<dir>`) and server, so this repository names no
employer:

```yaml
work1:
  dir: <data dir name>
  server: https://vault.bitwarden.com
```

In the vault a file is a secure note in the folder `dotfiles`, named after its
path (UTF-8, at most 7 000 bytes). Its template is one line, `dotsecrets cat
<path>`. An ssh private key's `.pub` is never stored: its template derives it
with `ssh-keygen -y`. While a file cannot be reached (no `bw`, logged out,
locked with no terminal, not pushed yet) chezmoi skips it and leaves it as it
is.

A binary file (not UTF-8, or with NUL bytes) is stored as the item's
attachment `content` with its sha256 in a field (Bitwarden Premium);
`dotsecrets cat` checks the hash before printing. The signature keys under
`~/.local/share/keys/` are such files. To replace one, overwrite it on disk
and run `dotsecrets push <path>` (or `push --from <new file> <path>` and then
`chezmoi apply`); `push --force` re-uploads even an unchanged one.

A path `<file>.d/<piece>` is one piece of `<file>`, rendered on its own and
joined in name order into `<file>`: `~/.aws/credentials` holds profiles from
several accounts that way. It has no `[default]` profile; `awsp <profile>`
(zsh) sets `AWS_PROFILE` for the shell. `~/.config/restic/` holds the
repository and password for the system backup service, which nixos-config
points at; its storage key is the `contabo` profile. GPG secret keys
(`gpgKeys` in the manifest) are never applied: `dotsecrets gpg-import` puts
one into the keyring when it is needed.

```shell
eval "$(dotsecrets unlock)"        # one session per account, for this shell
dotsecrets status                  # in-sync, local-newer, vault-newer, CONFLICT, DIFFERENT, ...
dotsecrets push <path>             # local -> vault; refuses if the vault changed too (--force)
dotsecrets push --from <file> <path>   # one-off import of a file kept elsewhere
dotsecrets pull <path>             # vault -> local (chezmoi apply)
dotsecrets adopt <path> <account>  # a new file: push it, add it to the manifest
dotsecrets login [<account>...]    # server + login, for a new machine
dotsecrets bw <account> <args...>  # bw for that account
dotsecrets lock                    # forget the sessions, lock the vaults
dotsecrets gpg-push <label> <key>  # GPG secret key + revocation cert -> item gpg/<label>
dotsecrets gpg-import <label>      # item gpg/<label> -> keyring, when the key is needed
```

A new work account: add its label to `bitwarden_accounts`
(`sops edit secrets/user.sops.yaml`), run `dotsecrets login <label>`, then
`dotsecrets adopt <path> <label>` for its files.

`dotsecrets` compares hashes with the last sync (`~/.local/state/dotsecrets`;
for a file only chezmoi wrote, the hash chezmoi recorded), and prints content
only through `cat`. Content reaches `bw` on stdin. A session is kept for 15
minutes in `$XDG_RUNTIME_DIR/dotsecrets`.

### SOPS

`secrets/` sits outside the chezmoi source, so chezmoi never copies it as it
is. `.sops.yaml` names two recipients, the user age key
(`~/.config/sops/age/keys.txt`) and the YubiKey; either decrypts.
`secrets/age-key.sops.yaml` holds the age key itself, for the YubiKey only:
`scripts/age-key-bootstrap.sh`, a chezmoi `read-source-state.pre` hook,
restores it when it is missing.

| File | Key | Writes |
|------|-----|--------|
| `user.sops.yaml` | `git_user_config` | `~/.config/git/user` |
| `user.sops.yaml` | `zsh_local` | `~/.config/zsh/local.zsh` |
| `user.sops.yaml` | `aws_config` (optional) | `~/.aws/config` |
| `user.sops.yaml` | `bitwarden_accounts` | nothing: read by `dotsecrets` |
| `ssh.sops.yaml` | `ssh_bundle` | `~/.ssh/config.d/` (a script, run when the file changes) |

```shell
sops edit secrets/user.sops.yaml           # edit; an optional key counts once it exists
sops updatekeys secrets/*.sops.yaml        # after changing recipients in .sops.yaml
sops --encrypt --input-type binary --output-type yaml \
  --filename-override secrets/age-key.sops.yaml \
  ~/.config/sops/age/keys.txt > secrets/age-key.sops.yaml   # refresh the age key copy
```

## Not here

- `~/.config/nvim`: a clone of
  [vovinacci/nvim-config](https://github.com/vovinacci/nvim-config). The
  apply clones it and keeps it on `main`: each apply fast-forwards it and runs
  `make bootstrap` when it moved. A clone with local changes or on another
  branch is skipped; work on nvim-config in its own checkout.
- tmux plugins: tpm installs them (prefix + I)
- yazi plugins: `ya pkg` installs them from `package.toml`

## Development

```shell
mise install          # the check tools, pinned in mise.toml
prek install          # hooks on commit
prek run --all-files  # the hooks, as CI runs them
tests/run.sh          # render every host into a scratch home and check it
```

The tests use synthetic secrets in `tests/fixtures/` and a fake `bw` in
`tests/fake-bw/`; they need no vault, no YubiKey and no network.

## License

[MIT](LICENSE.md)
