# Network messages

This page lists the original's network messages: how it frames them, when it sends them, the
fields of each, and what OpenReliant sends in its place.

OpenReliant follows the original's messages and their flow: a pilot asks for a slot and the host
gives it one, a pilot sends its ship and its team, says it is ready, asks to jump, land or eject,
and the host answers as the original's host does. Its messages (`wire.Message`) take the original's
names where they do the same work, such as `set_player` for `DPIMESSAGE_SETPLAYER`.

The protocol under them is modern and OpenReliant's own, with nothing of DirectPlay. Connections
are encrypted UDP through GameNetworkingSockets, with reliable and unreliable messages and
connections through a directory or a relay ([Multiplayer transport probe](../port/transport-probe.md)).
The host flies every ship and decides every hit ([Players](players.md)), so the original's messages
that let each pilot fly its own ship and run its own copy of the mission have no counterpart. Nor do
DirectPlay's own services, such as its system messages, its host migration and its chat.

## Framing

The original sends its messages through DirectPlay. A packet holds one or more messages, packed
bit by bit (`net_write_bits`, `0x004B9830`). Each message starts with its number in 7 bits, and
number 0, `DPMESSAGE_END`, ends the packet. The numbers name entries of `net_message_names`
(`0x0050CA94`): the session's messages, `DPIMESSAGE_`, are 1 to `0x1B`, and the flight's,
`DPGMESSAGE_`, are `0x1C` to `0x4F`.

Values are unsigned unless the table says otherwise. A signed value (`net_read_signed_bits`,
`0x004B6F40`) carries its sign in its top bit. A slot is an index into the object array, and a
pilot is a pilot slot, 0 to 7.

Each pilot has two outgoing buffers. `net_message_start` (`0x004B9920`) starts a message in the
first or, with flag 1, the second buffer of a pilot, or of the local player's slot with flag 2.
`net_begin_message` (`0x004B9B40`) and `net_finish_message` (`0x004B9B80`) write a session message
into a shared buffer and send it at once. `net_send_buffers` (`0x004B99B0`) sends every pilot's
buffers and empties them.

`net_receive` (`0x004B9670`) takes each waiting packet from DirectPlay. A system message, such as a
pilot leaving, a new host, a chat line or a new name, goes to `net_handle_system_message`
(`0x004B6A80`). The rest go to `net_receive_game_message` (`0x004B6F80`), which reads messages until
`DPMESSAGE_END`. While no mission is loaded, it drops the rest of the packet at the first flight
message. An unknown number fails the assert "Bad DPMessage number".

## Update rounds

`net_update_frame` (`0x004BBEF0`) runs every 5 timer ticks. It sends pings (`net_ping_frame`,
`0x004BBE80`), and runs a round of updates every `net_update_interval` ticks (10) while other
pilots are in the session and the local ship isn't landing. A round:

1. Sends the local ship's `POSITION`, at most every interval (four intervals outside a multiplayer
   mission, and never more than 100 ticks), unless the ship is exploding, disabled, ejected, sent
   off or in an order of high priority.
2. Sends `MISSILEPOSITION` for each of the local ship's missiles that is after a pilot's ship.
3. Sends every object's queued updates (`GameObject.net_updates`, up to 20 each, `net_update_slot`)
   through `net_update_send` (`0x004BBA00`) and empties them. The updates are `CREATEBULLET`,
   `SUBOBJHIT`, `SUBOBJSTRENGTH`, `SHIELDHIT`, `SHIELDSTRENGTH` and `MISSILEPOSITION`.
4. Sends `POSITION` for the other objects this machine owns (`mp_object_locally_owned`), in turn
   from where the last round stopped. It skips stand-ins, disabled objects, debris, mines, objects
   in an order of high priority, objects being scooped, the ship the director's camera tracks and
   objects more than 1,000,000 units from every live pilot (squared, `0x004DC964`). It stops when
   the pilots' buffers would pass `0x640` bytes.
5. Sends the buffers (`net_send_buffers`).

## The messages

