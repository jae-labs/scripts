# Scripts

<p align="center">
<a href="https://github.com/jae-labs/scripts/actions/workflows/ci.yml"><img src="https://github.com/jae-labs/scripts/actions/workflows/ci.yml/badge.svg?branch=main" alt="CI"></a>
<a href="LICENSE"><img src="https://img.shields.io/github/license/jae-labs/scripts" alt="License"></a>
<a href="https://github.com/jae-labs/scripts/issues"><img src="https://img.shields.io/github/issues/jae-labs/scripts" alt="GitHub issues"></a>
<a href="https://github.com/jae-labs/scripts/stargazers"><img src="https://img.shields.io/github/stars/jae-labs/scripts" alt="GitHub stars"></a>
<a href="https://github.com/jae-labs/scripts/network"><img src="https://img.shields.io/github/forks/jae-labs/scripts" alt="GitHub forks"></a>
</p>

Operational shell scripts for managing GitHub repositories across personal accounts and organizations.

## Stack

- **Runtime:** Bash, POSIX shell
- **CLI Dependencies:** `git`, `gh` (GitHub CLI), `jq`
- **Linting & Tests:** ShellCheck, `shfmt`, isolated stubbed Bash test suites

## Available Scripts

| Script | Purpose | Usage |
| --- | --- | --- |
| `gh-sync.sh` | Clones and pulls all repositories from your GitHub organizations and personal account into local folders | `./gh-sync.sh [--include-archived] [--remove-inexistent]` |
| `git-batch.sh` | Pulls default branches, copies files, creates branches, commits, pushes, and opens PRs across multiple repos (with resumable JSON state) | `./git-batch.sh [state_file]` |
| `gh-fork-mirror-releases.sh` | Mirrors missing releases, assets, and release notes from an upstream repository to the current fork and updates the `latest` tag | `./gh-fork-mirror-releases.sh` |

## Requirements

- `git`
- `gh` (GitHub CLI, authenticated via `gh auth login`)
- `jq`

## Quick Start

Authenticate the GitHub CLI (`gh auth login`), then run a script directly from the repository root:

```bash
./gh-sync.sh
```

## Project Structure

```text
gh-sync.sh                    clone and update repositories across GitHub orgs and accounts
git-batch.sh                  batch file propagation, branching, and PR creation with JSON state
gh-fork-mirror-releases.sh    mirror upstream GitHub releases and assets to a fork
tests/                        isolated regression tests using stubbed git and gh commands
```

## Contributing

See [CONTRIBUTING.md](https://github.com/jae-labs/scripts?tab=contributing-ov-file).

## Agent Notes

See [AGENTS.md](AGENTS.md).

## License

See [LICENSE](LICENSE).
