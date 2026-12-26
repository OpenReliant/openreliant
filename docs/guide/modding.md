# Modding

A mod changes OpenReliant, but it does not change the files of the game on disk. A mod is a folder or an archive in
the `mods` folder of the game folder. Its files replace the game files that have the same names, or add
new files. Its scripts can change how the game plays.

- [What mods can do](what-mods-can-do.md) lists all the features on one page, with an example mod for
  each feature.
- This guide explains the files of a mod: how they replace the files of the game, and how to make each kind.
- [Scripting](scripting.md) explains scripts. The [scripting reference](reference.md) lists
  all that scripts can use.
- [`examples/mods`](../../examples/mods) contains example mods. Their files have comments.

If modding is new to you, make [a first mod](#a-first-mod). Then copy the example that is nearest to what you want to
make, and change it. You can read the other sections in any order, when you need them.

**Improvement:** the original cannot load mods.

- [A first mod](#a-first-mod)
- [Where mods go](#where-mods-go) and [the manifest](#the-manifest)
- [Load order](#load-order) and [the mods screen](#the-mods-screen)
- [How files are replaced](#how-files-are-replaced), their [formats](#formats), [music](#music),
  [sounds](#sounds) and [movies](#movies)
- [Textures](#textures) and [material maps](#material-maps)
- [The interface](#the-interface): [shapes](#shapes), [pictures](#pictures) and [fonts](#fonts)
- [Faces and voices](#faces-and-voices)
- [Translations](#translations)
- [New ships, guns, missiles and pilots](#new-ships-guns-missiles-and-pilots)
- [Game variables](#game-variables)
- [Models](#models) from OBJ and glTF files
- [Missions](#missions)
- [Scripts](#scripts)
- [Tools](#tools)
- [Sharing a mod](#sharing-a-mod)
- [Log messages](#log-messages) and [when something goes wrong](#when-something-goes-wrong)

## A first mod

This mod replaces the music of the main menu.

1. In the game folder, next to `resource.hog`, make a folder with the name `mods`. In it, make a folder for
   the mod, such as `mods/my-music`.
2. Add a manifest, `mod.ini`. It gives the name of the mod on the mods screen ([The manifest](#the-manifest)):

   ```ini
   [Mod]
   Name=My Music
   Version=1.0
   Author=Me
   Description=A new main menu theme.
   ```

3. In the same folder, add the files that the mod replaces or adds. Here, this is a WAV file with the name
   `New_Pensive.wav`. It replaces the music of the main menu ([Music](#music)).
4. Start `openreliant` from a terminal. The log in the terminal lists each mod and what each of its
   files does ([Log messages](#log-messages)). GAME OPTIONS, then MODS, shows the mod
   ([The mods screen](#the-mods-screen)).

OpenReliant reads the mods when it starts. Thus, after you change a mod, start OpenReliant again. In the developer
mode, scripts and shaders reload immediately when you save them ([Reloading](scripting.md#reloading)).

## Where mods go

Mods go in a folder with the name `mods` in the game folder, next to `resource.hog`. Each mod is one of these:

- **a folder** of files. This is the easiest to work on.
- **an archive**: a `.hog` file in the format of the game ([`.HOG` archives](../formats/hog.md)).
  `sltool hog pack` makes it from a folder ([Sharing a mod](#sharing-a-mod)).

```text
StarLancer/
  resource.hog
  mods/
    coyote/
      mod.ini
      mod.png
      USA_Coyote.SHP
    music.hog
    music.hog.sha256
```

The name of a mod is the name of its folder, or the name of its archive without `.hog`: `coyote` and `music` above.
The names of the items that the mod adds or registers start with it ([Qualified names](scripting.md#qualified-names)).

OpenReliant reads a folder mod in the same way as the archive packed from it:

- The files must be directly in the folder. OpenReliant skips files in subfolders, as `sltool hog pack`
  does, and the log tells you.
- File names must be plain names in printable ASCII, with no colon, as the member names of an archive.
  OpenReliant ignores hidden files, such as `.DS_Store`.
- If a file contains RefPack-compressed data, such as a file extracted with `sltool hog extract
  --raw`, OpenReliant decompresses it when it reads it, as a compressed archive member. Movies and the faces of pilots
  are read as they are, because the game reads them uncompressed.

`--no-mods` starts the game without mods.

## The manifest

A mod describes itself in `mod.ini`, in its folder or archive. This is an ini file like `starlancer.ini`.
All keys are optional. You can write keys in any letter case. Save the file as UTF-8, like the
[text files](#translations). The mods screens change its text to the code page of the game, so
accented letters such as `ç` show correctly. If a manifest is not UTF-8, the screens show it as it is.

```ini
[Mod]
Name=Coyote HD
Version=1.0
Author=Someone
Description=The Coyote, remodelled.
Url=https://example.com/coyote-hd
OpenReliant=0.7
Requires=coyote-models
```

| Key | What it is |
|---|---|
| `Name` | The name of the mod on the mods screen and in the log. Without it, they show the name of the folder or the archive |
| `Version`, `Author`, `Description` | The information about the mod on the mods screen |
| `Url` | The web page of the mod, where players can find it and its updates |
| `OpenReliant` | The version of OpenReliant that the mod needs, such as `0.7`. An older OpenReliant skips the mod, and the log tells you. The mods screen does not show the mod |
| `Requires` | The mods that it needs, by their names in the `mods` folder, without `.hog`, with commas between them. The mod loads only if each of them is on and loads before it. If not, OpenReliant skips the mod and the log tells you. The mods screen lists it in red with the mod that it needs |

The other sections of the manifest list what the mod runs and adds:

| Section | What it lists |
|---|---|
| `[Scripts]` | The scripts of the mod, by kind ([Kinds of scripts](scripting.md#kinds-of-scripts)) |
| `[Missions]` | The scripts that run with a mission ([Kinds of scripts](scripting.md#kinds-of-scripts)) |
| `[ShipTypes]`, `[Guns]`, `[Missiles]`, `[Pilots]` | The ship types, guns, missiles and pilots that the mod adds. Each one has its own section ([New ships, guns, missiles and pilots](#new-ships-guns-missiles-and-pilots)) |
| `[GameVariables]` | The game variables that the mod adds. Each one has its own section ([Game variables](#game-variables)) |
| `[Text]` | The text files of the mod, which translate the text of the game ([Translations](#translations)) |

The original never reads a file with the name `mod.ini`. Thus, an archive with a manifest still works with the original,
and the manifest does not replace a game file. These files also replace no game file: the thumbnail, `mod.png`
([The thumbnail](#the-thumbnail)), a licence notice with the name `license.txt`, and a Markdown file such
as `README.md`. They belong to the mod. Thus, when two mods each have a `license.txt`, the two files do not
replace each other.

## Load order

Mods load one after another. A file of a later mod replaces a file of an earlier mod with the same
name. The mods screen sets the order ([The mods screen](#the-mods-screen)). Mods that the screen does not list,
such as new mods, load after the listed mods, in alphabetical order of their names. Letter case is not important.
Names such as `10-ships` and `20-music` make the order clear.

Mods have priority over all the files of the game, which includes loose files. Thus, the `mission18.dte` of a mod
replaces the loose `missions\mission18.dte` in a retail installation. Scripts also start in load order,
and the hooks of a later mod run first
([Order, removal and errors](scripting.md#order-removal-and-errors)).

### The mods screen

GAME OPTIONS has a MODS button, to the right of ABOUT OPENRELIANT. It opens the mods screen. The screen lists the
mods in the `mods` folder, with the information from the manifest of each mod. A check box turns a mod on or
off. The arrows next to the list move the selected mod up or down in the load order. The mods load from
the top down. Thus, a mod replaces the files of the mods above it. REFRESH reads the `mods` folder
again, to find mods that you added or removed while the screen was open.

- CANCEL CHANGES puts the mods back as they were when you opened the screen.
- The button to the right of GET MODS selects the mods that the list shows. Each click changes to the
  next choice: SHOW ALL, SHOW ON (the mods that are on), SHOW OFF (the mods that are off) and SHOW
  UPDATES (the mods that have an update in the catalogue). If you turn a mod on or off, it stays in the
  list until you change the filter. The arrows that set the load order show only with SHOW ALL.
- OPTIONS opens the page of options of the selected mod, if its scripts declare one
  ([Options](scripting.md#options)). The scripts of the mod read the values that you set. The values are kept in
  the storage file of the mod, `storage\<mod>.data`.
- The changes apply at the next start of OpenReliant. RESTART TO APPLY shows while the list on the screen
  is different from the loaded mods.
- The panel shows the thumbnail of the mod ([The thumbnail](#the-thumbnail)), the mods whose files it
  replaces (REPLACES FILES OF), and the mods below it that replace its files (FILES REPLACED BY).
- A mod that does not load is red in the list, and the panel gives the reason: a damaged archive
  ([Checksums](#checksums)), or a mod that it needs (`Requires`) that is missing, off, or below it.
- A mod that the catalogue on the web has in a newer version is gold in the list. The panel shows
  UPDATE AVAILABLE IN GET MODS with the version. When CHECK FOR UPDATES is ticked on the VIDEO tab
  ([Newer releases](configuration.md#newer-releases)), the screen reads the catalogue in the
  background when it opens, one time each run. When it is clear, the screen reads nothing and shows what GET MODS has
  read. GET MODS opens the catalogue at the selected mod ([Getting mods from the
  catalogue](#getting-mods-from-the-catalogue)).

The screen keeps the order and the mods that are off in `starlancer.ini` in the game folder, in its
own section. Each mod has one line: the name of the mod in the `mods` folder, and 1 if it is on or 0 if
it is off. The lines are in load order:

```ini
[OpenReliantMods]
10-ships=1
coyote=0
20-music=1
```

The mods that the section does not list are on. They load after the listed mods, in the order of their names.
Only 0 turns a mod off. To load all mods in the order of their names again, delete the section.
You can also edit the section with a text editor.

For one run, `--mods` loads only the mods that it gives, in that order. It keeps the screen closed,
so the section does not change. `--mods bananas` plays one mod alone. A path, such as
`--mods dist/bananas.hog`, loads a mod from outside the `mods` folder
([Configuration](configuration.md)).

- The screen cannot list a mod whose name has an equals sign, starts with a bracket or has spaces at one of its ends.
  This mod stays on and loads with the unlisted mods.
- The screen lists up to 255 mods. It does not show the mods that need a newer OpenReliant
  ([The manifest](#the-manifest)).
- `--no-mods` loads no mods, and keeps the screen closed.
- A screenshot that you take with `--screenshot` also obeys the section. Thus, it loads only the mods that
  are on.

### Getting mods from the catalogue

GET MODS, above the list on the mods screen, opens the catalogue of mods on the web. The catalogue contains the mods that
the [mods page of OpenReliant](https://mods.openreliant.space/) lists in its `mods.json`
index, and the mods of the other repositories that you add ([Repositories](#repositories)). The screen lists
them as the mods screen does, in groups under the top categories of the site (SHIPS, MISSIONS, and more). A
click on a heading closes the group. A second click opens it again. The panel shows the thumbnail, version,
author and full category of the selected mod, the repository that lists it, the OpenReliant version that it
needs, its size and its description.

- INSTALL downloads the archive of the mod into the `mods` folder. It compares the archive with the digest
  from the catalogue, and writes the digest next to the archive as its
  checksum file ([Checksums](#checksums)). Thus, OpenReliant does a check of the archive again at each
  start.
- UPDATE does the same for a mod that is installed in an older version. This mod is gold in the
  list. The panel shows the installed version and the version that the update brings.
- A mod that needs a newer OpenReliant is red. You cannot install it.
- If you copied a mod into the `mods` folder as a folder, GET MODS does not touch it, and the panel tells you.
  If it did, OpenReliant would load both the folder and the archive.
- RELOAD reads the repositories again.
- One download runs at a time. INSTALL and RELOAD wait for it.
- While the selected mod downloads, INSTALL shows CANCEL. CANCEL stops the download and
  leaves nothing in the `mods` folder. The panel shows CANCELING for a short time while the download
  stops.
- When you leave the screen, a download continues.
- OK goes back to the mods screen, which now lists
  the installed mods. As all changes on the mods screen, they apply at the next start.

The catalogue and the downloads run in the background. Thus, the menus continue to work, and the panel
shows the progress of the download. OpenReliant connects to the web only for this screen
and for the check for a newer release ([Newer
releases](configuration.md#newer-releases)). On this screen, it reads the repositories and downloads the mods that you install.

- All downloads use HTTPS. OpenReliant changes a plain `http` link to `https` before the request,
  and also each redirect. Thus, it reads nothing in plain text, and plain HTTP never replaces HTTPS when HTTPS fails.
- Each request gives OpenReliant as the program that asks. It contains no other information about you or your game.
- OpenReliant reads from your own machine (such as `localhost`, `127.0.0.1` or `::1`) only for a repository on it,
  and for the thumbnails and archives that its index links. It uses plain HTTP for these.
- A repository on the web cannot send OpenReliant to your machine. Such a link, or a redirect to your machine, fails with THE
  CATALOG POINTS AT THIS COMPUTER.
- If a server stops answering, the request fails with THE SERVER DOESN'T ANSWER. An index or a thumbnail stops
  after one minute, or after 15 seconds with no data. An archive stops after 30 seconds with no data.
  RELOAD then reads the repositories again, and tries the failed thumbnails again.
- When you quit OpenReliant, it never waits for a download.
- The screen lists a maximum of 127 mods.

OpenReliant records the mods that GET MODS installs in `starlancer.ini`, in the section
`[OpenReliantInstalledMods]`. Each mod has one line: the name of the archive, and the repository that it came
from. A recorded archive loads only if its checksum file is next to it and agrees with it. If the checksum
file is missing or does not agree, the mods screen shows the mod in red as damaged,
as for a damaged archive that you copied by hand. A mod that you copied by hand is not recorded. If it has no
checksum file, it loads without a check. To make OpenReliant treat a mod as copied by hand, delete its line.

```ini
[OpenReliantInstalledMods]
viper.hog=openreliant-mods
```

#### Repositories

A repository is a `mods.json` index on the web. OpenReliant reads the repositories that
`starlancer.ini` gives in `[OpenReliantModRepositories]`. Each repository has one line: a name that you
select, and the URL of its index. The screen reads them in this order.

```ini
[OpenReliantModRepositories]
openreliant-mods=https://mods.openreliant.space/mods.json
mine=https://example.com/mods/mods.json
```

Without the section, OpenReliant reads only its own repository, `openreliant-mods`. With the section,
OpenReliant reads the repositories in it. Thus, you can add repositories, or remove the repository of OpenReliant. An empty section
hides GET MODS. The screen lists the mods of all repositories together. If two repositories
list the same id, the first repository in the list wins. The log gives the name of the mod that it skipped. If
OpenReliant cannot read a repository, the screen shows its name in red above the list, with the reason. The mods of the other repositories stay in the list.

#### The catalogue's format

`mods.json` is a JSON object with a `format` of 1 (the default when the key is missing) and a `mods`
list. If a catalogue has a newer format, the screen tells the player to update OpenReliant. Each mod is an object.
`id`, `archive`, `sha256` and `size` are necessary. If a mod does not have one of them, OpenReliant skips it and writes a line in
the log. The other keys are optional. OpenReliant ignores keys that it does not know, for example the
top-level `generated` key, which gives the time when the index was written.

| Key | What it is |
|---|---|
| `id` | The name of the mod in the `mods` folder. The name of its archive is `<id>.hog`. OpenReliant skips a mod if its id cannot be a file name, starts with a dot, or is a Windows device name such as `con`, also with an extension as `con.v2`. It also skips the mod if the id cannot be a key of `starlancer.ini` (an equals sign, a bracket at the start, spaces at one of its ends) |
| `name`, `version`, `author`, `description`, `openreliant` | The same values as the keys of the manifest with these names ([The manifest](#the-manifest)). `openreliant` is the OpenReliant version that the mod needs |
| `category` | The category on the site, such as `ships/fighters/alliance` |
| `updated` | The date and time of its latest release |
| `size` | The size of the archive in bytes. The download stops immediately when more data arrives, or when the server gives a different size. A HOG archive holds a maximum of 4 GiB less one byte (4294967295 bytes), because its offsets are 32-bit. Thus, OpenReliant skips a mod with a larger size |
| `archive` | The URL of the archive, on any host. OpenReliant requests an `http` link as `https` |
| `sha256` | The SHA-256 digest of the archive, as 64 hexadecimal digits, with or without the `sha256:` prefix that GitHub gives the digest of a release asset. OpenReliant compares the download with it, and writes it as the checksum file of the archive |
| `thumbnail` | The URL of its thumbnail, a PNG ([The thumbnail](#the-thumbnail)) |
| `url` | The URL of its web page |

```json
{
  "format": 1,
  "mods": [
    {
      "id": "viper",
      "name": "Viper Mk II",
      "category": "ships/fighters",
      "version": "1.3",
      "author": "Someone",
      "description": "The Viper Mk II, flyable.",
      "openreliant": "0.7",
      "size": 5624773,
      "archive": "https://github.com/OpenReliant/openreliant-mods/releases/download/viper-v1.3/viper.hog",
      "sha256": "9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08",
      "thumbnail": "https://mods.openreliant.space/thumbs/viper.png",
      "url": "https://mods.openreliant.space/mods/viper/"
    }
  ]
}
```

#### Hosting a repository

Any person can host a repository:

- Publish `mods.json` over HTTPS. A static site, such as GitHub Pages, works.
- Link each archive over HTTPS, from any location: a release on GitHub, or a different host. Give its
  `sha256` digest and its `size`. They identify the exact archive that the index lists, at any location.
- Keep the ids unique. The id of a mod is its name in the `mods` folder, and OpenReliant loads only one mod
  with a given name.
- Tell players to add the repository to `starlancer.ini` ([Repositories](#repositories)).
- To try the repository on your own machine first, serve the index at `http://127.0.0.1`. Link its archives and
  thumbnails there too. Only a repository on your machine can link to your machine, and OpenReliant reads only your machine
  over plain HTTP.

The site generator of [openreliant-mods](https://github.com/OpenReliant/openreliant-mods), in
`.github/scripts/site.py`, writes the index from the releases of the collection. You can use it as an
example.

## How files are replaced

A file in a mod replaces all game files with the same name, in archives or as loose files.
Letter case is not important. Only the file name counts, not the
folder. For example, the `New_Pensive.wav` of a mod replaces `music\New_Pensive.wav`. If the game
does not use the name of a file, OpenReliant adds the file. The new missions or models of the mod can then use it.
Sometimes the game has the same name in more than one location. Examples are the stats tables, which are loose files and also in
`resource.hog`, or a picture that was saved two times. These are copies of the same file. If an
archive has the same name two times, the game reads the first one. The mod replaces that one.

| What | Where the game keeps it | For example |
|---|---|---|
| Models | `resource.hog` | `USA_Coyote.SHP` |
| Interface pictures, fonts and sprites | `resource.hog`, `CD1.HOG`, `CD2.HOG` | `brd2cd.tga`, `FONT.FNT`, `medal1.spr` |
| Sound banks | `resource.hog`, `CD1.HOG`, `CD2.HOG` | `betty.fat` |
| Music | `music\` | `New_Pensive.wav` |
| Speech | `ms_speech\msspeech.hog` | `ABRT_001` |
| Pilots' faces | `pilots\pilots.hog` | `45Tigers_Moose_D.fm8` |
| Movies | the game folder, `interface\`, `inter\`, `CD1.HOG`, `CD2.HOG` | `New_nms.bik`, `int.bik` |
| Missions | `missions\`, `resource.hog` | `mission1.dte` |
| Stats tables | the game folder | `shipstats.bin` |

Names have no folders. Thus, give the files that your mod adds a unique prefix, such as the name of the mod.
Then they do not clash with the files of a different mod. If `mod.ini` gives a file with a folder in
front, with `\` or `/`, such as `EngineSound=sounds\peel.wav`, OpenReliant finds the file by its own name, on
all systems. This applies to models, sounds, pictures and face films.
`sltool hog ls <archive>` lists the files in an archive. `sltool hog extract` extracts them
([Tools](#tools)).

### Formats

The files of a mod use the formats of the game, which the [developer documentation](../README.md) describes,
and some modern formats:

| What | Formats | Made with |
|---|---|---|
| Models | `.shp` | `sltool shp from-obj` or `sltool shp from-gltf` ([Models](#models)) |
| Textures | PNG up to 16384 pixels a side, or DDS and KTX2 files that are already compressed | An image editor ([Textures](#textures)) |
| Interface shapes and pictures | PNG at any size | An image editor ([The interface](#the-interface)) |
| Interface fonts | `.fnt`, TrueType or OpenType | A font editor ([Fonts](#fonts)) |
| Music | WAV (16-bit PCM or IMA ADPCM), FLAC, MP3, Ogg Vorbis or Opus, at any rate | An audio editor ([Music](#music)) |
| Sounds | WAV (16-bit or 8-bit PCM, or IMA ADPCM), FLAC, MP3, Ogg Vorbis or Opus, at any rate, mono or stereo, one at a time | An audio editor, from the sounds that `sltool fat extract` saves ([Sounds](#sounds)) |
| The engine and gun sounds of a mod | WAV (16-bit or 8-bit PCM, or IMA ADPCM), at any rate | An audio editor ([Ship types](#ship-types), [Guns](#guns)) |
| Lines of speech | WAV (16-bit or 8-bit PCM, or IMA ADPCM), FLAC, MP3, Ogg Vorbis or Opus, at any rate, mono or stereo, or the speech files of the game | An audio editor, or `sltool speech encode` from WAV ([Lines](#lines)) |
| Faces of pilots | `.fm8` face films | `sltool fm8 encode`, from PNG frames ([Faces](#faces)) |
| Missions | `.dte` | A mission editor ([Missions](#missions)) |
| Stats tables | `.bin` | It is better to change them from a load script ([The records](scripting.md#the-records)) |
| Whole sound banks | `.fat` | No tool builds one. Replace the sounds of a bank one at a time ([Sounds](#sounds)) |
| Movies | WebM or Matroska, of VP9 video with Opus or Vorbis sound, or Bink (`.bik`) | FFmpeg ([Movies](#movies)), or the Bink tools of RAD Game Tools |

### Music

A piece of music is a WAV file (16-bit PCM or IMA ADPCM), or a FLAC, MP3, Ogg Vorbis or Opus file,
at any rate. It has the name of the piece of the game. For example, `New_Pensive.wav`, `New_Pensive.flac`, `New_Pensive.mp3`,
`New_Pensive.ogg` or `New_Pensive.opus` replaces `music\New_Pensive.wav` of the game. A `.ogg` or
`.opus` file can hold Vorbis or Opus. If a mod has more than one file, OpenReliant uses the first
in this order: WAV, FLAC, MP3, Ogg, then Opus.

FLAC keeps the music exactly as recorded, in approximately two
thirds of the space of 16-bit WAV. MP3, Vorbis and Opus use less space, but they lose some of the
sound. OpenReliant decodes a piece in a format other than WAV over the next few frames, so that the game
does not stop. The piece starts when it is decoded, a fraction of a second later.

If the piece of the game loops back to a point in the middle, the piece of the mod loops back to the same point in time,
whatever its format. To keep the loop where the game has it, make the piece the same length as the piece of the game, or at least as long as its loop point.
If OpenReliant cannot read the piece of the game, the piece of the mod loops back to the
byte offset of the game file. This can be the wrong moment, and the log tells you.

[`examples/mods/music`](../../examples/mods/music) replaces the music of the main menu with a track made
for it. The body of the track starts where the piece of the game loops back. The CD player in the rooms plays only
the pieces on its lists. A load script can change these lists and add tracks to them ([The CD player's
tracks](scripting.md#the-cd-players-tracks)). Thus, the example also gives its track a row there.
Scripts can also play, fade out and stop music, and get a notification when it changes
([Sound](scripting.md#sound)).

### Sounds

The game keeps its sounds in sound banks, `.fat` files that each hold a few WAVE files by number
([Sound banks](../formats/fat.md#the-banks) lists the contents of each bank). A mod replaces one of these sounds
with a file that has the name of the bank and the number of the sound, with at least three digits.
For example, `stdsmp_012.wav` replaces sound 12 of `stdsmp.fat`, and `smp3d_067.flac` replaces sound 67 of
`smp3d.fat`, GUN01, the shot of the Laser Cannon. `sltool fat extract <bank> <folder>` saves the sounds of a bank
with these names. Thus, you can find the sound to replace and start from it. `sltool fat ls
smp3d.fat` gives the 3D sounds that play each sound of that bank. If a mod has no file for a
sound, the sound of the bank plays. Thus, a mod can replace only some sounds.

A sound is a WAV file (16-bit or 8-bit PCM, or IMA ADPCM), or a FLAC, MP3, Ogg Vorbis or Opus file,
at any rate, mono or stereo. If a mod has more than one file for a sound, OpenReliant uses the first in
the same order as for music ([Music](#music)). MP3 adds a short silence at the start and the end.
You hear this silence when a sound loops, such as the sound of an engine. Thus, the other formats are better for sounds.

A sound plays where the game plays the sound of the bank, with the priority of the bank, and at the volume, pitch
and place that the game gives it. A 3D sound plays at its own pitch, whatever its rate. A stereo 3D
sound is only as wide as its source. For example, the engine of a big ship sounds wide when it is near, and
becomes a point when the ship moves away. A shot, a missile or an explosion is a point. With
`--original`, which uses the plain software mixer, a stereo 3D sound plays in mono, so that OpenReliant can
still place it. Scripts can also play a sound file from their mod by name, in any of these
formats, in 2D or 3D ([Sound](scripting.md#sound)).

### Movies

A movie can be a WebM or Matroska file of VP9 video, with the name of the movie of the game. For example, `warty_.webm` or
`warty_.mkv` replaces `warty_.bik` of the game, the Warthog logo. If a mod has more than one file,
OpenReliant uses the first in this order: WebM, Matroska, then Bink. If OpenReliant cannot play a movie,
it skips it, the log gives the reason, and the Bink movie plays.

- **Video.** VP9 of profile 0: 8 bits, with the colour at half size across and down (4:2:0). Encoders
  make this by default. OpenReliant takes the colours as BT.601 in the limited range,
  as in the movies of the game, unless the video has a BT.709 or full range tag. AV1 is
  planned ([#1334](https://github.com/OpenReliant/openreliant/issues/1334)).
- **Size.** OpenReliant draws a movie in the place and at the size of the movie of the game that it replaces. Thus, a
  larger movie is sharper in the same place. Keep the shape of the game movie, and use a whole multiple
  of its size, such as 1280x960 or 1920x1440 for a movie of 640x480. OpenReliant decodes VP9 on the
  processor, on one thread. Thus, a movie much larger than the window only uses more time. A movie that
  replaces no movie of the game, such as a new movie that a script plays, shows at its own size.
- **Rate.** The frames of a movie show at their own times, at any rate. Some movies play at 15 frames a second, whatever their rate,
  as the game plays them: the transitions of the front end,
  the landing, the movies of the ITAC, and the movies of the rooms, the induction of a new pilot, the news
  reports and the locker. Make these movies at 15 frames a second, with the same number of frames as the movies of the game. The rooms show the
  crew on specific frames.
- **Sound.** Opus or Vorbis, at any rate, mono or stereo, or no sound. OpenReliant decodes all of it when the movie
  starts. It skips sound in a different format, such as AAC, and the log tells you.
- **File size.** OpenReliant reads all of a movie into memory when it starts. A file in the folder of a mod can be
  a maximum of 256 MiB.

With [FFmpeg](https://ffmpeg.org), this command makes `warty_.webm` from a sharper copy of the movie,
`warty_hd.mov`, made with an upscaler for example. `-crf` sets the quality. A lower number gives better quality and
a larger file. If the colours of the copy are in BT.709, add `-colorspace bt709`.

```bash
ffmpeg -i warty_hd.mov -c:v libvpx-vp9 -crf 24 -b:v 0 -pix_fmt yuv420p -c:a libopus warty_.webm
```

## Textures

Model and effect textures come from the texture cache, `tcachehw.dat` ([Texture
caches](../formats/tcache.md)). Each texture has a name without an extension, such as `yank_2`, the hull of the
Coyote. To replace a texture, add a PNG file with its name, `yank_2.png`, at any size. Give it an alpha
channel if it needs one. `sltool tcache ls tcachehw.dat` lists the names and sizes. `sltool
tcache extract tcachehw.dat palette.tga textures yank_2` saves a texture as a PNG with its name and
original size. You can use this PNG as a template.

- A picture must agree with the texture coordinates of the model. Thus, keep the layout of the template, but
  use more pixels. The full picture covers the same area as the full original texture.
- Keep the proportions of the template and use a whole multiple of its size. For example, a 256x128 texture becomes
  1024x512 or 2048x1024. A picture with different proportions is stretched over the model.
- OpenReliant makes the mipmaps when it loads the picture. Each level is half the size of the previous level,
  down to one pixel, calculated in linear light and weighted by alpha. Thus, you do not have to supply
  them.
- If a side is longer than 8192 pixels, OpenReliant halves it until it fits, because all GPUs support that size.
- 2048x2048 is sufficient for a fighter.

### Compression

If the GPU accepts compressed textures, as desktop GPUs do, OpenReliant compresses the pictures of mods
as modern games do: colours, material maps and emissive maps in BC7, normal maps in BC5. A
4096x4096 picture then
uses approximately 21 MB of GPU memory with its mipmaps, a quarter of the 85 MB that it uses uncompressed.
The computer releases its own copy when the GPU has the picture.

- The compression of a large picture takes some seconds, one time. OpenReliant keeps the result in
  `cache/textures` in the game folder, one file for each texture. At later starts, it reads the result very quickly. When you change a
  picture, or the texture detail, OpenReliant compresses it again. You can delete the folder at any time.
- A normal map keeps only two channels, x and y, in BC5 and also uncompressed. OpenReliant keeps an extra value
  for each normal map pixel: how much the normals spread out, which makes the
  highlights on fine details wider. This value moves to the alpha channel of the material map.
- OpenReliant compresses a 16-bit normal map from its 16 bits. This keeps more of a shallow slope than an
  8-bit picture can ([16-bit normal maps](#16-bit-normal-maps)).
- `TextureCompression=0` in `starlancer.ini`, or `--uncompressed-textures`, keeps the pictures
  uncompressed ([Configuration](configuration.md)).

A picture or a map can also be already compressed, in a DDS (`.dds`) or KTX2 (`.ktx2`) file with
the same name. OpenReliant looks for these files before the PNG file: `yank_2.dds`, `yank_2_normal.dds`.
It reads one 2D picture with its mipmaps, in BC1, BC3, BC5 or BC7, or uncompressed 8-bit RGBA,
up to 16384 pixels a side, as for a PNG file.
A KTX2 file can be supercompressed with Zstandard (`toktx --zcmp`), but it cannot hold Basis Universal
data. OpenReliant takes its colours as
sRGB-encoded, as for a PNG.

- OpenReliant draws a compressed file as it is. Thus, it starts as fast as a cached file. Give it its mipmaps:
  OpenReliant cannot make them from compressed pixels.
- With a compressed picture, OpenReliant uses a normal map in BC5 and a material map in BC7 as they are.
  It compresses a PNG map to agree with them. It skips a map in a different format, and the log tells you.
- A map needs at least as many mipmap levels as its picture. OpenReliant removes extra levels. It skips a map
  with fewer levels, and the log tells you. A PNG file always has all the levels.
- A compressed picture needs a GPU that accepts its format. On a different GPU, OpenReliant skips the picture and draws the
  texture of the cache.

**Improvement:** the original only uses the textures in its cache, at most 256x256.

### Memory

High-resolution pictures use much memory. For example, a 4096x4096 picture with a normal map and a
material map uses approximately 67 MB compressed. Before OpenReliant loads a picture, it finds how much
memory is free on the computer. If a picture does not fit, OpenReliant draws it smaller, at half the size or
less, and the log gives its name. Thus, a player with many high-resolution mods on a computer with little
memory sees some ships less sharp, and the game does not run out of memory. TEXTURE DETAIL at MEDIUM draws all pictures at
256 pixels.

### Textures in the loadout

The loadout draws the ships in green and the missiles and guns in red. The game keeps a green and a
red copy of each ship texture. Their names have a `g` or an `r` in front: `gyank_2` and `ryank_2` for
`yank_2`. Do not make these copies for your mod. OpenReliant makes the copies of your pictures while it runs,
in the same colours as the copies of the game. It ignores the copies that a mod gives, such as
`gyank_2.png`. OpenReliant cannot make a green or red copy of a picture that is already compressed, in a DDS or KTX2 file.
The loadout then draws the copy of the game, if the game has the texture.

## Material maps

A texture can have the extra maps that modern tools make. These maps describe the material of the surface,
such as metal or paint, rough or polished. They use the metallic workflow of glTF
2.0, Blender and most engines:

| File | Contents |
|---|---|
| `yank_2_normal.png` | The surface normals, in the OpenGL convention: green points to the top of the picture |
| `yank_2_orm.png` | Occlusion, roughness and metallic in the red, green and blue channels, as in glTF |
| `yank_2_occlusion.png`, `yank_2_roughness.png`, `yank_2_metallic.png` | The same three as separate greyscale pictures, if there is no `_orm` map |
| `yank_2_emissive.png` | The light that the surface gives off itself, such as glowing vents or lit windows, in colour, as the emissive texture of glTF. Black where it gives off no light |

Each map must be the same size as its texture. You can leave out any of them. A normal map alone
adds surface detail to the lighting. A material map alone gives the surface its
highlights. An emissive map alone makes parts of the surface glow. Without a map, the surface is
flat, without occlusion, rough, non-metallic, and gives off no light. Normal and material
maps hold linear values, not colours, and OpenReliant calculates their mipmaps in this way. An emissive map holds
colours, like the texture itself. For normal maps, each mipmap level renormalizes the normals and
keeps how much the averaged normals spread out. Thus, OpenReliant ignores the alpha channel of a normal map.

OpenReliant lights each pixel according to the maps:

- The normal map tilts the normal of each pixel. The models have no tangents, so OpenReliant calculates
  the directions of the texture on the surface for each pixel. Ambient light becomes darker when the
  normal tilts more away from the surface. Thus, grooves and edges also show on the side away
  from the lights.
- The material map sets the highlights of each light, from the roughness and metalness of the surface.
  Metals tint the highlights with their colour. This replaces the highlight pass of the original.
- Surfaces reflect their surroundings, the sky and the nebula, blurred by the roughness.
  Smooth glass reflects the nebula clearly at glancing angles. Polished metal reflects it
  at all angles.
- Occlusion makes the ambient light and the reflections darker.
- If the normal map has details smaller than a pixel, the surface looks rougher
  (the method of Toksvig). Thus, its highlights do not sparkle.
- OpenReliant adds the colour of the emissive map after it lights the pixel. On the dark side of a ship, it looks
  painted. On the lit side, it makes the surface brighter. For a gentle glow, keep it dark and soft. A
  bright emissive map washes the surface out. The loadout draws its ships and weapons without their
  emissive maps.

The base texture must hold only the colour of the surface, with no painted shading. If not, the lighting
shows two times. The MATERIALS setting under VIDEO and `--no-materials` turn the maps off, as
`--original` does.

For metals, the base colour sets how much light the metal reflects, and tints its highlights and
reflections. Real metals reflect at least half the light: steel approximately 56 percent and aluminium approximately
91. This is approximately 180 to 255 in sRGB. If a metal is painted darker than that, it reflects too little light to look
correct. Do not make the colour darker for dirt and wear. Put them in the roughness map, or make those areas non-metallic in the metallic map.

**Improvement:** the original lights all surfaces in the same way, with a highlight pass on top.
Only its light maps make a surface glow.

### 16-bit normal maps

A normal map can be a 16-bit PNG, as Blender, Substance and most baking tools write it.
OpenReliant keeps its 16 bits. Thus, a very shallow slope, such as a gently curved plate or a soft dent,
has smooth lighting, not bands. An 8-bit normal map has only 256 steps in each direction.
Thus, a slope that changes by less than one step across many pixels shows as stripes.

- Uncompressed, the x and y of the normal map stay at 16 bits on the GPU. This uses no more memory
  than an 8-bit normal map.
- Compressed, OpenReliant makes the BC5 blocks from the 16-bit values. BC5 holds values between
  its 8-bit endpoints finer than 8 bits. Thus, a shallow slope keeps much of its smoothness.
- OpenReliant reads only normal maps at 16 bits. It reads other 16-bit pictures at 8 bits. This is sufficient
  for colours, material maps and emissive maps.

## The interface

The interface draws its graphics from sprite sets ([`.SPR` sprites](../formats/spr.md)). The flight
display uses `HUDHARD.SPR`, and each screen uses its own set. The schematic of each ship (on the
display for the ship of the player and for the target) comes from a set such as `ARCHSCEM.SPR`. The screen
backgrounds are TGA pictures. A mod can replace each of them with a PNG picture of any size.

### Shapes

To replace a shape, add a PNG with the name that `sltool spr extract` gives it: the name of the set, `_`, the
number of the shape in the set with at least three digits, and `.png`. For example, `HUDHARD_127.png` is
the arc of the targeting cluster. Use the extracted picture as a template:

```bash
sltool hog extract resource.hog files           # the sprite sets, among other files
sltool spr ls files/HUDHARD.SPR                 # each shape's number and size
sltool spr extract files/HUDHARD.SPR shapes     # each shape as a picture at its original size
```

- **Size and proportions.** OpenReliant draws a picture over the same rectangle as the original shape,
  whatever its size. Keep the proportions of the template and use a whole multiple of its size. For example, the
  68x141 arc becomes 272x564 at four times the size. A picture with different proportions is stretched
  to fit.
- **Layout.** The game puts shapes in position by that rectangle. Thus, keep the art where the template has
  it. Art that you move in the picture moves on the screen. Art outside the edges of the template is
  squeezed in. The margins of the template are all the space that you have. Shapes drawn on top of each other
  must keep the same layouts. Examples are the schematic of a ship (shape 0) and the hit markers on its four quadrants
  (shapes 1 to 4), which flash over it. Another example is the unlit shape of a gauge and the lit shape drawn over it up
  to the current level, such as the speed gauge, `HUDHARD_185.png` and `HUDHARD_184.png`.
- **One picture, more than one place.** The game draws some shapes mirrored. For example, the right arc of the targeting
  cluster is the left arc flipped. The game draws some shapes in more than one place. One picture covers
  all of them. If the game draws a shape in more than one colour, each colour is a separate shape,
  with its own picture.
- **Alpha and colour.** The template is transparent around the shape. OpenReliant uses the alpha
  channel of the picture, which includes soft edges. Pictures keep their colours, but they are dimmed where the game
  dims the shape, such as a menu item that you cannot select.
- **Resolution.** The menus, the briefing, the ITAC and the loadout screens are designed for 640x480. OpenReliant scales each one
  to fit the window. The flight display and the pause menu are drawn at UI SCALE of VIDEO,
  a percentage of that size: 80 percent by default and 100 at most, as in the table below. A picture is
  sharp when it is as many times larger than the template as the window scales it. Four times is
  sufficient for the flight display up to 3840x2160 at the default UI SCALE, and for the 640x480 screens
  up to 2560x1440. Larger pictures give no improvement. They use memory and loading time, which delays the
  first frame that shows them.

| Window | Flight display and pause menu, at 80% | 640x480 screens, and the display at 100% |
|---|---|---|
| 1920x1080 | 1.8 times | 2.25 times |
| 2560x1440 | 2.4 times | 3 times |
| 3840x2160 | 3.6 times | 4.5 times |

### Pictures

The screen backgrounds, the pictures of the ITAC, the briefing door, the loading screens and the backdrop of the loadout are TGA
files. To replace one, add a PNG with its name, such as
`sl_splash2.png` for `interface\sl_splash2.tga`, at any size.

- **Size and proportions.** OpenReliant scales a picture to the height of the screen, keeps its proportions, and
  centres it horizontally. The pictures of the game are 4:3, mostly 640x480 (the loading screens have larger
  versions). Thus, a 4:3 picture such as 1280x960, 2560x1920 or 2880x2160 covers the screen in the same
  way.
- **Widescreen.** In a wider window, a wider picture extends past the sides of the screen. For example, a 16:9
  picture, such as 1920x1080 or 3840x2160, fills a 16:9 window. The pictures of the game leave bars
  at the sides. The middle 4:3 area of the picture (1440x1080 of 1920x1080) is behind the screen. The shapes,
  buttons and text of the screen stay where the game puts them. Thus, put the important art in the middle and use the
  sides for scenery. A narrower window cuts off the sides. A window wider than the picture shows
  bars at its sides.
- **Opaque.** Pictures are drawn without their alpha channel, like the original pictures.

OpenReliant reads two TGA pictures pixel by pixel as data, one pixel for each star or for each colour of
the sky. A PNG replaces one of these only if it has the same size. If not, OpenReliant skips it and writes a
message in the log:

| Picture | Size | What it is |
|---|---|---|
| `space.tga` | 360x360 | The star map |
| `starref12.tga` | 256x256 | The sky colours |

OpenReliant draws two more pictures pixel by pixel at the size of their picture. A PNG for one of these can have the
original size or a whole multiple of it, the same across and down, up to 8192 pixels. OpenReliant skips a different
size and writes a message in the log. At 1024x1024, `fpanels.png` draws the panels of the loadout
four times as sharp, with their text in the outline fonts ([Fonts](#fonts)). `powerball.png`
draws the power ball of the flight display four times as sharp.

| Picture | Size | What it is |
|---|---|---|
| `fpanels.tga` | 256x256 | The panels of the loadout, the buttons and the scrollers |
| `powerball.tga` | 256x256 | The power ball of the flight display |

**Improvement:** the original draws its interface pictures only at their original size, and
stretches its backgrounds to fit the screen.

### Fonts

The interface uses bitmap fonts made for 640x480 ([`.fnt` fonts](../formats/fnt.md)). A mod can
replace one with a TrueType or OpenType font with the same name, `optfnt.ttf` or `optfnt.otf` for
`interface\optfnt.fnt`. OpenReliant draws this font at the resolution of the window ([Outline
fonts](../formats/fnt.md#outline-fonts)):

| Font | Used for |
|---|---|
| `optfnt.fnt` | Large text in the menus, the pause menu and the loading screens: titles and labels |
| `smlfnt2.fnt` | Small text in the same places: buttons, lists and the version of OpenReliant |
| `itacbig.fnt` | The large text of the ITAC, and the titles of the CD player and the simulator pod |
| `itacsml.fnt` | The small text of the ITAC |
| `blufont.fnt` | The text of the flight display: readouts, clock, windows and objectives |
| `ld_handel.fnt` | The tooltip of the loadout, and the titles and ship names on its panels |
| `handels.fnt` | The figures on the info panel of the loadout |
| `font_01.fnt` | The text of the developers on the main menu |

- **Layout.** The game lays out text with the character widths of the bitmap font, which do not change.
  OpenReliant draws each character of the font of the mod where the bitmap font puts it. It centres it on the inked
  part of the bitmap glyph, with capitals as tall as in the bitmap font. Thus, a font with different
  proportions still fits each screen.
- **Characters.** The text of the game uses Windows code page 1252. OpenReliant draws the characters that the font does not have
  from the bitmap font.
- **Colour.** The font of the flight display and the font of the loadout tooltip are drawn through palettes. The
  font of a mod for them is drawn in the colour of the letters of the bitmap font. Glyphs that the bitmap
  font draws in other colours, such as symbols, keep their bitmaps.
- **The panels of the loadout.** The panels keep their bitmap text at the original size. With a larger
  `fpanels.png` ([Pictures](#pictures)), OpenReliant draws their text from the outline fonts at the size of the
  panels.
- **Weight and outline.** OpenReliant draws the font of a mod at its normal weight. Each character gets a black
  outline one bitmap pixel wide, like the text in the original.
- **Built in.** OpenReliant draws all text, except the text of the developers, with Newtown. Newtown is a public domain
  font in the style of Handel Gothic, the typeface of the original, with strokes as heavy as in the bitmap
  font. A game with Cyrillic text, such as the Russian release, uses Play Bold, which has
  the Cyrillic letters. The font of a mod has priority over the built-in font. A `.fnt` file in a
  mod has priority over both.
- **Licence.** The font goes out with the mod. Thus, its licence must allow this.

A script can also write text in the font of a mod, over any font of the game
([Pictures, shapes and fonts](scripting.md#pictures-shapes-and-fonts)).

Two text areas still use their bitmaps: the panels of the loadout, which draw their text into their own pictures, and the small
fonts of the flight display, for target ranges and the radio menu
([#520](https://github.com/OpenReliant/openreliant/issues/520)).

**Improvement:** the original draws text with its bitmap fonts at 640x480.

## Faces and voices

The radio window shows the face of the speaker, as a face film, while the line plays. A mod
can replace the faces and lines of the game, and give its own pilots faces and voices
([Pilots](#pilots)). A script can also change which line plays, or remove it
([Changing what the radio says](scripting.md#changing-what-the-radio-says)).

### Faces

A face film (`.fm8`, [Face films](../formats/fm8.md)) is a loop of frames, played at 15 frames a
second. Each pilot has a film for talking, one for laughing and one for dying. The game keeps them
in `pilots\pilots.hog`. `sltool hog ls pilots/pilots.hog` lists their names.

The films of the game are 120 by 100 pixels. The film of a mod can be sharper, at any size in whole blocks of
4 by 4 pixels. The radio window draws all films in the same place at the same size. Thus, a film of
480 by 400 shows four times the detail. **Improvement:** the original draws a film at its own size.

A film with the name of a film of the game replaces it. The game plays the films of the 45th under the
name of the squadron: the films of the 45th Volunteers up to mission 13, and the films of the 45th Tigers from mission 14,
or as the `flying_tigers` of a mission sets ([Face films](../formats/fm8.md#playing), [Each mission of
the campaign](scripting.md#each-mission-of-the-campaign)). Thus, replace both, such as `45Volntrs_Moose.fm8` and
`45Tigers_Moose.fm8`. [`examples/mods/trent`](../../examples/mods/trent) gives Moose a new face in this
way, and changes his name from a load script ([The records](scripting.md#the-records)).

`sltool fm8 encode <frames-dir> <film.fm8>` makes a film from the PNG files in a folder. All the files must have the same
size. The film uses them in the order of their names. A pixel less than half opaque becomes the colour that the radio
window draws transparent. If the frames have 256 colours or fewer, the film keeps all of them.
If not, it selects 256 colours, and keeps the transparent colour as it is.
To start from the films of the game, `sltool fm8 extract <film> <out-dir>` saves the frames of a film as PNG files.

### Lines

The game keeps its lines in `ms_speech\msspeech.hog`, under names without an extension, such as
`ABRT_001`. A mod's line replaces the game's line with the same name. `sltool speech extract
ms_speech/msspeech.hog lines` saves every line as a WAV file, to find the one to replace.

The best way to replace a line is with a recording: a WAV, FLAC, MP3, Ogg Vorbis or Opus file
with the name of the line. For example, `abrt_001.wav` or `abrt_001.opus` replaces `ABRT_001`. If a mod
has more than one file, OpenReliant uses the first in the same order as for music ([Music](#music)). The line plays as
recorded, at its own rate, mono or stereo, with the same effects as the lines of the game: the radio
sound for a radio line, and the loudness of the narration for the last word of a briefing. WAV files can hold
16-bit or 8-bit PCM or IMA ADPCM, which audio editors write by default. FLAC is approximately half the size
of WAV, MP3 approximately a fifth and Opus approximately a tenth. For speech, 64 kbit/s is sufficient in MP3, and 32 kbit/s in
Opus. The scenes with Enriquez in the induction and the news reports also accept recordings, with the name of the
scene without `.box`, such as `0015.mp3` for `0015.box`.

A line can also be a speech file in the codec of the game ([Speech files](../formats/speech.md)),
with the name `abrt_001.ut` or `abrt_001`. This also works in older versions of OpenReliant. If a mod has
both, OpenReliant uses the recording. If it has both speech files, it uses `abrt_001`. The codec is good for short
radio lines like the lines of the game, but it distorts long, clean speech, such as a spoken briefing.
`sltool speech encode <line.wav> <line.ut>` makes a speech file from a WAV file. It mixes the sound to mono at
22,050 Hz, the rate of the radio:

```bash
sltool speech encode taunt.wav trptnt_001.ut
```

**Improvement:** the original plays lines only in its own codec.

### A pilot's voice

The pilot of a ship says some lines in its own voice: the prefix of the voice followed by the line, such as
`bantnt_001` for the first taunt of Bandit. The voices of the game are `ban`, `dic`, `fre`, `vip`, `enq`,
`sil`, `tak`, `jor`, `vix`, `cut`, `cla`, `ski`, `jui`, `fac`, `haw`, `arr`, `ner`, `rhi`, `sta`,
`fla`, `wor` and `ego` for the pilots on the side of the player, and `rus`, `chn` and `arb` for the
enemy ([Remarks](../engine/radio.md#remarks)).

| Lines | When the pilot says one |
|---|---|
| `tnt_001` to `tnt_013` | An enemy pilot taunts the player after a hit on the ship of the player |
| `dth_001` to `dth_006` | The pilot dies |
| `ejt_001` | A wingman ejects |
| `res_001` to `res_003` | After a wingman ejects, the last pilot of the wing calls in the rescue |
| `_amt_001` to `_amt_008` | A wingman answers ATTACK MY TARGET |
| `_bkoff_001` to `_bkoff_009` | A wingman answers BACK OFF |
| `_hlpme_001` to `_hlpme_008` | A wingman answers HELP ME |

Thus, the voice `trp` has lines such as `trptnt_001` and `trp_amt_001`. A pilot based on Bandit,
Diceman, Viper, Enriquez or Hawkeye answers the commands to the wingmen from a larger set of lines
([The wingmen's commands](../engine/radio.md#the-wingmens-commands)). If the voice does not have a line,
OpenReliant skips the line and the log tells you.

## Translations

A mod can translate the text of the game with plain text files, with no script.
[Translating the game](translating.md) shows a translator each step. The manifest gives the files
in its `[Text]` section:

```ini
[Text]
Strings=strings.txt
Itac=itac.txt
```

| Key | What the file holds |
|---|---|
| `Strings` | The strings of the game: the menus, the display, the names of ships and weapons |
| `Itac` | The strings of the ITAC: the briefings, the news and the ship database |
| `Subtitles` | The words of the speech lines, which the display shows as subtitles ([Subtitles](#subtitles)) |

- **Start from an export.** `sltool text export <game folder> <folder>` writes the three files
  from your game, with all the strings in them. Change the text after each `=`. Do not change the number
  before it:

  ```text
  186 = WCZYTAJ GRĘ
  188 = WYJŚCIE
  ```

- **The files are UTF-8**, and all text editors open them. `\n` is a line break. A
  text in double quotes keeps the spaces at its ends
  ([Text files](../formats/textfile.md#the-format)).
- **Leave out the text that you do not translate.** If the file does not have a string, or has it without a text,
  the string of the game stays.
- **The files belong to the mod.** They can have any name. They do not replace a game file with the
  same name.
- **More than one mod can give text.** The string of a later mod replaces the string of an earlier mod, string by
  string. Load scripts run after the files. Thus, they can still change a string
  ([The records](scripting.md#the-records)).
- **Letters.** The text of the game is in one Windows code page. OpenReliant selects it from the
  letters of the text of the game and of the files of the mods together: 1251 with Cyrillic letters, 1250
  with a letter of the central European alphabets that 1252 does not have, such as Polish `ł` or Czech
  `č`, and 1252 for all other text. A letter that is not on the page shows as `?`, and the log gives the file and
  the line. The game cannot show a language outside these three pages yet.
- **Fonts.** The outline fonts have the letters of the three pages. The bitmap fonts of the game
  (`--bitmap-fonts`) have only the letters of 1252, and draw the letters of the other pages incorrectly.

The log tells you how many strings each file gives, and gives each line that it cannot use.

**Improvement:** the original takes its text from `LANGUAGE.DLL` and `ITACLANG.DLL` alone.

### Subtitles

The game shows no text for the speech on the radio. A mod can give this text, in the language of the
voices or in a different language. `Subtitles=` in the `[Text]` section gives a text file. Each line of the file has the name of a
speech line, `=`, and the words of the line.

```text
MS1_VIP_001 = Stay on my wing.
MS1_MOO_001 = All fighters, launch when ready. | Good hunting.
```

- **Names.** The name of a line is the name of its speech file, without `.ut`. Letter case is not important.
  `sltool text export` lists them all, under the mission whose script says them.
- **While the line plays**, the display shows the name of the speaker and the text, above the
  instruments. A line without a text shows nothing.
- **Long lines.** The text wraps to two lines. To split a longer text, use `|`. The pieces show one
  after the other. Each piece gets a share of the time of the line that agrees with its length. Thus, you write
  no timings.
- **The subtitle of a mission**, which its script shows in the director's view, replaces
  the text of a radio line there.
- **Turning them off.** Subtitles show while the mod is on.
- **A different look.** The display of a mod can move, scale or hide them, as the part `subtitle_text`
  ([The instruments' parts](scripting.md#the-instruments-parts)). To draw them in its own way, the display
  hides the part and draws `hud.radio_subtitle`, the current text, with `hud.speaker_name`:

  ```lua
  local hud = require("openreliant.hud")

  hud.register_display("subtitles", {
      parts = { subtitle_text = { hidden = true } },
      frame = function(seconds)
          local said = hud.radio_subtitle
          if said then
              hud.text(vector.create(hud.width / 2, 40, 0), `{hud.speaker_name or ""} {said}`, { align = "center" })
          end
      end,
  })
  ```

**Improvement:** the original shows no text for a radio line.

#### Movies and scenes

The same file can give subtitles for the movies and for the scenes with Enriquez, which have no line
names. The name of an entry is then the file name of the movie or the scene, `@`, and the time when the text
shows, in seconds from the start:

```text
New_m01.bik@4.78-7.12 = From now on, you fly with the 45th.
enr_intro.box@0.5-3.2 = Welcome aboard the Reliant.
```

- **Times.** `4.78-7.12` shows the text from 4.78 s to 7.12 s. A single time, such as `4.78`,
  shows it until the next cue starts. Each cue needs a text. OpenReliant skips an entry without a text.
- **Names.** The name is the name of the file, without its folder. Letter case is not important. `sltool hog ls` lists the
  movies (`.bik`) and the scenes (`.box`) of the archives of the game.
- **Where they show.**
  - The full-screen movies: the intro, the chapters, the news threads, the medals and funerals,
    the announcements in the hangar.
  - The briefing movies, along the bottom of the briefing room.
  - The tour of the ship with Enriquez.
  - The news reports on the television of the bunk room, above Click to Leave News Report.
- **The speech lines of Enriquez.** Some words of Enriquez are speech lines, with names as for radio lines.
  Their `|` pieces show one after the other in the same way. These are: her last word after the
  loadout (`enrbr_tag01` to `enrbr_tag28`), her speech at the end of the campaign (`enddebriefing`), the
  briefing speech of a mission, and her lesson in the loadout of mission 1 (`loadout`), which shows
  above the tooltips of the loadout. If a briefing has its own speech, the movie on the screen of the room
  plays without sound, and its cues do not show.
- **Later mods.** The cue of a later mod with the same start time replaces the cue of an earlier mod.

**Improvement:** the original shows no text for the words in its movies and scenes.

## New ships, guns, missiles and pilots

A mod can add ship types, guns, missiles and pilots. Each one has a base in the game (a
ship type can also have no base, see [Ship types without a base](#ship-types-without-a-base)):

- It starts with a copy of the stats of its base. A load script can change them
  ([The records](scripting.md#the-records)).
- It behaves like its base where the game gives that base special behaviour. A ship type based on the
  Phoenix carries the Nova Cannon. A gun based on the Nova Cannon charges up and hits with its
  own damage. A missile based on the Havoc makes a shockwave.

The manifest lists each kind in its own section. Each entry has a section with its
name:

```ini
[Guns]
banana_gun=

[Gun banana_gun]
Base=pulse_cannon
Name=Banana Gun
```

All four kinds have these items:

- `Base` is the record of the game that the new one is based on. Give the OpenReliant name of the record, such as
  `predator` or `pulse_cannon`, or its number. Guns, missiles and pilots need a base.
- `Name` is the name that the game shows, for example on the flight display. Without it, the name of the base
  stays.
- At the start, OpenReliant gives numbers to the items that mods add, after the records of the game, mod by mod in
  load order. Thus, the numbers change with the mods that are on. For this reason, scripts use names: the
  folder name of the mod or the name of its archive without `.hog`, a colon, and the name in the manifest. For example,
  `bananas:banana_gun` is the gun `banana_gun` of the mod in the folder `bananas` or in
  `bananas.hog`.
- The number after a name in the list is the number that the files of the mod, such as its missions and
  models, use for it. When OpenReliant loads a file of the mod, it replaces that number with the
  number that it gave. Thus, the files stay in the formats of the game. If the files of the mod
  do not use the number, leave it empty. The files of the game cannot use what a mod adds. The files of a different mod can use it only through
  the list of that mod ([Another mod's records](#another-mods-records)).
- OpenReliant skips an entry with a mistake, such as a base that is not in the game. The log gives
  the reason.

| Kind | List section | Its own section | First number | Most the mods add | Numbered in the mod's |
|---|---|---|---|---|---|
| Ship types | `[ShipTypes]` | `[ShipType name]` | 256 | 732 | missions' ships, and the carriers they launch from |
| Guns | `[Guns]` | `[Gun name]` | 16 | 240 | models' gun muzzles |
| Missiles | `[Missiles]` | `[Missile name]` | 11 | 245 | models' missile hardpoints, for every loadout tier |
| Pilots | `[Pilots]` | `[Pilot name]` | 194 | 61 | missions' ships' pilots |

[`examples/mods/interceptor`](../../examples/mods/interceptor) adds a faster Predator with its own
name. [`examples/mods/bananas`](../../examples/mods/bananas) adds a gun, a missile, a pilot and a
ship that carries them. [`examples/mods/teapot`](../../examples/mods/teapot) adds a ship with its own
model, made from an OBJ file ([Models from OBJ](#models-from-obj)).

### Another mod's records

The files of a mod can use what a different mod adds, if the mod requires that mod. It lists the record in
its own list section by its qualified name, with the number that its files use for it:

```ini
[Mod]
Requires=realistic-planets

[ShipTypes]
realistic-planets:mars=300
```

- The missions of the mod then place Mars from Realistic Planets as type 300. The record stays in the other
  mod, with all that the other mod gives it, such as its planet entry. Thus, it has no section here.
- The other mod must be in `Requires`. This makes sure that it is on and loads first. The entry
  needs a number. If an entry gives a mod that this mod does not require, or a record that the other mod does not
  add, OpenReliant skips the entry and the log gives the reason.
- This works in the same way for guns, missiles, pilots and game variables.

**Improvement:** the ship types, guns, missiles and pilots of the original are only its own.

### Ship types

```ini
[ShipTypes]
teapot=300

[ShipType teapot]
Base=predator
Model=teapot.shp
Schematic=teapotscem.spr
Name=Teapot
Guns=banana_gun
Missiles=banana
Cockpit=temg_frm.shp
WireFrame=teapotwire
WingIcon=teapoticon
EngineSound=kettle.wav
```

- A ship type uses the cockpit, engine sound and display pictures of its base, except for the ones that it
  gives itself.
- `Model` is the model of the type, a `.shp` file in the mod or the game ([`.SHP`
  models](../formats/shp.md)). It can be a model of the game with the new stats of the type.
- `Schematic` is the sprite set that the display shows for the ship, as the ship of the player and as a target.
  Without it, the type shows the schematic of its base. If the mod has no file with that name, the type uses the
  sprite set of the base as a template. The pictures of the mod with the name of the schematic then draw over its
  shapes ([Shapes](#shapes)): `teapotscem_000.png` is the ship, and `teapotscem_001.png` to
  `teapotscem_004.png` are the hit markers of its four quadrants. Without these pictures, the shapes of the base stay.
- `Guns` is the gun that all guns of the model fire. `Missiles` is the missile that all hardpoints hold,
  whatever the model gives. Give a gun or missile of the game by its name, one that a mod adds by its qualified name, or
  one that this mod adds by its own name.

The loadout screen also offers a ship type that is based on one of the twelve ships that the player can fly, or that has no base.
It shows these types after the ships of the game:

- `Tier` is the campaign tier where the loadout first offers it: 0 at the start to 3 after mission 21.
  Without it, the loadout offers it from the start of the campaign.
- Its name and its model are its own, drawn in green (see
  [Textures in the loadout](#textures-in-the-loadout)). It shows as large as its base, whatever the
  size of its model. The bars on its panel show its own stats, compared with the fighters of the game.
- `Class`, `Access` and `Crew` set the information on the panel. `Class` is one of `light`,
  `light_medium`, `medium`, `heavy`, `advanced_heavy`, `prototype_medium` and `prototype_light`.
  `Access` is one of `bronze`, `silver`, `gold` and `platinum`. `Crew` is a number. Without them, the
  panel shows the values of its base. Its specials and guns are the specials and guns of its base.
- `GunsModel` is the model that the guns view shows in place of the ship, a `.shp` file in the mod or the
  game, in the same units as `Model`. Make it as the game makes them, such as `predator_gun.shp`: the hull
  in lines, which only the ambient light reaches, and the guns as solid parts. Without it, the guns
  view shows the gun model of its base.
- The arc holds twelve ships. If the ships of the game leave no space, the loadout does not offer the ship types of mods that do not
  fit, and the log tells you.
- A saved game keeps the ship type of a mod as its base, so that the original can still load it.
  OpenReliant keeps the ship type of the mod next to the save ([Saved games](../formats/save.md#in-openreliant)).
  It puts it back when you load the save with the mod still on.

When the player flies it, it can also give:

- `Cockpit`, the model of the cockpit frame, a `.shp` file in the mod or the game, such as
  `temg_frm.shp` of the Tempest.
- `WireFrame`, the name of the pictures that the gunnery display shows for the ship, in place of the
  wire frame of its base. `teapotwire_000.png` is the ship. `teapotwire_001.png` and the next pictures are the ship with
  its first, second and later group of guns lit. The display shows these over it for a ship with more
  than one group. Each picture is drawn over the rectangle of the wire frame of the base. Thus, make them all the same
  size, in the shape of the base. For example, the wire frame of the Predator is 92 by 108 pixels of the display. A
  picture at two or four times that size keeps it sharp. If you leave out a picture, the shape of the base stays.
- `WingIcon`, the name of the picture that the wing window shows for the ship, `teapoticon_000.png`.
  It is drawn over the rectangle of the icon of the base.
- `EngineSound`, a WAV file, PCM or IMA ADPCM at any rate, that loops as the sound of the engine. The
  throttle changes its pitch and volume as for the sound of the base type. Give it whole cycles of each tone, so that
  its loop does not click.
- `BlindFire` and `SpectralShields`, `yes` or `no`: if the ship carries blind fire and spectral
  shields. Without them, it carries what its base carries. The loadout lists them with its specials.
  A load script can also change both on any ship type, which includes the ship types of the game
  (`records.ship_types`, [The records](scripting.md#the-records)).

A mission can put the player in a ship type based on a ship that the player cannot fly, such as the
Basilisk. The player flies it with a cockpit only if it gives `Cockpit`. Its base has no wire frame,
wing icon, blind fire or spectral shields. Thus, it has only the ones that it gives. Its `WireFrame` and
`WingIcon` pictures are drawn over the rectangles of the Predator, as for a type without a base. Without
a `Cockpit`, the player flies it like the ships of the game of that kind, without a cockpit, a wire
frame or a wing icon. The log gives the keys that it does not use.

A mission can launch ships from the ship type of a mod, which includes the ship of the player. If the type keeps the
model of its base, it launches them as its base does, such as from the tubes of the Reliant. If the type has
its own model, it launches them as a hangar bay. Each ship waits at the launch point of its gate, a
`launch_point` object of the model ([Models from OBJ](#models-from-obj)). It flies out when its
launch starts.

The ship of the player lands only on a ship that offers a landing. The `Landing` key of a type tells how the
ship of the player lands on it:

- `bay`: the ship flies in at the doors of a gate and down to its launch point, as into a hangar
  bay. The model needs `launch_point` objects ([Models from OBJ](#models-from-obj)).
- `reliant`: the landing of the Reliant, down its first launch tube. This needs the model of the Reliant.
- `yamato`: the landing of the Yamato, onto a pad of the landing bay of the Yamato.
- `badanov`: the landing of the Badanov, into the bay of the model of the Badanov or the Krasny.
- `none`: no landing.

If the model does not have what its landing needs, nothing lands on it, and the log tells you.

Without the key, a type that keeps the model of its base offers the landing of its base. Thus, a type based on
the Reliant lands the player as the Reliant does. A type with its own model offers no landing.

If the carrier of the player offers a landing, PERMISSION TO LAND brings the ship of the player back into
it after the mission script has cleared it to land (`game.landing_cleared = 1`). The bridge of the carrier
answers, and the ship lands, which ends the mission. The bridge officer of the Yamato answers for
a Yamato. The bridge officer of the Reliant answers for all other carriers, which includes the carriers of mods
([#1340](https://github.com/OpenReliant/openreliant/issues/1340)). In a bay, the ship flies in at
gate 0. A mission can land the ship at a different gate, and at a time that it selects, with
`SetAI(player, "land", 1, component(carrier, gate))`
([Landing](../engine/orders.md#landing)). On the Reliant and the Yamato, a land order aimed at a
component also starts the landing immediately. A script can do the same with
`world.player:give_order("land", carrier, 0)`. A mission can also let the player land on a ship that
offers no landing, such as the Victorious, or keep the player off a ship that offers one
([Landing on another carrier](missions.md#landing-on-another-carrier)).

#### Ship types without a base

A ship type can leave out `Base`. It then behaves like a ship that the game gives no special behaviour:

- Its stats start as a copy of the stats of the Predator. A load script can change them
  ([The records](scripting.md#the-records)). The loadout shows it at the size of the Predator.
- It carries blind fire or spectral shields only if `BlindFire` or `SpectralShields` tells it to.
- On the panel of the loadout, it is `light`, `bronze` and has a crew of 1, unless `Class`, `Access` and
  `Crew` give different values.
- The loadout reads its guns and specials from its model: each kind of gun that its gun muzzles fire,
  or the gun that `Guns` gives, up to four kinds. It also shows the Nova Cannon if it fires one, the cloaking device
  if the model can cloak, and reverse thrust if an engine glow points forward. Without a
  `GunsModel`, the guns view shows its own model, all in red.
- Its cockpit, engine sound and display pictures are those of the Predator, unless it gives its own.
- A saved game keeps it as the Predator.

### Guns

```ini
[Guns]
banana_gun=

[Gun banana_gun]
Base=pulse_cannon
Name=Banana Gun
Shot=banana_shot.png
ShotSize=40
Sound=boing.wav
Flash=banana_shot.png
FlashSize=300
```

A gun uses the shots, flashes and sounds of its base, except for the ones that it gives itself:

- `Shot` is a picture in the mod. OpenReliant draws each shot as one flare of it, which faces the camera
  and fades with the life of the shot. OpenReliant finds it as it finds the textures of mods, by its name without the
  extension. Thus, a PNG, DDS or KTX2 file works. Give it a transparent background.
- `ShotSize` is the distance that the picture reaches from the middle of the shot in each direction. The default
  is 60, the size of the flare of the Pulse Cannon.
- `Sound` is a WAV file in the mod, PCM or IMA ADPCM at any rate. Each shot makes this sound instead of
  the sound of the base gun. You hear it as you hear the sound of the base gun: as far, as loud, and with the
  shot.
- `Flash` is a picture in the mod. OpenReliant draws the muzzle flash with it when each shot leaves the
  gun, in place of the flares of its base: across the muzzle and in three blades along the flash. It is added
  to the colours behind it, and becomes smaller as the flash of its base does. OpenReliant finds it as it finds `Shot`. Black is
  transparent, so draw it on black. When flashes light the ship, the light has the colour of the
  picture.
- `FlashSize` is the distance that the flash reaches forward of the muzzle. Its width keeps the proportions of its
  base. The default is the flash of its base: 600 for the guns based on the guns of the fighters.

If the `Sound` of a gun is missing from the mod, or is not a WAV file, OpenReliant skips the gun and the log tells you.
A model gives each gun muzzle a gun type by number. Thus, the own model of a mod fires the guns of the mod by the
numbers in `[Guns]`. A ship type can also fire one with `Guns`, whatever its model gives.

### Missiles

```ini
[Missiles]
banana=

[Missile banana]
Base=bandit
Name=Banana
Model=banana.shp
Description=A homing banana. It locks on slowly, but nothing outruns it.
Tier=0
```

A missile uses the trail, sounds and flight display picture of its base. The meaning of `Model` depends on the
base:

- For a base that hangs on a rail (the Havoc, the Jack Hammer, the Bandit, the Vagabond and the
  Imp), `Model` is the missile that hangs on the hardpoint and launches from it.
- For a base that hangs in a pod (the Screamer, the Raptor, the Solomon and the Hawk), `Model` is
  the missile that flies out of the pod. `Pod` is the pod that hangs on the hardpoint. Without
  `Pod`, OpenReliant uses the pod of the base.

The own model of a mod can hold the missile on its hardpoints. A ship type can carry it with
`Missiles`.

The loadout screen also offers it on its missile page, with the missiles of the game:

- `Tier` is the campaign tier where the loadout first offers it: 0 at the start to 3 after mission 21. Without it,
  the tier of its base. The loadout does not offer a missile based on the torpedo, because it never offers the torpedo.
- `Description` is the text on its panel. Without it, the panel shows the text of its base. The figures on the
  panel are its own, compared with the missiles of the game. A ship carries as many of it as of
  its base.
- Its icon on the arc is the model that hangs on the hardpoint: `Model`, or `Pod` for a base that
  hangs in a pod. If not, the loadout model of its base. OpenReliant makes its red copy from its picture (see
  [Textures in the loadout](#textures-in-the-loadout)).
- The arc has twelve places. The missiles of the game use five to ten of them, by the tier. The
  missiles of mods use the free places in the load order of the mods. The log tells you when some do not
  fit.
- A saved game keeps the missile of a mod on a rack as its base, so that the original can still load it.
  OpenReliant keeps the missile of the mod next to the save. It puts it back when you load the save with
  the mod still on.

### Pilots

```ini
[Pilots]
trooper=

[Pilot trooper]
Base=21
Name=Trooper
Voice=rus
```

A pilot uses the face and voice of its base on the radio, except for the ones that it gives itself. `Base` is
the number of a pilot in `pilotstats.bin`. A mission gives the pilots of its ships by number. Thus, the own
missions of a mod use the pilots of the mod by the numbers in `[Pilots]`. A script can set the pilot of any ship
([Objects](scripting.md#objects)), as the `bananas` example does.

- `Talking`, `Laughing` and `Dying` give the face films that the radio window plays when the pilot speaks,
  laughs and dies. Give a film of the game, such as `45volntrs_plt` from `pilots.hog`, or a `.fm8` file in
  the mod, with or without its extension ([Faces](#faces)). A fourth film, the pilot of the 45th, is the
  same for all pilots. You cannot change it.
- `Voice` is the prefix of the names of the lines of the pilot ([A pilot's voice](#a-pilots-voice)). The
  pilot uses it on the two sides, in place of the two voices of its base. It can be a voice of the game,
  such as `ban` for Bandit or `rus` for the Coalition, or a new voice. The mod gives the lines of a new
  voice.

## Game variables

The script of a mission keeps the state of the campaign in the variables of the game, for example if the
Krasnaya escaped (`krasnaya_alive`). The campaign keeps them from one mission to the next
([The game's variables](../engine/script-vm.md#the-games-variables)). A mod can add its own game variables,
such as a flag that tells if the player beat the pirates in the first mission of the mod.
The manifest lists them as it lists ship types and guns
([New ships, guns, missiles and pilots](#new-ships-guns-missiles-and-pilots)), but they have no
`Base` and no `Name`:

```ini
[GameVariables]
pirates_beaten=40
alarm=41

[GameVariable pirates_beaten]
Start=1

[GameVariable alarm]
Attempt=0
Saved=no
```

- The number after a name is the number that the missions of the mod use for it, from 38 to 255, as in
  `game[40]` in mission source. Numbers 38 to 63 are free in the block of 64 of the original. Thus, a
  mission that uses only these numbers also runs in the original, but the original does not keep them with its saved
  games. OpenReliant gives the variables of mods numbers from 64 on. It changes the numbers in the
  missions of a mod when it loads them, so that two mods never clash. For a variable that only scripts use, leave
  the number empty.
- `Start` is the value that a new campaign gives it. Without it, 0.
- `Attempt` is the value at the start of each attempt at a mission, as the
  `objectives_met` of the game starts at 0. Without it, the campaign keeps the variable from one mission to the
  next.
- `Saved` tells if a saved game keeps it. Without it, `yes`. A saved game keeps the variables of a mod
  in its `.mods` file, by their qualified names, such as `pirates:pirates_beaten`. If you load a saved
  game from before the mod was on, the variable gets its `Start` value.
- These keys make the record of the variable in `records.game_variables`, next to the records of the
  variables of the game. Load scripts can change any of them
  ([The game's variables](scripting.md#the-games-variables)).
- Scripts read and set the values with `world.variable` and `world.set_variable`. The variable of a mod has its
  qualified name, or its own name in the scripts of the same mod ([Objects](scripting.md#objects)). The
  news reports after the movie of a chapter can also wait on them and set them
  (`chapter_reports`, [Each mission of the campaign](scripting.md#each-mission-of-the-campaign)).
- The missions of a different mod can use them through the list of that mod
  ([Another mod's records](#another-mods-records)).

**Improvement:** the game variables of the original are only its own. Its code holds what the campaign
does with them.

## Models

A model is a `.shp` file ([`.SHP` models](../formats/shp.md)). `sltool` builds one for a mod from an
OBJ or a glTF file. It also exports the models of the game as glTF, so that you can start from them.

### Models from OBJ

`sltool shp from-obj` builds a model for a mod from a Wavefront OBJ file, which Blender and most
modelling tools export. The model contains nothing from the game:

```bash
sltool shp from-obj teapot.obj teapot.shp --two-sided
```

Each object in the file becomes a part of the model by its name. Letter case is not important.
OpenReliant ignores a suffix such as `.001`, which modelling tools add to copies:

| Object | What it becomes |
|---|---|
| `cockpit` | The cockpit, a separate part. It leaves the ship as the pod of the pilot when the pilot ejects |
| `gun_muzzle:<gun type>` | The point where a gun fires from: a gun of that type, by its number in `gunstats.bin` (without a number, 1, the Laser Cannon) |
| `missile:<missile>` | A missile hardpoint, which holds that missile type for all loadout tiers (without a number, 0) |
| `engine_glow:<glow>` | The glow of an engine, which burns backward from the middle of its box. The width and height of the box are those of the plume. Half its length is the distance that the plume reaches at full throttle. The number selects one of the seven glows of the game. The ships of the player use 1 |
| `light:<colour>` | A light: a sprite as large as its box, which lights nothing around it |
| `eject_point` | The point from which the pod of the pilot is thrown up, on the cockpit if there is one |
| `launch_point`, `dock_point` | The point where a ship launches from or docks |
| `jump_trail` | The point where one of the trails comes from when the ship jumps |
| `jump_light` | The point where one of the lights flashes along the hull when the ship jumps |
| anything else | The body |

An attachment is at the middle of the corners of its object. It is as large as their bounding box. Thus,
a small box or one triangle is sufficient to mark one. In the OBJ file of the teapot, each gun muzzle,
engine glow and missile hardpoint is one triangle:

```text
o Teapot
usemtl teapot
f 1/1/1 2/2/2 7/7/7
...
o cockpit
usemtl teapot
f 501/501/501 507/507/507 506/506/506
...
o gun_muzzle:1
f 801 802 803
o engine_glow:0
f 807 808 809
o missile:0
f 813 814 815
o eject_point
f 825 826 827
```

- **Textures.** Each face of the body and the cockpit uses the texture that its `usemtl` gives, by the
  name of the texture without its extension, such as `teapot` for `teapot.png` in the mod. A face without
  a `usemtl` has no texture. OpenReliant does not read the `.mtl` file.
- **Normals.** A vertex uses the normal that the file gives it. Without one, it gets the average of the
  normals of the faces around it.
- **Options.** `--two-sided` also draws each face from behind, for a model with open edges.
  `--cloak` adds the meshes that a ship needs to cloak. `--density` sets the weight of each part for its
  size. The default, 0.1, makes a ship approximately as heavy as the Predator at the size of the Predator.
- **Axes.** `sltool` reads the file as Blender exports it, with Y up and the nose toward +Z. `sltool shp
  obj` exports the models of the game in the same way. Thus, a game model that you export and build again comes back
  in the same place.
- **Size.** A part holds a maximum of 65,535 vertices and 65,535 triangles, the limit of the format.
  `sltool` stops with an error if a part has more. The fighters of the game have some hundred triangles. OpenReliant
  draws tens of thousands, but each one uses time in each frame, which includes shadows.
- **What is generated.** Each part gets one level of detail, a collision tree of boxes around its
  faces, and a mass as if it filled its bounding box. If a model has no `jump_trail` objects, it gets
  a jump trail at each engine glow. Thus, each engine has a trail when the ship jumps.

[`examples/mods/teapot`](../../examples/mods/teapot) builds its ship in this way, and
[`examples/mods/bananas`](../../examples/mods/bananas) builds its missile in this way.

### Models from glTF

`sltool shp from-gltf` builds a model for a mod from a glTF 2.0 file. Blender and most
modelling tools export this format, and most model sites offer it. `sltool` reads a `.gltf` file with its buffers in files
next to it or in it, or a binary `.glb` file:

```bash
sltool shp from-gltf viper.gltf mods/viper/viper.shp --scale 2
```

`sltool` builds the model as from an OBJ file ([Models from OBJ](#models-from-obj)), with the same names
and options:

- **Nodes.** Each node with a mesh becomes an object with its name. Each node without a mesh or
  children, such as an empty of Blender, marks an attachment or a jump point by its name, such as
  `gun_muzzle:1`. A marker is a cube two units across, scaled, turned and moved as its node is. Thus,
  to give the plume of an engine glow a length, scale its marker along that length. `sltool` applies the transform of each node,
  and `--scale` scales the full model.
- **Materials.** Each material becomes a texture with the name of the model and its number, such as
  `viper_0.png` for `viper.shp`. `sltool` writes it next to the model with its maps ([Material
  maps](#material-maps)): the colour, which is the colour texture multiplied by the colour if there
  is one; the roughness and metalness, from the textures and values; the normal map; and the
  emissive map if the material glows, which includes `KHR_materials_emissive_strength`. Each map has the
  size of the colour texture.
  Textures must be PNG files. `sltool` skips a texture that is not a PNG file, or whose file is missing or cannot be
  read, and gives a warning.
- **What is not read.** Animations, skins, morph targets, cameras, lights, sparse accessors, a second
  set of texture coordinates, and the extensions other than the emissive strength. `sltool` does not read a file that requires
  an extension other than `KHR_materials_emissive_strength`, `KHR_materials_specular` or
  `KHR_texture_transform`, which it can draw without.

### The game's models as glTF

To start from a model of the game, `sltool shp gltf` writes it as glTF. It writes its attachments as
empty nodes with the names that `from-gltf` reads. With `--textures`, it also writes its pictures next to it:

```bash
sltool shp gltf USLF_Prd.SHP predator.gltf --textures tcachehw.dat palette.tga
```

Each part is a node under the part that it hangs from, with its first level of detail (`--lod` selects
a different level). Without `--textures`, the materials give the names of their pictures, but `sltool` does not write the pictures.
When you build the model again with `from-gltf`, all parts except a part with the name `cockpit` join the
body. The textures get the name of the new model, and `sltool` skips missing pictures. Share only
your own work in a mod, never the models or pictures of the game.

## Missions

A mission is a `.DTE` file ([`.DTE` missions](../formats/dte.md)) with the name of its number, such as
`mission5.dte`. The game keeps its missions in `missions\` and `resource.hog`. The
`mission5.dte` of a mod replaces mission 5. A mission with a new number, such as `mission90.dte`,
adds a mission. A game mode can fly it ([Game modes](scripting.md#game-modes)), and `--mission 90`
starts it. A mission with a number from 1 to 28 can also join the campaign of the game, such as the missions 12,
13, 17 and 22 that the campaign does not fly ([The campaign's
missions](scripting.md#the-campaigns-missions)). A load script gives it what the campaign gives its
missions: the briefing, the carrier, the objectives, the date, the awards, the report and
debriefing by Enriquez, the ITAC news, the landing and the wing pilots ([Each mission of the
campaign](scripting.md#each-mission-of-the-campaign)).

A mod that puts mission 12 back has `mission12.dte`, a recording of its spoken briefing,
`brief12.mp3`, and a load script:

```ini
[Mod]
Name=Mission 12 Restored
Version=1.0

[Scripts]
Load=campaign.luau
```

```lua
-- campaign.luau
local records = require("openreliant.records")

-- Fly mission 12 between missions 11 and 14.
local campaign = records.campaign
table.insert(campaign, 12)
table.sort(campaign)
records.campaign = campaign

-- Enriquez speaks the briefing over another mission's movie, and debriefs it.
local mission = records.missions[12]
mission.hologram = "new_m05.bik"
mission.speech = "brief12.ut"
mission.objectives = { "Protect the Reliant", "Destroy the Black Guard" }
local debriefing = mission.debriefing
debriefing.success = { "Good work out there. The Reliant is safe, for now." }
mission.debriefing = debriefing
```

- OpenReliant reads a mission as the original does. It has no mission format of its own. A mission
  made for the original works in OpenReliant. A mission made for OpenReliant works in the original,
  unless it uses what a mod adds.
- The mission of a mod can use the ship types, guns, missiles and pilots that the mod adds, by the numbers in
  its manifest ([New ships, guns, missiles and pilots](#new-ships-guns-missiles-and-pilots)).
- A script can run with a mission. The manifest lists it under `[Missions]`
  ([Kinds of scripts](scripting.md#kinds-of-scripts)).
- `sltool dte` lists the ships, triggers and script parts of a mission, and disassembles its script
  ([Tools](#tools)).
- [OpenReliant Editor](https://github.com/OpenReliant/openreliant-editor), a mission editor and
  script debugger, is available as an early preview
  ([#1126](https://github.com/OpenReliant/openreliant/issues/1126)). You can also write a mission
  as Luau source in any text editor. `sltool dte build` compiles it, and `sltool dte decompile`
  writes any mission as source ([Writing missions](missions.md)).
  [StarLancerEditor](https://src.ug.gg/mini/starlancereditor), a community project, changes missions
  into YAML files and back.

### Checking a mission

You can start a mission that a mod adds or replaces directly from the command line. You can do a check of any
moment of it, without flying up to that moment ([Configuration](configuration.md#the-mission)):

```bash
openreliant --mission 2 --skip-launch --part "antanov in" --screenshot antanov.png --screenshot-ticks 1000
openreliant --mission 2 --skip-launch --watch reliant --screenshot reliant.png --screenshot-ticks 300
```

- `--mission <number>` starts the mission, from a mod or the game.
- `--skip-launch` plays the launch of the player, but does not show it.
- `--part <name>` runs a part of the mission script after the launch, as a trigger does.
  `sltool dte parts` lists the parts. A part starts from the opening state of the mission. Thus, if a part
  needs ships or flags from an earlier part, these can be missing.
- `--watch <ship>` points the camera at one of the ships of the mission. `--watch-from` sets the
  position of the camera. `sltool dte ships` lists the ships. The full name of a ship selects it, also when the names of other ships
  contain it, such as `RELIANT` and `RELIANT NANNY`. A cutscene in the mission script
  takes the camera from it.
- `--screenshot` saves a picture after `--screenshot-ticks` game ticks and quits.

`openreliant missions` lists the missions, which includes the missions of mods, and makes sure that they load. It shows `mod` in the
file column for the mission of a mod. It also accepts `--no-mods`.

## Scripts

Mods can include scripts in [Luau](https://luau.org), a version of Lua. OpenReliant
runs them while you play. [Scripting](scripting.md) explains them step by step, from a first
script. The [scripting reference](reference.md) lists all that they can use. In summary:

- **Load scripts** run one time at the start and change the records of the game: the stats of ships, guns,
  missiles and pilots, and the text of the game.
- **Global scripts** run for the full game. **Mission scripts** run while their mission runs. They
  react to events in the game, and change the game, through hooks on the functions and events of
  the game.
- **Object scripts** run on each ship of a class or a type, such as each fighter, while it is in
  the mission. **Missile scripts** run on each missile in flight, and **turret scripts** on each
  turret.
- **Player and menu scripts** draw over the flight display and the menus, play sounds and music,
  and react to the keys.
  Menu scripts can also replace the screens of the front end, and add game modes and campaigns to
  GAME MODES on the main menu ([Menus, game modes and campaigns](scripting.md#menus-game-modes-and-campaigns)).

A mod lists its scripts in its manifest:

```ini
[Scripts]
Load=balance.luau
Global=rules.luau

[Missions]
mission2.dte=escort.luau
```

Scripts are normal files of the mod. A folder mod keeps them next to `mod.ini`, and `sltool hog
pack` packs them into the archive. The shaders of the post effects and functions of a mod, files
that end in `.frag` or `.glsl`, are kept in the same way ([Post effects](scripting.md#post-effects)).
Scripts and shaders do not replace game files. But a `device.glsl`, `bloom.glsl`,
`shadow.glsl` or `depth.glsl` of a mod can replace the shader of OpenReliant with that name
([Replacing OpenReliant's shaders](scripting.md#replacing-openreliants-shaders)).
[`examples/mods`](../../examples/mods) contains example mods for mod makers. They show how the
scripting works. They are not supported mods.

**Improvement:** the original has no scripting other than its mission scripts.

## Tools

`sltool` comes with `openreliant` in each release
([Builds and releases](../port/platform.md#builds-and-releases)). The commands that mod makers use
most:

| To | Run |
|---|---|
| List or extract the files of an archive | `sltool hog ls <archive>`, `sltool hog extract <archive> <out-dir>` |
| Pack a folder mod into an archive | `sltool hog pack <folder> <archive> --checksum` |
| Save the textures of the game as PNG files | `sltool tcache extract tcachehw.dat palette.tga <out-dir> [name...]` |
| Save the shapes of a sprite set as PNG files | `sltool spr extract <sprite> <out-dir>` |
| Export a model of the game | `sltool shp gltf <model> <out.gltf>`, `sltool shp obj <model> <out.obj>` |
| Build a model | `sltool shp from-obj <in.obj> <out.shp>`, `sltool shp from-gltf <in.gltf> <out.shp>` |
| Save the frames of a face film, or make a film | `sltool fm8 extract <film> <out-dir>`, `sltool fm8 encode <frames-dir> <film>` |
| Save lines as WAV files, or make a line | `sltool speech extract <archive> <out-dir>`, `sltool speech encode <in.wav> <out.ut>` |
| List the sounds of a sound bank, or save them as WAV files with the names that the sounds of a mod use | `sltool fat ls <bank>`, `sltool fat extract <bank> <out-dir>` |
| List a mission's ships, triggers and script parts | `sltool dte ships <mission>`, `sltool dte triggers <mission>`, `sltool dte parts <mission>` |
| List a stats table | `sltool stats list <stats.bin>` |

`sltool help` lists all commands. The [README](../../README.md#reverse-engineering--analysis-tools)
links each command to the page of its format. `openreliant` also has three commands for mod makers:

- `openreliant missions` does a check of missions ([Checking a mission](#checking-a-mission)).
- `openreliant hooks` lists the hooks that scripts can use ([Hooks](scripting.md#hooks)).
- `openreliant debug` steps through the script of a mission while the game plays it
  ([Debugging mission scripts](debugging.md)).

## Sharing a mod

A folder mod is easy to use while you work on it. To share it, pack it into one archive. Players
put the archive in their `mods` folder:

```bash
sltool hog pack mods/coyote coyote.hog --checksum
```

The archive holds all the files of the folder, which includes the manifest, the thumbnail, the scripts and the shaders.
It works in the same way as the folder. `--checksum` writes `coyote.hog.sha256` next to it
([Checksums](#checksums)).

- Give the manifest a `Name`, a `Version`, a `Description` and a `Url`, so that players know what
  the mod is and where to find its updates. Also give `OpenReliant` for the version that it needs
  ([The manifest](#the-manifest)).
- Share only work that you have the right to share: your own work, or work whose licence lets you share it. Fonts, models,
  pictures and sounds from other sources each have their own licence.
- The [mods page of OpenReliant](https://mods.openreliant.space/) lists mods made for
  OpenReliant. GET MODS on the mods screen installs them from it
  ([Getting mods from the catalogue](#getting-mods-from-the-catalogue)).

### The thumbnail

A mod can include a picture of itself, `mod.png`. The mods screen shows it above the
details of the mod. It fits in a box of 175 by 70 of the 640x480 points of the screen. Thus, a wide picture such as
700x280 fills it best. On a large window, the box is a little wider for its height, because the
margins of the panel use less space. Thus, the same picture still fits. As the manifest, it does not
replace a game file.

### Checksums

An archive can have a checksum file next to it, with the name of the archive plus `.sha256`. It uses the format that
`sha256sum` writes: the SHA-256 hash of the archive in hexadecimal, two spaces, and the name of the archive.
When the mod loads, OpenReliant compares the archive with it. If they do not agree, OpenReliant skips the mod,
because the archive is damaged or is not the archive that the checksum was made for. The mods screen
shows the mod in red. `sltool hog
pack <folder> <archive> --checksum` writes a checksum file next to the archive that it makes.
`sha256sum -c music.hog.sha256` does a check by hand. Folder mods do not have checksums.

## Log messages

OpenReliant writes its log to the terminal that it runs in, and to `openreliant.log` in the game folder
([The log file](installation.md#the-log-file)). When you report a [mod or scripting
problem](https://github.com/OpenReliant/openreliant/issues/new?template=mod_problem.yml), attach the log.
At the start, the log lists each mod that OpenReliant loads, in order, by the name in its manifest if it has
one. Then it tells what each file of the mod does: which game file, texture, shape, picture, font,
line or sound it replaces, which file of an earlier mod it replaces, or which file it adds.

- A recording in a different format from the game file that it replaces, such as `New_Pensive.flac`, shows as
  replacing `New_Pensive.wav`. A movie such as `warty_.webm` shows as replacing the movie
  `warty_.bik`.
- A mod that the mods screen turned off shows as off, and OpenReliant uses none of it.
- When a font loads, the log gives the outline font that draws it.

```text
info(mods): music.hog matches music.hog.sha256
info(mods): mod 1 of 2: Coyote HD 1.0, by Someone (coyote)
info(mods): coyote replaces USA_Coyote.SHP
info(mods): mod 2 of 2: music.hog
info(mods): music.hog replaces New_Pensive.wav
info(mods): music.hog adds msc_theme.wav
info(mods): the mod old-ships is off
info(fonts): optfnt.fnt uses Newtown, with strokes 0.002 em wider
info(scripts): balance: ran balance.luau
info(scripts): balance: the Laser Cannon hits shields for 10 and hulls for 10
```

The messages and errors of a script come after the name of its mod, as above.
[Scripting](scripting.md#when-something-goes-wrong) explains the usual ones.

### When something goes wrong

| In the log | What to check |
|---|---|
| A file `adds` where it must replace a file of the game | Its name: the name of the game file, without folders, in any letter case. Textures, pictures, shapes, lines, music, sounds and faces have names as their sections tell you. If the log also says `can't list the game's ...`, the name can be correct |
| `can't list the game's archive <name>, so the log may say a mod adds a file it replaces` | The archive of the game is damaged. The mod still works if its files have the correct names |
| `skipping <name>: <error>` | A link in `mods` or in a mod whose target is missing, or an entry that OpenReliant cannot read. Repair or remove it |
| `skipping <name>: a mod must be a .hog archive or a folder` | Only folders and `.hog` archives go directly in `mods` |
| `skipping <mod>/<file>: a mod's files must be directly in its folder` | Move the file out of its subfolder |
| `skipping <mod>/<file>: file names must be plain names in printable ASCII, like archive member names` | Change the name of the file |
| `skipping the mod <mod>: it needs OpenReliant <version>, and this is <version>` | Update OpenReliant, or make sure that the `OpenReliant=` of the mod is correct ([The manifest](#the-manifest)) |
| `skipping the mod <mod>: it needs the mod <name>, which doesn't load before it` | Add that mod, turn it on, or move it above this mod on the mods screen ([The manifest](#the-manifest)) |
| `skipping the mod <archive>: checking <file> failed: ...` | The archive does not agree with its checksum. Download it again, or pack it again with `--checksum` ([Checksums](#checksums)) |
| `<mod>: mod.ini: the <kind> '<name>' ...` | The entry in the message, and the problem that it gives ([New ships, guns, missiles and pilots](#new-ships-guns-missiles-and-pilots), [Game variables](#game-variables)) |
| `skipping the picture that replaces <name>: it's <size>, and the original is <size>` | That picture must keep the original size ([Pictures](#pictures)) |
| `skipping the picture that replaces <name>: it's <size>, and it must be a whole multiple of the original's <size>, at most 8192 pixels across` | That picture must have the original size or a whole multiple of it ([Pictures](#pictures)) |
| `<set>: shape <n> is cut short: its rows run past the end of its block, so it draws nothing` | The file of the set is broken at that shape. Make the set again, or give a picture in its place ([Shapes](#shapes)) |
| `the <map> of <texture> is left out: it is <size> and its picture <size>` | A map must be the same size as its texture ([Material maps](#material-maps)) |
| `the <map> of <texture> is left out: it has <n> mipmap levels and its picture <n>` | Save the DDS or KTX2 map with all its mipmaps, as many as the picture has ([Compression](#compression)) |
| `<file> is left out: it is compressed in <format>, which the device doesn't take` | The GPU does not accept that format. Use a PNG file ([Compression](#compression)) |
| `the line <name> is not in ms_speech/msspeech.hog` | The name of the line ([Lines](#lines)) |
| `the radio's film <name> is left out: ...` | The name of the film ([Faces](#faces)) |
| `the dead channel's film pilots\static.fm8 is left out too: ...` | The `pilots.hog` of the game is missing or damaged |
| `the mod's music <path> may loop back to the wrong moment, since the game's piece can't be read: ...` | Keep the piece of the game in the game folder ([Music](#music)) |
| `the movie <name> is left out: its video isn't VP9 of profile 0, 8 bits with 4:2:0 colour` | Encode it again as VP9, with `-pix_fmt yuv420p` in FFmpeg ([Movies](#movies)) |
| `the movie <name> is left out: ...` | The file is damaged, or it is not a WebM or Matroska file of the kind that OpenReliant plays ([Movies](#movies)) |
| `the movie <name> plays without its sound: it is <codec>, and OpenReliant plays Opus and Vorbis` | Encode its sound as Opus or Vorbis, with `-c:a libopus` in FFmpeg ([Movies](#movies)) |
