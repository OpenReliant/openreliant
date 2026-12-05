# Missions

How a mission's start finds the mission's file, reads it, binds it for play and makes its ships,
and what each frame does with it. The file's own layout is in [`.DTE` missions](../formats/dte.md);
what its script does at run time is in [the script VM](script-vm.md).
[`mission/bind.zig`](../../src/engine/game/mission/bind.zig) ports the reading and the binding.

## The file

`WinMain` names the file of the mission to play, `.\missions\mission<number>.dte` under the game's
directory, by the mission number (`mission_number`, `0x00562DC8`). Two missions have files of
their own for a case of their own (`0x004A9C42`, `0x004AA40A`):

| Mission | File | When |
|---|---|---|
| 25 | `mission251.dte` | Once its first part is won (`mission25_second_part`, `0x00587CDC`): the second part |
| 3 | `mission311.dte` | In a multiplayer game |

In OpenReliant, any mission whose rules give it a second part has one ([Rules by mission
number](#rules-by-mission-number)).

`mission_file_read` (`0x0045A300`) reads the file. A loose file at that path comes first, where
`file_exists` (`0x004AD6E0`, through `_access`) finds one: it is read as it is, up to `0xFA000`
bytes, the size of the buffer, so it must be stored expanded. Otherwise `hog_load` reads the member
of `resource.hog` of the file's name, `mission<number>.dte`, and expands it where RefPack packed it
([`.HOG` archives](../formats/hog.md)). With neither, the mission's start stops the game: "The
mission number is invalid".

OpenReliant's own mission 0, the sandbox, is a file of this kind, which `openreliant` carries and
plays where the game has no mission 0 ([Platform](../port/platform.md)).

A retail install carries two loose missions, `missions\mission18.dte` and `missions\mission25.dte`,
which stand in for their archive copies. A mission added to the `missions` folder under a mission's
name takes that mission's place the same way. OpenReliant finds the loose file whatever the case of
its names, as Windows does, on every system
([`files.zig`](../../src/engine/files.zig)).

**Improvement:** a mission file in a mod takes priority, even over the loose file, so a mod can
replace any mission ([Modding](../guide/modding.md),
[`bigfile/mods.zig`](../../src/engine/game/bigfile/mods.zig)).

## Binding

`mission_bind_sections` (`0x00451D90`) runs at the mission's start. It reads the file, then binds
the directory's 27 entries in turn (`mission_bind_section`, `0x00452A20`): each section's count and
its offset, made a pointer into the file, into the section's globals (`mission_ships` and the
rest). Each entry's byte 3 carries four flags, and any section that has one sets the matching
`mission_format_flags` (`0x00525F9A`, `0x00525FA4`, `0x005267C6`, `0x005294E8`). Nothing reads
them.

Then it sets each ship's run-time place and angles to those it is placed at
(`mission_ships_reset`, `0x00452010`), and makes the mission's tables (`mission_bind_tables`,
`0x00453050`):

1. The script's part tables (`mission_build_part_tables`, `0x00452F50`).
2. The waypoints (`mission_list_waypoints`, `0x00452100`): the ships of kind `0x3E5` in a flight
   group, a group at a time, in `waypoints` (`0x00525710`), a flight group and a ship each. It
   takes the first waypoint not yet listed, then every later one of its group, marking each
   listed at the ship's `+0x1B`, until none is left. A Patrol Route flies a group's waypoints from
   the entry its target names (`order_patrol_route_init`), which `SetPatrolRoute` makes the
   group's first (`waypoint_first`, `0x00458940`).
3. Each flight group's ships (`mission_list_group_ships`, `0x00452EC0`), in the order the mission
   lists them, into one list, `flight_group_ships` (`0x004EF2F8`): the group's count at `+0x09` and
   its first ship's place at `+0x0C`, or -1 for none.
4. The record each entry of the object table stands for (`mission_resolve_objects`, `0x00452DB0`),
   in `object_records` (`0x00538C90`): of the entry's kind, the first ship, flight group or squad
   whose object ID, taken as 16 bits, is the entry's (`mission_object_record`, `0x00452DF0`).
5. The trigger lists (`0x0045AE10`), for three of the conditions.

Last it starts the script's clock (`vm_clock_start`) and the script (`mission_script_start`). The
mission's start then sets the game's object count to the mission's ship count, so the objects and
the mission's ships share their numbers, and loads the model of each ship type the mission places.

