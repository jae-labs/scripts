# AGENTS.md

## Overview

- Operational shell scripts for GitHub repository management (`gh-sync.sh`, `git-batch.sh`, `gh-fork-mirror-releases.sh`).

## Commands
- `make ci` — run isolated shell regression tests with stubbed GitHub and Git commands

- `shfmt -d *.sh` — check shell formatting
- `shellcheck *.sh` — lint shell scripts
- `lefthook run pre-commit` — run `shfmt`, `shellcheck`, and `gitleaks` (`lefthook.yml`)

## Constraints

- Keep scripts POSIX/Bash-safe, idempotent, and `shellcheck`-clean; do not disable `shellcheck` rules without a clear reason.
- Never commit runtime state, temporary mirror assets, or tokens/credentials (check `.gitignore`).
- Ask before executing batch or release-mirroring scripts against live repositories.
- Every time code changes, scan and update affected docs and CI workflows in the same change.

## Testing

Follow the [JAE Labs testing guidelines](https://github.com/jae-labs/.github/blob/main/AGENTS.md#testing).

## Engineering Principles & Org Standards

Follow the shared JAE Labs [engineering principles](https://github.com/jae-labs/.github/blob/main/AGENTS.md#engineering-principles), [CI and security](https://github.com/jae-labs/.github/blob/main/AGENTS.md#ci-and-security), [dependencies and releases](https://github.com/jae-labs/.github/blob/main/AGENTS.md#dependencies-and-releases), and [pull request rules](https://github.com/jae-labs/.github/blob/main/AGENTS.md#pull-requests).
