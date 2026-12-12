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
