#!/bin/bash
set -euo pipefail
src=$PWD/tools/vm
profile=${1:-atrium}
case $profile in
  atrium) out=$PWD/.local/vm; script=$src/desktop; extra=;;
  home) out=$PWD/.local/vm_home; script=$src/home/desktop; extra="tango-icon-theme x11-xkb-utils";;
  *) echo "Unknown profile $profile" >&2; exit 1;;
esac
mkdir -p "$out"
img="/mnt/c/Program Files/qemu/qemu-img.exe"
work=$(mktemp -d "$HOME/.darkbuild.XXXXXXXX")
echo "$work"
cd "$work"
mkdir root deb deb/partial lists lists/partial
touch status
echo 'deb https://deb.debian.org/debian trixie main' > sources.list
opts=(-o Dir::Etc::sourcelist="$PWD/sources.list" -o Dir::Etc::sourceparts=- -o Dir::State::lists="$PWD/lists" -o Dir::State::status="$PWD/status" -o Dir::Cache::archives="$PWD/deb" -o Acquire::Languages=none)
apt-get "${opts[@]}" update
apt-get "${opts[@]}" --no-install-recommends -dy install linux-image-amd64 busybox-static xserver-xorg-core xserver-xorg-video-vesa xserver-xorg-input-libinput links2 xserver-xorg-input-evdev xkb-data xterm jwm pcmanfm mousepad netsurf-gtk fonts-dejavu-core dbus-x11 libglib2.0-bin adwaita-icon-theme $extra
for f in deb/*.deb; do dpkg-deb -x "$f" root; done
source "$src/pack.sh"
