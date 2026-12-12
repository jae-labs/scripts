#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'command -p rm -rf "$tmp"' EXIT
export HOME="$tmp/home"
export PRUNE_LOG="$tmp/prune.log"
export PULL_LOG="$tmp/pull.log"
export GH_CALL_LOG="$tmp/gh-calls.log"
mkdir -p "$HOME/gh_personal/archived" "$HOME/gh_personal/stale" "$tmp/bin"
export PATH="$tmp/bin:$PATH"

cat > "$tmp/bin/gh" <<'STUB'
#!/usr/bin/env bash
touch "$GH_CALL_LOG"
if [[ "$*" == *user/orgs* ]]; then
  if [[ "${INCLUDE_ORG:-0}" == 1 ]]; then
    printf 'example-org\n'
  fi
  exit 0
fi
printf 'git@github.com:example/archived.git\ttrue\n'
if [[ "${FAIL_CLONE:-0}" == 1 ]]; then
  printf 'git@github.com:example/%s.git\tfalse\n' broken existing occupied malformed linked healthy
fi
if [[ "${FAIL_LIST:-0}" == 1 || ( "${FAIL_PERSONAL:-0}" == 1 && "$*" == *user/repos* ) ]]; then
  exit 1
fi
STUB
cat > "$tmp/bin/git" <<'STUB'
#!/usr/bin/env bash
if [[ "${FAIL_CLONE:-0}" == 1 ]]; then
  if [[ "$1" == -C && "$3" == rev-parse ]]; then
    [[ "$2" == existing ]] || exit 1
    printf '%s\n' "$PWD/$2"
    exit 0
  fi
  if [[ "$1" == clone ]]; then
    printf '%s\n' "$3" >> "$CLONE_LOG"
    case "$3" in
      broken|occupied|malformed)
        echo 'fixture: clone could not finish' >&2
        exit 1
        ;;
    esac
  fi
fi
exit 0
STUB
cat > "$tmp/bin/parallel" <<'STUB'
#!/usr/bin/env bash
touch "$PULL_LOG"
STUB
cat > "$tmp/bin/rm" <<'STUB'
#!/usr/bin/env bash
[[ "$1" == -rf ]] || exit 2
shift
[[ "${1:-}" != -- ]] || shift
printf '%s\n' "$@" >> "$PRUNE_LOG"
STUB
chmod +x "$tmp/bin/"*

# Reject unrecognized arguments before talking to GitHub or applying valid flags.
status=0
bash "$root/gh-sync.sh" --remove-inexistent --remove-inexistant \
  > "$tmp/output" 2> "$tmp/error" || status=$?
if [[ "$status" -ne 2 ]]; then
  echo "Expected unknown option to exit 2, got $status" >&2
  exit 1
fi
grep -F 'Unknown option: --remove-inexistant' "$tmp/error"
[[ ! -e "$GH_CALL_LOG" && ! -e "$PRUNE_LOG" && ! -e "$PULL_LOG" ]]

# Help remains a local operation.
bash "$root/gh-sync.sh" --help > "$tmp/output"
grep -F 'Usage:' "$tmp/output"
[[ ! -e "$GH_CALL_LOG" ]]

# A partially returned inventory must not authorize any deletions.
if FAIL_LIST=1 bash "$root/gh-sync.sh" --remove-inexistent > "$tmp/output" 2>&1; then
  echo 'Expected failed inventory to exit nonzero' >&2
  exit 1
fi
[[ ! -e "$PRUNE_LOG" ]]

# Archive filtering affects cloning, not remote existence.
bash "$root/gh-sync.sh" --remove-inexistent > "$tmp/output" 2>&1
printf '%s\n' "$HOME/gh_personal/stale/" > "$tmp/expected-prune"
diff -u "$tmp/expected-prune" "$PRUNE_LOG"

# Dry-run leaves absent repositories intact and reports them.
: > "$PRUNE_LOG"
bash "$root/gh-sync.sh" > "$tmp/output" 2>&1
[[ ! -s "$PRUNE_LOG" ]]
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

# A later account failure must not prune even an earlier, complete inventory.
mkdir -p "$HOME/gh_example-org/stale" "$HOME/gh_example-org/archived"
if INCLUDE_ORG=1 FAIL_PERSONAL=1 bash "$root/gh-sync.sh" --remove-inexistent > "$tmp/output" 2>&1; then
  echo 'Expected a later inventory failure to exit nonzero' >&2
  exit 1
fi
grep -F 'Unable to retrieve complete repository inventory: https://api.github.com/user/repos' "$tmp/output"
if [[ -s "$PRUNE_LOG" ]]; then
  echo 'Unexpected prune before all inventory requests succeeded' >&2
  exit 1
fi

# Once all inventories are complete, prune only the stale folders in both homes.
command -p rm -f "$PULL_LOG"
INCLUDE_ORG=1 bash "$root/gh-sync.sh" --remove-inexistent > "$tmp/output" 2>&1
printf '%s\n' "$HOME/gh_example-org/stale/" "$HOME/gh_personal/stale/" > "$tmp/expected-prune"
diff -u "$tmp/expected-prune" "$PRUNE_LOG"

[[ -e "$PULL_LOG" ]]

# Clone failures must be visible to callers without abandoning later clone attempts.
export CLONE_LOG="$tmp/clone.log"
command -p rm -f "$PULL_LOG"
: > "$PRUNE_LOG"
mkdir -p "$HOME/gh_personal/"{existing/.git,occupied,malformed/.git,linked}
printf 'leave existing content alone\n' > "$HOME/gh_personal/occupied/keep"
ln -s ../existing/.git "$HOME/gh_personal/linked/.git"
if FAIL_CLONE=1 bash "$root/gh-sync.sh" --remove-inexistent > "$tmp/output" 2>&1; then
  echo 'Expected a clone failure to exit nonzero' >&2
  exit 1
fi
grep -F 'fixture: clone could not finish' "$tmp/output"
grep -F 'Unable to clone repository: git@github.com:example/broken.git' "$tmp/output"
grep -F 'Unable to clone repository: git@github.com:example/occupied.git' "$tmp/output"
grep -F 'Unable to clone repository: git@github.com:example/malformed.git' "$tmp/output"
grep -F 'Unable to use symlinked repository destination: linked' "$tmp/output"
grep -F 'Skipping cleanup and pulls because repository setup failed.' "$tmp/output"
printf 'broken\noccupied\nmalformed\nhealthy\n' > "$tmp/expected-clones"
diff -u "$tmp/expected-clones" "$CLONE_LOG"
grep -Fx 'leave existing content alone' "$HOME/gh_personal/occupied/keep"
[[ ! -s "$PRUNE_LOG" ]]
[[ ! -e "$PULL_LOG" ]]
