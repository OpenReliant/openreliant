//! A pilot on the connection screen, then in the dedicated host's arena.
const std = @import("std");
const engine = @import("openreliant").engine;
const game = engine.game;
const math = engine.surrender.math;
const Presentation = @import("scripting").Presentation;
const session = @import("session.zig");
const Resolve = @import("resolve.zig");
const identity = @import("identity.zig");
const flight_input = @import("flight_input.zig");
const wire = @import("wire.zig");
const log = std.log.scoped(.network_graphical);
const MultiplayerMenu = game.hudoptions.multiplayer;
const stock = @import("stock_arena.zig");
const FlightChat = @import("flight_chat.zig");
const FlightFrame = @import("flight_frame.zig");
const ChatBudget = @import("chat_budget.zig");
const Graphical = @This();
const Connection = game.interface.Connection;
const combat_messages_per_frame = 8;
const messages_per_frame = combat_messages_per_frame + wire.ordnance.Page.pages;
/// The most messages a frame reads that leave it nothing to do (`Client.Event.taken`): the
/// host's state of the pilot's own ship and its echo of the pilots' commands, three every two
/// steps. Sixteen cover a frame a tenth of a second long.
const quiet_messages_per_frame = 16;
const FlightNotice = union(enum) {
    beacon: wire.BeaconNotice,
    uber_kill: wire.UberKillNotice,
    tag_bomb: wire.TagBombNotice,
    shadow: wire.ShadowNotice,
    vampires: wire.VampiresNotice,
    pilot: wire.PilotNotice,
    chat: wire.ChatLine,
};

// net_handle_system_message (0x004B6A80) posts 0x3B7 on session loss in flight.
const host_left: Connection.Label = .stringOr(0x3B7, "The host has left the game");
// pause_session_lost (0x0048E370) uses 0x5F1 for a failed connection.
pub const connection_lost: Connection.Label = .stringOr(0x5F1, "The connection to the host was lost");
const could_not_connect: Connection.Label = .stringOr(0x569, "Could not open the connection");
const no_address: Connection.Label = .stringOr(0x563, "Could not connect to other machine");
const invalid_address: Connection.Label = .stringOr(0x565, "Invalid IP address");
const wrong_protocol: Connection.Label = .stringOr(0x3C4, "Host has a different version of the game");
const dropped: Connection.Label = .stringOr(0x417, "The host has kicked you out!");

client: ?session.Client = null,
resolving: engine.web.Download(Resolve) = .{},
pending_call_sign: wire.CallSign = .{},
hosted: ?*session.LocalGame = null,
roster: [wire.slots]?wire.Roster.Pilot = @splat(null),
flight: ?*FlightFrame = null,
/// The ship type whose cockpit the local cockpit model was loaded for.
cockpit_kind: ?engine.game.gameobj.Type = null,
ending_pending: bool = false,
notices: [game.hud.Messages.capacity]FlightNotice = undefined,
notice_count: usize = 0,
lobby_notices: Connection.Lobby.History = .{},
lobby_notice_budget: ChatBudget = .{},
debrief_notices: Connection.Debrief.History = .{},
chat: FlightChat = .{},
flight_history: MultiplayerMenu.History = .{},
pause_menu: MultiplayerMenu.State = .{},
menu_open: bool = false,
session_lost: ?Connection.Label = null,
pause_players: [wire.slots]?MultiplayerMenu.Player = @splat(null),
pause_name: [64]u8 = undefined,
last_camera: ?game.camera.Place = null,
wrecks: [2 * wire.slots]wire.Wreck = undefined,
wreck_count: usize = 0,
combat: [combat_messages_per_frame * wire.Combat.max]game.guns.FlightEffect = undefined,
combat_count: usize = 0,
campaign_lines: [game.radio.queue_size + game.radio.report_count]wire.CampaignLine = undefined,
campaign_line_count: usize = 0,
/// What the host said happened to the pilot's own ship since the last frame, for the flight to
/// show (`FlightFrame.presentFeedback`).
feedback: [32]wire.Feedback = undefined,
feedback_count: usize = 0,
campaign_result: ?wire.MissionView = null,
finishing_campaign: bool = false,
coop_rank: game.gameflow.Rank = 0,
stick: [2]i16 = @splat(0),
standings: ?game.hud.standings.InFlight = null,
/// The host's invite as the lobby and the clipboard take it, and until when the lobby says it
/// was copied.
invite_text: [Connection.max_target + 1]u8 = undefined,
invite_copied_until: i64 = 0,

/// How long the lobby says the invite was copied.
const invite_copied_us = 3 * std.time.us_per_s;

pub fn start(pilot: *Graphical, io: std.Io, target: []const u8, screen: *Connection, name: *const wire.CallSign) void {
    if (pilot.client != null or pilot.hosted != null or pilot.resolving.busy()) return;
    const call_sign = wire.lobbyName(name.slice());
    if (!std.mem.startsWith(u8, target, identity.Invite.prefix) and
        !std.mem.startsWith(u8, target, identity.DirectoryInvite.prefix) and
        !std.mem.startsWith(u8, target, identity.RendezvousInvite.prefix) and
        (session.directAddress(target) catch null) == null)
    {
        const job = Resolve.parse(target, session.default_port) catch {
            screen.message = invalid_address;
            return;
        };
        pilot.resolving.start(job, .{ .whole = .fromSeconds(5) }) catch {
            screen.message = could_not_connect;
            return;
        };
        pilot.pending_call_sign = call_sign;
        screen.busy = true;
        screen.message = Connection.named.looking_up;
        return;
    }
    pilot.connectTarget(io, target, screen, call_sign);
}

fn connectTarget(pilot: *Graphical, io: std.Io, target: []const u8, screen: *Connection, name: wire.CallSign) void {
    pilot.client = .{ .expected_host = null };
    session.connect(&pilot.client.?, io, target) catch |err| {
        pilot.client = null;
        screen.busy = false;
        screen.message = switch (err) {
            error.ConnectFailed, error.InvalidTransportIdentity => could_not_connect,
            else => invalid_address,
        };
        return;
    };
    pilot.client.?.call_sign = name;
    pilot.client.?.fighter = screen.fighter;
    screen.busy = true;
    screen.message = Connection.named.connecting;
}

/// The host's invite, once there is one, for the clipboard.
pub fn invite(pilot: *Graphical) ?[:0]const u8 {
    const hosted = pilot.hosted orelse return null;
    const publisher = if (hosted.advertiser) |*open| open else return null;
    const text = publisher.invite(pilot.invite_text[0 .. pilot.invite_text.len - 1]) orelse return null;
    pilot.invite_text[text.len] = 0;
    return pilot.invite_text[0..text.len :0];
}

/// Opens the hosted game to the local network, to invited players or to everyone.
pub fn openTo(pilot: *Graphical, reach: Connection.Lobby.Reach) void {
    if (pilot.hosted) |hosted| hosted.openTo(reach);
    pilot.invite_copied_until = 0;
}

/// Notes that the invite went to the clipboard, which the lobby says for a moment.
pub fn inviteCopied(pilot: *Graphical, io: std.Io) void {
    pilot.invite_copied_until = std.Io.Clock.awake.now(io).toMicroseconds() + invite_copied_us;
}