| Number | Name | Fields | Sender | What the receiver does | OpenReliant |
| --- | --- | --- | --- | --- | --- |
| 0 | `DPMESSAGE_END` | none | every packet | Stops reading the packet | The transport's message boundaries |
| 1 | `DPIMESSAGE_START` | action (5) | `net_send_start` (`0x004B9C40`), the host | Runs the debriefing's or the lobby's action | `debrief` |
| 2 | `DPIMESSAGE_SETPLAYER` | `player_index` (4), and in co-op the pilot count (4) | `net_send_set_player` (`0x004BA610`), the host | Takes its slot; in co-op also sets the players (`script_set_players`) | `set_player` |
| 3 | `DPIMESSAGE_READY_TO_START` | stage (5) | `net_mark_ready` (`0x004BA1D0`) | Marks the sender ready | `ready_to_start` (true) |
| 4 | `DPIMESSAGE_UNREADY_TO_START` | stage (5) | `net_mark_unready` (`0x004BA240`) | Marks the sender not ready | `ready_to_start` (false) |
| 5 | `DPIMESSAGE_GAMEINDEX` | `player_index` (9) | none | Sets `player_index` | none |
| 6 | `DPIMESSAGE_REQGAMEINDEX` | none | `net_send_req_game_index` (`0x004B9CC0`), a joining pilot | The host finds a free slot ("A free craft can't be found"), sends `SETPLAYER`, binds the pilot and shows that it joined | `req_game_index`, with the protocol revision |
| 7 | `DPIMESSAGE_REQMISSPEC` | none | `net_send_req_mission_spec` (`0x004BA1B0`) | The host answers with `SENDMISSSPEC` | none: the roster carries the mission |
| 8 | `DPIMESSAGE_SENDMISSSPEC` | call sign (`0x100`), session name (`0x640`), mission (8) | `net_send_mission_spec` (`0x004BA2D0`), the host | Takes the selected mission | `roster`; `campaign_next` for the next co-op mission |
| 9 | `DPIMESSAGE_SENDEXTRAMISSSPEC` | `jump_ready` (`0x800`), pilot pool (`0x20`), alpha pilots (`0x60`) | `net_send_extra_mission_spec` (`0x004BA310`), the host | Takes the campaign's shared state | `campaign_result`, with the checkpoint |
| `0x0A` | `DPIMESSAGE_REQWORLDSTATE` | none | `net_send_req_world_state` (`0x004BAC10`), a late pilot | The host answers with `SENDWORLDSTATE` | none: the host sends every pilot the views |
| `0x0B` | `DPIMESSAGE_SENDWORLDSTATE` | the arena's state (`net_send_world_state`) | `net_send_world_state` (`0x004BAC30`), the host | Frees the old state (`mp_world_state_free`), takes the new one and runs the scenario's resync (`dm_scenario_resync`) | `view` and `scenery` |
| `0x0C` | `DPIMESSAGE_sPING` | pilot (4) | `net_send_ping` (`0x004BA360`) | Answers with `cPING` | The transport's round trip |
| `0x0D` | `DPIMESSAGE_cPING` | pilot (4) | `net_send_ping_reply` (`0x004BA3E0`) | Notes the round trip (`net_ping_sample`) | The transport's round trip |
| `0x0E` | `DPIMESSAGE_SYNC_START` | value (8) | `net_send_sync_start` (`0x004BA450`), the host | Sets the start flag | `flight_ready` from each pilot; the `roster` holds the flight at its first step (`loading`) until every pilot has sent it, or for 60 seconds |
| `0x0F` | `DPIMESSAGE_SENDLOADOUT` | pilot (4), loadout (`0x2A0`) | `net_send_loadout` (`0x004BA490`) | Takes the pilot's loadout | `briefed` |
| `0x10` | `DPIMESSAGE_NEWHOST` | host pilot (3), value (32) | `net_send_new_host` (`0x004BA670`) | Takes the new host | none: the host doesn't change |
| `0x11` | `DPIMESSAGE_SENDMYINDEX` | pilot (4), kills (32) | `net_send_my_index` (`0x004B9BC0`) | Binds the pilot to its slot | `set_player`, and `briefed` with the kills |
| `0x12` | `DPIMESSAGE_REQPLAYERSHIP` | none | `net_send_req_player_ship` (`0x004B9D00`) | Answers with `SENDPLAYERSHIP` | none: the roster carries each ship |
| `0x13` | `DPIMESSAGE_SENDPLAYERSHIP` | pilot (4), ship type (4) | `net_send_player_ship` (`0x004B9D20`) | Remakes the pilot's ship and pushes order `0x65` | `send_player_ship` |
| `0x14` | `DPIMESSAGE_WHOISHOST` | none | `net_send_who_is_host` (`0x004B9CE0`) | The host answers with `NEWHOST` | none: a pilot connects to the host |
| `0x15` | `DPIMESSAGE_AREYOUREADY` | none | `net_send_are_you_ready` (`0x004B9D60`), the host | Answers with its readiness | `roster` |
| `0x16` | `DPIMESSAGE_KICKOUT` | none | `net_send_kick_out` (`0x004B9D80`), the host | Sets the kicked-out flag | `wrong_protocol`, or the host closes the connection |
| `0x17` | `DPIMESSAGE_IAMDEAD` | none | `net_mark_campaign_out` (`0x004B9DA0`) | Sets lobby flag 2 for the sender | `i_am_dead` |
| `0x18` | `DPIMESSAGE_REQTEAMCOLOUR` | none | `net_send_req_team_colour` (`0x004B9DF0`) | The host answers with `SETTEAMCOLOUR` | none: the roster carries each team |
| `0x19` | `DPIMESSAGE_SETTEAMCOLOUR` | team (4) | `net_send_team_colour` (`0x004B9E10`) | Takes the pilot's team | `set_team_colour` |
| `0x1A` | `DPIMESSAGE_REQINMAINGAME` | none | `net_send_req_in_main_game` (`0x004B9E40`) | Answers with `SETINMAINGAME` | none |
| `0x1B` | `DPIMESSAGE_SETINMAINGAME` | in flight (1) | `net_send_in_main_game` (`0x004B9E60`) | Sets lobby flag 4 and resets the pilot's ping | `roster` |
| `0x1C` | `DPGMESSAGE_LANDING` | none | `net_send_landing` (`0x004BA2B0`) | Gives permission to land, or ends the mission | `landing` |
| `0x1D` | `DPGMESSAGE_POSITION` | slot (10), sequence (7); controls (1), place (2), orientation (1) and set at once (1), each with its signed values | `net_send_position` (`0x004BB2D0`) | Takes the object's state, unless it shows the object itself | `input` from a pilot; `view`, `own_flight` and `mirror` from the host |
| `0x1E` | `DPGMESSAGE_CREATEBULLET` | slot (9), gun mode (6), blind fire (1), rounds (8), charge (8); with blind fire, its target (9) and part (6) | `net_update_send`, queued by `net_queue_fire` (`0x004BA780`) | Fires the ship's guns (`object_fire_guns`) | `projectiles` |
| `0x1F` | `DPGMESSAGE_CHAFF` | slot (9), owner (4), missile (8) | `net_send_chaff` (`0x004B9ED0`) | Drops a countermeasure | `weapon_order`, then `projectiles` |
| `0x20` | `DPGMESSAGE_SUBOBJHIT` | slot (9), attacker (9), part (8), damage (16) | `net_update_send`, queued by `net_component_damage` (`0x004BA810`) | Damages the part | `combat` |
| `0x21` | `DPGMESSAGE_SUBOBJSTRENGTH` | slot (9), part (8), armour (7, `0x7F` for destroyed) | `net_update_send`, queued by `net_queue_subobj_strength` (`0x004BA8B0`) and `net_queue_subobj_destroyed` (`0x004BA980`) | Sets the part's armour | `mirror` |
| `0x22` | `DPGMESSAGE_SHIELDHIT` | slot (9), attacker (9), mask (8), then 7 bits for each set quadrant: shields 0 to 3, armour 4 to 7 | `net_update_send`, queued by `net_quadrant_damage` (`0x004BA9F0`) | Damages the quadrants | `combat` |
| `0x23` | `DPGMESSAGE_SHIELDSTRENGTH` | slot (9), attacker (9), then each of four quadrants' shield (7) and armour (7) | `net_update_send`, queued by `net_queue_shield_strength` (`0x004BAA80`) | Sets the quadrants | `view` |
| `0x24` | `DPGMESSAGE_MISSILEPOSITION` | missile (8), place (`0x60`) | `net_send_missile_position` (`0x004BA7C0`) and `net_update_send` | Moves the missile | `projectiles` |
| `0x25` | `DPGMESSAGE_JUMPOUT_REQ` | none | `net_send_jump_out_request` (`0x004BAAC0`) | Marks the sender ready to jump | `jump_out_req` |
| `0x26` | `DPGMESSAGE_WARPOUT_REQ` | none | `net_send_warp_out_request` (`0x004BAAD0`) | Marks the sender ready to warp | `jump_out_req`, which the host flies as a jump or a warp |
| `0x27` | `DPGMESSAGE_APP_PAUSE` | paused (1), reason (4) | `net_send_app_pause` (`0x004BAAE0`) | Pauses or resumes; the lowest pilot that paused keeps the pause | `roster` (`paused`), which only a LAN host sets |
| `0x28` | `DPGMESSAGE_ACT_SPHERE_HIT` | pilot (3) | `net_send_act_sphere_hit` (`0x004BAB30`) | Shows the arena's wall hit (`arena_wall_hit`) | `combat` |
| `0x29` | `DPGMESSAGE_SPAWNPOSITION` | none | none | Shows language string `0x59D` (`dm_scenario_spawn_notice`) | none |
| `0x2A` | `DPGMESSAGE_RESYNC_DMSCENARIO` | pilot (3) | `net_send_resync_dm_scenario` (`0x004BAEF0`) | The host answers with `DM_REQUEST_RESYNC` | none: the views carry the scenario |
| `0x2B` | `DPGMESSAGE_DM_REQUEST_RESYNC` | none | `net_send_dm_request_resync` (`0x004BAF20`), the host | Resyncs the scenario (`dm_scenario_resync`) and runs its handler | none |
| `0x2C` | `DPGMESSAGE_DM_SEND_RESYNC` | pilot (3), slot (9) | `net_send_dm_send_resync` (`0x004BAEB0`) | Resets the ship (`multiplayer_reset_ship`) | `view` |
| `0x2D` | `DPGMESSAGE_TAGBOMBOWNER` | carrier (4) and previous carrier (4), 8 for none | `net_send_tag_bomb_owner` (`0x004BAF40`) | Moves the bomb (`tag_bomb_set_carrier`) | `tag_bomb_notice` |
| `0x2E` | `DPGMESSAGE_TAGBOMBEXPLODES` | none | `net_send_tag_bomb_explodes` (`0x004BAF80`) | Sets the bomb off (`tag_bomb_detonate`) | `tag_bomb_notice` |
| `0x2F` | `DPGMESSAGE_IONCANNONROTATION` | value (32) | none | Reads the value and ignores it | none |
| `0x30` | `DPGMESSAGE_IONCANNONSTATE` | state (3) | `net_send_ion_cannon_state` (`0x004BAFC0`) | Cancels the shot for state 7 (`dark_reign_cancel_shot`) | `mirror`: the host runs the cannon |
| `0x31` | `DPGMESSAGE_DISEASED` | pilot (3), role (1) | `net_send_diseased` (`0x004BAFF0`) | Sets the pilot's role (`vampires_set_role`) | `vampires_notice` |
| `0x32` | `DPGMESSAGE_SETSHADOW` | pilot (4), 8 for none | `net_send_set_shadow` (`0x004BB030`) | Makes the pilot the Shadow (`shadow_assign`) | `shadow_notice` |
| `0x33` | `DPGMESSAGE_KILLEDBYSHADOW` | pilot (3) | `net_send_killed_by_shadow` (`0x004BB060`) | Counts the Shadow's kill (`shadow_killed_pilot`) | `shadow_notice` |
| `0x34` | `DPGMESSAGE_DEATHSPEWBEACONS` | pilot (3) | `net_send_death_spew_beacons` (`0x004BB090`) | Drops the pilot's beacons (`six_beacons_drop`) | `beacon_notice` |
| `0x35` | `DPGMESSAGE_DROPPEDCOMMSRELAY` | pilot (3) | `net_send_dropped_comms_relay` (`0x004BB0C0`) | Drops the pilot's relay (`dark_reign_drop`) | `view` |
| `0x36` | `DPGMESSAGE_TRIGGERNUKE` | pilot (3) | `net_send_trigger_nuke` (`0x004BB130`) | Sets the nuke off (`six_beacons_trigger_nuke`) | `beacon_notice` |
| `0x37` | `DPGMESSAGE_cSCRIPTSYNC` | pilot (3) | `net_send_script_sync` (`0x004BA410`) | Marks the pilot's script synchronised | none: only the host runs the script |
| `0x38` | `DPGMESSAGE_SYNC_SCRIPT_START` | value (8) | `net_send_sync_script_start` (`0x004BA520`), the host | Sets the start flag, as `SYNC_START` does | none |
| `0x39` | `DPGMESSAGE_AI_DECISION` | slot (9), delay (11), value (8), order (8); for Fight the target's slot (9) and part (8), the maneuver (5) and a word (11), else the target and data (`0xC0`) | `net_send_ai_decision` (`0x004BA560`) | Queues the order entry (`order_queue`) | `mirror` |
| `0x3A` | `DPGMESSAGE_HOJ` | slot (9), may spin (1), no ejection (1) | `net_send_hoj` (`0x004B9C70`) | Destroys the object (`object_destroyed`) | `mirror` |
| `0x3B` | `DPGMESSAGE_KILLS` | kills (32), deaths (32) | `net_send_kills` (`0x004B9F20`) | Adds the difference to the sender's tallies (`kills_add`, `deaths_add`) | `view` |
| `0x3C` | `DPGMESSAGE_PICKEDUP_OBJECT` | pilot (3), slot (9) | `net_send_picked_up_object` (`0x004BA0F0`) | Collects the pickup (`pickup_collect`) | `view` (`pickups`) |
| `0x3D` | `DPGMESSAGE_POWERUP_TRIGGERED` | pilot (3), power-up (4) | `net_send_powerup_triggered` (`0x004BA140`) | Uses the power-up (`powerup_use`) | `view`: the host uses power-ups |
| `0x3E` | `DPGMESSAGE_RESPAWN_PICKUP` | pickup (5) | `net_send_respawn_pickup` (`0x004BA180`) | Brings the pickup back (`pickup_enable`) | `view` (`pickups`) |
| `0x3F` | `DPGMESSAGE_ATTACKMYTARGET` | target (9, `0x1FF` for none) | `net_send_attack_my_target` (`0x004BA040`) | Says line `hud_001` and opens comms page `0x1A` | `attack_my_target`, which the host passes on |
| `0x40` | `DPGMESSAGE_BACKOFF` | target (9, `0x1FF` for none) | `net_send_back_off` (`0x004BA080`) | Says line `hud_002` and opens comms page `0x1A` | `back_off`, which the host passes on |
| `0x41` | `DPGMESSAGE_HELPMEOUT` | none | `net_send_help_me_out` (`0x004BA0C0`) | Says line `hud_003` and opens comms page `0x1A` | `help_me_out`, which the host passes on |
| `0x42` | `DPGMESSAGE_ECMACTIVE` | on (1) | `net_send_ecm_active` (`0x004BAB90`) | Sets the sender's ECM flag | `weapon_order`, then `view` |
| `0x43` | `DPGMESSAGE_SPECTRALSHIELDSACTIVE` | on (1), and when on the gun type (5) | `net_send_spectral_shields_active` (`0x004BABC0`) | Sets the sender's spectral shields | `weapon_order`, then `view` |
| `0x44` | `DPGMESSAGE_CLOAKACTIVE` | on (1) | `net_send_cloak_active` (`0x004BAB60`) | Cloaks the sender's ship (`object_set_cloak`) | `weapon_order`, then the cloak flag in the views |
| `0x45` | `DPGMESSAGE_PLAYEREJECTED` | slot (9) | `net_send_player_ejected` (`0x004BB160`) | Pushes Eject (order `0x1E`) | `player_ejected`, then `mirror` |
| `0x46` | `DPGMESSAGE_LAUNCHMISSILE` | slot (9); for a Kamov 4, 8, 9 and 6 bits, else the missile type (4), number (8), target (9) and part (6) | `net_send_launch_missile` (`0x004BB190`) | Launches the missile (`missile_launch`), or a Kamov's fighter (`launch_start`); in an arena fits one Screamer first | `weapon_order`, then `projectiles` |
| `0x47` | `DPGMESSAGE_SCRIPTSYNCREADY` | pilot (7) | none | Marks the pilot ready (`0x005DC604`) | none |
| `0x48` | `DPGMESSAGE_SCRIPTSYNCRESTART` | pilot (7), delay (8) | none | Restarts the script's sync after the delay (`0x005DC600`, `0x005DC608`) | none |
| `0x49` | `DPGMESSAGE_FRIENDLYFIRE` | whole crew (1) | `net_send_friendly_fire` (`0x004BB920`) | Sends the sender home for a friend destroyed, or every pilot for the crew's abort | The host's own mission end |
| `0x4A` | `DPGMESSAGE_RIPPERSYNC` | slot (9), point (4) | `net_send_ripper_sync` (`0x004BB290`) | Sets the sender's bit in the object's sync point | none: only the host runs the script |
| `0x4B` | `DPGMESSAGE_PROXMINE` | pilot (3), slot (9) | `net_send_prox_mine` (`0x004BB0F0`) | Places the mine (`powerup_place_mine`) | `scenery` (`mines`) |
| `0x4C` | `DPGMESSAGE_PLAYERGONE` | pilot (4) | `net_send_player_gone` (`0x004BB950`) | The removed pilot ends its mission (ending 9); the others drop it (`mp_player_departed`) | `pilot_notice` |
| `0x4D` | `DPGMESSAGE_PLAYERTARGET` | target (9, `0x1FF` for none), part (7, `0x7F` for none) | `net_send_player_target` (`0x004BB980`) | Sets the target of the sender's Multiplayer Control entry (`order_find_multiplayer_control`) | `input` |
| `0x4E` | `DPGMESSAGE_NOVACANNONFIRED` | pilot (3), charge (32) | `net_send_nova_cannon_fired` (`0x004BB9C0`) | Fires the pilot's Nova Cannon (`nova_release`) | `projectiles` |
| `0x4F` | `DPGMESSAGE_DROPPICKUP` | slot (9) | `net_send_drop_pickup` (`0x004BAF90`) | Drops the pickup (`pickup_drop`) | `view` (`pickups`) |

