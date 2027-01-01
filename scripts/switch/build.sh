#!/usr/bin/env bash
# Builds OpenReliant as a .nro in devkitPro's image, from the repository's folder, with SDL at
# switch/sdl, nxvk at switch/nxvk, the driver at switch/driver and Zig on the path.
set -euo pipefail

devkita64=/opt/devkitpro/devkitA64/bin
nx=$devkita64/aarch64-none-elf
portlibs=/opt/devkitpro/portlibs/switch
libnx=/opt/devkitpro/libnx
arch="-march=armv8-a+crc+crypto -mtune=cortex-a57 -mtp=soft -fPIE"
root=$PWD
out=$root/switch/out
mkdir -p "$out"

zig build switch -Dswitch="$devkita64" --release="${RELEASE:-safe}" --prefix "$out/zig" --summary failures &
game=$!

# libnx passes sysctlbyname to its network service, and waits for ever when that isn't started.
{
    cmake -S switch/sdl -B switch/sdl-build -G "Unix Makefiles" \
        -DCMAKE_TOOLCHAIN_FILE=/opt/devkitpro/cmake/Switch.cmake -DCMAKE_BUILD_TYPE=Release \
        -DSDL_SHARED=OFF -DSDL_STATIC=ON -DSDL_TESTS=OFF -DSDL_EXAMPLES=OFF -DSDL_TEST_LIBRARY=OFF \
        -DHAVE_SYSCTLBYNAME=OFF \
        -DSDL_INSTALL=OFF -DSDL_VULKAN=ON -DSDL_RENDER=OFF -DSDL_CAMERA=OFF
    cmake --build switch/sdl-build -j"$(nproc)"
} > "$out/sdl.log" 2>&1 || { tail -40 "$out/sdl.log"; exit 1; }
wait $game

flags="$arch -O2 -g -Wall -ffunction-sections -fdata-sections -D__SWITCH__ -D_GNU_SOURCE -DVK_USE_PLATFORM_VI_NN"
cd "$out"
"$nx-gcc" $flags -I"$root/switch/sdl/src/video/khronos" -I"$portlibs/include" -I"$libnx/include" -c "$root/src/switch/driver.c"
"$nx-gcc" $flags -I"$libnx/include" -c "$root/switch/nxvk/switch/smoke/nvk_compat.c"
"$nx-g++" -specs="$libnx/switch.specs" $arch -L"$portlibs/lib" -L"$libnx/lib" \
    -o openreliant.elf -Wl,--gc-sections -Wl,--wrap=threadTlsAlloc,--wrap=threadTlsGet,--wrap=threadTlsSet,--wrap=threadTlsFree -Wl,-Map,openreliant.map \
    zig/switch/game.o driver.o nvk_compat.o \
    -Wl,--whole-archive "$root/switch/driver/lib/libnvk.a" -Wl,--no-whole-archive \
    -Wl,--start-group zig/switch/libgame-c.a "$root/switch/sdl-build/libSDL3.a" "$root/switch/driver/lib/libnvk_support.a" \
    -lz -lexpat -ldeko3d -lnx -lc -lm -lstdc++ -pthread -Wl,--end-group

if "$nx-nm" openreliant.elf | grep -wE "sysctl(byname)?"; then
    echo "sysctl is still linked in" >&2
    exit 1
fi
"$nx-strip" openreliant.elf -o stripped.elf
/opt/devkitpro/tools/bin/nacptool --create "OpenReliant" "OpenReliant" "$(sed -n 's/.*\.version = "\(.*\)".*/\1/p' "$root/build.zig.zon")" openreliant.nacp
/opt/devkitpro/tools/bin/elf2nro stripped.elf openreliant.nro --icon="$root/switch/icon.jpg" --nacp=openreliant.nacp
ls -la openreliant.nro
