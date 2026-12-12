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
  "-C $BATCH_REPO log --oneline origin/main..HEAD")
    case "${LOG_MODE:-empty}" in
      unreadable) printf '%s\n' 'Synthetic commit log read error' >&2; exit 72 ;;
      commits) printf '%s\n' 'abcdef1 local commit' ;;
      empty) ;;
    esac
    ;;
  "checkout main") [[ -n ${CREATE_MODE:-} ]] || exit 73 ;;
  "pull"|"checkout test-branch"|"add ."|"commit --allow-empty -m fixture"|"push origin test-branch")
    [[ -n ${CREATE_MODE:-} ]] || exit 99
    ;;
  *) exit 99 ;;
esac
STUB
cat > "$tmp/bin/gh" <<'STUB'
#!/usr/bin/env bash
if [[ "$*" == "pr create --title fixture --body fixture --base main --head test-branch" ]]; then
  case "${CREATE_MODE:-}" in
    success) printf '%s\n' "$FIXTURE_PR_URL"; exit 0 ;;
    empty) exit 0 ;;
    failed) printf '%s\n' "$FIXTURE_PR_URL"; exit 74 ;;
  esac
fi
printf '%s\n' "gh $*" >> "$FORBIDDEN_LOG"
exit 99
STUB
cat > "$tmp/bin/cp" <<'STUB'
#!/usr/bin/env bash
if [[ -n ${CREATE_MODE:-} && $# -eq 3 && $1 == -R && $2 == "${HOME%/home}/input with spaces.txt" && $3 == . ]]; then
  exit 0
fi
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
  (cd "$tmp" && PATH="$tmp/bin:$PATH" STATUS_MODE="$mode" LOG_MODE="${3:-empty}" bash git-batch.sh "${args[@]}") \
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

# Neither an unreadable history nor detected local commits may start the batch
# or replace a preexisting state file (compare bytes, not just JSON values).
printf '%s\n' 'Existing default state' > "$tmp/git-batch-state.json"
cp "$tmp/git-batch-state.json" "$tmp/preflight-default-state"
jq -c . "$tmp/original-state.json" > "$tmp/state.json"
cp "$tmp/state.json" "$tmp/preflight-resume-state"
printf '%s\n' "-C $BATCH_REPO status --porcelain" \
  "-C $BATCH_REPO symbolic-ref refs/remotes/origin/HEAD" \
  "-C $BATCH_REPO log --oneline origin/main..HEAD" > "$tmp/expected-preflight"
for workflow in new resume; do
  for log_mode in unreadable commits; do
    run_batch clean "$workflow" "$log_mode"
    [[ "$status" -eq 1 && ! -e "$FORBIDDEN_LOG" ]]
    diff -u "$tmp/expected-preflight" "$GIT_LOG"
    cmp "$tmp/preflight-default-state" "$tmp/git-batch-state.json"
    cmp "$tmp/preflight-resume-state" "$tmp/state.json"
    if [[ "$log_mode" == unreadable ]]; then
      grep -Fx "Unable to check for unpushed commits in $BATCH_REPO." "$tmp/error"
      grep -Fx 'Synthetic commit log read error' "$tmp/error"
    else
      [[ ! -s "$tmp/error" ]]
    fi
  done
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

# Creating a PR must not depend on looking it up immediately afterward.
export FIXTURE_PR_URL=https://example.invalid/fixture/repo/pull/42
cp "$tmp/original-state.json" "$tmp/state.json"
CREATE_MODE=success run_batch clean resume
if [[ "$status" -ne 0 ]]; then
  printf 'Batch exited %s after successful creation\n' "$status" >&2
  if [[ -f "$FORBIDDEN_LOG" ]]; then
    cat "$FORBIDDEN_LOG" >&2
  fi
  exit 1
fi
[[ ! -s "$tmp/error" && ! -e "$FORBIDDEN_LOG" && ! -e "$BATCH_REPO/state.json" ]]
printf 'Created PRs:\nPR Title: fixture\n%s\n\nAll done.\n' "$FIXTURE_PR_URL" > "$tmp/expected-summary"
tail -n 5 "$tmp/output" > "$tmp/actual-summary"
diff -u "$tmp/expected-summary" "$tmp/actual-summary"
jq -e '.processed_repos == .folders' "$tmp/state.json" > /dev/null

# A relative or absolute explicit state path must round-trip from another
# invocation directory, not from the script's or the target's directory.
mkdir "$tmp/launch"
for state_arg in 'custom state.json' "$tmp/launch/custom state.json"; do
  cp "$tmp/original-state.json" "$tmp/launch/custom state.json"
  (cd "$tmp/launch" && PATH="$tmp/bin:$PATH" STATUS_MODE=clean CREATE_MODE=success \
    bash ../git-batch.sh "$state_arg") > "$tmp/output" 2> "$tmp/error"
  [[ ! -s "$tmp/error" && ! -e "$FORBIDDEN_LOG" ]]
  jq -e '.processed_repos == .folders' "$tmp/launch/custom state.json" > /dev/null
  [[ ! -e "$BATCH_REPO/custom state.json" && ! -e "$tmp/custom state.json" ]]
done

for result in failed empty; do
  cp "$tmp/original-state.json" "$tmp/state.json"
  CREATE_MODE="$result" run_batch clean resume
  [[ ! -e "$FORBIDDEN_LOG" && ! -e "$BATCH_REPO/state.json" ]]
  if [[ "$result" == failed ]]; then
    [[ "$status" -eq 74 ]]
  else
    [[ "$status" -eq 1 ]]
    grep -Fx "GitHub CLI returned no pull request URL for $BATCH_REPO." "$tmp/error"
  fi
  if grep -F -e 'Created PRs:' -e "$FIXTURE_PR_URL" -e 'All done.' "$tmp/output"; then
    echo "Unexpected success summary for $result PR creation" >&2
    exit 1
  fi
  jq -e '.processed_repos == []' "$tmp/state.json" > /dev/null
done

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