Five messages have a receiver but no sender in the executable: `GAMEINDEX`, `SPAWNPOSITION`,
`IONCANNONROTATION`, `SCRIPTSYNCREADY` and `SCRIPTSYNCRESTART`.

## OpenReliant's own messages

These have no counterpart in the original:

| Message | What it carries |
| --- | --- |
| `wrong_protocol` | The host's refusal of a pilot whose protocol revision differs |
| `finished`, `received_final` | The last view of a flight, and the pilot's receipt of it |
| `leave` | A pilot leaving; the original learns this from DirectPlay |
| `flight_press` | A pilot's flight presses, sent reliably |
| `call_sign` | A pilot's new name; the original renames the DirectPlay player (`mp_set_player_name`) |
| `chat_request`, `chat_line` | Chat through the host; the original sends DirectPlay chat (`net_send_chat`) |
| `comms_choice` | A pilot's choice in the comms window that the host does for the pilot's ship; each of the original's machines did its own pilot's |
| `uber_kill` | A kill by an Uber Explode's blast |
| `wreck` | A pilot's ship's wreck |
| `campaign_seat` | A co-op pilot's seat for the mission |
| `campaign_line` | A radio line of the mission's script, for the pilots it reaches |
| `pilot_page` | More pilot slots for the view |
| `debrief_choice` | A pilot's choice on the debriefing screen |
| `campaign_end` | The end of the co-op campaign |
| `campaign_movie`, `campaign_movie_done` | A campaign movie, and a pilot finishing it |
| `mission_music` | The mission's music |
| `commands` | Every pilot's command as the host flew it |
| `hit_feedback` | What happened to a pilot's own ship |
| `gates_page`, `jump_page` | What the gates' tunnels and the ships' jumps show |

Where the host refuses a pilot because a co-op mission is under way or the session is full, or drops
one for lag, the transport's close carries the reason (`transport.Reason`), and the pilot's client
shows it.
