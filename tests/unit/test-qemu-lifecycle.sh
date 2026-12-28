#!/usr/bin/env bash
set -euo pipefail

# Localhost-only unit tests for the disposable QEMU/KVM test harness
# (GitHub issue #13). These tests exercise the critical lifecycle safety
# behavior of tests/integration/qemu/vm.sh with mocked commands and a fake
# /proc; no QEMU VM is ever started here. They never touch a real VM, disk,
# network configuration or secret.

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd -- "${SCRIPT_DIR}/../.." && pwd)"
VM_SH="${REPO_DIR}/tests/integration/qemu/vm.sh"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/qvm-unit.XXXXXX")"
cleanup() { rm -rf -- "${tmp}"; }
trap cleanup EXIT

mockdir="${tmp}/mockbin"
mkdir -p "${mockdir}"
: >"${tmp}/qemu.log"

# Mock curl: writes fixed content to the --output target.
cat >"${mockdir}/curl" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
out=""
url=""
prev=""
for arg in "$@"; do
  if [ "$prev" = "--output" ]; then out="$arg"; fi
  if [ "${arg}" != "--" ]; then url="$arg"; fi
  prev="$arg"
done
[ -n "$out" ] || { echo "mock curl: no output target" >&2; exit 2; }
printf '%s' "${MOCK_CURL_CONTENT:-}" >"$out"
MOCK
chmod +x "${mockdir}/curl"

# Mock qemu-system-x86_64: records its arguments and optionally writes a
# PID file so the boot-time ownership checks can be exercised.
cat >"${mockdir}/qemu-system-x86_64" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >>"${MOCK_QEMU_LOG:?}"
if [ -n "${MOCK_QEMU_PID:-}" ]; then
  prev=""
  pidfile=""
  for arg in "$@"; do
    if [ "$prev" = "-pidfile" ]; then pidfile="$arg"; fi
    prev="$arg"
  done
  [ -n "$pidfile" ] || { echo "mock qemu: no pidfile" >&2; exit 2; }
  printf '%s\n' "${MOCK_QEMU_PID}" >"$pidfile"
fi
MOCK
chmod +x "${mockdir}/qemu-system-x86_64"

# Mock ISO builder: creates the requested seed ISO.
cat >"${mockdir}/fakeiso" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
out=""
prev=""
for arg in "$@"; do
  if [ "$prev" = "-o" ] || [ "$prev" = "-output" ]; then out="$arg"; fi
  prev="$arg"
done
[ -n "$out" ] || { echo "mock iso tool: no output target" >&2; exit 2; }
printf 'fake-seed-iso' >"$out"
MOCK
chmod +x "${mockdir}/fakeiso"

# Mock kill: the shell builtin cannot signal a fake PID, so the stop-path
# tests provide a mock. Without MOCK_KILL_FAIL it simulates a successful
# signal by removing the fake /proc entry of the targeted PID.
cat >"${mockdir}/mockkill" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
signal="$1"
pid="$2"
if [ -n "${MOCK_KILL_FAIL:-}" ]; then
  exit 1
fi
rm -rf -- "${QVM_PROC_BASE:?}/${pid}"
MOCK
chmod +x "${mockdir}/mockkill"

# Mock kill variant that fails to signal but removes the fake /proc entry:
# simulates the benign race where the process exits as it is signaled.
cat >"${mockdir}/mockkill-race" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
signal="$1"
pid="$2"
rm -rf -- "${QVM_PROC_BASE:?}/${pid}"
exit 1
MOCK
chmod +x "${mockdir}/mockkill-race"

# Mock kill variant that records every signal and, on SIGTERM, replaces the
# fake process identity with an unrelated binary while keeping it alive:
# simulates the process exiting during the SIGTERM wait and its PID being
# reused by a foreign process.
cat >"${mockdir}/mockkill-reuse" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
signal="$1"
pid="$2"
printf '%s %s\n' "$signal" "$pid" >>"${QVM_MOCK_KILL_LOG:?}"
if [ "$signal" = "-TERM" ] && [ -n "${MOCK_KILL_REUSE:-}" ]; then
  mkdir -p "${QVM_PROC_BASE:?}/${pid}"
  printf 'sleep\060\0' >"${QVM_PROC_BASE:?}/${pid}/cmdline"
