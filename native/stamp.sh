#!/bin/sh
# Names this version of the Hyprland half, so bin/pinch can tell whether the one that is running is the one that is here.
cd "$(dirname "$0")" && cat pinch.cpp lua_host.hpp mesh.hpp build.sh | cksum | cut -d" " -f1
