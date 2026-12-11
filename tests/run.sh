#!/usr/bin/env bash
# Renders the chezmoi source into a scratch home, with secrets/ replaced by the
# synthetic ones in tests/fixtures, and checks the result. Externals and
# scripts are left out: they need the network or a live desktop session.
# Needs chezmoi, sops, age, git, jq, yq, zsh and shellcheck (mise.toml pins
# them); touches nothing outside a temp dir.
set -euo pipefail

root=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
# mise shims resolve tools per HOME; with HOME pointed at a scratch dir they
# take the real ~/.config/mise as an untrusted project config and fail. Put
# the pinned tools themselves ahead of the shims.
if command -v mise >/dev/null; then
  PATH=$(cd "$root" && mise bin-paths 2>/dev/null | paste -sd:):$PATH
fi
# Scratch repos ignore the user's git config (signing, hooks, insteadOf).
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
src=$tmp/src home=$tmp/home
fails=0

ok() { printf 'ok    %s\n' "$1"; }
fail() {
  printf 'FAIL  %s\n' "$1"
  fails=$((fails + 1))
}
check() {
  local name=$1
  shift
  if "$@"; then ok "$name"; else fail "$name"; fi
}
mode() { stat -c %a "$1"; }

# Tracked and new (not ignored) files, so the tests see uncommitted work too.
mkdir -p "$src" "$home"
git -C "$root" ls-files -coz --exclude-standard |
  tar -C "$root" --null -T - -cf - | tar -C "$src" -xf -
rm -rf "$src/secrets"
cp -R "$root/tests/fixtures/secrets" "$src/secrets"
# The templates find secrets/ through .chezmoi.workingTree, a git work tree.
git -C "$src" init -q

export SOPS_AGE_KEY_FILE=$root/tests/fixtures/age-key.txt

# Bitwarden: a fake bw (tests/fake-bw) with one JSON store per account,
# unlocked by the fake session. The vault is seeded through dotsecrets itself.
export PATH=$root/tests/fake-bw:$PATH FAKE_BW_DIR=$tmp/bw
export BW_SESSION_WORK1=fake-session BW_SESSION_PERSONAL=fake-session
export XDG_RUNTIME_DIR=$tmp/run
mkdir -p "$FAKE_BW_DIR" "$XDG_RUNTIME_DIR"
seed=$tmp/seed
# ~/.aws/credentials is built from pieces in two accounts (10-work1 in work1,
# 20-contabo in personal); the test also checks their join order.
mkdir -p "$seed/.aws/credentials.d" "$seed/.config/restic"
printf '[fixture-work]\naws_access_key_id = FIXTURE\n' >"$seed/.aws/credentials.d/10-work1"
printf '[fixture-personal]\naws_access_key_id = FIXTURE2\n' >"$seed/.aws/credentials.d/20-contabo"
echo 's3:https://s3.example.invalid/fixture/host' >"$seed/.config/restic/repository"
echo fixture-password >"$seed/.config/restic/password"
ds() { HOME=$1 XDG_STATE_HOME=$1/state "$src/bin/dotsecrets" "${@:2}"; }
ds "$seed" push .aws/credentials.d/10-work1 >/dev/null
ds "$seed" push .aws/credentials.d/20-contabo >/dev/null
ds "$seed" push .config/restic/repository >/dev/null
ds "$seed" push .config/restic/password >/dev/null
# ssh keys: throwaway keypairs, pushed like any other file; the .pub stays in
# the seed home for comparison.
for p in $(yq -r '.bitwardenFiles | keys | .[] | select(test("^\\.ssh/keys/"))' "$src/home/.chezmoidata/bitwarden.yaml"); do
  mkdir -p "$(dirname "$seed/$p")"
  ssh-keygen -q -t ed25519 -N '' -C fixture@example.invalid -f "$seed/$p"
  ds "$seed" push "$p" >/dev/null