/// What the host's lobby shows of who the game is open to and its invite.
fn showSharing(pilot: *Graphical, io: std.Io, lobby: *Connection.Lobby) void {
    const hosted = pilot.hosted orelse return;
    if (lobby.role != .host or !hosted.canShare()) return;
    lobby.role.host.reach = hosted.reach;
    const publisher = if (hosted.advertiser) |*open| open else {
        lobby.role.host.invite = .none;
        return;
    };
    lobby.role.host.invite = switch (publisher.sharing()) {
        .preparing => .preparing,
        .unavailable => .unavailable,
        .ready => if (pilot.invite()) |text| .{ .ready = .{
            .text = text,
            .copied = std.Io.Clock.awake.now(io).toMicroseconds() < pilot.invite_copied_until,
        } } else .preparing,
    };
}

pub fn hostLan(pilot: *Graphical, io: std.Io, gpa: std.mem.Allocator, directory: std.Io.Dir, screen: *Connection, name: *const wire.CallSign, kind: Connection.HostChoice.Kind, directories: []const u8) void {
    if (pilot.client != null or pilot.hosted != null) return;
    pilot.client = .{ .expected_host = null };
    const call_sign = wire.lobbyName(name.slice());
    const mission: ?u16 = if (kind == .cooperative) game.gameflow.first_mission else null;
    pilot.hosted = session.LocalGame.start(io, gpa, directory, &pilot.client.?, session.default_port, call_sign, mission, directories) catch |err| {
        std.log.warn("could not host a LAN game: {s}", .{@errorName(err)});
        pilot.client = null;
        screen.message = switch (err) {
            error.ListenFailed => Connection.named.port_taken,
            else => Connection.named.host_failed,
        };
        return;
    };
    screen.busy = true;
    screen.source = .lan;
    pilot.client.?.fighter = screen.fighter;
    screen.selected = 0;
    screen.first = 0;
    pilot.roster[0] = .{ .generation = 0, .name = pilot.hosted.?.host.localCallSign() };
    screen.lobby = .{
        .role = .{ .host = .{ .port = session.default_port } },
        .roster = pilot.roster[0..pilot.hosted.?.host.player_limit],
        .notices = &pilot.lobby_notices,
        .local_slot = 0,
        .ship = screen.fighter,
        .mission = mission,
    };
}

/// The host's LAUNCH: an arena as the lobby has it, or the co-op campaign's mission at the
/// difficulty its lobby shows (`Host.campaign_difficulty`).
pub fn launch(pilot: *Graphical, screen: *Connection) void {
    const hosted = pilot.hosted orelse return;
    const lobby = screen.lobby orelse return;
    hosted.host.campaign_difficulty = lobby.difficulty;
    if (lobby.mission == null) hosted.host.selectScenario(lobby.scenario);
    hosted.launch() catch |err| {
        std.log.warn("could not load the multiplayer mission: {s}", .{@errorName(err)});
        pilot.returnToBrowser(screen, null, Connection.named.no_mission);
    };
}

pub fn upcomingBriefing(pilot: *const Graphical) ?u16 {
    const client = if (pilot.client) |*active| active else return null;
    if (client.briefed or !client.roster.briefing or client.latest != null) return null;
    return client.roster.mission;
}

pub const Briefing = struct {
    pilot: *Graphical,
    io: std.Io,
    failed: bool = false,

    pub fn service(context: *anyopaque) bool {
        const briefing: *Briefing = @ptrCast(@alignCast(context));
        briefing.update() catch {
            briefing.failed = true;
            return false;
        };
        return true;
    }

    fn update(briefing: *Briefing) !void {
        const pilot = briefing.pilot;
        if (pilot.hosted) |hosted| {
            if (try hosted.host.pumpDue() == .finished) return error.SessionEnded;
            hosted.share();
        }
        const client = &pilot.client.?;
        for (0..messages_per_frame) |_| {
            if (try client.poll(briefing.io) == .idle) break;
        }
    }
};

pub fn finishBriefing(pilot: *Graphical, kills: i32, result: ?engine.interface.loadout.Result) !void {
    const fit: ?wire.CampaignLoadout = if (result) |chosen| .{
        .ship = std.enums.fromInt(wire.Fighter, chosen.ship) orelse return error.InvalidCampaignLoadout,
        .racks = chosen.racks,
    } else null;
    if (fit) |loadout| if (!loadout.valid()) return error.InvalidCampaignLoadout;
    try pilot.client.?.finishBriefing(.{ .kills = kills, .loadout = fit });
}

pub fn chooseShip(pilot: *Graphical, ship: wire.Fighter, screen: *Connection) void {
    const client = if (pilot.client) |*active| active else return;
    client.selectShip(ship) catch {
        if (screen.lobby) |*lobby| lobby.ship = client.fighter;
        return;
    };
    screen.fighter = ship;
}

pub fn returnToBrowser(pilot: *Graphical, screen: *Connection, presentation: ?*Presentation, message: Connection.Label) void {
    screen.lobby = null;
    screen.debrief = null;
    screen.ship_picker = null;
    screen.quit_prompt = null;
    screen.busy = false;
    screen.waiting = null;
    screen.message = message;
    const result = pilot.campaign_result;
    pilot.stop(presentation);
    pilot.campaign_result = result;
}

pub fn takeCampaignResult(pilot: *Graphical) ?wire.MissionView {
    if (pilot.client) |*client| if (client.result_tick == null) return null;
    const result = pilot.campaign_result;
    pilot.campaign_result = null;
    return result;
}

pub fn finishCampaign(pilot: *Graphical, io: std.Io, screen: *Connection) !void {
    try pilot.client.?.leave(io);
    pilot.finishing_campaign = true;
    screen.debrief = null;
    screen.message = Connection.named.campaign_complete;
}

pub fn leave(pilot: *Graphical, screen: *Connection, presentation: ?*Presentation) void {
    pilot.returnToBrowser(screen, presentation, .{ .words = if (pilot.hosted != null) "LAN game stopped" else "Left the server" });
}

fn stopConnection(pilot: *Graphical) void {
    pilot.resolving.abandon();
    const client = if (pilot.client) |*active| active else null;
    if (pilot.hosted) |hosted| hosted.stop(client) else if (client) |remote| session.disconnect(remote);
    pilot.client = null;
    pilot.hosted = null;
}

fn stopFlight(pilot: *Graphical, presentation: ?*Presentation) void {
    if (pilot.flight) |flight| {
        if (presentation) |shown| {
            shown.endGame();
            if (shown.host) |*host| {
                host.flight = null;
                host.flying = false;
            }
        }
        flight.destroy();
    }
    pilot.flight = null;
    pilot.ending_pending = false;
    pilot.menu_open = false;
    pilot.chat = .{};
    pilot.last_camera = null;
    pilot.campaign_line_count = 0;
    pilot.combat_count = 0;
    pilot.wreck_count = 0;
    pilot.notice_count = 0;
    pilot.flight_history = .{};
}

pub fn stop(pilot: *Graphical, presentation: ?*Presentation) void {
    pilot.stopConnection();
    pilot.stopFlight(presentation);
    pilot.* = .{};
}

pub fn flying(pilot: *const Graphical) bool {
    if (pilot.ending_pending) return true;
    if (pilot.session_lost != null) return pilot.flight != null;
    return if (pilot.client) |*client| client.latest != null and client.result_tick == null and !client.leaving else false;
}

pub fn sendLobbyChat(pilot: *Graphical, line: game.chat.Line) void {
    if (pilot.client) |*client| client.sendChat(.{ .to = .lobby, .text = line });
}

