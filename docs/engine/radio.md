# The radio

The radio queues the lines the pilots say and plays them with their faces in the display's window
0, whose films `C:\lancer\game\hudmovie.cpp` plays ([face films](../formats/fm8.md)). OpenReliant
ports both ([`game/radio.zig`](../../src/engine/game/radio.zig),
[`game/hudmovie.zig`](../../src/engine/game/hudmovie.zig)), and the window's drawing
([`game/hud/radio.zig`](../../src/engine/game/hud/radio.zig)).

**Unknown:** the radio's source file, which has no path. Its code, from `0x00453A70` to
`0x00456F00`, lies between `videoreports.cpp`'s and `Executor.cpp`'s, after the director's camera
and the missions' binding.

## Lines

`radio_say` (`0x004562D0`) takes a film, a speech file ([Speech files](../formats/speech.md)), a
mode, the string that names the speaker, the film's flags, whose line it is (`comms_object`,
`0x0057BDF4`: a ship's slot, a pilot of the pilots' table from `0xFFFF` on, or -1 for nobody) and
how long it keeps, outside a multiplayer mission:

- Mode 0, at once: window 0 opens held unless it is open, with its full time and without the
  display's sound, from however far it had closed. The line playing stops. The window keeps the
  speaker's name (`radio_name`, `0x0057BC4C`), whose the line is and their side (`radio_side`,
  `0x0056993C`: the ship's, the pilot's face's, or friendly for nobody). The speech is read from
  `msspeech.hog` (`radio_speech`, `0x005883CC`) and the film plays (`hudmovie_play`).
- Mode 1, queued. Mode 2, queued unless a line plays or waits (`radio_busy`, `0x004561A0`).

The queue holds five lines (`radio_queue`, `0x005295A0`, `0x74` bytes each: the film's flags, the
speaker's name, the film's path in 50 bytes, the speech file's name in 52, whose it is, and the
tick it expires at, or -1), counted at `0x00529594`, written at `0x00529870` and read at
`0x00529CBE`. `radio_frame` (`0x00456510`), each frame after the controls, while lines wait, window
0 is shut or closing and no speech plays, takes the next and says it unless its time has passed:
the window opens held and names the speaker, and, unless the line is nobody's, the speech is read
and the film plays. A line that is nobody's leaves the window open with nothing in it, which then
closes. The game also leaves out a line of object `0x3E9`, which no slot reaches. A sixth line
queued is dropped.

**Fix:** active lines, queued lines and delayed ship reports keep the speaker's `ObjectRef`.
Removing the ship clears its HUD and radar marker, even if its slot is immediately reused. A line
already active or queued keeps its captured name, face, speech and timing, so mission waits still
end at the same time. A queued line uses the speaker's current side while it exists and its
captured side after removal. A delayed report from a removed ship is dropped instead of borrowing
the replacement's pilot. Pilot faces and bridge speaker codes keep their existing meaning.

**Improvement:** the game times the radio by what is heard and drawn. A line lasts as long as its
sound plays (`speech_playing`), so without sound it ends at once, and the window's wait and its
closes run as `hud_draw` draws it. OpenReliant runs the whole radio in the game frame, once a tick
(`radio.Radio.step`): the film's timer, the queue, the reports, the wait for the window, and the
closes below. A line lasts its speech file's length in the game's ticks, heard or not, and the sound
plays alongside. The radio itself keeps track of whether it holds window 0 open, from the moment it
says a line until the line's film has stopped, and the display's window follows it. So the lines, and the
script's waits for them (`WaitForMovie`, `WaitForSpeech`), take the same time with sound or without,
at any frame rate, and where nothing is drawn or heard: a world with no sound at all, as on a
server, still has its radio on air (`radio.onAir`), and only leaves the lines unplayed. A mission that opens window 0 itself (`OpenInstrument`)
doesn't hold the queue, which no shipped mission does.

