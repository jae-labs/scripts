.PHONY: ci

ci:
	bash tests/gh-sync-test.sh
	bash tests/git-batch-test.sh
