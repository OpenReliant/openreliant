# Configuration and options

Give options when you run `openreliant`:

```bash
./openreliant [<game-directory>] [<option>...]
```

If you do not give `game-directory`, OpenReliant uses the current working directory `.`.

## The original

OpenReliant improves the look and sound of the original. `--original` turns the improvements off. An option after `--original` turns one improvement on again.

| Option | Description |
|---|---|
| `--original` | The look and sound of the original. The list below gives each change |

With `--original`, OpenReliant uses:

- 16-bit colour
- one sample a pixel
- bilinear filtering
- lighting at each vertex
- light calculated on encoded colours
- no shadows
- motion that moves with the ticks of the game
- a launching ship that is one frame behind the retainer that lowers it
- lights from the latest shots only
- muzzle flashes that light nothing, and no muzzle flashes from the turrets
- a jump flare that lights nothing
- only the effects of the force feedback itself
- camera shake from a blow only while the controller rumbles
- explosion debris that every light lights
- fireballs, rings, particles and burning bits of explosions that are as few, plain and short as in the original
- the Uber Explode as coarse and unlit as in the original, and tied to the frame rate
- smoke from a damaged ship that is as even as in the original
- shield bubbles as coarse as in the original
- tractor beams as thin as in the original
- hangar beacons that stop short of the launching ship
- a ship that lands on the Reliant at the tilt that it came in with, and a tube door that stays open
- planet atmospheres as coarse and short-lived as in the original, with terminators as hard as in the original
- rocks of the Ice Field drawn only near the middle of the view
- no visible bombardment of Titan in mission 25
- a picture on the loading screen that the width of the screen selects
- movies drawn at their size in the middle of the screen, with the blocks of Bink and its colour in steps of two pixels
- gate tunnels as coarse as in the original
- a ride through the worm that rumbles more often at a higher frame rate
- the sun and its lens flares from their small textures, and a sun glow that goes out immediately behind an object
- stars that shine up to the edge of the sun
- levels of detail that change at the same distances as in the original
- the marker for a target out of sight at the incorrect place where the original puts it
- missile sound that stays at the launch point
- no jump-in sound for the player after a long jump
- radio lines that are cut flat at their loudest, with no reverb
- the last word of Enriquez in the briefing as loud as its recording
- solid ships and missiles in the loadout
- interface text in the bitmap fonts of the game
- a plain stereo mix of the sound.

## The mission