pub fn sharedPaused(pilot: *const Graphical) bool {
    if (pilot.hosted) |hosted| return hosted.host.paused;
    return if (pilot.client) |*client| client.roster.paused else false;
}

pub fn menuVisible(pilot: *const Graphical) bool {
    return pilot.flight != null and (pilot.menu_open or pilot.sharedPaused() or pilot.session_lost != null);
}

pub fn takesText(pilot: *const Graphical) bool {
    return if (pilot.menuVisible()) pilot.session_lost == null and pilot.pause_menu.editor.focused else pilot.chat.target != null;
}

pub fn menuView(pilot: *Graphical, strings: game.language.Language) ?MultiplayerMenu.View {
    if (!pilot.menuVisible()) return null;
    if (pilot.session_lost) |reason| return .{ .lost = reason };
    const client = &pilot.client.?;
    const shared = pilot.sharedPaused();
    for (client.roster.pilots, &pilot.pause_players, 0..) |entry, *row, slot| {
        row.* = if (entry) |peer| .{
            .generation = peer.generation,
            .name = peer.name,
            .can_drop = if (pilot.hosted) |hosted| hosted.host.canDropPausedPilot(.{ .slot = @intCast(slot), .generation = peer.generation }) else false,
        } else null;
    }
    const host = &client.roster.pilots[0];
    const all = pilot.flight.?.drawn.objects;
    return .{ .match = .{
        .all = all,
        .teams = .collect(all),
        .history = &pilot.flight_history,
        .arena = client.latest.?.mission == null,
        .players = &pilot.pause_players,
        .paused_by = if (shared) pilotName(&pilot.pause_name, strings, if (host.*) |*peer| &peer.name else &.{}, 0) else null,
        .can_continue = !shared or pilot.hosted != null,
    } };
}

fn menuAction(pilot: *Graphical, action: MultiplayerMenu.Action, screen: *Connection, presentation: ?*Presentation) void {
    switch (action) {
        .resume_match => {
            pilot.menu_open = false;
            pilot.pause_menu = .{};
            if (pilot.hosted) |hosted| hosted.host.setPaused(false);
        },
        .leave_match => {
            if (pilot.hosted) |hosted| if (hosted.host.arena.mode.scenario() != null) {
                hosted.host.returnToArenaLobby() catch |err| {
                    std.log.warn("could not return to the deathmatch lobby: {s}", .{@errorName(err)});
                    return;
                };
                return;
            };
            if (pilot.session_lost) |reason| pilot.returnToBrowser(screen, presentation, reason) else pilot.leave(screen, presentation);
        },
        .send_chat => |line| pilot.client.?.sendChat(.{ .to = .flight, .text = line }),
        .drop => |admission| if (pilot.hosted) |hosted| hosted.host.dropPausedPilot(.{ .slot = @intCast(admission.slot), .generation = admission.generation }),
    }
}

fn showSessionLoss(pilot: *Graphical, screen: *Connection, presentation: ?*Presentation, reason: Connection.Label) void {
    if (pilot.flight == null) {
        pilot.returnToBrowser(screen, presentation, reason);
        return;
    }
    pilot.stopConnection();
    const flight = pilot.flight.?;
    flight.endAudio();
    flight.drawn.clock.paused = true;
    pilot.session_lost = reason;
    pilot.pause_menu = .{};
    pilot.chat = .{};
}

