#!/usr/bin/env bash
# usage: shaders.sh <OpenReliant's src/platform/shaders> > shaders.h
# Writes the game's compiled shaders as C arrays.
set -euo pipefail
cd "$1"
for name in device.vert device.frag bloom.vert bloom.frag; do
    for kind in spv msl; do
        echo "static const unsigned char ${name/./_}_$kind[] __attribute__((aligned(4))) = {"
        xxd -i < "$name.$kind"
        echo "};"
    done
done