| Option | Description |
|---|---|
| `--mission <number>` | Start this mission immediately, not the main menu. The number is the one in the file name of the mission, `mission<number>.dte`. OpenReliant loads the file from a mod, the `missions` folder of the game or `resource.hog`. Mission 0 is the sandbox of OpenReliant. It is built into `openreliant` for games that have no mission 0 |
| `--ship <type>` | The ship type to fly, with its default missiles. Give its number in `shipstats.bin` or its name, such as `predator` or `teapot:teapot` from a mod ([The records](scripting.md#the-records)). This replaces the selection on the loadout screen. By default, the ship of the mission, or the Predator in mission 0 |
| `--view <0\|1\|2>` | The start view, as the settings of the game keep it: 0 the cockpit, 1 the chase view, 2 no cockpit. By default, the view in the settings, which VIDEO on the settings screen changes. With no settings, 0 |
| `--difficulty <easy\|medium\|hard>` | The difficulty of the game: how much damage hits do to your ship, and shots to the enemy. By default, as in the game: medium with `--mission`, as at the start of a new campaign, and easy in the main menu until SET GAME DIFFICULTY sets it |
| `--music <file>` | A piece from the music folder of the game to play from the start, until the script of the mission plays its own music. By default, none |
| `--no-pause-menu` | With `--mission`, fly the mission again immediately when it ends. Without this option, the mission ends in the pause menu of the game |
| `--skip-launch` | With `--mission`, play the launch of the player without drawing it. The mission then shows from the moment the ship is out. `--screenshot-ticks` count from there |
| `--part <name\|number>` | With `--mission`, run this part of the mission script after the launch of the player, as a trigger does. Give its number, its name, or a piece of its name, as `sltool dte parts` lists them, such as `--part "antanov in"`. Letter case is not important. To run more parts, give the option again, up to 8 times. The parts run in the given order. A part runs in the current state of the mission. Thus, if a part needs ships from an earlier part, these ships can be missing |
| `--watch <name\|number>` | With `--mission`, watch this ship of the mission after the launch of the player, when the ship is there. The camera is next to the ship and moves with it. Give its number, its name, or a piece of its name, as `sltool dte ships` lists them. Letter case is not important. This is the watch view of the game, with the bars of a cutscene and no head-up display. But it does not end the mission after six seconds, as the game does. The script of the mission can still take the camera, and then keeps it |
| `--watch-from <x,y,z>` | The position from which `--watch` watches, on the axes of the ship, in multiples of its size: `x` to its right, `y` down and `z` ahead. By default, `1,-0.5,2.5`: ahead of the ship, to its right and above it |

`--skip-launch`, `--part` and `--watch` wait for the end of the launch of the player. If the player
does not launch in a mission, the launch ends 600 ticks (six seconds) after the start of the mission.

## Display

| Option | Description |
|---|---|
| `--fullscreen` | Fill the display. During play, Alt and Enter switch between window and full screen |
| `--size <width>x<height>\|<percent>%` | Draw frames of this size in pixels, whatever the size of the window. The window shows them scaled. Use this for a screenshot larger than the display. Or give a percentage of the window size, such as `50%`, to draw faster. By default, the size of the window |
| `--fps <rate>` | The maximum frames a second. Without vsync, the default is the rate of the display. 0 gives no limit |
| `--no-vsync` | Draw and do not wait for the display |
| `--fov <degrees>` | The angle up and down that the flight views show, from 34 to 94 degrees. By default, the angle of the original, approximately 64. A wider window shows more at the sides |
| `--ui-scale <percent>` | The size of the display and the pause menu, from 50 to 100 percent of the size of the menus. By default, 80: the size of the original at 800 by 600 |

## Graphics

| Option | Description |
|---|---|
| `--16-bit` | 16-bit colour, dithered |
| `--msaa <1\|2\|4\|8>` | Samples a pixel, for smooth edges. By default, 4 |
| `--filter <original\|trilinear\|crisp>` | The texture filter. By default, `crisp`: trilinear, sixteen times anisotropic, and magnified with a Catmull-Rom filter (the nebulae with a smooth cubic filter). The text of the bitmap fonts is drawn crisp from the coverage of its glyphs |
| `--no-bloom` | Draw without the bloom around bright objects |
| `--no-volumetric-light` | Draw without the sunlight between the ships: its shafts behind hulls, its glare and the glow of dust |
| `--no-hdr` | On an HDR display, keep highlights at white, not brighter ([HDR output](../port/renderer.md#hdr-output)) |
| `--hdr-white <nits\|system>` | The brightness of white in HDR, from 40 to 1000 nits. By default, the value of the system. Not on macOS |
| `--hdr-peak <nits\|system>` | The maximum brightness of highlights in HDR, from 100 to 10000 nits. By default, the maximum that the system gives for the display, up to 1000. Not on macOS |
| `--no-dither` | Draw 32-bit colour without dithering |
| `--no-pixel-lighting` | Light each vertex, not each pixel, as the original does |
| `--gamma-space` | Light, blend and filter the encoded colours, as the original does, not in linear light |
| `--no-materials` | Ignore the material maps of mod textures. This removes normal maps, reflections and emissive glow, and uses the original highlights instead of the highlights of the maps ([Modding](modding.md#material-maps)) |
| `--shadows <off\|low\|high>` | Shadows from the sun. Low is soft and easy on older GPUs. High is sharp and smooth. By default, high. Without lighting at each pixel, there are no shadows |
| `--no-cockpit-shadows` | Draw no shadows in the cockpit. The ships keep their shadows |
| `--no-smooth-motion` | Move objects with the ticks of the game, a hundred a second, as the original does, not at each frame |
| `--few-shot-lights` | Light only the latest two shots of the player and the latest two shots of all other ships, as the original does |
| `--baked-lights` | Bake the steady lights of ships and stations into their hulls, as the original does. Without this option, they are lights that shine on objects near them ([Rendering](../engine/rendering.md#static-lights)) |
| `--launch-steam original\|soft` | The launch steam of the Yamato: the original brightness, or softer jets with less glare. By default, `soft`. `--original` selects `original` ([Launches](../engine/launch.md#the-yamatos-launch)) |
| `--uncompressed-textures` | Keep the pictures of mods uncompressed on the GPU, as 8-bit RGBA, not compressed in BC7 and BC5. This uses four times the memory, and the start is slower ([Modding](modding.md#compression)) |
| `--bitmap-fonts` | Draw the interface text with the original bitmap fonts, scaled up to the window. Without this option, OpenReliant draws outline fonts at the resolution of the window (the built-in Newtown, or a font from a mod) ([Modding](modding.md#fonts)) |
| `--no-mod-effects` | Do not draw the shaders of mods: their post effects, their surface and lighting functions, and their replacements for the shaders of OpenReliant ([Post effects](scripting.md#post-effects)) |

## Sound

| Option | Description |
|---|---|
| `--hrtf` | Place the sounds for headphones, whatever the output. By default, OpenReliant does this when the output is headphones |
| `--no-hrtf` | Place the sounds for speakers, whatever the output |
| `--no-reverb` | Play the sounds around you, the cockpit voice and the rooms of the Reliant without reverb |
| `--no-compressor` | Do not change the loudness of the mix. Only keep its peaks in control |
| `--no-sound` | Play without sound |

## Other options

| Option | Description |
|---|---|
| `--no-mods` | Start without the mods in the `mods` folder of the game ([Modding](modding.md)) |
| `--mods <mod,...>` | Start with only these mods, up to 64, in this order, whatever the mods screen has turned on. Give the name of a mod in the `mods` folder of the game, or the path to the folder or `.hog` file of a mod in a different location. If a mod needs a different mod, it loads only if that mod comes before it. The mods screen stays closed, so its list does not change. `--no-mods` overrides this option ([The mods screen](modding.md#the-mods-screen)) |
| `--no-intro` | Start without the three movies that the game plays at the start. `--mission` and `--screenshot` also skip them |
| `--developer-mode` | The tools to write mod scripts. F11 opens the scripting console when a mod has scripts. The scripts of folder mods reload when you save them or their shaders ([Scripting](scripting.md#the-console)) |
| `--editor-link` | Listen for a mission editor or a script debugger, such as `openreliant debug`, on the address of this computer, 127.0.0.1. The editor or debugger can then pause the mission, and stop and step its script, as the editor link of the original does ([Debugging mission scripts](debugging.md)) |
| `--editor-link-port <port>` | With `--editor-link`, the port to listen at. By default, 22539 |
| `--no-update-check` | Do not look for a newer release of OpenReliant, and do not read the catalogue of mods on the mods screen. By default, OpenReliant looks at the start. It logs a newer release and shows it one time in the main menu. The mods screen tells you which mods have an update ([Newer releases](#newer-releases)) |
| `--screenshot <file.png>` | Save a PNG from a hidden window and quit. To set the image size, use `--size`. The run skips the controls and the `[OpenReliant]` settings, uses the highest `[Device]` details, and keeps disabled mods off |
| `--screenshot-ticks <ticks>` | With `--screenshot`, the number of game ticks to run first, one a frame, so that the scene can play. By default, 2 |
| `--seed <number>` | Start the random numbers of each mission from this seed, so that a run gives the same result each time. Use it for tests. By default, as in the game, the seed comes from the clock at the start of the mission. With `--screenshot`, the seed is fixed |
| `--version` | Show the version |
| `-h`, `--help` | Show the help page |

By default, `--screenshot` uses the size of the hidden window, also with `--fullscreen`.
For automated captures, add `--no-sound` to mute the run.

## Commands

| Command | Description |
|---|---|
| `openreliant install` | Install the files of the game from the StarLancer discs into a directory |
| `openreliant joysticks` | List the joysticks and gamepads, and show which one the game uses |
| `openreliant missions` | List the missions of the game, its own and the missions in its `missions` folder, and make sure that each one loads |
| `openreliant debug` | Debug the mission script of a game that started with `--editor-link` ([Debugging mission scripts](debugging.md)) |
| `openreliant --headless [<server.ini>]` | Start the headless arena host with the settings in [server.ini](#headless-server-configuration-serverini) |

`--help` after a command shows its options.

### Missions of your own

You can put a mission file with the name `mission<number>.dte` in the `missions` folder of the game directory. The file must be stored expanded. It then plays in place of that mission, as in the original: the game reads a loose file before its own copy in `resource.hog`. The retail game ships two loose files, `mission18.dte` and `mission25.dte`. To make sure that a mission loads, run this command:

```bash
./openreliant missions StarLancer
```

It lists all the missions and where each one comes from (`loose` or `archive`). It shows what each file contains, which includes the ship type and name of the record of the player. It also tells you which missions do not load. A mission can have a name that OpenReliant shows. This name is in a section of the file that the original game ignores: see [OpenReliant's mission name](../formats/dte.md#openreliants-mission-name).

## In-flight keys

The flight keys are the keys of the game, as `starlancer.ini` binds them. Some of them:

| Key | Action |
|---|---|
| Escape | Open the pause menu |
| F1 | Open the controls ([Controllers and input](controllers.md#the-controls-screen)) |
| 1 to 8 | Camera views: 1 cockpit, 2 left, 3 right, 4 rear, 5 flyby, 6 target, 7 external, 8 missile |
| C | Open the radio menu. Its number keys call your wingmen and the base |
| F5 to F8 | Give orders to your wingmen, and ask to land |
| 0 | Save a screenshot as a PNG in the `screenshots` folder of the game directory. In the briefing, O does the same |

In the target view (6) and the external view (7), the arrow keys move the camera around the object. Shift with Up or Down zooms.

OpenReliant adds these keys:

| Key | Action |
|---|---|
| F2, F3 | In the sandbox, start again in the previous or next ship type |
| F4 | In the sandbox, bring in one more wing |
| F11 | In the developer mode, open the scripting console when a mod has scripts. This also works in the menus ([Scripting](scripting.md#the-console)) |
| Alt+Enter | Switch between windowed and fullscreen mode. The game starts in the same mode the next time |

## Configuration file (starlancer.ini)

OpenReliant reads the settings from `starlancer.ini` in the game directory. If the file is missing, each setting keeps its default. If the file exists but OpenReliant cannot read it, the log tells you. When you change a setting in the game, OpenReliant writes the file immediately, and again when the game ends. Thus, you do not lose a change when you close the window.

**Improvement:** the original writes the file over the old file. OpenReliant writes a new file and puts it in the place of the old file in one step. Thus, if a crash or a full disk occurs during the write, the old file stays complete.

The game keeps its volumes, its view and its brightness in this file:

```ini
[Sound]
Mastervolume=127
Fxvolume=80
Musicvolume=80
Speechvolume=127

[Device]
View=0
gamma=100
Transitions=1
```

`[Sound]` keeps the four volumes, from 0 to 127. AUDIO on the settings screen changes them.

`[Device]` keeps these settings:

- `View`: the view at the start of a mission. 0 is the cockpit, 1 the chase view, 2 no cockpit.
- `gamma`: the brightness, in hundredths.
- `Transitions`: 1 plays the movies between the screens of the front end and into the rooms of the Reliant. 0 does not.
- The details, which change at the next start: the texture detail (`Tdetail`: 0 low, 1 medium, 2 high), the graphic detail (`Gdetail`, the same values) and the light maps (`Lmaps`, 1 or 0).

VIDEO on the settings screen changes all of them. A screenshot that you take with `--screenshot` uses the highest details, whatever the file contains. The settings of the controller and the bindings, in `[KeyConfig]` and `[JoyConfig]`, are in [Controllers and input](controllers.md#settings).

### OpenReliant's settings

OpenReliant keeps its own settings in the same file, in its `[OpenReliant]` section. The original game never reads this section. The settings are the options above, kept from one run to the next. Options on the command line change them for that run only.

```ini
[OpenReliant]
Original=1
Bloom=1
Samples=8
```

| Setting | Values | Option |
|---|---|---|
| `Original` | 1 for the look and sound of the original. The settings below then change it. GRAPHICS in VIDEO writes it: ORIGINAL writes 1, MODERN removes the line | `--original` |
| `Fullscreen` | 1 or 0. FULL SCREEN in VIDEO and Alt+Enter set it | `--fullscreen` |
| `Size` | `<width>x<height>`, or a percentage of the window size such as `50%`. RESOLUTION in VIDEO sets it | `--size` |
| `FrameRate` | The maximum frames a second. FRAME RATE LIMIT in VIDEO sets it. 0 gives no limit. Without this setting and with vsync off, the rate of the display | `--fps` |
| `Vsync` | 1 or 0. VSYNC in VIDEO sets it | `--no-vsync` |
| `FieldOfView` | Degrees up and down, from 34 to 94. FIELD OF VIEW in VIDEO sets it. Without this setting, the value of the original | `--fov` |
| `UiScale` | A percentage from 50 to 100. UI SCALE in VIDEO sets it. By default, 80. The presets of GRAPHICS and `Original` do not change it | `--ui-scale` |
| `SixteenBit` | 1 or 0. COLOR DEPTH in VIDEO sets it: 16-BIT or 32-BIT | `--16-bit` |
| `Samples` | 1, 2, 4 or 8. ANTI-ALIASING in VIDEO sets it | `--msaa` |
| `Filter` | `original`, `trilinear` or `crisp`. TEXTURE FILTER in VIDEO sets it | `--filter` |
| `Bloom` | 1 or 0. BLOOM in VIDEO sets it | `--no-bloom` |
| `VolumetricLight` | 1 or 0. VOLUMETRIC LIGHT in VIDEO sets it | `--no-volumetric-light` |
| `Hdr` | 1 or 0. HDR in VIDEO sets it | `--no-hdr` |
| `HdrWhite` | `system` or 40 to 1000 nits. HDR WHITE in VIDEO sets it: the brightness of white in HDR. Not on macOS. The presets of GRAPHICS and `Original` do not change it | `--hdr-white` |
| `HdrPeak` | `system` or 100 to 10000 nits. HDR PEAK in VIDEO sets it: the maximum brightness of highlights in HDR. Not on macOS. `system` is the value of the display, up to 1000. The presets of GRAPHICS and `Original` do not change it | `--hdr-peak` |
| `Dither` | 1 or 0. DITHER in VIDEO sets it | `--no-dither` |
| `PixelLighting` | 1 or 0. PER-PIXEL LIGHTING in VIDEO sets it | `--no-pixel-lighting` |
| `LinearLight` | 1 or 0. LINEAR LIGHT in VIDEO sets it | `--gamma-space` |
| `Materials` | 1 or 0. MATERIALS in VIDEO sets it | `--no-materials` |
| `Shadows` | `off`, `low` or `high`. SHADOWS in VIDEO sets it | `--shadows` |
| `CockpitShadows` | 1 or 0. COCKPIT SHADOWS in VIDEO sets it | `--no-cockpit-shadows` |
| `SmoothMotion` | 1 or 0. SMOOTH MOTION in VIDEO sets it | `--no-smooth-motion` |
| `ShotLights` | 1: each shot lights the ships that it passes. 0: only the latest two shots of each side, as in the original. SHOT LIGHTS in VIDEO sets it | `--few-shot-lights` |
| `RealLights` | 1: the steady lights of ships and stations shine on objects near them. 0: they are baked into the hulls, as in the original. REAL LIGHTS in VIDEO sets it | `--baked-lights` |
| `OutlineFonts` | 1 or 0. OUTLINE FONTS in VIDEO sets it: the interface text in outline fonts, or in the bitmap fonts of the game | `--bitmap-fonts` |
| `ModEffects` | 1 or 0. MOD EFFECTS in VIDEO sets it: if the shaders of mods draw. These are their post effects, their surface and lighting functions ([Post effects](scripting.md#post-effects)), and, from the next start, their replacements for the shaders of OpenReliant. The presets of GRAPHICS and `Original` do not change it | `--no-mod-effects` |
| `Hrtf` | `auto`, `on` or `off`. 3D SOUND in AUDIO sets it: AUTOMATIC, HEADPHONES or SPEAKERS | `--hrtf`, `--no-hrtf` |
| `Reverb` | 1 or 0. REVERB in AUDIO sets it | `--no-reverb` |
| `Compressor` | 1 or 0. COMPRESSOR in AUDIO sets it | `--no-compressor` |
| `DeveloperMode` | 1 or 0. By default, 0 | `--developer-mode` |
| `TextureCompression` | 1 or 0. By default, 1: the pictures of mods are compressed for the GPU ([Modding](modding.md#compression)) | `--uncompressed-textures` |
| `UpdateCheck` | 1 or 0. CHECK FOR UPDATES in VIDEO sets it. It controls if OpenReliant looks for a newer release at the start, and if the mods screen reads the catalogue of mods for updates to the installed mods ([Newer releases](#newer-releases)) | `--no-update-check` |
| `UpdateSeen` | The newest release that the main menu showed you, such as `0.10.0`. The main menu writes it | |

The mods screen keeps the mods that are on, and their load order, in its own section, `[OpenReliantMods]` ([The mods screen](modding.md#the-mods-screen)).

The GET MODS screen reads the mod repositories on the web from `[OpenReliantModRepositories]`. Each line has a name that you select, and the URL of the `mods.json` of the repository ([Repositories](modding.md#repositories)). Without this section, the screen reads the repository of OpenReliant. An empty section hides GET MODS.

The GET MODS screen records the mods that it installs in `[OpenReliantInstalledMods]`. Each line has the name of the archive and the repository that it came from. OpenReliant refuses a recorded archive if its checksum file is missing or does not agree with it ([Getting mods from the catalogue](modding.md#getting-mods-from-the-catalogue)).

```ini
[OpenReliantModRepositories]
openreliant-mods=https://mods.openreliant.space/mods.json

[OpenReliantInstalledMods]
viper.hog=openreliant-mods
```

In the example, the game has the look and sound of the original, but with the bloom and eight samples a pixel. If you do not give a setting, it keeps its default. If `Original` is 1, it keeps the value that `Original` gives.

The settings screen keeps the graphics settings in this way:

- When you select a preset with GRAPHICS in VIDEO, the screen writes only `Original`.
- When you change a graphics option after that, the screen writes it only if it is different from the value that `Original` gives. If it is the same, the screen removes the line.
- `Original` plays the mixer of the original. Thus, while OpenAL Soft plays the sound, ORIGINAL also writes `Hrtf`, `Reverb` and `Compressor`, so that the sound stays as AUDIO has it.

A screenshot that you take with `--screenshot` ignores this section, so that it is the same for all users.

## Headless server configuration (server.ini)

To start the host from the command line, run `openreliant --headless`. It reads `server.ini` in
the current folder. To use a different file, run `openreliant --headless path/to/server.ini`.
The host starts before the game opens a window or starts the sound.

The Linux container `ghcr.io/openreliant/openreliant-headless` supports x86-64 and AArch64.
The `latest` tag follows the development branch. To run a fixed version, use a release tag.
The container package is public, so you can pull it without signing in.
Mount a writable folder at `/data`, with `server.ini` and the retail game files in it.
The image runs as UID 65532. It keeps its persistent `server.key` next to the INI. The image contains
no StarLancer files. For the stock deathmatch arenas, copy these files from your retail
installation into `/data/game`. Then set `GameDirectory=game` in `/data/server.ini`.
If the files are in cabinets on the discs, first run `openreliant install --from <disc> <directory>` on a
machine with the retail discs. Then copy the files from this installation.

```text
resource.hog
tcachehw.dat
shipstats.bin
gunstats.bin
missilestats.bin
pilotstats.bin
```

```sh
docker run --rm -p 27020:27020/udp -v "$PWD/server-data:/data" \
  ghcr.io/openreliant/openreliant-headless:latest
```

For Docker port forwarding, set `BindAddress=0.0.0.0` in the INI. UID 65532 must be able to write to the
mounted folder, so that the host can make its identity. Co-op campaign missions can
need more files from the installation.

The headless host runs Nuclear Threat from an installed copy of StarLancer. Save this example
as `server.ini` next to the installation, or set `GameDirectory` to its path. You can write section and key
names in any letter case.

```ini
[Server]
BindAddress=127.0.0.1
Port=27020
Arena=nuclear-threat
GameDirectory=.
Players=3
```

To publish a server, set `Name` and `DirectoryServers` in `[Server]`. Put commas between directory
URLs. For the browser, set `Description`. `PublicAddress` is optional. It gives
the public IP when the incoming address of the host is different from its outgoing address. The directory
advertisement uses the identity that the host manages automatically.
It is not available with an external `RootPublicKey` and `Certificate`.
When the server stops, it asks each directory to remove its listing. It waits a maximum of two
seconds for each directory. If the server cannot reach a directory at that time, the listing goes when its lease ends,
90 seconds after the last update.

```ini
[Server]
Name=OpenReliant games
Description=Friendly deathmatches
DirectoryServers=https://directory.example.org
```

If a server is behind a router with no forwarded port, set `Rendezvous=1`. Players then reach it
through the first directory of `DirectoryServers`. The directory passes the connection signals of the two sides
to each other until they are connected. The game traffic itself never goes through the directory.
The server publishes only to that directory. It prints a second invite, which starts with
`orl3:`. This invite contains the directory, the server key and its session in place of an address. The
invite ends with the game: when the server starts again, it prints a new invite. To keep the
server out of the list, add `Unlisted=1`. Then only the players who have its invite can join. A connection through rendezvous
works on most home networks. Some routers give each connection a different port. These routers need a
relay, which OpenReliant does not use yet
([#1540](https://github.com/OpenReliant/openreliant/issues/1540)).

```ini
[Server]
Name=Friday night
DirectoryServers=https://directory.openreliant.space
Rendezvous=1
Unlisted=1
```

Direct Connect accepts an IP address, a host name with an optional UDP port, or an invite.

### Hosting from the game

**HOST GAME** on the multiplayer screen starts a game for the local network. To open the game to other players, use **HOST SETUP** in
its lobby:

- **INTERNET GAME** lets friends in any location join, with no port to forward. The game makes an
  invite. **COPY** puts the invite on the clipboard, so that you can paste it in a message. A friend pastes it as the
  address on the multiplayer screen and connects.
- **SHOW IN SERVER LIST** also lists the game under INTERNET for all players. For a
  private game, keep it off.

Both use the first directory of the `DirectoryServers` of the client. You can change them while
the game is in its lobby. If `DirectoryServers` is empty, a game can only be a LAN
game.

By default, the public game browser uses `https://directory.openreliant.space`. To use different
directories, put their URLs in the `starlancer.ini` of the client.

```ini
[OpenReliant]
DirectoryServers=https://directory.example.org
```

Put commas between URLs. To browse the default directory together with others, include `https://directory.openreliant.space` in the list. To turn off public browsing, set `DirectoryServers` to an empty value. The browser combines the sessions from all the listed directories.
When a player joins a listing, the browser makes sure that the host key is correct.

The headless server looks for a newer OpenReliant release at the start and every six hours.
When a newer release is available, it logs a warning. For an offline server, set `CheckUpdates=0` under `[Server]` to turn
off the check.

At the first start, the host makes `server.key` next to the INI. It uses that key again at each start.
While it runs, it renews its transport certificate automatically. Keep the INI in a private
folder, and keep a private backup of `server.key`. If you replace the key, share a new invite.

Open **Multi Player** from the main menu. Under **Direct Connect**, type the server address, such as `192.0.2.10` or
`192.0.2.10:27200`. Then select **Connect** or push Enter. The default port is 27020.
For IPv6 with a port, use brackets, for example `[2001:db8::1]:27200`. The client opens
one encrypted connection to the address. Pilots need no credential files.

Games on your local network show under **LAN** on the same screen. Select one, and
select **Join Game**. The list finds games on ports 27020 to 27027. A host answers the list on
its game port. Thus, the game needs no other port in a firewall. When more than one game runs on one machine, each game
uses its own port. You can always join a LAN game by its IP address under **Direct
Connect**.

In Nuclear Threat, use your usual **Fire Lasers** control. The host moves the guns forward in time, applies
hits, and updates the shields, armour and kill count of each pilot. When a carrier is destroyed, the
beacons drop at the wreck. The pilot respawns in the fighter that they selected and keeps their score.
Nuclear Threat also has random power-up rings.

For free-for-all combat on the original asteroid map, select **Asteroid Field**. A LAN host can
select it under **Change Game Mode**. In the stock arenas, hold **Display Kills** to see the pilots in order
of kills, then of fewest deaths. Asteroid Field has no automatic victory limit. When at least
two pilots fly, fly through a ring to get a power-up. The host uses the original odds. Each
fighter can hold one effect. The cockpit shows the held effect above the reticle.

To fire a Screamer or drop a held mine, use **Launch Missile**. Countermeasure pickups add three
decoys. To drop them, use the usual **Countermeasures** control. The host does the lock checks, applies
damage and rolls the dice for decoy diversion. The cockpit shows your inventory, your lock and the incoming
missile warning. In stock arenas, fighters respawn with empty racks and zero countermeasures.

In **Dark Reign**, get the comms relay, so that the tower does not attack you. The tower
selects its own targets. It gives its kills to the pilot who carries the relay when it hits.
The relay drops next to a destroyed carrier. If the carrier disconnects, the relay comes back at
its last loose position. Dark Reign also has random power-up rings.

The arena cockpit uses the usual targeting, radar, gunnery, damage, power, missile and
wing-status controls. The host supplies the gun selection, the ammunition, and the damage and power
values. The wing-status panel uses the wing of the current mission.

In **Tag Bomb**, the first pilot who is destroyed respawns with an active bomb. To pass the bomb, hit a different pilot
with your primary guns. Each pilot has a 45-second fuse. The fuse runs only while
the pilot carries the bomb in flight. A detonation gives three frags to the last tagger, as the
original executable does. If the carrier disconnects, the next pilot who is destroyed can arm
their bomb when they respawn.

In **Hunt the Shadow**, the first pilot who scores a frag becomes the Shadow. The Shadow stays
cloaked, has no shields and cannot get random power-ups. The pilot who kills the Shadow becomes the Shadow and gets
five bonus frags in addition to the normal frag. If the Shadow disconnects, or dies without
a credited killer, the next pilot who scores a frag becomes the Shadow.

In **Vampires**, the first pilot who dies becomes a vampire. Vampires keep their role when they
respawn. They cannot get power-ups, and they infect the humans that they kill. The last human who dies gets five
frags, and all pilots become human again. The scores and the match clock continue. As in the original,
when only one human remains and a pilot leaves, the roles also reset, without a score bonus.

You can share an invite that also proves the identity of the server. Copy the value after `invite` in the output of the host, and give it to your pilots. They can paste it in the same address field. The invite contains the IP
address, the port and the public server key. Pilots must get the invite from the host operator, so that they
can make sure that they join the correct server. Any person with the invite can try to join.

For an internet server, listen on an address that pilots can reach through your firewall and router. If the
host listens on all interfaces or is behind a router, set `InviteAddress` to the IP address
that your pilots can reach. Allow incoming UDP on `Port`. If you forward the port, use the same port number.

### Server

| Key | Default | Description |
|---|---|---|
| `BindAddress` | `127.0.0.1` | The IPv4 or IPv6 address that the host listens on. The default accepts pilots from the host machine only |
| `InviteAddress` | `BindAddress` | The IPv4 or IPv6 address to put in the invite. When the host listens on all interfaces, set this to a specific address |
| `Port` | `27020` | The UDP port to listen on, from 1 to 65535 |
| `Arena` | `nuclear-threat` | `nuclear-threat`, `asteroid-field`, `dark-reign`, `tag-bomb`, `hunt-the-shadow` or `vampires` for the stock missions. `six-beacons` and `training` are small test arenas for the transport |
| `Mission` | Unset | The number of an installed campaign mission, for co-op. Set `Arena` or `Mission`, not both |
| `GameDirectory` | `.` | The folder of the installed game, relative to `server.ini`, or an absolute path. Stock arenas and co-op missions use it |
| `Name` | `OpenReliant server` | The name in directory listings and LAN lists |
| `Description` | Empty | The description in directory listings |
| `DirectoryServers` | Unset | Directory URLs with commas between them. When this key is set, the host publishes itself to each directory |
| `PublicAddress` | Unset | The public IP to advertise when the incoming address is different from the observed outgoing address |
| `Rendezvous` | `0` | Players reach the server through the first directory of `DirectoryServers`. Use this for a server behind a router with no forwarded port. The server then publishes only to that directory |
| `Unlisted` | `0` | Keep the server out of the list. Then only players with its `orl3:` invite can join. Needs `Rendezvous=1` |
| `LanDiscovery` | `1` | Show the server in the LAN lists of players on the local network. These lists find servers with a `Port` from 27020 to 27027. The server answers the lists on its `Port`. For this, listen on `0.0.0.0` or `::`: a server bound to one address can miss the broadcast queries of the lists. If a server listens on `127.0.0.1`, only players on the same machine see it. To stay out of LAN lists, set to `0` |
| `CheckUpdates` | `1` | Look for a newer OpenReliant release at the start and every six hours. To turn off, set to `0` |
| `Players` | `8` for arenas, `2` for co-op | The number of pilots that can join: 2 to 8 for an arena, or 2 to 4 for co-op |
| `MinPlayers` | `2` for arenas, `Players` for co-op | The number of admitted pilots necessary to start the countdown. In co-op, all of them must also click Ready. Give at least 2 and not more than `Players` |
| `StartDelaySeconds` | `30` for stock deathmatch, `0` for all others | The time to wait after enough pilots join. Each new admission starts the countdown again, also when the lobby is full. If the number of pilots goes below the minimum, the countdown stops |
| `RoundSeconds` | Unset | Optional duration of a round in seconds. To use the ending rules of the arena, do not set it |
| `RoundTicks` | Unset | A positive limit in simulation steps, for scripted tests. The host steps 50 times a second, so 50 is one second. Set this key or `RoundSeconds`, not both |
| `Teams` | `0` | Set to `1` for team play in Asteroid Field, Dark Reign, Tag Bomb or Hunt the Shadow. Pilots can select their team in the lobby during the countdown |
| `AiTurrets` | `0` | Set to `1` to keep the AI turret settings of the mission in stock deathmatch arenas |
| `TargetPlayers` | `1` | Set to `0` so that new fighters cannot be targeted in stock deathmatch arenas |
| `Difficulty` | `easy` | The difficulty of co-op missions: `easy`, `medium` or `hard`. It sets how much damage hits do to the ships of the pilots, and their shots to the enemy |
| `RepeatRounds` | `1` for stock deathmatch, `0` for all others | A stock arena goes back to the lobby after a timed round, or when all pilots leave. The same countdown starts the next round. To exit after the first timed round, set to `0` |

The dedicated server uses no pilot slot. When the co-op countdown ends, the server opens the
mission briefing. It waits until the admitted crew finishes the briefing.

One pilot who does nothing cannot stop a crew permanently. Each of these waits lasts three minutes:

- In the lobby of the server, when enough pilots are ready, the server removes a pilot who is still not ready.
- At the briefing, when one pilot has finished it, the server removes a pilot who has not finished. A game that a
  player hosts does the same, but not for the pilot of the host.
- At the debrief, a pilot who has not answered counts as ready. If the lead has not selected after a further
  three minutes, the server selects. If any pilot can continue, it selects the next mission. If no pilot can, it selects the same
  mission again. The pilot of a host leads at their own speed.

The session ends when the campaign ends or when all pilots have left. A co-op server then opens
its lobby again with the same mission and the same invite, so that the next crew can start.

### Optional Prometheus metrics

Add a `[Metrics]` section with a TCP port that is not the UDP port of the game. To keep the exporter
off, do not give `Port`.

```ini
[Metrics]
Port=9100
```

The default `BindAddress` is `127.0.0.1`. If your Prometheus server runs on a different machine, set it to the private address
that the Prometheus server can reach. Scrape `/metrics`. The exporter reports:

- the current occupancy
- the results of admissions and departures
- the rounds by mode
- the simulation tick count and duration
- the payload bytes of game messages sent and received.

`openreliant_simulation_slow_ticks_total` counts the steps
that took more than two times the normal tick budget. The exporter handles scrapes outside the
simulation loop.

Before you select a machine for a host, you can measure what the host needs. Run
`python3 scripts/measure-server.py <openreliant> <game folder> deathmatch` with a build that has
multiplayer. The script starts a host on this machine with these metrics on. Eight terminal
pilots join it, and fire and turn at random. When they fly, the script prints the CPU use, the memory, the step
time and the traffic of the host every 10 seconds. For four pilots in Mission 1, use `coop`. For the
other options, use `--help`. On Windows, the pilots cannot fire: the terminal client reads keys from the console,
and the script cannot send keys to it.

### Optional managed identity

For a transport identity that the operator manages, add `[Identity]` and set the two keys below.

| Key | Default | Description |
|---|---|---|
| `RootPublicKey` | Unset | The OpenSSH Ed25519 public key of the issuer. Pilots use this public key to make sure that the host is correct |
| `Certificate` | Unset | The signed GameNetworkingSockets certificate bundle of the host. Keep this file private |

Relative paths start at the folder that contains the INI. The operator supplies and renews the host bundle.
Pilots can still join by IP. Clients with their own managed identity can also use the
[managed certificate command](../port/transport-probe.md#run-a-direct-ip-session-in-openreliant).

## Newer releases

At the start, OpenReliant asks the API of GitHub for its latest release. It does this in the background, and stops after 5 seconds. The game never waits for the answer, at the start or when it quits. Thus, a slow or missing connection never stops the game. The request gives OpenReliant as the program that asks, and contains no other information about you or your game. GitHub sees your address, as for any web page.

**Improvement:** the original never looks for a newer version of itself.

When a newer release is available, the log tells you and gives the address of the page of the release. The main menu shows the release one time, in a dialog like the dialog of QUIT. YES opens the page in your default web browser. NO closes the dialog. `UpdateSeen` keeps the release that the dialog showed you. Thus, the dialog comes back only for a newer release. A build from source counts as the release that it was built from. The dialog never shows pre-releases.

With the same setting, the mods screen reads the catalogue of mods on the web when it opens, one time each run. It then tells you which of your mods have an update ([The mods screen](modding.md#the-mods-screen)). The server of the repository then sees your address, as GitHub does for the release check. While GET MODS is hidden, OpenReliant reads nothing. GET MODS is hidden when the settings file gives no repository ([Repositories](modding.md#repositories)).

To turn off the two checks, do one of these:

- Clear CHECK FOR UPDATES on the VIDEO tab of the settings screen.
- Set `UpdateCheck=0`.
- Start with `--no-update-check`.

The release check uses the change at the next start. The mods screen uses it immediately. A run with `--screenshot` never looks for updates.
