#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'command -p rm -rf "$tmp"' EXIT
export HOME="$tmp/home" BATCH_REPO="$tmp/fixture-repo" GIT_LOG="$tmp/git.log" FORBIDDEN_LOG="$tmp/forbidden.log"
mkdir -p "$HOME" "$BATCH_REPO/.git" "$tmp/bin"
cp "$root/git-batch.sh" "$tmp/git-batch.sh"
printf 'synthetic input\n' > "$tmp/input.txt"
jq -n --arg repo "$BATCH_REPO" --arg source "$tmp/input.txt" '{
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
      dirty) printf '%s\n' ' M work.txt' ;;
      clean|unpushed) ;;
    esac
    ;;
  "-C $BATCH_REPO symbolic-ref refs/remotes/origin/HEAD")
    printf '%s\n' 'refs/remotes/origin/release/stable'
    ;;
  "-C $BATCH_REPO log --oneline origin/release/stable..HEAD")
    if [[ "$STATUS_MODE" == unpushed ]]; then
      printf '%s\n' 'abc1234 fixture local commit'
    fi
    ;;
  *) exit 99 ;;
esac
STUB
cat > "$tmp/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "gh $*" >> "$FORBIDDEN_LOG"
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
  run_batch dirty "$workflow"
  [[ "$status" -eq 1 && ! -s "$tmp/error" ]]
  diff -u "$tmp/expected-git" "$GIT_LOG"
  cmp "$tmp/original-state.json" "$tmp/state.json"
done

# A clean worktree can still contain commits absent from its configured
# default branch. Reject it in both entry modes before any batch write.
printf '%s\n' "-C $BATCH_REPO status --porcelain" \
  "-C $BATCH_REPO symbolic-ref refs/remotes/origin/HEAD" \
  "-C $BATCH_REPO log --oneline origin/release/stable..HEAD" > "$tmp/expected-unpushed"
for workflow in new resume; do
  run_batch unpushed "$workflow"
  [[ "$status" -eq 1 && ! -s "$tmp/error" ]]
  grep -F 'have unpushed commits' "$tmp/output"
  grep -Fx "$BATCH_REPO" "$tmp/output"
  diff -u "$tmp/expected-unpushed" "$GIT_LOG"
  cmp "$tmp/original-state.json" "$tmp/state.json"
  [[ ! -e "$tmp/git-batch-state.json" && ! -e "$FORBIDDEN_LOG" ]]
done

# An already completed path exits without Git or GitHub activity.
jq '.processed_repos = .folders' "$tmp/original-state.json" > "$tmp/state.json"
run_batch clean resume
[[ "$status" -eq 0 && ! -s "$GIT_LOG" ]]
grep -Fx 'All target folders have already been processed.' "$tmp/output"
[[ ! -e "$FORBIDDEN_LOG" ]]

# Exercise a real fast-forward and push without touching a user checkout or
# network transport. GitHub remains a strict stub; all Git refs live under tmp.
export BATCH_FIXTURE="$tmp/local-git"
mkdir -p "$BATCH_FIXTURE/home" "$BATCH_FIXTURE/bin" "$BATCH_FIXTURE/no-hooks"
cat > "$BATCH_FIXTURE/bin/gh" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
[[ "$PWD" == "$BATCH_FIXTURE/work" ]]
case "$*" in
  'pr create --title fixture --body offline --base release/stable --head qa/fixture')
    printf '%s\n' create >> "$BATCH_FIXTURE/gh.log"
    printf '%s\n' 'https://example.invalid/fixture/pull/42'
    ;;
  'pr view https://example.invalid/fixture/pull/42 --json url,number,title')
    printf '%s\n' view >> "$BATCH_FIXTURE/gh.log"
    printf '%s\n' '{"url":"https://example.invalid/fixture/pull/42","number":42,"title":"fixture"}'
    ;;
  *) exit 99 ;;
esac
STUB
chmod +x "$BATCH_FIXTURE/bin/gh"
cp "$root/git-batch.sh" "$BATCH_FIXTURE/git-batch.sh"

env -i PATH="$BATCH_FIXTURE/bin:$PATH" HOME="$BATCH_FIXTURE/home" LC_ALL=C \
  BATCH_FIXTURE="$BATCH_FIXTURE" GIT_ALLOW_PROTOCOL=file GIT_CONFIG_NOSYSTEM=1 \
  GIT_CONFIG_GLOBAL=/dev/null GIT_CEILING_DIRECTORIES="$BATCH_FIXTURE" \
  GIT_TERMINAL_PROMPT=0 GIT_CONFIG_COUNT=1 \
  GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0="$BATCH_FIXTURE/no-hooks" \
  GIT_AUTHOR_NAME=fixture GIT_AUTHOR_EMAIL=fixture@example.invalid \
  GIT_COMMITTER_NAME=fixture GIT_COMMITTER_EMAIL=fixture@example.invalid \
  bash <<'FIXTURE'
set -euo pipefail
cd "$BATCH_FIXTURE"
git init -q --bare --template="" -b release/stable origin.git
git init -q --template="" -b release/stable seed
git -C seed remote add origin "$PWD/origin.git"
printf '%s\n' initial > seed/upstream.txt
git -C seed add upstream.txt
git -C seed commit -qm initial
git -C seed push -q origin release/stable
git clone -q -- "$PWD/origin.git" work

printf '%s\n' newer > seed/upstream.txt
git -C seed commit -qam upstream
git -C seed push -q origin release/stable
upstream=$(git -C seed rev-parse HEAD)
[[ $(git -C work rev-parse HEAD) != "$upstream" ]]

printf '%s\n' fixture-payload > payload.txt
jq -n --arg repo "$PWD/work" --arg source "$PWD/payload.txt" '{
  folders: [$repo], mkdir_path: "copied", copy_sources: [$source], copy_dest: "copied",
  branch_name: "qa/fixture", commit_msg: "copy fixture", pr_title: "fixture",
  pr_body: "offline", processed_repos: []
}' > state.json
bash "$BATCH_FIXTURE/git-batch.sh" state.json > output 2> error || { cat output error >&2; exit 1; }

pushed=$(git --git-dir=origin.git rev-parse refs/heads/qa/fixture)
[[ $(git -C work rev-parse HEAD) == "$pushed" ]]
if [[ $(git --git-dir=origin.git rev-parse "$pushed^") != "$upstream" ]]; then
  printf '%s\n' 'Fixture branch is not based on the latest upstream commit.' >&2
  exit 1
fi
[[ $(git --git-dir=origin.git rev-parse refs/heads/release/stable) == "$upstream" ]]
[[ $(git --git-dir=origin.git diff-tree --no-commit-id --name-only -r "$pushed") == copied/payload.txt ]]
git --git-dir=origin.git show "$pushed:copied/payload.txt" | cmp payload.txt -
jq -e --arg repo "$PWD/work" '.processed_repos == [$repo]' state.json > /dev/null
[[ -z $(git -C work status --porcelain) ]]
grep -Fx 'https://example.invalid/fixture/pull/42' output
printf '%s\n' create view > expected-gh
diff -u expected-gh gh.log

cp state.json original-state.json
bash "$BATCH_FIXTURE/git-batch.sh" state.json > output 2> error
grep -Fx 'All target folders have already been processed.' output
cmp original-state.json state.json
diff -u expected-gh gh.log
[[ $(git --git-dir=origin.git rev-parse refs/heads/qa/fixture) == "$pushed" ]]
FIXTURE
