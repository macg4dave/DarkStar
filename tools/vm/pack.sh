set -eu
cd root
for i in bin sbin lib lib64; do ln -sfn usr/$i $i; done
mkdir -p dev proc sys tmp run home/operator www/cgi-bin var/lib/xkb var/lib/dbus
chmod 1777 tmp
usr/bin/busybox --list | while read -r cmd; do case $cmd in */*) continue;; esac; test -e usr/bin/$cmd || test -L usr/bin/$cmd || ln -s busybox usr/bin/$cmd; done
echo 'root:x:0:0:root:/root:/bin/sh
operator:x:1000:1000:Operator:/home/operator:/bin/sh' > etc/passwd
echo 'root:x:0:
operator:x:1000:
tty:x:5:
video:x:44:
input:x:105:' > etc/group
echo '127.0.0.1 localhost
10.77.0.1 atrium.test' > etc/hosts
echo '<h1>Atrium Records</h1><p>Archive shift 7</p><form method=post action=/cgi-bin/open><button>Open archive door</button></form>' > www/index.html
cat > www/cgi-bin/open <<'EOF'
#!/bin/sh
echo "Content-Type: text/plain"
echo
[ "$REQUEST_METHOD" = POST ] || exit 1
echo ATRIUM_OPEN >/dev/ttyS0
echo Requested
EOF
chmod +x www/cgi-bin/open
cat > home/operator/.jwmrc <<'EOF'
<JWM><RootMenu onroot="123"><Program label="Terminal">xterm</Program><Program label="Files">pcmanfm</Program><Program label="Editor">mousepad</Program><Program label="Atrium">netsurf-gtk http://atrium.test/</Program></RootMenu><Tray height="32"><TrayButton label="Applications">root:1</TrayButton><TaskList/></Tray><Desktops width="1" height="1"/></JWM>
EOF
[ "$profile" = atrium ] || source "$src/$profile/pack.sh"
cp "$script" desktop
chmod +x desktop
k=$(basename usr/lib/modules/*)
depmod -b . "$k"
cp boot/vmlinuz* "$out/kernel"
mkdir -p ../early/bin
cp usr/bin/busybox ../early/bin/
xzcat usr/lib/modules/*/kernel/drivers/block/virtio_blk.ko.xz > ../early/disk.ko
modprobe -d . -S "$k" --show-depends ext4 | awk '{print $2}' | while read -r f; do xzcat "$f" > "../early/$(basename "$f" .xz)"; done
cp "$script" ../early/desktop
cd ../early
cat > init <<'EOF'
#!/bin/busybox sh
/bin/busybox mkdir /proc
/bin/busybox mount -t proc proc /proc
/bin/busybox --install -s /bin
mkdir -p /dev /root
mount -t devtmpfs dev /dev
insmod /disk.ko
for mod in crc32c_generic.ko jbd2.ko mbcache.ko crc16.ko ext4.ko; do insmod /$mod; done
sleep 1
mount -t ext4 /dev/vda /root || exec sh
cp /desktop /root/desktop
chmod +x /root/desktop
exec switch_root /root /desktop
EOF
chmod +x init
find . | cpio --quiet -o -H newc --owner=0:0 > "$out/initrd"
cd ..
find root -perm /6000 -type f -exec chmod a-s {} +
mkfs.ext4 -q -F -d root disk 2048M
"$img" convert -f raw -O qcow2 "$(wslpath -w "$PWD/disk")" "$(wslpath -w "$out/base.qcow2")"
sha256sum deb/*.deb > "$out/packages.sha256"
cd "$out"
sha256sum kernel initrd base.qcow2 > images.sha256
[ "$profile" = atrium ] || cp "$src/$profile/machine.json" .
