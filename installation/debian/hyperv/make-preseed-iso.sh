#!/bin/bash
set -e
DIR="/home/manuel/mblancolabs/home-server-infrastructure/installation/debian/hyperv"
cd "$DIR"
[ -f preseed.cfg ] || ./prepare-preseed.sh
[ -f mini.iso ] || curl -L -o mini.iso https://deb.debian.org/debian/dists/trixie/main/installer-amd64/current/images/netboot/mini.iso
HOST=$(grep '^d-i netcfg/get_hostname' preseed.cfg | awk '{print $NF}' | tr -d '\r')
USER=$(grep '^d-i passwd/username' preseed.cfg | awk '{print $NF}' | tr -d '\r')
LOC=$(grep '^d-i debian-installer/locale' preseed.cfg | awk '{print $NF}' | tr -d '\r')
KEY=$(grep '^d-i keyboard-configuration/xkb-keymap' preseed.cfg | awk '{print $NF}' | tr -d '\r')
OUT="debian-trixie-mini-${HOST}-${USER}-preseed.iso"
rm -f "$OUT"
WORK=/tmp/iso-work-$$
mkdir -p $WORK
7z x -y -o$WORK mini.iso >/dev/null 2>&1
cp preseed.cfg $WORK/preseed.cfg
chmod 644 $WORK/preseed.cfg
cat > $WORK/txt.cfg << EOF
default install
label install
	menu label ^Install
	kernel linux
	append auto=true priority=critical preseed/file=/preseed.cfg locale=${LOC} keyboard-configuration/xkb-keymap=${KEY} netcfg/choose_interface=auto initrd=initrd.gz
EOF
cat > $WORK/isolinux.cfg << EOF
path 
prompt 0
timeout 1
include menu.cfg
default vesamenu.c32
EOF
mkdir -p $WORK/boot/grub
cat > $WORK/boot/grub/grub.cfg << EOF
set timeout=1
set default=0
menuentry 'Install' {
    linux    /linux auto=true priority=critical preseed/file=/preseed.cfg locale=${LOC} keyboard-configuration/xkb-keymap=${KEY} netcfg/choose_interface=auto
    initrd   /initrd.gz
}
EOF
xorriso -as mkisofs -o "$OUT" -isohybrid-mbr mini.iso -c boot.cat -b isolinux.bin -no-emul-boot -boot-load-size 4 -boot-info-table -eltorito-alt-boot -e boot/grub/efi.img -no-emul-boot -isohybrid-gpt-basdat -V DEBIAN_PRESEED -J -joliet-long -r "$WORK" >/dev/null 2>&1
rm -rf $WORK
echo "Created $OUT"
ls -lh "$OUT"
