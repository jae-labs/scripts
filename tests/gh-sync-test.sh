#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"
mkdir -p "$HOME/gh_personal/archived" "$HOME/gh_personal/stale" "$tmp/bin"
export PATH="$tmp/bin:$PATH"

cat > "$tmp/bin/gh" <<'STUB'
#!/usr/bin/env bash
if [[ "$*" == *user/orgs* ]]; then
  exit 0
fi
printf 'git@github.com:example/archived.git\ttrue\n'
if [[ "${FAIL_LIST:-0}" == 1 ]]; then
  exit 1
fi
STUB
cat > "$tmp/bin/git" <<'STUB'
#!/usr/bin/env bash
exit 0
STUB
cp "$tmp/bin/git" "$tmp/bin/parallel"
chmod +x "$tmp/bin/"*

# A partially returned inventory must not authorize any deletions.
if FAIL_LIST=1 bash "$root/gh-sync.sh" --remove-inexistent > "$tmp/output" 2>&1; then
  echo 'Expected failed inventory to exit nonzero' >&2
  exit 1
fi
[[ -d "$HOME/gh_personal/archived" && -d "$HOME/gh_personal/stale" ]]

# Archive filtering affects cloning, not remote existence.
bash "$root/gh-sync.sh" --remove-inexistent > "$tmp/output" 2>&1
[[ -d "$HOME/gh_personal/archived" && ! -d "$HOME/gh_personal/stale" ]]

# Dry-run leaves absent repositories intact and reports them.
mkdir "$HOME/gh_personal/stale"
bash "$root/gh-sync.sh" > "$tmp/output" 2>&1
[[ -d "$HOME/gh_personal/stale" ]]
grep -F '[dry-run] Would remove local folder not found on remote:' "$tmp/output"

# A blocked destination must not clone into the directory the user launched from.
blocked_home="$tmp/blocked-home"
launch_dir="$tmp/launch"
mkdir -p "$blocked_home" "$launch_dir"
printf 'keep this file\n' > "$blocked_home/gh_personal"
status=0
(cd "$launch_dir" && HOME="$blocked_home" bash "$root/gh-sync.sh" --include-archived) > "$tmp/output" 2>&1 || status=$?
if [[ -e "$launch_dir/archived" ]]; then
  echo 'Sync created a repository directory outside its destination' >&2
  exit 1
fi
[[ "$status" -ne 0 ]]
grep -F "Unable to prepare repository directory: $blocked_home/gh_personal" "$tmp/output"
grep -Fx 'keep this file' "$blocked_home/gh_personal"
