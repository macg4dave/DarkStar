#!/bin/bash
# Tests and builds YellowWire for the computer in the game. Run by cargo dev image, inside WSL.
# Writes yellowwire to the folder given.
set -euo pipefail
src=$(cd "$(dirname "$0")" && pwd)
out=$(cd "$1" && pwd)
# The same system as tools/vm/core/build.sh, so that it fits the libraries there.
eval "$(grep -m 2 -E '^(version|sum)=[0-9a-f.]+$' "$src/../core/build.sh")"
if [ "${2:-}" != inside ]; then
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  cd "$work"
  curl -fsSL --connect-timeout 30 --retry 10 --retry-delay 20 --retry-all-errors -o mini.tar.gz "https://dl-cdn.alpinelinux.org/alpine/v${version%.*}/releases/x86_64/alpine-minirootfs-$version-x86_64.tar.gz"
  echo "$sum  mini.tar.gz" | sha256sum -c --quiet
  unshare -rmpf bash "$src/build.sh" "$out" inside
  cp yellowwire "$out/"
  echo YELLOWWIRE_READY
  exit
fi
mkdir maker
tar xzf mini.tar.gz -C maker --no-same-owner
cp /etc/resolv.conf maker/etc/
if [ -f /etc/ssl/certs/ca-certificates.crt ]; then
  cp /etc/ssl/certs/ca-certificates.crt maker/tmp/ca-certificates.crt
fi
for n in null zero random urandom; do touch maker/dev/$n; mount --bind /dev/$n maker/dev/$n; done
mount -t proc proc maker/proc
chroot maker /usr/bin/env SSL_CERT_FILE=/tmp/ca-certificates.crt /sbin/apk add --usermode --no-cache --no-interactive cargo cmake g++ libx11-dev \
  libxcursor-dev libxext-dev libxfixes-dev libxft-dev libxinerama-dev libxrender-dev make
mkdir maker/yellowwire
cp -r "$src"/{Cargo.toml,Cargo.lock,files.txt,src} maker/yellowwire/
inside() { chroot maker /usr/bin/env HOME=/root sh -c "cd /yellowwire && $1"; }
inside "cargo test --locked --release"
inside "cargo build --locked --release"
cp maker/yellowwire/target/release/yellowwire yellowwire
umount maker/proc maker/dev/*
