#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "${SCRIPT_DIR}/../.." && pwd)"
GENERATOR="${REPO_ROOT}/installation/debian/lab-vm/prepare-preseed.sh"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/prepare-preseed-test.XXXXXX")"
trap 'rm -rf -- "$TEST_ROOT"' EXIT

ssh-keygen -q -t ed25519 -N '' -f "${TEST_ROOT}/admin" -C preseed-test
TEST_ENV=(
  "TARGET_HOSTNAME=lab-test"
  "TARGET_USERNAME=lab-admin"
  "TARGET_USER_FULLNAME=Lab Test"
  "TIMEZONE=Etc/UTC"
  "DISK=/dev/labtest"
  "AUTHORIZED_KEYS_FILE=${TEST_ROOT}/admin.pub"
  "PRESEED_OUTPUT=${TEST_ROOT}/preseed.cfg"
)
printf 'dummy\ndummy\n' | env "${TEST_ENV[@]}" "$GENERATOR" \
  >"${TEST_ROOT}/generate.log" 2>&1

[[ "$(stat -c '%a' "${TEST_ROOT}/preseed.cfg")" == "600" ]]
grep -F 'python3,python3-apt' "${TEST_ROOT}/preseed.cfg" >/dev/null
if grep -E '__[A-Z0-9_]+__' "${TEST_ROOT}/preseed.cfg" >/dev/null; then
  echo "ERROR: unresolved preseed placeholder" >&2
  exit 1
fi

grep -F 'd-i preseed/late_command string' "${TEST_ROOT}/preseed.cfg" >/dev/null
printf '%s\n' "ssh-ed25519 AAAA malformed" > "${TEST_ROOT}/malformed.pub"
if env "${TEST_ENV[@]}" \
  "AUTHORIZED_KEYS_FILE=${TEST_ROOT}/malformed.pub" \
  "PRESEED_OUTPUT=${TEST_ROOT}/invalid-preseed.cfg" \
  "$GENERATOR" >"${TEST_ROOT}/invalid.log" 2>&1; then
  echo "ERROR: malformed preseed public key was accepted" >&2
  exit 1
fi
[[ ! -e "${TEST_ROOT}/invalid-preseed.cfg" ]]

printf 'PASS: %s\n' "${GENERATOR##*/}"
