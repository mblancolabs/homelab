#!/bin/bash
DIR=/home/manuel/mblancolabs/home-server-infrastructure/installation/debian/hyperv
cd $DIR
[ -f preseed.cfg ] || ./prepare-preseed.sh
[ -f mini.iso ] || curl -L -o mini.iso https://deb.debian.org/debian/dists/trixie/main/installer-amd64/current/images/netboot/mini.iso
HOST=$(awk '/^d-i netcfg\/get_hostname/ {print $NF}' preseed.cfg | tr -d '\r\n')
USER=$(awk '/^d-i passwd\/username/ {print $NF}' preseed.cfg | tr -d '\r\n')
LOC=$(awk '/^d-i debian-installer\/locale/ {print $NF}' preseed.cfg | tr -d '\r\n')
KEY=$(awk '/^d-i keyboard-configuration\/xkb-keymap/ {print $NF}' preseed.cfg | tr -d '\r\n')
OUT=debian-trixie-mini-${HOST}-${USER}-preseed.iso
rm -f $OUT
T=$(mktemp -d)
7z x -y -o$T mini.iso > /dev/null
cp preseed.cfg $T/preseed.cfg
cp preseed.cfg $T/preseed
[ -f custom-post-install.sh ] && cp custom-post-install.sh $T/custom-post-install.sh && chmod +x $T/custom-post-install.sh
chmod 644 $T/preseed.cfg $T/preseed
# initrd
mkdir -p $T/initrdwork
cd $T/initrdwork
zcat ../initrd.gz | cpio -idm 2>/dev/null
cp $DIR/preseed.cfg ./preseed.cfg
cp $DIR/preseed.cfg ./preseed
[ -f $T/custom-post-install.sh ] && cp $T/custom-post-install.sh ./custom-post-install.sh
find . | cpio -o -H newc 2>/dev/null | gzip -9 > ../initrd.gz.new
mv ../initrd.gz.new ../initrd.gz
cd $DIR
rm -rf $T/initrdwork
cat > $T/txt.cfg << EOF
default install
label install
	menu label ^Install
	kernel linux
	append auto=true priority=critical preseed/file=/preseed.cfg locale=$LOC keyboard-configuration/xkb-keymap=$KEY netcfg/choose_interface=auto initrd=initrd.gz
EOF
cat > $T/isolinux.cfg << EOF
path 
prompt 0
timeout 1
include menu.cfg
default vesamenu.c32
EOF
mkdir -p $T/boot/grub
cat > $T/boot/grub/grub.cfg << EOF
set timeout=1
set default=0
menuentry 'Install' {
    linux    /linux auto=true priority=critical preseed/file=/preseed.cfg locale=$LOC keyboard-configuration/xkb-keymap=$KEY netcfg/choose_interface=auto
    initrd   /initrd.gz
}
EOF
xorriso -as mkisofs -o $OUT -isohybrid-mbr mini.iso -c boot.cat -b isolinux.bin -no-emul-boot -boot-load-size 4 -boot-info-table -eltorito-alt-boot -e boot/grub/efi.img -no-emul-boot -isohybrid-gpt-basdat -V DEBIAN_PRESEED -J -joliet-long -r $T > /dev/null 2>&1
rm -rf $T
echo DONE
ls -lh $OUT