done
# Binary files (signature keys): random bytes with NULs, larger than a note.
for p in $(yq -r '.bitwardenFiles | keys | .[] | select(test("^\\.local/share/keys/"))' "$src/home/.chezmoidata/bitwarden.yaml"); do
  mkdir -p "$(dirname "$seed/$p")"
  {
    head -c 9000 /dev/urandom
    printf '\0\0end'
  } >"$seed/$p"
  ds "$seed" push "$p" >/dev/null
done
bin=.local/share/keys/pe/DigSig/vovin/Key-6.pfx

: >"$tmp/chezmoi.toml"
# A host not in .chezmoidata/hosts.yaml, so the result does not depend on the
# machine the tests run on; the per-host renders are at the end.
hostdata='{"chezmoi":{"hostname":"test-host"}}'
chezmoi apply \
  --source "$src" --destination "$home" \
  --config "$tmp/chezmoi.toml" --cache "$tmp/cache" \
  --persistent-state "$tmp/state.boltdb" \
  --override-data "$hostdata" \
  --exclude externals,scripts --no-tty --force

check "git user rendered from sops" grep -q 'email = fixture@example.invalid' "$home/.config/git/user"
check "git user is 600" test "$(mode "$home/.config/git/user")" = 600
check "zsh local rendered from sops" grep -qx 'export DOTFILES_FIXTURE=1' "$home/.config/zsh/local.zsh"
check "zsh local is 600" test "$(mode "$home/.config/zsh/local.zsh")" = 600

# aws config: optional sops key, rendered when present, ignored otherwise.
# aws credentials: from Bitwarden.
check "aws config rendered from sops" grep -qx '\[profile fixture\]' "$home/.aws/config"
check "aws credentials piece rendered from Bitwarden" \
  cmp -s "$home/.aws/credentials.d/10-work1" "$seed/.aws/credentials.d/10-work1"
check "aws credentials joined from both accounts' pieces, in name order" \
  cmp -s "$home/.aws/credentials" <(cat "$seed/.aws/credentials.d/10-work1" <(echo) "$seed/.aws/credentials.d/20-contabo")
check "aws credentials has no [default] profile" bash -c '! grep -qx "\[default\]" "$1"' _ "$home/.aws/credentials"
check "account labels map to private data dirs (work1 -> fixture-work)" test -s "$FAKE_BW_DIR/fixture-work.json"
k=.ssh/keys/backup/id_ed25519_backup
check "ssh private key rendered from Bitwarden" cmp -s "$home/$k" "$seed/$k"
check "ssh private key is 600, its dirs 700" \
  test "$(mode "$home/$k"):$(mode "$(dirname "$home/$k")"):$(mode "$home/.ssh/keys")" = 600:700:700
check "ssh public key derived from the private one" cmp -s "$home/$k.pub" "$seed/$k.pub"
cp "$FAKE_BW_DIR/personal.json" "$tmp/personal.json.bak"
jq --arg n "$k" 'del(.items[] | select(.name == $n))' "$tmp/personal.json.bak" >"$FAKE_BW_DIR/personal.json"
check "dotsecrets: not ready while the file is not in the vault" \
  test "$("$src/bin/dotsecrets" ready "$k" 2>/dev/null)" = no
cp "$tmp/personal.json.bak" "$FAKE_BW_DIR/personal.json"
check "aws files are 600 in a 700 dir" \
  test "$(mode "$home/.aws/config")$(mode "$home/.aws/credentials")$(mode "$home/.aws")" = 600600700
check "restic repository and password rendered from Bitwarden" \
  cmp -s <(cat "$home/.config/restic/repository" "$home/.config/restic/password") \
  <(cat "$seed/.config/restic/repository" "$seed/.config/restic/password")
check "restic files are 600 in a 700 dir" \
  test "$(mode "$home/.config/restic/password")$(mode "$home/.config/restic")" = 600700
check "binary file rendered byte for byte from its attachment" cmp -s "$home/$bin" "$seed/$bin"
check "binary file is 600 in 700 dirs" \
  test "$(mode "$home/$bin")$(mode "$home/.local/share/keys")" = 600700
