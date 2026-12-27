SHELL := /bin/bash
.DEFAULT_GOAL := help

# Canonical list of shared static checks used by both local `make check` and
# CI (`.github/workflows/validate.yml` runs the same `static-checks` target).
# `secret-scan` is intentionally not part of this list: its scope differs
# between local runs (full history) and CI PR/push runs (changed commits).
STATIC_CHECKS := yaml ansible-syntax ansible-lint bash-syntax shellcheck markdown unit actionlint

.PHONY: help check static-checks $(STATIC_CHECKS) secret-scan

help:
	@echo "Targets (missing required tools are errors):"
	@echo "  make check           Run all static checks, unit tests and secret scan"
	@echo "  make static-checks   Run the shared static checks without secret scan"
	@echo "  make yaml            Validate YAML files"
	@echo "  make ansible-syntax  Validate playbook syntax"
	@echo "  make ansible-lint    Lint Ansible without network access"
	@echo "  make bash-syntax     Parse all shell scripts"
	@echo "  make shellcheck      Lint all shell scripts"
	@echo "  make markdown        Lint Markdown"
	@echo "  make unit            Run local shell unit tests"
	@echo "  make actionlint      Lint GitHub Actions workflows"
	@echo "  make secret-scan     Scan full Git history with gitleaks"

static-checks: $(STATIC_CHECKS)

check: static-checks secret-scan

yaml:
	@command -v yamllint >/dev/null || { echo "ERROR: yamllint is required"; exit 1; }
	yamllint -d "{extends: default, ignore: ['.venv/', '.ansible/', 'inventory/*.yml', 'inventory/*.yaml', 'inventory/group_vars/*.yml', 'inventory/group_vars/*.yaml', 'inventory/host_vars/']}" .

ansible-syntax:
	@command -v ansible-playbook >/dev/null || { echo "ERROR: ansible-playbook is required"; exit 1; }
	ANSIBLE_ROLES_PATH=roles \
	ANSIBLE_YAML_FILENAME_EXT='.yml,.yaml,.json,.example' \
	ansible-playbook -i inventory/hosts.yml.example playbooks/site.yml --syntax-check
	ANSIBLE_ROLES_PATH=roles \
	ANSIBLE_YAML_FILENAME_EXT='.yml,.yaml,.json,.example' \
	ansible-playbook -i inventory/lab.yml.example playbooks/lab-baseline.yml --syntax-check
	ANSIBLE_ROLES_PATH=roles \
	ANSIBLE_YAML_FILENAME_EXT='.yml,.yaml,.json,.example' \
	ansible-playbook -i inventory/hosts.yml.example playbooks/ssh-access.yml --syntax-check
	ANSIBLE_ROLES_PATH=roles \
	ANSIBLE_YAML_FILENAME_EXT='.yml,.yaml,.json,.example' \
	ansible-playbook -i inventory/lab.yml.example playbooks/ssh-access.yml --syntax-check

ansible-lint:
	@command -v ansible-lint >/dev/null || { echo "ERROR: ansible-lint is required"; exit 1; }
	ansible-lint --offline playbooks roles

bash-syntax:
	find scripts installation tests/unit -type f -name '*.sh' -print0 | xargs -0 -r -n1 bash -n

shellcheck:
	@command -v shellcheck >/dev/null || { echo "ERROR: shellcheck is required"; exit 1; }
	find scripts installation tests/unit -type f -name '*.sh' -print0 | xargs -0 -r shellcheck

markdown:
	@command -v markdownlint-cli2 >/dev/null || { echo "ERROR: markdownlint-cli2 is required"; exit 1; }
	markdownlint-cli2 '**/*.md' '#.venv/**' '#.ansible/**' '#.git/**'

unit:
	tests/unit/run.sh

actionlint:
	@command -v actionlint >/dev/null || { echo "ERROR: actionlint is required"; exit 1; }
	actionlint

secret-scan:
	@command -v gitleaks >/dev/null || { echo "ERROR: gitleaks is required"; exit 1; }
	gitleaks git --no-banner --redact=100 .