The pilots' table (`pilot_faces`, `0x005048D8`, 24 bytes each) holds a face for each of the 194
pilots of `pilot_stats`, which `object_set_pilot` points an object at as its pilot record: the
string that names the pilot, a halfword (**Unknown:** `0x53` in every record), the side, the voice
the pilot speaks in flying a hostile ship ([Remarks](#remarks)), and a film for each of four head
movements: talking, laughing, the 45th's own pilot (the same film for every pilot), and dying. `radio_say_pilot`
(`0x00456250`) says a line for a pilot of the table, as `0xFFFF` and its number. `radio_say_ship`
(`0x004561C0`) for a ship, with its pilot's face, unless the ship is a stand-in, exploding, or
without a pilot record. Each names the film `pilots\<film>.fm8` for the head movement the line
asks for. OpenReliant generates the table from the payload (`make face-tables`). **Fix:** for a
head past the four or a pilot past the table, which the game reads beside them, OpenReliant plays
the dead channel's film, with no name.

**Improvement:** OpenReliant loads the table from the records (`pilots.Faces`), where mods' scripts
can change each face's name and films (`records.faces`, [The records](../guide/scripting.md#the-records)).
The pilots mods add follow the game's 194.

`radio_reset` (`0x004560F0`), as `hud_init` readies a mission, empties the queue and names nobody.
It also clears the remarks' state and the script's switches over them. **Fix:** the game leaves a
film playing into the next mission, whose first line then starts before its window has opened.
OpenReliant stops it. The line playing has already stopped as the mission before ended
([Speech](sound.md#speech)).

## The window

`hudmovie_play` (`0x0048D120`) plays a film and decides when the line starts. With a film playing
already, the line starts at once unless the flags say not (bit 3). Otherwise the line waits for the
window (`hudmovie_waiting`, `0x0057C298`): `hud_draw` counts the frame's ticks
(`hudmovie_waited`, `0x0057C3AC`), which OpenReliant counts in the game frame, and starts the line
once they pass 91, 92 ticks after it was said,
as the window has been open for a third of a second. The film's timer holds it at its first frame
meanwhile. Its flags:

| Bit | Meaning |
| --- | --- |
| 0 | the film loops |
| 1 | the film holds for the line: at its end, while the line goes on, the dead channel's film (`pilots\static.fm8`) loops in its place, and once it is over the window closes and the film stops |
| 2 | the film is drawn in its own palette, as every film the game plays is. **Unknown:** the palette the window would draw one without it in (`0x0057BF5C`) |
| 3 | the film starts no line: the dead channel's |

The script's `CommsFromShip` and `CommsFromPilot`, and the radio's own reports, play with 5, the
film looping while the line plays. The `Once` forms with 6, once and then the dead channel's film.
The dead channel's film plays with 13 (`0xD`).

The film's timer (`hudmovie_timer`, `0x0048D460`) turns 15 times a second and decodes the film's
next chunk at each turn, which the window then draws. OpenReliant's game frame turns the timer
(`hudmovie.Movie`), and drawing decodes the film itself as far as the timer has come, as it draws
the display (`hudmovie.Picture`). After the film is played or loops, drawing decodes it from its
first chunk again, which is a key frame in every film, so the frame drawn is the one the game
decodes.

`hud_window_draw`'s case for window 0 (`0x00488035`), from the window's place `(x, y)`:

- In the view ahead while the window closes, the last of its shapes, the emblem.
- A film that has stopped closes the window (and clears `0x00569974`, which nothing reads).
- Once the line has started, a line that is over closes the window and stops the film. OpenReliant
  runs these two closes in the game frame, while the radio holds the window. While it
  plays, in the view ahead, the speaker's name at `(x + 1, y + 2)` and the film at
  `(x + 13, y + 19)`, each row moved right by a random share of `10 * hit_shake` pixels, drawn
  every pixel, the see-through colour among them. **Improvement:** OpenReliant draws every film at
  120 by 100, the size of the game's own, so that a mod's sharper film shows more detail in the
  same place, and draws the film before the name, which shows the same where the game puts them,
  so that a name a mod's display moves onto the face stays on top.
- While the line waits, in the view ahead, shape `0x131` and on for a friendly speaker, `0x148` and
  on for any other, a shape each 4 ticks of the wait: 23 of them, noise that settles on the emblem
  of the speaker's side.

The window closes with the display's sound. `hud_comms_marker` and the radar mark the ship whose
line it is while the window is open or opening ([The target](hud.md#the-target),
[The radar](hud.md#the-radar)).

**Fix:** the game stops with a fatal error when `pilots.hog` lacks a film, and it lacks six films
that the pilots' faces name (`BLKACE`, `C_Scientist` and its death, `Saladin_Cap_D`, `Varygag_Capt`
and its death). OpenReliant plays the dead channel's film in its place, and logs it when that film
is missing too. When `pilots.hog` itself can't be opened, which is fatal too, OpenReliant plays the
lines without the window's films.

## The script's commands

- `PlaySpeech` (`0x06`) plays a speech file at once, without the window or a film, ending the line
  playing. The game reads it into a buffer of its own (`0x005883D0`), which leaves a line waiting
  for the window its own.
- `WaitForSpeech` (`0x07`) waits while a line plays. `WaitForMovie` (`0x09`) while a film plays
  (`hudmovie_playing`, `0x0057C3A8`). The missions wait for the film before each line they say.
- `PlayCommsMovie` (`0x08`) plays the film `pilots\<film>` with a speech file, at once, looping,
  under the string its third argument numbers, the line nobody's. It also sets `0x005373EA`, which
  nothing reads. **Fix:** a film or speech name too long for the game's 52-byte buffers, which the
  game writes past, plays nothing, and the log says so once a mission.

The game sets the volumes again as a line first plays in a mission (`0x005297E8`), alike either
way.

## Reports

A report waits its time before it goes to the queue (`0x00529D48`, five of them, `0x7C` bytes
each):

| Offset | Field |
|---|---|
| `+0x00` | In use |
| `+0x04` | Whose it is, as a line's |
| `+0x08` | **Unknown.** Whom it concerns: PERMISSION TO LAND and the wingmen's replies put the player's ship there, and nothing reads it |
| `+0x0C` | **Unknown.** Its kind: only kind 1 is said |
| `+0x10` | The string that names a pilot of the pilots' table who says it; a ship's report is named by its pilot's face |
| `+0x14` | The game tick past which it is said |
| `+0x18` | The film's path, 50 bytes |
| `+0x4A` | The speech file's name, 50 bytes |

`0x004560D0` finds the first free one, or -1, which stops whatever would queue one. `0x00456050`,
each frame after `radio_frame`, lets each whose tick has passed go, and queues it (`radio_say`,
mode 1, flags 5, no expiry) where it is of kind 1 and neither nobody's, object `0x3E9`'s, nor an
exploding ship's. A ship's is named by its pilot's record, a pilot's by the report. `radio_reset`
empties them.

`0x004566C0` plays the pilot's own line at once through the speech sample, without the window,
ending the line playing, unless the mission is a multiplayer one: `0x004536D0` names it `mp` and the
line for a male pilot, `fp` for a female one (`0x00562F16`, which the [pilot roster](front-end.md#the-pilot-roster) sets).

PERMISSION TO LAND ([Landing](orders.md#landing)) has the pilot ask, `hud_012`, and queues the
answer 300 ticks on:

- In a training mission, the flight instructor's, pilot `0x52` named by string `0x100`:
  `pilots\VirtFlt_Ins.fm8` and `trnglnd_001.ut`.
- In any other, the bridge's: pilot `0x54` named by string `0x44` where the carrier is a Yamato,
  pilot `0x3C` otherwise. `0x00453620` makes its line, `yam` and the Yamato's bridge officer's film
  `pilots\Yam_Brdge_Off.fm8` where the carrier is a Yamato or explodes, `rel` and
  `pilots\Rel_Brdge_Off.fm8` otherwise, ending in a suffix `0x00453A50` picks at random by `rand`:
  clearing the ship, from `_lnd_001` to `_lnd_009` for a mission the script rates a success or
  better (`mission_success`), from `_lnd_010` to `_lnd_016` for a partial failure or success, and
  from `_lnd_017` to `_lnd_024` for any other. Refusing it, from `_lnd_den_01` to `_lnd_den_04`.
  It also writes "DEBUG: Mission is flagged as a" and the rating's name into a line nothing shows.

**Improvement:** outside training, OpenReliant asks only where the player's carrier offers a
landing, and asks nothing otherwise ([Landing](orders.md#landing)). A ship type can't name a bridge
officer of its own yet, so any carrier other than a Yamato answers with the Reliant's officer, a
mod's carrier too ([#1340](https://github.com/OpenReliant/openreliant/issues/1340)).

## The wingmen's commands

ATTACK MY TARGET (`0x00454C20`), BACK OFF (`0x00454FA0`) and HELP ME (`0x00455330`) go to the
wingman `0x00529596` names: -1, as the keys give them ([Controls](controls.md)), for one the game
picks. A slot, as the radio's menu names one, or -2 and -3, which send the command to another
pilot of a network game, or to all of them ([In a network game](#in-a-network-game)). The pilot asks first, `hud_001`, `hud_002` and `hud_003`.

ATTACK MY TARGET and BACK OFF are about the player's target (`player_control_entry`), and do
nothing without one. HELP ME is about its attackers: the hostile ships that can be aimed at whose
current order is Fight aimed at the player's ship, or with none, the player's target where it is a
hostile ship that can be aimed at. Without either it does nothing.

How a wingman stands to a command:

| Command | Busy | Done already | Free |
|---|---|---|---|
| ATTACK MY TARGET (`0x00454B80`) | not to be disturbed, or its current order has a priority | its current order aimed at the player's target | otherwise |
| BACK OFF (`0x00454F40`) | not to be disturbed | its current order not Fight aimed at the player's target, or none | its current order Fight aimed at the player's target |
| HELP ME (`0x00455280`) | not to be disturbed, or its current order has a priority | its current order Fight aimed at an attacker | otherwise |

The game picks from the ships of the player's wing but the player, not exploding and free: for
BACK OFF one at random (`rand` over their number). For the others one the likelier the farther it
is from the player's ship, a `rand` over 32767 times the sum of their distances falling among the
running sums. A wingman free, or the one picked, takes the command: it fights the player's target
(Fight, order 105). It pops its current order and leaves the player's target be for 3000 game
ticks, which Find New Target then passes over (`+0x6AC`, `+0x6B0`), or it fights one of the
attackers at random. Before it, the game draws a number it does nothing with for a pilot whose
third value (`pilot_stats`, `+0x20`) is 0, 1 or 2. A wingman named that is busy only answers so.
One that has it in hand only answers, BACK OFF's leaving the target be all the same.

The answer is a report, from the wingman to the player, 300 ticks on, its line in the pilot's voice
(`ship_line`) and the film of its face talking. Bandit, Diceman, Viper, Enriquez and Hawkeye have a
fuller set of replies (`0x004539A0`, by the table at `0x004539D0`):

| Command | Busy | Done | Busy, fuller set | Done, fuller set |
|---|---|---|---|---|
| ATTACK MY TARGET | `_amt_001` to `_amt_004` | `_amt_005` to `_amt_008` | `_amt_005` to `_amt_008` | `_amt_009` to `_amt_013` |
| BACK OFF | `_bkoff_001` to `_bkoff_004` | `_bkoff_005` to `_bkoff_009` | `_bkoff_001` to `_bkoff_006` | `_bkoff_007` to `_bkoff_015` |
| HELP ME | `_hlpme_001` to `_hlpme_004` | `_hlpme_005` to `_hlpme_008` | `_hlpme_001` to `_hlpme_006` | `_hlpme_007` to `_hlpme_014` |

**Fix:** the game copies the reply of a pilot with no voice from nowhere, and stops. OpenReliant
leaves it out.

In a network game the original also sends a command to the other players. OpenReliant's host runs the wingmen for every pilot.

## The menu

The display's window 11, which COMMS WINDOW opens held ([Controls](controls.md)), and the script's
`OpenInstrument` too, shows the radio's menu (`comms_menu_run`, `0x00455D40`): a page of numbered
items. Opening the window starts the menu at its top page and runs it at once. While the window is
open, `hud_target_keys` runs it each frame before its own keys. A run makes the page's items, ten
at most (`0x00529540`, `0x00529CBC` of them), or does what the page is for and closes the window,
held no more, still showing the page before. A page left with no items goes back to the top, which
a page of none makes at once. Window 14 shows the same menu, further into its frame and in every
view, though nothing in the shipped game opens it ([The windows](hud.md#the-windows)). Then the number keys choose an item, 1 the first and 0 the tenth,
each press once (`key_pressed`), with the display's sound 0: the item's page comes next, about whom
the item names (`wingman_addressed`, `0x00529596`). While the window is open, the keys 1 to 8 do
nothing else. Each page also names a title (`0x00529FB4`), which nothing draws.

| Page | Its items, or what it does |
|---|---|
| -1, COMMS (`0x00453B90`) | Target, to page 0 about the player's target, where it is a hostile ship that can be aimed at, and a fighter, a capital ship or one between by its type's class; Alpha Wing, to page 1, where a ship of the player's wing but the player's is not exploding; Base, to page 2, but in the maps of the multiplayer game's scenarios (`0x004B2D30`: missions 81 to 85 and 87) |
| 0 and 4, a ship (`0x00454370`) | Nothing for a ship exploding. For a hostile ship, the five taunts, pages 6 to 10. For a ship of the player's wing, the three commands, pages 11 to 13, where the player's target is a hostile ship that can be aimed at, and What's your status?, page 14; then, for it and any other friend, Come on... get your act together and Nice work. I owe you one, pages 15 and 16. No item leads to page 4 |
| 1, Alpha Pilots (`0x00453C80`) | Each ship of the player's wing but the player's, not exploding, by its pilot's name and the call sign of its place in the wing, Alpha 1 to Alpha 5 and Alpha Leader (`0x004EF7DC`), to page 0; then, for more than one, Alpha Wing, to page 5 for a wingman the game picks |
| 2, Base (`0x00453D50`) | Permission to land, page 18, and Request backup, page 19 |
| 3, Open channels (`0x00453DA0`) | Open all channels and Close all channels, pages 20 and 21. No item leads to page 3 |
| 5, Alpha Wing (`0x00454570`) | The three commands, pages 11 to 13 |
| 6 to 10 | A taunt (`0x00454870`) |
| 11 to 13 | The command ([The wingmen's commands](#the-wingmens-commands)) |
| 14 | What's your status? (`0x00455720`) |
| 15 and 16 | Come on... get your act together (`0x00455B00`), and Nice work. I owe you one (`0x00455C20`) |
| 17 | Nothing. No item leads to it |
| 18 | PERMISSION TO LAND ([Reports](#reports)) |
| 19 | REQUEST BACKUP (`0x004558D0`) |
| 20 and 21 | Kills credited and remarked on, and no longer (`kill_credit_on`, `0x00529C6C`, which a mission's start sets) |
| 22, Multiplayer (`comms_menu_multiplayer`, `0x004545D0`) | Each other pilot by name, then All players (`0x16E`), to page 23. The top page leads here in a network game (`0x16D`) |
| 23, a pilot (`0x00454640`) | For All players: Attack my target, Back off and Help me out to all of them (-3), and Type message (`0x176`), to page 25. For one pilot: the three requests, where that pilot's ship is of the player's wing and the player's target is a hostile ship that can be aimed at; then the scolding and the praise (-2), and Type message, to page 24 |
| 24 and 25 | A chat line to the pilot, or to all of them (`chat_line_open`, `0x004547A0`) |
| 26 | Another pilot's request: Accept (`0x174`) and Deny (`0x175`), to pages 27 and 28 |
| 27 and 28 | The answer to the request, which `mp_frame_update` (`0x00477670`) acts on |

`0x00453A70` draws the menu from 2, 2 of the window's place in the view ahead: COMMS in the
display's font, then from 24 below each item, 12 below the one before, in `newfont.fnt`: its
number and a full stop, and 13 across what it says.

A taunt: the pilot says `hud_007` to `hud_011`. Unless the ship is not to be disturbed, is not a
fighter by its type's class, or its current order has a priority or aims at the player's ship
already, it turns on the player's ship (Fight) and answers 300 ticks on, in its pilot's voice,
`_res_001` to `_res_024`. Six aces answer in lines of their own, by the pilot's number: Black Sun
(10, `hs_res_001` to `hs_res_007`), Ivan Petrov (15, `ip_res_001` to `ip_res_014`), Nicolai Petrov
(16, `np_res_001` to `np_res_010`), Colonel McGann (50, `cm_res_001` to `cm_res_010`), the
Saracens' leader (131, `al_res_001` to `al_res_011`) and the Golden Warriors' (133, `rd_res_001` to
`rd_res_006`). Before it turns, the game draws a number it does nothing with for a pilot whose
third value is 0 or 1.

What's your status?: the pilot says `hud_004`, and a wingman whose pilot has a face and a second
value (`pilot_stats`, `+0x1E`) above 0 answers 250 ticks on, by how whole its armour is: its four
quadrants together over six times its type's armour class, the fraction dropped, less 1, held from
0 to 2.

| Armour | Answer | Fuller set |
|---|---|---|
| 0 | `_status_001` to `_status_004` | `_status_001` to `_status_007` |
| 1 | `_status_005` to `_status_008` | `_status_008` to `_status_015` |
| 2 | `_status_009` to `_status_011` | `_status_019` to `_status_024` |

The scolding and the praise: the pilot says `hud_005` or `hud_006`, and the ship answers 300 ticks
on, `_cmon_001` to `_cmon_004` or, in the fuller set, to `_cmon_012`. `_iou_001` to `_iou_004` or,
in the fuller set, to `_iou_008`.

REQUEST BACKUP: the pilot says `hud_013`. Where the script has set `backup_available` (variable 3,
[The game's variables](script-vm.md#the-games-variables)) and the request has not brought backup
yet this mission (`0x00529CB0`, which a mission's start clears), the player's ship has its
PlayerWantsBackup, on which the script sends the backup, and the bridge of the carrier the ship
launched from answers 300 ticks on that it comes, `_reqbk_001` to `_reqbk_007`. Otherwise it
refuses, `_reqbk_008` to `_reqbk_014`. The officer and the lines are PERMISSION TO LAND's.

**Fix:** where the top page itself has no items, the game makes it again and again, and hangs.
OpenReliant leaves the menu empty. The game reads the name of a wingman with no pilot through a null
pointer. OpenReliant names it by its call sign alone. It reads the armour class of a ship with no
type's stats through a null pointer for What's your status?, and the carrier for REQUEST BACKUP
where the ship launched from none. OpenReliant makes no report.

### In a network game

A network game has every page of single player, and the top page leads to Multiplayer too. Each
pilot's machine lists the pages for its own ship. The pilot says the pilot's own line there, as
`pilot_says` (`0x004566C0`) does, and an arena says none. What the item does, the host does for
the pilot's ship, in place of the pilot's machine: a taunt turns the ship on that pilot, and a
wingmen's command takes that pilot's target and picks from the wingmen no pilot flies. The host
first checks that the pilot's own pages list the item. The ships' answers reach every pilot of
the crew, as the mission's other radio lines do. Permission to land is the mission lead's, and
asks the host to land the crew (`landing`, [Network messages](network.md#the-messages)).

**Improvement:** each of the original's machines did what its own pilot chose, so only that pilot
heard the wingman answer. OpenReliant's host does it, and the whole crew hears the answer.

**Fix:** the game offers the wingmen's commands and What's your status? for another pilot's ship
too, and turns a ship another pilot flies on a pilot who taunts it, orders its pilot doesn't fly.
OpenReliant offers them for the wingmen alone, and leaves a pilot's ship alone.

A request to the other pilots says the pilot's line, `hud_001` to `hud_003`, and goes to them
with the pilot's target (`net_send_attack_my_target`, `0x004BA040`, and the two after it). The
receiver says the same line in its own voice and opens the window at page 26. On Accept, Attack my
target sets the receiver's target to the asking pilot's (`player_target_set`), Back off steps it to
the next hostile target (`player_target_cycle`), and Help me out sets it to the asking pilot's
ship. The scolding and the praise to a pilot are the pilot's line alone (`0x004983A0`, which does
nothing).

**Fix:** the game addresses the requests to one pilot to that pilot's ship, as orders to a
wingman, so they never reach the pilot. Its code that sends them to the pilot
(`comms_menu_pilot`, `0x00529FBC`) is left unused. OpenReliant sends them to the pilot. Help me
out carries no target, and the game sets the receiver's target to the one the request before it
named, or object 0. OpenReliant sets it to the asking pilot's ship.

Type message opens a chat line. `chat_line_open` (`0x004547A0`) clears pending characters.
`chat_line_frame` (`0x004547C0`) sends it on Enter and closes COMMS. SEND COMMS MESSAGE opens a
draft addressed to all pilots, in flight (`0x00492935`) and in the pause menu (`0x004920A9`).
OpenReliant also lets Escape cancel the flight draft. The host passes a line to one pilot on to
that pilot, and back to the sender. The original sends it through `net_send_chat`
(`0x004B9F60`).

## Remarks

The game has the pilots speak by themselves on the radio. Moose makes the squadron's remarks: pilot
2 of the pilots' table, the 45th Tigers' Moose, after mission 13, and pilot 4, the 45th Volunteers',
through it ([Rules by mission number](missions.md#rules-by-mission-number)). `0x00453A50` picks a line of a table at random by `rand`. Unless it says otherwise
below, each is said talking, the film looping (flags 5), queued (mode 1) and kept for good. Mode 2
queues it only while the radio is free.

A ship's pilot speaks in its voice. `ship_line` (`0x00453710`) names the line into `0x00529CC0`:
for a friendly ship, the pilot's number up to `0xB9` indexes a byte table (`0x004538E0`) whose
cases start the line with one of 22 voices, `ban`, `dic`, `fre`, `vip`, `enq`, `sil`, `tak`, `jor`,
`vix`, `cut`, `cla`, `ski`, `jui`, `fac`, `haw`, `arr`, `ner`, `rhi`, `sta`, `fla`, `wor` and
`ego`, or with none. For a hostile ship, the face's halfword at `+0x06` does, 5 `rus`, 6 `chn` and
7 `arb`, any other none. Every pilot of the table is `rus` but a few, of 4 or 0. A pilot with no
voice has no line, which `radio_say` then leaves out. **Fix:** for a ship of any other side the
game leaves the name as it was, the line it made last. OpenReliant has no line.

`DisableGenericComms` leaves the remarks unsaid (`0x00529538`), but for the reminders to jump, the
flight instructor's reminder to land and the ejection's words, and `DisableTaunts` the taunts
(`0x00529CB4`) ([Script VM](script-vm.md)).

`radio_remarks_frame` (`0x00456B90`), each frame after the reports, runs four:

- `radio_landing_reminder` (`0x00456710`): unless the player's ship is landing, while the script's
  `landing_cleared` is set and the mission goes on, the reminder runs (`0x00529878`). Otherwise it
  is over. As it begins, in a training mission, the flight instructor, pilot `0x52`, says
  `trnprm_001` once. In any other, 4500 ticks of `frame_start` on and every 4500 after
  (`0x00529D40`), Moose says one of `moolnd_001` to `moolnd_003`.
- `radio_jump_reminder` (`0x00456860`): while the mission has a jump or a warp ready (`jump_ready`,
  `warp_ready`) and goes on, the reminder runs (`0x00529874`). As it begins, the flight instructor
  says `trnjmp_001` in training. Moose otherwise says one of `jmp_001` to `jmp_004` for a jump, or
  of `wrp_001` to `wrp_004` for a warp alone. Outside training Moose then calls the pilot to jump
  every 2000 game ticks (`0x00529D44`), four times (`0x00529598`), from `moo_w1001` to `moo_w1004`
  the first time to `moo_w4001` to `moo_w4004` the fourth. 300 ticks after the fourth, the player's
  ship jumps (`player_jump`).
- `radio_missile_warning` (`0x00456A80`): Moose warns a pilot whose ship is in action and has an
  incoming homing missile. The radio must be idle, and more than 1000 ticks must have passed since
  the last warning (`0x005297E4`). The line is one of `plck_001` to `plck_008` and expires after
  500 ticks.
- `radio_rescue` (`0x00456B10`): 1000 ticks of `frame_start` after a wingman's pilot ejects
  (`0x00529880`), unless the pilot's pod is exploding, the pilot of the ship in the last place of
  the player's wing (`0x00515D92`) says `res_001` to `res_003` in its voice, mode 2. **Fix:** the
  game reads before its objects where the wing has no ship there. OpenReliant says nothing.

The others answer what happens:

| Remark | When | Words |
|---|---|---|
| `radio_kill_remark` (`0x00456BB0`) | The player's kill is credited (`explode_kill_credit`, and a hull lost from a Kurgan, an Antanov or a Gurevich) | A pilot's pod: Moose, `enmejt_001` to `enmejt_003`, mode 2. Anything else, at most once in 600 game ticks (`0x00529CB8`), then only while the radio is free: a fighter's pilot says `dth_001` to `dth_006` in its voice, dying, once (flags 6), kept 200 ticks, and Moose `plyrkl_001` to `plyrkl_009`, kept 500; a torpedo has Moose say `trpkl_001` to `trpkl_006`, mode 2, kept 500 |
| `radio_ship_lost` (`0x00456CF0`) | A ship of the player's wing is lost, but a pilot's ([Players](players.md#the-players-rules-for-every-pilot)), while the radio is free | Its pilot, `dth_001` in its voice, dying, once, mode 2; then Moose, `npcdth_001` to `npcdth_004` |
| `radio_wingman_ejected` (`0x00456D80`) | The pilot of a ship of the player's wing ejects, but a pilot's (`order_eject_init`) | The pilot, `ejt_001` in its voice, mode 2; the rescue waits its time |
| `radio_enemy_taunt` (`0x00456DD0`) | A shot, missile or Screamer hits the player's ship (`object_damage`, `object_armor_damage`) | A hostile ship that does not list components says `tnt_001` to `tnt_013` in its own voice if the radio is idle. The next taunt requires more than 2000 ticks (`taunt_next`, `0x005297EC`). Both mission flags can suppress the line |
| `radio_launch_line` (`0x00456E50`) | The player's launch goes (`order_launch`) | The flight instructor in training, `trnlch_001`; otherwise the Reliant's bridge officer, pilot `0x3C`, `relbdg_001` to `relbdg_006`, or the Yamato's, `0x54`, `yambdg_001` to `yambdg_005`, mode 2; from anything else none |

`explode_kill_credit` clears the ship's exploding flag while it runs, so that the dying pilot can
speak (`radio_say_ship` passes over an exploding ship), and puts back the flags it found.

In hosted co-op, the host keeps the taunt cooldown for each pilot and runs the `radio_say` hook
before sending the line. The client checks the ship binding and applies the line to its own radio.
An idle-only line is dropped if that radio is busy. The original skips ship radio in competitive
arenas at `0x004561C0`, so arenas keep taunts quiet.

Missile warnings also use each pilot's binding and cooldown in co-op. The host checks the homing
flags in the radio phase, before missiles advance, and applies `DisableGenericComms` and the
`radio_say` hook. The receiving radio keeps the deadline from the host's frame tick. Arenas follow
the original's suppression of pilot radio at `0x00456250`.

In co-op, kill remarks go to the pilot who owned the last damage source. The host keeps the
cooldown and runs `radio_say` for each line. The receiving radio checks whether it is idle before
queuing a fighter's last words and Moose's follow-up together. Each line keeps its own deadline.
Ship destruction respects the recipient's channel setting. Component hull loss follows its
separate campaign rule. The original skips kill remarks in competitive arenas at `0x004085BA`.

The ejection has Moose's words too ([The ejection](ejection.md)): `ejt_001` to `ejt_008` calling
the pilot to eject, `ejt_015` or `ejt_016` as the pilot calls from the pod, and `nanpkup`,
`antpkup` or `ejtkll` on the pilot's fate, each queued.

Training is the training missions, 30 to 35, and whatever the Reliant's simulator's training runs
(`simulator_mode` 1, `0x00524FE4`), as every check of the game reads it: there the flight
instructor speaks in the reminders and the launch's words, and answers PERMISSION TO LAND
([The simulator pod](simulator-pod.md#the-missions)).

## Speech

A line plays through the speech sample ([Sound](sound.md#speech)), its peaks rounded off and in
the cockpit's cabin unless `--original`.

**Improvement:** a mod's recording of a line, named after the line and in any of the formats that
[Lines](../guide/modding.md#lines) lists, replaces it and plays as recorded: at its own rate and in
its own channels, with the same reverb, and matched to the same loudness. The radio looks for a
recording before it reads a line in the game's codec (`recordings.Source.read`), and FFmpeg decodes
a recording that isn't a WAV file, as it decodes the crew's lines.

Without a speech sample, as with `--no-sound`, a line still lasts as long as it would play, so its
face shows and a mission's script that waits for it waits as long ([Speech](sound.md#speech)).

**Improvement:** the radio keeps what the mods' text files say is said in the line playing
(`Radio.spoken`), found by the line's name as the game looks its file up, and the display writes
it ([The subtitle](hud.md#the-subtitle)). Every radio finds the text in one table
(`text_files.subtitles`), so a pilot of a multiplayer game sees it too.