# shellcheck disable=SC2016 # jq program
check "binary item: note marker and sha256 field, no content in the notes" \
  test "$(jq --arg n "$bin" --arg h "$(sha256sum <"$seed/$bin" | cut -d' ' -f1)" \
    '.items[] | select(.name == $n) | (.notes | startswith("Binary file")) and
     ([.fields[] | select(.name == "sha256")][0].value == $h) and (.attachments | length == 1)' \
    "$FAKE_BW_DIR/personal.json")" = true
nokey=$tmp/nokey
cp -R "$src" "$nokey"
cp "$src/secrets/ssh.sops.yaml" "$nokey/secrets/user.sops.yaml"
chezmoi execute-template --source "$nokey" --config "$tmp/chezmoi.toml" \
  <"$nokey/home/.chezmoiignore" >"$tmp/nokey-ignore"
check "aws config ignored while its key is missing" grep -qx '\.aws/config' "$tmp/nokey-ignore"
check "checkouts use the personal email" test "$(
  mkdir -p "$home/src/repo" && git -C "$home/src/repo" init -q &&
    env -u XDG_CONFIG_HOME -u GIT_CONFIG_GLOBAL HOME="$home" GIT_CONFIG_NOSYSTEM=1 git -C "$home/src/repo" config user.email
)" = fixture@example.invalid

check "editorconfig, npmrc, pip.conf in place" \
  test -f "$home/.editorconfig" -a -f "$home/.npmrc" -a -f "$home/.config/pip/pip.conf"
check "docker config is 600 in a 700 dir" \
  test "$(mode "$home/.docker/config.json")$(mode "$home/.docker")" = 600700
check "zshrc and zshenv parse" zsh -n "$home/.zshrc" "$home/.zshenv"

# Scripts are rendered and run one by one, with HOME pointing at the scratch
# home.
run_script() {
  chezmoi execute-template --source "$src" --config "$tmp/chezmoi.toml" --override-data "$hostdata" \
    <"$src/home/.chezmoiscripts/$1" >"$tmp/script.sh"
  HOME=$home bash "$tmp/script.sh"
}
run_script run_onchange_after_06-ssh-bundle.sh.tmpl
check "ssh bundle wrote config.d" grep -qx 'Host fixture' "$home/.ssh/config.d/00-fixture"
check "ssh config.d file is 600" test "$(mode "$home/.ssh/config.d/00-fixture")" = 600
check "ssh script names the sops file's hash" \
  grep -q "sha256: $(sha256sum "$src/secrets/ssh.sops.yaml" | cut -d' ' -f1)" "$tmp/script.sh"

# nvim deploy: a local repo stands in for GitHub, fake nvim and make record
# each bootstrap.
nv=$tmp/nv
mkdir -p "$nv/bin" "$nv/home/.config"
git init -q -b main "$nv/origin"
git -C "$nv/origin" commit -q --allow-empty -m one
git clone -q "$nv/origin" "$nv/home/.config/nvim"
printf '#!/bin/sh\n' >"$nv/bin/nvim"
printf '#!/bin/sh\necho x >>"%s"\n' "$nv/made" >"$nv/bin/make"
chmod +x "$nv/bin/nvim" "$nv/bin/make"
nvdeploy() {
  env -u XDG_CONFIG_HOME -u XDG_STATE_HOME HOME="$nv/home" PATH="$nv/bin:$PATH" \
    bash "$src/home/.chezmoiscripts/run_after_45-nvim.sh" 2>/dev/null
}
made() { if [[ -f "$nv/made" ]]; then wc -l <"$nv/made"; else echo 0; fi; }
nvdeploy
check "nvim: first apply bootstraps" test "$(made)" = 1
nvdeploy
check "nvim: unchanged HEAD does not bootstrap again" test "$(made)" = 1
git -C "$nv/origin" commit -q --allow-empty -m two
nvdeploy
check "nvim: new commit upstream is pulled and bootstrapped" test "$(made)" = 2
check "nvim: clone is at upstream HEAD" \
  test "$(git -C "$nv/home/.config/nvim" rev-parse HEAD)" = "$(git -C "$nv/origin" rev-parse HEAD)"