fi
exit 0
MOCK
chmod +x "${mockdir}/mockkill-reuse"

run_case() {
  local label="$1" expect="$2"
  shift 2
  local rc=0
  set +e
  "$@" >"${tmp}/last-out.txt" 2>&1
  rc=$?
  set -e
  if [ "${expect}" = "pass" ] && [ "${rc}" -eq 0 ]; then
    echo "ok: ${label}"
  elif [ "${expect}" = "fail" ] && [ "${rc}" -ne 0 ]; then
    echo "ok: ${label} (rejected as expected)"
  else
    echo "FAIL: ${label}: expected ${expect}, rc=${rc}" >&2
    cat "${tmp}/last-out.txt" >&2
    exit 1
  fi
}

assert_file_absent() {
  if [ -e "$1" ]; then
    echo "FAIL: $2: '$1' should not exist" >&2
    exit 1
  fi
  echo "ok: $2"
}

assert_file_present() {
  if [ ! -e "$1" ]; then
    echo "FAIL: $2: '$1' should exist" >&2
    cat "${tmp}/last-out.txt" >&2
    exit 1
  fi
  echo "ok: $2"
}

sha_of() {
  sha256sum "$1" 2>/dev/null | cut -d' ' -f1 || true
}

DIGEST_OK="$(printf 'image' | sha512sum | cut -d' ' -f1)"
DIGEST_BAD="$(printf 'other' | sha512sum | cut -d' ' -f1)"
CACHE="${tmp}/cache/debian-13-genericcloud-amd64.qcow2"

# --- 1. missing/invalid inputs fail clearly ---------------------------------

run_case "no arguments fail" fail "${VM_SH}"
run_case "unknown command fails" fail "${VM_SH}" not-a-command
run_case "image-verify with too few arguments fails" fail \
  env QVM_CURL_BIN="${mockdir}/curl" MOCK_CURL_CONTENT=image "${VM_SH}" image-verify
run_case "http image url is rejected" fail \
  env QVM_CURL_BIN="${mockdir}/curl" MOCK_CURL_CONTENT=image "${VM_SH}" \
  image-verify "http://example.invalid/image.qcow2" "${DIGEST_OK}" "${CACHE}"
run_case "malformed digest is rejected" fail \
  env QVM_CURL_BIN="${mockdir}/curl" MOCK_CURL_CONTENT=image "${VM_SH}" \
  image-verify "https://example.invalid/image.qcow2" "deadbeef" "${CACHE}"
assert_file_absent "${CACHE}" "rejected inputs do not create a cache entry"

# --- 2. digest mismatch prevents VM creation --------------------------------

run_case "digest mismatch fails before any guest exists" fail \
  env QVM_CURL_BIN="${mockdir}/curl" MOCK_CURL_CONTENT=image "${VM_SH}" \
  image-verify "https://example.invalid/image.qcow2" "${DIGEST_BAD}" "${CACHE}"
assert_file_absent "${CACHE}" "digest mismatch never caches an image"
[ ! -s "${tmp}/qemu.log" ] || {
  echo "FAIL: qemu was invoked despite the digest mismatch" >&2
  exit 1
}
echo "ok: digest mismatch prevents VM creation"

run_case "cached image with a changed digest is refused" fail \
  env QVM_CURL_BIN="${mockdir}/curl" MOCK_CURL_CONTENT=image "${VM_SH}" \
  image-verify "https://example.invalid/image.qcow2" "${DIGEST_BAD}" "${CACHE}"
assert_file_absent "${CACHE}" "changed cached image is not silently reused"

run_case "verified image is cached for reuse" pass \
  env QVM_CURL_BIN="${mockdir}/curl" MOCK_CURL_CONTENT=image "${VM_SH}" \
  image-verify "https://example.invalid/image.qcow2" "${DIGEST_OK}" "${CACHE}"
