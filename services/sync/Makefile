JUNIT_FILE ?= ../../build/sync-tests/tests.xml

.PHONY: test-ci
test-ci:
	@mkdir -p "$(dir $(JUNIT_FILE))"
	@node --test --test-reporter=junit restore.test.cjs > "$(JUNIT_FILE)"
