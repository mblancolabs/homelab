#!/usr/bin/env bash
set -euo pipefail

# Start the disposable Debian lab VM under QEMU/KVM.
#
# Every deployment-specific value comes from the environment or a command line
# option; nothing machine-specific is baked in. Run with --help for details.

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

QEMU_BIN="${QEMU_BIN:-qemu-system-x86_64}"
QEMU_IMG_BIN="${QEMU_IMG_BIN:-qemu-img}"

DISK_IMAGE="${DISK_IMAGE:-${SCRIPT_DIR}/lab-vm.qcow2}"
OVMF_VARS_FILE="${OVMF_VARS_FILE:-${SCRIPT_DIR}/lab-vm-OVMF_VARS.fd}"
OVMF_CODE_FILE="${OVMF_CODE_FILE:-/usr/share/OVMF/OVMF_CODE_4M.fd}"
VM_MEMORY="${VM_MEMORY:-4096}"
VM_CPUS="${VM_CPUS:-4}"
SSH_PORT="${SSH_PORT:-2222}"
SSH_BIND="${SSH_BIND:-127.0.0.1}"
DISPLAY_MODE="${DISPLAY_MODE:-gtk}"
VNC_DISPLAY="${VNC_DISPLAY:-:1}"
INSTALL_ISO="${INSTALL_ISO:-}"
DISK_SIZE="${DISK_SIZE:-32G}"
FORCE_TCG="${FORCE_TCG:-0}"
CREATE_STORAGE=0
DAEMONIZE=0
EXTRA_ARGS=()

usage() {
  cat <<EOF
Usage: $(basename "$0") [options] [-- extra qemu arguments]

Start the disposable lab VM from its installed disk image.

Options:
  --image PATH       qcow2 disk image (default: $DISK_IMAGE)
  --vars PATH        per-VM UEFI variable store (default: $OVMF_VARS_FILE)
  --code PATH        UEFI firmware code (default: $OVMF_CODE_FILE)
  --memory MB        guest memory in megabytes (default: $VM_MEMORY)
  --cpus N           guest virtual CPUs (default: $VM_CPUS)
  --port N           host port forwarded to guest SSH (default: $SSH_PORT)
  --bind ADDR        address for the SSH forward and VNC (default: $SSH_BIND)
  --display MODE     gtk (default), none, or vnc
  --vnc [DISPLAY]    shorthand for --display vnc, optional DISPLAY (default $VNC_DISPLAY)
  --headless         shorthand for --display none
  --daemonize        run QEMU in the background (requires --headless or --vnc)
  --create           create the disk image and copy the UEFI variable store if missing
  --install ISO      boot the preseed ISO instead of the disk (see warning below)
  --tcg              force software emulation (very slow; for hosts without /dev/kvm)
  -h, --help         show this help

WARNING: --install attaches the preseed ISO, which re-arms the unattended
installer on every boot and repartitions the target disk. Use it only to
(re)build a disposable image, and only with an empty or expendable disk.

The environment variables DISK_IMAGE, OVMF_VARS_FILE, OVMF_CODE_FILE,
VM_MEMORY, VM_CPUS, SSH_PORT, SSH_BIND, DISPLAY_MODE, VNC_DISPLAY,
INSTALL_ISO, DISK_SIZE and FORCE_TCG provide the same settings. Options take
precedence over environment variables.

Examples:
  $(basename "$0") --create --install ./<PRESEED_ISO>   # new VM: storage + unattended install
  $(basename "$0")                                      # start the installed VM
  $(basename "$0") --headless                           # SSH only
  $(basename "$0") --vnc :2 --port 2223                 # second VM beside the first
EOF
}

die() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 1
}

warn() {
  printf 'WARNING: %s\n' "$*" >&2
}

