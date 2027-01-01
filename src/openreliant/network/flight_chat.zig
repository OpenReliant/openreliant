//! The flight's COMMS window in a network game (`comms_menu_run`, `0x00455D40`). Its pages are the
//! radio menu's (`radio.menu.Menu.list`), with the multiplayer pages: the other pilots, a chat line
//! to them, and the requests between pilots. What a pilot chooses goes to the host
//! (`Client.sendCommsChoice`), which does it for the pilot's ship. The pilot's own line is said
//! here, as `pilot_says` (`0x004566C0`) says it.
const std = @import("std");
const engine = @import("openreliant").engine;
const game = engine.game;
const menus = game.radio.menu;
const wire = @import("wire.zig");
const Client = @import("client.zig");
const FlightFrame = @import("flight_frame.zig");
const FlightChat = @This();

target: ?@FieldType(wire.ChatRequest, "to") = null,
line: game.chat.Line = .{},
listed: [wire.slots]?wire.Admission = @splat(null),
/// The pilot the pilot page is about (`comms_menu_pilot`, `0x00529FBC`), as the pilot list showed them.
pilot: ?wire.Admission = null,
/// Another pilot's request this pilot hasn't answered (`0x005DCD04` to `0x005DCD0C`), and whether
/// it waits for the window to show it.
asked: ?Client.PilotAsk = null,
arrived: bool = false,

/// Keeps a request from another pilot, for the next frame to show (`net_receive_game_message`'s
/// `DPGMESSAGE_ATTACKMYTARGET`, `DPGMESSAGE_BACKOFF` and `DPGMESSAGE_HELPMEOUT`).
pub fn receive(chat: *FlightChat, asked: Client.PilotAsk) void {
    chat.asked = asked;
    chat.arrived = true;
}

/// `chat_line_open` (0x004547A0) clears queued keys. `chat_line_frame` (0x004547C0)
/// sends on Enter and closes COMMS. Escape cancels locally.
pub fn frame(chat: *FlightChat, client: *Client, flight: *FlightFrame, devices: *engine.input.Devices, typed: *game.winmain.Typed, font: *const game.hud.Opened, active: bool) bool {
    const drawn = &flight.drawn;
    const windows = &drawn.display.windows;
    const keys = &devices.keyboard;
    if (!active) {
        if (chat.target != null) typed.clear();
        return chat.target != null;
    }
    if (chat.target) |to| {
        game.chat.edit(&chat.line, typed, .{ .font = font, .max_width = game.chat.flight_width });
        const cancel = keys.pressed(engine.input.scan.escape, .none, true);
        const submit = game.chat.submitted(keys);
        if (cancel or submit) {
            if (!cancel) client.sendChat(.{ .to = to, .text = chat.line });
            chat.line.len = 0;
            chat.target = null;
            windows.close(.comms);
        }
        return true;
    }

    const menu = &drawn.player.menu;
    const all = drawn.objects;
    // The request opens the window at its page (`net_receive_game_message`, `0x004B5D51`), and the
    // pilot hears what was asked in the pilot's own voice.
    if (chat.arrived) if (chat.asked) |asked| {
        chat.arrived = false;
        say(flight, client, game.radio.wingmen.Command.request(switch (asked.kind) {
            .attack_my_target => .attack_my_target,
            .back_off => .back_off,
            .help_me_out => .help_me,
        }));
        if (windows.open(.comms, true)) {
            windows.status.getPtr(.comms).held = true;
            menus.listRequest(menu);
        }
    };
    // mission_frame (0x00492935) opens a draft addressed to all pilots.
    if (devices.active(.send_comms_message, true)) {
        _ = windows.open(.comms, true);
        windows.status.getPtr(.comms).held = true;
        menu.* = .{ .page = .message_all };
        menu.add(menus.type_message_label, .message_all, menus.picked);
        chat.target = .flight;
        typed.clear();
        return true;
    }
    if (devices.active(.comms_window, true)) {
        if (windows.up(.comms)) {
            windows.close(.comms);
            return false;
        }
        if (!windows.open(.comms, true)) return false;
        windows.status.getPtr(.comms).held = true;
        menu.* = .{};
        menu.list(all, all.player, true);
    }
    if (!windows.up(.comms)) return false;
    if (keys.pressed(engine.input.scan.escape, .none, true)) {
        windows.close(.comms);
        return true;
    }
    if (!menu.choose(devices)) return false;
    windows.beeps.add(.done);
    switch (menu.page) {
        .multiplayer => chat.showPilots(menu, client),
        .player => {
            const about = std.math.cast(u16, menu.addressed);
            chat.pilot = if (about) |slot| chat.listed[slot] else null;
            menus.listPilot(menu, all, all.player, about);
        },
        .message, .message_all => {
            chat.target = if (menu.page == .message_all) .flight else target: {
                const pilot = chat.listed[@intCast(menu.addressed)] orelse break :target null;
                break :target .{ .private = pilot };
            };
            typed.clear();
            return true;
        },
        .top, .ship, .ship_again, .pilots, .base, .channels, .wing, .request => {
            menu.count = 0;
            menu.list(all, all.player, true);
            if (menu.count == 0) {
                menu.page = .top;
                menu.list(all, all.player, true);
            }
        },
        .accept, .deny => {
            chat.answer(flight, menu.page == .accept);
            windows.close(.comms);
        },
        else => {
            if (menus.ownLine(menu.page)) |own| say(flight, client, own);
            chat.choose(client, flight, menu.page, menu.addressed);
            windows.close(.comms);
        },
    }
    return false;
}