git -C "$nv/origin" commit -q --allow-empty -m three
echo local >"$nv/home/.config/nvim/dirty"
nvdeploy
check "nvim: clone with local changes is left alone" test "$(made)" = 2
check "nvim: and not pulled" \
  test "$(git -C "$nv/home/.config/nvim" rev-parse HEAD)" != "$(git -C "$nv/origin" rev-parse HEAD)"

# Age-key bootstrap on a fresh home: no key file yet, and a synthetic identity
# standing in for the YubiKey.
fresh=$tmp/fresh
mkdir -p "$fresh"
boot() {
  env -u SOPS_AGE_KEY_FILE HOME="$fresh" \
    DOTFILES_BOOTSTRAP_IDENTITY="$root/tests/fixtures/bootstrap-identity.txt" \
    "$src/scripts/age-key-bootstrap.sh" 2>/dev/null
}
boot
check "bootstrap wrote the age key" cmp -s "$fresh/.config/sops/age/keys.txt" "$root/tests/fixtures/age-key.txt"
check "bootstrap key is 600" test "$(mode "$fresh/.config/sops/age/keys.txt")" = 600
touch -d @0 "$fresh/.config/sops/age/keys.txt"
boot
check "bootstrap leaves an existing key alone" test "$(stat -c %Y "$fresh/.config/sops/age/keys.txt")" = 0
wrong=$tmp/wrong
mkdir -p "$wrong"
check "bootstrap with the wrong identity warns and goes on" \
  env -u SOPS_AGE_KEY_FILE HOME="$wrong" \
  DOTFILES_BOOTSTRAP_IDENTITY="$root/tests/fixtures/age-key.txt" \
  "$src/scripts/age-key-bootstrap.sh" 2>/dev/null
check "bootstrap with the wrong identity writes no key" test ! -e "$wrong/.config/sops/age/keys.txt"
chezmoi execute-template --source "$src" --config "$tmp/chezmoi.toml" \
  <"$src/home/.chezmoi.toml.tmpl" >"$tmp/rendered.toml"
check "config runs the bootstrap before reading the source" \
  grep -qF "command = \"$src/scripts/age-key-bootstrap.sh\"" "$tmp/rendered.toml"

# agents-home script: keyed on the clone's HEAD, so it re-runs after a pull.
# Only rendered here; running it would clone over the network.
agents_tmpl=$src/home/.chezmoiscripts/run_onchange_after_30-agents-home.sh.tmpl
render_for_home() {
  chezmoi execute-template --source "$src" --config "$tmp/chezmoi.toml" \
    --override-data "{\"chezmoi\":{\"homeDir\":\"$1\"}}" <"$agents_tmpl"
}
check "agents script on a home without agents-home" \
  grep -q '^# agents-home HEAD: not cloned$' <(render_for_home "$fresh")
mkdir -p "$fresh/.config/agents"
git -C "$fresh/.config/agents" init -q
git -C "$fresh/.config/agents" -c user.name=t -c user.email=t@example.invalid \
  commit -q --allow-empty -m init
check "agents script names the clone's HEAD" \
  grep -q "^# agents-home HEAD: $(git -C "$fresh/.config/agents" rev-parse HEAD)$" <(render_for_home "$fresh")

# dotsecrets on the home chezmoi rendered: no last-sync file, so the hash
# chezmoi recorded when it wrote the file is the base.
st_home() { DOTSECRETS_CHEZMOI_STATE=$tmp/state.boltdb ds "$home" status | awk '$3 == ".aws/credentials.d/10-work1" {print $2}'; }
check "dotsecrets: a file chezmoi wrote is in sync" test "$(st_home)" = in-sync
rm -rf "$home/state"
echo 'edited after apply' >>"$home/.aws/credentials.d/10-work1"
check "dotsecrets: an edit after a plain apply is local-newer" test "$(st_home)" = local-newer
check "dotsecrets: and it can be pushed" \
  env HOME="$home" XDG_STATE_HOME="$home/state" DOTSECRETS_CHEZMOI_STATE="$tmp/state.boltdb" "$src/bin/dotsecrets" push .aws/credentials.d/10-work1
