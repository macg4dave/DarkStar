#!/bin/bash
# Installs the Alpine packages of the shared core. Run by cargo dev image core, inside WSL.
# Writes os.qcow2, tree, versions and the hidden server to the folder given.
set -euo pipefail
src=$(cd "$(dirname "$0")" && pwd)
out=$(cd "$1" && pwd)
version=3.25.1
sum=b1382140c8e6c1b83d2aa7a1e2f1ea96d049110e9e75f79ea64af63ec0fa5a53
netsurf=3.11
netsurf_sum=4dea880ff3c2f698bfd62c982b259340f9abcd7f67e6c8eb2b32c61f71644b7b
export PATH=$PATH:/usr/sbin:/sbin
if [ "${2:-}" != inside ]; then
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  cd "$work"
  curl -fsSL --connect-timeout 30 --retry 10 --retry-delay 20 --retry-all-errors -o mini.tar.gz "https://dl-cdn.alpinelinux.org/alpine/v${version%.*}/releases/x86_64/alpine-minirootfs-$version-x86_64.tar.gz"
  echo "$sum  mini.tar.gz" | sha256sum -c --quiet
  unshare -rmpf bash "$src/build.sh" "$out" inside
  if command -v wslpath >/dev/null 2>&1 && [ -x "/mnt/c/Program Files/qemu/qemu-img.exe" ]; then
    "/mnt/c/Program Files/qemu/qemu-img.exe" convert -f raw -O qcow2 "$(wslpath -w "$PWD/disk")" "$(wslpath -w "$out/os.qcow2")"
  else
    qemu-img convert -f raw -O qcow2 "$PWD/disk" "$out/os.qcow2"
  fi
  cp tree versions server.kernel server.initrd "$out/"
  echo CORE_READY
  exit
fi
# Unpack a small Alpine into a folder, able to install packages.
ready() {
  tar xzf mini.tar.gz -C "$1" --no-same-owner
  cp /etc/resolv.conf "$1/etc/"
  if [ -f /etc/ssl/certs/ca-certificates.crt ]; then
    cp /etc/ssl/certs/ca-certificates.crt "$1/tmp/ca-certificates.crt"
  fi
  for n in null zero random urandom; do touch "$1/dev/$n"; mount --bind /dev/$n "$1/dev/$n"; done
  mount -t proc proc "$1/proc"
}
apk_in() {
  local dir=$1; shift
  if [ -f "$dir/tmp/ca-certificates.crt" ]; then
    chroot "$dir" /usr/bin/env SSL_CERT_FILE=/tmp/ca-certificates.crt /sbin/apk "$@"
  else
    chroot "$dir" /sbin/apk "$@"
  fi
}
mkdir root early
ready root
# NetSurf cannot print: the copy of a page that it wants to print was never written. Build the same
# release with a fix, in a system of its own, and take only the program.
(
  mkdir maker
  ready maker
  apk_in maker add --usermode --no-cache --no-interactive build-base bison coreutils curl-dev \
    expat-dev flex gperf gtk+3.0-dev lcms2-dev libharu-dev libidn-dev libjpeg-turbo-dev libmng-dev \
    libpng-dev librsvg-dev libwebp-dev openssl-dev perl perl-html-parser vim
  curl -fsSL --connect-timeout 30 --retry 10 --retry-delay 20 --retry-all-errors -o netsurf.tar.gz "https://distfiles.alpinelinux.org/distfiles/v${version%.*}/netsurf-all-$netsurf.tar.gz"
  echo "$netsurf_sum  netsurf.tar.gz" | sha256sum -c --quiet
  tar xzf netsurf.tar.gz -C maker --no-same-owner
  chroot maker /usr/bin/patch -d "/netsurf-all-$netsurf" -p1 < "$src/netsurf-print.patch"
  sed -i 's/-Werror//' "maker/netsurf-all-$netsurf/libsvgtiny/Makefile"
  chroot maker /usr/bin/env CFLAGS="-Os -fcommon" LDFLAGS="-Wl,--as-needed" \
    make -C "/netsurf-all-$netsurf" -j"$(nproc)" TARGET=gtk3 LIBDIR=lib INCLUDEDIR=include PREFIX=/usr
  chroot maker /usr/bin/strip "/netsurf-all-$netsurf/netsurf/nsgtk3"
) > maker.log 2>&1 &
maker=$!
# The image is built by one ordinary user, so file owners are set later.
apk_in root add --usermode --no-cache --no-interactive $(cat "$src/packages")
chroot root /sbin/apk list --installed 2>/dev/null | cut -d' ' -f1 | sort > versions
# The print window of every program names its only printer. Both names have twelve letters, as the
# text lies in a library.
backend=root/usr/lib/gtk-3.0/3.0.0/printbackends/libprintbackend-lpr.so
grep -q "Print to LPR" $backend
sed -i 's/Print to LPR/Home printer/' $backend
# A small GRUB that only knows how to read this disk. Its package is not needed afterwards, and its
# scripts would set up a loader for the machine that builds.
apk_in root add --usermode --no-cache --no-interactive --no-scripts \
  --virtual .loader grub-bios
chroot root /usr/bin/grub-mkimage -O i386-pc -o /loader.img -p "(hd0,msdos1)/boot/grub" \
  biosdisk part_msdos ext2 normal linux echo sleep
mv root/loader.img loader.img
cp root/usr/lib/grub/i386-pc/boot.img sector.img
chroot root /sbin/apk del --no-cache --no-interactive --no-scripts .loader
release=$(basename root/lib/modules/*)
modules="bochs virtio_pci virtio_blk ext4 virtio_input evdev button atkbd i8042 psmouse floppy virtio_scsi virtio_net virtio_console sr_mod isofs vfat nls_cp437 nls_iso8859-1"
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
chmod +x server/init server/search/cgi-bin/*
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
  root/var/cache/apk/* root/etc/resolv.conf root/tmp/ca-certificates.crt root/usr/share/{man,doc,gtk-doc}
cp root/boot/vmlinuz-virt kernel
cp kernel server.kernel
rm -rf root/boot/*
chroot root /bin/busybox adduser -D -H -s /bin/sh -u 1000 -h /home/operator operator
mkdir -p root/home/operator
wait $maker || { tail -40 maker.log; exit 1; }
# Both must need the same libraries, as the system has no others.
needs() { chroot maker /usr/bin/readelf -d "$1" | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p' | sort; }
made=/netsurf-all-$netsurf/netsurf/nsgtk3
cp root/usr/bin/netsurf-gtk3 maker/shipped
diff <(needs /shipped) <(needs $made)
cp maker$made root/usr/bin/netsurf-gtk3
umount maker/proc maker/dev/*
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
