# AGENTS.md

## Overview

- Operational shell scripts for GitHub repository management (`gh-sync.sh`, `git-batch.sh`, `gh-fork-mirror-releases.sh`).

## Commands

- `shfmt -d *.sh` — check shell formatting
- `shellcheck *.sh` — lint shell scripts
- `lefthook run pre-commit` — run `shfmt`, `shellcheck`, and `gitleaks` (`lefthook.yml`)

## Constraints

- Keep scripts POSIX/Bash-safe, idempotent, and `shellcheck`-clean; do not disable `shellcheck` rules without a clear reason.
- Never commit runtime state, temporary mirror assets, or tokens/credentials (check `.gitignore`).
- Ask before executing batch or release-mirroring scripts against live repositories.
- All code changes must go through a pull request with passing CI checks; merge only after CI passes.
- Every time code changes, scan and update affected docs, tests, and CI workflows in the same change.
