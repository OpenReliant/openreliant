# Players

OpenReliant keeps simulation-owned player state in `players.State`, alongside the objects in
`create.Objects.player_states`. Player roles use the first `Objects.players` slots, independently
of which player this machine displays (`Objects.player`). An ordinary object has no player state.

**Improvement:** each player has separate shield reserves. The simulation uses the struck player's
reserves for shots, missiles and knocks, and that player's reserves when recharging shields.
Balancing still moves the same amount in the same order. The drawing snapshot includes these
records, so the HUD and the scripts' ship status read the displayed player's reserves from the
same snapshot as the shields. The public script API is unchanged.

Only the first `Objects.players` slots can hold participants. Local single-player control state
and reserves survive ship replacement. Starting a mission clears local reserves and preserves
throttle, speed matching and the afterburner toggle, following the original's local globals.
Host-managed participants use the lifecycle below.

The host stores each admitted pilot's session name in the game's code page. The original
name-change handler (0x004B6A80) copies up to 32 bytes into the player row at 0x005DB654.
A rename applies to the same admission across ship changes. A pilot taking over a vacant
slot starts with a fresh name. The target HUD reads the name from the bound ship's admission.
Session delivery is tracked in [#954](https://github.com/OpenReliant/openreliant/issues/954).

## Comparison with the original

| State or operation | Original | OpenReliant |
| --- | --- | --- |
| Player roles | `player_slots` (`0x0058832C`) counts slots from the first | `Objects.players` keeps this convention |
| Local player | `player_index` (`0x005883FA`) selects the local ship | `Objects.player` selects the displayed player |
| Shield balance | `shield_balance` (`0x00412D40`) uses the local ship and two globals, fore at `0x0051CF78` and aft at `0x0051CF34` | Separate reserves in each player's simulation state |
| Shield recharge | `object_recharge_shields` (`0x00476FC0`) runs for all objects, but applies the reserve globals only to the local ship | Each player's recharge uses their own reserves; ordinary ships recharge without reserves |
| Flight controls | `player_controls` (`0x00413410`) reads local devices and control globals | Local input produces flight commands; each participant has separate control state |
| Remote control order | `order_multiplayer_control` (`0x00414F70`) sets `disabled` when `sent_off` is set | Keeps that check, then applies the participant's commands without reading local devices |
| Kills and deaths | `kills_add` (`0x004B14F0`) and `deaths_add` (`0x004B1580`) update local globals and per-slot counters at `0x005DB684` and `0x005DB688`, with a `0x3C` stride | The host credits the pilot who owned the damage source. In an arena it also counts each pilot's deaths and keeps separate totals for team games. |

`simulation_step` (`0x004774D0`) reads devices every fourth tick and updates every object's nodes,
shields and guns. It runs an extra Player Control update for the local ship before movement.
The remote control order does not repeat the local control routine. Reading the local devices
once for each connected ship would give them all the same controls.

The original remains the comparison for gameplay rules and timing. Host authority requires
the host to simulate each ship from its pilot's commands. See
[#954](https://github.com/OpenReliant/openreliant/issues/954).

## The worlds

Single player's loop, a network flight and a network game's host each build the `World` their
code runs against, with `World.from`. It checks at compile time that the builder either sets each
field or lists it as left out, so a field added to the world fails the build until all three
decide what to do with it.

What a game keeps that its world points at is a `gameobj.Session`: the objects, the stats they are
made from, the player's record, the clock, the shake from hits and the random numbers. Single
player's loop keeps one, a host keeps one for its arena or mission, and a test keeps one with
nothing in it but what the test puts there (`testing.Mission`). A session starts with a fighter's
figures for every type (`create.Stats.plain`), which a host loads the game's own over, and its
objects have no models (`create.Types.none`) unless they are made with some.

Both loops draw a frame from the same inputs, which `main.Frame.of` builds from a `Drawn`: the
objects, the player's view and lock, the clock's ticks and every effect under its name
(`Drawn.Effects`). A caller adds what only it has (`Frame.Own`). A network flight's world gets its
effects the same way (`Drawn.Effects.show`), and takes single player's settings for how the game
shows things (`World.showAs`).

An object is set up the same way whoever makes it, a mission's script on the host or the host's
objects on a client (`create.madeInWorld`): a planet is lit by the planets' light alone and gets its
atmosphere, a wreck burns, a gate opens its tunnel and the Dark Reign gets its hat. The flight
asks drawing for the atmospheres through cues of its own, as the game frames do (`main.cues`).
**Fix:** before, a client made these objects without setting them up, so a planet online was lit
as a ship is and had no atmosphere.

A network flight shows a frame's effects with `mission_frame`'s own steps (`main.presentation`):
the radar and the flash, the sparks and particles, the rays, gates and capital shields, then the
explosions, countermeasures and shockwaves. `missionFrame` runs each between the game's steps, in
the original's order. A client, whose host does the game's steps, runs them one after another.

The gates' and the warps' orders and the Rippers' run on the host alone, so the host sends what
they show with each view of a mission (`GatesPage`), and a client shows it through the same code:

- A fixed gate's tunnel (`wgate.Gates.capture`, `wgate.Gates.show`): that it stands, the size Open
  and Close gave it, the wipe a collapse gave its colours, its two flashes, and the ships its
  portal cuts. A client makes no tunnel of its own for a gate, so a gate closed on the host is
  closed for every pilot.
- A warping ship's tunnel (`wgate.warp.shownOf`, `wgate.warp.mirror`): the order the ship runs,
  its step and how far through it, and where the tunnel stands. The client shapes its own tunnel
  from those with what the orders themselves call at each step, so the beams, the particles they
  stream and the fighter's stretch come with it. For the pilot's own ship, the client also
  switches the view as the single-player game does: `warp_prepare` when the tunnel appears,
  `warp_depart` when the ship enters it, `warp_arrive` when the arrival tunnel appears, and the
  cockpit when that tunnel is removed (`wgate.warp.mirrorEnds`).
- The worm ride (`wgate.Gates.riders`, `wgate.Gates.showRide`): which pilots' ships are between
  two gates. A pilot's own machine shows the worm, the flashes and the rumbles for its own ship.
- The Rippers' beams (`airipper.Rippers.capture`, `airipper.Rippers.show`): each set's Ripper, the
  pod it reaches for and how solid it is.

**Fix:** the host had no Rippers' tables, so in a co-op mission a Ripper's orders gave up before
it carried anything.

The jump orders run on the host alone too. The host sends what each jump shows in a page of its own
(`JumpPage`), and a client shows it through the jump's own code
([Jumps](jump.md#in-a-network-game)).

The rules the warp's, the gates' and the jumps' orders keep for the player's ship, the host gives
to every pilot's ship ([Gates](gates.md#in-openreliant), [Jumps](jump.md#in-a-network-game)).

A network flight's view goes through `main.viewFrame` too, which runs the camera and turns the
controller's motors. The view follows the pilot's ship or the pilot a spectator watches
(`Drawing.watching`), and while the flight has the camera, for a director's shot, a respawn or the
pilot's end, the frame is seen from there (`Drawing.taken`). The frame's sound is
`hog_snd.Hearing.frame` for both.

The main loop shows either kind of flight through one interface, `Flight` in
`openreliant/flight.zig`, with a single-player kind and a network kind. Each frame the loop makes
the same calls on whichever is flying: `takeUp` (drawing takes up what the flight's game frames
asked of it), `view` (the camera, the sound and the controller's motors), `seenFrom` (where the
frame is seen from goes back to the game) and `shot` (what the frame draws with). Single player's
flight keeps its state in `Flight.Single`: the copy drawing takes of the game, its camera, its
cues, its trails and the display's state.

`Stage` in `openreliant/stage.zig` is what any flight is drawn with: the scene, the display, the
cockpit's model, the sky, the atmospheres and the rest that drawing keeps and no flight owns.
`Stage.draw` sets up the camera and the projection, hangs the cockpit from the camera, stands the
radar's backing on the radar and draws the frame. The display's own driver is
`openreliant/display.zig`. A network flight asks drawing for its nebula and its backdrop through
its cues, on its first frame and when the host's mission asks for another nebula
(`FlightFrame.askSky`), as single player's game frames ask.

## Flight commands and targets

**Improvement:** `input.sampleFlight` resolves local bindings, axis inversion, view-dependent
camera keys and accumulated mouse movement into an `input.flight.Command`. `input.flight.apply`
uses the original steering, throttle, power and shield calculations. The native command contains
requests, never a position, velocity or shield value. It does not change the public script API.

`players.State.controls` owns the throttle setting, speed matching and afterburner toggle. Mouse
button latches, the held local power window and the local shield-balancing key stay in
`input.Player`. They affect which command the input side produces, not how a remote command runs.
The HUD and script instruments read matching state from the displayed participant's drawing copy.

A host input source submits a `players.Command` through the current participant and ship binding.
The host rejects invalid axes without replacing the previous input. The record retains held flight inputs while
consuming throttle presets, afterburner toggles, speed-match toggles and target requests once.
A target request names one object and an optional component. The host checks the object's
identity on receipt and again when applying the command, then checks whether it can be targeted.
Smart targeting starts off for each new pilot. A host command can turn it on or off. The
setting belongs to the admission and survives a ship change. When a shot lands, the host
checks that its firing ship still belongs to the same pilot. A shield hit selects the whole
ship, an armour hit changes the ship but keeps the component index, and a hit on a listed
hostile component selects that component. Collisions leave the selection alone. These rules
also run on a headless host. A cockpit shows its own pilot's selection and smart targeting light.
The host applies that input even for slot zero on a headless host. A host-managed slot reads
commands exclusively, including while the slot is vacant or the participant has no ship. Existing non-player Player
Control orders retain their local input behaviour.

This is an internal simulation input record. Packet ordering, buffering and timeouts belong to
[#954](https://github.com/OpenReliant/openreliant/issues/954). It is not a network packet format.
Each participant's control order receives the extra update before every physical step, in player
slot order. The local single-player path still reads devices at the same points, uses the same
press latches and gathers each mouse read once.

The control order remains the single owner of the selected target. `ai.controlEntry` finds Player
Control or Multiplayer Control for a specified participant. A submitted target retains its
`aigeneric.Aim`, so a ship removed before the request runs cannot be replaced by another ship in
the same slot. The host checks target validity before selecting it. Clearing a target also stops
speed matching.

Target search, subtarget cycling, range checks and speed matching use the participant's ship.
The display follows target changes only for the displayed participant. Automatic target upkeep
runs for every participant, without adding a second selected-target field to `players.State`.

### A pilot's steps on the wire

**Improvement:** a client flies its own ship ahead of the host and sends the host each step it
flew (`wire.Input`): the mission tick the step reached, the held command, and a byte with the
step's presses and trigger (`flight_input.Step`). The presses are the throttle presets, the
afterburner toggle and MATCH SPEED. The host queues the steps by tick and flies each at the step
reaching the same tick, so a press takes effect on both sides at the same step. The client's own
simulation flies the press at once, and flies it again when it replays its steps over the host's
state of the ship.

Inputs are unreliable datagrams. Each carries the three steps before it again. It also carries
older steps that hold a press, until the host's report of the newest tick it received
(`OwnFlight.received`) passes them, up to eight earlier steps in all. The host
drops a step it already has, so a press flies once. A step that arrives late still gives its
press to the next step the host flies. This follows the input windows of Overwatch (GDC 2017)
and Rocket League (GDC 2018), which keep every button in the frame's input.

The client keeps its clock far enough ahead that its inputs reach the host a little before the
steps that fly them. The host tells each pilot how long before its step the newest input arrived
(`OwnFlight.margin`), in hundredths of a second of real time. It reads its connections once a
step, so it goes by the time the transport received the message. The client runs its clock up to
5% faster or slower to hold the lows of that margin at half a step, 10 ms. A low margin counts
at once and is forgotten over about two seconds, so a link that loses packets keeps a larger
buffer and a clean one a small one, as Overwatch does. A whole spare step, which the margin
counted in steps could not go below, would add its 20 ms to every input.

The host steps 50 times a second ([The step](loop.md#the-step)) and takes an input for every
step. It sends the flight view of every second step, 25 a second (`server.sendsFlightView`), so
its upload is what it was with the original's step. Each client flies the step between two views
itself. The scenery, the ordnance pages and the mission's objects go out with the views, since a
client shows them as of its last view. The combat effects and the pilots' commands go out every step. An input repeats the six steps before it, and the host keeps 64 timed inputs for a pilot:
the 120 ms and 1.28 seconds that three and 32 of the original's steps covered.

A game a player hosts steps from its drawn frames. Each frame takes every step that is due
(`Host.pumpDue`), so the game keeps its speed when the host draws fewer than 50 frames a second.
A host more than five steps behind starts its schedule over.

A client reads its messages once a frame. It reads past the ones that leave the frame nothing to
do, the host's state of its own ship and the echo of the pilots' commands (`Client.Event.taken`),
up to sixteen a frame, since the host sends 75 of those a second.

A client's clock runs ahead of the host's views by its round trip and its margin: about three
steps on a LAN, about ten on a 120 ms link. At every view the client puts each other pilot's ship
at the host's place and flies it on to its own clock by the commands the host echoed
(`FlightFrame.resimulate`, `FlightFrame.flyToNow`). The drawn ship holds its place and the
difference fades over a tenth of a second, so a ship never jumps, however far ahead the clock
runs. Only a difference beyond the ship's flight over that lead and three steps more, such as a
ship back at a spawn point, moves the drawn ship at once.

A client whose clock is more than half a second from the host's, as it joins or after a stall,
starts its clock again at the host's. The time played on the cockpit's clock goes by the host's
clock too, so every pilot reads the same time.

A ship that a jump or a camera shot holds still (`jumping`) keeps its velocity, so the view carries
that flag too, and a client leaves the ship where the host has it until the host lets it go.

A co-op mission's other objects, such as its AI fighters and capital ships, are copied to each
client slot for slot (`mirror`), so a client holds the same state of each object as the host:
its armour and shields, its flags, its orders, whom it attacks and the rest. The copied fields
follow from the engine's types. Every field of an object's slot (`create.Slot`) is either sent
or kept by each machine, and a field added to the slot fails the build until it is put in one of
the two. A machine keeps what points into its own memory, the object's model, how it is drawn and
whether it is cloaked. The current order's own state travels only for the orders a client shows
(below); for every other order the client keeps zeros, since a launch's, a jump's or a gate's
state points into the host's memory.

The host sends an object again only when the client would no longer show it right, as dead
reckoning does (Fiedler, "State Synchronization"). For each object it keeps the last state it
took, flown on step by step as a client flies it (`mirror.Sender.Ghost`). With each view it
compares the real object with that copy, and takes a new state when anything else in the record
changed, or when the place drifted by more than a unit, the facing by about a tenth of a degree or
the velocity by a unit a step (`mirror.Sender.take`). Its inputs and throttle count by the drift
they cause, so an order that nudges the controls every step doesn't send the object every view.
It sends each client what it doesn't hold yet, the nearest and the longest waiting objects first,
in up to three messages of 1,100 bytes per view (`mirror.Sender.page`). A state on its way goes
again only once the client should have said it holds it, after the round trip the host last
measured, and at most six states of an object are on their way at once, so the client still holds
the one the next change comes from. Each state goes as the change
from the last one the client said it holds, so an object that doesn't change costs nothing and
one whose armour drops costs a few bytes (Quake 3's snapshots, as Fiedler describes them in
"Snapshot Compression"). A state the client doesn't hold yet goes as the change from an object
whose bytes are all zero. Each input tells the host the serials of the last four messages the
client took (`wire.Input.mirror_acks`). When a change comes from a state the client no longer
holds, the client asks the host to start over (`wire.Input.mirror_lost`), and the host sends its
objects whole again, once for each request. The wing comes with the objects, and on each client
the pilot's own ship leads it, as `mission_start` puts the player's ship first, so the wing
window shows the same ships as in single player.

An object's motion, its place, its facing, its velocity and its turn each tick, doesn't go in its
state but as a pose (`mirror.Pose`), with the facing in the precision of the pilots' ships. Its
motion routine goes in its state. The client flies the object by that routine and the inputs
and throttle it holds every step (`motion.move`), so it flies on between messages as it does on
the host, and the lead aim box has a velocity to lead. A routine that reads its order's state, a
jump's or a path's, stays on the host; such an object goes on by its velocity and turn
(`mirror.clientMotion`). Each new state is flown on from the host's mission clock to the
client's by the same code as another pilot's ship (`FlightFrame.flyToNow`), the drawn object
holds its place, and the difference fades. Every machine flies a fighter's launch motions by the
first ship type's flight model, as single player does: a client's world has the ship types' stats
without making objects (`gameobj.World.stats`), and so does a host that draws nothing
(`motion.flightOf`).

A ship riding its carrier while it launches goes with its node and its place on it
(`launch.Seat`). The client puts them in the slot and the launch order's state, and its own pass
that places riders holds the ship on its carrier, once more after the drawn objects take their
corrections, so it keeps with the carrier as it is drawn (`main.holdRiders`). The host doesn't
send such a ship again while only its place changes.

A client shows what the objects' orders show by the same code as single player, while the host
alone decides what happens. Each order that shows something is split in two: one part decides,
such as who gets the kill, what drops, which events fire and when the object goes, and one part
shows, such as the blast, the debris, the sounds and the parts flying off
([Orders](orders.md#what-a-client-shows)). Single player and the host run both parts. A client
runs only the showing part, and only for the objects the host sends it.

Some of what an order shows happens in a single step, such as an explosion starting or a part
breaking off, and the copied state alone can miss it between two views. So the host notes each
such step as a moment (`game.moments`): an order started, a shown order ended, or a part destroyed
(`moments.Kind`). A moment holds the object's current order entry and its state at that step, the
mission tick it is due at, as a queued order is due ([The queue](orders.md#the-queue)), and the
objects made during it, such as an ejecting pilot's abandoned ship or the other half of a broken
capital ship (`moments.Recorder`). The host sends the moments ahead of the objects in its mirror
messages (`mirror.Sender.page`), each once until the client says it holds it, and sends it again
after the round trip like an object's state. It keeps the last 64 (`mirror.moment_memory`); a
pilot who joins skips the ones before their join. The client shows each moment once
(`mirror.Replica.takeMoment`, `FlightFrame.showMoments`): it waits until its clock reaches the
moment's due tick and it holds the objects made in it, for at most a second, and an object about
to be removed or replaced shows its waiting moments first. While a moment is shown, the objects it
makes are the host's slots, so the abandoned ship or the broken half is the object the host sends
next (`moments.Replay`). Each frame the client runs the showing part of the orders still running,
such as an explosion's smoke trail and a ship's lights coming on (`moments.frame`).

A cloak follows the object's flag (`cloak.follow`), for pilots and other objects alike. A
shockwave on a client only shakes the view: the host decides the damage it does.

The original's machines each run the orders of the objects they own and tell the others what
happens, in gameplay messages named in `net_message_names` (`0x0050CA94`,
[Network messages](network.md)). Each object keeps its updates for the other players
(`GameObject.net_updates`, up to 20, `net_update_slot`) until the next round of updates sends and
empties them (`net_update_frame`, `net_update_send`); the
receiver handles each message as it comes (`net_receive_game_message`, `0x004B6F80`). The moments
take the place of these messages:

| Original | OpenReliant |
| --- | --- |
| `DPGMESSAGE_HOJ` (0x3A): the receiver runs `object_destroyed` for the slot | `.started = .explode` or `.eject`: the client shows the order the host's `object_destroyed` started |
| `DPGMESSAGE_PLAYEREJECTED` (0x45): the receiver pushes Eject | `.started = .eject`, with the abandoned ship the host made |
| `DPGMESSAGE_AI_DECISION` (0x39): the receiver queues the order entry, due a number of ticks on (`order_queue`) | `.started` for the other shown orders, with the entry, its state and the tick it is due |
| `DPGMESSAGE_SUBOBJSTRENGTH` (0x21): a part node's number and its armour, 0x7F for destroyed (`net_queue_subobj_strength`, `net_queue_subobj_destroyed`) | `.part_destroyed`, with the part's number as the original numbers part nodes |
| `DPGMESSAGE_CLOAKACTIVE` (0x44): the receiver calls `object_set_cloak` for the sender's ship | The cloak flag in the object's state, which `cloak.follow` shows |
| Updates sent once a round, then emptied | Moments kept until the client says it holds them, and sent again after the round trip |

Pilots' ships and an arena's rocks still travel their own way, in the views
([#1700](https://github.com/OpenReliant/openreliant/issues/1700)).

A view is one datagram (`wire.capacity`). A dying ship's spin-out adds nine bytes to its ship, so
a full arena with most of its pilots dying at once can be more than a datagram holds. Such a view
goes without the pilot's private readings, the weapons and the power-up held
(`wire.Message.encodeView`), and the next view that fits brings them again. Every ship still
travels.

Missile launches, countermeasures, the missile ring, the cockpit's gun and power keys and the
three device keys (ECM, CLOAK SHIP and SPECTRAL SHIELDS) travel in a reliable weapon order
without a tick, with the target they belong to. A terminal
client, which flies no simulation of its own, sends inputs without a tick: its presses go by a
reliable message and the host flies them at its next step.

## Participant and ship lifecycle

**Improvement:** `joinParticipant` issues a fresh `ParticipantRef` for a reserved player slot.
`bindParticipant` pairs it with the current ship's `ObjectRef`. The host passes that pair to
`submitPlayerCommand`, using the participant identity from the session. A command can replace
the previous input only while both parts of the pair still match. The host reads held input only
while the same ship remains bound.

Removal, replacement and mission reset end the ship binding and clear held commands, controls,
shield reserves, missile selection and lock state. The participant keeps their admission and can
bind the replacement when the game mode creates it. Repeating the same live binding preserves
input already received for that ship.

**Improvement:** the host can assign, change or clear an arena team with `setParticipantTeam`.
A pilot starts without a team. Their team belongs to their admission, so it survives a ship
replacement or mission reset. Leaving clears it. The host can read or change the assignment
while the pilot has no ship. Both operations check the admission, so a reference to a pilot
who left cannot read or change a new occupant's team.

Leaving ends the admission, clears held controls and leaves ship disposition to the game mode.
A later occupant gets a different participant identity even if the game mode assigns the same
ship. Session authentication, ordering and disconnect detection belong to
[#954](https://github.com/OpenReliant/openreliant/issues/954).

Joining the lobby updates the roster. In flight, an arriving pilot adds the original HUD line
(`net_receive_game_message`, 0x004B6F80, case 6). `mp_player_departed` (0x004B6890) uses
installed string 0x562 in the lobby and 0x328 on the flight HUD. OpenReliant sends the name and
admission from the host, so a departure still identifies the right pilot if the slot fills again.
**Improvement:** a guest's lobby says WAITING FOR HOST (strings `0x30E` and `0x30F`). A dedicated
server has no host, so its lobby says WAITING FOR PILOTS. A dedicated server that starts its arena
by itself has no lobby: a pilot who joins it before enough others have sees WAITING FOR PILOTS and
how many have joined in place of the server list, and MAIN MENU leaves.

The host drops a pilot it hasn't heard from for 5 seconds. A pilot who has just joined a match
in progress gets 60 seconds instead, and so does the whole co-op crew when its briefing opens
and again when it ends and the mission starts. The client loads the mission or the briefing
before it reads the network again. A client that has loaded the arena says so, and the 5 seconds
apply again.

The lobby shows system lines in its chat log. The [multiplayer pause screen](pause-menu.md#multiplayer-9)
keeps recent flight chat and pilot notices, including messages sent during a shared pause.

### Connections waiting to join

**Improvement:** a connection takes a pilot's slot only once it is admitted. Until then it waits
in a table of its own, 16 entries, for at most 5 seconds: while it connects, sends its protocol
revision and picks a ship. So connections that never join keep no pilot out. One origin, an IPv4
address or an IPv6 /64, can have 4 connections waiting and start 4 a second, which leaves room
for friends behind one router who join together. The host as a whole still starts 8 a second.
Connections from the same machine are not held to the origin's limits. A player-hosted game keeps
slot zero for its own pilot.

A failure that concerns one pilot ends that pilot's connection alone: a message the host cannot
act on, or a ship it cannot make on joining or respawning. The other pilots fly on. Limits for
admitted pilots, such as how many one origin can fly, are part of
[#1432](https://github.com/OpenReliant/openreliant/issues/1432).

### Text chat

**Improvement:** the host relays lobby and flight chat for admitted pilots. Requests carry text
and a destination. The host takes the sender's callsign from the admission, reserves SYSTEM,
and uses the pilot's slot as a fallback if the callsign is blank or already in use. A dedicated
host relays lobby chat while it waits for pilots, before its first round or mission. A direct
message goes to the sender and the selected admission. If that pilot leaves, a later occupant
of the slot cannot receive the message.

The host accepts at most 63 bytes of printable Windows-1252 text. It trims outer spaces and
rejects blank lines and control bytes. Each pilot can send a burst of two lines and earns
one more line every two seconds. The session can relay a burst of four and earns one more line
every 750 ms. Its limit persists when pilots reconnect. Excess lines are dropped. Chat does
not extend the connection timeout or write messages to the server log.

## Weapon commands

**Improvement:** each participant's simulation state owns missile selection and lock progress.
The HUD and the scripting instruments read the displayed player's selection from the drawing
snapshot. The HUD keeps the lock tone, missile name and warning sounds.

The host receives a held gun trigger and presses to rotate missiles, launch a missile or drop
a countermeasure. The host applies the ship's existing weapon rules. It takes ammunition from
the ship's racks and checks the selected weapon, lock and current target before a guided launch.
Changing the selected missile or target in the same command as a launch cannot reuse the old
lock. A replacement ship starts with its own loadout and a fresh lock.

The host runs a pilot's command in each frame's pass and again in each step's pass. The held
trigger fires in both. Every press, including the gun and power keys and the devices, acts
once, in the step's pass that uses it up.

A client also fires its own guns from the held trigger, so the shot leaves the muzzle at once,
and charges its own Nova Cannon, so the display's charge arc fills. Letting go spends the charge
on the client too, as the host's release does, and the host's beam then shows (`predictOwnGuns`).

Submitted commands advance locks on the game frame, including on a headless host. Local
single-player controls keep the existing camera and wormhole checks, button latches and input
order.

## Ship devices

**Improvement:** the host owns cloak, ECM and spectral shield charges for each participant.
The host fits them from the ship definition and model, then checks fitting and charge before
accepting an activation. It consumes each device press once. The game frame advances the
charges even on a headless host. Empty devices switch off and recharge. An empty cloak starts
decloaking, including when its charge runs out during activation.

A pilot who joined sends each device key's press to the host, which switches the device over.
The host follows the original's rules for a multiplayer mission, an arena: CLOAK SHIP does nothing
there (`player_cloak_set`, `0x004153EA`), where the cloak is a power-up's, and SPECTRAL SHIELDS is
passed over (`0x00414E92`). ECM has no such test and works in every game. In a co-op mission all
three work, and the views carry whether each pilot's ship is cloaked, as they do in an arena with
power-ups. The host treats a ship's cloak as its cloak device's only outside an arena, so the
power-up's cloak and the Shadow's never use up the device's charge, and never end when it runs out.

The HUD and scripting instruments read the displayed participant's charges from the snapshot.
Local input keeps its existing device timing and presentation. The rules and original addresses
are in [The devices](hud.md#the-devices).

## Combat hit feedback

**Improvement:** hits address HUD interference, camera shake, controller feedback and armour
quadrant markers to the struck pilot. A headless host emits these effects in simulation order,
labelled with the participant's admission, ship reference and game tick. A presentation consumer
checks its current binding before applying an effect. A respawn or slot reuse invalidates
delayed feedback for the previous ship or participant.

The local game applies the same effects at their existing points in the damage routine. The
host's feedback sink only receives presentation events. Damage calculations and mission
notifications still run on the simulation side.

A network game's host keeps each step's effects for each pilot (`Arena.feedback`) and sends them
to that pilot's connection alone, as `hit_feedback` messages (`wire.Feedback`): the tick, the
ship they are for and the effect. The client shows each by the code single player shows it by
(`HitFeedback.Addressed.present`), unless the host has replaced the ship since. So a joined pilot
gets the camera's shake, the controller's pushes and effects, the display's interference, the
armour quadrant's flash, Betty's warning, the hull's sounds and the lines said to that pilot: the
missile warnings, the kill remarks and the friendly-fire warnings. The controller also rumbles
for the pilot's own guns and afterburner, through the same force feedback.

Hull impacts use the same recipient checks. The host keeps the struck pilot's sound cooldown and
sends the positional impact to other bound ships within the sound's range. The recipient places
the sound using their camera.

A client never tests its copies of the host's shots for hits. The host sends each hit as an
impact: the shot, where it struck, and whether it struck a shield, a hull or a component, a part
of an object that lists them, such as a station, a capital ship or a rock. The client ends its
copy of the shot there and shows what single player shows: the shield's flare, the hull's sparks,
or a component's sparks, or a Huge Gun's fireball (`guns.showImpact`). The client doesn't know the
face a shot crossed, so a component's sparks fly back along the shot's path.

A client doesn't test collisions either. When a pilot's ship knocks into something and its
shield takes the knock, the host sends the shield's flare to every client, which shows it as
single player does (`collision.knockFlare`).

Co-op taunts, missile warnings, kill remarks and friendly-fire warnings follow the affected
pilot's binding. The host keeps each warning's state and runs the `radio_say` hook. The receiving
radio applies the checks and deadlines for each type of line. See [Radio remarks](radio.md#remarks)
and [Friendly fire](orders.md#friendly-fire).

A co-op mission whose crew is lost ends 600 ticks after the last pilot's loss, for every pilot
at once (`main.crewLossComplete`). In the original each machine ends its own mission: the last
pilot lost watches the end for 600 ticks (`0x0049267E`), and a pilot already watching the others
leaves as soon as every pilot slot is exploding, ejected or sent off (`mission_frame`).

Every float the host rounds into a wire integer goes through `wire.roundWithin`, which gives 0
for a value that is not a number and the nearer end for one out of range.

In co-op the host records each pilot's mission ending. A friendly-fire recall waits for the
bound ship's priority order to finish. Replacing the ship or leaving the session cancels a
pending recall. Once the ship is sent off, its pilot keeps the outcome until the next mission.
The other pilots can keep flying. See [Friendly fire](orders.md#friendly-fire).

## Kill credit

`explode_kill_credit` (0x00408500) calls `kills_add` (0x004B14F0) before the radio remark.
The original adds the award to the pilot's row. It also increments the local mission tally
once per destruction in campaign missions 0 to 27. OpenReliant reads this rule from the
installed mission record (`counts_kills`).

**Improvement:** the host credits the admission and ship that owned the last damage source.
Co-op pilots get credit even when their channels are closed or the host has no radio.
The cockpit skull and the existing `hud.kills` script field show the displayed pilot's total.
A replacement ship keeps both counts. At the start of a co-op mission, the pilot's own profile
supplies the starting rank, campaign tier, kills, awards and mission records (`WinMain`, 0x004A99CC).
Each pilot sends its kills over the campaign as it finishes the briefing, as `net_send_my_index`
(`0x004B9BC0`) does. The host counts on from there, so the cockpit and every pilot's standings show
the same total. The debrief writes the pilot's new record to the profile. Replaying restores the starting record
for that attempt.

### Arena scores

The original compares the pilots' teams at 0x0040858E. When a player's ship starts exploding,
it records the death at 0x00408866 before checking who gets the kill. Each machine reports
its local pilot's totals in message 0x3B (0x004B9F20).

**Improvement:** the host scores the destruction for every bound pilot. A hostile ship or a
pilot's ship qualifies if it is a fighter, Kamov, Kurgan or Gurevich. The component hull path
also credits a Kurgan, Antanov or Gurevich. Free-for-all ignores team assignments. In a team
game the attacker needs a team, and a bound victim must belong to a different team. The victim
still records a death after friendly fire, an environmental loss or a hit from a departed pilot.
Only an assigned pilot contributes to a team's totals.

Starting an arena round clears individual and team scores and keeps the pilots' assignments
(`mp_arena_init`, 0x004AE860). Respawning preserves scores. A team keeps its score while any
member remains, including a pilot waiting for a ship. When its last pilot leaves or changes
teams, both team totals return to zero (`mp_reset_team_tallies`, 0x004B15E0).
The [Uber blast](effects.md#the-uber-explode) can also award a kill for a teammate. Its host
notice carries the owner and victim admissions and the scoring tick. Session delivery and pilot name lookup
are tracked in [#954](https://github.com/OpenReliant/openreliant/issues/954).

Hold **Display Kills** to see the flight standings. As in the original, a campaign's standings
leave out the deaths, which only an arena counts. The rows follow `mp_draw_scoreboard`
(0x004AF650), which sorts by kills and then by fewest deaths. Exact ties stay in pilot slot
order. The panel uses the installed arena sprites and shows rank, pilot, kills, deaths and
ping. OpenReliant reports each pilot's measured round trip to the host. The client checks
that each name belongs to the same admission as the score. The table fits complete rows to the
HUD scale and the available screen height. When more rows are available, use the mouse wheel or
Page Up and Page Down while holding Display Kills.

The original sizes the arena wall around the map's scenery and spawn markers
(`arena_frame`, 0x004AEB50). The host applies the inward push and damping to ships that
cross the wall. It places ships that stray beyond 1.2 times the radius at 1.01 times the
radius, where the push can bring them back in. Gun bolts end at the wall except for turret
flak, which has its own burst. Clients show the wall ripple, blue sparks and the impact sound.

Order 121 protects a spawning fighter for 300 ticks. The fighter remains targetable, but
collisions, damage, flight controls and pickups are blocked during the spawn. The pilot sees
the original camera swing and the ship appears through the moving clipping plane. Other
pilots see the same sweep at the same age, including when they join while a ship is appearing.

Stock arena fighters use the original spin-out style (`explode_ship_init`, 0x004086F0).
When the order reaches its last frame, the host sends the dying fighter's place and velocity
before making its replacement (`explode_ship`, 0x00408A60). Clients use the shared blast,
mesh cutting and debris effects, which can continue playing after the new ship appears.
The original debris uses a scene mesh and its own flight record (`debris_add`, 0x00472700).
The fragments are visual and have no collision or damage rules.

### Stock arena rules

The six stock arena records pair each mission in `dm_scenarios` (0x0050C790) with its rules
and English lobby text. The lobby prefers the installed language strings. The records also
hold the Dark Reign targeting delay, the Tag Bomb fuse and the three role bonuses. Both host
paths use these defaults. The original lobby reads the name, description and team help IDs at
offsets 0, 2 and 4 of each record. It clears the team option when byte 0x0C is zero
(0x0044CB30), as it is for Nuclear Threat and Vampires. The host keeps the live state of the match,
including who carries the bomb.

### Asteroid Field

Asteroid Field is the first entry in `dm_scenarios` (0x0050C790). Mission 85 creates thirty
rocks, eight spawn markers and nine random pickups. Its startup script gives two groups of
rocks their slow and medium spins, then calls `ResetToSpawnPositions`. The scenario table
provides no special scoring or round-end callback. OpenReliant uses the common arena score
and spawn rules, with a host snapshot of the rocks' orientation and visibility.

Every scenario has the random power-ups its map places, Nuclear Threat's among the beacons too:
`pickup_frame` (`0x004B24A0`) hands one out whatever the scenario, and `mp_can_take_powerup`
(`0x004B2DC0`) refuses only the Shadow and the vampires. OpenReliant keeps one round of them for
the arena (`Objects.arena_powerups`), beside the scenario's own state.

The pickup pass checks contact in pilot and object order and requires at least two pilots.
`mp_arena_prepare_pickups` (0x004B1760) builds cumulative odds from the ten weighted records
in `mp_powerup_rules` (0x0050C508). Each pilot holds one effect. Fuel, repair and
countermeasures take effect on contact, then show for two seconds. The cloak, temporary
invulnerability and the three control and shield penalties also take effect on contact.
Mines and Screamers wait for Launch Missile. The pickup reappears when the effect expires,
the pilot uses it, or the ship is destroyed or leaves.

The repair (`powerup_repair_ship`, `0x004B1E80`) fills each quadrant of the shields to six times
the type's `shield_power`, sets each quadrant of the armour to six times its `armor_class` less 1
(`0x004DC404`), works the armour's conditions out again and lets the ship's smoke go, its level
back to none. The fuel (`powerup_refuel_afterburner`, `0x004B20B0`) adds a quarter of a full tank
(`0x004DC3D4`), up to full. The countermeasures add three, and the shield penalty empties all
four shields.

The host applies those rules to its simulated ships. The client gets the map's pickup mask,
the active mine slots and its own power-up. Mine ownership follows the admission and ship
that placed it. Team play uses four colours and the scenario's stock team flag. The host copies
the lobby teams at launch (`mp_arena_init`, `0x004AE860`). A team kill counts as a death and awards
no ordinary frag. A team keeps its tally until its last pilot leaves (`mp_player_departed`,
`0x004B6890`). A pilot who joins an arena in progress gets the least populated team.

The Dark Reign tower skips the relay carrier's whole team on its next target choice
(`0x004B3ED3`). Picking up the relay also cancels an active shot at its new carrier
(`0x004B3F70`). The team panel orders occupied teams by most kills, then fewest deaths.
The target brackets and both panels use the same badge table at `0x0050C31C`.

**Improvement:** if a beacon, the relay or the tower is gone, the host logs it once a round and
leaves the objective out of its views, and the pilots fly on. A client leaves a missing relay or
tower out the same way.

**Fix:** when the Shadow kills a pilot, `shadow_killed_pilot` (`0x004B4B30`) formats string
`0x2E6`, which is only "the Shadow killed", so the original's message shows no names. OpenReliant
uses `0x2DE`, "%s the Shadow killed %s %s", with the Shadow's name, the pilot's and the bonus.

### Six Beacons

Nuclear Threat is the second stock arena in `dm_scenarios` (0x0050C790). Its map has six
beacon pickups, six placement markers and a gate. The host selects the rules after loading
a map. Selection uses the object types, so another map can use the same rules.

Two admitted pilots are enough to start collecting. A ship picks up a beacon when the distance
between their centres is less than their combined radii (`pickup_frame`, 0x004B24A0).
If two ships reach it in the same tick, the first pilot in slot order gets it. An exploding
or respawning ship cannot collect. The pickup delay expires 100 ticks after the explosion ends.
A lone pilot who touches a beacon sees the waiting message (0x5B9).

The sixth pickup announces the carrier (0x2EB). The blast fires when that pilot comes within
2,500 units of a gate, including the boundary (0x004B19D2, 0x004B32C0). It starts at the
first gate's position and orientation, lasts 1,000 ticks and uses 22 percent of the arena
radius. The launch announces the pilot (0x300) and puts all six beacons back into play.
Clients draw the native Uber blast and shockwaves from the blast's start tick, centre and
size. Pilots joining during the blast see it at its current age. The host applies its
damage and awards the kills.

A pilot who dies or leaves drops their cargo beside their ship. The host keeps running the
round when the pilot's death camera finishes. Drops cycle through the six
world axes at 0.8 times the ship's radius. At reset, each beacon takes the first marker clear
of the other beacons. If every marker is occupied, it stays where it is. Every 50 ticks the
host checks for loose beacons less than 500 units inside the arena boundary or beyond it and places
them again. Every 25 ticks it checks that six objectives are accounted for.
Both checks run before collection and gate contact. The host keeps one record per beacon
for loose and carried states, so it can repair the map without reconciling separate clients'
carried counts.

**Improvement:** the host determines pickup, loss and gate contact from its simulated ships.
Each drawn arena frame captures the six pickups and their carriers. A viewer joining mid-round
can read each pilot's count from its first snapshot. The count belongs to the original ship
and admission, so a replacement in the same slot starts with its own count. See
[Six Beacons target count](hud.md#six-beacons-target-count).

Both host paths bind mission 82 from the installed game and run its script on the host. Its
`ResetToSpawnPositions` command (`0x004591B0`) selects the arena rules. The host builds each
admitted pilot's fighter and chooses a free spawn marker (`0x004AF1D0`). A pilot's first ship
in a round goes to the marker with their slot's number: `mp_arena_init` (`0x004AE860`) sets a
flag (`0x005DAE50`) for it, which the first spawn clears. Later spawns take a free marker at
random. A marker is free when no pilot's ship is nearer than 1.2 times the sum of that ship's
radius and the new ship's. The ship starts with half its afterburner fuel and empty missile
racks.

`mp_arena_init` (0x004AE860) copies the lobby's AI Turrets and Target Players settings into the round.
With AI Turrets off, `multiplayer_list_spawns` (0x004AF5C0) disables guns on non-player objects
during the initial scan. With it on, the mission's gun settings are used. The Dark Reign tower's
scenario weapon is controlled separately. `order_deathmatch_respawn_effect_init` (0x004B0DB0)
sets each new fighter's targetable flag from Target Players. The flag stays in place after the
effect ends. Mode rules can still change it, as Hunt the Shadow does when the role changes hands.
The host sends each fighter's current flag to clients.

The client loads the arena scenery and reads beacon positions and carriers from the host.
The shared HUD uses installed strings for collections, launches and blast kills, with English
fallbacks. Only the scorer sees the bonus on the kill line. A pilot joining during a pause
gets the frozen objective state, cockpit readings and last sampled pings. The cockpit clock
uses the same 101 ticks per displayed second as the host (`tick_timer`, 0x004827C0).

**Improvement:** a returning pilot uses a free marker if another ship occupies the preferred
one. When every marker is occupied, a destroyed pilot waits for space while the other pilots
continue flying. An unsuccessful new admission leaves the round's roles alone.

### Random arena power-ups

Random power-ups (type 0x8C) have three rotating rings. Six Beacons pickups (0x8E) and the
gate (0x8D) have none. Each ring is a 1400 by 1400 square with the additive texture
`dmpowerup128-2` (0x004B1D10). The rings share a centre halfway between the first two points
in the first model part's first point list. A replacement model can move the rings by moving
those points. A model without both points shows no rings. The three squares start in different
planes and turn 0.052 radians per mission tick. They follow the pickup when it moves and
disappear while it is disabled (0x004B18E0).

## Co-op recalls

The host runs the normal flight controls for 300 ticks while the recall line plays, then mixes
steering toward each affected pilot's launch carrier for 700 ticks (`order_friendly_fire`,
`0x00474F20`). The rest of the wing sees the ship leave. Carrier recall and crew abort show the
affected pilot the stock Reliant or Yamato landing on their own copy of the scene. Ordinary
friendly fire, including the script's `FriendlyFire` command, ends with the ship jumping away.
The host keeps running the shared mission without moving the carrier into the cutaway.

## A crew that waits

A co-op mission takes no new pilots, so one that nobody flies any more ends the session at once
(`Host.pump`), and a dedicated server opens its lobby again (`dedicated.run`). Before, it flew the
mission on alone, out of reach.

The host waits `crew_wait`, three minutes, for a pilot who holds an otherwise ready crew
(`Host.crewHeld`, `Host.hurryDebrief`): in a dedicated host's waiting room and at the briefing
that pilot is then removed, and at the debrief counts as ready, and a lead who is not at the host
has the choice made after as long again. OpenReliant's: the original's session screens have the
host at them, who can drop a pilot.

A pilot who is done with the briefing waits in the lobby, which shows READY beside each pilot who
is done (`Host.showsReady`).

## The player's rules for every pilot

The original checks `player_index`, the pilot at its own machine, where a rule concerns the
player's ship. The host runs the rules for every pilot, so it applies each of these to every
pilot's ship (`Objects.flownByPlayer`):

- A player's ship does a quarter of the collision damage to a friendly object (`collision_damage`,
  `0x00465CA0`, [Simulation loop](loop.md)).
- A ship that a pilot has hurt badly calls a wingman to fight that pilot (`fight_call_for_help`,
  `0x00409D10`, [Maneuvers](maneuvers.md)).
- A pilot's ship that is lost or ejects gets no wingman's last words or ejection line
  (`radio_ship_lost`, `0x00456CF0`, `radio_wingman_ejected`, `0x00456D80`, [Radio](radio.md)).
- Moose warns the pilot an ion cannon charges at, and only that pilot (`order_fire_ion_cannon`,
  `0x0040D210`, [The ion cannon](ion-cannon.md)).
- The jump drive, warp and gates follow the player's rules ([Jump](jump.md#in-a-network-game)).

The other places that compare a ship with `Objects.player` are about what the pilot at this
machine sees and hears: the camera, the display, the sounds and the controller. The comms window
is the pilot's own too: the host does what a pilot chooses in it for that pilot's ship
([The menu](radio.md#the-menu)), and the wingmen's commands pick from the ships no pilot flies.

Single player is the case with one player, running the same simulation and presentation paths.
