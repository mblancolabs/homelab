#!/usr/bin/env bash
# Generic QEMU/KVM VM mechanics for the disposable-VM integration harness
# (GitHub issue #13). The Molecule playbooks beside this script are the
# lifecycle entry points; this file owns only the unsafe, non-role VM
# mechanics so they are shared, reviewed and unit-tested once:
#
#   - base image download with strict pinned SHA-512 verification (no
#     silently accepted replacement image, ever);
#   - runtime NoCloud seed ISO and ephemeral SSH key handling;
#   - booting a qcow2 overlay with KVM required (no silent TCG fallback);
#   - scoped, idempotent destroy that only removes a directory this script
#     marked as harness-owned (and canonically inside QVM_RUNTIME_BASE),
#     and refuses foreign or reused PIDs.
#
# Safety contract (see tests/integration/qemu/README.md):
#   - every generated path is validated to stay inside the scenario runtime
#     directory;
#   - boot marks the runtime directory with an ownership marker; destroy
#     removes a directory only after proving the marker and that the
#     directory's real path is inside the configured runtime base
#     (QVM_RUNTIME_BASE, the Molecule ephemeral directory in production);
#   - destroy only kills the PID recorded in that directory's qemu.pid
#     after proving the process is a qemu-system instance of this scenario,
#     and only treats teardown as successful once the process is gone;
#   - there is no fallback: missing tools, missing KVM, missing inputs and
#     digest mismatches fail with a clear error.
#
# The script is also sourced by tests/unit/test-qemu-lifecycle.sh, which
# exercises the functions directly with mocked commands. The QVM_* overrides
# below exist for those tests and for local debugging; production defaults
# never embed deployment-specific values.

set -euo pipefail

# Overridable tool and pseudo-filesystem locations (unit-test seams).
QVM_KVM_DEVICE="${QVM_KVM_DEVICE:-/dev/kvm}"
QVM_CURL_BIN="${QVM_CURL_BIN:-curl}"
QVM_SHA512SUM_BIN="${QVM_SHA512SUM_BIN:-sha512sum}"
QVM_QEMU_IMG_BIN="${QVM_QEMU_IMG_BIN:-qemu-img}"
QVM_QEMU_SYSTEM_BIN="${QVM_QEMU_SYSTEM_BIN:-qemu-system-x86_64}"
QVM_PYTHON3_BIN="${QVM_PYTHON3_BIN:-python3}"
QVM_PROC_BASE="${QVM_PROC_BASE:-/proc}"
QVM_ISO_TOOL="${QVM_ISO_TOOL:-}"
# Kill command (unit-test seam; the default is the shell builtin).
QVM_KILL_BIN="${QVM_KILL_BIN:-kill}"
# Stop wait-loop tuning (unit-test seams; production defaults unchanged).
QVM_STOP_TERM_WAIT_STEPS="${QVM_STOP_TERM_WAIT_STEPS:-20}"
QVM_STOP_KILL_WAIT_STEPS="${QVM_STOP_KILL_WAIT_STEPS:-10}"
QVM_STOP_SLEEP="${QVM_STOP_SLEEP:-0.5}"
# Marker proving a runtime directory was created by this harness. 'qvm
# boot' writes it; 'qvm destroy' refuses any directory without it.
QVM_OWNER_MARKER="homelab-qvm-runtime-v1"

qvm_log() {
	printf 'qvm: %s\n' "$*"
}

qvm_die() {
	printf 'ERROR (qvm): %s\n' "$*" >&2
	exit 1
}

qvm_require_cmd() {
	local name="$1"
	command -v "$name" >/dev/null 2>&1 ||
		qvm_die "required command '${name}' not found; install it and retry (failures are never silently skipped)"
}

