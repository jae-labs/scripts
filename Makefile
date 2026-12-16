.DEFAULT_GOAL := help

.PHONY: help ci lint test fmt

SCRIPTS := $(wildcard *.sh tests/*.sh)

help: ## Show available targets.
	@awk 'BEGIN {FS = ":.*##[[:space:]]*"} /^[a-zA-Z0-9_-]+:.*##/ {printf "  %-16s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

ci: lint test ## Run shell checks and regression tests.

lint: ## Run ShellCheck and Bash syntax checks.
	shellcheck --severity=error $(SCRIPTS)
	@for script in $(SCRIPTS); do bash -n "$$script" || exit 1; done

fmt: ## Format shell scripts with shfmt.
	shfmt -w $(SCRIPTS)

test: ## Run stubbed Bash regression tests.
	bash tests/gh-sync-test.sh
	bash tests/git-batch-test.sh
	bash tests/gh-fork-mirror-releases-test.sh
