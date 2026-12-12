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

# Once all inventories are complete, prune only the stale folders in both homes.
mkdir -p "$HOME/gh_example-org/stale" "$HOME/gh_example-org/archived"
command -p rm -f "$PULL_LOG"
INCLUDE_ORG=1 bash "$root/gh-sync.sh" --remove-inexistent > "$tmp/output" 2>&1
printf '%s\n' "$HOME/gh_example-org/stale/" "$HOME/gh_personal/stale/" > "$tmp/expected-prune"
diff -u "$tmp/expected-prune" "$PRUNE_LOG"

[[ -e "$PULL_LOG" ]]
