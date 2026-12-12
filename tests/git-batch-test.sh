#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'command -p rm -rf "$tmp"' EXIT
export HOME="$tmp/home" BATCH_REPO="$tmp/repo with spaces" GIT_LOG="$tmp/git.log" FORBIDDEN_LOG="$tmp/forbidden.log"
mkdir -p "$HOME" "$BATCH_REPO/.git" "$tmp/bin"
cp "$root/git-batch.sh" "$tmp/git-batch.sh"
printf 'synthetic input\n' > "$tmp/input with spaces.txt"
jq -n --arg repo "$BATCH_REPO" --arg source "$tmp/input with spaces.txt" '{
  folders: [$repo], mkdir_path: "", copy_sources: [$source], copy_dest: ".",
  branch_name: "test-branch", commit_msg: "fixture", pr_title: "fixture",
  pr_body: "fixture", processed_repos: []
}' > "$tmp/state.json"
cp "$tmp/state.json" "$tmp/original-state.json"

cat > "$tmp/bin/git" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$GIT_LOG"
case "$*" in
  "-C $BATCH_REPO status --porcelain")
    case "$STATUS_MODE" in
      unreadable) printf '%s\n' 'Synthetic status read error' >&2; exit 72 ;;
      dirty) printf '%s\n' ' M work.txt' ;;
      clean) ;;
    esac
    ;;
  "-C $BATCH_REPO symbolic-ref refs/remotes/origin/HEAD"|"symbolic-ref refs/remotes/origin/HEAD")
    printf '%s\n' 'refs/remotes/origin/main'
    ;;
  "-C $BATCH_REPO log --oneline origin/main..HEAD") ;;
  "checkout main") exit 73 ;;
  *) exit 99 ;;
esac
STUB
cat > "$tmp/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' gh >> "$FORBIDDEN_LOG"
exit 99
STUB
cat > "$tmp/bin/cp" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' cp >> "$FORBIDDEN_LOG"
exit 99
STUB
chmod +x "$tmp/bin/"*

run_batch() {
  local mode="$1" workflow="$2"
  local -a args=()
  if [[ "$workflow" == resume ]]; then
    args+=(state.json)
  fi
  : > "$GIT_LOG"
  status=0
  (cd "$tmp" && PATH="$tmp/bin:$PATH" STATUS_MODE="$mode" bash git-batch.sh "${args[@]}") \
    < "$tmp/targets" > "$tmp/output" 2> "$tmp/error" || status=$?
}

printf '%s\n' "$BATCH_REPO" > "$tmp/targets"
printf '%s\n' "-C $BATCH_REPO status --porcelain" > "$tmp/expected-git"
for workflow in new resume; do
  run_batch unreadable "$workflow"
  diff -u "$tmp/expected-git" "$GIT_LOG"
  grep -Fx "Unable to inspect Git status for $BATCH_REPO." "$tmp/error"
  grep -Fx 'Synthetic status read error' "$tmp/error"
  [[ "$status" -eq 1 ]]
  cmp "$tmp/original-state.json" "$tmp/state.json"

  run_batch dirty "$workflow"
  [[ "$status" -eq 1 && ! -s "$tmp/error" ]]
  diff -u "$tmp/expected-git" "$GIT_LOG"
  cmp "$tmp/original-state.json" "$tmp/state.json"
done

# Write compact JSON first so byte-for-byte equality with the original
# confirms that save_state actually ran before the stub stops at checkout.
jq -c . "$tmp/original-state.json" > "$tmp/state.json"
if cmp -s "$tmp/original-state.json" "$tmp/state.json"; then
  echo 'Expected compact fixture and rewritten state to differ' >&2
  exit 1
fi
run_batch clean resume
[[ "$status" -eq 73 && ! -s "$tmp/error" ]]
grep -Fx "Checking out main..." "$tmp/output"
printf '%s\n' "-C $BATCH_REPO status --porcelain" \
  "-C $BATCH_REPO symbolic-ref refs/remotes/origin/HEAD" \
  "-C $BATCH_REPO log --oneline origin/main..HEAD" \
  "symbolic-ref refs/remotes/origin/HEAD" "checkout main" > "$tmp/expected-clean"
diff -u "$tmp/expected-clean" "$GIT_LOG"
cmp "$tmp/original-state.json" "$tmp/state.json"
jq -e --arg source "$tmp/input with spaces.txt" \
  '.copy_sources == [$source] and .processed_repos == []' "$tmp/state.json" > /dev/null

# A completed name sharing a prefix with a pending name must not hide that pending target.
pending="$tmp/unfinished"
jq --arg pending "$pending" '.folders = [$pending] | .processed_repos = [($pending + " completed")]' \
  "$tmp/original-state.json" > "$tmp/state.json"
cp "$tmp/state.json" "$tmp/pending-state.json"
run_batch clean resume
[[ "$status" -eq 1 && ! -s "$GIT_LOG" ]]
grep -Fx "$pending" "$tmp/output"
cmp "$tmp/pending-state.json" "$tmp/state.json"

# An exact previously completed path (including spaces) still exits without starting work.
jq '.processed_repos = .folders' "$tmp/original-state.json" > "$tmp/state.json"
run_batch clean resume
[[ "$status" -eq 0 && ! -s "$GIT_LOG" ]]
grep -Fx 'All target folders have already been processed.' "$tmp/output"
[[ ! -e "$FORBIDDEN_LOG" ]]

# Argument errors and help must not read or replace an existing state file.
printf '%s\n' 'existing batch state must be preserved' > "$tmp/git-batch-state.json"
cp "$tmp/git-batch-state.json" "$tmp/expected-default-state"
cat > "$tmp/bin/jq" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' jq >> "$FORBIDDEN_LOG"
exit 99
STUB
chmod +x "$tmp/bin/jq"
run_cli() {
  : > "$GIT_LOG"
  status=0
  (cd "$tmp" && PATH="$tmp/bin:$PATH" bash git-batch.sh "$@") \
    < /dev/null > "$tmp/output" 2> "$tmp/error" || status=$?
  [[ ! -s "$GIT_LOG" && ! -e "$FORBIDDEN_LOG" ]]
  cmp "$tmp/expected-default-state" "$tmp/git-batch-state.json"
}
for flag in -h --help; do
  run_cli "$flag"
  [[ "$status" -eq 0 && ! -s "$tmp/error" ]]
  grep -Fx 'Usage: git-batch.sh [state_file]' "$tmp/output"
done

run_cli state.json extra
[[ "$status" -eq 2 && ! -s "$tmp/output" ]]
grep -Fx 'Expected at most one state file.' "$tmp/error"
grep -Fx 'Usage: git-batch.sh [state_file]' "$tmp/error"
