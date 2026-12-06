# What mods can do

This page lists what mods can do in OpenReliant. Each line links to the explanation of the feature.
If an example mod shows the feature, the line also links to it. [Modding](modding.md) and
[Scripting](scripting.md) explain the features in full. [`examples/mods`](../../examples/mods)
contains the examples. Their files have comments.

A mod is a folder or an archive in the `mods` folder of the game folder ([A first mod](modding.md#a-first-mod)).
A mod never changes the files of the game on disk. On the mods screen, players turn mods on and off and set their order
([The mods screen](modding.md#the-mods-screen)).

## Replace the game's files

| A mod can | Read | Example |
|---|---|---|
| Replace any file of the game by its name: a model, a sound bank, a piece of music, a line of speech, a face, a movie, a mission or a stats table | [How files are replaced](modding.md#how-files-are-replaced) | [`trent`](../../examples/mods/trent) |
| Add files with new names, for use by its own models, missions and scripts | [How files are replaced](modding.md#how-files-are-replaced) | [`teapot`](../../examples/mods/teapot) |
| Replace a piece of music with WAV, FLAC, MP3, Ogg Vorbis or Opus. The music loops at the same point as the music of the game | [Music](modding.md#music) | [`music`](../../examples/mods/music) |
| Replace the sounds of the game one at a time with WAV, FLAC, MP3, Ogg Vorbis or Opus. For example: the guns, the explosions, the engines, the sounds of the menus and the warnings of Betty | [Sounds](modding.md#sounds) | |
| Replace the faces of the pilots and the lines that they say. The new face films can be sharper than the films of the game | [Faces and voices](modding.md#faces-and-voices) | [`trent`](../../examples/mods/trent) |
| Give lines of speech, briefings and the scenes with Enriquez as WAV, FLAC, MP3, Ogg Vorbis or Opus recordings. They play as recorded | [Lines](modding.md#lines) | |
| Replace the movies with WebM or Matroska files. These files can be sharper than the movies of the game | [Movies](modding.md#movies) | |

## Change the look

| A mod can | Read | Example |
|---|---|---|
| Replace textures with PNG pictures of any size, or with DDS and KTX2 files that are already compressed | [Textures](modding.md#textures) | |
| Give surfaces normal, material and glow maps, with the lighting of modern games | [Material maps](modding.md#material-maps) | |
| Draw the ships differently in the loadout | [Textures in the loadout](modding.md#textures-in-the-loadout) | |
| Replace the shapes of the interface. They stay sharp at all window sizes | [Shapes](modding.md#shapes) | |
| Replace the backgrounds of the screens, which includes widescreen backgrounds. Replace the panels of the loadout and the power ball at a multiple of their size | [Pictures](modding.md#pictures) | |
| Replace the fonts of the interface with TrueType or OpenType fonts | [Fonts](modding.md#fonts) | |
| Change how surfaces are lit, with GLSL surface and lighting functions | [Surface and lighting functions](scripting.md#surface-and-lighting-functions) | [`cel-shading`](../../examples/mods/cel-shading) |
| Draw post effects over the frame | [Post effects](scripting.md#post-effects) | [`crt`](../../examples/mods/crt) |
| Read the depth of the scene in a post effect, for fog, outlines or depth of field | [Post effects](scripting.md#post-effects) | |
| Replace OpenReliant's own shaders | [Replacing OpenReliant's shaders](scripting.md#replacing-openreliants-shaders) | |

## Add ships, weapons and pilots

| A mod can | Read | Example |
|---|---|---|
| Add ship types, based on a ship type of the game or on no ship type. Each one has its own model, cockpit, display pictures and engine sound, and the loadout offers it | [Ship types](modding.md#ship-types) | [`teapot`](../../examples/mods/teapot), [`interceptor`](../../examples/mods/interceptor) |
| Add guns, with their own shots, sounds and muzzle flashes | [Guns](modding.md#guns) | [`bananas`](../../examples/mods/bananas) |
| Add missiles with their own models. The loadout offers them | [Missiles](modding.md#missiles) | [`bananas`](../../examples/mods/bananas) |
| Add pilots, with their own faces and voices | [Pilots](modding.md#pilots) | [`bananas`](../../examples/mods/bananas) |
| Build models from OBJ or glTF files, and export the models of the game as glTF | [Models](modding.md#models) | [`teapot`](../../examples/mods/teapot), [`bananas`](../../examples/mods/bananas) |
| Change the stats of all ships, guns, missiles and pilots, and the text of the game | [The records](scripting.md#the-records) | [`balance`](../../examples/mods/balance), [`trent`](../../examples/mods/trent) |
| Translate the text of the game with plain text files, with no script | [Translations](modding.md#translations) | |
| Show subtitles for the speech on the radio, the movies and the scenes with Enriquez, from a plain text file | [Subtitles](modding.md#subtitles) | |

## Missions and game modes

| A mod can | Read | Example |
|---|---|---|
| Replace missions, or add new ones, in the standard `.DTE` format | [Missions](modding.md#missions) | |
| Write a mission as text, or change a mission of the game. Then build it into a `.DTE` file with `sltool dte build` | [Writing missions](missions.md) | |
| Start a mission at a later part, or watch any of its ships, to do a check of the mission | [Checking a mission](modding.md#checking-a-mission) | |
| Stop the script of a mission at breakpoints, and step through it while the mission plays | [Debugging mission scripts](debugging.md) | |
| Run scripts with one mission | [Kinds of scripts](scripting.md#kinds-of-scripts) | |
| Say lines on the radio, to add chatter or to give voices to a mission that has none | [The radio](scripting.md#the-radio) | |
| Set the state of the objectives of a mission, if the script of the mission does not set it | [A mission's objectives](scripting.md#a-missions-objectives) | |
| Set the target of the player and the primary target of the mission, such as the next component to destroy | [The player's target](scripting.md#the-players-target) | |
| Add game modes to the main menu, with their own rules | [Game modes](scripting.md#game-modes) | [`arena`](../../examples/mods/arena), [`interceptor`](../../examples/mods/interceptor) |
| Add campaigns, with briefing screens and movies | [Campaigns](scripting.md#campaigns) | [`campaign`](../../examples/mods/campaign) |
| Put missions into the campaign of the game, or replace its missions. Each mission has its briefing, carrier, objectives, date, awards, report and debriefing by Enriquez, ITAC news, landing, chapter news, wing pilots, and the rules that the game applies to specific missions. They go through the rooms and the saved games of the game | [The campaign's missions](scripting.md#the-campaigns-missions), [Each mission of the campaign](scripting.md#each-mission-of-the-campaign) | |
| Change the pilots of the KILLBOARD in the ITAC, and the missions that they join, leave and do not fly | [The KILLBOARD's pilots](scripting.md#the-killboards-pilots) | |
| Change the music and the name of each track of the CD player in the rooms. Add new tracks on pages after the pages of the game | [The CD player's tracks](scripting.md#the-cd-players-tracks) | [`music`](../../examples/mods/music), [`cd-player-pages`](../../examples/mods/cd-player-pages) |
| Change the views of the rooms: their movies, their labels, where they go, and what opens there | [The rooms' views](scripting.md#the-rooms-views) | |
| Change the stats and the text only for the missions of a game mode. The campaign of the game does not change | [Game modes](scripting.md#game-modes) | |

## Change how the game plays

| A mod can | Read | Example |
|---|---|---|
| Hook the functions of the game, such as damage, shots, missile launches, orders and the commands of the mission script, to change or stop them | [Hooks](scripting.md#hooks) | [`rules`](../../examples/mods/rules) |
| Inspect an order's target and react when orders are pushed or popped | [Targets](scripting.md#targets) | [`rules`](../../examples/mods/rules) |
| React to the events of the mission, such as a destroyed or docked ship | [Mission and engine events](scripting.md#mission-and-engine-events) | [`rules`](../../examples/mods/rules), [`tally`](../../examples/mods/tally) |
| Change what the radio says | [Changing what the radio says](scripting.md#changing-what-the-radio-says) | [`arena`](../../examples/mods/arena), [`teapot`](../../examples/mods/teapot) |
| Run a script on each ship of a class or a type | [Object scripts](scripting.md#object-scripts) | [`wingmen`](../../examples/mods/wingmen) |
| Run a script on each missile in flight. The script can give it a new target, make it home or fly straight, or make it explode | [Missile scripts](scripting.md#missile-scripts) | |
| Run a script on each turret, to select its target | [Turret scripts](scripting.md#turret-scripts) | |
| Give orders to ships, and add new AI orders | [Orders](scripting.md#orders), [Custom AI orders](scripting.md#custom-ai-orders) | [`custom-order`](../../examples/mods/custom-order), [`wingmen`](../../examples/mods/wingmen) |
| Change the combat maneuvers of the AI, add new ones, and select the maneuver that a fighting ship flies | [Combat maneuvers](scripting.md#combat-maneuvers) | |
| Move, scale, align, change or hide the text and pictures in the instruments of the game, such as the name and face of the speaker. The instruments stay | [The instruments' parts](scripting.md#the-instruments-parts) | |
| Draw the ball of the power window in a new display | [The game's instruments](scripting.md#the-games-instruments) | |
| Choose the pilot who flies a ship | [Objects](scripting.md#objects) | [`bananas`](../../examples/mods/bananas) |
| Find the objects near a ship, and calculate with positions and angles | [Where things are](scripting.md#where-things-are) | [`wingmen`](../../examples/mods/wingmen) |
| List the parts and attachment points of a ship, and see which parts are destroyed | [A ship's parts](scripting.md#a-ships-parts) | |
| Destroy ships, or one of their components, such as a shield generator | [A ship's parts](scripting.md#a-ships-parts) | |
| Keep data with each saved game and for all games, and run timers | [Saved games](scripting.md#saved-games), [Storage](scripting.md#storage), [Timers](scripting.md#timers) | [`tally`](../../examples/mods/tally) |
| Let scripts and mods talk to each other | [Events](scripting.md#events), [Interfaces](scripting.md#interfaces) | [`wingmen`](../../examples/mods/wingmen) |

## The display, the menus and the controls

| A mod can | Read | Example |
|---|---|---|
| Draw over the flight display and the menus: text, lines, rectangles, the pictures and fonts of the mod, and the shapes of the game from any of its sprite sets | [Drawing](scripting.md#drawing), [Pictures, shapes and fonts](scripting.md#pictures-shapes-and-fonts) | [`dvd`](../../examples/mods/dvd), [`drawing-assets`](../../examples/mods/drawing-assets), [`cd-player-pages`](../../examples/mods/cd-player-pages) |
| Find where the player is in the rooms of the carrier, and get a notification when this changes. Draw over the rooms and their screens | [The rooms](scripting.md#the-rooms) | [`cd-player-pages`](../../examples/mods/cd-player-pages) |
| Turn the pages of the CD player, to show the lists of the two carriers on each carrier | [The rooms](scripting.md#the-rooms) | [`cd-player-pages`](../../examples/mods/cd-player-pages) |
| Add displays to the flight display | [HUD displays](scripting.md#hud-displays) | [`arena`](../../examples/mods/arena), [`strafe-run`](../../examples/mods/strafe-run) |
| Replace, move and scale the HUD instruments of the game, and read what they show | [The game's instruments](scripting.md#the-games-instruments) | [`hud-layout`](../../examples/mods/hud-layout) |
| Add screens, and replace the screens of the front end | [Screens](scripting.md#screens), [Replacing a screen](scripting.md#replacing-a-screen) | [`main-menu`](../../examples/mods/main-menu), [`strafe-run`](../../examples/mods/strafe-run) |
| Add camera views | [Camera views](scripting.md#camera-views) | [`strafe-run`](../../examples/mods/strafe-run) |
| Receive the keys and the controls of the game. Add controls that the player binds on the controls screen | [Keys and actions](scripting.md#keys-and-actions) | [`custom-order`](../../examples/mods/custom-order), [`strafe-run`](../../examples/mods/strafe-run) |
| Play the sounds of the game and the sound files of the mod in 2D or 3D, at an object or a point. Play, fade out and stop music, and get a notification when it changes. Play the lines of Betty | [Sound](scripting.md#sound) | [`audio`](../../examples/mods/audio) |
| Offer a page of options on the mods screen | [Options](scripting.md#options) | [`wingmen`](../../examples/mods/wingmen) |

## Tools for mod makers

| Tool | Read |
|---|---|
| `sltool`. It extracts the files of the game, and builds models, face films, lines and archives | [Tools](modding.md#tools) |
| Starting and checking a mission from the command line | [Checking a mission](modding.md#checking-a-mission) |
| OpenReliant Editor, an early preview of the mission editor and script debugger | [OpenReliant Editor](https://github.com/OpenReliant/openreliant-editor), [Writing missions](missions.md) |
| A console in the game, and scripts that reload when you save them | [The console](scripting.md#the-console), [Reloading](scripting.md#reloading) |
| Completion and type checks in an editor | [Editors](scripting.md#editors) |
| Lines and text drawn in the world, to see what a script does | [Debug drawing](scripting.md#debug-drawing) |
| The log. It tells you what the files of each mod do | [Log messages](modding.md#log-messages) |
| Packing a mod into one archive, with a checksum and a thumbnail | [Sharing a mod](modding.md#sharing-a-mod) |

## Not yet

These features are planned. Each one has an issue:

- Movies in AV1 ([#1334](https://github.com/OpenReliant/openreliant/issues/1334))
- Campaigns of more than 28 missions ([#987](https://github.com/OpenReliant/openreliant/issues/987))
- Outline fonts for the small fonts of the flight display
  ([#520](https://github.com/OpenReliant/openreliant/issues/520))
- Export of the game models with all their detail levels and parts
  ([#697](https://github.com/OpenReliant/openreliant/issues/697))
- The visual mission and script builder of the mission editor
  ([#1126](https://github.com/OpenReliant/openreliant/issues/1126))
- Starting a mission at a later part, with the state that its earlier parts set
  ([#577](https://github.com/OpenReliant/openreliant/issues/577))