need_value() {
  [[ $# -ge 2 && -n "$2" ]] || die "Option $1 requires a value."
}

port_in_use() {
  local port="$1"
  command -v ss >/dev/null 2>&1 || return 1
  ss -Hltn 2>/dev/null | awk -v p=":$port" '
    { n = split($4, a, ":"); if (a[n] == substr(p, 2)) found = 1 }
    END { exit(found ? 0 : 1) }'
}

detect_accel() {
  if (( FORCE_TCG )); then
    warn "Forcing software emulation (TCG); installation and boot will be very slow."
    ACCEL_ARGS=('-machine' 'q35,accel=tcg' '-cpu' 'max')
    return
  fi
  if [[ -r /dev/kvm && -w /dev/kvm ]]; then
    ACCEL_ARGS=('-machine' 'q35,accel=kvm' '-cpu' 'host')
    return
  fi
  warn "/dev/kvm is not readable and writable by $(id -un)."
  warn "Add the user to the kvm group (sudo usermod -aG kvm <user>, then newgrp kvm or re-login)."
  warn "Falling back to software emulation (TCG); this is very slow."
  ACCEL_ARGS=('-machine' 'q35,accel=tcg' '-cpu' 'max')
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --image)     need_value "$@"; DISK_IMAGE="$2"; shift 2 ;;
    --vars)      need_value "$@"; OVMF_VARS_FILE="$2"; shift 2 ;;
    --code)      need_value "$@"; OVMF_CODE_FILE="$2"; shift 2 ;;
    --memory)    need_value "$@"; VM_MEMORY="$2"; shift 2 ;;
    --cpus)      need_value "$@"; VM_CPUS="$2"; shift 2 ;;
    --port)      need_value "$@"; SSH_PORT="$2"; shift 2 ;;
    --bind)      need_value "$@"; SSH_BIND="$2"; shift 2 ;;
    --display)   need_value "$@"; DISPLAY_MODE="$2"; shift 2 ;;
    --vnc)
      DISPLAY_MODE=vnc
      if [[ $# -ge 2 && "$2" != --* ]]; then VNC_DISPLAY="$2"; shift 2; else shift; fi
      ;;
    --headless)  DISPLAY_MODE=none; shift ;;
    --daemonize) DAEMONIZE=1; shift ;;
    --create)    CREATE_STORAGE=1; shift ;;
    --install)   need_value "$@"; INSTALL_ISO="$2"; shift 2 ;;
    --tcg)       FORCE_TCG=1; shift ;;
    -h|--help)   usage; exit 0 ;;
    --)          shift; EXTRA_ARGS=("$@"); break ;;
    *)           die "Unknown option: $1 (see --help)" ;;
  esac
done

[[ -n "$VM_MEMORY" && "$VM_MEMORY" =~ ^[0-9]+$ ]] || die "VM_MEMORY must be a number of megabytes."
[[ -n "$VM_CPUS" && "$VM_CPUS" =~ ^[1-9][0-9]*$ ]] || die "VM_CPUS must be a positive integer."
if [[ ! "$SSH_PORT" =~ ^[0-9]+$ ]] || \
   (( SSH_PORT < 1 || SSH_PORT > 65535 )); then
  die "SSH_PORT must be a TCP port between 1 and 65535."
fi
[[ "$DISPLAY_MODE" =~ ^(gtk|none|vnc)$ ]] || die "DISPLAY_MODE must be gtk, none or vnc."
[[ "$VNC_DISPLAY" =~ ^:[0-9]+$ ]] || die "VNC_DISPLAY must look like :1 (a display number prefixed by a colon)."

command -v "$QEMU_BIN" >/dev/null 2>&1 || die "Required command not found: $QEMU_BIN"
[[ -r "$OVMF_CODE_FILE" ]] || die "UEFI firmware code not found: $OVMF_CODE_FILE (install the ovmf package or use --code)."

if (( DAEMONIZE )) && [[ "$DISPLAY_MODE" == gtk ]]; then
  die "--daemonize needs --headless or --vnc; a GTK window requires the foreground."
