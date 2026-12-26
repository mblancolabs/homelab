SHELL := /bin/bash
.DEFAULT_GOAL := help

.PHONY: help check yaml ansible-syntax ansible-lint shellcheck markdown

help:
	@echo "Targets:"
	@echo "  make check           Run available static checks"
	@echo "  make yaml            Validate YAML files (requires yamllint)"
	@echo "  make ansible-syntax  Validate playbook syntax (requires ansible)"
	@echo "  make ansible-lint    Lint Ansible (requires ansible-lint)"
	@echo "  make shellcheck      Lint shell scripts (requires shellcheck)"
	@echo "  make markdown        Lint Markdown (requires markdownlint-cli2)"

check: yaml ansible-syntax ansible-lint shellcheck markdown

yaml:
	@if command -v yamllint >/dev/null; then \
		yamllint -d "{extends: default, ignore: ['.venv/', 'inventory/lab.yml', './inventory/lab.yml', 'inventory/hosts.yml', './inventory/hosts.yml', 'inventory/group_vars/*.yml', './inventory/group_vars/*.yml']}" .; \
	else echo "SKIP: yamllint not installed"; fi

ansible-syntax:
	@if command -v ansible-playbook >/dev/null; then \
		ANSIBLE_ROLES_PATH=roles \
		ANSIBLE_YAML_FILENAME_EXT='.yml,.yaml,.json,.example' \
		ansible-playbook -i inventory/hosts.yml.example playbooks/site.yml --syntax-check && \
		ANSIBLE_ROLES_PATH=roles \
		ANSIBLE_YAML_FILENAME_EXT='.yml,.yaml,.json,.example' \
		ansible-playbook -i inventory/lab.yml.example playbooks/lab-baseline.yml --syntax-check && \
		ANSIBLE_ROLES_PATH=roles \
		ANSIBLE_YAML_FILENAME_EXT='.yml,.yaml,.json,.example' \
		ansible-playbook -i inventory/hosts.yml.example playbooks/ssh-access.yml --syntax-check && \
		ANSIBLE_ROLES_PATH=roles \
		ANSIBLE_YAML_FILENAME_EXT='.yml,.yaml,.json,.example' \
		ansible-playbook -i inventory/lab.yml.example playbooks/ssh-access.yml --syntax-check; \
	else echo "SKIP: ansible-playbook not installed"; fi

ansible-lint:
	@if command -v ansible-lint >/dev/null; then ansible-lint playbooks roles; \
	else echo "SKIP: ansible-lint not installed"; fi

shellcheck:
	@if command -v shellcheck >/dev/null; then \
		find scripts installation -type f -name '*.sh' -print0 | xargs -0 -r shellcheck; \
	else echo "SKIP: shellcheck not installed"; fi

markdown:
	@if command -v markdownlint-cli2 >/dev/null; then \
		markdownlint-cli2 '**/*.md' '#.venv/**' '#.git/**'; \
	else echo "SKIP: markdownlint-cli2 not installed"; fi