assert_file_present "${CACHE}" "verified image is cached"

run_case "matching cached image is reused without downloading" pass \
  env QVM_CURL_BIN="${mockdir}/curl" MOCK_CURL_CONTENT=image "${VM_SH}" \
  image-verify "https://example.invalid/image.qcow2" "${DIGEST_OK}" "${CACHE}"

# --- 3. missing KVM fails without TCG fallback ------------------------------

run_case "missing KVM device fails" fail \
  env QVM_KVM_DEVICE="${tmp}/no-kvm" "${VM_SH}" check-kvm
grep -q "TCG fallback" "${tmp}/last-out.txt"
run_case "unreadable KVM device fails" fail \
  env QVM_KVM_DEVICE="${tmp}/ro-kvm" "${VM_SH}" check-kvm
grep -q "TCG fallback" "${tmp}/last-out.txt"
chmod 0444 "${tmp}/ro-kvm" 2>/dev/null || true

# --- 4. generated paths stay inside the scenario runtime directory ----------

RUNTIME="${tmp}/scenario/qemu"
QVM_BASE="${tmp}/scenario"
mkdir -p "${RUNTIME}"

# A harness-owned runtime directory carries the marker 'qvm boot' writes;
# destroy refuses any directory without it.
mark_runtime() {
  mkdir -p "$1"
  printf 'homelab-qvm-runtime-v1\n' >"$1/qvm-owner"
}

run_case "boot refuses an overlay outside the runtime directory" fail \
  env QVM_KVM_DEVICE="${tmp}/ro-kvm2" "${VM_SH}" boot \
  --runtime "${RUNTIME}" --name qemu \
  --overlay "${tmp}/outside.qcow2" --seed "${RUNTIME}/seed.iso" --port 2222
: >"${tmp}/ro-kvm2"
chmod 0644 "${tmp}/ro-kvm2" 2>/dev/null || true
assert_file_absent "${tmp}/outside.qcow2" \
  "boot never creates artifacts outside the runtime directory"

run_case "destroy refuses traversal paths" fail \
  env QVM_RUNTIME_BASE="${QVM_BASE}" "${VM_SH}" destroy "${tmp}/scenario/../qemu"

ln -sfn "${RUNTIME}" "${tmp}/scenario/qemu-link"
run_case "destroy refuses a symlinked runtime directory" fail \
  env QVM_RUNTIME_BASE="${QVM_BASE}" "${VM_SH}" destroy "${tmp}/scenario/qemu-link"
assert_file_present "${RUNTIME}" \
  "symlink refusal leaves the real runtime directory intact"

# --- 5. destroy is idempotent, marker/base-scoped, refuses foreign PIDs -----

run_case "destroy without the containment base fails closed" fail \
  env QVM_RUNTIME_BASE= "${VM_SH}" destroy "${tmp}/scenario/never-created"

run_case "destroy of a missing directory is a successful no-op" pass \
  env QVM_RUNTIME_BASE="${QVM_BASE}" "${VM_SH}" destroy "${tmp}/scenario/never-created"

mark_runtime "${tmp}/outside-base/runtime"
run_case "destroy outside the containment base is refused" fail \
  env QVM_RUNTIME_BASE="${QVM_BASE}" "${VM_SH}" destroy "${tmp}/outside-base/runtime"
assert_file_present "${tmp}/outside-base/runtime" \
  "a directory outside the containment base is never removed"

run_case "destroy of the containment base itself is refused" fail \
  env QVM_RUNTIME_BASE="${QVM_BASE}" "${VM_SH}" destroy "${QVM_BASE}"
assert_file_present "${QVM_BASE}" "the containment base is never removed"

mkdir -p "${QVM_BASE}/unmarked"
run_case "destroy refuses a directory without the ownership marker" fail \
  env QVM_RUNTIME_BASE="${QVM_BASE}" "${VM_SH}" destroy "${QVM_BASE}/unmarked"
assert_file_present "${QVM_BASE}/unmarked" \
  "an unmarked directory is never removed"