pub fn update(pilot: *Graphical, io: std.Io, front: *engine.genilib.interf.Interface, controls: MultiplayerMenu.ControlFrame, presentation: ?*Presentation, strings: game.language.Language, chat_font: *const game.hud.Opened, reads_controls: bool) void {
    if (pilot.resolving.busy()) {
        if (front.screen != .connection) {
            pilot.resolving.abandon();
            front.connection.busy = false;
            return;
        }
        if (pilot.resolving.take()) |answer| {
            const address = answer catch {
                front.connection.busy = false;
                front.connection.message = no_address;
                return;
            };
            var buffer: [identity.Invite.max_address]u8 = undefined;
            const target = std.fmt.bufPrint(&buffer, "{f}", .{address}) catch {
                front.connection.busy = false;
                front.connection.message = could_not_connect;
                return;
            };
            pilot.connectTarget(io, target, &front.connection, pilot.pending_call_sign);
        }
    }
    if (pilot.client == null and pilot.hosted == null and pilot.session_lost == null) return;
    const coop_saves = front.screen == .saved_games and front.save_source.cooperative();
    if (front.screen != .connection and !coop_saves) {
        pilot.returnToBrowser(&front.connection, presentation, .none);
        return;
    }
    if (pilot.session_lost != null) {
        if (reads_controls) if (pilot.pause_menu.frame(pilot.menuView(strings).?, controls)) |action|
            pilot.menuAction(action, &front.connection, presentation);
        return;
    }
    const local = if (pilot.client) |*active| active else null;
    // Joined a server that starts its arena by itself, and it still waits for more pilots.
    front.connection.waiting = if (local) |client| waiting: {
        if (pilot.hosted != null or client.joined == null or client.latest != null or client.result_tick != null or front.connection.lobby != null) break :waiting null;
        var joined: u8 = 0;
        for (client.roster.pilots) |entry| joined += @intFromBool(entry != null);
        break :waiting .{ .joined = @max(joined, 1), .limit = client.roster.limit };
    } else null;
    if (pilot.hosted) |hosted| {
        if (front.connection.lobby) |lobby| if (lobby.mission == null) hosted.host.selectScenario(lobby.scenario);
        const result = hosted.host.pumpDue() catch |err| {
            std.log.warn("LAN game ended: {s}", .{@errorName(err)});
            pilot.showSessionLoss(&front.connection, presentation, host_left);
            return;
        };
        if (result == .finished) {
            const message = if (local) |client| if (client.result_tick != null) Connection.named.campaign_complete else finalMessage(client.latest) else Connection.named.campaign_complete;
            pilot.returnToBrowser(&front.connection, presentation, message);
            return;
        }
        hosted.share();
        if (front.connection.lobby) |*lobby| {
            if (lobby.role == .host) lobby.role.host.can_launch = hosted.host.canLaunch();
            pilot.showSharing(io, lobby);
        }
    }
    const client = local orelse {
        @import("transport.zig").session_poll();
        return;
    };
    const ending = if (pilot.flight) |flight| if (flight.ending_scene) |*scene| scene else null else null;
    if (pilot.ending_pending and ending != null and ending.?.finished) {
        pilot.showCampaignResult(front, client, presentation, strings);
        return;
    }
    if (client.retired) {
        if (!pilot.ending_pending) pilot.retirePilot(&front.connection, client, presentation);
        return;
    }
    if (client.movie_tick != null) {
        client.releaseFlight();
    } else if (ending) |scene| {
        if (reads_controls) scene.controls = controls.devices.*;
        client.releaseFlight();
    } else if (pilot.flight) |flight| {
        const devices = controls.devices;
        const typed = controls.typed;
        var consumed = pilot.menuVisible();
        if (consumed) {
            if (reads_controls) if (pilot.pause_menu.frame(pilot.menuView(strings).?, controls)) |action| {
                pilot.menuAction(action, &front.connection, presentation);
                if (pilot.client == null) return;
            };
        } else {
            // COMMS and its active draft get Escape before the match menu.
            consumed = pilot.chat.frame(client, flight, devices, typed, chat_font, reads_controls);
            if (reads_controls and !consumed and devices.keyboard.pressed(engine.input.scan.escape, .none, true)) {
                pilot.menu_open = true;
                pilot.pause_menu = .{};
                typed.clear();
                if (pilot.hosted) |hosted| hosted.host.setPaused(true);
                consumed = true;
            }
        }
        devices.keyboard.numbers_taken = flight.drawn.display.windows.up(.comms);
        defer devices.keyboard.numbers_taken = false;
        if (reads_controls and !consumed and devices.active(.display_kills, false)) {
            const standings = game.hud.standings;
            var count: usize = 0;
            for (client.roster.pilots) |entry| if (entry != null) {
                count += 1;
            };
            const teams: standings.TeamBoard = .collect(flight.drawn.objects);
            const shown = standings.visibleTeamRows(controls.window, controls.scale.of(controls.window) * controls.standings_scale, teams);
            var scroll = standings.scrollWindow(if (pilot.standings) |open| open.first else 0, count, shown);
            if (count > shown) {
                standings.scrollWheel(&scroll, devices.mouse.notches());
                if (devices.keyboard.pressed(@backingInt(engine.input.Key.page_up), .none, true)) standings.scrollPage(&scroll, .up);
                if (devices.keyboard.pressed(@backingInt(engine.input.Key.page_down), .none, true)) standings.scrollPage(&scroll, .down);
            }
            pilot.standings = .{ .first = scroll.first, .arena = client.latest.?.mission == null };
        } else {
            pilot.standings = null;
        }
        if (reads_controls and !consumed) {
            const scene = flight.world();
            const all = scene.objects;
            const display = &flight.drawn.display;
            const multiplayer_ordnance = client.latest.?.hasOrdnance();
            const cooperative = client.latest.?.mission != null;
            flight.feedback(&devices.joystick, devices.settings.force_feedback);
            var cockpit: game.players.CockpitCommand = .{};
            var asked: game.ship_devices.Requests = .empty;
            // MATCH SPEED is read ahead of the targeting keys, as the simulation's pass reads
            // it before `hud_target_keys` runs: a key both use is the pilot's to match with.
            const match_pressed = devices.active(.match_speed, true);
            // The camera's keys, which `frame_controls` runs ahead of the targeting keys in the
            // single player loop (`controlsFrame`): a multiplayer client cycles its views the
            // same way, its presentation being its own.
            const viewing = &scene.player.viewing;
            const orbited: ?f32 = switch (viewing.view) {
                .target => if (display.target) |aimed| all.slots[aimed.slot].object.radius else null,
                .external => all.slots[all.player].object.radius,
                else => null,
            };
            if (devices.active(.cockpit_camera, false) and flight.spectating) {
                if (devices.active(.cockpit_camera, true)) flight.watchNext(all.player);
            } else if (viewing.frameControls(devices, scene.clock.frameTicks(), orbited)) |chosen| {
                _ = game.camera.switchView(scene, chosen, all.player, false, false);
            }
            game.hud.targetKeys(display, .{
                .devices = devices,
                .player = scene.player,
                .all = all,
                .last_view = scene.player.viewing.last,
                .multiplayer = true,
                .multiplayer_ordnance = multiplayer_ordnance,
                .world = scene,
            });
            if (cooperative and devices.active(.permission_to_land, true)) client.requestCrewAction(.land);
            if (cooperative and devices.active(.eject, true)) client.requestCrewAction(.eject);
            engine.input.frameKeys(.{
                .display = display,
                .charges = &all.player_states[all.player].charges,
                .player = scene.player,
                .devices = devices,
                .slot = &all.slots[all.player],
                .view = scene.view(),
                .game_ticks = scene.clock.game_ticks,
                .multiplayer = true,
                .cooperative = cooperative,
                .submitted = &cockpit,
                .asked = &asked,
                .world = scene,
                .all = all,
            });
            // CLOAK SHIP, which the simulation's pass reads in single player (`playerWeapons`):
            // the host cloaks the ship, and its views bring the cloak back.
            if (cooperative and devices.active(.cloak_ship, true) and scene.view() != .director and
                game.cloak.canCloak(&all.slots[all.player]))
            {
                asked.insert(.cloak);
                game.hud.beep(scene, if (all.slots[all.player].object.flags.cloaked) .off else .on);
            }
            if (cooperative and devices.active(.jump_drive, true)) client.requestCrewAction(.jump);
            const held = engine.input.sampleFlight(scene.player, devices, &pilot.stick, scene.player.viewing.view);
            client.setFlight(held);
            client.fire_primary = engine.input.primaryHeld(devices);
            // The local simulation flies the presses at its next step and sends them with the
            // step's tick, so the host flies them at the same step.
            if (pilot.flight) |shown| {
                shown.command = client.flight_command;
                var pressed: flight_input.Step = .{ .fire = client.fire_primary, .match_speed = multiplayer_ordnance and match_pressed };
                pressed.zero = client.presses.zero;
                pressed.full = client.presses.full;
                pressed.toggle = client.presses.toggle;
                shown.pending.merge(pressed);
                client.presses = .{};
            }
            if (multiplayer_ordnance) {
                const weapons = engine.input.sampleOrdnance(scene.player, devices);
                if (weapons.rotate_missiles != null and display.windows.open(.missiles, false))
                    display.windows.status.getPtr(.missiles).held = true;
                client.setWeapons(.{ .aim = flight.weaponAim(), .presses = wire.ordnance.Presses.from(weapons).asking(asked), .cockpit = cockpit });
            }
        } else {
            client.releaseFlight();
            if (pilot.flight) |shown| shown.command = client.flight_command;
        }
    }
    const shared_before = pilot.sharedPaused();
    // Catch up after a slow render without letting a busy connection hold the frame. A message
    // that leaves nothing to do here, such as the host's state of the pilot's own ship, is read
    // past: stopping at one would leave the rest for the next frame, and the host sends more of
    // them in a second than a display at 60 Hz draws frames.
    var events: usize = 0;
    var quiet: usize = 0;
    while (events < messages_per_frame and quiet < quiet_messages_per_frame) {
        const event = client.poll(io) catch |err| {
            const message: Connection.Label = switch (err) {
                error.IncompatibleProtocol => wrong_protocol,
                error.UnverifiedServer => Connection.named.wrong_identity,
                error.DroppedForLag => dropped,
                error.MissionUnderWay => Connection.named.mission_under_way,
                error.SessionFull => Connection.named.session_full,
                error.Disconnected => if (client.joined != null) host_left else could_not_connect,
                error.TransportLost, error.SessionTimedOut => if (client.joined != null) connection_lost else could_not_connect,
                else => unexpected: {
                    std.log.warn("the session failed: {t}", .{err});
                    break :unexpected if (pilot.flight != null) connection_lost else could_not_connect;
                },
            };
            pilot.showSessionLoss(&front.connection, presentation, message);
            return;
        };
        if (event == .taken) quiet += 1 else events += 1;
        switch (event) {
            .idle => break,
            .taken, .projectiles, .mission_page, .scenery, .campaign_movie, .mission_music => {},
            .campaign_result => {
                const mission = client.latest.?.mission.?;
                const seen = if (pilot.flight) |flight| flight.out else false;
                if (mission.ending_scene != .none and !seen) {
                    pilot.ending_pending = true;
                    break;
                }
                pilot.showCampaignResult(front, client, presentation, strings);
                break;
            },
            .debrief => pilot.showDebriefCrew(&front.connection, client, strings),
            .campaign_next => {
                if (client.second_part) pilot.stopFlight(presentation);
                front.connection.debrief = null;
                front.connection.message = if (client.second_part) .none else Connection.named.waiting_for_briefing;
            },
            .campaign_end => {
                if (pilot.hosted != null) return;
                pilot.returnToBrowser(&front.connection, presentation, Connection.named.campaign_complete);
                return;
            },
            .campaign_retired => {
                if (!pilot.ending_pending) pilot.retirePilot(&front.connection, client, presentation);
                return;
            },
            .hit_feedback => |feedback| {
                if (pilot.feedback_count < pilot.feedback.len) {
                    pilot.feedback[pilot.feedback_count] = feedback;
                    pilot.feedback_count += 1;
                }
            },
            .campaign_line => |line| {
                if (pilot.campaign_line_count < pilot.campaign_lines.len) {
                    pilot.campaign_lines[pilot.campaign_line_count] = line;
                    pilot.campaign_line_count += 1;
                }
            },
            .snapshot => {
                front.connection.lobby = null;
                front.connection.ship_picker = null;
            },
            .lobby, .arena_returned => {
                if (event == .arena_returned) {
                    pilot.stopFlight(presentation);
                    pilot.pause_menu = .{};
                    pilot.standings = null;
                    pilot.lobby_notices = .{};
                    front.connection.lobby = null;
                    front.connection.ship_picker = null;
                    front.connection.message = .none;
                    controls.typed.clear();
                }
                if (client.result_tick == null and !client.roster.briefing) {
                    if (front.connection.lobby) |lobby| {
                        if (lobby.mission != null) {
                            const now = std.Io.Clock.awake.now(io).toMicroseconds();
                            pilot.showLobbyReadiness(lobby.ready, &client.roster, strings, now);
                        }
                    }
                }
                pilot.roster = client.roster.pilots;
                if (client.result_tick != null) continue;
                if (front.connection.lobby == null) front.connection.lobby = .{
                    .role = if (pilot.hosted != null) .{ .host = .{ .port = session.default_port } } else .guest,
                    .roster = pilot.roster[0..client.roster.limit],
                    .notices = &pilot.lobby_notices,
                    .local_slot = client.joined.?.slot,
                    .dedicated = client.roster.dedicated,
                    .mission = client.roster.mission,
                    .scenario = client.roster.lobby orelse .asteroid_field,
                    .ship = client.fighter,
                };
                if (front.connection.lobby.?.role == .guest) {
                    front.connection.lobby.?.local_slot = client.joined.?.slot;
                    if (client.roster.lobby) |scenario| front.connection.lobby.?.scenario = scenario;
                }
                front.connection.lobby.?.dedicated = client.roster.dedicated;
                front.connection.lobby.?.mission = client.roster.mission;
                front.connection.lobby.?.ready = client.roster.ready;
                front.connection.lobby.?.briefing = client.roster.briefing;
                front.connection.lobby.?.teams = client.roster.teams;
                front.connection.lobby.?.options = client.roster.options;
            },
            .uber_kill => |notice| pilot.queueNotice(.{ .uber_kill = notice }),
            .beacon_notice => |notice| pilot.queueNotice(.{ .beacon = notice }),
            .tag_bomb_notice => |notice| pilot.queueNotice(.{ .tag_bomb = notice }),
            .shadow_notice => |notice| pilot.queueNotice(.{ .shadow = notice }),
            .vampires_notice => |notice| pilot.queueNotice(.{ .vampires = notice }),
            .pilot_notice => |notice| {
                if (notice.kind == .left_lobby) {
                    pilot.roster[notice.pilot.slot] = client.roster.pilots[notice.pilot.slot];
                    if (client.result_tick != null) {
                        presentPilotNotice(&pilot.debrief_notices, strings, notice);
                    } else presentPilotNotice(&pilot.lobby_notices, strings, notice);
                } else {
                    presentPilotNotice(&pilot.flight_history, strings, notice);
                    pilot.queueNotice(.{ .pilot = notice });
                }
            },
            .chat_line => |line| switch (line.scope) {
                .lobby => if (client.result_tick != null) {
                    presentChat(&pilot.debrief_notices, strings, line, 0);
                } else if (client.latest == null) presentChat(&pilot.lobby_notices, strings, line, 0),
                .flight, .private => {
                    presentChat(&pilot.flight_history, strings, line, 0);
                    pilot.queueNotice(.{ .chat = line });
                },
            },
            .pilot_request => |asked| pilot.chat.receive(asked),
            .wreck => |wreck| {
                if (pilot.wreck_count < pilot.wrecks.len) {
                    pilot.wrecks[pilot.wreck_count] = wreck;
                    pilot.wreck_count += 1;
                }
            },
            .combat => |effects| {
                const count = @min(pilot.combat.len - pilot.combat_count, effects.count);
                @memcpy(pilot.combat[pilot.combat_count..][0..count], effects.items()[0..count]);
                pilot.combat_count += count;
            },
            .admitted => if (pilot.hosted == null) {
                front.connection.message = Connection.named.waiting;
            },
            .finished => {
                front.connection.message = finalMessage(client.latest);
                pilot.campaign_result = client.latest.?.mission;
                if (presentation) |shown| {
                    if (client.latest.?.mission) |mission|
                        shown.missionEnded(.{ .ending = mission.ending, .rating = mission.rating });
                }
            },
            .closed => {
                if (pilot.finishing_campaign) {
                    pilot.retirePilot(&front.connection, client, presentation);
                    front.connection.message = Connection.named.campaign_complete;
                    return;
                }
                // The local transport can acknowledge the final view before remote pilots get it.
                if (pilot.hosted) |hosted| if (hosted.host.final_tick != null) return;
                pilot.returnToBrowser(&front.connection, presentation, front.connection.message);
                return;
            },
        }
    }
    // A landing film can pump the next briefing before the next menu frame.
    if (front.connection.debrief != null) {
        if (client.result_tick != null) pilot.showDebriefCrew(&front.connection, client, strings) else front.connection.debrief = null;
    }
    if (!shared_before and pilot.sharedPaused()) {
        if (pilot.flight) |flight| flight.drawn.display.windows.close(.comms);
        pilot.chat = .{};
        controls.typed.clear();
        client.releaseFlight();
    } else if (shared_before and !pilot.sharedPaused() and !pilot.menu_open) {
        pilot.pause_menu = .{};
        controls.typed.clear();
    }
}