ds "$seed" push --force .aws/credentials.d/10-work1 >/dev/null

# ready: what .chezmoiignore asks before rendering a Bitwarden file
ready() { env "$@" "$src/bin/dotsecrets" ready .aws/credentials.d/10-work1 2>/dev/null; }
check "dotsecrets: ready when unlocked" test "$(ready)" = yes
check "dotsecrets: not ready when locked and no terminal" \
  test "$(ready -u BW_SESSION_WORK1 XDG_RUNTIME_DIR="$tmp/empty")" = no
touch "$FAKE_BW_DIR/fixture-work.json.loggedout"
check "dotsecrets: not ready when logged out" test "$(ready)" = no
chezmoi execute-template --source "$src" --config "$tmp/chezmoi.toml" \
  <"$src/home/.chezmoiignore" >"$tmp/loggedout-ignore" 2>/dev/null
check "dotsecrets: a file it cannot reach is ignored, not emptied" grep -qx '\.aws/credentials\.d/10-work1' "$tmp/loggedout-ignore"
check "dotsecrets: a file built from pieces is ignored with a missing piece" grep -qx '\.aws/credentials' "$tmp/loggedout-ignore"
rm "$FAKE_BW_DIR/fixture-work.json.loggedout"

# dotsecrets: two machines (seed, other) share the fake vault.
st() { ds "$1" status | awk -v p="$2" '$3 == p {print $2}'; }
check "dotsecrets: binary file in sync after push" test "$(st "$seed" "$bin")" = in-sync
head -c 100 /dev/urandom >>"$seed/$bin"
check "dotsecrets: binary local edit shows local-newer" test "$(st "$seed" "$bin")" = local-newer
ds "$seed" push "$bin" >/dev/null
# shellcheck disable=SC2016 # jq program
check "dotsecrets: binary re-push keeps one attachment" \
  test "$(jq --arg n "$bin" '.items[] | select(.name == $n) | .attachments | length' "$FAKE_BW_DIR/personal.json")" = 1
check "dotsecrets: binary cat matches the pushed file" cmp -s <(ds "$seed" cat "$bin") "$seed/$bin"
jq --arg n "$bin" '.items |= map(if .name == $n then .attachments[0].content = ("dGFtcGVyZWQ=") else . end)' \
  "$FAKE_BW_DIR/personal.json" >"$tmp/tampered.json" && cp "$tmp/tampered.json" "$FAKE_BW_DIR/personal.json"
check "dotsecrets: binary cat refuses an attachment that fails its sha256" \
  bash -c '! "$@" >/dev/null 2>&1' _ env HOME="$seed" XDG_STATE_HOME="$seed/state" "$src/bin/dotsecrets" cat "$bin"
ds "$seed" push --force "$bin" >/dev/null
check "dotsecrets: push --force repairs a damaged binary attachment" cmp -s <(ds "$seed" cat "$bin") "$seed/$bin"
check "dotsecrets: in sync after push" test "$(st "$seed" .aws/credentials.d/10-work1)" = in-sync
echo 'region = x' >>"$seed/.aws/credentials.d/10-work1"
check "dotsecrets: local edit shows local-newer" test "$(st "$seed" .aws/credentials.d/10-work1)" = local-newer
ds "$seed" push .aws/credentials.d/10-work1 >/dev/null
check "dotsecrets: push brings it back in sync" test "$(st "$seed" .aws/credentials.d/10-work1)" = in-sync
other=$tmp/other
mkdir -p "$other/.aws/credentials.d"
cp "$seed/.aws/credentials.d/10-work1" "$other/.aws/credentials.d/10-work1"
ds "$other" push .aws/credentials.d/10-work1 >/dev/null
echo 'from other' >>"$other/.aws/credentials.d/10-work1"
ds "$other" push .aws/credentials.d/10-work1 >/dev/null
check "dotsecrets: change from another machine shows vault-newer" \
  test "$(st "$seed" .aws/credentials.d/10-work1)" = vault-newer
