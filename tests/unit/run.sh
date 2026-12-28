#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

for test_script in \
  "${SCRIPT_DIR}/test-prepare-admin-ssh-keys.sh" \
  "${SCRIPT_DIR}/test-prepare-preseed.sh" \
  "${SCRIPT_DIR}/test-debian-base-validation.sh" \
  "${SCRIPT_DIR}/test-qemu-lifecycle.sh"; do
  bash "$test_script"
done