fn retirePilot(pilot: *Graphical, screen: *Connection, client: *session.Client, presentation: ?*Presentation) void {
    if (pilot.hosted == null) {
        pilot.returnToBrowser(screen, presentation, Connection.named.left_behind);
        return;
    }
    // The headed server still hosts the other pilots after its local pilot leaves the campaign.
    session.LocalGame.detachPilot(client);
    pilot.client = null;
    pilot.stopFlight(presentation);
    screen.debrief = null;
    screen.message = Connection.named.campaign_continuing;
}

fn showCampaignResult(pilot: *Graphical, front: *engine.genilib.interf.Interface, client: *const session.Client, presentation: ?*Presentation, strings: game.language.Language) void {
    var mission = client.latest.?.mission.?;
    if (pilot.flight) |flight| {
        mission.landed = mission.landed or if (flight.ending_scene) |ending| ending.landed else flight.landed;
    }
    if (presentation) |shown| shown.missionEnded(.{ .ending = mission.ending, .rating = mission.rating });
    pilot.stopFlight(presentation);
    pilot.campaign_result = mission;
    pilot.debrief_notices = .{};
    const local = client.joined.?.slot;
    if (mission.finale()) return;
    front.connection.debrief = .{
        .local_slot = local,
        .number = mission.number,
        .ending = mission.ending,
        .objectives_met = mission.objectives_met,
        .record = .{ .rating = mission.rating, .kills = if (mission.ending == .destroyed or mission.ending == .captured) 0 else mission.kills },
        .overall_kills = if (client.latest.?.ships[local]) |ship| ship.kills else @intCast(mission.kills),
        .pilots = pilot.roster[0..wire.cooperative_slots],
        .notices = &pilot.debrief_notices,
    };
    pilot.showDebriefCrew(&front.connection, client, strings);
}