check "dotsecrets: push refuses to overwrite a newer vault" \
  bash -c '! "$@" 2>/dev/null' _ env HOME="$seed" XDG_STATE_HOME="$seed/state" "$src/bin/dotsecrets" push .aws/credentials.d/10-work1
echo 'local too' >>"$seed/.aws/credentials.d/10-work1"
check "dotsecrets: both changed shows CONFLICT" test "$(st "$seed" .aws/credentials.d/10-work1)" = CONFLICT
check "dotsecrets: cat prints the vault content" \
  cmp -s <(ds "$seed" cat .aws/credentials.d/10-work1) "$other/.aws/credentials.d/10-work1"
mkdir -p "$seed/.config/tok" "$seed/.config/bw/personal"
echo token >"$seed/.config/tok/en"
ds "$seed" adopt .config/tok/en personal >/dev/null
check "dotsecrets: adopt adds the path to the manifest" \
  test "$(yq -r '.bitwardenFiles[".config/tok/en"]' "$src/home/.chezmoidata/bitwarden.yaml")" = personal
check "dotsecrets: adopt stores it in the right account" \
  jq -e 'any(.items[]; .name == ".config/tok/en")' "$FAKE_BW_DIR/personal.json" >/dev/null
check "dotsecrets: unknown path is refused" bash -c '! "$@" 2>/dev/null' _ "$src/bin/dotsecrets" cat .nope
typo=$tmp/typo
check "dotsecrets: unknown account is refused" \
  bash -c '! "$@" 2>/dev/null' _ env HOME="$typo" "$src/bin/dotsecrets" bw persona status
check "dotsecrets: and no data dir is created for it" test ! -e "$typo/.config/bw/persona"
ds "$seed" push --force .aws/credentials.d/10-work1 >/dev/null
check "dotsecrets: push --force overrides the conflict" test "$(st "$seed" .aws/credentials.d/10-work1)" = in-sync
fresh2=$tmp/fresh2
mkdir -p "$fresh2/.aws/credentials.d"
echo 'unrelated' >"$fresh2/.aws/credentials.d/10-work1"
check "dotsecrets: differing file with no history is DIFFERENT" test "$(st "$fresh2" .aws/credentials.d/10-work1)" = DIFFERENT
printf '[imported]\nk = v\n' >"$tmp/import"
ds "$fresh2" push --force --from "$tmp/import" .aws/credentials.d/10-work1 >/dev/null
check "dotsecrets: push --from stores another file" cmp -s <(ds "$fresh2" cat .aws/credentials.d/10-work1) "$tmp/import"
check "dotsecrets: push --from records no sync base" test ! -e "$fresh2/state/dotsecrets/work1/.aws/credentials.d/10-work1.sha256"

# GPG keys: a throwaway key (no passphrase) in one keyring, pushed, then
# imported into an empty one with its revocation certificate.
g1=$tmp/gnupg1 g2=$tmp/gnupg2
mkdir -m 700 "$g1" "$g2"
GNUPGHOME=$g1 gpg --batch -q --passphrase '' --quick-gen-key 'fixture <fixture@example.invalid>' ed25519 sign 2>/dev/null
gfpr=$(GNUPGHOME=$g1 gpg --with-colons -K | awk -F: '/^fpr/ {print $10; exit}')
GNUPGHOME=$g1 ds "$seed" gpg-push signing "$gfpr" >/dev/null
check "gpg: push stores the key and its revocation certificate" \
  test "$(jq -r '.items[] | select(.name == "gpg/signing") | [.attachments[].fileName] | sort | join(",")' "$FAKE_BW_DIR/personal.json")" = revocation.rev,secret.asc
check "gpg: a second push without --force is refused" \
  bash -c '! "$@" 2>/dev/null' _ env GNUPGHOME="$g1" HOME="$seed" XDG_STATE_HOME="$seed/state" "$src/bin/dotsecrets" gpg-push signing "$gfpr"
