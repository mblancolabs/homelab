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

# Find or download ISO (prefer mini.iso if not specified otherwise)
ISO_SRC=""
ISO_TYPE="${ISO_TYPE:-mini}"
shopt -s nullglob
for f in "$ISO_DIR"/*.iso; do
  base="$(basename "$f")"
  # skip custom ISOs we might create
  [[ "$base" == *-preseed*.iso ]] && continue
  [[ "$base" == debian-*preseed*.iso ]] && continue
  ISO_SRC="$f"
  break
done
shopt -u nullglob

if [[ -z "$ISO_SRC" ]]; then
  if [[ "$ISO_TYPE" == "mini" ]]; then
    echo "==> No Debian ISO found. Downloading latest mini.iso from deb.debian.org (trixie)"
    MIRROR="https://deb.debian.org/debian/dists/trixie/main/installer-amd64/current/images/netboot"
    ISO_NAME="mini.iso"
    echo "==> Downloading $ISO_NAME (~64MB)"
    curl -fL -o "$ISO_DIR/$ISO_NAME" "$MIRROR/$ISO_NAME"
    ISO_SRC="$ISO_DIR/$ISO_NAME"
  else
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
fi

echo "==> Using ISO: $(basename "$ISO_SRC")"
# Extract values for custom naming
HOSTNAME_VAL="$(grep '^d-i netcfg/get_hostname' "$PRESEED_CFG" | awk '{print $NF}' | tr -d '\r' || echo lab)"
USERNAME_VAL="$(grep '^d-i passwd/username' "$PRESEED_CFG" | awk '{print $NF}' | tr -d '\r' || echo user)"
LOCALE_VAL="$(grep '^d-i debian-installer/locale' "$PRESEED_CFG" | awk '{print $NF}' | tr -d '\r' || echo en_US.UTF-8)"
KEYMAP_VAL="$(grep '^d-i keyboard-configuration/xkb-keymap' "$PRESEED_CFG" | awk '{print $NF}' | tr -d '\r' || echo us)"

ISO_CUSTOM="$ISO_DIR/debian-trixie-mini-${HOSTNAME_VAL}-${USERNAME_VAL}-preseed.iso"
[[ -e "$ISO_CUSTOM" ]] && rm -f "$ISO_CUSTOM"

echo "==> Extracting ISO to temp directory"
xorriso -osirrox on -indev "$ISO_SRC" -extract / "$WORKDIR/extract" >/dev/null

echo "==> Injecting preseed.cfg"
cp "$PRESEED_CFG" "$WORKDIR/extract/preseed.cfg"
chmod 644 "$WORKDIR/extract/preseed.cfg"

# Patch bootloader (UEFI/isolinux - handle both mini and netinst)
# Try GRUB first (UEFI) - patch the main grub.cfg
GRUB_CFG="$WORKDIR/extract/boot/grub/grub.cfg"
if [[ -f "$GRUB_CFG" ]]; then
  echo "==> Patching bootloader: boot/grub/grub.cfg"
  cp "$GRUB_CFG" "$GRUB_CFG.bak"
  cat >> "$GRUB_CFG" << GRUBEOF

menuentry 'Install Debian with preseed (unattended)' {
    set background_color=black
    linux    /linux auto preseed/file=/cdrom/preseed.cfg preseed/file=/preseed.cfg priority=critical locale=${LOCALE_VAL} keyboard-configuration/xkb-keymap=${KEYMAP_VAL} ---
    initrd   /initrd.gz
}
GRUBEOF
fi

# Also patch EFI/debian/grub.cfg if it sources from different place
GRUB_EFI="$WORKDIR/extract/EFI/debian/grub.cfg"
if [[ -f "$GRUB_EFI" ]]; then
  cp "$GRUB_EFI" "$GRUB_EFI.bak"
fi

# Try isolinux for BIOS/compat
ISO_CFG="$WORKDIR/extract/isolinux/isolinux.cfg"
if [[ ! -f "$ISO_CFG" ]]; then
  ISO_CFG="$WORKDIR/extract/isolinux/txt.cfg"
fi
if [[ -f "$ISO_CFG" ]]; then
  echo "==> Patching isolinux config: $(basename "$ISO_CFG")"
  cp "$ISO_CFG" "$ISO_CFG.bak"
  cat >> "$ISO_CFG" << ISOEOF

label preseed
  menu label ^Install Debian with preseed (unattended)
  kernel /linux
  append vga=788 initrd=/initrd.gz auto preseed/file=/cdrom/preseed.cfg preseed/file=/preseed.cfg priority=critical locale=${LOCALE_VAL} keyboard-configuration/xkb-keymap=${KEYMAP_VAL} ---
ISOEOF
fi

if [[ ! -f "${GRUB_CFG:-}" && ! -f "${ISO_CFG:-}" ]]; then
  echo "WARNING: Could not find bootloader config to patch. Boot may need manual preseed selection." >&2
fi

echo "==> Repacking ISO (UEFI/BIOS hybrid preserving boot)"
# Get original volume id
VOLID="$(xorriso -indev "$ISO_SRC" -pvd_info 2>&1 | grep 'Volume Id' | head -1 | awk -F: '{print $2}' | tr -d ' ' || echo 'DEBIAN_PRESEED')"

# Repack preserving original boot structure
xorriso -as mkisofs \
  -r -V "$VOLID" \
  -o "$ISO_CUSTOM" \
  -J -joliet-long \
  -cache-inodes \
  -isohybrid-mbr "$ISO_SRC" \
  -partition_offset 16 \
  --mbr-force-bootable \
  -append_partition 2 0xef "$WORKDIR/extract/boot/grub/efi.img" \
  -appended_part_as_gpt \
  -iso_mbr_part_type 0x00 \
  -c /boot.cat \
  -b /isolinux.bin \
  -no-emul-boot \
  -boot-load-size 4 \
  -boot-info-table \
  -eltorito-alt-boot \
  -e --interval:appended_partition_2:all:: \
  -no-emul-boot \
  -isohybrid-gpt-basdat \
  "$WORKDIR/extract"

echo "==> Created: $(basename "$ISO_CUSTOM") ($(du -h "$ISO_CUSTOM" | awk '{print $1}'))"
echo "==> This custom ISO contains your preseed.cfg with credentials - keep it private."
echo "==> Attach this ISO to Hyper-V Gen2 VM and boot; select 'Install Debian with preseed (unattended)'."
