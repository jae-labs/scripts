# Scripts

<p align="center">
<a href="https://github.com/jae-labs/scripts/actions/workflows/ci.yml"><img src="https://github.com/jae-labs/scripts/actions/workflows/ci.yml/badge.svg?branch=main" alt="CI"></a>
<a href="LICENSE"><img src="https://img.shields.io/github/license/jae-labs/scripts" alt="License"></a>
<a href="https://github.com/jae-labs/scripts/issues"><img src="https://img.shields.io/github/issues/jae-labs/scripts" alt="GitHub issues"></a>
<a href="https://github.com/jae-labs/scripts/stargazers"><img src="https://img.shields.io/github/stars/jae-labs/scripts" alt="GitHub stars"></a>
<a href="https://github.com/jae-labs/scripts/network"><img src="https://img.shields.io/github/forks/jae-labs/scripts" alt="GitHub forks"></a>
</p>

Operational shell scripts for managing GitHub repositories across personal accounts and organizations.

## Available Scripts

| Script | Purpose | Usage |
| --- | --- | --- |
| `gh-sync.sh` | Clones and pulls all repositories from your GitHub organizations and personal account into local folders | `./gh-sync.sh [--include-archived] [--remove-inexistent]` |
| `git-batch.sh` | Pulls default branches, copies files, creates branches, commits, pushes, and opens PRs across multiple repos (with resumable JSON state) | `./git-batch.sh [state_file]` |
| `gh-fork-mirror-releases.sh` | Mirrors missing releases, assets, and release notes from an upstream repository to the current fork and updates the `latest` tag | `./gh-fork-mirror-releases.sh` |

`gh-sync.sh` rejects unknown arguments before contacting GitHub. It aborts if it cannot prepare a repository destination; it does not fall back to the current working directory. With `--remove-inexistent`, it waits for all organization and personal inventories before deleting any folders. If repository setup fails, it reports the failure and tries the other clones, then exits nonzero without removing folders or pulling existing checkouts.

`git-batch.sh --help` displays usage without loading or writing batch state. If you give more than one argument, the command rejects it before starting a batch.

`git-batch.sh` rejects a target if it cannot verify that its worktree is clean or check for unpushed commits, both on a new run and when resuming.

When `git-batch.sh` resumes a batch, it preserves spaces in saved repository and source paths and skips only exact completed paths. The supplied state file is read and updated at the same path. The final summary uses the requested title and the URL returned by GitHub CLI when creating each pull request. A failed creation or missing URL leaves that repository incomplete.

`gh-fork-mirror-releases.sh --help` displays usage without touching Git or GitHub. All other arguments are rejected before repository detection. If the upstream release list fails, the script stops before mirroring releases or updating the latest tag. If the final latest-tag update fails, the script cleans up its temporary files and exits with the GitHub CLI error status.

## Requirements

- `git`
- `gh` (GitHub CLI, authenticated via `gh auth login`)
- `jq`

## Development & Verification

Install pre-commit hooks with `lefthook install` and validate shell scripts before opening a PR:

```bash
shfmt -d *.sh
make ci
shellcheck *.sh
lefthook run pre-commit
```

## Contributing

See [CONTRIBUTING.md](https://github.com/jae-labs/scripts?tab=contributing-ov-file).

## Agent Notes

See [AGENTS.md](AGENTS.md).

## License

See [LICENSE](LICENSE).
