#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "${SCRIPT_DIR}/../.." && pwd)"
HELPER="${REPO_ROOT}/scripts/prepare-admin-ssh-keys.sh"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/prepare-admin-ssh-keys-test.XXXXXX")"
trap 'rm -rf -- "$TEST_ROOT"' EXIT

export HOME="${TEST_ROOT}/home"
mkdir -p "${HOME}/.ssh"
OUTPUT="${TEST_ROOT}/authorized_keys"
NEW_KEY="${TEST_ROOT}/new-admin"
REPLACEMENT_KEY="${TEST_ROOT}/replacement-admin"

# Generate through the interactive helper. Empty passphrases are test-only.
printf 'g\n\n\n' | "${HELPER}" \
  -o "$OUTPUT" -p "$NEW_KEY" -c unit-test >"${TEST_ROOT}/generate.log" 2>&1
cmp -- "${NEW_KEY}.pub" "$OUTPUT"
[[ "$(stat -c '%a' "$OUTPUT")" == "600" ]]
[[ "$(stat -c '%a' "$NEW_KEY")" == "600" ]]

ssh-keygen -q -t ed25519 -N '' -f "$REPLACEMENT_KEY" -C replacement-test
printf '%s\n' "ssh-ed25519 stale-placeholder" > "$OUTPUT"
printf '1\n' | "${HELPER}" \
  --existing-key "${REPLACEMENT_KEY}.pub" \
  -o "$OUTPUT" --force >"${TEST_ROOT}/replace.log" 2>&1
cmp -- "${REPLACEMENT_KEY}.pub" "$OUTPUT"

printf '%s\n' "ssh-ed25519 AAAA malformed" > "${TEST_ROOT}/malformed.pub"
if printf 'p\n%s\n' "${TEST_ROOT}/malformed.pub" | "${HELPER}" \
  -o "${TEST_ROOT}/invalid-output" \
  >"${TEST_ROOT}/invalid.log" 2>&1; then
  echo "ERROR: malformed public key was accepted" >&2
  exit 1
fi
[[ ! -e "${TEST_ROOT}/invalid-output" ]]

printf 'PASS: %s\n' "${HELPER##*/}"