# Accepts a regular file path, no symlink following needed here.
qvm_validate_test_path() {
	# Harness paths must be absolute, must not contain '..' segments and must
	# stay within a deliberately small character set so they can never be
	# smuggled through grep/kill/parse logic as control characters or globs.
	local p="${1-}"
	[[ "$p" == /* ]] || return 1
	[[ "$p" =~ ^[A-Za-z0-9/._-]+$ ]] || return 1
	local part
	local IFS='/'
	read -r -a _qvm_parts <<< "$p"
	for part in "${_qvm_parts[@]}"; do
		[[ "$part" == ".." ]] && return 1
	done
	return 0
}

qvm_validate_scenario_name() {
	[[ "${1-}" =~ ^[a-z0-9][a-z0-9-]{0,62}$ ]] || return 1
	return 0
}

qvm_is_under() {
	local parent="$1" child="$2"
	qvm_validate_test_path "$parent" || return 1
	qvm_validate_test_path "$child" || return 1
	[[ "$child" == "$parent" || "$child" == "$parent"/* ]]
}

qvm_assert_under() {
	qvm_is_under "$1" "$2" ||
		qvm_die "path '$2' is not inside the scenario runtime directory '$1'; refusing to continue"
}

qvm_pid_alive() {
	local pid="$1"
	[[ "$pid" =~ ^[0-9]+$ ]] || return 1
	[[ -d "${QVM_PROC_BASE}/${pid}" ]]
}

# Prints the process arguments of a PID, one per line.
qvm_pid_cmdline() {
	local pid="$1"
	[[ "$pid" =~ ^[0-9]+$ ]] || return 1
	[[ -r "${QVM_PROC_BASE}/${pid}/cmdline" ]] || return 1
	tr '\0' '\n' <"${QVM_PROC_BASE}/${pid}/cmdline"
}

# True when the PID is a qemu-system process whose command line references
# the given scenario runtime directory. Anything else (a reused PID running
# an unrelated binary, another scenario's VM, a foreign VM) is rejected so
# destroy can never kill a process it does not own.
qvm_pid_owned_by_scenario() {
	local pid="$1" runtime="$2"
	local argv0 arg found=0
	argv0="$(qvm_pid_cmdline "$pid" | head -n1)" || return 1
	[[ -n "$argv0" ]] || return 1
	case "$(basename -- "$argv0")" in
	qemu-system-*) ;;
	*) return 1 ;;
	esac
	# Substring match is safe: validated runtime paths contain only
	# [A-Za-z0-9/._-], so they cannot act as glob patterns here.
	while IFS= read -r arg; do
		if [[ "$arg" == *"$runtime/"* ]]; then
			found=1
			break
		fi
	done < <(qvm_pid_cmdline "$pid")
	[[ "$found" -eq 1 ]]
}

# Strictly verifies (and caches) a base image against a pinned SHA-512
# digest. Usage: image-verify <url> <sha512> <cache-file>.
cmd_image_verify() {
	[ $# -eq 3 ] || qvm_die "usage: qvm image-verify <url> <sha512> <cache-file>"
	local url="$1" expected="$2" cache="$3" actual tmp
	local url_re='^https://[A-Za-z0-9./_~:?=&-]+$'
	[[ "$url" =~ $url_re ]] ||
		qvm_die "image url must be a plain https URL (got '${url}')"
	expected="$(printf '%s' "$expected" | tr 'A-F' 'a-f')"
	[[ "$expected" =~ ^[0-9a-f]{128}$ ]] ||
		qvm_die "image digest must be a 128-character hexadecimal SHA-512 value"
	qvm_validate_test_path "$cache" ||
		qvm_die "cache path '${cache}' is not a valid harness path"
	if [[ -e "$cache" ]]; then
		[[ -f "$cache" && -r "$cache" ]] ||
			qvm_die "cached image '${cache}' exists but is not a readable regular file"
		actual="$("$QVM_SHA512SUM_BIN" -- "$cache" | cut -d' ' -f1)"
		if [[ "$actual" == "$expected" ]]; then
			qvm_log "cached image matches the pinned digest: ${cache}"
			return 0
		fi
		qvm_die "cached image digest mismatch for '${cache}': refusing to reuse or silently replace it; remove the file manually after reviewing why it changed"
	fi
	qvm_require_cmd "$QVM_CURL_BIN"
	qvm_require_cmd "$QVM_SHA512SUM_BIN"
	mkdir -p -- "$(dirname -- "$cache")"
	tmp="${cache}.download.$$"
	qvm_log "downloading ${url}"
	"$QVM_CURL_BIN" --fail --location --retry 3 --retry-delay 5 \
		--output "$tmp" -- "$url"
	actual="$("$QVM_SHA512SUM_BIN" -- "$tmp" | cut -d' ' -f1)"
	if [[ "$actual" != "$expected" ]]; then
		rm -f -- "$tmp"
		qvm_die "downloaded image digest mismatch: refusing to create the VM (expected ${expected}, got ${actual})"
	fi
	mv -f -- "$tmp" "$cache"
	chmod 0444 -- "$cache"
	qvm_log "verified and cached image: ${cache}"
}

# Requires a usable KVM accelerator. There is intentionally no TCG fallback:
# a slow software emulation silently changing test semantics is worse than a
# clear failure. Usage: check-kvm [device].
cmd_check_kvm() {
	local dev="${QVM_KVM_DEVICE:-/dev/kvm}"
	if [[ ! -e "$dev" ]]; then
		qvm_die "KVM device '${dev}' does not exist; KVM is required and a silent TCG fallback is not permitted"
	fi
	if [[ ! -r "$dev" || ! -w "$dev" ]]; then
		qvm_die "KVM device '${dev}' is not readable/writable by this user; add the user to the kvm group; KVM is required and a silent TCG fallback is not permitted"
	fi
	qvm_log "KVM device '${dev}' is usable"
}

# Builds the runtime NoCloud seed ISO for the ephemeral guest user.
# Usage: seed-iso <runtime-dir> <pubkey-file> <guest-user> <instance-name>.
cmd_seed_iso() {
	[ $# -eq 4 ] || qvm_die "usage: qvm seed-iso <runtime-dir> <pubkey-file> <guest-user> <instance-name>"
	local runtime="$1" pubkey_file="$2" guest_user="$3" instance_name="$4"
	local pubkey tool
	qvm_validate_test_path "$runtime" ||
		qvm_die "runtime dir '${runtime}' is not a valid harness path"
	[[ -d "$runtime" && ! -L "$runtime" ]] ||
		qvm_die "runtime dir '${runtime}' must be an existing scenario-owned directory"
	qvm_assert_under "$runtime" "$runtime/user-data"
	qvm_assert_under "$runtime" "$runtime/meta-data"
	qvm_assert_under "$runtime" "$runtime/seed.iso"
	[[ "$guest_user" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] ||
		qvm_die "guest user '${guest_user}' is not a valid Linux user name"
	[[ "$guest_user" != "root" ]] ||
		qvm_die "the test guest user must not be root"
	qvm_validate_scenario_name "$instance_name" ||
		qvm_die "instance name '${instance_name}' is not a valid scenario name"
	[[ -f "$pubkey_file" && -r "$pubkey_file" ]] ||
		qvm_die "ephemeral public key file '${pubkey_file}' is missing or unreadable"
	pubkey="$(head -n 1 -- "$pubkey_file")"
	[[ "$pubkey" =~ ^(ssh-(ed25519|rsa)|ecdsa-sha2-nistp[0-9]+|sk-[A-Za-z0-9@.-]+)[[:space:]][A-Za-z0-9+/=]+([[:space:]][^[:space:]].*)?$ ]] ||
		qvm_die "the first line of '${pubkey_file}' is not a recognized SSH public key"

	(
		umask 077
		cat >"$runtime/user-data" <<EOF
#cloud-config
# Generated at runtime by the disposable-VM test harness. This grants the
# ephemeral test user noninteractive sudo inside a disposable guest only;
# it is unrelated to ADR-012's human passworded-sudo administration path.
users:
  - name: ${guest_user}
    gecos: Disposable test automation user
    shell: /bin/bash
    sudo: "ALL=(ALL) NOPASSWD:ALL"
    lock_passwd: true
    ssh_authorized_keys:
      - ${pubkey}
ssh_pwauth: false
EOF
		cat >"$runtime/meta-data" <<EOF
instance-id: ${instance_name}
local-hostname: ${instance_name}
EOF
	)

	if [[ -n "$QVM_ISO_TOOL" ]]; then
		tool="$QVM_ISO_TOOL"
	else
		tool=""
		local candidate
		for candidate in xorriso genisoimage mkisofs cloud-localds; do
			if command -v "$candidate" >/dev/null 2>&1; then
				tool="$candidate"
				break
			fi
		done
	fi
	[[ -n "$tool" ]] ||
		qvm_die "no ISO builder found; install xorriso, genisoimage, mkisofs or cloud-localds (failures are never silently skipped)"
	case "$tool" in
	xorriso)
		(umask 077 && cd -- "$runtime" &&
			xorriso -as mkisofs -quiet -J -r -V cidata \
				-o seed.iso user-data meta-data) ||
			qvm_die "xorriso failed to build the NoCloud seed ISO"
		;;
	genisoimage | mkisofs)
		(umask 077 && cd -- "$runtime" &&
			"$tool" -quiet -J -r -V cidata -o seed.iso user-data meta-data) ||
			qvm_die "${tool} failed to build the NoCloud seed ISO"
		;;
	cloud-localds)
		(umask 077 && cd -- "$runtime" &&
			cloud-localds seed.iso user-data meta-data) ||
			qvm_die "cloud-localds failed to build the NoCloud seed ISO"
		;;
	*)
		# QVM_ISO_TOOL is a test-only seam: run the override directly with
		# the same relative arguments so mocks behave like real tools.
		if [[ -n "$QVM_ISO_TOOL" ]]; then
			(umask 077 && cd -- "$runtime" &&
				"$QVM_ISO_TOOL" -o seed.iso user-data meta-data) ||
				qvm_die "${tool} failed to build the NoCloud seed ISO"
		else
			qvm_die "unsupported ISO tool '${tool}'"
		fi
		;;
	esac
	[[ -f "$runtime/seed.iso" ]] ||
		qvm_die "the seed ISO was not created at '${runtime}/seed.iso'"
	qvm_log "built NoCloud seed ISO: ${runtime}/seed.iso"
}

# Creates a fresh qcow2 overlay on top of the verified cached base image.
# The cached base image is never booted directly and never modified.
# Usage: overlay-create <base-image> <overlay> <size>.
cmd_overlay_create() {
	[ $# -eq 3 ] || qvm_die "usage: qvm overlay-create <base-image> <overlay> <size>"
	local base="$1" overlay="$2" size="$3"
	qvm_validate_test_path "$base" || qvm_die "base image path is not a valid harness path"
	qvm_validate_test_path "$overlay" || qvm_die "overlay path is not a valid harness path"
	[[ "$size" =~ ^[0-9]+[KMGT]?$ ]] || qvm_die "disk size '${size}' must be a qemu-img size value such as 10G"
	[[ -f "$base" ]] || qvm_die "base image '${base}' does not exist; run image-verify first"
	[[ ! -e "$overlay" ]] || qvm_die "overlay '${overlay}' already exists; refusing to overwrite (run destroy first)"
	qvm_require_cmd "$QVM_QEMU_IMG_BIN"
	"$QVM_QEMU_IMG_BIN" create -f qcow2 -b "$base" -F qcow2 -- "$overlay" >/dev/null ||
		qvm_die "qemu-img failed to create the overlay"
	if [[ "$size" != "" ]]; then
		"$QVM_QEMU_IMG_BIN" resize "$overlay" "$size" >/dev/null ||
			qvm_die "qemu-img failed to resize the overlay"
	fi
	qvm_log "created overlay ${overlay} (${size}) on ${base}"
}

# Allocates a free loopback TCP port for the SSH forward. A tiny race
# between allocation and QEMU binding is documented and acceptable for a
# single local test VM; QEMU fails loudly if the port is taken meanwhile.
cmd_alloc_port() {
	qvm_require_cmd "$QVM_PYTHON3_BIN"
	local port
	port="$("$QVM_PYTHON3_BIN" -c 'import socket
s = socket.socket()
s.bind(("127.0.0.1", 0))
print(s.getsockname()[1])
s.close()')" ||
		qvm_die "failed to allocate a free loopback port"
	[[ "$port" =~ ^[0-9]+$ ]] || qvm_die "port allocator returned a non-numeric value"
	printf '%s\n' "$port"
}

# Boots the disposable guest. Usage:
#   boot --runtime <dir> --name <scenario> --overlay <qcow2> --seed <iso>
#        --port <n> [--memory <mib>] [--vcpus <n>]
cmd_boot() {
	local runtime="" name="" overlay="" seed="" port="" memory="1024" vcpus="2"
	while [ $# -gt 0 ]; do
		case "$1" in
		--runtime)
			runtime="$2"
			shift 2
			;;
		--name)
			name="$2"
			shift 2
			;;
		--overlay)
			overlay="$2"
			shift 2
			;;
		--seed)
			seed="$2"
			shift 2
			;;
		--port)
			port="$2"
			shift 2
			;;
		--memory)
			memory="$2"
			shift 2
			;;
		--vcpus)
			vcpus="$2"
			shift 2
			;;
		*)
			qvm_die "unknown boot argument '${1}'"
			;;
		esac
	done
	[[ -n "$runtime" && -n "$name" && -n "$overlay" && -n "$seed" && -n "$port" ]] ||
		qvm_die "usage: qvm boot --runtime <dir> --name <scenario> --overlay <qcow2> --seed <iso> --port <n> [--memory <mib>] [--vcpus <n>]"
	qvm_validate_scenario_name "$name" || qvm_die "invalid instance name '${name}'"
	qvm_validate_test_path "$runtime" || qvm_die "runtime dir is not a valid harness path"
	[[ -d "$runtime" && ! -L "$runtime" ]] || qvm_die "runtime dir '${runtime}' must be an existing scenario-owned directory"
	qvm_assert_under "$runtime" "$overlay"
	qvm_assert_under "$runtime" "$seed"
	local pidfile="$runtime/qemu.pid"
	local monitor="$runtime/monitor.sock"
	local console="$runtime/console.log"
	qvm_assert_under "$runtime" "$pidfile"
	qvm_assert_under "$runtime" "$monitor"
	qvm_assert_under "$runtime" "$console"
	# Mark the runtime directory as harness-owned. destroy refuses any
	# directory this script has not marked, so an unrelated directory can
	# never be recursively removed by a mistaken destroy argument.
	printf '%s\n' "${QVM_OWNER_MARKER}" >"$runtime/qvm-owner"
	local port_re='^[0-9]+$'
	if ! [[ "$port" =~ $port_re ]] || [ "$port" -lt 1 ] || [ "$port" -gt 65535 ]; then
		qvm_die "port '${port}' must be an integer between 1 and 65535"
	fi
	[[ "$memory" =~ ^[0-9]+$ ]] || qvm_die "memory '${memory}' must be an integer number of MiB"
	local vcpus_re='^[0-9]+$'
	if ! [[ "$vcpus" =~ $vcpus_re ]] || [ "$vcpus" -lt 1 ]; then
		qvm_die "vcpus '${vcpus}' must be a positive integer"
	fi
	[[ -f "$overlay" ]] || qvm_die "overlay '${overlay}' does not exist; run overlay-create first"
	[[ -f "$seed" ]] || qvm_die "seed ISO '${seed}' does not exist; run seed-iso first"
	cmd_check_kvm
	qvm_require_cmd "$QVM_QEMU_SYSTEM_BIN"
	rm -f -- "$pidfile" "$monitor" "$console"

	local -a qemu_args=(
		-accel kvm
		-name "homelab-test-${name}"
		-m "$memory"
		-smp "$vcpus"
		-cpu host
		-drive "file=${overlay},if=virtio,format=qcow2"
		-drive "file=${seed},if=ide,media=cdrom,readonly=on,format=raw"
		-nic "user,model=virtio-net-pci,hostfwd=tcp:127.0.0.1:${port}-:22"
		-display none
		-serial "file:${console}"
		-monitor "unix:${monitor},server,nowait"
		-pidfile "$pidfile"
		-daemonize
	)
	qvm_log "booting guest '${name}' with SSH forwarded to 127.0.0.1:${port}"
	"$QVM_QEMU_SYSTEM_BIN" "${qemu_args[@]}" ||
		qvm_die "qemu-system failed to boot the guest (see ${console})"
	[[ -f "$pidfile" ]] || qvm_die "qemu did not write its PID file '${pidfile}'"
	local pid
	pid="$(cat -- "$pidfile")"
	[[ "$pid" =~ ^[0-9]+$ ]] || qvm_die "PID file '${pidfile}' does not contain a PID"
	qvm_pid_alive "$pid" ||
		qvm_die "qemu process ${pid} is not running right after boot"
	qvm_pid_owned_by_scenario "$pid" "$runtime" ||
		qvm_die "qemu process ${pid} does not reference this scenario's runtime directory; refusing to continue"
	qvm_log "guest '${name}' running as PID ${pid}"
	printf '%s\n' "$port" >"$runtime/port"
}

# Stops (if needed) the recorded VM process. Never follows broad process
# patterns; only the exact recorded PID, and only after ownership proof.
# A failed signal is never treated as success: teardown succeeds only once
# the process is confirmed gone, so the caller never deletes runtime state
# behind a still-running VM. Ownership is revalidated immediately before
# the SIGKILL fallback: the PID may have exited and been reused during the
# SIGTERM wait, and a reused PID is never signaled.
qvm_stop_pid() {
	local pid="$1" runtime="$2"
	if ! qvm_pid_alive "$pid"; then
		return 0
	fi
	if ! "$QVM_KILL_BIN" -TERM "$pid" 2>/dev/null; then
		# The signal may have failed in a benign race (the process
		# exited just now) or because it cannot be signaled (EPERM).
		# Only a confirmed exit counts as success.
		if qvm_pid_alive "$pid"; then
			qvm_log "SIGTERM to process ${pid} failed and the process is still running; refusing to treat teardown as successful"
			return 1
		fi
		return 0
	fi
	local step=0
	while [ "$step" -lt "$QVM_STOP_TERM_WAIT_STEPS" ]; do
		qvm_pid_alive "$pid" || return 0
		sleep "$QVM_STOP_SLEEP"
		step=$((step + 1))
	done
	if ! qvm_pid_owned_by_scenario "$pid" "$runtime"; then
		qvm_log "recorded PID ${pid} changed identity during the SIGTERM wait (reused or foreign process); refusing to send SIGKILL"
		return 1
	fi
	"$QVM_KILL_BIN" -KILL "$pid" 2>/dev/null || true
	step=0
	while [ "$step" -lt "$QVM_STOP_KILL_WAIT_STEPS" ]; do
		qvm_pid_alive "$pid" || return 0
		sleep "$QVM_STOP_SLEEP"
		step=$((step + 1))
	done
	qvm_log "process ${pid} did not terminate after SIGTERM and SIGKILL"
	return 1
}

# Destroys exactly one scenario's VM and runtime state. Idempotent: a
# missing runtime directory is a successful no-op. Fail-closed refusals:
#   - QVM_RUNTIME_BASE unset, or the directory's canonical (real) path not
#     a proper subdirectory of it;
#   - a directory without the harness ownership marker written by
#     'qvm boot', so an unrelated directory can never be removed;
#   - a recorded PID without ownership proof (not a qemu-system process of
#     this scenario's runtime directory: foreign or reused PID).
# Usage: destroy <runtime-dir>.
cmd_destroy() {
	[ $# -eq 1 ] || qvm_die "usage: qvm destroy <runtime-dir>"
	local runtime="$1" pidfile pid
	qvm_validate_test_path "$runtime" ||
		qvm_die "runtime dir '${runtime}' is not a valid harness path"
	[[ "$runtime" != "/" ]] ||
		qvm_die "refusing to destroy the filesystem root"
	[[ -n "${QVM_RUNTIME_BASE:-}" ]] ||
		qvm_die "QVM_RUNTIME_BASE is not set; destroy requires the expected Molecule ephemeral directory as the containment base and fails closed without it"
	if [[ ! -e "$runtime" ]]; then
		qvm_log "nothing to destroy: '${runtime}' does not exist"
		return 0
	fi
	[[ -d "$runtime" && ! -L "$runtime" ]] ||
		qvm_die "refusing to destroy '${runtime}': not a real directory (symlink or other file type)"
	local runtime_canon base_canon
	runtime_canon="$(realpath -e -- "$runtime")" ||
		qvm_die "cannot resolve the real path of '${runtime}'"
	base_canon="$(realpath -e -- "${QVM_RUNTIME_BASE}")" ||
		qvm_die "cannot resolve the real path of QVM_RUNTIME_BASE '${QVM_RUNTIME_BASE}'"
	qvm_is_under "$base_canon" "$runtime_canon" ||
		qvm_die "refusing to destroy '${runtime}': its real path is not inside the expected runtime base '${QVM_RUNTIME_BASE}'"
	if [[ "$runtime_canon" == "$base_canon" ]]; then
		qvm_die "refusing to destroy '${runtime}': it is the runtime base itself, not a scenario runtime directory"
	fi
	local marker="$runtime/qvm-owner"
	[[ -f "$marker" && ! -L "$marker" && -r "$marker" ]] ||
		qvm_die "refusing to destroy '${runtime}': no harness ownership marker; only a directory created by 'qvm boot' may be removed"
	[[ "$(head -n 1 -- "$marker")" == "${QVM_OWNER_MARKER}" ]] ||
		qvm_die "refusing to destroy '${runtime}': unexpected ownership marker content; investigate '${marker}' manually"
	pidfile="$runtime/qemu.pid"
	if [[ -e "$pidfile" ]]; then
		[[ -f "$pidfile" && -r "$pidfile" ]] ||
			qvm_die "refusing to destroy '${runtime}': PID file '${pidfile}' is not a readable regular file"
		pid="$(cat -- "$pidfile")"
		[[ "$pid" =~ ^[0-9]+$ ]] ||
			qvm_die "refusing to destroy '${runtime}': PID file '${pidfile}' does not contain a PID"
		if qvm_pid_alive "$pid"; then
			if ! qvm_pid_owned_by_scenario "$pid" "$runtime"; then
				qvm_die "refusing to destroy '${runtime}': recorded PID ${pid} is not this scenario's qemu process (foreign or reused PID); investigate '${pidfile}' manually"
			fi
			qvm_stop_pid "$pid" "$runtime" ||
				qvm_die "the VM process ${pid} did not terminate; runtime state in '${runtime}' is left intact"
			qvm_log "stopped VM process ${pid}"
		else
			qvm_log "recorded PID ${pid} is no longer running; cleaning up stale state"
		fi
		rm -f -- "$pidfile"
	fi
	# rm -rf on the scenario-owned runtime directory never follows symlinks
	# found inside it, so attacker-planted links cannot escape the directory.
	rm -rf -- "$runtime"
	qvm_log "destroyed '${runtime}'"
}

cmd_validate_scenario() {
	[ $# -eq 1 ] || qvm_die "usage: qvm validate-scenario <name>"
	qvm_validate_scenario_name "$1" ||
		qvm_die "scenario name '${1}' must match ^[a-z0-9][a-z0-9-]{0,62}\$"
	qvm_log "scenario name '${1}' is valid"
}

qvm_usage() {
	cat <<'EOF'
usage: qvm <command> [args]

commands:
  image-verify <url> <sha512> <cache-file>
  check-kvm
  seed-iso <runtime-dir> <pubkey-file> <guest-user> <instance-name>
  overlay-create <base-image> <overlay> <size>
  alloc-port
  boot --runtime <dir> --name <scenario> --overlay <qcow2> --seed <iso>
       --port <n> [--memory <mib>] [--vcpus <n>]
  destroy <runtime-dir>
  validate-scenario <name>
EOF
}

qvm_main() {
	[ $# -ge 1 ] || {
		qvm_usage >&2
		exit 1
	}
	local cmd="$1"
	shift
	case "$cmd" in
	image-verify) cmd_image_verify "$@" ;;
	check-kvm) cmd_check_kvm "$@" ;;
	seed-iso) cmd_seed_iso "$@" ;;
	overlay-create) cmd_overlay_create "$@" ;;
	alloc-port) cmd_alloc_port "$@" ;;
	boot) cmd_boot "$@" ;;
	destroy) cmd_destroy "$@" ;;
	validate-scenario) cmd_validate_scenario "$@" ;;
	help | -h | --help) qvm_usage ;;
	*)
		qvm_usage >&2
		qvm_die "unknown command '${cmd}'"
		;;
	esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
	qvm_main "$@"
fi