/// What an item that acts does: a request goes to the pilots it is for (`wingmen_attack_my_target`
/// with `wingman_addressed` -2 or -3, and the two after it), a remark to another pilot is the
/// pilot's line alone, Permission to land asks the host to land the crew, and the rest the host
/// does for the pilot's ship.
fn choose(chat: *const FlightChat, client: *Client, flight: *FlightFrame, page: menus.Page, addressed: i16) void {
    const to_pilots = addressed == menus.addressed_pilot or addressed == menus.addressed_all_pilots;
    if (to_pilots) {
        const kind: Client.PilotAsk.Kind = switch (page) {
            .attack_my_target => .attack_my_target,
            .back_off => .back_off,
            .help_me => .help_me_out,
            // `comms_scold` and `comms_praise` (`0x00455B00`, `0x00455C20`) say no more to a pilot.
            else => return,
        };
        const pilot: ?wire.Admission = if (addressed == menus.addressed_pilot) chat.pilot orelse return else null;
        client.sendPilotRequest(kind, .{ .pilot = pilot, .target = if (kind == .help_me_out) null else flight.weaponAim().target });
        return;
    }
    if (page == .permission_to_land) return client.requestCrewAction(.land);
    if (menus.forHost(page)) client.sendCommsChoice(page, addressed);
}

/// `mp_frame_update` (`0x00477670`) on the pilot's answer to a request: on Accept, Attack my target
/// makes the asking pilot's target this pilot's (`player_target_set`), Back off steps this pilot's
/// target to the next hostile one (`player_target_cycle`), and Help me out targets the asking
/// pilot's ship. Either way the request is answered.
///
/// **Fix:** the game takes Help me out's target from the request before it, or object 0, since
/// the request carries none. OpenReliant targets the ship of the pilot who asked.
fn answer(chat: *FlightChat, flight: *FlightFrame, accepted: bool) void {
    const asked = chat.asked orelse return;
    chat.asked = null;
    if (!accepted) return;
    const scene = flight.world();
    const all = scene.objects;
    switch (asked.kind) {
        .attack_my_target => {
            const target = flight.seenObject(asked.request.target) orelse return;
            _ = engine.input.setPilotTarget(scene.display, all, all.player, @intCast(target), game.aigeneric.Target.whole, true);
        },
        .back_off => _ = engine.input.cycleTarget(scene.display, all, .next, .hostile, true),
        .help_me_out => {
            const asking = asked.request.pilot orelse return;
            const pilot = all.playerBinding(asking.slot) orelse return;
            if (pilot.participant.generation != asking.generation) return;
            _ = engine.input.setPilotTarget(scene.display, all, all.player, asking.slot, game.aigeneric.Target.whole, true);
        },
    }
}

/// The pilot's own line (`radio.playerSays`), which an arena leaves unsaid as the original does.
fn say(flight: *FlightFrame, client: *const Client, line: []const u8) void {
    const view = client.latest orelse return;
    if (view.scenario != null) return;
    game.radio.playerSays(flight.world(), line);
}

/// The player list from `comms_menu_run`'s multiplayer page at 0x004545D0.
fn showPilots(chat: *FlightChat, menu: *menus.Menu, client: *const Client) void {
    menu.count = 0;
    chat.listed = @splat(null);
    for (client.roster.pilots, 0..) |entry, slot| {
        const pilot = entry orelse continue;
        if (slot == client.joined.?.slot) continue;
        chat.listed[slot] = .{ .slot = @intCast(slot), .generation = pilot.generation };
        const label: menus.Label = if (pilot.name.len != 0)
            .{ .network = .{ .callsign = pilot.name } }
        else
            .{ .network = .{ .label = .{ .id = 0xBF, .english = "Pilot" } } };
        menu.add(label, .player, @intCast(slot));
    }
    menu.add(.{ .network = .{ .label = .{ .id = 0x16E, .english = "All players" } } }, .player, menus.picked);
}

test "the flight menu addresses the admission shown when the pilot was listed" {
    var chat: FlightChat = .{};
    var menu: menus.Menu = .{};
    var client: Client = .{ .expected_host = null, .joined = .{ .slot = 0, .generation = 1 } };
    client.roster.pilots[0] = .{ .generation = 1 };
    client.roster.pilots[1] = .{ .generation = 4, .name = wire.lobbyName("Rook") };
    chat.showPilots(&menu, &client);
    try std.testing.expectEqual(2, menu.count);
    try std.testing.expectEqual(1, menu.shown()[0].addressed);
    try std.testing.expectEqual(-1, menu.shown()[1].addressed);
    client.roster.pilots[1].?.generation = 5;
    try std.testing.expectEqual(4, chat.listed[1].?.generation);
}

test "a request from another pilot waits for the next frame to show it" {
    var chat: FlightChat = .{ .pilot = .{ .slot = 2, .generation = 7 } };
    chat.receive(.{ .kind = .back_off, .request = .{ .pilot = .{ .slot = 3, .generation = 1 } } });
    try std.testing.expect(chat.arrived);
    try std.testing.expectEqual(.back_off, chat.asked.?.kind);
}
