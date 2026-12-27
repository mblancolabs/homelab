#!/usr/bin/env bash
set -euo pipefail

# Validation-only unit tests for the debian_base role (GH issue #2). Each
# case imports roles/debian_base/tasks/validate.yml on localhost with
# synthetic OS facts and role defaults; no host-changing task of the role
# runs here.

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd -- "${SCRIPT_DIR}/../.." && pwd)"
ROLE_DIR="${REPO_DIR}/roles/debian_base"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/debian-base-unit.XXXXXX")"
cleanup() { rm -rf -- "${tmp}"; }
trap cleanup EXIT

playbook="${tmp}/validate-only.yml"
cat > "${playbook}" <<YAML
---
- name: debian_base validation-only unit test
  hosts: localhost
  connection: local
  gather_facts: false
  vars_files:
    - ${ROLE_DIR}/defaults/main.yml
  tasks:
    - name: Import the role validation tasks
      ansible.builtin.import_tasks: ${ROLE_DIR}/tasks/validate.yml
YAML

run_case() {
  local label="$1" expect="$2" extra_vars="$3" out rc
  out="${tmp}/last-run.txt"
  set +e
  ansible-playbook -i "localhost," -c local "${playbook}" \
    -e "${extra_vars}" >"${out}" 2>&1
  rc=$?
  set -e
  if [ "${expect}" = "pass" ] && [ "${rc}" -eq 0 ]; then
    echo "ok: ${label}"
  elif [ "${expect}" = "fail" ] && [ "${rc}" -ne 0 ]; then
    echo "ok: ${label} (rejected as expected)"
  else
    echo "FAIL: ${label}: expected ${expect}, rc=${rc}" >&2
    tail -n 25 "${out}" >&2
    exit 1
  fi
}

run_case "supported Debian 13 values pass" pass \
  '{"ansible_facts":{"distribution":"Debian","distribution_major_version":"13"},"debian_base_timezone":"Etc/UTC"}'

run_case "unsupported Debian release fails" fail \
  '{"ansible_facts":{"distribution":"Debian","distribution_major_version":"12"},"debian_base_timezone":"Etc/UTC"}'

run_case "unsupported distribution fails" fail \
  '{"ansible_facts":{"distribution":"Ubuntu","distribution_major_version":"24"},"debian_base_timezone":"Etc/UTC"}'

run_case "missing OS facts fail" fail \
  '{"debian_base_timezone":"Etc/UTC"}'

run_case "missing timezone fails" fail \
  '{"ansible_facts":{"distribution":"Debian","distribution_major_version":"13"}}'

run_case "placeholder timezone fails" fail \
  '{"ansible_facts":{"distribution":"Debian","distribution_major_version":"13"},"debian_base_timezone":"REPLACE_WITH_TIMEZONE"}'

run_case "invalid timezone characters fail" fail \
  '{"ansible_facts":{"distribution":"Debian","distribution_major_version":"13"},"debian_base_timezone":"Etc/../UTC"}'

run_case "scalar package list fails" fail \
  '{"ansible_facts":{"distribution":"Debian","distribution_major_version":"13"},"debian_base_timezone":"Etc/UTC","debian_base_packages":"unattended-upgrades"}'

run_case "empty package list fails" fail \
  '{"ansible_facts":{"distribution":"Debian","distribution_major_version":"13"},"debian_base_timezone":"Etc/UTC","debian_base_packages":[]}'

run_case "wildcard package name fails" fail \
  '{"ansible_facts":{"distribution":"Debian","distribution_major_version":"13"},"debian_base_timezone":"Etc/UTC","debian_base_packages":["unattended-upgrades","apt*"]}'

run_case "placeholder package name fails" fail \
  '{"ansible_facts":{"distribution":"Debian","distribution_major_version":"13"},"debian_base_timezone":"Etc/UTC","debian_base_packages":["REPLACE_WITH_PACKAGE"]}'

run_case "valid explicit removal list passes validation" pass \
  '{"ansible_facts":{"distribution":"Debian","distribution_major_version":"13"},"debian_base_timezone":"Etc/UTC","debian_base_remove_packages":["nano"]}'

run_case "wildcard removal name fails" fail \
  '{"ansible_facts":{"distribution":"Debian","distribution_major_version":"13"},"debian_base_timezone":"Etc/UTC","debian_base_remove_packages":["apt*"]}'

run_case "invalid journald size cap fails" fail \
  '{"ansible_facts":{"distribution":"Debian","distribution_major_version":"13"},"debian_base_timezone":"Etc/UTC","debian_base_journald_system_max_use":"256MB"}'

run_case "valid alternative journald cap passes" pass \
  '{"ansible_facts":{"distribution":"Debian","distribution_major_version":"13"},"debian_base_timezone":"Etc/UTC","debian_base_journald_system_max_use":"2G"}'

run_case "relative journald drop-in directory fails" fail \
  '{"ansible_facts":{"distribution":"Debian","distribution_major_version":"13"},"debian_base_timezone":"Etc/UTC","debian_base_journald_drop_in_dir":"etc/systemd"}'

run_case "apt config filename with separators fails" fail \
  '{"ansible_facts":{"distribution":"Debian","distribution_major_version":"13"},"debian_base_timezone":"Etc/UTC","debian_base_apt_unattended_filename":"51 debian base"}'

run_case "invalid time sync service name fails" fail \
  '{"ansible_facts":{"distribution":"Debian","distribution_major_version":"13"},"debian_base_timezone":"Etc/UTC","debian_base_time_sync_service":"systemd timesyncd"}'

echo "all debian_base validation cases passed"
