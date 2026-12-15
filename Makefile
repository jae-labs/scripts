.PHONY: ci lint test fmt

SCRIPTS := $(wildcard *.sh tests/*.sh)

ci: lint test

lint:
	shellcheck --severity=error $(SCRIPTS)
	@for script in $(SCRIPTS); do bash -n "$$script" || exit 1; done

fmt:
	shfmt -w $(SCRIPTS)

test:
	bash tests/gh-sync-test.sh
	bash tests/git-batch-test.sh
	bash tests/gh-fork-mirror-releases-test.sh
