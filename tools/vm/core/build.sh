#!/bin/bash
# Installs the Alpine packages of the shared core. Run by cargo dev image core, inside WSL.
# Writes os.qcow2, tree, versions and the hidden server to the folder given.
set -euo pipefail
src=$(cd "$(dirname "$0")" && pwd)
out=$(cd "$1" && pwd)
version=3.25.1
sum=b1382140c8e6c1b83d2aa7a1e2f1ea96d049110e9e75f79ea64af63ec0fa5a53
img="/mnt/c/Program Files/qemu/qemu-img.exe"
export PATH=$PATH:/usr/sbin:/sbin
if [ "${2:-}" != inside ]; then
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  cd "$work"
  curl -fsSL -o mini.tar.gz "https://dl-cdn.alpinelinux.org/alpine/v${version%.*}/releases/x86_64/alpine-minirootfs-$version-x86_64.tar.gz"
  echo "$sum  mini.tar.gz" | sha256sum -c --quiet
  unshare -rmpf bash "$src/build.sh" "$out" inside
  "$img" convert -f raw -O qcow2 "$(wslpath -w "$PWD/disk")" "$(wslpath -w "$out/os.qcow2")"
  cp tree versions server.kernel server.initrd "$out/"
  echo CORE_READY
  exit
fi
mkdir root early
tar xzf mini.tar.gz -C root --no-same-owner
cp /etc/resolv.conf root/etc/
for n in null zero random urandom; do touch root/dev/$n; mount --bind /dev/$n root/dev/$n; done
mount -t proc proc root/proc
# The image is built by one ordinary user, so file owners are set later.
chroot root /sbin/apk add --usermode --no-cache --no-interactive $(cat "$src/packages")
chroot root /sbin/apk list --installed 2>/dev/null | cut -d' ' -f1 | sort > versions
# A small GRUB that only knows how to read this disk. Its package is not needed afterwards, and its
# scripts would set up a loader for the machine that builds.
chroot root /sbin/apk add --usermode --no-cache --no-interactive --no-scripts \
  --virtual .loader grub-bios
chroot root /usr/bin/grub-mkimage -O i386-pc -o /loader.img -p "(hd0,msdos1)/boot/grub" \
  biosdisk part_msdos ext2 normal linux echo sleep
mv root/loader.img loader.img
cp root/usr/lib/grub/i386-pc/boot.img sector.img
chroot root /sbin/apk del --no-cache --no-interactive --no-scripts .loader
release=$(basename root/lib/modules/*)
modules="bochs virtio_pci virtio_blk ext4 virtio_input evdev button atkbd i8042 psmouse floppy virtio_scsi virtio_net sr_mod isofs vfat nls_cp437 nls_iso8859-1"
for m in $modules; do
  chroot root /sbin/modprobe -S "$release" --show-depends $m | awk '$1 == "insmod" {print $2}'
done | awk '!seen[$0]++' > needed
# The hidden server runs from memory with only these drivers. See tools/vm/server/init.
mkdir -p server/{bin,dev,proc,sys,lib}
cp root/bin/busybox.static server/bin/busybox
cp root/bin/busybox-extras server/bin/
for name in ld-musl libc.musl; do cp -L root/lib/$name-x86_64.so.1 server/lib/; done
cp "$src/../server/init" server/init
cp -r "$src/../server/search" server/
chmod +x server/init server/search/cgi-bin/find
n=10
for m in virtio_pci virtio_blk virtio_net isofs; do
  chroot root /sbin/modprobe -S "$release" --show-depends $m | awk '$1 == "insmod" {print $2}'
done | awk '!seen[$0]++' > server.needed
while read -r f; do
  case $f in *.gz) zcat "root/$f";; *.zst) zstd -dc "root/$f";; *) cat "root/$f";; esac > server/$n.ko
  n=$((n + 1))
done < server.needed
(cd server && find . | cpio --quiet -o -H newc --owner=0:0 | gzip -9) > server.initrd
# Keep only the drivers of the fixed virtual hardware. Nothing here has a 3D card.
mkdir kept
while read -r f; do cp --parents "root/$f" kept/; done < needed
mv root/lib/modules/$release/modules.builtin* root/lib/modules/$release/modules.order kept/root/lib/modules/$release/
rm -rf root/lib/modules
mv kept/root/lib/modules root/lib/
chroot root /sbin/depmod "$release"
rm -rf root/usr/lib/libLLVM* root/usr/lib/libgallium* root/usr/lib/dri root/usr/lib/girepository-1.0 \
  root/var/cache/apk/* root/etc/resolv.conf root/usr/share/{man,doc,gtk-doc}
cp root/boot/vmlinuz-virt kernel
cp kernel server.kernel
rm -rf root/boot/*
chroot root /bin/busybox adduser -D -H -s /bin/sh -u 1000 -h /home/operator operator
mkdir -p root/home/operator
umount root/proc root/dev/*
rm root/dev/*
mkdir -p early/{bin,dev,proc,root}
cp root/bin/busybox.static early/bin/busybox
n=10
while read -r f; do
  case $f in *.gz) zcat "root/$f";; *.zst) zstd -dc "root/$f";; *) cat "root/$f";; esac > early/$n.ko
  n=$((n + 1))
done < needed
cat > early/init <<'EOF'
#!/bin/busybox sh
/bin/busybox --install -s /bin
export PATH=/bin
mount -t proc proc /proc
mount -t devtmpfs dev /dev
for m in /*.ko; do insmod $m; done
tries=0
until [ -b /dev/vda1 ] || [ $tries -gt 50 ]; do sleep 0.1; tries=$((tries + 1)); done
mount -t ext4 -o ro /dev/vda1 /root || exec sh
exec switch_root /root /sbin/start
EOF
chmod +x early/init
(cd early && find . | cpio --quiet -o -H newc --owner=0:0 | gzip -9) > initrd
mkdir -p root/boot/grub
cp kernel initrd root/boot/
find root -perm /6000 -type f -exec chmod a-s {} +
(cd root && find . -mindepth 1 \( -type d -printf 'd %P\n' -o -printf 'f %P\n' \) | sort) > tree
# A real hard disk: boot sector and loader first, then one partition from 1 MB, as PARTITION in
# tools/dev/src/image.rs expects.
truncate -s 1025M disk
echo "start=2048, type=83, bootable" | sfdisk -q disk
[ "$(stat -c %s loader.img)" -lt 1000000 ]
dd if=sector.img of=disk bs=440 count=1 conv=notrunc status=none
dd if=loader.img of=disk bs=512 seek=1 conv=notrunc status=none
mkfs.ext4 -q -F -E offset=1048576 -d root disk 1024M
