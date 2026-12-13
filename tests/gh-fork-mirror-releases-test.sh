#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'command -p rm -rf "$tmp"' EXIT
export HOME="$tmp/home" COMMAND_LOG="$tmp/commands.log"
mkdir -p "$HOME" "$tmp/bin"

# Simulate ONLY Git/GitHub responses. Neither success nor failure invokes real tools.
cat > "$tmp/bin/git" <<'STUB'
#!/usr/bin/env bash
[[ "$*" == "remote get-url origin" ]] || exit 99
printf '%s\n' 'https://github.com/fixture/fork'
STUB
cat > "$tmp/bin/gh" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  'repo set-default https://github.com/fixture/fork')
    ;;
  'repo view --json nameWithOwner -q .nameWithOwner')
    printf '%s\n' 'fixture/fork'
    ;;
  'repo view https://github.com/fixture/fork --json parent -q '*)
    printf '%s\n' 'fixture/upstream'
    ;;
  'release view -R fixture/upstream --json tagName -q .tagName')
    printf '%s\n' 'v1.0.0'
    ;;
  'release list -R fixture/upstream --limit 1000 --json tagName --jq .[].tagName')
    printf '%s\n' 'list' >> "$COMMAND_LOG"
    printf '%s\n' 'v1.0.0'
    ;;
  'release view v1.0.0 -R fixture/fork')
    printf '%s\n' 'existing' >> "$COMMAND_LOG"
    ;;
  'release edit v1.0.0 -R fixture/fork --latest')
    printf '%s\n' 'edit' >> "$COMMAND_LOG"
    ;;
  *)
    printf 'unexpected gh: %s\n' "$*" >> "$COMMAND_LOG"
    exit 99
    ;;
esac
STUB
cat > "$tmp/bin/mkdir" <<'STUB'
#!/usr/bin/env bash
{
  printf '%s' "${0##*/}"
  printf ' <%s>' "$@"
  printf '\n'
} >> "$COMMAND_LOG"
STUB
cp "$tmp/bin/mkdir" "$tmp/bin/rm"
chmod +x "$tmp/bin/"*

run_inventory() {
  : > "$COMMAND_LOG"
  status=0
  (cd "$tmp" && PATH="$tmp/bin:$PATH" bash "$root/gh-fork-mirror-releases.sh") \
    > "$tmp/output" 2> "$tmp/error" || status=$?
}

run_inventory
[[ "$status" -eq 0 && ! -s "$tmp/error" ]]
grep -Fx "Done! All releases mirrored and 'latest' is set correctly." "$tmp/output"
cat > "$tmp/expected" <<'EXPECTED'
list
mkdir <-p> <temp_mirror_assets>
existing
edit
rm <-rf> <temp_mirror_assets> <release_meta.json> <release_notes.txt>
EXPECTED
diff -u "$tmp/expected" "$COMMAND_LOG"

# Two missing releases, with distinct metadata and only one downloaded asset.
command -p rm -f "$tmp/bin/mkdir" "$tmp/bin/rm"
cat > "$tmp/bin/gh" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
case "$*" in
  'repo set-default https://github.com/fixture/fork') ;;
  'repo view --json nameWithOwner -q .nameWithOwner') printf '%s\n' fixture/fork ;;
  'repo view https://github.com/fixture/fork --json parent -q '*) printf '%s\n' fixture/upstream ;;
  'release view -R fixture/upstream --json tagName -q .tagName') printf '%s\n' v1.0.0 ;;
  'release list -R fixture/upstream --limit 1000 --json tagName --jq .[].tagName') printf '%s\n' v1.0.0 v2.0.0-beta ;;
  'release view v1.0.0 -R fixture/fork'|'release view v2.0.0-beta -R fixture/fork') exit 1 ;;
  'release view v1.0.0 -R fixture/upstream --json name,body,isPrerelease') printf '%s\n' '{"name":"Stable title","body":"Stable notes","isPrerelease":false}' ;;
  'release view v2.0.0-beta -R fixture/upstream --json name,body,isPrerelease') printf '%s\n' '{"name":"Beta title","body":"Beta notes","isPrerelease":true}' ;;
  'release download v1.0.0 -R fixture/upstream -D temp_mirror_assets') printf fixture > temp_mirror_assets/asset.bin ;;
  'release download v2.0.0-beta -R fixture/upstream -D temp_mirror_assets') ;;
  'release create '*)
    printf 'create' >> "$COMMAND_LOG"
    printf ' <%s>' "$@" >> "$COMMAND_LOG"
    printf '\nnotes: ' >> "$COMMAND_LOG"
    cat release_notes.txt >> "$COMMAND_LOG"
    ;;
  'release edit v1.0.0 -R fixture/fork --latest') printf '%s\n' edit-stable >> "$COMMAND_LOG" ;;
  *) printf 'unexpected gh: %s\n' "$*" >&2; exit 99 ;;
esac
STUB
: > "$COMMAND_LOG"
(cd "$tmp" && PATH="$tmp/bin:$PATH" bash "$root/gh-fork-mirror-releases.sh") > "$tmp/output" 2> "$tmp/error"
[[ ! -s "$tmp/error" ]]
cat > "$tmp/expected" <<'EXPECTED'
create <release> <create> <v1.0.0> <temp_mirror_assets/asset.bin> <-R> <fixture/fork> <--title> <Stable title> <--notes-file> <release_notes.txt> <--latest=false>
notes: Stable notes
create <release> <create> <v2.0.0-beta> <-R> <fixture/fork> <--title> <Beta title> <--notes-file> <release_notes.txt> <--latest=false> <--prerelease>
notes: Beta notes
edit-stable
EXPECTED
diff -u "$tmp/expected" "$COMMAND_LOG"
