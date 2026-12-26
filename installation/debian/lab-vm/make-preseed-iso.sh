#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

ISO_URL="${ISO_URL:-https://deb.debian.org/debian/dists/trixie/main/installer-amd64/current/images/netboot/mini.iso}"
ISO_FILE="${ISO_FILE:-mini.iso}"
ISO_SHA256="${ISO_SHA256:-}"
ISO_MBR_FILE="${ISO_MBR_FILE:-/usr/lib/ISOLINUX/isohdpfx.bin}"
PRESEED_FILE="${PRESEED_FILE:-preseed.cfg}"
OUTPUT_ISO="${OUTPUT_ISO:-}"
CUSTOM_POST_INSTALL="${CUSTOM_POST_INSTALL:-custom-post-install.sh}"

require_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "ERROR: Required command not found: $1" >&2
    exit 1
  fi
}

for cmd in 7z awk cpio curl gzip mktemp sha256sum tr xorriso zcat; do
  require_cmd "$cmd"
done

if (( EUID == 0 )); then
  REPACK_WRAPPER=()
elif command -v fakeroot >/dev/null 2>&1; then
  REPACK_WRAPPER=(fakeroot --)
else
  echo "ERROR: Repacking the initrd requires root or fakeroot." >&2
  exit 1
fi

cd "$SCRIPT_DIR"

if [[ ! "$ISO_SHA256" =~ ^[A-Fa-f0-9]{64}$ ]]; then
  echo "ERROR: ISO_SHA256 must contain the verified SHA-256 digest for $ISO_FILE." >&2
  echo "Obtain it from the selected Debian image's signed checksum metadata." >&2
  exit 1
fi

if [[ ! -f "$PRESEED_FILE" ]]; then
  bash "${SCRIPT_DIR}/prepare-preseed.sh"
fi

if [[ ! -f "$PRESEED_FILE" ]]; then
  echo "ERROR: Missing preseed file: $PRESEED_FILE" >&2
  exit 1
fi

if [[ ! -f "$ISO_FILE" ]]; then
  if [[ -z "$ISO_URL" ]]; then
    echo "ERROR: ISO_FILE does not exist and ISO_URL is empty." >&2
    exit 1
  fi
  curl --fail --location --show-error -o "$ISO_FILE" "$ISO_URL"
fi

printf '%s  %s\n' "$ISO_SHA256" "$ISO_FILE" | sha256sum -c -
[[ -r "$ISO_MBR_FILE" ]] || {
  echo "ERROR: BIOS MBR template not found: $ISO_MBR_FILE (install syslinux-utils or set ISO_MBR_FILE)." >&2
  exit 1
}

preseed_value() {
  local pattern="$1"
  awk -v pattern="$pattern" '$0 ~ pattern {print $NF}' "$PRESEED_FILE" | tr -d '\r\n'
}

HOST="$(preseed_value '^d-i netcfg/get_hostname')"
USER="$(preseed_value '^d-i passwd/username')"
LOC="$(preseed_value '^d-i debian-installer/locale')"
KEY="$(preseed_value '^d-i keyboard-configuration/xkb-keymap')"

if [[ -z "$HOST" || -z "$USER" || -z "$LOC" || -z "$KEY" ]]; then
  echo "ERROR: Could not read hostname, username, locale or keymap from $PRESEED_FILE." >&2
  exit 1
fi

if [[ ! "$HOST" =~ ^[A-Za-z0-9][A-Za-z0-9.-]*$ ]]; then
  echo "ERROR: Invalid hostname in $PRESEED_FILE: $HOST" >&2
  exit 1
fi

if [[ ! "$USER" =~ ^[a-z][-a-z0-9_]*$ ]]; then
  echo "ERROR: Invalid username in $PRESEED_FILE: $USER" >&2
  exit 1
fi

if [[ ! "$LOC" =~ ^[A-Za-z0-9._@-]+$ ]]; then
  echo "ERROR: Invalid locale in $PRESEED_FILE: $LOC" >&2
  exit 1
fi

if [[ ! "$KEY" =~ ^[A-Za-z0-9._+-]+$ ]]; then
  echo "ERROR: Invalid keymap in $PRESEED_FILE: $KEY" >&2
  exit 1
fi

OUT="${OUTPUT_ISO:-debian-trixie-mini-${HOST}-${USER}-preseed.iso}"

T="$(mktemp -d)"
cleanup() {
  if [[ -n "${T:-}" && -d "$T" ]]; then
    rm -rf -- "$T"
  fi
}
trap cleanup EXIT

7z x -y -o"$T" "$ISO_FILE" >/dev/null
cp "$PRESEED_FILE" "$T/preseed.cfg"
cp "$PRESEED_FILE" "$T/preseed"
if [[ -f "$CUSTOM_POST_INSTALL" ]]; then
  cp "$CUSTOM_POST_INSTALL" "$T/custom-post-install.sh"
  chmod +x "$T/custom-post-install.sh"
fi
chmod 644 "$T/preseed.cfg" "$T/preseed"

mkdir -p "$T/initrdwork"

repack_initrd() {
  cd "$T/initrdwork"
  zcat ../initrd.gz | cpio -idm
  cp "$T/preseed.cfg" ./preseed.cfg
  cp "$T/preseed.cfg" ./preseed
  if [[ -f "$T/custom-post-install.sh" ]]; then
    cp "$T/custom-post-install.sh" ./custom-post-install.sh
  fi
  find . -print0 | cpio --null -o -H newc | gzip -9 > ../initrd.gz.new
  mv ../initrd.gz.new ../initrd.gz
}

if ((${#REPACK_WRAPPER[@]})); then
  T="$T" "${REPACK_WRAPPER[@]}" bash -c "set -euo pipefail; $(declare -f repack_initrd); repack_initrd"
else
  repack_initrd
fi
rm -rf -- "$T/initrdwork"

cat > "$T/txt.cfg" << EOF
default install
label install
	menu label ^Install
	kernel linux
	append auto=true priority=critical preseed/file=/preseed.cfg locale=$LOC keyboard-configuration/xkb-keymap=$KEY netcfg/choose_interface=auto initrd=initrd.gz
EOF

cat > "$T/isolinux.cfg" << EOF
path
prompt 0
timeout 1
include menu.cfg
default vesamenu.c32
EOF

mkdir -p "$T/boot/grub"
cat > "$T/boot/grub/grub.cfg" << EOF
set timeout=1
set default=0
menuentry 'Install' {
    linux    /linux auto=true priority=critical preseed/file=/preseed.cfg locale=$LOC keyboard-configuration/xkb-keymap=$KEY netcfg/choose_interface=auto
    initrd   /initrd.gz
}
EOF

rm -f -- "$OUT"
xorriso -as mkisofs -o "$OUT" -isohybrid-mbr "$ISO_MBR_FILE" -c boot.cat -b isolinux.bin -no-emul-boot -boot-load-size 4 -boot-info-table -eltorito-alt-boot -e boot/grub/efi.img -no-emul-boot -isohybrid-gpt-basdat -V DEBIAN_PRESEED -J -joliet-long -r "$T" >/dev/null

echo "DONE"
ls -lh -- "$OUT"
