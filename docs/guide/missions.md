# Writing missions

A mission is a `.DTE` file. A mod can add a mission or replace a mission of the game
([Missions](modding.md#missions)). With OpenReliant, you can write a mission as text, called mission
source. `sltool dte build` changes this text into a mission file. The file plays in OpenReliant and in the
original.

This guide writes a first mission step by step. It builds the mission, plays it, and steps through its script
with the debugger while it plays. Then it changes a mission of the game, and explains the contents of
a mission. The
[reference](mission-reference.md) lists all declarations, commands and conditions.
[Mission source](../formats/mission-source.md) gives the exact rules of the text.

## What you need

- `openreliant` and `sltool`, which come together in each release, and the game, installed as the
  [installation guide](installation.md) tells you. Run the commands below in a terminal, in the
  folder that contains `openreliant` and `sltool`. The game is in its `StarLancer` folder.
- A text editor. With luau-lsp, editors such as VS Code complete and describe the names of mission
  source while you type ([Editors](#editors)).
  [OpenReliant Editor](https://github.com/OpenReliant/openreliant-editor), an early preview of the
  mission editor, also does this. It also builds, plays and debugs the mission.

Mission source uses a small part of Luau, the language of mod scripts. But nothing in it runs as a
program: `sltool` reads it and builds the mission from it. Some rules of the
text:

- A line that starts with `--` is a comment. `sltool` skips it.
- Text goes in quotes: `"Sabre 1"`.
- A table, a list of values or of `name = value` fields, goes in braces: `{ 0, 0, 40000 }` or
  `{ type = "sabre", yaw = 180 }`.
- A name, such as `player` or `sabre_1`, contains letters, digits and `_`. It does not start with
  a digit. Upper and lower case are different. You cannot use the words of the source itself, such as `ship`
  and `Wait`, as names.

## A first mission

In the game folder, next to `resource.hog`, make a folder with the name `mods` if there is none. In
it, make a folder for the mod of the mission, `first-mission`. In that folder, write the manifest of the mod,
`mod.ini`:

```ini
[Mod]
Name=First Mission
Version=1.0
```

Then write the mission in `mission90.mission.luau`, next to it. The number of a mission comes from the
name of its file. The missions of the game do not use 90. Thus, this mission adds a mission. It does not
replace a mission of the game.

```luau
-- mission90.mission.luau: a first mission. The player's ship starts in space, with a nav point
-- ahead, where two Sabres wait. Once the player reaches the nav point, the Sabres attack, and once
-- both are destroyed, the mission ends as a success.

mission({ name = "First Mission" })

-- Flight groups. The player's own is listed in the player's wing.

alpha = flight_group("(FG)Alpha", { wing = "player" })
navs = flight_group("(FG)Nav points")
enemies = flight_group("(FG)Enemies")

-- Ships. The first ship is always the player's.

player = ship("Player", { type = "predator", group = alpha })
nav = nav_point("Nav 1", { group = navs, position = { 0, 0, 40000 } })
sabre_1 = ship("Sabre 1", {
    type = "sabre",
    group = enemies,
    position = { -2000, 0, 42000 },
    yaw = 180,
})
sabre_2 = ship("Sabre 2", {
    type = "sabre",
    group = enemies,
    position = { 2000, 0, 42000 },
    yaw = 180,
})

-- The script. This part runs as the mission starts.

start = part("(F)Start", function()
    -- A mission's ships appear as their flight groups are made.
    CreateFlightGroup(alpha)
    CreateFlightGroup(navs)
    CreateFlightGroup(enemies)
    -- The display points the player to the nav point, until the player is within 5000 of it.
    SetFlybackMarker(nav, 5000)
    PlayMusic("New_Mission01.wav", 0)
    return 1
end, { start = true })

-- Once the player's ship comes within 4000 of the nav point, the Sabres attack it.

on(nav, "ship_reached", { reached_ship = player }, function(reached_ship)
    SetAI(enemies, "fight", 1, player)
    return 1
end)

-- Once both Sabres are destroyed, the mission ends as a success.

on(enemies, "destroyed", function(killer, victim)
    game.mission_success = 3
    Wait(5)
    game.mission_over = 1
    return 1
end)
```

What each part does:

- `mission(...)` gives the mission a name, which `openreliant missions` shows. The original never
  reads it.
- `flight_group(...)` declares a flight group, by its name. The ships of a mission appear only when their
  flight group is made. Thus, each ship needs a flight group. The group of the player is in the wing of the player
  ([Flight groups and wings](#flight-groups-and-wings)).
- `ship(...)` places a ship: its name, then its fields. The first ship is the ship of the player. `type` is
  the type of the ship ([ShipType](mission-reference.md#shiptype)).
- `nav_point(...)` places a nav point, a marker that the display can point the player to.
- `position = { x, y, z }` gives the position of a ship. A ship that is not turned faces along Z, with X to
  its right and Y down. Thus, the nav point, 40000 along Z, is directly ahead of the ship of the player,
  which is at `{ 0, 0, 0 }`, the default. The display shows the range of a target in thousands of
  these units: a ship 40000 away shows as `40k`.
- `yaw = 180` turns the Sabres around to face the player. Angles are in whole degrees.
- `part(...)` declares a part, a piece of the script: its name, its code, and its fields.
  `start = true` runs it when the mission starts. The code calls the commands of the game, such as
  `CreateFlightGroup` and `PlayMusic` ([Commands](mission-reference.md#commands)). It must end with
  a `return`, here `return 1`.
- `on(...)` declares a trigger: code that runs when an event occurs to a ship or a group. The
  first trigger runs when a ship comes within 4000 of the nav point. `{ reached_ship = player }` limits
  it to the ship of the player. Without it, the trigger fires within one second, because the Sabres
  are also within 4000 of the nav point. The second trigger runs when all ships of `enemies` are
  destroyed.
- `game.mission_success` and `game.mission_over` are two variables of the game. The first gives the rating of
  the mission, 3 for a success. When you set the second to 1, the mission ends.

### Building it

```bash
./sltool dte build StarLancer/mods/first-mission/mission90.mission.luau StarLancer/mods/first-mission/mission90.dte
```

`sltool` reads the source, does a check of it, and writes `mission90.dte` next to it. After
each change, build it again.

If the source has a mistake, `sltool` gives its line and column and tells you the problem. It
writes no mission. For example, with `enemy` in place of `enemies` on line 52:

```text
StarLancer/mods/first-mission/mission90.mission.luau:52:4: `enemy` is not declared
```

### Playing it

```bash
./openreliant StarLancer --mission 90
```

The mission starts immediately, with the ship of the player in space. `--mission` flies the ship
type of the mission, here the Predator, unless `--ship` gives a different type
([The mission](configuration.md#the-mission)).
Fly to the nav point that the display shows, and destroy the two Sabres. Five seconds after the
second Sabre is destroyed, the mission ends and the pause menu opens. RESTART flies the mission again, and
LEAVE MISSION quits.

OpenReliant reads the mods when it starts. Thus, after you build the mission again, start OpenReliant again.

### Stepping through it

`openreliant debug` stops the script at breakpoints while the mission plays. It runs the script one statement at
a time, and shows the values that it holds ([Debugging mission scripts](debugging.md)). Start it in one
terminal, and give it a breakpoint at the start part:

```bash
./openreliant debug
```

```text
(debug) break start
Breakpoint 1, start:1: for the next mission
```

Then start the mission in another terminal, with `--editor-link`:

```bash
./openreliant StarLancer --editor-link --mission 90
```

The script stops before the first statement of the start part, `CreateFlightGroup(alpha)`. `step`
runs this statement:

```text
Connected to StarLancer, OpenReliant x.y.z.
Mission 90 starts (mission90.dte).
1 of 1 breakpoints are in its script.
Stopped at 64, statement 1 of part 0, (F)Start:
      64  21 03       command   CreateFlightGroup
(debug) step
Stopped at 68, statement 2 of part 0, (F)Start:
      68  21 03       command   CreateFlightGroup
(debug) continue
```

- `list` shows the instructions of the part, with numbered statements.
- `state` shows the threads of the script, the globals and the variables of the game, such as
  `mission_success` after the Sabres are destroyed.
- `continue` lets the script run to the next breakpoint. `quit` lets the script continue.
- The code of a trigger has no name to stop at. Thus, give its place in the script.
  `./sltool dte script StarLancer/mods/first-mission/mission90.dte` lists the script with the
  offset of each instruction. `break @10` stops before the `SetAI` of the first trigger, when the
  player reaches the nav point.

While the script is stopped, the ships continue to fly, but their orders, the controls and the
script wait. If the script stops in the start part, the game shows its loading screen until the script continues.

## Changing one of the game's missions

You can change any mission of the game in the same way. Decompile it into source, change the source,
and build it into a mod with the name of the mission. The mission of the mod replaces the mission of the game, also in the
campaign. The files of the game do not change. If you build the source without a change, it makes the
same mission as the game ([The round trip](../formats/mission-source.md#the-round-trip)). Thus, the
mod changes only what you change. Here, Viper, one of the wingmen of the player in mission 1, flies a
Phoenix in place of the Coyote.

In the `mods` folder, make a folder for the mod, `viper-phoenix`, with its manifest, `mod.ini`:

```ini
[Mod]
Name=Viper's Phoenix
Version=1.0
```

Extract mission 1 from `resource.hog` of the game, and decompile it into the folder of the mod.
`sltool hog extract` unpacks all the files of the archive into `game-files`. You can delete this folder when
you have the source of the mission:

```bash
./sltool hog extract StarLancer/resource.hog game-files
./sltool dte decompile game-files/mission1.dte > StarLancer/mods/viper-phoenix/mission1.mission.luau
```

Open `mission1.mission.luau` in a text editor. Find the ship of Viper, `viper_s_coyote`, and change its
type. The mission comes from your own copy of the game. Thus, this guide shows only the change, as a
diff. The line that starts with `-` is removed, and the line that starts with `+` goes in its place. The
lines that start with a space show the location, and do not change.

```diff
 viper_s_coyote = ship("(WL)Viper's Coyote", {
-    type = "coyote",
+    type = "phoenix",
     group = flight_group_45th,
     pilot = "viper",
```

The ship keeps its names: the script finds it by `viper_s_coyote`, and `--watch` by
`(WL)Viper's Coyote`. Build the source into the mod, with the name of mission 1 in the game,
`mission1.dte`:

```bash
./sltool dte build StarLancer/mods/viper-phoenix/mission1.mission.luau StarLancer/mods/viper-phoenix/mission1.dte
```

Then play it:

```bash
./openreliant StarLancer --mission 1
```

Viper launches in a Phoenix with the rest of the wing. The first mission of the campaign also has the
change. To see it without flying, `--skip-launch` skips the launch, and
`--watch "viper's"` shows the ship of Viper:

```bash
./openreliant StarLancer --mission 1 --skip-launch --watch "viper's" --screenshot viper.png --screenshot-ticks 300
```

To play mission 1 of the game again, start OpenReliant with `--no-mods`, or remove the folder of the mod
from `mods`.

## Ships and markers

`ship(name, fields)` places a ship: a fighter, a capital ship or a station. All its fields are
optional except `type` ([ShipFields](mission-reference.md#shipfields)):

- `type`, the type of the ship. In the campaign, the player flies the ship selected on the loadout screen,
  whatever the `type` of the first ship is.
- `group`, its flight group.
- `position`, and `yaw`, `pitch` and `roll` in whole degrees. The game turns a ship by its yaw about
  Y, then its pitch about X, then its roll about Z.
- `pilot`, the pilot who flies it, by name ([PilotNumber](mission-reference.md#pilotnumber)).
  The pilot sets how well the ship flies and fights. The Sabres of mission 0 fly with `"jackel"`, one of the
  weakest.
- `launch`, for a ship that launches from a carrier: `{ from = "reliant", gate = 0 }` launches it
  through the first launch tube of the first Reliant of the mission. Make the flight group of the carrier
  before the flight group of the ship, so that the carrier is there. Then start the launch with `StartLaunch`, and wait
  until it ends with `WaitForJumpOrLaunch`. Mission 0 launches the wing of the player in this way
  ([Learning from other missions](#learning-from-other-missions)).

`nav_point`, `waypoint`, `point` and `curve_point` place markers: places where the script points the
player, sends ships, or films from. They accept the same fields as a ship, except `type`
([MarkerFields](mission-reference.md#markerfields)). They also need a flight group.

If the game does not have a name for a value, such as a ship type that a mod adds, write it as a number.

## Flight groups and wings

A ship appears when `CreateFlightGroup` makes its flight group. Thus, each ship and marker
needs a flight group. Usually the start part makes them. A part can make one later, to bring
its ships in during the mission.

`wing = "player"` puts the ships of a group in the wing of the player. They show in the wing status window,
and obey the commands of the player on the radio
([FlightGroupFields](mission-reference.md#flightgroupfields)).

If a command accepts an `Entity` ([Types](mission-reference.md#types)), it accepts a ship, a flight
group or a squad. `SetAI(enemies, "fight", 1, player)` orders the two Sabres to fight the player.

## The script

The script is the code of the parts and the triggers. It runs on threads, which take turns. Each
start part, each trigger that fires, each part that a timer runs and each `spawn` runs on its own
thread.

- **Parts.** `go_home()` runs the part `go_home` on the same thread, and then comes back.
  `spawn(go_home)` starts it on its own thread and continues immediately. A part accepts arguments as
  the parameters of its function. With `function(seconds, ship)`, `go_home(5, player)` passes two.
  `CreateTimer(1, go_home, 30, 1)` sets timer 1 to run `go_home` one time, 30 seconds later.
- **Commands.** The reference lists the parameters of each command
  ([Commands](mission-reference.md#commands)). Give a ship, a flight group or a squad by its
  name. Give a value that the game names in quotes, such as `"fight"` for an order. Give nothing as `nil`.
- **Waiting.** `Wait(5)` waits five seconds. `WaitForSpeech()`, `WaitForMovie()` and
  `WaitForJumpOrLaunch(alpha)` wait until a line, a film or a launch ends. The other threads continue
  to run during this time.
- **Globals.** `convoy_hits = global("(GV)convoy hits", 0)`, outside all functions, with the other
  declarations, declares a number that the code reads and changes: `convoy_hits += 1`.
- **The game's variables.** `game.landing_cleared = 1` lets the player land.
  `game.mission_success` and `game.mission_over` end the mission
  ([Ending a mission](#ending-a-mission)). The reference lists all of them
  ([GameVariables](mission-reference.md#gamevariables)). The variables of a mod use the numbers that
  its manifest gives them, as in `game[40]` ([Game variables](modding.md#game-variables)).
- **Choices.** `if convoy_hits >= 3 then ... elseif ... else ... end`, with `==`, `~=`, `<`, `<=`,
  `>` and `>=`, and `and` and `or`. After a command that gives a result, such as
  `IsShipThisPlayer(ship)`, `result()` reads the result.
- **Chance.** `local roll = random()` gives a number from 0 to 99. The `if` directly after it selects
  an arm with it: `if roll < 50 then ... else ... end`.

The script has no loops: its code only goes forward. To do something again, run a part again, from
a timer or a trigger. A `return` can end the code of a part or a trigger early. The code must end
with a `return`.

As in the original, some commands do not change the ship of the player. For example, `SetInvulnerability`
changes the ship of the player only in the training missions.

## Triggers

`on(subject, condition, fields, code)` runs `code` when `condition` occurs to `subject`: a ship, a
flight group or a squad ([Conditions](mission-reference.md#conditions)). You can leave out the
fields.

```luau
on(convoy, "shot_at", { repeats = "always" },
    function(attacker, shield_damage, hull_damage, victim, weapon_fired)
        convoy_hits += 1
        return 1
    end)
```

- The parameters of the code are the values that the events of the condition carry, in the order that the
  reference lists them. You can select their names.
- A trigger fires one time, unless its fields give `repeats = "always"`, for each time, or
  `repeats = { counted = 3 }`, for three times.
- A field with the name of one of the values sets what that value must be for the trigger to fire.
  `{ reached_ship = player }` limits a `"ship_reached"` trigger to the ship of the player.
  `{ attacker = any_ship }` limits a `"shot_at"` trigger to shots from the ships of the players.
- On a flight group or a squad, a trigger answers the events of its ships. `"destroyed"` waits until all
  of them are destroyed, unless the trigger repeats `"always"`. Then it answers each one.
- The triggers of one subject must come one after another in the file.
- `SetTriggerState(convoy, "shot_at", 0)` turns the `"shot_at"` triggers of the subject off. `1`
  turns them on again.
- If triggers run the same code, declare the code one time, with `handler(...)`
  ([Triggers](../formats/mission-source.md#triggers)).

## Squads, formations and curves

- A **squad** is a list of ships, ship components, flight groups and other squads. Commands
  and triggers take it as one: `targets = squad("(AI)Targets", { sabre_1, sabre_2, convoy })`.
- A **formation** is a list of points, each at its position from the origin of the formation:
  `vee = formation("vee", { { 0, 0, 0 }, { -400, 0, 300 }, { 400, 0, 300 } })`. A flight group
  flies in it with `formation = vee` in its fields. A ship takes its second point with
  `formation_point = vee[2]`.
- A **curve** is a path from one ship or marker to another. The camera follows it with
  `StartDirectorCam`, and ships fly along it with `ShipFollowCurve`
  ([CurveFields](mission-reference.md#curvefields)).

## Objectives

The objectives window lists the objectives of a mission, with numbers from 0 to 9. When the mission starts,
the first objective is the current one. `SetObjective(1, 2)` makes the second objective the current one. With `1` in place of
`2`, it lists the objective. With `0`, it hides it.

The names of the objectives come from the table of the game, which has a row for each of the missions 1 to
35. A mission with a new number has objectives only if a game mode gives their names
([Game modes](scripting.md#game-modes)). A mod can give the names of the objectives of a campaign mission
([Each mission of the campaign](scripting.md#each-mission-of-the-campaign)).

## Ending a mission

- `game.mission_success` gives the rating of the mission: -1 a total failure, 0 a failure, 1 a partial failure, 2
  a partial success, 3 a success and 4 a success with a bonus.
- `game.mission_over = 1` ends the mission.
- `TerminateMission()` also ends it. In the missions with a number below 28, the game then counts the
  ship of the player as destroyed.
- `game.landing_cleared = 1` lets the player land on the carrier with PERMISSION TO LAND, which ends
  the mission. The carrier is the ship that the player launched from, and it must offer a landing. The
  Reliant and the Yamato offer one, as in the game. A different ship offers one only if a mod or a script gives
  it one ([Landing on another carrier](#landing-on-another-carrier)).
- The mission also ends when the ship of the player is destroyed.

### Landing on another carrier

A mission can launch the player from a different carrier, such as the Victorious or the Badanov. It can
let the player land there with its own script. A mod lists the script under `[Missions]` next to the
mission ([Scripting](scripting.md)). The script gives the carrier a landing when the carrier joins the
mission:

```lua
return {
    engine_handlers = {
        on_object_added = function(object)
            if object.type == "victorious" then object.landing = "bay" end
        end,
    },
}
```

- `landing` accepts the values of the `Landing` key of a ship type ([Ship types](modding.md#ship-types)), such
  as `bay` for a hangar bay. Nil prevents the landing of the player on the ship, also on the Reliant.
- `world.set_player_carrier(ship)` makes a different ship the ship that PERMISSION TO LAND asks, such as a
  carrier that jumps in later. Until then, it is the ship that the player launched from, if there is one.
- The carrier type of a mod gives its landing in its section ([Ship types](modding.md#ship-types)).
  A load script can give a landing to all ships of a type of the game:
  `records.ship_types.victorious.landing = "bay"`.

## Checking a mission

`openreliant missions` lists the missions, which includes the missions of mods, and makes sure that each one loads:

```bash
./openreliant missions StarLancer
```

Some options of `--mission` let you see a moment of a mission without flying up to it. `--skip-launch` plays
the launch of the player but does not show it. `--watch` points the camera at a ship. `--part`
runs a part. `--screenshot` saves a picture and quits
([Checking a mission](modding.md#checking-a-mission)). If the player does not launch in a mission,
such as this one, `--watch` and `--part` start 600 ticks (six seconds) after the start of the mission
([The mission](configuration.md#the-mission)):

```bash
./openreliant StarLancer --mission 90 --watch "sabre 1" --screenshot sabres.png --screenshot-ticks 900
```

`openreliant debug` steps through the script while the mission plays
([Stepping through it](#stepping-through-it), [Debugging mission scripts](debugging.md)).

## Editors

[luau-lsp](https://github.com/JohnnyMorganz/luau-lsp), the Luau language server, gives editors
such as VS Code completion and descriptions for mission source. It reads them from the definitions
file [`mission.d.luau`](mission.d.luau), which comes with each release. The file contains the declarations and their
fields, the functions of the script, each command with its parameters and the descriptions of the developers,
and the names of the values of the game.

1. Install the extension of luau-lsp, version 1.56 or later.
2. In the settings of the folder that contains your missions, such as its `.vscode/settings.json` in VS
   Code, add the file under a name. Turn on the new type solver of Luau:

   ```json
   {
       "luau-lsp.platform.type": "standard",
       "luau-lsp.types.definitionFiles": { "@mission": "path/to/mission.d.luau" },
       "luau-lsp.fflags.enableNewSolver": true
   }
   ```

Mission source needs the new type solver, because a declaration can use a name that the file declares
after it. The old solver sees this as a mistake. But the new solver does not report mistakes in the
types. Thus, `sltool dte build` is still the tool that finds them.

The editor does not know which condition a trigger watches. Thus, it offers all the fields that any
trigger can check, and does not give types to the parameters of the code. The reference lists the values of each condition
([Conditions](mission-reference.md#conditions), and
[Editors](../formats/mission-source.md#editors) for the reason).

A mod with both missions and scripts can also add the definitions of the scripting API
([Editors](scripting.md#editors)), as `"@openreliant": "path/to/openreliant.d.luau"` next to
`"@mission"`. The two files use the same names for the values of the game, such as `ShipType`, and
different names for all other items. A ship of a mission is a `MissionShip`, but a `Ship` of a script is
the record of a ship type.

## Learning from other missions

When you read the missions of the game as source, you see how they work. `sltool dte decompile` writes any of
them, as in [Changing one of the game's missions](#changing-one-of-the-games-missions). Their source
has no comments. Its names come from the names of the records, such as `jumping_to_convoy` from
`(F)Jumping to CONVOY`.

Mission 0 of OpenReliant, the sandbox, is written as source with comments:
[`mission0.mission.luau`](../../src/openreliant/mission0.mission.luau). It launches the wing of the player
from the Reliant, sends Sabres at them when they are out, and lets the player land.
