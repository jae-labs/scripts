# Scripts

Operational shell scripts for managing GitHub repositories across personal accounts and organizations.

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

## Development & Verification

Install pre-commit hooks with `lefthook install` and validate shell scripts before opening a PR:

```bash
shfmt -d *.sh
shellcheck *.sh
lefthook run pre-commit
```

## Contributing

See [CONTRIBUTING.md](https://github.com/jae-labs/scripts?tab=contributing-ov-file).

## Agent Notes

See [AGENTS.md](AGENTS.md).

## License

See [LICENSE](LICENSE).