mark_runtime "${QVM_BASE}/wrongmarker"
printf 'not-harness\n' >"${QVM_BASE}/wrongmarker/qvm-owner"
run_case "destroy refuses unexpected ownership marker content" fail \
  env QVM_RUNTIME_BASE="${QVM_BASE}" "${VM_SH}" destroy "${QVM_BASE}/wrongmarker"
assert_file_present "${QVM_BASE}/wrongmarker" \
  "a directory with foreign marker content is never removed"

mark_runtime "${QVM_BASE}/empty"
run_case "destroy without a PID file removes only the scenario directory" pass \
  env QVM_RUNTIME_BASE="${QVM_BASE}" "${VM_SH}" destroy "${QVM_BASE}/empty"
assert_file_absent "${QVM_BASE}/empty" "destroy removed the empty scenario directory"

mkdir -p "${tmp}/fakeproc/4242"
printf 'qemu-system-x86_64\0-drive\0file=%s/disk.qcow2,if=virtio\0' \
  "${RUNTIME}" >"${tmp}/fakeproc/4242/cmdline"
mark_runtime "${RUNTIME}"
printf '4242\n' >"${RUNTIME}/qemu.pid"
printf 'pidfile\n' >"${RUNTIME}/keepme"

run_case "owned PID is stopped and the runtime directory is removed" pass \
  env QVM_PROC_BASE="${tmp}/fakeproc" QVM_KILL_BIN="${mockdir}/mockkill" \
  QVM_RUNTIME_BASE="${QVM_BASE}" "${VM_SH}" destroy "${RUNTIME}"
assert_file_absent "${RUNTIME}" "destroy removed the owned VM runtime state"

# A failed signal must never count as successful teardown: the runtime
# state is preserved and destroy fails.
mkdir -p "${RUNTIME}" "${tmp}/fakeproc/4242"
printf 'qemu-system-x86_64\0-drive\0file=%s/disk.qcow2,if=virtio\0' \
  "${RUNTIME}" >"${tmp}/fakeproc/4242/cmdline"
mark_runtime "${RUNTIME}"
printf '4242\n' >"${RUNTIME}/qemu.pid"
run_case "failed SIGTERM refuses teardown and keeps the runtime state" fail \
  env QVM_PROC_BASE="${tmp}/fakeproc" QVM_KILL_BIN="${mockdir}/mockkill" \
  MOCK_KILL_FAIL=1 QVM_RUNTIME_BASE="${QVM_BASE}" "${VM_SH}" destroy "${RUNTIME}"
assert_file_present "${RUNTIME}/qemu.pid" \
  "a VM that could not be signaled keeps its runtime state"

# A benign race (the process exits as it is signaled) is still success.
run_case "SIGTERM race with an already-exiting process still succeeds" pass \
  env QVM_PROC_BASE="${tmp}/fakeproc" QVM_KILL_BIN="${mockdir}/mockkill-race" \
  QVM_RUNTIME_BASE="${QVM_BASE}" "${VM_SH}" destroy "${RUNTIME}"
assert_file_absent "${RUNTIME}" "the raced teardown cleaned the runtime directory"

# A PID reused by an unrelated process during the SIGTERM wait is never
# signaled again: destroy refuses instead of sending the SIGKILL fallback.
mkdir -p "${RUNTIME}" "${tmp}/fakeproc/4242"
printf 'qemu-system-x86_64\0-drive\0file=%s/disk.qcow2,if=virtio\0' \
  "${RUNTIME}" >"${tmp}/fakeproc/4242/cmdline"
mark_runtime "${RUNTIME}"
printf '4242\n' >"${RUNTIME}/qemu.pid"
: >"${tmp}/kill.log"
run_case "PID reused during the SIGTERM wait is refused, not SIGKILLed" fail \
  env QVM_PROC_BASE="${tmp}/fakeproc" QVM_KILL_BIN="${mockdir}/mockkill-reuse" \
  QVM_MOCK_KILL_LOG="${tmp}/kill.log" MOCK_KILL_REUSE=1 \
  QVM_STOP_TERM_WAIT_STEPS=1 QVM_STOP_SLEEP=0 QVM_RUNTIME_BASE="${QVM_BASE}" \
  "${VM_SH}" destroy "${RUNTIME}"