A mission can carry a name for OpenReliant in section 21, which the game binds into a local variable
and never reads ([OpenReliant's mission name](../formats/dte.md#openreliants-mission-name)).

OpenReliant binds all 44 shipped missions. `openreliant missions` lists the missions a game's folder
holds and binds each ([Platform](../port/platform.md)). A section that runs past the file fails to
bind, where the game would read past its buffer.

The watches of the proximity conditions, which binding makes last (`0x0045AE10`), OpenReliant
makes as the mission starts, before its script, once the players' slots are known
([Script VM](script-vm.md#watches)).

## The records, as the script names them

A script names a ship, a flight group, a squad or a curve by the address of its record, which
functions beside the binding turn back into the record. **Unverified:** they lie with the binding,
between `loadout.cpp`'s code and `Executor.cpp`'s.

- `ship_index` (`0x004531C0`), `flight_group_index` (`0x00452060`) and `squad_index`
  (`0x00453070`) give the record's index among its section's: how many records from the
  section's first it lies, as a halfword. Zero, every bit set, which `push_null` pushes, and
  `0xFFFF` name none, which they give as `0xFFFF`. They take any other place for a record of
  theirs. `curve_index` (`0x004524E0`) counts a curve the same way, without testing for none.
- `record_object_id` (`0x00453200`) reads the object ID the record starts with.
- `record_kind` (`0x00453590`) tells a ship's, a flight group's or a squad's place by the section
  it lies in, taking the place just past a section's last record for one of its own, and gives
  `0xFFFF` for anything else.
- `ship_flight_group` (`0x00452AA0`) gives the record of the flight group a ship names, or 0 for a
  ship of none.
- `record_reference` (`0x004513A0`) makes the reference to a record (`dte.Reference`) from its
  address and its tag, `0xFFFF` for none and the top byte `0xFF`, which `for_each_ship` writes
  into each ship's object ([Script VM](script-vm.md)).

## The mission's start

Before each attempt at a mission, WinMain clears the game's variables that belong to the attempt
(`mission_reset_variables`, `0x00475620`, [The game's variables](script-vm.md#the-games-variables)).
Then the loading (`0x004AD0A0`) puts a stand-in in every object's slot
(`objects_reset`), loads the Turret Flak's shell and the debris, and readies the jumps
(`jump_init`, `0x00416490`, [Jumps](jump.md#what-a-jump-shows)). Then `mission_start`
(`0x004934F0`):

1. ends the 3D sounds, resets the clocks and the camera, and sets the rescue odds to the pilot always
   picked up
2. loads the cockpit of the loadout's ship (`player_loadouts`, `0x00588400`). In mission 25's first
   part, where the player's wing flies Kamovs, it loads the Kamov's, `kamg_frm.shp`, whatever the
   loadout's ship, with the Phoenix's wire frame on the gunnery display (`0x00493761`)
3. binds the mission, whose binding ends by starting the script's clock and the script
   (`mission_script_start`): the start part runs, and its commands make the mission's first ships,
   and then its curves' ships
4. keeps the ships' records where their objects are (`mission_ships_sync`), sets the script's clock
   back to 0 and the object count to the mission's ship count, so that the objects and the mission's
   ships share their numbers, and runs the frame's mission work once (`process_mission`)
5. puts slot 0 first in the player's wing, the player's ship in single player and the host's in a
   network game, and gives each of its ships its wing icon
6. makes the camera's marker (`0x00588390`), a marker at (0, 0, -8000) in the next slot, which the
   flyby and target views move about, and the Yamato's launch moves beside the player's bay
   ([Launches](launch.md#the-yamatos-launch)); the marker keeps that slot
   (`create.Objects.camera_marker`), so that nothing else moves in its place
7. loads the model of each ship type the mission places, and resets the frame's clock
8. last, copies the call sign into the pilot's profile and writes it (`0x00493F8E`,
   [The pilot's profile](../formats/profile.md)).

## The mission's ships

`CreateFlightGroup` (`0x00457C40`, command `0x03`) creates each ship of the flight group its
argument names, in the mission's order, with `mission_ship_create` (`0x00457CD0`), then lists the
wings. A ship's object takes the slot of the ship's index among the mission's ships:

- A nav point or a marker (kinds 999 and `0x3E3` to `0x3E5`) is an object of type 1000 at its
  place, turned by its record.
- Any other ship is an object of its kind, fitted by its loadout tier (`+0x3D`), at its place
  (`+0x1C`). From mission 14 on, a ship of a flight group in the player's wing flies the `t_` twin of
  its kind, the player's ship types from `0xF4` on, and in mission 25's first part a Kamov (`0x2D`)
  ([Rules by mission number](#rules-by-mission-number)).
  `create_object` makes a player's slot the loadout's ship, whatever the record's kind.
- It gets its first order: Player Control for the player's ship, whose view the camera takes (view
  0), Multiplayer Control for another player's, and Do Nothing for the rest. Then it is turned by
  its record (`object_orient_by_record`, `0x00452240`): its yaw about Y, then its pitch about X,
  then its roll about Z, in whole degrees.
- A ship whose `+0x2B` names a gate launches: a Launch order, which starts at once, through that
  gate of the first of the mission's ships whose kind is the ship's `+0x28` ([Launches](launch.md)).
  A mission makes the flight group of the ship its wing launches from first, so that the ship is
  there as the wing is made.
- A ship whose `+0x15` names a pilot gets it (`object_set_pilot`).

**Fix:** from mission 14 on, the game takes a ship of the player's wing whose kind is none of the
player's ships for the object in the slot its record's address gives, and reads the wing of a ship
in no flight group from past the groups. OpenReliant makes the first of its own kind, and takes the
second for a ship of no wing.

`PositionRelative` (`0x004584D0`, command `0x1D`) moves each ship its first argument names as far as
the ship or point the second names stands from its place (`+0x1C`): the ship's run-time place
(`+0x08`) moves by that much, and its object is put there (`object_place`, `0x004521E0`). The
missions keep a flight group with a ship that has moved this way, or the marker a shot of the
director's camera is taken from.

**Fix:** where the second argument names no ship, the game reads it from address zero. OpenReliant
moves nothing.

## The wings

`mission_wings_build` (`0x0045AC60`) lists each flight group whose `+0x08` names a wing, 0 the
player's and 1 and 2 two more, in that wing's list of six slots: `player_wing` (`0x00515D88`),
`0x00515D7C` and `0x00515D94`. Each of the group's ships, in the mission's order, takes the next
slot from the first and joins the wing (`GameObject.wing`). The slot after the last is set to -1.
The mission's start then puts slot 0 first in the player's wing.

**Fix:** the game lists a group of more ships than the wing holds past the list's end, and takes the
list of a wing past the third from past the lists. OpenReliant lists as many as fit, every ship
still joining the wing, and passes over the second. It keeps the player's wing's list alone, the
other two being read by nothing.

## Each frame

`mission_frame` runs `process_mission` (`0x0045A570`) in each frame that runs ticks, while the
mission plays on and its scene is not the landing's, before the orders: the script's threads run on
([Script VM](script-vm.md)), the ships' records take their objects' places, and once the script's
clock has ticked, the timers run, and the proximity conditions are checked (`0x0045AF60`).

`mission_ships_sync` (`0x0045A5F0`) copies each object's place into its ship's run-time place
(`+0x08`), and the heading of its nose into its run-time yaw and pitch (`+0x2C`, `+0x38`), in whole
degrees: the yaw about Y from 0 to 360, and the pitch about X, taken the other way round and folded
under 180 where the nose points within a right angle of the Z axis. A ship whose object is not made
yet takes the place of its slot's stand-in.

`mission_over` (`0x0052A414`), one of the script's variables, ends the mission: `mission_frame`
sets it once the camera has watched the player's end, and a script can set it itself.

## The escort point's marker

A ship's escort point (`+0x724`) is an object the script names for it to fly by
(`SetEscortPoint`). Where the player's ship has one, a marker stands on it: four rings about the
point's Z axis, 640 apart from -960 to 960, each drawn as lines along a square of side 1280 whose
corners are cut off 320 in from each corner, the middle 320 of each side left open. Between
the rings, at -640, 0 and 640, four chevrons a quarter turn apart, each a triangle of radius 100
standing 640 out from the axis, its point toward positive Z. `escort_marker_init` (`0x00468920`)
builds it as a mission runs, all red, untextured and added, and `escort_marker_free`
(`0x00468CE0`) frees it as the mission ends.

`escort_marker_frame` (`0x00468D00`), each frame after the missile lock, stands the marker where
the escort point is drawn, turned as it is. A clock (`escort_marker_clock`, `0x0054D100`) moves on
by the frame's ticks and comes round every 300. Each ring but the first, and each place of
chevrons, takes its red from it: full as a band passes, falling by 0.01 a tick either side of the
band's middle, to 0.25 at least. The band reaches the next ring or place of chevrons along the axis
50 ticks later, 320 farther on. The marker is drawn along the line from the camera no farther than
50000, and only in the views from the cockpit, 0 to 3.

OpenReliant builds the marker once for the run. Drawing keeps it, and starts its clock again as it
takes up each mission's start ([Cues](loop.md#game-frames-and-drawn-frames)).

**Improvement:** a script can put the marker at a point near an object rather than on the object
itself (`world.set_escort_point`), for example an approach point off a carrier. The point and the
marker's turn are given in the object's frame, so the marker follows the object as it moves and
turns. A mission's `SetEscortPoint` for the player's ship, or a new mission, puts the marker back
on the object itself. The point belongs to the object, so in a network game every pilot whose
escort point is that object sees the marker there: the host sends it with each pilot's escort point.

## Rules by mission number

The game singles some missions out by their numbers:

| Rule | Missions | Described in |
|---|---|---|
| The player's wing flies the `t_` twins of the player's ships | 14 on | [The mission's ships](#the-missions-ships) |
| The 45th fly as the 45th Flying Tigers in the radio's films and Moose's remarks | 14 on | [Face films](../formats/fm8.md#playing), [Remarks](radio.md#remarks) |
| A second part, `mission<number>1.dte`, flown once the first is won, with no landing between | 25 | [The file](#the-file), [Around a mission](movies.md#around-a-mission) |
| The player's wing flies Kamovs in the first part, and the Kamov's schematic is drawn mirrored | 25 | [The mission's ships](#the-missions-ships) |
| The ion cannons' lock lets a player's ship come much closer | 28 | [Ion cannons](ion-cannon.md) |
| The missile turrets wait 1000 ticks between launches rather than 2000 | 28 | [Guns](guns.md) |
| The Ripper lifts an object from below | 26 | [Orders](orders.md) |
| The advanced warp gates' tunnels are as wide as the prototype's | 8 | [Gates](gates.md) |
| The player's kills count toward the mission's tally | 1 to 27 | [Objects](objects.md) |
| `TerminateMission` ends the mission without counting the player's ship destroyed | 28 on | [Script VM](script-vm.md) |
| Once the Yamato is lost, no landing, and a total failure ends at Fort Bear | 25, 27 | [Around a mission](movies.md#around-a-mission) |
| The ITAC tells of the 705 Cobras' inquiry | 7 on | [The squadrons](itac.md#the-squadrons) |
| The ITAC lists the 51st Volunteers | 1 to 9 | [The squadrons](itac.md#the-squadrons) |

**Improvement:** OpenReliant asks each of these of the mission's settings
(`gameflow.CampaignMission.Rules`), which start with the original's and which mods can change
([Each mission of the campaign](../guide/scripting.md#each-mission-of-the-campaign)). A mission
outside the campaign's table, such as Instant Action's mission 29 or a training mission, keeps the
original's rules for its number. A second part's objectives come from the game's table, which has a
row for mission 25's second part alone.

Instant Action's mission 29, whose clock counts down, and the training missions 30 to 35
(`create.Objects.training`) aren't campaign missions, so their own rules stay by number. The
landing's carrier, the visits to the Yamato, the chapters' news and the wing's Alpha 5 and 6 are
settings of their own ([Around a mission](movies.md#around-a-mission)).

## In OpenReliant

`game.main.startMission` ([`main.zig`](../../src/engine/game/main.zig)) is the loading and
`mission_start`. `mission.Loaded` ([`mission.zig`](../../src/engine/game/mission.zig)) holds a
mission bound for play with its script, which `main.missionFrame` runs each frame, the script's
clock ticking once for each 100 of the game's ticks the pause does not hold. Each attempt starts
from the campaign's variables (`gameflow.Campaign`), or outside a campaign from a new campaign's
(`gameflow.restartPoint`). The commands are in
[`executor.zig`](../../src/engine/game/executor.zig). The player flies the ship the loadout chose
([Loadout](loadout.md#what-it-leaves-the-mission)), or the one `--ship` or the test keys choose, and
where none is chosen the player's record's kind stands.

`create.escort` ([`escort.zig`](../../src/engine/game/create/escort.zig)) is the escort point's
marker.

The orders reach the mission's records through the world (`gameobj.World.mission`), for an order
aimed at a flight group or a squad ([Orders](orders.md#targets-that-name-several-ships)).

The bound mission (`bind.Mission`) finds the records as the script names them, each place being
where its record lies in the mission image, and reads the image where the script points, a read past
it ending the script's thread ([Script VM](script-vm.md#in-openreliant)). **Fix:**
`record_object_id` and `curve_index` give none for a place that names none, where the game reads at
the place or counts from it, and `record_object_id` none for a place past the image, where the game
reads wherever the place points. A flight group's ships stop at the end of the groups' list, where
the game reads past it. A part's or a trigger's block in a section the mission leaves unused is
none, where the game takes the code from wherever the section's offset, `0xFFFF`, falls.

Not ported: the rest of the loading and of `mission_start`: the renderer's and the textures'
setting up, which OpenReliant's renderer does its own way ([Renderer](../port/renderer.md)), the
chat line, and a multiplayer game. The pilots the start gives the player's wing are in
[Objects](objects.md#the-wings-pilots).
