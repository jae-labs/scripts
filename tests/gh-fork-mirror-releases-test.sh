#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'command -p rm -rf "$tmp"' EXIT
export HOME="$tmp/home" COMMAND_LOG="$tmp/commands.log"
mkdir -p "$HOME" "$tmp/bin"

cat > "$tmp/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "${0##*/}" >> "$COMMAND_LOG"
exit 99
STUB
cp "$tmp/bin/gh" "$tmp/bin/git"
chmod +x "$tmp/bin/"*

run_mirror() {
  status=0
  (cd "$tmp" && PATH="$tmp/bin:$PATH" bash "$root/gh-fork-mirror-releases.sh" "$@") \
    > "$tmp/output" 2> "$tmp/error" || status=$?
  [[ ! -e "$COMMAND_LOG" ]]
}

usage='Usage: gh-fork-mirror-releases.sh [--help]'
for flag in -h --help; do
  run_mirror "$flag"
  [[ "$status" -eq 0 && ! -s "$tmp/error" ]]
  grep -Fx "$usage" "$tmp/output"
done

run_mirror --unknown
[[ "$status" -eq 1 && ! -s "$tmp/output" ]]
grep -Fx 'Unexpected arguments: --unknown' "$tmp/error"
grep -Fx "$usage" "$tmp/error"

run_mirror --help extra
[[ "$status" -eq 1 && ! -s "$tmp/output" ]]
grep -Fx 'Unexpected arguments: --help extra' "$tmp/error"
grep -Fx "$usage" "$tmp/error"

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
    # A failed listing can still return partial results.
    printf '%s\n' 'v1.0.0'
    [[ "$LIST_MODE" == complete ]]
    ;;
  'release view v1.0.0 -R fixture/fork')
    printf '%s\n' 'existing' >> "$COMMAND_LOG"
    ;;
  'release edit v1.0.0 -R fixture/fork --latest')
    printf '%s\n' 'edit' >> "$COMMAND_LOG"
    if [[ "$EDIT_MODE" == refused ]]; then
      printf '%s\n' 'fixture: update latest refused' >&2
      exit 74
    fi
    ;;
  *)
    printf 'unexpected gh: %s\n' "$*" >> "$COMMAND_LOG"
    exit 99
    ;;
esac
STUB
cat > "$tmp/bin/mkdir" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "${0##*/}" >> "$COMMAND_LOG"
STUB
cp "$tmp/bin/mkdir" "$tmp/bin/rm"
chmod +x "$tmp/bin/"*

run_inventory() {
  : > "$COMMAND_LOG"
  status=0
  (cd "$tmp" && LIST_MODE="$1" EDIT_MODE="${2:-success}" PATH="$tmp/bin:$PATH" bash "$root/gh-fork-mirror-releases.sh") \
    > "$tmp/output" 2> "$tmp/error" || status=$?
}

run_inventory partial
[[ "$status" -eq 1 ]]
grep -Fx 'Unable to list releases from fixture/upstream. No releases were changed.' "$tmp/error"
! grep -Fq 'Done!' "$tmp/output"
printf '%s\n' list > "$tmp/expected"
diff -u "$tmp/expected" "$COMMAND_LOG"

run_inventory complete
[[ "$status" -eq 0 && ! -s "$tmp/error" ]]
grep -Fx "Done! All releases mirrored and 'latest' is set correctly." "$tmp/output"
printf '%s\n' list mkdir existing edit rm > "$tmp/expected"
diff -u "$tmp/expected" "$COMMAND_LOG"

# A refused edit must still clean up, not retry and not claim success.
run_inventory complete refused
if [[ "$status" -ne 74 ]]; then
  printf 'Failed latest edit returned status %s, expected 74.\n' "$status" >&2
  cat "$tmp/output" >&2
  exit 1
fi
grep -Fx 'fixture: update latest refused' "$tmp/error"
grep -Fx 'Unable to set the latest release to v1.0.0 on fixture/fork.' "$tmp/error"
! grep -Fq 'Done!' "$tmp/output"
diff -u "$tmp/expected" "$COMMAND_LOG"