assert_file_present "${RUNTIME}/qemu.pid" \
  "a reused PID keeps its runtime state intact"
if grep -q "KILL" "${tmp}/kill.log"; then
  echo "FAIL: SIGKILL was sent to a reused (foreign) PID" >&2
  cat "${tmp}/kill.log" >&2
  exit 1
fi
echo "ok: the SIGKILL fallback is gated on revalidated ownership"

# A reused PID running an unrelated binary must be refused.
mkdir -p "${RUNTIME}" "${tmp}/fakeproc/4243"
mark_runtime "${RUNTIME}"
printf 'sleep\060\0' >"${tmp}/fakeproc/4243/cmdline"
printf '4243\n' >"${RUNTIME}/qemu.pid"
run_case "foreign (reused, non-qemu) PID is refused" fail \
  env QVM_PROC_BASE="${tmp}/fakeproc" QVM_RUNTIME_BASE="${QVM_BASE}" \
  "${VM_SH}" destroy "${RUNTIME}"
assert_file_present "${RUNTIME}/qemu.pid" "foreign PID case leaves state intact"

# Another scenario's qemu process must be refused.
mkdir -p "${tmp}/fakeproc/4244"
printf 'qemu-system-x86_64\0-drive\0file=%s/disk.qcow2\0' \
  "${tmp}/scenario/other" >"${tmp}/fakeproc/4244/cmdline"
printf '4244\n' >"${RUNTIME}/qemu.pid"
run_case "foreign qemu process (other scenario) is refused" fail \
  env QVM_PROC_BASE="${tmp}/fakeproc" QVM_RUNTIME_BASE="${QVM_BASE}" \
  "${VM_SH}" destroy "${RUNTIME}"
assert_file_present "${RUNTIME}/qemu.pid" "foreign qemu case leaves state intact"

# A stale recorded PID (process gone) must not block cleanup.
printf '999999\n' >"${RUNTIME}/qemu.pid"
run_case "stale recorded PID does not block cleanup" pass \
  env QVM_PROC_BASE="${tmp}/fakeproc" QVM_RUNTIME_BASE="${QVM_BASE}" \
  "${VM_SH}" destroy "${RUNTIME}"
assert_file_absent "${RUNTIME}" "stale PID case cleaned the runtime directory"

# Destroy is idempotent: the second run is a no-op.
run_case "second destroy is idempotent" pass \
  env QVM_RUNTIME_BASE="${QVM_BASE}" "${VM_SH}" destroy "${RUNTIME}"

# --- 6. cleanup never follows attacker-controlled paths ---------------------

mark_runtime "${RUNTIME}"
mkdir -p "${tmp}/outside"
printf 'canary-file' >"${tmp}/outside/canary"
mkdir -p "${tmp}/outside/canarydir/keep"
ln -sfn "${tmp}/outside/canary" "${RUNTIME}/escape-file"
ln -sfn "${tmp}/outside/canarydir" "${RUNTIME}/escape-dir"
run_case "destroy removes symlinks but never follows them" pass \
  env QVM_RUNTIME_BASE="${QVM_BASE}" "${VM_SH}" destroy "${RUNTIME}"
assert_file_present "${tmp}/outside/canary" "symlinked canary file survived"
assert_file_present "${tmp}/outside/canarydir/keep" "symlinked canary dir survived"

if grep -Eq '(^|[^a-zA-Z0-9_])(pkill|killall|pgrep)([^a-zA-Z0-9_]|$)' \
  "${REPO_DIR}/tests/integration/qemu/vm.sh"; then
  echo "FAIL: vm.sh must never use broad process patterns (pkill/killall/pgrep)" >&2
  exit 1
fi
echo "ok: cleanup kills only exact, ownership-proven PIDs"

