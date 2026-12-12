#!/usr/bin/env bash

# Description: This script processes multiple Git repositories by performing the following operations:
# 1. Pulls the latest changes on the default branch
# 2. Optionally creates directories
# 3. Copies source files/directories to specified destinations
# 4. Creates a new branch
# 5. Commits changes
# 6. Pushes the branch
# 7. Creates a pull request
#
# Usage:
# Initial run: ./git-batch.sh
# Rerun: ./git-batch.sh <state_file> (resumes non-interactively with saved inputs)
#
# Arguments:
# <state_file> (optional): Path to a JSON state file to resume processing from a previous run.
#   When provided, loads all inputs and resumes with remaining folders non-interactively.
#
# The script interactively prompts for inputs on initial run.
# On rerun with a state file, it loads all inputs and runs non-interactively.
# State is saved after inputs are collected and after each successful repository processing,
# allowing resumption in case of failures.
#
# Requirements:
# - Git
# - GitHub CLI (gh) installed and authenticated
# - jq

set -e

print_usage() {
  printf 'Usage: %s [state_file]\n' "${0##*/}"
}

if [ "$#" -gt 1 ]; then
  printf '%s\n' 'Expected at most one state file.' >&2
  print_usage >&2
  exit 2
fi
if [ "$#" -eq 1 ] && { [ "$1" = "-h" ] || [ "$1" = "--help" ]; }; then
  print_usage
  exit 0
fi

PR_URLS=()

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STATE_FILE="$SCRIPT_DIR/git-batch-state.json"
IS_RERUN=0

repo_is_clean() {
  local worktree_status
  if ! worktree_status=$(git -C "$1" status --porcelain); then
    printf 'Unable to inspect Git status for %s.\n' "$1" >&2
    return 1
  fi
  [[ -z "$worktree_status" ]]
}

repo_has_no_unpushed_commits() {
  local unpushed
  if ! unpushed=$(git -C "$1" log --oneline "origin/$2..HEAD"); then
    printf 'Unable to check for unpushed commits in %s.\n' "$1" >&2
    return 1
  fi
  [[ -z "$unpushed" ]]
}

load_state_list() {
  local values
  values=$(jq -r --arg key "$1" '.[$key][]' "$STATE_FILE") || return
  if [[ -n "$values" ]]; then
    mapfile -t "$2" <<< "$values"
  else
    mapfile -t "$2" < /dev/null
  fi
}

state_list_json() {
  jq -cn --args '$ARGS.positional' -- "$@"
}

