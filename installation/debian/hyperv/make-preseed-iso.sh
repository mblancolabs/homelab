#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PRESEED_SCRIPT="${SCRIPT_DIR}/prepare-preseed.sh"
PRESEED_CFG="${SCRIPT_DIR}/preseed.cfg"
PRESEED_CONF="${SCRIPT_DIR}/preseed.conf"
PRESEED_CONF_EX="${SCRIPT_DIR}/preseed.conf.example"
ISO_DIR="${SCRIPT_DIR}"
WORKDIR="$(mktemp -d -t debian-iso.XXXXXX)"
trap 'rm -rf "$WORKDIR"' EXIT

cd "$SCRIPT_DIR"

echo "==> Checking dependencies"
for cmd in curl wget xorriso sha256sum sed awk grep; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "ERROR: Missing required tool: $cmd" >&2
    exit 1
  fi
done

# Ensure preseed.cfg exists
if [[ ! -f "$PRESEED_CFG" ]]; then
  echo "==> preseed.cfg not found. Generating via prepare-preseed.sh"
  if [[ ! -x "$PRESEED_SCRIPT" ]]; then
    chmod +x "$PRESEED_SCRIPT"
  fi
  if [[ ! -f "$PRESEED_CONF" && -f "$PRESEED_CONF_EX" ]]; then
    echo "NOTE: No preseed.conf found. Using defaults/env overrides. Create preseed.conf for customization."
  fi
  "$PRESEED_SCRIPT"
fi

if [[ ! -f "$PRESEED_CFG" ]]; then
  echo "ERROR: Failed to generate preseed.cfg" >&2
  exit 1
fi

# Find or download ISO
ISO_SRC=""
shopt -s nullglob
for f in "$ISO_DIR"/*.iso; do
  base="$(basename "$f")"
  # skip custom ISOs we might create
  [[ "$base" == *-preseed*.iso ]] && continue
  ISO_SRC="$f"
  break
done
shopt -u nullglob

if [[ -z "$ISO_SRC" ]]; then
  echo "==> No Debian ISO found. Downloading latest amd64 netinst from cdimage.debian.org"
  MIRROR="https://cdimage.debian.org/debian-cd/current/amd64/iso-cd"
  TMP_LIST="$(mktemp)"
  if ! curl -fsSL "$MIRROR/" -o "$TMP_LIST"; then
    echo "ERROR: Failed to list $MIRROR" >&2
    rm -f "$TMP_LIST"
    exit 1
  fi
  ISO_NAME="$(grep -oP 'href="\Kdebian-[0-9]+\.[0-9]+\.[0-9]+-amd64-netinst\.iso(?=")' "$TMP_LIST" | head -n1)"
  rm -f "$TMP_LIST"
  if [[ -z "$ISO_NAME" ]]; then
    echo "ERROR: Could not find netinst ISO name from mirror listing" >&2
    exit 1
  fi
  echo "==> Downloading $ISO_NAME"
  curl -fL -o "$ISO_DIR/$ISO_NAME" "$MIRROR/$ISO_NAME"
  # Try to verify with SHA256SUMS if available
  if curl -fsSL "$MIRROR/SHA256SUMS" -o "$ISO_DIR/SHA256SUMS" 2>/dev/null; then
    (cd "$ISO_DIR" && sha256sum -c SHA256SUMS 2>&1 | grep "$ISO_NAME" || true)
    rm -f "$ISO_DIR/SHA256SUMS"
  fi
  ISO_SRC="$ISO_DIR/$ISO_NAME"
fi

echo "==> Using ISO: $(basename "$ISO_SRC")"
ISO_CUSTOM="$ISO_DIR/$(basename "${ISO_SRC%.*}")-preseed.iso"
[[ -e "$ISO_CUSTOM" ]] && rm -f "$ISO_CUSTOM"

echo "==> Extracting ISO to temp directory"
xorriso -osirrox on -indev "$ISO_SRC" -extract / "$WORKDIR/extract" >/dev/null

echo "==> Injecting preseed.cfg"
cp "$PRESEED_CFG" "$WORKDIR/extract/preseed.cfg"
chmod 644 "$WORKDIR/extract/preseed.cfg"

# Patch GRUB for UEFI (Hyper-V Gen2)
GRUB_CFG="$WORKDIR/extract/EFI/BOOT/grub.cfg"
if [[ ! -f "$GRUB_CFG" ]]; then
  GRUB_CFG="$WORKDIR/extract/boot/grub/grub.cfg"
fi
if [[ -f "$GRUB_CFG" ]]; then
  echo "==> Patching bootloader: $(basename "$GRUB_CFG")"
  cp "$GRUB_CFG" "$GRUB_CFG.bak"
  # Add a new menu entry for unattended install
  cat >> "$GRUB_CFG" << 'GRUBEOF'

menuentry 'Install Debian with preseed (unattended)' {
    set background_color=black
    linux    /install.amd/vmlinuz auto preseed/file=/cdrom/preseed.cfg priority=critical locale=en_US.UTF-8 keyboard-configuration/xkb-keymap=us --- quiet
    initrd   /install.amd/initrd.gz
}
GRUBEOF
  # Try to use values from preseed if possible (basic substitution)
  # Replace locale/keymap if present
  LOCALE_VAL="$(grep '^d-i debian-installer/locale' "$PRESEED_CFG" | awk '{print $NF}' || echo en_US.UTF-8)"
  KEYMAP_VAL="$(grep '^d-i keyboard-configuration/xkb-keymap' "$PRESEED_CFG" | awk '{print $NF}' || echo us)"
  sed -i "s|locale=en_US.UTF-8|locale=${LOCALE_VAL}|g; s|keyboard-configuration/xkb-keymap=us|keyboard-configuration/xkb-keymap=${KEYMAP_VAL}|g" "$GRUB_CFG"
else
  echo "WARNING: Could not find GRUB config to patch. Boot may need manual preseed selection." >&2
fi

echo "==> Repacking ISO (UEFI/BIOS hybrid)"
# Use xorriso to create hybrid ISO similar to original
# This is a common pattern for Debian ISOs
xorriso -as mkisofs \
  -r -V "DEBIAN_PRESEED" \
  -o "$ISO_CUSTOM" \
  -J -joliet-long \
  -cache-inodes \
  -isohybrid-mbr /usr/lib/ISOLINUX/isohdpfx.bin 2>/dev/null || \
xorriso -as mkisofs \
  -r -V "DEBIAN_PRESEED" \
  -o "$ISO_CUSTOM" \
  -J -joliet-long \
  -cache-inodes \
  "$WORKDIR/extract"

echo "==> Created: $(basename "$ISO_CUSTOM")"
echo "==> Done. Attach this ISO to Hyper-V Gen2 VM and boot; select 'Install Debian with preseed (unattended)'."