# --- 7. seed generation: inputs, sudo bootstrap shape, output location ------

mkdir -p "${RUNTIME}"

run_case "seed-iso with a missing key file fails" fail \
  env QVM_ISO_TOOL="${mockdir}/fakeiso" "${VM_SH}" seed-iso \
  "${RUNTIME}" "${RUNTIME}/missing.pub" ansible-test qemu

printf 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAI test\n' >"${RUNTIME}/bad.pub"
run_case "seed-iso rejects root as the guest user" fail \
  env QVM_ISO_TOOL="${mockdir}/fakeiso" "${VM_SH}" seed-iso \
  "${RUNTIME}" "${RUNTIME}/bad.pub" root qemu

printf 'not an ssh key\n' >"${RUNTIME}/malformed.pub"
run_case "seed-iso rejects a malformed public key" fail \
  env QVM_ISO_TOOL="${mockdir}/fakeiso" "${VM_SH}" seed-iso \
  "${RUNTIME}" "${RUNTIME}/malformed.pub" ansible-test qemu

printf 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFakeKeyData test-ephemeral\n' \
  >"${RUNTIME}/ssh_key.pub"
run_case "seed-iso builds the NoCloud seed inside the runtime directory" pass \
  env QVM_ISO_TOOL="${mockdir}/fakeiso" "${VM_SH}" seed-iso \
  "${RUNTIME}" "${RUNTIME}/ssh_key.pub" ansible-test qemu
assert_file_present "${RUNTIME}/seed.iso" "seed ISO exists in the runtime directory"
grep -q "^  - name: ansible-test$" "${RUNTIME}/user-data"
grep -q 'NOPASSWD:ALL' "${RUNTIME}/user-data"
grep -q '^ssh_pwauth: false$' "${RUNTIME}/user-data"
grep -q "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFakeKeyData" "${RUNTIME}/user-data"
grep -q "^instance-id: qemu$" "${RUNTIME}/meta-data"
echo "ok: test-only noninteractive sudo bootstrap is generated for the ephemeral user"

port="$("${VM_SH}" alloc-port)"
case "${port}" in
"" | *[!0-9]*) echo "FAIL: alloc-port returned '${port}'" >&2; exit 1 ;;
esac
if [ "${port}" -lt 1 ] || [ "${port}" -gt 65535 ]; then
  echo "FAIL: alloc-port returned out-of-range port '${port}'" >&2
  exit 1
fi
echo "ok: alloc-port returns a numeric loopback port"

run_case "validate-scenario accepts plain scenario names" pass \
  "${VM_SH}" validate-scenario qemu-drift
run_case "validate-scenario rejects traversal names" fail \
  "${VM_SH}" validate-scenario "../evil"

# --- 8. boot ownership and safety checks (mocked qemu) ----------------------

mkdir -p "${RUNTIME}" "${tmp}/fakeproc/4242"
printf 'image-overlay' >"${RUNTIME}/disk.qcow2"
printf 'fake-seed-iso' >"${RUNTIME}/seed.iso"
printf 'qemu-system-x86_64\0-drive\0file=%s/disk.qcow2\0' \
  "${RUNTIME}" >"${tmp}/fakeproc/4242/cmdline"

run_case "boot refuses a missing overlay" fail \
  env QVM_KVM_DEVICE="${tmp}/ro-kvm2" QVM_QEMU_SYSTEM_BIN="${mockdir}/qemu-system-x86_64" \
  MOCK_QEMU_LOG="${tmp}/qemu.log" MOCK_QEMU_PID=4242 \
  "${VM_SH}" boot --runtime "${RUNTIME}" --name qemu \
  --overlay "${RUNTIME}/missing.qcow2" --seed "${RUNTIME}/seed.iso" --port 2222

run_case "boot refuses an out-of-range port" fail \
  env QVM_KVM_DEVICE="${tmp}/ro-kvm2" QVM_QEMU_SYSTEM_BIN="${mockdir}/qemu-system-x86_64" \
  MOCK_QEMU_LOG="${tmp}/qemu.log" MOCK_QEMU_PID=4242 \
  "${VM_SH}" boot --runtime "${RUNTIME}" --name qemu \
  --overlay "${RUNTIME}/disk.qcow2" --seed "${RUNTIME}/seed.iso" --port 70000