fn showLobbyReadiness(pilot: *Graphical, previous: Connection.DebriefCrew.Pilots, roster: *const wire.Roster, strings: game.language.Language, now: i64) void {
    // A player host's own pilot in slot zero is always ready. On a dedicated host it is a guest.
    const first: usize = if (roster.dedicated) 0 else 1;
    for (first..wire.cooperative_slots) |slot| {
        const ready = roster.ready.isSet(slot);
        if (previous.isSet(slot) == ready) continue;
        const before = pilot.roster[slot] orelse continue;
        const peer = roster.pilots[slot] orelse continue;
        if (before.generation != peer.generation) continue;
        // Bound chat notices without delaying or dropping changes to readiness.
        if (!pilot.lobby_notice_budget.take(now, ChatBudget.session)) break;
        presentReadiness(&pilot.lobby_notices, strings, &peer, @intCast(slot), ready);
    }
}

fn showDebriefCrew(pilot: *Graphical, screen: *Connection, client: *const session.Client, strings: game.language.Language) void {
    pilot.roster = client.roster.pilots;
    if (screen.debrief) |*debrief| if (client.debrief) |state| {
        var newly_ready = state.crew.ready.differenceWith(debrief.crew.ready).iterator(.{});
        while (newly_ready.next()) |slot| {
            const peer = pilot.roster[slot] orelse continue;
            presentReadiness(&pilot.debrief_notices, strings, &peer, @intCast(slot), true);
        }
        debrief.crew = state.crew;
    };
}

fn finalMessage(view: ?wire.Snapshot) Connection.Label {
    const mission = (view orelse return Connection.named.round_finished).mission orelse return Connection.named.round_finished;
    return switch (mission.rating) {
        .partial_success, .success, .success_bonus => Connection.named.mission_complete,
        else => Connection.named.mission_ended,
    };
}

/// The driver's loading screen, shown between the multiplayer arena's loads as `loading_step`
/// (`0x004AB470`) runs between the mission's: a frame with `line` and `players` drawn and the
/// window's messages pumped, the picture the screen's width picked where the frame left it empty.
pub const LoadingScreen = struct {
    context: *anyopaque,
    showFn: *const fn (context: *anyopaque, frame: game.xtrabits.loading.Frame) anyerror!void,

    pub fn show(screen: LoadingScreen, shown: game.xtrabits.loading.Frame) anyerror!void {
        return screen.showFn(screen.context, shown);
    }
};

/// The loading screen's roster: the session's pilots down the left, READY beside each who has
/// loaded the flight, and beside all once it runs (`loading_players_draw`, `0x004AB300`).
const LoadingPlayers = struct {
    rows: [wire.slots]game.xtrabits.loading.Player,

    /// The names point into `roster`.
    fn take(players: *LoadingPlayers, roster: *const wire.Roster) []const game.xtrabits.loading.Player {
        var count: usize = 0;
        for (&roster.pilots, 0..) |*entry, slot| {
            const pilot = if (entry.*) |*listed| listed else continue;
            players.rows[count] = .{ .name = pilot.name.slice(), .ready = !roster.loading or roster.loaded.isSet(slot) };
            count += 1;
        }
        return players.rows[0..count];
    }
};

test LoadingPlayers {
    var roster: wire.Roster = .{ .loading = true };
    roster.pilots[0] = .{ .generation = 1, .name = wire.lobbyName("Rook") };
    roster.pilots[2] = .{ .generation = 2, .name = wire.lobbyName("Viper") };
    roster.loaded.set(2);
    var listed: LoadingPlayers = undefined;
    const waiting = listed.take(&roster);
    try std.testing.expectEqual(2, waiting.len);
    try std.testing.expectEqualStrings("Viper", waiting[1].name);
    try std.testing.expect(!waiting[0].ready and waiting[1].ready);
    roster.loading = false;
    try std.testing.expect(listed.take(&roster)[0].ready);
}

pub fn waitingForCrew(pilot: *const Graphical) bool {
    const client = if (pilot.client) |*active| active else return false;
    return pilot.flight != null and pilot.session_lost == null and client.roster.loading;
}

pub fn frame(pilot: *Graphical, gpa: std.mem.Allocator, local: *game.create.Objects, tables: *const game.create.Stats, types: game.create.Types, files: stock.Files, strings: game.language.Language, presentation: ?*Presentation, loading: ?LoadingScreen, combat_assets: FlightFrame.CombatAssets) !?*game.main.Drawn {
    if (!pilot.flying()) return null;
    if (pilot.session_lost != null) return &pilot.flight.?.drawn;
    const client = &pilot.client.?;
    if (pilot.flight) |flight| {
        try pilot.applyFrame(flight, local, types, strings, files.io, combat_assets);
        if (pilot.waitingForCrew()) if (loading) |screen| {
            var waiting: LoadingPlayers = undefined;
            try screen.show(.{ .line = .loading, .players = waiting.take(&client.roster) });
        };
        return &flight.drawn;
    }
    var listed: LoadingPlayers = undefined;
    const players = listed.take(&client.roster);
    const flight = try FlightFrame.create(gpa, local, tables);
    errdefer flight.destroy();
    flight.beginAudio(combat_assets.audio);
    flight.round_start = @max(client.campaign_floor, client.roster.arena_floor);
    // The first loading frame stands alone (`loading_screen`, `0x004AB3F0`), then one before
    // each of the arena's loads after it, as `loading_step` (`0x004AB470`) has it: the window's
    // messages pump between the loads, so the join draws the screen instead of standing still.
    if (loading) |screen| try screen.show(.{ .line = .loading, .players = players });
    if (client.latest.?.scenario) |scenario| {
        try flight.loadArena(files, scenario, types);
    }
    if (loading) |screen| try screen.show(.{ .line = .loading, .players = players });
    if (client.latest.?.mission != null)
        flight.drawn.radio = .openAt(gpa, files.io, files.directory, game.radio.speech_archive, game.hudmovie.archive_path);
    if (client.latest.?.hasOrdnance()) try flight.enableCombat(combat_assets, types);
    if (loading) |screen| try screen.show(.{ .line = .loading, .players = players });
    try pilot.applyFrame(flight, local, types, strings, files.io, combat_assets);
    if (loading) |screen| try screen.show(.{ .line = .loading, .players = players });
    if (presentation) |shown| {
        errdefer shown.endGame();
        try shown.startGame(null, flight.drawn.objects, false);
        const number = if (client.latest.?.scenario) |scenario| scenario.mission() else flight.drawn.objects.mission_number;
        if (client.latest.?.hasOrdnance()) {
            var path: [game.winmain.mission_path_size]u8 = undefined;
            shown.missionStarted(game.main.scriptMission(&path, flight.drawn.objects, number, number));
        }
    }
    try client.flightReady(files.io);
    pilot.flight = flight;
    return &flight.drawn;
}

