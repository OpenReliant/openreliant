# Platform

The `openreliant` executable runs the game on SDL3, which stands in for everything the original takes from Windows: the Win32 window and message loop, DirectDraw and Direct3D 7, and DirectInput. The game's own code, under [`src/engine/`](../../src/engine), reaches the platform only through [`src/platform/`](../../src/platform), so the same code builds for macOS, Linux and Windows.

| Module | In place of |
|---|---|
| [`platform/window.zig`](../../src/platform/window.zig) | The window and message loop `WinMain` runs, and the flip to the screen |
| [`platform/gpu.zig`](../../src/platform/gpu.zig) | Direct3D 7's device, `IDirect3DDevice7`, which the driver draws with ([Renderer](renderer.md#the-gpu-device)) |
| [`platform/keyboard.zig`](../../src/platform/keyboard.zig) | DirectInput's keyboard: SDL's scan codes as DirectInput's (`DIK_*`) |
| [`platform/joystick.zig`](../../src/platform/joystick.zig) | DirectInput's joystick: SDL's joysticks and gamepads as the device the game reads into `DIJOYSTATE` |
| [`platform/audio.zig`](../../src/platform/audio.zig) | The wave-out device Miles played through; OpenAL Soft or OpenReliant's own mixer plays the game's sound into it ([Sound](sound.md)) |
| [`platform/openal.zig`](../../src/platform/openal.zig) | Miles's 3D providers: the game's sound calls played by OpenAL Soft ([Sound](sound.md#openal-soft)) |
| [`platform/video.zig`](../../src/platform/video.zig) | FFmpeg's decoders of Bink, VP9, MP3, FLAC, Vorbis and Opus: the movies' packets, the crew's lines, and mods' music, lines, sounds and movies ([Movies](#movies)) |
| [`platform/fonts.zig`](../../src/platform/fonts.zig) | Nothing: the outline fonts' glyphs, drawn by FreeType ([Fonts](#fonts)) |
| [`platform/macos.zig`](../../src/platform/macos.zig) | Nothing: what macOS needs around SDL ([macOS](#macos)) |
| [`openreliant/main.zig`](../../src/openreliant/main.zig) | `WinMain`: opening the game's files and running the frame loop |
| [`openreliant/install.zig`](../../src/openreliant/install.zig) | The installer on disc 1, `SETUP.EXE`: unpacking `LANCER.CAB` and copying the disc's `GAME/CAB` files |

SDL comes from the [castholm/SDL](https://github.com/castholm/SDL) package, which builds it from source for the target, so no SDL has to be installed. `build.zig` translates its header into the `sdl` module the platform layer imports. OpenAL Soft is built from source the same way, by [`deps/openal-soft`](../../deps/openal-soft/build.zig), into the `al` module, FFmpeg by [`deps/ffmpeg`](../../deps/ffmpeg/build.zig), into the `av` module, and FreeType by [`deps/freetype`](../../deps/freetype/build.zig), into the `ft` module.

## Movies

The game's movies ([Movies](../engine/movies.md)) are decoded by [FFmpeg](https://ffmpeg.org)'s Bink decoders, in place of RAD's library, and the crew's lines in the rooms by its MP3 decoder, in place of Miles's ([The crew](../engine/rooms.md#the-crew)). Its FLAC, Vorbis and Opus decoders handle mods' music, lines and sounds in those formats ([FLAC files](../formats/flac.md), [Ogg files](../formats/ogg.md)), and its VP9 decoder, with the Vorbis and Opus ones, mods' movies ([Matroska and WebM files](../formats/matroska.md)). [`deps/ffmpeg`](../../deps/ffmpeg/build.zig) builds FFmpeg 9.0.2, pinned in its manifest by the release's tag and commit, as a static library of the Bink video and audio decoders, the VP9, MP3, FLAC, Vorbis and Opus decoders, and the parts of `libavcodec`, `libavutil` and `libswresample` they need (the Opus decoder resamples with `libswresample`, and the VP9 decoder splits superframes with a bitstream filter). It compiles the files that FFmpeg's `configure --disable-everything --enable-decoder=bink,binkaudio_rdft,binkaudio_dct,mp3float,flac,vorbis,opus,vp9 --disable-asm --disable-pthreads --disable-autodetect` would build for a program that uses the decoding calls, with the settings those files read. It is plain C for any processor, without assembly or threads, and like OpenAL Soft it is always built optimized, whatever the game is built as. Its assertion messages hold their source files' paths, which Clang writes with the target's separators (`-ffile-reproducible`), so that Windows and the other systems build the same `openreliant.exe`. None of FFmpeg's GPL parts are built.

[`platform/video.zig`](../../src/platform/video.zig) sets each decoder up as FFmpeg's demuxer would, and gives the engine the pictures, 4:2:0 in BT.601's limited range or as a VP9 frame says, and the sound, as 16-bit samples rounded as FFmpeg's conversion rounds them. The pictures and the sound match what the `ffmpeg` tool decodes from the same files with its plain C code (`-cpuflags 0`), to within the last bit of a sample. Since it is built without threads, FFmpeg is only called from the game's thread.

## Fonts

The outline fonts that draw the interface's text at the window's resolution ([Outline fonts](../formats/fnt.md#outline-fonts)) are drawn by [FreeType](https://freetype.org). [`deps/freetype`](../../deps/freetype/build.zig) builds FreeType 2.15.0, pinned in its manifest by the release's tag and commit, as a static library of its TrueType and CFF drivers, which read TrueType and OpenType fonts, the modules they need, its auto-hinter and its anti-aliasing rasterizer, with the upstream's own options. It is built optimized whatever the game is built as, as FFmpeg is. OpenReliant takes FreeType under the FreeType License, whose credit the README gives.

[`platform/fonts.zig`](../../src/platform/fonts.zig) opens each font from its file in memory, and draws a glyph at the size the engine asks for, in 64ths of a pixel to the em, its strokes made as much wider or narrower as the engine asks (`FT_Outline_Embolden`), anti-aliased, with FreeType's light hinting, which fits the glyphs' heights to the pixels and leaves their widths as the outlines have them. FreeType is called from the game's thread alone.

The two fonts built into OpenReliant are Newtown, in [`deps/newtown`](../../deps/newtown/README.md), and Play Bold for Cyrillic text, in [`deps/play`](../../deps/play/README.md). Each folder gives the font's source and licence, and the build puts both fonts in the executable.

## Running

```bash
make play                                      # builds the transport and runs game/install
make build                                     # builds both executables
zig build sltool                               # builds the tool without the game
make test                                      # runs the tests with multiplayer
zig build check -Dgns-prefix=<prefix>          # compiles without linking
```

To build the game directly with Zig, first build the pinned transport for the target. For example,
on an Apple silicon Mac:

```bash
python3 scripts/build_transport.py /tmp/openreliant-transport aarch64-macos.15.0
zig build --release=fast -Dtarget=aarch64-macos.15.0 \
  -Dgns-prefix=/tmp/openreliant-transport/aarch64-macos.15.0/prefix
```

For other supported targets, use the matching target with both commands. Pass `-Dstrip` to omit
debug information. The build fails if the transport is missing, so every game executable supports
multiplayer.

`openreliant [<game-directory>] [<option>...]` runs in the game's installed directory, or the one given, and reads `resource.hog` and `tcachehw.dat` from it as the original does ([`bigfile.zig`](../../src/engine/game/bigfile.zig)). It finds each of the game's files and folders in any case, as Windows does, on every system ([`files.zig`](../../src/engine/files.zig)). It has no data of its own: without those files it reports what it needs and exits.

`openreliant --help` lists the options, the keys OpenReliant adds, and the commands. Each command's `--help` shows its own, and the guide describes them ([Configuration and options](../guide/configuration.md)). An invalid option or value is named in one line, and `openreliant` exits with status 2. The page comes from one table in [`options.zig`](../../src/openreliant/options.zig), which the compiler holds to having help for every option, and [`help.zig`](../../src/openreliant/help.zig) wraps it to 80 columns at compile time.

OpenReliant's own options can also be kept in the game's `starlancer.ini`, in its `[OpenReliant]` section, which the original never reads ([`settings.zig`](../../src/openreliant/settings.zig)); the guide lists the keys ([OpenReliant's settings](../guide/configuration.md#openreliants-settings)). `Original` is read first, as `--original` comes first on a command line, and the other keys change what it set. The command line's options change them for the run, and `--screenshot` leaves them out, so that a screenshot comes out the same for everyone.

It opens the game's [front end](../engine/front-end.md), whose main menu starts a mission or a campaign through [the Reliant's rooms](../engine/rooms.md), or plays at once the mission `--mission` names ([Missions](../engine/missions.md)), read as the game reads it, drawn through the ported pipeline and driver with the GPU ([Renderer](renderer.md)). Mission 0, OpenReliant's sandbox, is a standard mission file, which the build compiles from its mission source, [`mission0.mission.luau`](../../src/openreliant/mission0.mission.luau), and installs as `missions/mission0.dte` beside `bin`, for `sltool` and the original, and which `openreliant` carries and plays where the game has no mission 0. Its scene: the Reliant at the origin, facing along Z, from whose first four tubes the player's ship and three wingmen, listed in the player's wing, launch ([Launches](../engine/launch.md)); ahead, a wing of four Sabres facing the Reliant, and beyond them the Badanov, the smallest of the Coalition's capital ships, turned across the way. Past the Badanov, outside the action's sphere, lies a little field of twelve rocks, the seven asteroids in turn, placed and turned once from a fixed seed and kept in the source as they came out. Its script's start part makes the Reliant's flight group, then every other, sets the rocks tumbling in place under Random Spin Slow, plays the launch's music and starts the wing's launch, as mission 1 does. Meanwhile the Reliant and the Badanov hold their fire (`DisableGuns`): the Huge Guns lead a target up to a quarter of their shots' life away, which reaches well past the Badanov, and would fire over the launch beside the player's hangar. Once the wing is out, it frees their guns and gives the ships their orders ([Orders](../engine/orders.md)): the Reliant and the Badanov under Fly at a tenth of the Reliant's speed, the Sabres under Fight against the player and each wingman against a Sabre, the mission's music follows the launch's, and the script clears the player's ship to land, as mission 1's does once the Reliant jumps in, so that PERMISSION TO LAND brings it down on the Reliant ([Landing](../engine/orders.md#landing)), which ends the mission. The player's ship flies under Player Control, which reads the player's controls, once its launch ends. The Sabres' pilot is record 42 of `pilotstats.bin`, one of its weakest, where `create_object` gives a Sabre the sharp pilot of record 66, so the player's missiles mostly get past their countermeasures, and an ejected pilot fares each way as likely. The game's bindings drive the camera ([Controls](../engine/controls.md), [Camera](../engine/camera.md)): keys 1 to 8 pick the cockpit, left, right, rear, flyby, target, external and missile views, the cockpit key cycles the cockpit mode while in it, and in the target and external views the arrow keys orbit and Shift with up or down zooms. Added for OpenReliant ([`test_keys.zig`](../../src/openreliant/test_keys.zig)), in the sandbox alone: F2 and F3 start the mission again with the loadout's ship the previous or next ship type, passing over any whose files the game lacks, and F4 brings another wing of Sabres in front of the player. In any mission, Alt and Enter switch between the window and the full screen. Escape opens the game's [pause menu](../engine/pause-menu.md), whose RESTART starts the mission again. A mission the front end or the rooms start flies at once; LEAVE MISSION goes back to the front end, and so does the mission's end, the camera having watched the player's ship's [end](../engine/objects.md#destruction), the ship having landed, or the mission's script having ended it, where the game would go to its debriefing. A mission `--mission` names flies at once; its LEAVE MISSION quits, and at its end the pause menu opens over the last frame, where RESTART, or CONTINUE, flies it again in the same ship; `--no-pause-menu` and a screenshot start it again at once. A ship that does not launch is shown in view 0 in the cockpit mode the options' setting picks, or, in the chase mode where its radius is larger than the distance that view sits behind it, in the external view, which orbits at a distance worked out from its size, so that a capital ship or a station is seen whole.

A Zig built for Intel Macs runs under Rosetta on Apple silicon and builds for Intel by default. `make play` asks for Apple silicon, and `build.zig` then hands SDL and the linker the SDK's paths from `xcrun`.

## Installing the game's files

`openreliant install [--from <disc>]... [--translation <files>] [--force] <directory>` makes the same install as a full install with the original installer, without writing to the registry or the system's folders:

1. From disc 1, it unpacks `LANCER.CAB` into the directory, without the cabinet's top-level `CAB` folder, and copies the files from the disc's `GAME/CAB` folder next to them.
2. It copies disc 1's archive, `GAME/CD1.HOG`, next to them as `CD1.HOG`.
3. It copies disc 2's archive, `GAME/CD2.HOG`, as `CD2.HOG`.

`--translation` then writes a fan translation's two modules of strings over the install's, from a folder that holds them or from the Slovak translation's patcher ([Fan translations](../formats/translations.md)). Without discs it adds the translation to the install already in the directory.

The result is the directory `openreliant` runs from, and it is the same on every system. The discs' archives hold the movies, the briefings (`.box`) and the debriefings' lines (`.mp3`), with the sprites and the sound banks of the screens that show them. `make game` uses the installer to create `game/install`. For user walkthroughs, see [User guide: Installation](../guide/installation.md).

A disc can be a disc image, raw (`.bin`) or cooked (`.iso`), which is read with the project's own readers ([Disc images](../formats/disc-images.md)), or a folder with the disc's files, which is how a mounted disc appears. `--from` names one, and is given once for each disc, in either order. File names on a disc are matched case-insensitively, as on Windows, because Linux shows discs without Joliet names, like StarLancer's, in lower case. The files copied from the discs keep the upper-case names the discs give them.

Without `--from`, the installer searches the drives for the discs:

| System | Where it looks |
|---|---|
| Windows | CD drives that contain a disc, including mounted disc images |
| Linux | Mount points of ISO 9660 and UDF file systems, read from `/proc/self/mounts` |
| macOS | The volumes in `/Volumes` |

It installs from disc 1, then looks for disc 2. When disc 2 is not in a drive and the installer runs in a terminal, it asks for disc 2 and looks again each time Enter is pressed, until disc 2 is found or `skip` is typed. At a terminal, copying an archive shows how far it has progressed. On Windows the installer finds the console with `GetConsoleMode`, which also works under Wine, where the standard library's check reports none.

Without disc 2, the install proceeds without its archive and explains how to add it: disc 2 alone, named or in a drive, adds its archive to the existing install in the directory.

It identifies the discs by their files:

| Disc | Identified by |
|---|---|
| Disc 1 of a known release | `LANCER.CAB` with the size of a release the installer knows ([Releases](../guide/installation.md#releases)) |
| Disc 1 of another release | `LANCER.CAB` with any other size; only installed with `--force` |
| Disc 2 | The volume label `SL_CD2`, or `GAME/CD2.HOG` |

With disc 1 in more than one drive, a known release is selected over an unknown release.

The install halts if a filename in the cabinet would extract outside the target directory. Once disc 1 is installed, the installer verifies that startup files needed by the engine are present, and reports the first missing file.

The original game reads its paths from the registry key `HKLM\Software\Microsoft\Microsoft Games\Starlancer\1.0` (`install_paths_read`). For a full install (`InstallType` 3) or when the key is absent, it opens `cd1.hog` and `cd2.hog` from the installation directory (`cd_hog_open`) rather than from the CD in the drive. OpenReliant reads them as a full install does, from the game's folder ([Movies](../engine/movies.md#the-discs-archives)).

The cabinet is unpacked with [libarchive](https://libarchive.org), which [`deps/libarchive`](../../deps/libarchive) builds from source for the target, using the build script of the [allyourcodebase/libarchive](https://github.com/allyourcodebase/libarchive) package. It needs libarchive 3.8.10 or later: the LZX decoder of 3.7.9 fails on the German release's `LANCER.CAB`, and that of 3.8.9 on the English release's ([libarchive#3542](https://github.com/libarchive/libarchive/issues/3542)).

## Missions

`openreliant missions [<game-directory>]` ([`missions.zig`](../../src/openreliant/missions.zig)) lists the missions a game's folder holds, the loose files in its `missions` folder and the members of `resource.hog`, with OpenReliant's own mission 0, built in, where the game has none, and reads and binds each as a mission's start does ([Missions](../engine/missions.md)), showing where each comes from and what its file holds: its counts of ships, flight groups, triggers and script bytes, its format flags, and the ship type and name of the player's own record. It exits with status 1 where a mission fails to bind, so a mission of one's own can be checked before it is played. `make check-missions` runs it on `game/install`.

## Joysticks and gamepads

[`platform/joystick.zig`](../../src/platform/joystick.zig) replaces DirectInput's joystick support. Each controller that SDL detects is presented to the game as a DirectInput-style joystick device (`engine.input.JoystickDevice`). As in the original, the game sets a range for each axis it uses and a dead zone for the device, and reads the device into a `DIJOYSTATE` at every simulation step ([Controls](../engine/controls.md#devices)). [`docs/guide/controllers.md`](../guide/controllers.md) is the user guide.

- SDL reports axes from -32768 to 32767. The platform maps them to the range the game set, applying the dead zone the way DirectInput does: inside the dead zone the axis reads as the center of its range, and outside it the remaining travel is scaled to cover the full range.
- Hats are converted to DirectInput point-of-view values: hundredths of a degree clockwise from forward, or centered. Opposite directions pressed together cancel out.
- `DIJOYSTATE` has room for 32 buttons and four hats. Any hat beyond that is ignored. **Improvement:** OpenReliant also keeps the state of up to 256 buttons for the stick and for each other controller (`input.Presses`), and bindings can use all of them.

The game flies with one controller, selected by `platform.joystick.choose`: if `Joystick` is set in `JoyConfig`, the first controller whose name contains that text, or the one that its serial number or `#n` gives, as in a line of `Controllers` (`platform.joystick.preferred`). Otherwise the first joystick that is not a gamepad or a standalone throttle, then the first gamepad.

**Improvement:** when that controller is a plain joystick, other controllers can join it (`platform.joystick.Lineup`). Every other attached joystick joins it, up to 16. Gamepads never join. The player can name them in the `Controllers` section of `starlancer.ini`, one line each, up to 16 lines: a name, then part of the controller's name, then optionally `, serial` and its serial number, or `#n` for the nth controller with that name (`platform.joystick.Named`). SDL gives a joystick's serial number only while it is open, so `platform.joystick.attached` opens each joystick for a moment to read it, at each connection and disconnection. Named controllers join first, in the order of the section. `platform.joystick.Setup.read` logs each line of the section that it leaves out, and `platform.joystick.Lineup.choose` logs a controller that two lines name. The automatic choice of the stick takes a controller that the section doesn't name first. When every controller is named, it takes a named joystick that is not a throttle, not pedals (by "rudder" or "pedal" in its name), and not used by `XAxis`, `YAxis`, `ThrottleAxis` or `TwistAxis`, so that a line that names the stick keeps it the stick. If there is none, it takes any controller that is not named, and otherwise there is no stick. A controller that the section doesn't name gets a name from a word of its device's name, such as `BOX`, but never a word that a binding reads otherwise, such as `BUTTON`, `JOY` or `SHIFT`, and `unnamedSpec` gives the line that would name it. Once a binding uses one of its buttons, saving the controls writes that line to `Controllers` (`interface.saveControllerNames`). A controller whose name has "throttle" in it counts as a throttle, like one SDL reports as one. A line that names the stick gives its buttons a name to show (`Lineup.stick_alias`). `ThrottleAxis` and `TwistAxis` take an axis of the stick, as before, or a name and an axis number on that controller (`platform.joystick.Choice`). A name that the section doesn't have, other than `THROTTLE`, is logged and read as the automatic choice, as any text was before names were added. While `ThrottleAxis` is not set, or gives `THROTTLE` while the section doesn't name it, the first throttle joins as `THROTTLE`, and gives the throttle when `ThrottleAxis` is not set. `platform.joystick.Rig` presents the controllers to the game as one `JoystickDevice`: the stick gives X, Y, its buttons, its hats and the rumble, and its throttle and twist unless another controller gives them. The game sets the ranges and the dead zone on each controller. When the stick, or a controller that gives an axis, is disconnected, the rig reads as unplugged and the driver builds a new one from the controllers that are left. A throttle that reads 0 until then would be full throttle for the game. Another controller that is disconnected only reads as no buttons down until then. When the controller that gave the throttle is gone, the new rig leaves the stick's own throttle axis unread (`platform.joystick.Lineup.keepKeys`), so that the speed stays on the keys instead of jumping to where that axis is. A controller that fails to open is logged and left out of the rig, and the rig still counts it, so that the driver doesn't open the rig again at each connection. `XAxis` and `YAxis` can also take their axis from another controller, and each role has its own inversion (`XInvert`, `YInvert`, `ThrottleInvert`, `TwistInvert`) and its own dead zone (`XDeadZone` and the others), which replaces the one the game sets for the whole device (`Layout.dead_zones`). On a gamepad, the inversions and dead zones of X, Y and the twist apply to the left stick and the right stick's horizontal axis. When `XAxis` or `YAxis` names a controller that isn't attached, the stick keeps its own axis for it. An axis that a setting chooses on the stick is taken from any role left to the automatic choice that would also read it, such as the guessed throttle of a HOTAS with `XAxis=2`. The rig also reports each controller's axes as SDL reads them, and what the game uses each one for (`JoystickDevice.VTable.rawAxes`, `Capabilities.roles`), which the CONTROLLER tab shows. The rig reads the buttons of each other controller into its own set of `input.Presses`, and reports their names (`Capabilities.others`), from the controllers that actually opened (`Rig.lineup`).

When a controller is connected or disconnected, SDL sends an event, and the driver selects the controller again and reloads the settings with `load_key_config`, since bindings depend on the controller type. A controller that is disconnected reads as centered, with no buttons pressed.

### Joysticks

SDL numbers a joystick's axes in the same order on every system (X, Y, Z, Rx, Ry, Rz, then sliders), but does not report which of these axes a given joystick possesses. The platform therefore guesses the throttle and twist axes from the count of axes, based on common hardware:

| Axes | X | Y | Throttle | Twist | Typical device |
|---|---|---|---|---|---|
| 2 | 0 | 1 | | | Old gameport sticks |
| 3 | 0 | 1 | 2 | | Sticks with a throttle wheel |
| 4 | 0 | 1 | 3 | 2 | Most flight sticks: X, Y, twist and a throttle slider |
| 5 | 0 | 1 | 2 | 3 | HOTAS sets |
| 6 or more | 0 | 1 | 2 | 5 | HOTAS sets with X, Y, Z, Rx, Ry and Rz |

If SDL identifies the device as a standalone throttle, its first axis is the throttle. If SDL identifies it as a gamepad but has no mapping for it, axis 2 is the twist and there is no throttle. The game receives the throttle as its Z axis and the twist as Rz. `ThrottleAxis` and `TwistAxis` in `JoyConfig` override the guess with an SDL axis number, or -1 for none. `ThrottleInvert=1` reverses the throttle, for levers that report their highest value when pushed forward.

### Gamepads

A controller that SDL maps as a gamepad is presented to the game as a joystick with a fixed layout (`input.GamepadButton`): the left stick is X and Y, the right stick's horizontal axis is the twist, the D-pad is the hat, and there are 32 buttons. Buttons 0 to 25 are SDL's gamepad buttons in SDL's order, 26 and 27 are the triggers (pressed past a quarter of their travel), and 28 to 31 are the right stick's four directions (pushed past half). Gamepads have no throttle axis, so the throttle is controlled with ACCELERATE and DECELERATE, which gamepads bind to the right stick's up and down.

SDL's built-in database covers Xbox, PlayStation and Nintendo controllers and many others. A `gamecontrollerdb.txt` file in the game folder can add mappings, in SDL's format, for gamepads SDL does not recognize.

### Improvements

Deliberate differences from the original's joystick support:

- Gamepads get their own default bindings (`input.gamepad_buttons`) and have `TwistEnable` on by default, so the right stick rolls. The original treated a gamepad like any other joystick.
- A joystick is preferred over a gamepad. The original preferred joysticks with force feedback.
- Any controller that rumbles plays the force-feedback effects as rumble, gamepads among them, where the original played them on a force-feedback joystick alone ([Controls](../engine/controls.md#force-feedback)). The `ForceFeedback` setting in `starlancer.ini` turns them off.
- Controllers can be connected and disconnected while the game runs. The original only looked for a joystick at startup.
- The `DeadZone`, `Joystick`, `ThrottleAxis`, `TwistAxis` and `ThrottleInvert` settings and the `gamecontrollerdb.txt` file are new. The original game ignores them.
- Two bugs in how `load_key_config` reads bindings are fixed ([Controls](../engine/controls.md#bindings)).

### Listing controllers

`openreliant joysticks [<game-directory>] [--watch]` lists the connected controllers, shows which ones the game will use and for what (the stick, or a named controller and the axes it gives), each one's serial number, the `Joystick=` line that picks it and the `Controllers` line that names it, and for joysticks which axis is used for what, marking whether the throttle's and the twist's come from `starlancer.ini` or the automatic choice. It reads the settings from the game's `starlancer.ini`. With `--watch`, it shows the selected controller's state as the game sees it until you press Ctrl+C: the values the game reads, the buttons held down by number, with a gamepad's name for each, and for a joystick every axis by its number, as a share of its travel, with what the game uses it for. On a terminal it redraws the view in place with ANSI escape codes, each line cut to 79 columns so that it does not wrap. Otherwise, as into a file, it prints each view that differs from the last after a blank line.

### Testing

The unit tests in `platform/joystick.zig` use SDL's virtual controllers, modelled on real devices, on every system. `make test-controllers` also tests the Linux path end to end: in a privileged Docker container, [`scripts/controllers`](../../scripts/controllers) creates kernel virtual devices (uinput) with the USB IDs, names, axes and buttons of real controllers (an Xbox 360 controller, a DualShock 4, a Logitech Extreme 3D Pro, a Saitek X52, a gameport stick and an unknown gamepad), and checks what `openreliant joysticks` reports for each of them.

## Builds and releases

Changes go to `main` through pull requests. Each pull request, and each push to `main`, builds the executables and runs the tests on Linux, macOS and Windows ([`tests.yml`](../../.github/workflows/tests.yml)). On Windows, it also runs both executables, which checks that Windows accepts their manifest and that their version information gives the version they report. The tests run twice: in Debug, with the safety checks on, and in ReleaseFast, the mode releases are built in, where they're off. The same workflow checks the Zig code's formatting. Each pull request is also checked for the game's files and for em and en dashes ([`check-files.yml`](../../.github/workflows/check-files.yml)). `main` is protected: a pull request needs those four checks to pass before it can be merged. Pull requests are squash merged, so the pull request's title becomes the commit on `main` and has to follow Conventional Commits too. A pull request that finishes an issue says `Closes #N` in its description.

Releases come from [release-please](https://github.com/googleapis/release-please) ([`release.yml`](../../.github/workflows/release.yml), [`release-please-config.json`](../../release-please-config.json)). Commit messages follow [Conventional Commits](https://www.conventionalcommits.org): `feat` for a new feature, `fix` for a bug fix, `docs` for documentation, and `build`, `ci`, `chore`, `perf`, `refactor` or `test` for the rest, with a `!` after the type for a breaking change. From these, release-please keeps a release pull request open with the next version and the changelog so far. Before 1.0, a feature raises the minor version, a fix the patch version, and a breaking change the minor version. A patch of an earlier version comes from a release branch cut from its tag, with the fix copied onto it, such as `release/0.5` from `v0.5.0` for 0.5.1: the workflow runs on the release branches too, and release-please keeps a release pull request for the branch. On `main`, `build.zig.zon` holds the version being worked towards, so a build from `main` reports itself as a build of it, such as `0.7.0+47.gabc1234`, and accepts the mods made for it. Raise it to the next minor version once a release comes from `main`. `.release-please-manifest.json` holds the last release, from `main` or a release branch, which release-please works out the next version from: after a patch release, raise it on `main` too.

Release candidates come before a minor or major release, such as 1.1.0. During a candidate cycle, the package uses `"versioning": "prerelease"`, `"prerelease-type": "rc"` and `"prerelease": true`. A commit body with `Release-As: 1.1.0-rc.1` starts the cycle. Keep that line in the squash commit when you merge the pull request that starts it. Later fixes advance the candidate number, such as `1.1.0-rc.2`. To publish the final release, remove these three settings and put `Release-As: 1.1.0` in the commit body. Each candidate is marked as a GitHub prerelease. The game's update check reads GitHub's latest full release, so players download candidates by hand. A candidate does not tell players about later candidates, but it does tell them when the final release is out.

Merging the release pull request updates [`CHANGELOG.md`](../../CHANGELOG.md) and the version in `build.zig.zon`, tags the version, and publishes a GitHub release with that version's changelog as its notes. The workflow then builds `openreliant` and `sltool` for each system and attaches the archives, each named for the version and the system, such as `openreliant-v0.6.1-linux-x86_64.tar.gz`, so another project's workflow can download the one it needs by version, for example to pack a mod with `sltool`:

| Archive | Built on | Target |
|---|---|---|
| `linux-x86_64.tar.gz` | Linux | `x86_64-linux-gnu` |
| `linux-aarch64.tar.gz` | Linux | `aarch64-linux-gnu` |
| `windows-x86_64.zip` | Windows | `x86_64-windows-gnu` |
| `windows-aarch64.zip` | Windows | `aarch64-windows-gnu` |
| `macos-x86_64.tar.gz` | macOS | `x86_64-macos` |
| `macos-aarch64.tar.gz` | macOS | `aarch64-macos` |

As it attaches them, the workflow credits the contributors in the release's notes: each change's line gets the handle of whoever opened the pull request that brought it in, unless that is the repository's owner or a bot ([`release-credits.sh`](../../scripts/release-credits.sh)). `CHANGELOG.md` keeps the lines as release-please writes them.

With the archives, the workflow attaches `openreliant-v0.6.1-sha256sums.txt`, which lists the SHA-256 of each archive in the format `sha256sum --check` reads. Each archive, and each executable in it, also gets a build provenance attestation ([`actions/attest`](https://github.com/actions/attest)), signed through Sigstore, which names the workflow run that built the file and its commit. `gh attestation verify openreliant-v0.6.1-linux-x86_64.tar.gz --repo OpenReliant/openreliant` checks an archive, and works the same for an executable taken out of one, such as a `sltool.exe` that an antivirus flags.

Run by hand from the Actions tab, the workflow builds all six and keeps the archives as the run's artifacts, but publishes nothing and makes no attestations.

The Discord release feed runs after GitHub has the downloads. The Discord
[commits workflow](../../.github/workflows/discord-commits.yml) posts each new
commit on `main`. The webhooks are stored in the repository's Actions secrets
as `DISCORD_RELEASES_WEBHOOK` and `DISCORD_MAIN_COMMITS_WEBHOOK`.

The build gives `openreliant` and `sltool` their version ([`version.zig`](../../src/version.zig)), which `--version` and the top of `openreliant --help` and of `sltool help` show. It is the version in `build.zig.zon`, followed by what `git describe` says of the checkout as SemVer build metadata when it is not exactly a release:

| Checkout | Version |
|---|---|
| The release's tag | `0.2.0` |
| 12 commits past it | `0.2.0+12.gabc1234` |
| With uncommitted changes | `0.2.0+12.gabc1234.dirty` |
| No git or no tags, as in a source archive | `0.2.0` |

Each archive holds the executables, `openreliant` and `sltool`, the README, the license and the changelog, and no game files. Every build names its target explicitly, so it is built for its architecture's baseline processor and runs on any machine of that kind. The macOS builds need macOS 15 or newer. The Linux builds need glibc 2.31 or newer, and SDL loads the display, sound and input libraries at run time. The Windows builds need Windows 10 or newer. The macOS builds are not signed, so macOS blocks them until the quarantine flag is removed with `xattr -d com.apple.quarantine openreliant sltool`. The Windows builds are not signed either ([#1155](https://github.com/OpenReliant/openreliant/issues/1155)).

All six release builds link the multiplayer transport into `openreliant` and include its dependency licenses. The [release build action](../../.github/actions/build-transport/action.yml) builds the libraries for the executable's target. The [headless session check](transport-probe.md#run-a-direct-ip-session-in-openreliant) uses that same build with throwaway test certificates read at runtime.

On Windows, both executables carry OpenReliant's icon ([The icon](#the-icon)), and version information, which Windows shows in a file's properties and in the Task Manager: the product name, OpenReliant, the version, a description and the copyright. `build-resources` writes the script that names the icon and gives the version information for each program, with the version above and no build time, so the builds stay reproducible ([`build_resources.zig`](../../src/tools/build_resources.zig)). They also carry a manifest ([`windows.manifest`](../../src/windows.manifest)), which says that they are made for Windows 10 and 11, run with the user's rights, handle each display's scaling themselves, accept long paths and use UTF-8 as their code page. Zig's [rc package](https://codeberg.org/ziglang/rc) compiles both, without the system's headers, so every system builds the same bytes.

release-please opens its pull request with the workflow's own token, which needs "Allow GitHub Actions to create and approve pull requests" turned on in the repository's Actions settings. GitHub does not run workflows for pull requests opened with that token, so the release pull request never gets its checks, and an admin merges it past the branch protection.

## Using the library in another project

Another Zig project, such as [OpenReliant Editor](https://github.com/OpenReliant/openreliant-editor), can add OpenReliant to its `build.zig.zon` with `zig fetch --save` and import two of its modules:

- `openreliant`, the library: the readers and writers of the game's files, the engine and its tables
- `source_parser`, which parses mission source and builds it into a mission file, as `sltool dte build` does ([Mission source](../formats/mission-source.md)).

```zig
const openreliant = b.dependency("openreliant", .{ .target = target, .optimize = optimize });
module.addImport("openreliant", openreliant.module("openreliant"));
module.addImport("source_parser", openreliant.module("source_parser"));
```

Besides the source, the package holds the guide's definitions and reference pages, which the modules embed, and the example mods, which the scripting module's tests embed. The project fetches every library the game builds on too, not only the ones these modules use ([#1204](https://github.com/OpenReliant/openreliant/issues/1204)).

## The icon

OpenReliant's icon is the letters OR in Newtown on the website's dark sky ([`assets/icon`](../../assets/icon/README.md)). On Windows, the executables carry it, and SDL gives the window the executable's icon. On macOS and Linux, the game gives its window the icon as PNGs at 256 and 512 pixels, which SDL decodes (`Window.setIcon`), and macOS shows it in the Dock. A Wayland compositor without the protocol for a window's icon shows its own. `make icon` makes the icon's PNG, ICO and ICNS files from its SVG.

## The pointer

The front end, the Reliant's rooms and the pause menu draw the game's own pointer, and the system's is hidden over the window meanwhile. In flight the system's pointer is hidden in full screen, where the original's screen showed none, and in a window once it has rested over it for two seconds. It shows again as soon as it moves (`Window.showPointer`). While the mouse steers the ship, the window holds it, its pointer hidden (`Window.holdMouse`).

## Frames

The window is drawn into at the display's own density. With vsync, the default, the display paces the frames: each waits for the display the window is on, at its refresh rate. Without it, frames are held to that display's refresh rate, or to `--fps`. `--fps` holds them to its rate with vsync too. The game's clock ticks 100 times a second, so past 100 frames a second some frames show the same moment of the game. Objects move on every fourth tick ([Game loop](../engine/loop.md)).

SDL's GPU interface runs on Metal on macOS and on Vulkan on Linux and Windows: the game's shader comes as SPIR-V and in Metal's language, not as DXIL for Direct3D 12.

## macOS

Launched, AppKit looks for windows of an earlier run to restore before SDL's own setting against it takes effect, which can hold the first frame back by seconds. `macos.zig` registers `ApplePersistenceIgnoreState` for the run before SDL starts, as SDL itself does later.

AppKit fills in the menu bar's menus the first time it looks through them for a key's shortcut, which it does for every key pressed: the Apple menu, the Window menu's items for moving and resizing windows, and the Services menu. That takes long enough to hold up the frame of the first key pressed in flight, so `macos.fillMenus` has AppKit do it as the window opens. It sends AppKit F19 going down and up, alone and with every modifier held, a key that no menu item takes. The events are made from Core Graphics events, as the keyboard's are, since AppKit fills in its menus only for those. The game sees F19 pressed and released, which leaves its keys as they were.
