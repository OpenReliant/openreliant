# Installation

OpenReliant needs the assets from a legally obtained copy of StarLancer (discs or disc images).

## Prerequisites

- StarLancer game media:
  - Retail CD-ROMs (disc 1 and disc 2), or
  - Disc image files (.bin with .cue, or .iso), or
  - Extracted disc folders.
- OpenReliant binary:
  - Download the latest release from the [releases page](https://github.com/OpenReliant/openreliant/releases/latest) (on a Mac, macOS 15 or newer; on Windows, Windows 10 or newer), or
  - Build from source with Zig 0.17.1.

## Quickstart

### 1. Extract OpenReliant

Download the archive for your system (Linux, macOS, or Windows) and extract it. Then open a terminal in that folder:
- On Windows: right-click inside the folder and choose Open in Terminal.
- On macOS: right-click the folder in Finder and choose Services, then New Terminal at Folder.
- On Linux: right-click in your file manager and choose Open in Terminal.

On Windows, type `.\openreliant.exe` where these steps say `./openreliant`.

### 2. Allow the download to run (macOS only)

Release builds are not signed. macOS blocks them until you run this command once:

```bash
xattr -d com.apple.quarantine openreliant
```

### 3. Install game files

#### From physical discs

Put StarLancer disc 1 into your drive. Then run this command:

```bash
./openreliant install StarLancer
```

The installer finds the CD drive and unpacks `LANCER.CAB`. It copies the necessary files (about 1.2 GB) into a folder with the name `StarLancer`. You can use a different folder name or path.

When the installer asks for disc 2, put in disc 2 and press Enter. The installer then copies the remaining files. If you do not have disc 2, type `skip` when the installer asks for it. Later, you can run the installer again with only disc 2. The installer then adds the files of disc 2 to the existing installation.

#### From disc images (.bin or .iso)

If you have disc images or folders with the files of the discs, give each disc with `--from`. Each disc is optional, and the order of the two discs is not important. If a `.bin` file has a `.cue` file next to it, give the `.bin` file:

```bash
./openreliant install --from "StarLancer Disc 1.bin" --from "StarLancer Disc 2.bin" StarLancer
```

#### Releases

The installer knows the English, French, German and Russian releases. During the installation, it tells you which release it found.
[Supported editions](editions.md) lists each release and fan translation that OpenReliant plays. It tells you what each one contains and how the installer identifies it.

A French or German copy plays in its language: the text, the voices and the movies.

The Russian release by 7 Wolf is on one disc. The full game is in `setup.EXE`, not in
`LANCER.CAB`. The installer accepts the disc as a folder or as an image, which includes a Nero `.nrg` image:

```bash
./openreliant install --from Starlancer.nrg StarLancer
```

This release plays in Russian, with its own fonts. If you already installed this release, or if you have a repack of it, OpenReliant plays it from its folder with no changes.

If the installer does not know your disc because it is from a different release, add `--force`. The installer then installs from the disc:

```bash
./openreliant install --force StarLancer
```

Then open an issue on GitHub. In the issue, give the name of your release and the size that the installer shows for `LANCER.CAB`. Then your release can go into the list.

#### Adding a fan translation

A fan translation changes the text of the game. The voices and the movies do not change. OpenReliant
knows the Spanish translation by Clan DLAN and the Slovak translation
([Supported editions](editions.md#fan-translations)).

Give the translation with `--translation`. This is the folder that contains its `LANGUAGE.DLL` and
`ITACLANG.DLL`, or the program that installs the translation. OpenReliant reads that program, but it never runs
the program. If you install from the discs, the installer installs and translates the game in one step:

```bash
./openreliant install --from "StarLancer Disc 1.bin" --from "StarLancer Disc 2.bin" --translation StarLancer_SK.exe StarLancer
```

If you do not give discs, the installer adds the translation to the game that is already in the folder:

```bash
./openreliant install --translation spanish-files StarLancer
```

The translation replaces the English text. To get the English text back, install disc 1 again.

### 4. Launch the game

Run the executable with the installed folder:

```bash
./openreliant StarLancer
```

If you do not give a folder, OpenReliant looks for the game. It looks in the current folder and in the folders in
it. Then it looks next to the executable and in the folders next to the executable. It plays the first folder that contains the
game. It tries a folder with the name `StarLancer` before the other folders. Thus, if the game is installed next to
the executable, you can double-click the executable or a shortcut to it. The game then starts, from any location.
`openreliant joysticks` and `openreliant missions` find the game in the same way.

The game opens in its main menu:

- SINGLE PLAYER opens the pilot roster. There, you type your call sign or select one of the last ten, and you select your pilot.
- START GAME asks for the difficulty of the game. Then it starts a campaign. Enriquez shows a new pilot around the Reliant. Then the rooms of the Reliant open, and you move through them with the mouse.
- The door to the briefing room starts the first mission. Escape opens the in-game options.
- MULTI PLAYER opens the server browser for network games ([Hosting from the game](configuration.md#hosting-from-the-game)).
- INSTANT ACTION starts a single mission.
- If your mods add game modes, GAME MODES shows them.
- In GAME OPTIONS, AUDIO sets the volumes and the sound. CONTROL DEVICES sets your controls ([Controllers and input](controllers.md#the-controls-screen)). VIDEO sets the graphics ([Configuration and options](configuration.md#openreliants-settings)). MODS opens the mods screen ([The mods screen](modding.md#the-mods-screen)).
- QUIT closes the game.

To play a mission immediately, give its number. For example, give 1 for the first campaign mission, or 0 for the sandbox of OpenReliant:

```bash
./openreliant StarLancer --mission 1
```

During flight:
- Escape opens the pause menu. In this menu, RESTART starts the mission again. LEAVE MISSION goes to the restart screen. In INSTANT ACTION, LEAVE MISSION goes to the main menu.
- When a campaign mission ends, the ITAC opens with the debriefing. REPLAY MISSION in the debriefing flies the mission again. Then the campaign continues to the briefing of the next mission.
- If you were killed or captured, or if you left the mission, the restart screen opens. It replays the mission from its briefing or from its launch, or it goes back to the main menu.
- A total failure ends your career. A third rescue by a nanny ship also ends your career.
- INSTANT ACTION goes back to the main menu.
- A mission that you start with `--mission` starts in flight immediately. Its LEAVE MISSION closes the game. When the mission ends, the pause menu opens. There, RESTART or CONTINUE flies the mission again.
- The keys are in [In-flight keys](configuration.md#in-flight-keys).

### The log file

OpenReliant writes its messages to the terminal that it runs in. It also writes them to `openreliant.log` in the game
folder. The file also contains the messages of the libraries that OpenReliant uses: the messages of SDL and OpenAL Soft, and the
warnings and errors of FFmpeg. If a problem occurs, attach this file to your
[bug report](https://github.com/OpenReliant/openreliant/issues/new/choose). If OpenReliant or one of these libraries crashes,
the end of the file contains the crash message.

- Each run starts a new file. Thus, attach the file before you start the game again.
- Some messages come many times in a row, for example a message that a mod script writes each frame. The file contains such a message one time, followed by the number of repeats.
- The file stops at 8 MiB. Then the file and the terminal tell you this. After that, the messages of the run go only to the terminal.

**Improvement:** the original keeps no log.

## Building from source

To compile OpenReliant, install [Zig 0.17.1](https://ziglang.org). The dependencies (SDL3, OpenAL Soft, FFmpeg, libarchive) build from source automatically:

```bash
zig build --release=fast
zig-out/bin/openreliant install StarLancer
zig-out/bin/openreliant StarLancer
```

## Next steps

- [Controllers and input](controllers.md): Set up gamepads, flight sticks, HOTAS devices, and button mappings.
- [Configuration and options](configuration.md): Command-line options for graphics, sound, and display settings.