# A stored passphrase survives a push that asks none (no terminal here).
save_pp() { jq '(.items[] | select(.name == "gpg/signing") | .fields) += [{name: "passphrase", value: "fixture-pass", type: 1}]' "$1" >"$1.new" && mv "$1.new" "$1"; }
save_pp "$FAKE_BW_DIR/personal.json"
GNUPGHOME=$g1 ds "$seed" gpg-push --force signing "$gfpr" >/dev/null
check "gpg: push --force keeps the stored passphrase" \
  test "$(jq -r '.items[] | select(.name == "gpg/signing") | .fields[] | select(.name == "passphrase") | "\(.value):\(.type)"' "$FAKE_BW_DIR/personal.json")" = fixture-pass:1
check "gpg: push --force replaces the attachments" \
  test "$(jq -r '.items[] | select(.name == "gpg/signing") | .attachments | length' "$FAKE_BW_DIR/personal.json")" = 2
GNUPGHOME=$g2 ds "$seed" gpg-import signing >/dev/null
check "gpg: import restores the secret key" bash -c 'GNUPGHOME=$1 gpg -K --with-colons "$2" | grep -q "^sec:"' _ "$g2" "$gfpr"
check "gpg: import restores the revocation certificate" test -s "$g2/openpgp-revocs.d/$gfpr.rev"
check "gpg: a label not in the manifest is refused" \
  bash -c '! "$@" 2>/dev/null' _ env GNUPGHOME="$g2" HOME="$seed" "$src/bin/dotsecrets" gpg-import nosuch
GNUPGHOME=$g1 gpgconf --kill gpg-agent 2>/dev/null || true
GNUPGHOME=$g2 gpgconf --kill gpg-agent 2>/dev/null || true
head -c 8000 /dev/zero | tr '\0' a >"$seed/.config/tok/en"
check "dotsecrets: text files over the note limit are refused" \
  bash -c '! "$@" 2>/dev/null' _ env HOME="$seed" XDG_STATE_HOME="$seed/state" "$src/bin/dotsecrets" push .config/tok/en
printf '\xff\xfe' >"$seed/.config/tok/en"
ds "$seed" push --force .config/tok/en >/dev/null
check "dotsecrets: a non-UTF-8 file goes into an attachment, byte for byte" \
  cmp -s <(ds "$seed" cat .config/tok/en) "$seed/.config/tok/en"
echo text-again >"$seed/.config/tok/en"
ds "$seed" push --force .config/tok/en >/dev/null
check "dotsecrets: text pushed over a binary item drops its attachment and hash" \
  test "$(jq '.items[] | select(.name == ".config/tok/en") | (.notes == "text-again\n") and ((.attachments // []) | length == 0) and ([.fields // [] | .[] | select(.name == "sha256")] | length == 0)' \
    "$FAKE_BW_DIR/personal.json")" = true

# Plasma shortcuts: key names become the Qt codes kglobalaccel holds (read
# from a live session); every key in the table parses and none appears twice.
chezmoi execute-template --source "$src" --config "$tmp/chezmoi.toml" \
  <"$src/home/dot_local/bin/executable_plasma-shortcuts.tmpl" >"$tmp/plasma-shortcuts"
eval "$(sed -n '/^keyint() {/,/^}/p' "$tmp/plasma-shortcuts")"
check "plasma keyint: Meta+Left" test "$(keyint Meta+Left)" = 285212690
check "plasma keyint: Ctrl+Alt+1" test "$(keyint Ctrl+Alt+1)" = 201326641
check "plasma keyint: Meta+PgUp" test "$(keyint Meta+PgUp)" = 285212694
check "plasma keyint: Meta+Alt+K" test "$(keyint Meta+Alt+K)" = 402653259
check "plasma keyint: Meta+F1" test "$(keyint Meta+F1)" = 285212720
yq -r '.plasmaShortcuts[].keys[]' "$src/home/.chezmoidata/plasma-shortcuts.yaml" >"$tmp/plasma-keys"
check "plasma table: every key parses" bash -c \
  'eval "$(sed -n "/^keyint() {/,/^}/p" "$1")"; while read -r k; do keyint "$k" >/dev/null || exit 1; done <"$2"' \
  _ "$tmp/plasma-shortcuts" "$tmp/plasma-keys"
