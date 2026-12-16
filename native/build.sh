#!/bin/sh
# build.sh OUT.so: builds the Hyprland half against the Hyprland that is installed now.
set -e
root=$(cd "$(dirname "$0")/.." && pwd -P)
${CXX:-g++} -O2 -shared -fPIC -std=c++2b --no-gnu-unique -DPINCH_DIR="\"$root\"" -DPINCH_BUILD="\"$("$root/native/stamp.sh")\"" ${EXTRA:-} "$root/native/pinch.cpp" -o "$1.new" \
  $(pkg-config --cflags pixman-1 libdrm hyprland pangocairo libinput libudev wayland-server xkbcommon lua)
mv "$1.new" "$1"
