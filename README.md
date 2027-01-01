# Switch tests

A throwaway branch for the Nintendo Switch proof of concept. Of OpenReliant it holds only the file
check, and it is not meant to be merged.

- `switch-driver-tests.yml` builds the Vulkan test programs of
  [nxvk](https://github.com/PalindromicBreadLoaf/nxvk), Mesa's NVK driver for the Switch, unchanged.
- `switch-sdl-test.yml` builds `sdl-test`, which draws with OpenReliant's shaders through
  [sdl3-nx](https://github.com/nx-mod/sdl3-nx) and nxvk, and tests sound, controllers and docking.

Each workflow names the commits it builds. nxvk's own files are GPL-2.0-or-later.