check "plasma table: no key twice" test -z "$(sort "$tmp/plasma-keys" | uniq -d)"

# Hosts: every host in .chezmoidata/hosts.yaml, and one not listed, renders
# cleanly; the sway files follow the sway role; and every shell script, as
# rendered for that host, passes shellcheck.
# Two sparse entries prove a host may leave out any key, or every key.
printf '  bare:\n  empty: {}\n' >>"$src/home/.chezmoidata/hosts.yaml"
for h in $(yq -r '.hosts | keys | .[]' "$src/home/.chezmoidata/hosts.yaml") unlisted; do
  hh=$tmp/host-$h data="{\"chezmoi\":{\"hostname\":\"$h\"}}"
  mkdir -p "$hh"
  if ! chezmoi apply \
    --source "$src" --destination "$hh" \
    --config "$tmp/chezmoi.toml" --cache "$tmp/cache" \
    --persistent-state "$tmp/state-$h.boltdb" --override-data "$data" \
    --exclude externals,scripts --no-tty --force 2>"$tmp/err"; then
    fail "$h: renders"
    sed 's/^/      /' "$tmp/err" >&2
    continue
  fi
  ok "$h: renders"
  want=$(H=$h yq -r '(.hosts[strenv(H)].roles // []) | contains(["sway"])' "$src/home/.chezmoidata/hosts.yaml")
  [[ -e "$hh/.config/sway/config" ]] && have=true || have=false
  check "$h: sway config only with the sway role" test "$have" = "$want"
  check "$h: mise lock links to the repository's lock" \
    test "$(readlink "$hh/.config/mise/mise.lock")" = "$src/locks/mise-global.lock"
  want=$(H=$h yq -r '.hosts[strenv(H)].displayScale // {} | to_entries | map("output.\(.key).scale.\(.value)") | join(" ")' "$src/home/.chezmoidata/hosts.yaml")
  # A stub plasma-apply-colorscheme renders the script on a host without Plasma (CI).
  mkdir -p "$tmp/stub-plasma" && printf '#!/bin/sh\n' >"$tmp/stub-plasma/plasma-apply-colorscheme"
  chmod +x "$tmp/stub-plasma/plasma-apply-colorscheme"
  have=$(PATH="$tmp/stub-plasma:$PATH" chezmoi execute-template --source "$src" --config "$tmp/chezmoi.toml" --override-data "$data" \
    <"$src/home/.chezmoiscripts/run_onchange_after_52-plasma-look.sh.tmpl" | grep -o 'output\.[^ ]*\.scale\.[0-9.]*' | paste -sd' ' || true)
  check "$h: display scale from hosts.yaml" test "$have" = "$want"
  : >"$tmp/sc-fail"
  for f in "$src"/home/.chezmoiscripts/*.sh.tmpl; do
    chezmoi execute-template --source "$src" --config "$tmp/chezmoi.toml" \
      --override-data "$data" <"$f" >"$tmp/rendered.sh"
    # Only whitespace: the script does not run on this host (chezmoi skips it).
    [[ -n "$(tr -d "[:space:]" <"$tmp/rendered.sh")" ]] || continue
    shellcheck "$tmp/rendered.sh" >&2 || echo "$f" >>"$tmp/sc-fail"
  done
  for f in "$hh"/.local/bin/*; do
    shellcheck "$f" >&2 || echo "$f" >>"$tmp/sc-fail"
  done
  check "$h: rendered shell scripts pass shellcheck" test ! -s "$tmp/sc-fail"
done

if ((fails)); then
  echo "$fails check(s) failed" >&2
  exit 1
fi
echo "all checks passed"