fn applyFrame(pilot: *Graphical, flight: *FlightFrame, local: *game.create.Objects, types: game.create.Types, strings: game.language.Language, io: std.Io, combat_assets: FlightFrame.CombatAssets) !void {
    const client = &pilot.client.?;
    const micros = std.Io.Clock.awake.now(io).toMicroseconds();
    const now: u64 = @intCast(@max(0, @divTrunc(micros, std.time.us_per_s / game.main.ticks_per_second)));
    // The radio keeps the first step's lines until every pilot can hear them.
    const held = client.roster.loading;
    const lines = pilot.campaign_lines[0..if (held) 0 else pilot.campaign_line_count];
    defer if (!held) {
        pilot.campaign_line_count = 0;
    };
    const struck = pilot.feedback[0..pilot.feedback_count];
    defer pilot.feedback_count = 0;
    flight.drawn.clock.paused = held or pilot.sharedPaused();
    if (flight.ending_scene != null) {
        // The host's objects are then at hand when the scene ends.
        try client.mirror.deliver(flight.mirror);
        flight.presentRadio(lines);
        flight.stepEnding(types, now);
        if (!pilot.ending_pending) flight.rejoinCrew(&client.latest.?);
        if (flight.ending_scene != null) return;
        pilot.combat_count = 0;
        pilot.wreck_count = 0;
    }
    if (client.own_flight) |own| {
        client.own_flight = null;
        flight.reconcile(own, client.flown.after(own.tick), client.joined.?.slot);
    }
    if (client.commands) |commands| {
        client.commands = null;
        flight.noteCommands(commands);
    }
    flight.own_trigger = client.fire_primary;
    // The cockpit of the pilot's own ship, which a mission's start loads in single player: the
    // client loads it once its own ship stands there, and again should the ship change.
    if (combat_assets.cockpit) |pit| if (combat_assets.archive) |archive| {
        const all = flight.drawn.objects;
        const own = &all.slots[all.player];
        if (own.object.created and (pilot.cockpit_kind == null or !std.meta.eql(pilot.cockpit_kind.?, own.object.type))) {
            const ship = game.main.fittedShip(all, all.player, own.object.type);
            try pit.load(archive, combat_assets.textures, ship, combat_assets.models);
            pilot.cockpit_kind = own.object.type;
        }
    };
    try flight.present(&client.latest.?, client.joined.?, local, types, micros);
    // What happened to the pilot's own ship shows as it does in single player.
    for (struck) |*feedback| flight.presentFeedback(feedback);
    if (flight.flown) |flown| if (client.flown_tick != flown.tick) try client.sendFlown(micros, flown.tick, flown.command, flown.step);
    if (client.scenery) |*scenery| {
        if (client.latest.?.scenario == scenery.scenario)
            try flight.presentScenery(scenery, types);
    }
    if (client.latest.?.mission) |mission| {
        try flight.presentMirror(&client.mirror, types);
        if (client.gates) |*page| flight.presentGates(page);
        if (client.jumps) |*page| flight.presentJumps(page);
        flight.presentGuide(mission.guide);
        flight.presentRadio(lines);
        const slot = client.joined.?.slot;
        flight.drawn.player.rank = pilot.coop_rank;
        // The original announces a takeover once, using string 0x558.
        if (slot != 0 and mission.lead == slot and !flight.lead_announced) {
            flight.lead_announced = true;
            game.deathmatch.addMessage(&flight.drawn.display.messages, flight.drawn.clock.frame_start, "%s", &.{
                strings.stringOr(0x558, "You are now flight leader"),
            });
        }
    }
    try flight.presentProjectiles(&client.projectiles);
    flight.applyRoster(client.roster);
    try pilot.presentCombat(flight, types);
    pilot.presentNotices(flight, strings, client.joined.?);
    if (client.latest.?.mission) |mission| flight.startEnding(mission, types, combat_assets.textures, now) catch |err| {
        std.log.warn("could not play the local co-op ending: {s}", .{@errorName(err)});
    };
}

fn presentCombat(pilot: *Graphical, flight: *FlightFrame, types: game.create.Types) !void {
    flight.presentCombat(pilot.combat[0..pilot.combat_count]);
    pilot.combat_count = 0;
    var kept: usize = 0;
    for (pilot.wrecks[0..pilot.wreck_count]) |wreck| {
        if (wreck.tick > flight.drawn.clock.frame_start) {
            pilot.wrecks[kept] = wreck;
            kept += 1;
        } else {
            try flight.presentWreck(wreck, types);
        }
    }
    pilot.wreck_count = kept;
}

fn queueNotice(pilot: *Graphical, notice: FlightNotice) void {
    if (pilot.notice_count == pilot.notices.len) {
        @memmove(pilot.notices[0 .. pilot.notices.len - 1], pilot.notices[1..]);
        pilot.notice_count -= 1;
    }
    pilot.notices[pilot.notice_count] = notice;
    pilot.notice_count += 1;
}

fn pilotName(fallback: *[64]u8, strings: game.language.Language, name: *const wire.CallSign, slot: u16) []const u8 {
    if (name.len != 0) return name.slice();
    const label = strings.stringOr(0xBF, "Pilot");
    return std.fmt.bufPrint(fallback, "{s} {d}", .{ label, slot + 1 }) catch label;
}

/// `net_receive_game_message` writes to lobby chat only when a pilot's ready bit changes
/// (0x004B7160 and 0x004B721A).
fn presentReadiness(messages: anytype, strings: game.language.Language, pilot: *const wire.Roster.Pilot, slot: u16, ready: bool) void {
    const format = if (ready)
        strings.stringOr(0x575, "System : %s READY")
    else
        strings.stringOr(0x5A6, "System : %s IS NOT READY");
    var fallback: [64]u8 = undefined;
    game.deathmatch.addMessage(messages, 0, format, &.{pilotName(&fallback, strings, &pilot.name, slot)});
}

/// The in-flight join text is literal in the original (0x0050DE30). Departures use the
/// installed lobby (0x562) or HUD (0x328) format from `mp_player_departed` (0x004B6890).
fn presentPilotNotice(messages: anytype, strings: game.language.Language, notice: wire.PilotNotice) void {
    const format = switch (notice.kind) {
        .joined_flight => "%s has joined the game",
        .left_flight => strings.stringOr(0x328, "%s has left the game"),
        .left_lobby => strings.stringOr(0x562, "SYSTEM : %s HAS LEFT THE SESSION"),
    };
    var fallback: [64]u8 = undefined;
    game.deathmatch.addMessage(messages, notice.tick, format, &.{pilotName(&fallback, strings, &notice.name, notice.pilot.slot)});
}

/// The original receives chat as "%s: %s" (0x00503184) in both the lobby
/// and the flight HUD.
fn presentChat(messages: anytype, strings: game.language.Language, line: wire.ChatLine, tick: i32) void {
    var fallback: [64]u8 = undefined;
    const name = pilotName(&fallback, strings, &line.name, line.sender);
    game.deathmatch.addMessage(messages, tick, "%s: %s", &.{ name, line.text.slice() });
}

