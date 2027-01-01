#!/usr/bin/env bash
# Builds the SDL test as a .nro, in devkitPro's image with the checkouts at /work.
set -euo pipefail

nx=/opt/devkitpro/devkitA64/bin/aarch64-none-elf
portlibs=/opt/devkitpro/portlibs/switch
libnx=/opt/devkitpro/libnx
arch="-march=armv8-a+crc+crypto -mtune=cortex-a57 -mtp=soft -fPIE"
out=/work/out
mkdir -p "$out"

ls "$portlibs/lib/libEGL.a" "$portlibs/include/EGL/egl.h" "$libnx/lib/libdeko3d.a" "$portlibs/lib/libexpat.a" || true

# libnx passes sysctlbyname to its network service, and waits for ever when that isn't started.
cmake -S /work/sdl -B /work/sdl-build -G "Unix Makefiles" \
    -DCMAKE_TOOLCHAIN_FILE=/opt/devkitpro/cmake/Switch.cmake -DCMAKE_BUILD_TYPE=Release \
    -DSDL_SHARED=OFF -DSDL_STATIC=ON -DSDL_TESTS=OFF -DSDL_EXAMPLES=OFF -DSDL_TEST_LIBRARY=OFF \
    -DHAVE_SYSCTLBYNAME=OFF \
    -DSDL_INSTALL=OFF -DSDL_VULKAN=ON -DSDL_RENDER=OFF -DSDL_CAMERA=OFF
grep -E "SDL_(GPU|VIDEO|AUDIO_DRIVER|JOYSTICK)_[A-Z0-9_]+ 1" -r /work/sdl-build/include* | sed 's/.*define //' | sort -u
cmake --build /work/sdl-build -j"$(nproc)"

flags="$arch -O2 -g -Wall -ffunction-sections -fdata-sections -D__SWITCH__ -D_GNU_SOURCE -DVK_USE_PLATFORM_VI_NN"
cd "$out"
"$nx-gcc" $flags -I/work/out -I/work/sdl/include -I"$libnx/include" -c /work/test/sdl-test/main.c
"$nx-gcc" $flags -I/work/sdl/src/video/khronos -I"$portlibs/include" -I"$libnx/include" -c /work/test/sdl-test/switch.c
"$nx-gcc" $flags -I"$libnx/include" -c /work/nxvk/switch/smoke/nvk_compat.c
"$nx-g++" -specs="$libnx/switch.specs" $arch -L"$portlibs/lib" -L"$libnx/lib" \
    -o sdl-test.elf -Wl,--gc-sections -Wl,-Map,sdl-test.map \
    main.o switch.o nvk_compat.o \
    -Wl,--whole-archive /work/driver/lib/libnvk.a -Wl,--no-whole-archive \
    -Wl,--start-group "$(find /work/sdl-build -name libSDL3.a)" /work/driver/lib/libnvk_support.a \
    -lz -lexpat -ldeko3d -lnx -lc -lm -lstdc++ -pthread -Wl,--end-group

if "$nx-nm" sdl-test.elf | grep -wE "sysctl(byname)?"; then
    echo "sysctl is still linked in" >&2
    exit 1
fi
"$nx-strip" sdl-test.elf -o stripped.elf
/opt/devkitpro/tools/bin/nacptool --create "OpenReliant SDL test" "OpenReliant" "0.1.0" sdl-test.nacp
/opt/devkitpro/tools/bin/elf2nro stripped.elf openreliant-sdl-test.nro --icon="$libnx/default_icon.jpg" --nacp=sdl-test.nacp
ls -la openreliant-sdl-test.nro
