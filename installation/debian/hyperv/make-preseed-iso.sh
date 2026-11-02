#!/usr/bin/env bash
set -e

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PRESEED_SCRIPT="${SCRIPT_DIR}/prepare-preseed.sh"
PRESEED_CFG="${SCRIPT_DIR}/preseed.cfg"
ISO_DIR="${SCRIPT_DIR}"

cd "$SCRIPT_DIR"

command -v curl >/dev/null || { echo "need curl"; exit 1; }
command -v xorriso >/dev/null || { echo "need xorriso"; exit 1; }

if [ ! -f "$PRESEED_CFG" ]; then
  [ -x "$PRESEED_SCRIPT" ] || chmod +x "$PRESEED_SCRIPT"
  "$PRESEED_SCRIPT"
fi

ISO_SRC=""
for f in *.iso; do
  [ -f "$f" ] || continue
  case "$f" in
    *preseed*) continue ;;
  esac
  ISO_SRC="$f"
  break
done

if [ -z "$ISO_SRC" ]; then
  echo "Downloading mini.iso..."
  curl -L -o mini.iso https://deb.debian.org/debian/dists/trixie/main/installer-amd64/current/images/netboot/mini.iso
  ISO_SRC="mini.iso"
fi

HOSTNAME_VAL=$(grep '^d-i netcfg/get_hostname' "$PRESEED_CFG" | awk '{print $NF}' | tr -d '\r')
USERNAME_VAL=$(grep '^d-i passwd/username' "$PRESEED_CFG" | awk '{print $NF}' | tr -d '\r')
LOCALE_VAL=$(grep '^d-i debian-installer/locale' "$PRESEED_CFG" | awk '{print $NF}' | tr -d '\r')
KEYMAP_VAL=$(grep '^d-i keyboard-configuration/xkb-keymap' "$PRESEED_CFG" | awk '{print $NF}' | tr -d '\r')

ISO_CUSTOM="debian-trixie-mini-${HOSTNAME_VAL}-${USERNAME_VAL}-preseed.iso"
rm -f "$ISO_CUSTOM"

WORKDIR="/tmp/di-$$"
rm -rf "$WORKDIR"
mkdir -p "$WORKDIR/extract"

echo "Extracting..."
xorriso -osirrox on -indev "$ISO_SRC" -extract / "$WORKDIR/extract" >/dev/null 2>&1

echo "Injecting preseed..."
cp "$PRESEED_CFG" "$WORKDIR/extract/preseed.cfg"
chmod 644 "$WORKDIR/extract/preseed.cfg"

echo "Patching..."
find "$WORKDIR/extract" -name grub.cfg -exec chmod u+w {} \; 2>/dev/null
find "$WORKDIR/extract" -name txt.cfg -exec chmod u+w {} \; 2>/dev/null
find "$WORKDIR/extract" -name isolinux.cfg -exec chmod u+w {} \; 2>/dev/null

if [ -f "$WORKDIR/extract/boot/grub/grub.cfg" ]; then
  cat >> "$WORKDIR/extract/boot/grub/grub.cfg" << EOF

menuentry 'Install Debian with preseed (unattended)' {
    linux    /linux auto preseed/file=/cdrom/preseed.cfg priority=critical locale=${LOCALE_VAL} keyboard-configuration/xkb-keymap=${KEYMAP_VAL} ---
    initrd   /initrd.gz
}
EOF
fi

if [ -f "$WORKDIR/extract/isolinux/txt.cfg" ]; then
  cat >> "$WORKDIR/extract/isolinux/txt.cfg" << EOF

label preseed
  menu label ^Install Debian with preseed (unattended)
  kernel /linux
  append initrd=/initrd.gz auto preseed/file=/cdrom/preseed.cfg priority=critical locale=${LOCALE_VAL} keyboard-configuration/xkb-keymap=${KEYMAP_VAL} ---
EOF
elif [ -f "$WORKDIR/extract/isolinux/isolinux.cfg" ]; then
  cat >> "$WORKDIR/extract/isolinux/isolinux.cfg" << EOF

label preseed
  menu label ^Install Debian with preseed (unattended)
  kernel /linux
  append initrd=/initrd.gz auto preseed/file=/cdrom/preseed.cfg priority=critical locale=${LOCALE_VAL} keyboard-configuration/xkb-keymap=${KEYMAP_VAL} ---
EOF
fi

echo "Repacking..."
xorriso -as mkisofs \
  -o "$ISO_CUSTOM" \
  -isohybrid-mbr "$ISO_SRC" \
  -c boot.cat \
  -b isolinux.bin \
  -no-emul-boot -boot-load-size 4 -boot-info-table \
  -eltorito-alt-boot \
  -e boot/grub/efi.img \
  -no-emul-boot -isohybrid-gpt-basdat \
  -V DEBIAN_PRESEED \
  -J -joliet-long -r \
  "$WORKDIR/extract" >/dev/null 2>&1

rm -rf "$WORKDIR"
echo "Done: $ISO_CUSTOM"
ls -lh "$ISO_CUSTOM"
