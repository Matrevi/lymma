SERVICE_PYTHON ?= $(shell command -v python3.13 || command -v python3.14 || command -v python3)
VENV := ../../build/$(shell basename "$(CURDIR)")-tests
JUNIT_FILE ?= $(VENV)/tests.xml

.PHONY: test-ci
test-ci:
	@"$(SERVICE_PYTHON)" -m venv "$(VENV)"
	@"$(VENV)/bin/python" -m pip install -q --disable-pip-version-check --only-binary=:all: --require-hashes -r ../runtime/test.lock
	@PYTHONPATH="$(CURDIR)/../..$${PYTHONPATH:+:$$PYTHONPATH}" "$(VENV)/bin/python" -m pytest -q -p no:cacheprovider ../runtime/test_http.py . --junitxml="$(JUNIT_FILE)"