fi

if (( CREATE_STORAGE )); then
  OVMF_VARS_SOURCE="${OVMF_VARS_SOURCE:-${OVMF_CODE_FILE/OVMF_CODE/OVMF_VARS}}"
  mkdir -p -- "$(dirname -- "$DISK_IMAGE")" "$(dirname -- "$OVMF_VARS_FILE")"
  if [[ ! -e "$DISK_IMAGE" ]]; then
    command -v "$QEMU_IMG_BIN" >/dev/null 2>&1 || die "Required command not found: $QEMU_IMG_BIN"
    "$QEMU_IMG_BIN" create -f qcow2 "$DISK_IMAGE" "$DISK_SIZE"
    CREATED_NEW_DISK=1
  fi
  if [[ ! -e "$OVMF_VARS_FILE" ]]; then
    [[ -r "$OVMF_VARS_SOURCE" ]] || die "UEFI variable store template not found: $OVMF_VARS_SOURCE"
    cp -- "$OVMF_VARS_SOURCE" "$OVMF_VARS_FILE"
  fi
fi

if [[ -n "${CREATED_NEW_DISK:-}" && -z "$INSTALL_ISO" ]]; then
  die "Created a new empty disk: $DISK_IMAGE
Re-run with --install <PRESEED_ISO> to run the unattended installation on it."
fi

[[ -f "$DISK_IMAGE" ]] || die "Disk image not found: $DISK_IMAGE (use --create for a new disposable VM)."
[[ -f "$OVMF_VARS_FILE" ]] || die "UEFI variable store not found: $OVMF_VARS_FILE (use --create, or copy a per-VM OVMF_VARS file)."

port_in_use "$SSH_PORT" && die "Host port $SSH_PORT is already in use. Use --port with a free port, or stop the other VM."

detect_accel

QEMU_ARGS=(
  "$QEMU_BIN"
  "${ACCEL_ARGS[@]}"
  -smp "$VM_CPUS"
  -m "$VM_MEMORY"
  -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE_FILE"
  -drive "if=pflash,format=raw,file=$OVMF_VARS_FILE"
  -drive "file=$DISK_IMAGE,format=qcow2,if=virtio"
  -nic "user,model=virtio-net-pci,hostfwd=tcp:${SSH_BIND}:${SSH_PORT}-:22"
)

case "$DISPLAY_MODE" in
  gtk)  QEMU_ARGS+=(-display gtk) ;;
  none) QEMU_ARGS+=(-display none) ;;
  vnc)  QEMU_ARGS+=(-display none -vnc "${SSH_BIND}${VNC_DISPLAY}") ;;
esac

if [[ -n "$INSTALL_ISO" ]]; then
  [[ -r "$INSTALL_ISO" ]] || die "Preseed ISO not found: $INSTALL_ISO"
  warn "Booting the preseed ISO: the unattended installer will REPARTITION $DISK_IMAGE."
  warn "QEMU will exit at the installer reboot (-no-reboot). Start again without --install."
  QEMU_ARGS+=(-cdrom "$INSTALL_ISO" -no-reboot)
fi

(( DAEMONIZE )) && QEMU_ARGS+=(-daemonize)

printf 'Disk image: %s\n' "$DISK_IMAGE"
printf 'UEFI vars:  %s\n' "$OVMF_VARS_FILE"
printf 'SSH:        ssh -p %s <user>@%s\n' "$SSH_PORT" "$SSH_BIND"
[[ "$DISPLAY_MODE" == vnc ]] && printf 'VNC:        %s%s (viewer port 59%s)\n' "$SSH_BIND" "$VNC_DISPLAY" "${VNC_DISPLAY#:}"
printf 'Command:    '
printf '%q ' "${QEMU_ARGS[@]}" "${EXTRA_ARGS[@]}"
printf '\n\n'

exec "${QEMU_ARGS[@]}" "${EXTRA_ARGS[@]}"