fn presentNotices(pilot: *Graphical, flight: *FlightFrame, strings: game.language.Language, admission: wire.Admission) void {
    const viewer: game.players.ParticipantRef = .{ .slot = admission.slot, .generation = admission.generation };
    const messages = &flight.drawn.display.messages;
    var shadow_announced = false;
    for (pilot.notices[0..pilot.notice_count]) |*entry| switch (entry.*) {
        .beacon => |*notice| {
            var fallback: [64]u8 = undefined;
            notice.event.present(messages, strings, viewer, pilotName(&fallback, strings, &notice.name, notice.event.pilot.slot));
        },
        .uber_kill => |*notice| {
            var fallback: [2][64]u8 = undefined;
            notice.event.present(messages, strings, viewer, pilotName(&fallback[0], strings, &notice.owner_name, notice.event.owner.slot), pilotName(&fallback[1], strings, &notice.victim_name, notice.event.victim.slot));
        },
        .tag_bomb => |*notice| {
            var fallback: [2][64]u8 = undefined;
            notice.event.present(messages, strings, viewer, pilotName(&fallback[0], strings, &notice.name, notice.event.pilot.slot), pilotName(&fallback[1], strings, &notice.other_name, notice.event.other.slot));
        },
        .shadow => |*notice| {
            var fallback: [2][64]u8 = undefined;
            const name = pilotName(&fallback[0], strings, &notice.name, notice.event.pilot.slot);
            const other = if (notice.event.other) |participant| pilotName(&fallback[1], strings, &notice.other_name, participant.slot) else "";
            notice.event.present(messages, strings, viewer, name, other);
            shadow_announced = shadow_announced or notice.event.kind != .killed;
        },
        .vampires => |*notice| {
            var fallback: [64]u8 = undefined;
            const name = if (notice.event.change.pilot()) |who| pilotName(&fallback, strings, &notice.name, who.slot) else "";
            notice.event.present(messages, strings, viewer, name);
            flight.vampires_started = true;
        },
        .pilot => |notice| presentPilotNotice(messages, strings, notice),
        .chat => |line| presentChat(messages, strings, line, flight.drawn.clock.frame_start),
    };
    if (flight.drawn.tag_bomb) |bomb| {
        const active = bomb.carrier != null;
        // The original init announces a loose bomb only on the playing host (0x004B4398).
        if (!active and (flight.bomb_was_active orelse (pilot.hosted != null)))
            messages.add(strings.stringOr(0x2E3, "No-one has the bomb"), flight.drawn.clock.frame_start);
        flight.bomb_was_active = active;
    }
    if (pilot.client.?.latest.?.scenario == .hunt_the_shadow) {
        const role = flight.drawn.shadow;
        const tick = flight.drawn.clock.frame_start;
        const shadow = game.deathmatch.hunt_the_shadow;
        if (flight.shadow_was_active == null and !shadow_announced) {
            if (role) |owner| {
                const roster = pilot.client.?.roster.pilots[owner.slot];
                const name = if (roster != null and roster.?.generation == owner.generation) roster.?.name else wire.CallSign{};
                var fallback: [64]u8 = undefined;
                shadow.announce(messages, strings, tick, pilotName(&fallback, strings, &name, owner.slot));
            } else shadow.announce(messages, strings, tick, null);
        } else if (flight.shadow_was_active == true and role == null) {
            shadow.announce(messages, strings, tick, null);
        }
        flight.shadow_was_active = role != null;
    }
    if (flight.drawn.vampire_roles) |roles| {
        if (!flight.vampires_started and roles.count() == 0)
            game.deathmatch.vampires.announceEmpty(messages, strings, flight.drawn.clock.frame_start);
        flight.vampires_started = true;
    }
    pilot.notice_count = 0;
}

/// Where the frame is seen from: single player's view frame (`main.viewFrame`), which runs the
/// camera, and turns the controller's motors. While the flight has the camera, or the session is
/// paused or lost, the frame is seen from there instead (`taken`).
pub fn cameraPlace(pilot: *Graphical, drawn: *const game.main.Drawn, seat: ?*game.main.cockpit.Cockpit.Shown, devices: *engine.input.Devices) game.camera.Place {
    const flight = pilot.flight.?;
    const held = if (pilot.sharedPaused() or pilot.session_lost != null) pilot.last_camera else null;
    game.main.viewFrame(.{
        .world = flight.world(),
        .devices = devices,
        .camera = &flight.camera,
        .cockpit = seat,
        .random = &flight.random,
        .smooth_motion = true,
        // The view follows the pilot's ship, or while spectating, the watched pilot's.
        .watching = (if (flight.spectating) flight.watched else null) orelse drawn.objects.player,
        .taken = held orelse pilot.taken(drawn),
    });
    pilot.last_camera = flight.camera.place;
    return flight.camera.place;
}

/// Where the flight shows the frame from while it has the camera: the mission's end, a landing,
/// a director's shot, a respawn, the pilot's end or an ejection. Null while the view is the
/// pilot's own.
fn taken(pilot: *Graphical, drawn: *const game.main.Drawn) ?game.camera.Place {
    const slot = &drawn.objects.slots[drawn.objects.player];
    const flight = pilot.flight.?;
    if (flight.ending_scene) |ending| return ending.camera.place;
    if (flight.landing_camera) |landing| return landing;
    if (flight.director) |director| return .{ .position = director.position, .orientation = wire.unpackFacing(director.angles) };
    const left = flight.respawns.left[drawn.objects.player];
    if (left != 0) return game.deathmatch.respawn.camera(slot.drawn, left);
    if (flight.death_view) |death| {
        const ending = &drawn.objects.slots[death.subject];
        if (death.watching_from) |at| return .{ .position = at, .orientation = math.lookAt(ending.drawn.position - at) };
        const since: f32 = @floatFromInt(drawn.clock.frame_start -| death.started);
        return game.camera.pullBack(ending.drawn.position, ending.drawn.orientation, since);
    }
    if (flight.eject_view) |eject| {
        const since: f32 = @floatFromInt(drawn.clock.frame_start -| eject.started);
        return game.camera.ejected(eject.offset, slot.drawn.position, since);
    }
    return null;
}

test "co-op chat announces changes from the same admission and bounds repeated notices" {
    const Pilots = Connection.DebriefCrew.Pilots;
    const strings: game.language.Language = .{ .strings = &.{} };
    var pilot: Graphical = .{};
    var roster: wire.Roster = .{};
    roster.pilots[1] = .{ .generation = 2, .name = wire.lobbyName("Viper") };
    roster.ready.set(1);
    pilot.roster[1] = .{ .generation = 1, .name = wire.lobbyName("Rook") };
    pilot.showLobbyReadiness(Pilots.empty, &roster, strings, 0);
    try std.testing.expectEqual(0, pilot.lobby_notices.count);

    pilot.roster = roster.pilots;
    pilot.showLobbyReadiness(Pilots.empty, &roster, strings, 0);
    try std.testing.expectEqualStrings("System : Viper READY", pilot.lobby_notices.line(0));
    pilot.showLobbyReadiness(roster.ready, &roster, strings, 0);
    try std.testing.expectEqual(1, pilot.lobby_notices.count);

    const ready = roster.ready;
    roster.ready.unset(1);
    pilot.showLobbyReadiness(ready, &roster, strings, 0);
    try std.testing.expectEqualStrings("System : Viper IS NOT READY", pilot.lobby_notices.line(1));
    for (0..ChatBudget.session.burst) |_| pilot.showLobbyReadiness(ready, &roster, strings, 0);
    try std.testing.expectEqual(@as(usize, ChatBudget.session.burst), pilot.lobby_notices.count);
}