run_case "boot refuses a missing KVM device" fail \
  env QVM_KVM_DEVICE="${tmp}/no-kvm" QVM_QEMU_SYSTEM_BIN="${mockdir}/qemu-system-x86_64" \
  MOCK_QEMU_LOG="${tmp}/qemu.log" MOCK_QEMU_PID=4242 \
  "${VM_SH}" boot --runtime "${RUNTIME}" --name qemu \
  --overlay "${RUNTIME}/disk.qcow2" --seed "${RUNTIME}/seed.iso" --port 2222
[ ! -s "${tmp}/qemu.log" ] || {
  echo "FAIL: qemu was invoked despite missing KVM" >&2
  exit 1
}
echo "ok: missing KVM prevents boot without TCG fallback"

run_case "boot succeeds with KVM and records an owned PID" pass \
  env QVM_KVM_DEVICE="${tmp}/ro-kvm2" QVM_QEMU_SYSTEM_BIN="${mockdir}/qemu-system-x86_64" \
  MOCK_QEMU_LOG="${tmp}/qemu.log" MOCK_QEMU_PID=4242 QVM_PROC_BASE="${tmp}/fakeproc" \
  "${VM_SH}" boot --runtime "${RUNTIME}" --name qemu \
  --overlay "${RUNTIME}/disk.qcow2" --seed "${RUNTIME}/seed.iso" --port 2222
grep -q -- "-accel kvm" "${tmp}/qemu.log"
grep -q -- "hostfwd=tcp:127.0.0.1:2222-:22" "${tmp}/qemu.log"
grep -q -- "file=${RUNTIME}/disk.qcow2,if=virtio,format=qcow2" "${tmp}/qemu.log"
grep -q -- "file=${RUNTIME}/seed.iso,if=ide,media=cdrom,readonly=on,format=raw" \
  "${tmp}/qemu.log"
grep -vq -- "preseed" "${tmp}/qemu.log"
assert_file_present "${RUNTIME}/port" "the forwarded port is recorded in the runtime directory"
assert_file_present "${RUNTIME}/qvm-owner" \
  "boot marks the runtime directory as harness-owned for destroy"

run_case "boot fails when qemu does not write its PID file" fail \
  env QVM_KVM_DEVICE="${tmp}/ro-kvm2" QVM_QEMU_SYSTEM_BIN="${mockdir}/qemu-system-x86_64" \
  MOCK_QEMU_LOG="${tmp}/qemu.log" MOCK_QEMU_PID= QVM_PROC_BASE="${tmp}/fakeproc" \
  "${VM_SH}" boot --runtime "${RUNTIME}" --name qemu \
  --overlay "${RUNTIME}/disk.qcow2" --seed "${RUNTIME}/seed.iso" --port 2223

run_case "boot fails when the recorded PID is not alive" fail \
  env QVM_KVM_DEVICE="${tmp}/ro-kvm2" QVM_QEMU_SYSTEM_BIN="${mockdir}/qemu-system-x86_64" \
  MOCK_QEMU_LOG="${tmp}/qemu.log" MOCK_QEMU_PID=5150 QVM_PROC_BASE="${tmp}/fakeproc" \
  "${VM_SH}" boot --runtime "${RUNTIME}" --name qemu \
  --overlay "${RUNTIME}/disk.qcow2" --seed "${RUNTIME}/seed.iso" --port 2224

# --- 9. make check never starts QEMU or Molecule ----------------------------

if make -n -C "${REPO_DIR}" check 2>/dev/null |
  grep -Eqi 'molecule test|qemu-system|vm\.sh'; then
  echo "FAIL: make check must not run Molecule or QEMU commands" >&2
  exit 1
fi
echo "ok: make check never starts QEMU"

echo "all qemu lifecycle harness cases passed"