if [ $# -eq 1 ]; then
  STATE_FILE="$1"
  if [[ "$STATE_FILE" != /* ]]; then
    STATE_FILE="$PWD/$STATE_FILE"
  fi
  if [ -f "$STATE_FILE" ]; then
    IS_RERUN=1
    # Load state from JSON
    load_state_list folders FOLDERS
    MKDIR_PATH=$(jq -r '.mkdir_path' "$STATE_FILE")
    load_state_list copy_sources COPY_SOURCES
    COPY_DEST=$(jq -r '.copy_dest' "$STATE_FILE")
    BRANCH_NAME=$(jq -r '.branch_name' "$STATE_FILE")
    COMMIT_MSG=$(jq -r '.commit_msg' "$STATE_FILE")
    PR_TITLE=$(jq -r '.pr_title' "$STATE_FILE")
    PR_BODY=$(jq -r '.pr_body' "$STATE_FILE")
    load_state_list processed_repos PROCESSED_REPOS
    FULL_SOURCES=()
    for SRC in "${COPY_SOURCES[@]}"; do
      if [[ "$SRC" != /* ]]; then
        SRC="$(pwd)/$SRC"
      fi
      FULL_SOURCES+=("$SRC")
    done
    # Filter FOLDERS to exclude processed repos
    NEW_FOLDERS=()
    for DIR in "${FOLDERS[@]}"; do
      for PROCESSED in "${PROCESSED_REPOS[@]}"; do
        if [[ "$DIR" == "$PROCESSED" ]]; then
          continue 2
        fi
      done
      NEW_FOLDERS+=("$DIR")
    done
    FOLDERS=("${NEW_FOLDERS[@]}")

    # Re-validate folders on rerun
    INVALID=()
    for DIR in "${FOLDERS[@]}"; do
      if [ ! -d "$DIR" ] || [ ! -d "$DIR/.git" ]; then
        INVALID+=("$DIR")
        continue
      fi
      if ! repo_is_clean "$DIR"; then
        INVALID+=("$DIR")
        continue
      fi
      # Detect default branch
      DEFAULT_BRANCH=$(git -C "$DIR" symbolic-ref refs/remotes/origin/HEAD 2>/dev/null | sed 's@^refs/remotes/origin/@@' || echo "main")
      # Check for unpushed commits
      if ! repo_has_no_unpushed_commits "$DIR" "$DEFAULT_BRANCH"; then
        INVALID+=("$DIR")
        continue
      fi
    done

    if [ ${#INVALID[@]} -gt 0 ]; then
      echo "The following folders are invalid on rerun (not directories, no .git, not clean, or have unpushed commits):"
      printf '%s\n' "${INVALID[@]}"
      exit 1
    fi

    if [ ${#FOLDERS[@]} -eq 0 ]; then
      echo "All target folders have already been processed."
      exit 0
    fi

    if [ ${#COPY_SOURCES[@]} -eq 0 ]; then
      echo "No source files in state."
      exit 1
    fi
  else
    echo "State file not found: $STATE_FILE"
    exit 1
  fi
fi

save_state() {
  jq -n \
    --argjson folders "$(state_list_json "${FOLDERS[@]}")" \
    --arg mkdir_path "$MKDIR_PATH" \
    --argjson copy_sources "$(state_list_json "${COPY_SOURCES[@]}")" \
    --arg copy_dest "$COPY_DEST" \
    --arg branch_name "$BRANCH_NAME" \
    --arg commit_msg "$COMMIT_MSG" \
    --arg pr_title "$PR_TITLE" \
    --arg pr_body "$PR_BODY" \
    --argjson processed_repos "$(state_list_json "${PROCESSED_REPOS[@]}")" \
    '{folders: $folders, mkdir_path: $mkdir_path, copy_sources: $copy_sources, copy_dest: $copy_dest, branch_name: $branch_name, commit_msg: $commit_msg, pr_title: $pr_title, pr_body: $pr_body, processed_repos: $processed_repos}' >"$STATE_FILE"
}

echo "This script processes multiple Git repositories: it pulls the latest changes on the default branch,"
echo "optionally creates a directory, copies a source file/directory, creates a new branch, and commits the changes."
echo ""

if [ $# -eq 0 ]; then
  while true; do
    echo "Paste Git repository folder paths (one per line) to process as targets:"
    echo "When finished, press Ctrl+D (or Ctrl+C to cancel):"
    mapfile -t FOLDERS

    if [ ${#FOLDERS[@]} -eq 0 ]; then
      echo "No folders provided."
      exit 1
    fi

    declare -A seen_folders
    duplicates_folders=()
    for DIR in "${FOLDERS[@]}"; do
      if [ -n "${seen_folders[$DIR]}" ]; then
        duplicates_folders+=("$DIR")
      else
        seen_folders[$DIR]=1
      fi
    done
    if [ ${#duplicates_folders[@]} -gt 0 ]; then
      echo "Duplicate target folders found: ${duplicates_folders[*]}"
      exit 1
    fi

    INVALID=()
    for DIR in "${FOLDERS[@]}"; do
      if [ ! -d "$DIR" ] || [ ! -d "$DIR/.git" ]; then
        INVALID+=("$DIR")
        continue
      fi
      if ! repo_is_clean "$DIR"; then
        INVALID+=("$DIR")
        continue
      fi
      # Detect default branch
      DEFAULT_BRANCH=$(git -C "$DIR" symbolic-ref refs/remotes/origin/HEAD 2>/dev/null | sed 's@^refs/remotes/origin/@@' || echo "main")
      # Check for unpushed commits
      if ! repo_has_no_unpushed_commits "$DIR" "$DEFAULT_BRANCH"; then
        INVALID+=("$DIR")
        continue
      fi
    done

    if [ ${#INVALID[@]} -eq 0 ]; then
      break
    else
      echo "The following are invalid (not directories, no .git, not clean, or have unpushed commits):"
      printf '%s\n' "${INVALID[@]}"
      echo "Please try again."
    fi
  done
fi

if [ $# -eq 0 ]; then
  read -p "Enter directory path to create on targets e.g. .github/workflows/ (leave empty to skip): " MKDIR_PATH

  while true; do
    echo "Paste source file/directory paths (one per line) to copy:"
    echo "When finished, press Ctrl+D (or Ctrl+C to cancel):"
    mapfile -t COPY_SOURCES

    FULL_SOURCES=()
    INVALID=()
    declare -A seen_sources
    duplicates_sources=()
    for SRC in "${COPY_SOURCES[@]}"; do
      if [[ "$SRC" != /* ]]; then
        SRC="$(pwd)/$SRC"
      fi
      if [ -e "$SRC" ]; then
        if [ -n "${seen_sources[$SRC]}" ]; then
          duplicates_sources+=("$SRC")
        else
          seen_sources[$SRC]=1
          FULL_SOURCES+=("$SRC")
        fi
      else
        INVALID+=("$SRC")
      fi
    done

    if [ ${#duplicates_sources[@]} -gt 0 ]; then
      echo "Duplicate source files/folders found: ${duplicates_sources[*]}"
      exit 1
    fi

    if [ ${#INVALID[@]} -eq 0 ]; then
      break
    else
      echo "The following sources do not exist:"
      printf '%s\n' "${INVALID[@]}"
      echo "Please try again."
    fi
  done

  if [ ${#FULL_SOURCES[@]} -eq 0 ]; then
    echo "No source files provided."
    exit 1
  fi

  read -p "Enter destination path (relative to target repo root, e.g. .github/workflows/): " COPY_DEST

  read -p "Enter a new unique branch name: " BRANCH_NAME
  read -p "Enter git commit message: " COMMIT_MSG
  read -p "Enter PR title: " PR_TITLE
  read -p "Enter PR description/body: " PR_BODY
fi

if [ -z "${PROCESSED_REPOS+x}" ]; then
  PROCESSED_REPOS=()
fi
save_state

for DIR in "${FOLDERS[@]}"; do
  echo "----------------------------------------"
  echo "Processing: $DIR"

  cd "$DIR"

  # Detect default branch (main or master)
  DEFAULT_BRANCH=$(git symbolic-ref refs/remotes/origin/HEAD 2>/dev/null | sed 's@^refs/remotes/origin/@@' || echo "main")

  echo "Checking out $DEFAULT_BRANCH..."
  git checkout "$DEFAULT_BRANCH"

  echo "Pulling latest changes..."
  git pull

  echo "Creating and switching to branch: $BRANCH_NAME"
  if [ $IS_RERUN -eq 1 ]; then
    git checkout "$BRANCH_NAME" || git checkout -b "$BRANCH_NAME"
  else
    git checkout -b "$BRANCH_NAME"
  fi

  if [ -n "$MKDIR_PATH" ]; then
    echo "Creating directory: $MKDIR_PATH"
    mkdir -p "$MKDIR_PATH"
  fi

  for SRC in "${FULL_SOURCES[@]}"; do
    echo "Copying $SRC to $COPY_DEST"
    cp -R "$SRC" "$COPY_DEST"
  done

  echo "Adding changes..."
  git add .

  echo "Committing..."
  git commit --allow-empty -m "$COMMIT_MSG"

  echo "Pushing branch $BRANCH_NAME..."
  git push origin "$BRANCH_NAME"

  echo "Creating PR..."
  PR_URL=$(gh pr create --title "$PR_TITLE" --body "$PR_BODY" --base "$DEFAULT_BRANCH" --head "$BRANCH_NAME")
  if [[ -z "$PR_URL" ]]; then
    printf 'GitHub CLI returned no pull request URL for %s.\n' "$DIR" >&2
    exit 1
  fi
  PR_URLS+=("$PR_URL")

  PROCESSED_REPOS+=("$DIR")
  save_state

  cd - >/dev/null
done

if [ ${#PR_URLS[@]} -gt 0 ]; then
  echo "Created PRs:"
  for PR_URL in "${PR_URLS[@]}"; do
    printf 'PR Title: %s\n%s\n\n' "$PR_TITLE" "$PR_URL"
  done
fi

echo "All done."
