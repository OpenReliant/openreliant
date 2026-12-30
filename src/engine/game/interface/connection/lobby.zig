//! The co-op session and deathmatch loadout screens. Both show a roster and the front-end chat.
const std = @import("std");
const canvas_module = @import("../canvas.zig");
const ui = @import("../../../ui.zig");
const Area = ui.layout.Area;
const hud = @import("../../hud.zig");
const chat = @import("../../chat.zig");
const Language = @import("../../language.zig").Language;
pub const chat_panel = @import("chat_panel.zig");
const Typed = @import("../../winmain.zig").Typed;
const input = @import("../../../input.zig");
const scenarios = @import("../../dmscenarios.zig");
const CallSign = @import("../pilot_roster.zig").CallSign;
const choices = @import("choice_list.zig");
const ShipPicker = @import("ship_picker.zig");
const skin = @import("../skin.zig");
const tooltips = @import("../../itac/tooltips.zig");
const Label = ui.text.Ref;
const Lobby = @This();
const ArenaOptions = @import("../../deathmatch.zig").Options;
const Difficulty = @import("../../collision.zig").Difficulty;
pub const History = chat_panel.History;

const Crew = @import("debrief_crew.zig");
pub const Team = @import("../../players.zig").ArenaTeam;
pub const Pilot = struct { generation: u64, name: CallSign = .{}, team: Team = .first };
pub const Admission = @import("../../players.zig").ParticipantRef;

/// The lobby's own text, by the names a translation replaces it by.
pub const named = struct {
    pub const difficulty: ui.text.Ref = .of("multiplayer.lobby.difficulty", "DIFFICULTY");
    pub const host_setup: ui.text.Ref = .of("multiplayer.lobby.host_setup", "HOST SETUP");
    pub const internet_game: ui.text.Ref = .of("multiplayer.lobby.internet_game", "INTERNET GAME");
    pub const internet_on: ui.text.Ref = .of("multiplayer.lobby.internet_on", "Friends anywhere can join over the internet. Works on most networks.");
    pub const internet_off: ui.text.Ref = .of("multiplayer.lobby.internet_off", "Only players on your network can join.");
    pub const listed: ui.text.Ref = .of("multiplayer.lobby.listed", "SHOW IN SERVER LIST");
    pub const listed_on: ui.text.Ref = .of("multiplayer.lobby.listed_on", "Everyone can find the game in the INTERNET list.");
    pub const listed_off: ui.text.Ref = .of("multiplayer.lobby.listed_off", "Private: only friends you send the invite to can join.");
    pub const invite: ui.text.Ref = .of("multiplayer.lobby.invite", "INVITE");
    pub const copy: ui.text.Ref = .of("multiplayer.lobby.copy", "COPY");
    pub const invite_help: ui.text.Ref = .of("multiplayer.lobby.invite_help", "Send it to your friends. They paste it as the address and connect.");
    pub const invite_copied: ui.text.Ref = .of("multiplayer.lobby.invite_copied", "Copied. Paste it in a message to your friends.");
    pub const invite_preparing: ui.text.Ref = .of("multiplayer.lobby.invite_preparing", "Getting ready...");
    pub const invite_unavailable: ui.text.Ref = .of("multiplayer.lobby.invite_unavailable", "Not available: the directory can't be reached.");
    pub const waiting: ui.text.Ref = .of("multiplayer.lobby.waiting", "WAITING");
    pub const for_pilots: ui.text.Ref = .of("multiplayer.lobby.for_pilots", "FOR PILOTS");
    /// The tooltips of the buttons OpenReliant adds.
    pub const help_setup: ui.text.Ref = .of("multiplayer.lobby.help_setup", "Click to choose who can join, and to copy the invite for your friends.");
    pub const help_difficulty: ui.text.Ref = .of("multiplayer.lobby.help_difficulty", "Click to change the difficulty.");
    /// The port a hosted game listens on: `{1}` is its number.
    pub const udp: ui.text.Ref = .of("multiplayer.lobby.udp", "UDP {1}");
};

pub const Action = union(enum) { leave, main_menu, quit, launch, new_campaign, load_campaign, ready: bool, remove: Admission, choose_ship, choose_team: Team, team_play: bool, arena_option: ArenaOptions.Setting, send_chat: chat.Line, open_to: Reach, copy_invite };
/// Who a hosted game is open to. An OpenReliant addition: the original's games are found on the
/// local network or joined by address.
pub const Reach = enum {
    /// Players on the host's own network, and players given its address.
    lan,
    /// Also the players the host sends its invite to, wherever they are.
    invite,
    /// Also everyone, through the server list.
    public,

    /// Whether players beyond the local network can join.
    fn internet(open_to: Reach) bool {
        return open_to != .lan;
    }
};
/// The invite a host hands to the players it wants, as the lobby shows it.
pub const Invite = union(enum) {
    /// The game is for the local network, which needs none.
    none,
    /// The directory is being asked for one.
    preparing,
    /// The directory can't be reached, or passes no connections.
    unavailable,
    ready: struct { text: []const u8, copied: bool = false },
};
const Role = union(enum) {
    host: struct {
        can_launch: bool = false,
        port: u16,
        /// Who the game is open to, or null where it can only be a LAN game.
        reach: ?Reach = null,
        invite: Invite = .none,
    },
    guest,
};
const Control = enum { back, main_menu, quit, launch, new_campaign, load_campaign, difficulty, ready, remove, ship, team, ai_turrets, target_players, teams, mode, setup };

role: Role,
roster: []const ?Pilot,
notices: ?*const History = null,
editor: chat_panel.Editor = .{},
caret: chat_panel.Caret = .{},
older_chat: usize = 0,
chat_hover: ?canvas_module.Arrow = null,
local_slot: usize,
dedicated: bool = false,
ready: Crew.Pilots = .empty,
scenario: scenarios.Scenario = .asteroid_field,
mission: ?u16 = null,
loaded_campaign: bool = false,
/// The difficulty the host flies the co-op campaign at, which DIFFICULTY steps through.
///
/// **Improvement:** the original flies every network campaign on Easy, and its lobby has no
/// such field.
difficulty: Difficulty = .easy,
ship: scenarios.Fighter = .predator,
teams: bool = false,
options: ArenaOptions = .{},
team_open: bool = false,
hover: ?Control = null,
mode_open: bool = false,
/// Whether the host setup is up, and what the pointer is over in it.
setup_open: bool = false,
setup_hover: enum { none, internet, listed, copy, done } = .none,
option_under: ?usize = null,
preview: scenarios.Scenario = .asteroid_field,
first_pilot: usize = 0,
page_under: ?ui.page.Step = null,
selected: ?Admission = null,
pointer_held: bool = false,
description_y: i32 = 0,
description_for: ?scenarios.Scenario = null,
description_hover: ?canvas_module.Arrow = null,
help: tooltips.Tooltips = .{},
shown_help: ?tooltips.Tooltip = null,

const coop_chat: chat_panel.Setup = .{ .history = .{ .x = 45, .y = 264, .width = 379, .height = 117 }, .rows = 9 };
const arena_chat: chat_panel.Setup = .{ .history = .{ .x = 45, .y = 300, .width = 379, .height = 81 }, .rows = 6 };
const coop_roster: Area = .{ .x = 355, .y = 179, .width = 240, .height = 59 };
const arena_roster: Area = .{ .x = 431, .y = 126, .width = 164, .height = 120 };
const coop_row_height = 13;
const arena_row_height = 14;
const role_label: Label = .stringOr(0x13F, "HOST CALLSIGN");
const callsign: Label = .stringOr(0x143, "CALLSIGN");
const players_label: Label = .stringOr(0x141, "PLAYERS");
const fallback_player: Label = .stringOr(0xBF, "PILOT");
const ready_label: Label = .stringOr(0x145, "READY");
const unready_label: Label = .stringOr(0x5A8, "NOT READY");
const game_label: Label = .stringOr(0xC0, "GAME");
const ship_label: Label = .stringOr(0x2C3, "SHIP");
const cancel: Label = .stringOr(0xF7, "BACK");
const change_mode: Label = .stringOr(0x139, "GAME TYPE");
const select_mode: Label = .stringOr(0x316, "OK");
const team_play: Label = .stringOr(0x2C6, "TEAM PLAY");
const control_height = 20;
const modal_rows: Area = .{ .x = 72, .y = 168, .width = 168, .height = choices.height * scenario_options.len };
const details_y = 194;
const details_lines: ui.draw.Lines = .{ .width = 302, .height = 15, .most = 8 };
const team_heading_y = details_y + details_lines.height * details_lines.most + 4;
const modal_actions_y = team_heading_y + 53;
const modal_select: Area = .{ .x = 261, .y = modal_actions_y, .width = 160, .height = control_height };
const modal_cancel: Area = .{ .x = 72, .y = modal_actions_y, .width = 160, .height = control_height };

const scenario_options = options: {
    var options: [std.enums.values(scenarios.Scenario).len]Label = undefined;
    for (std.enums.values(scenarios.Scenario), &options) |scenario, *option| {
        option.* = .stringOr(scenario.nameString(), scenario.record().name);
    }
    break :options options;
};

fn sceneChat(lobby: Lobby) chat_panel.Setup {
    return if (lobby.mission == null) arena_chat else coop_chat;
}

fn rosterPanel(lobby: Lobby) Area {
    return if (lobby.mission == null) arena_roster else coop_roster;
}

fn rowHeight(lobby: Lobby) i32 {
    return if (lobby.mission == null) arena_row_height else coop_row_height;
}

const Field = struct {
    box: Area,
    label: Label,

    fn draw(field: Field, surface: ui.draw.Surface, source: ui.text.Source, value: []const u8, lit: bool) !void {
        try surface.text(.small, .{ field.box.x + 4, field.box.y - 17 }, source.words(field.label), .plain, .left);
        surface.box(field.box);
        try surface.fitted(.small, .{ field.box.x + 4, field.box.y + 2 }, field.box.width - 8, value, if (lit) .bright else .plain, .left);
    }
};

const ArtButton = struct {
    at: [2]i32,
    box: Area,
    shapes: ui.skin.Lit,

    fn draw(button: ArtButton, surface: ui.draw.Surface, lit: bool, enabled: bool) !void {
        try surface.dimmedUnless(enabled).shape(if (lit) button.shapes.lit else button.shapes.off, button.at);
    }
};

const standard: ui.skin.Lit = .{ .off = 0x17, .lit = 0x18 };
const large: ui.skin.Lit = .{ .off = 0x13, .lit = 0x14 };
const dropdown: ui.skin.Lit = .{ .off = 0x15, .lit = 0x16 };
const coop_back: ArtButton = .{ .at = .{ 324, 421 }, .box = .{ .x = 323, .y = 420, .width = 82, .height = 16 }, .shapes = standard };
const arena_back: ArtButton = .{ .at = .{ 323, 421 }, .box = coop_back.box, .shapes = standard };
const main_menu_button: ArtButton = .{ .at = .{ 292, 441 }, .box = .{ .x = 198, .y = 441, .width = 119, .height = 16 }, .shapes = standard };
const quit_button: ArtButton = .{ .at = .{ 324, 441 }, .box = .{ .x = 323, .y = 441, .width = 81, .height = 16 }, .shapes = standard };
const coop_start: ArtButton = .{ .at = .{ 464, 386 }, .box = .{ .x = 463, .y = 380, .width = 107, .height = 27 }, .shapes = large };
const coop_remove: ArtButton = .{ .at = .{ 567, 242 }, .box = .{ .x = 495, .y = 239, .width = 101, .height = 24 }, .shapes = large };
const coop_new: ArtButton = .{ .at = .{ 469, 300 }, .box = .{ .x = 468, .y = 300, .width = 86, .height = 16 }, .shapes = standard };
const coop_load: ArtButton = .{ .at = .{ 469, 343 }, .box = .{ .x = 468, .y = 343, .width = 86, .height = 16 }, .shapes = standard };
const arena_start: ArtButton = .{ .at = .{ 463, 388 }, .box = coop_start.box, .shapes = large };
const ship_arrow: ArtButton = .{ .at = .{ 399, 168 }, .box = .{ .x = 398, .y = 164, .width = 27, .height = 21 }, .shapes = dropdown };
const ship_field: Field = .{ .box = .{ .x = 201, .y = 164, .width = 192, .height = 21 }, .label = ship_label };
const team_field: Field = .{ .box = .{ .x = 201, .y = 126, .width = 59, .height = 21 }, .label = .stringOr(0x2C2, "TEAM") };
const team_arrow: ArtButton = .{ .at = .{ 266, 130 }, .box = .{ .x = 264, .y = 126, .width = 29, .height = 21 }, .shapes = dropdown };
const ArenaSwitch = struct {
    control: Control,
    label: Label,
    help_id: u16,
    help_text: []const u8,
    y: i32,

    fn box(setting: ArenaSwitch) Area {
        return .{ .x = 463, .y = setting.y - 4, .width = 133, .height = 22 };
    }

    fn visible(setting: ArenaSwitch, lobby: *const Lobby) bool {
        return lobby.mission == null and lobby.role == .host and
            (setting.control != .teams or lobby.scenario.record().teams != .none);
    }

    fn draw(setting: ArenaSwitch, lobby: *const Lobby, surface: ui.draw.Surface, source: ui.text.Source) !void {
        const checked = switch (setting.control) {
            .ai_turrets => lobby.options.ai_turrets,
            .target_players => lobby.options.target_players,
            .teams => lobby.teams,
            else => unreachable,
        };
        try surface.insetShapesUnder(check_box, if (checked) check_mark else null, .{ 578, setting.y }, 1);
        try surface.text(.small, .{ 572, setting.y - 1 }, source.words(setting.label), if (lobby.hover == setting.control) .bright else .plain, .right);
    }
};

const arena_switches = [_]ArenaSwitch{
    .{ .control = .ai_turrets, .label = .stringOr(0x30A, "AI TURRETS"), .help_id = 0x5A0, .help_text = "Click to toggle AI turrets.", .y = 312 },
    .{ .control = .target_players, .label = .stringOr(0x30B, "TARGET PLAYERS"), .help_id = 0x5A1, .help_text = "Click to toggle player targeting.", .y = 334 },
    .{ .control = .teams, .label = .stringOr(0x30C, "TEAMPLAY"), .help_id = 0x5A2, .help_text = "Click to toggle team play.", .y = 356 },
};
const team_step = 22; // 0x0044DC18
const team_colours: std.EnumArray(Team, [3]f32) = .init(.{
    .first = hud.rgb(0xAD0000),
    .second = hud.rgb(0x2AC900),
    .third = hud.rgb(0xFFF600),
    .fourth = hud.rgb(0x004AC4),
}); // RGB triples at 0x0044CC58 to 0x0044CC8F.

fn teamOption(team: Team) Area {
    return .{ .x = 201, .y = 148 + @as(i32, @backingInt(team)) * team_step, .width = 59, .height = 21 };
}

fn drawSwatch(surface: ui.draw.Surface, team: Team, box: Area, inset: i32) void {
    surface.swatch(.{ .x = box.x + inset, .y = box.y + inset, .width = box.width - 2 * inset + 1, .height = box.height - 2 * inset + 1 }, team_colours.get(team));
}
const coop_lead: Field = .{ .box = .{ .x = 45, .y = 179, .width = 149, .height = 21 }, .label = role_label };
const coop_game: Field = .{ .box = .{ .x = 45, .y = 217, .width = 149, .height = 21 }, .label = game_label };
const coop_mission: Field = .{ .box = .{ .x = 201, .y = 217, .width = 84, .height = 21 }, .label = .stringOr(0xE5, "MISSION") };
/// OpenReliant's own field, over MISSION and as wide: the host's difficulty for the campaign.
const coop_difficulty: Field = .{ .box = .{ .x = coop_mission.box.x, .y = coop_lead.box.y, .width = coop_mission.box.width, .height = 21 }, .label = named.difficulty };
const arena_lead: Field = .{ .box = .{ .x = 45, .y = 164, .width = 149, .height = 21 }, .label = role_label };

/// The button that opens the host setup, where the host's port is shown otherwise.
const setup_button: Area = .{ .x = 460, .y = 432, .width = 135, .height = control_height };
const setup_label: Label = named.host_setup;
// The host setup, a dialog of OpenReliant's own in the style of the game type's.
const setup_top = 107;
/// A switch of the host setup: a checkbox, its name, and a line that says what its setting does.
const SetupSwitch = struct {
    y: i32,
    label: Label,
    on: Label,
    off: Label,

    fn box(setting: SetupSwitch) Area {
        return .{ .x = 72, .y = setting.y - 4, .width = 496, .height = 38 };
    }

    fn draw(setting: SetupSwitch, surface: ui.draw.Surface, source: ui.text.Source, checked: bool, lit: bool) !void {
        try surface.insetShapesUnder(check_box, if (checked) check_mark else null, .{ 72, setting.y }, 1);
        try surface.text(.small, .{ 98, setting.y - 1 }, source.words(setting.label), if (lit) .bright else .plain, .left);
        try surface.text(.small, .{ 98, setting.y + 16 }, source.words(if (checked) setting.on else setting.off), .plain, .left);
    }
};
const internet_switch: SetupSwitch = .{
    .y = 160,
    .label = named.internet_game,
    .on = named.internet_on,
    .off = named.internet_off,
};
const listed_switch: SetupSwitch = .{
    .y = 206,
    .label = named.listed,
    .on = named.listed_on,
    .off = named.listed_off,
};
const invite_heading: Label = named.invite;
const invite_box: Area = .{ .x = 72, .y = 270, .width = 384, .height = 21 };
const invite_copy: Area = .{ .x = 468, .y = 270, .width = 100, .height = control_height };
const copy_label: Label = named.copy;
const invite_help: Label = named.invite_help;
const invite_copied: Label = named.invite_copied;
const invite_preparing: Label = named.invite_preparing;
const invite_unavailable: Label = named.invite_unavailable;
const setup_done: Area = .{ .x = 72, .y = 328, .width = 160, .height = control_height };
const setup_modal: Area = .{ .x = 44, .y = setup_top, .width = 552, .height = setup_done.y + 35 - setup_top };

/// The host's reach, where the lobby offers the choice.
fn reach(lobby: *const Lobby) ?Reach {
    return if (lobby.role == .host) lobby.role.host.reach else null;
}

/// The invite to show, where the game is open beyond the local network.
fn invite(lobby: *const Lobby) Invite {
    return if (lobby.reach() != null) lobby.role.host.invite else .none;
}

const help_start: tooltips.Tooltip = .{ .rect = .of(arena_start.box), .string = 0x598, .fallback = "Click to start the game currently selected." };
const help_lead = "Displays the host's callsign.";

/// The original setup screens register their controls with `tooltip_add` (0x0043CFE2,
/// 0x0043D060, 0x0044C210 and 0x0044C22C). Use the game's strings and the ITAC tooltip style.
pub fn updateHelp(lobby: *Lobby, at: ?[2]i32, ticks: u32) void {
    lobby.shown_help = null;
    const pointer = at orelse {
        lobby.help = .{};
        return;
    };
    const host = lobby.role == .host;
    const start_help: tooltips.Tooltip = if (host)
        .{ .rect = .of(coop_start.box), .string = 0x599, .fallback = "Click to start the game" }
    else if (lobby.isReady(lobby.local_slot))
        .{ .rect = .of(coop_start.box), .string = 0x5A7, .fallback = "Click if not ready to start game" }
    else
        help_start;
    const coop = [_]tooltips.Tooltip{
        .{ .rect = .of(coop_lead.box), .string = 0x592, .fallback = help_lead },
        .{ .rect = .of(coop_mission.box), .string = 0x594, .fallback = "Displays the mission number." },
        start_help,
        .{ .rect = .of(coop_game.box), .string = 0x59C, .fallback = "Displays the session name." },
        .{ .rect = .of(coop_remove.box), .string = 0x595, .fallback = "Click to remove the player currently selected in Players box from the session." },
        .{ .rect = .of(coop_new.box), .string = 0x596, .fallback = "Click to start a new game" },
        .{ .rect = .of(coop_load.box), .string = 0x597, .fallback = "Click to bring up a list of saved games." },
        .own(.of(coop_difficulty.box), named.help_difficulty),
    };
    const arena = [_]tooltips.Tooltip{
        .{ .rect = .of(ship_arrow.box), .string = 0x5A3, .fallback = "Click to select a list of ships to fly" },
        if (host) help_start else .{ .rect = .of(arena_lead.box), .string = 0x592, .fallback = help_lead },
        .{ .rect = .of(if (lobby.teams) team_arrow.box else .{}), .string = 0x59F, .fallback = "Click to select a team colour." },
    } ++ switches: {
        var tips: [arena_switches.len]tooltips.Tooltip = undefined;
        for (arena_switches, &tips) |setting, *tip| {
            tip.* = .{ .rect = .of(if (setting.visible(lobby)) setting.box() else .{}), .string = setting.help_id, .fallback = setting.help_text };
        }
        break :switches tips;
    };
    const sharing = [_]tooltips.Tooltip{
        .own(.of(if (lobby.reach() != null) setup_button else .{}), named.help_setup),
    };
    const arena_help = arena ++ sharing;
    const coop_help = coop ++ sharing;
    const help = if (lobby.mission == null) &arena_help else if (host) coop_help[0..] else coop_help[0..4];
    if (lobby.help.update(help, pointer, ticks)) |index| lobby.shown_help = help[index];
}

const mode_list: Area = .{ .x = 45, .y = 164, .width = 149, .height = 90 };
const mode_first_y = 166;
const mode_step = 14;
const description_box: Area = .{ .x = 201, .y = 202, .width = 223, .height = 81 };
const description_arrows = skin.scrollArrows(.{ 428, 251 });
// Match the neighbouring fields' text inset and leave room for the outline edges.
const description_inset = 4;
const description_text: Area = .{
    .x = description_box.x + description_inset,
    .y = description_box.y + description_inset,
    .width = description_box.width - 2 * description_inset,
    .height = description_box.height - 2 * description_inset,
};
const description_lines: ui.draw.Lines = .{ .width = description_text.width, .height = 12, .most = 14 };

/// The stock description arrows move the text in the clipped pane (0x0044C7C5).
pub fn scrollDescription(lobby: *Lobby, pointer: canvas_module.Pointer, font: *hud.Opened, strings: Language) void {
    if (lobby.mission != null or lobby.mode_open) return;
    if (lobby.description_for != lobby.scenario) {
        lobby.description_for = lobby.scenario;
        lobby.description_y = 0;
    }
    lobby.description_hover = description_arrows.itemAt(pointer.at);
    var change: i32 = 0;
    if (pointer.down) if (lobby.description_hover) |way| {
        change = if (way == .up) -1 else 1;
    };
    const max_notches: i32 = @intCast(description_lines.most);
    if (description_box.holds(pointer.at)) change -= std.math.clamp(pointer.wheel, -max_notches, max_notches) * description_lines.height;
    if (change == 0) return;
    var buffer: [2048]u8 = undefined;
    const words = descriptionText(lobby.scenario, strings.source(), &buffer);
    const lines: i32 = @intCast((canvas_module.Canvas.Lines{ .width = description_lines.width, .height = description_lines.height, .most = description_lines.most }).count(font, words));
    const limit = @max(0, lines - 3) * description_lines.height;
    lobby.description_y = std.math.clamp(lobby.description_y + change, 0, limit);
}

fn controlAt(lobby: *const Lobby, at: [2]i32) ?Control {
    const coop = lobby.mission != null;
    if (coop_back.box.holds(at)) return .back;
    if (main_menu_button.box.holds(at)) return .main_menu;
    if (quit_button.box.holds(at)) return .quit;
    if (coop_start.box.holds(at)) {
        if (lobby.role == .host and lobby.role.host.can_launch) return .launch;
        if (coop and lobby.role == .guest and lobby.local_slot < Crew.size) return .ready;
    }
    if (coop and lobby.role == .host and coop_remove.box.holds(at) and lobby.selectedPilot() != null) return .remove;
    if (coop and lobby.role == .host) {
        if (coop_new.box.holds(at)) return .new_campaign;
        if (coop_load.box.holds(at)) return .load_campaign;
        if (coop_difficulty.box.holds(at)) return .difficulty;
    }
    if (!coop and (ship_field.box.holds(at) or ship_arrow.box.holds(at))) return .ship;
    if (!coop and lobby.teams and (team_field.box.holds(at) or team_arrow.box.holds(at))) return .team;
    for (arena_switches) |setting| {
        if (setting.visible(lobby) and setting.box().holds(at)) return setting.control;
    }
    if (!coop and lobby.role == .host and mode_list.holds(at)) return .mode;
    if (lobby.reach() != null and setup_button.holds(at)) return .setup;
    return null;
}

fn modeFrame(lobby: *Lobby, pointer: canvas_module.Pointer, escape: bool) void {
    lobby.option_under = choices.hit(modal_rows, pointer.at);
    if (escape) {
        lobby.mode_open = false;
    } else if (pointer.down) {
        if (lobby.option_under) |index| {
            lobby.preview = @fromBackingInt(@intCast(index));
        } else if (modal_cancel.holds(pointer.at)) {
            lobby.mode_open = false;
        } else if (modal_select.holds(pointer.at)) {
            lobby.scenario = lobby.preview;
            if (lobby.scenario.record().teams == .none) lobby.teams = false;
            lobby.mode_open = false;
        }
    }
}

/// The host setup: who the game is open to, and the invite to hand out. A choice takes effect
/// at once, so the dialog has one button, which closes it.
fn setupFrame(lobby: *Lobby, pointer: canvas_module.Pointer, escape: bool) ?Action {
    const open_to = lobby.reach() orelse {
        lobby.setup_open = false;
        return null;
    };
    lobby.setup_hover = if (internet_switch.box().holds(pointer.at))
        .internet
    else if (open_to.internet() and listed_switch.box().holds(pointer.at))
        .listed
    else if (lobby.invite() == .ready and (invite_copy.holds(pointer.at) or invite_box.holds(pointer.at)))
        .copy
    else if (setup_done.holds(pointer.at))
        .done
    else
        .none;
    if (escape) lobby.setup_open = false;
    if (escape or !pointer.down) return null;
    return lobby.activateSetup(open_to);
}

fn activateSetup(lobby: *Lobby, open_to: Reach) ?Action {
    switch (lobby.setup_hover) {
        .none => return null,
        // An internet game starts for invited players only: the host lists it if they want.
        .internet => return .{ .open_to = if (open_to.internet()) .lan else .invite },
        .listed => return .{ .open_to = if (open_to == .public) .invite else .public },
        .copy => return .copy_invite,
        .done => {
            lobby.setup_open = false;
            return null;
        },
    }
}

/// The check box and its mark (`session_loadout_draw`, `0x0044D898`, `0x0044D91A`): the mark goes
/// under the frame, which overlaps its edge by one pixel of the shapes.
const check_box = 0x1C;
const check_mark = 0x1D;

fn drawSetup(lobby: *const Lobby, surface: ui.draw.Surface, source: ui.text.Source) !void {
    const open_to = lobby.reach() orelse return;
    surface.raised(setup_modal);
    try surface.text(.title, .{ 72, 122 }, source.words(setup_label), .bright, .left);
    try internet_switch.draw(surface, source, open_to.internet(), lobby.setup_hover == .internet);
    try listed_switch.draw(surface.dimmedUnless(open_to.internet()), source, open_to == .public, lobby.setup_hover == .listed);
    const shared = lobby.invite();
    if (shared != .none) {
        try surface.text(.small, .{ invite_box.x, invite_box.y - 17 }, source.words(invite_heading), .plain, .left);
        surface.box(invite_box);
        const inside: Area = .{ .x = invite_box.x + 4, .y = invite_box.y, .width = invite_box.width - 8, .height = invite_box.height };
        const below: [2]i32 = .{ invite_box.x, invite_box.y + invite_box.height + 6 };
        switch (shared) {
            .none => unreachable,
            .preparing => try surface.text(.small, .{ inside.x, inside.y + 2 }, source.words(invite_preparing), .plain, .left),
            .unavailable => try surface.text(.small, .{ inside.x, inside.y + 2 }, source.words(invite_unavailable), .plain, .left),
            .ready => |ready| {
                // The invite is longer than the field, which shows its end, as a text field
                // does once its text is typed.
                try surface.within(inside).text(.small, .{ inside.x + inside.width, inside.y + 2 }, ready.text, .bright, .right);
                try surface.text(.small, below, source.words(if (ready.copied) invite_copied else invite_help), if (ready.copied) .bright else .plain, .left);
            },
        }
        try skin.button(invite_copy).paint(surface, source.words(copy_label), shared == .ready, lobby.setup_hover == .copy);
    }
    try skin.button(setup_done).paint(surface, source.words(select_mode), true, lobby.setup_hover == .done);
}

/// Whether a pilot is ready. A player host's own pilot in slot zero always is. On a dedicated
/// host, slot zero is a guest who clicks Ready like the others.
fn isReady(lobby: Lobby, slot: usize) bool {
    return (slot == 0 and !lobby.dedicated) or (slot < Crew.size and lobby.ready.isSet(slot));
}

fn playerWindow(lobby: Lobby) canvas_module.Scrolled(usize) {
    var count: usize = 0;
    for (lobby.roster) |entry| count += @intFromBool(entry != null);
    const shown: usize = @intCast(@divFloor(lobby.rosterPanel().height - 3, lobby.rowHeight()));
    return .{ .first = @min(lobby.first_pilot, count -| shown), .count = count, .shown = shown };
}

fn selectedPilot(lobby: *const Lobby) ?Admission {
    const selected = lobby.selected orelse return null;
    if (selected.slot == 0 or selected.slot >= lobby.roster.len) return null;
    const pilot = lobby.roster[selected.slot] orelse return null;
    return if (pilot.generation == selected.generation) selected else null;
}

fn pilotAt(lobby: *const Lobby, at: [2]i32) ?Admission {
    const panel = lobby.rosterPanel();
    if (!panel.holds(at)) return null;
    const list = lobby.playerWindow();
    const selected = list.first + @as(usize, @intCast(@divFloor(at[1] - panel.y, lobby.rowHeight())));
    if (selected >= list.end()) return null;
    var row: usize = 0;
    for (lobby.roster, 0..) |entry, slot| {
        const pilot = entry orelse continue;
        if (row == selected) return .{ .slot = @intCast(slot), .generation = pilot.generation };
        row += 1;
    }
    return null;
}

fn playerPager(panel: Area) ui.widgets.Line {
    return skin.pager(.{ panel.x + panel.width - 50, panel.y - 16 });
}

fn scrollPlayers(lobby: *Lobby, pointer: canvas_module.Pointer) void {
    var list = lobby.playerWindow();
    const panel = lobby.rosterPanel();
    lobby.page_under = null;
    if (list.count > list.shown) {
        if (panel.holds(pointer.at)) list.wheel(pointer.wheel);
        if (playerPager(panel).arrowAt(pointer.at)) |arrow| {
            lobby.page_under = arrow;
            if (pointer.down) list.scroll(if (arrow == .back) .up else .down);
        }
    }
    lobby.first_pilot = list.first;
}

pub fn presentMenu(lobby: *Lobby, p: *input.menu.Panel, words: ui.text.Source) ?Action {
    const coop = lobby.mission != null;
    p.begin("lobby", if (coop) "Cooperative" else "Deathmatch", "Session lobby");
    p.browse = true;
    if (p.button("leave", "Leave session", "Return to the server browser") or p.back) return .leave;
    if (lobby.role == .host and lobby.role.host.can_launch and p.button("launch", "Launch", "Start the mission")) return .launch;
    if (coop) {
        if (lobby.role == .guest and lobby.local_slot < Crew.size and p.row("ready", "Ready", if (lobby.isReady(lobby.local_slot)) "Yes" else "No", "Change readiness", .adjust)) return .{ .ready = !lobby.isReady(lobby.local_slot) };
        if (lobby.role == .host) {
            if (p.button("new", "New campaign", "Start a cooperative campaign")) return .new_campaign;
            if (p.button("load", "Load campaign", "Load a cooperative save")) return .load_campaign;
            if (p.row("difficulty", "Difficulty", @tagName(lobby.difficulty), "Change difficulty", .adjust)) {
                lobby.difficulty = harder(lobby.difficulty);
                if (p.action == .left) lobby.difficulty = harder(lobby.difficulty);
            }
        }
    } else {
        if (p.row("ship", "Ship", @tagName(lobby.ship), "Choose a fighter", .action)) return .choose_ship;
        if (lobby.role == .host and p.row("mode", "Scenario", words.words(scenario_options[@backingInt(lobby.scenario)]), "Change scenario", .adjust)) {
            lobby.scenario = @fromBackingInt(@intCast(ui.page.steppedIndex(@backingInt(lobby.scenario), scenario_options.len, if (p.action == .left) .back else .on)));
            if (lobby.scenario.record().teams == .none) lobby.teams = false;
        }
        for (arena_switches) |setting| if (setting.visible(lobby)) {
            const on = switch (setting.control) {
                .ai_turrets => lobby.options.ai_turrets,
                .target_players => lobby.options.target_players,
                .teams => lobby.teams,
                else => unreachable,
            };
            if (p.row(@tagName(setting.control), words.words(setting.label), if (on) "On" else "Off", setting.help_text, .adjust)) return switch (setting.control) {
                .ai_turrets => .{ .arena_option = .ai_turrets },
                .target_players => .{ .arena_option = .target_players },
                .teams => .{ .team_play = !lobby.teams },
                else => unreachable,
            };
        };
        if (lobby.teams) for (std.enums.values(Team)) |team| if (p.button(@tagName(team), @tagName(team), "Choose this team")) return .{ .choose_team = team };
    }
    if (lobby.reach()) |access| {
        if (p.row("internet", "Internet", if (access.internet()) "On" else "Off", "Allow internet connections", .adjust)) return .{ .open_to = if (access.internet()) .lan else .invite };
        if (access.internet() and p.row("listed", "List publicly", if (access == .public) "Yes" else "No", "Change visibility", .adjust)) return .{ .open_to = if (access == .public) .invite else .public };
        if (lobby.invite() == .ready and p.button("copy", "Copy invite", "Copy the invitation")) return .copy_invite;
    }
    for (lobby.roster, 0..) |*entry, slot| if (entry.*) |*pilot| {
        var buf: [64]u8 = undefined;
        var key: [64]u8 = undefined;
        const selectable = coop and lobby.role == .host and slot != 0;
        if (p.row(std.mem.print(&key, "pilot-{d}-{d}", .{ slot, pilot.generation }) catch continue, pilotName(words, slot, &pilot.name, &buf), if (lobby.teams) @tagName(pilot.team) else if (coop and lobby.isReady(slot)) "Ready" else "", "Session pilot", if (selectable) .action else .heading)) lobby.selected = .{ .slot = @intCast(slot), .generation = pilot.generation };
    };
    if (coop and lobby.role == .host) if (lobby.selectedPilot()) |pilot| if (p.button("remove", "Remove pilot", "Remove the selected pilot")) return .{ .remove = pilot };
    if (p.button("main", "Main Menu", "Return to the main menu")) return .main_menu;
    if (p.button("quit", "Exit Game", "Close OpenReliant")) return .quit;
    return null;
}

fn controlEnabled(lobby: *const Lobby, control: Control) bool {
    const coop = lobby.mission != null;
    return switch (control) {
        .back, .main_menu, .quit => true,
        .launch => lobby.role == .host and lobby.role.host.can_launch,
        .ready => coop and lobby.role == .guest and lobby.local_slot < Crew.size,
        .remove => coop and lobby.role == .host and lobby.selectedPilot() != null,
        .new_campaign, .load_campaign, .difficulty => coop and lobby.role == .host,
        .ship => !coop,
        .team => !coop and lobby.teams,
        .ai_turrets, .target_players, .teams => for (arena_switches) |setting| {
            if (setting.control == control) break setting.visible(lobby);
        } else false,
        .mode => !coop and lobby.role == .host,
        .setup => lobby.reach() != null,
    };
}

pub fn navigate(lobby: *Lobby, focus: input.navigation.Focus) ?Action {
    const accept = focus.action == .accept;
    const back = focus.action == .back;
    if (lobby.mode_open) {
        const at = focus.index(@backingInt(lobby.preview), scenario_options.len);
        lobby.option_under = at;
        lobby.preview = @fromBackingInt(@intCast(at));
        if (accept) {
            lobby.scenario = lobby.preview;
            if (lobby.scenario.record().teams == .none) lobby.teams = false;
        }
        if (accept or back) lobby.mode_open = false;
        return null;
    }
    if (lobby.team_open) {
        const teams = std.enums.values(Team);
        const at = focus.index(lobby.option_under orelse 0, teams.len);
        lobby.option_under = at;
        if (back or accept or !lobby.teams) lobby.team_open = false;
        return if (accept and lobby.teams) .{ .choose_team = teams[at] } else null;
    }
    if (lobby.setup_open) {
        if (back or lobby.reach() == null) {
            lobby.setup_open = false;
            return null;
        }
        const access = lobby.reach().?;
        const Option = @TypeOf(lobby.setup_hover);
        const options = [_]Option{ .internet, .done, .listed, .copy };
        const count: usize = if (lobby.invite() == .ready) 4 else if (access.internet()) 3 else 2;
        lobby.setup_hover = focus.choose(Option, lobby.setup_hover, options[0..count]);
        return if (accept) lobby.activateSetup(access) else null;
    }
    if (back) return .leave;
    var order: [std.enums.values(Control).len]Control = undefined;
    var count: usize = 0;
    for (std.enums.values(Control)) |control| {
        if (!lobby.controlEnabled(control)) continue;
        order[count] = control;
        count += 1;
    }
    lobby.hover = focus.choose(Control, lobby.hover, order[0..count]);
    if (!accept) return null;
    if (lobby.hover == .mode) lobby.preview = lobby.scenario;
    return lobby.activate(lobby.hover.?);
}

pub fn frame(lobby: *Lobby, mouse: canvas_module.Pointer, keys: *input.Keyboard, typed: *Typed, _: [2]u32) ?Action {
    var pointer = mouse;
    pointer.down = mouse.down and !lobby.pointer_held;
    lobby.pointer_held = mouse.down;
    const escape = keys.pressed(input.scan.escape, .none, true);
    if (lobby.mode_open) {
        typed.clear();
        lobby.modeFrame(pointer, escape);
        return null;
    }
    if (lobby.setup_open) {
        typed.clear();
        return lobby.setupFrame(pointer, escape);
    }
    if (lobby.team_open) {
        const chosen = for (std.enums.values(Team)) |team| {
            if (teamOption(team).holds(pointer.at)) break team;
        } else null;
        if (escape or !lobby.teams) lobby.team_open = false;
        if (!pointer.down or !lobby.team_open) return null;
        lobby.team_open = false;
        return if (chosen) |team| .{ .choose_team = team } else null;
    }
    lobby.scrollPlayers(pointer);
    const setup = lobby.sceneChat();
    setup.frame(lobby.notices, &lobby.older_chat, pointer, &lobby.chat_hover);
    const was_focused = lobby.editor.focused;
    if (lobby.editor.frameIn(setup.entry(), pointer, keys, typed, escape)) |line| {
        lobby.older_chat = 0;
        return .{ .send_chat = line };
    }
    if (escape) return if (was_focused) null else .leave;
    lobby.hover = lobby.controlAt(pointer.at);
    if (!pointer.down) return null;
    if (lobby.mission != null and lobby.role == .host and lobby.rosterPanel().holds(pointer.at)) {
        lobby.selected = lobby.pilotAt(pointer.at);
    }
    const control = lobby.hover orelse return null;
    if (control == .mode) lobby.preview = @fromBackingInt(@as(u8, @intCast(@min(scenario_options.len - 1, @divFloor(@max(pointer.at[1] - mode_first_y, 0), mode_step)))));
    return lobby.activate(control);
}

fn activate(lobby: *Lobby, control: Control) ?Action {
    return switch (control) {
        .back => .leave,
        .main_menu => .main_menu,
        .quit => .quit,
        .launch => .launch,
        .new_campaign => .new_campaign,
        .load_campaign => .load_campaign,
        .difficulty => next: {
            lobby.difficulty = harder(lobby.difficulty);
            break :next null;
        },
        .ready => .{ .ready = !lobby.isReady(lobby.local_slot) },
        .remove => .{ .remove = lobby.selectedPilot().? },
        .ship => .choose_ship,
        .teams => .{ .team_play = !lobby.teams },
        .setup => open: {
            lobby.setup_open = true;
            lobby.option_under = null;
            break :open null;
        },
        .ai_turrets => .{ .arena_option = .ai_turrets },
        .target_players => .{ .arena_option = .target_players },
        .team => open: {
            lobby.team_open = true;
            lobby.option_under = null;
            break :open null;
        },
        .mode => mode: {
            // The original list and description remain visible. Use the approved picker for
            // expanded descriptions and confirmation.
            lobby.mode_open = true;
            lobby.option_under = null;
            break :mode null;
        },
    };
}

fn pilotName(source: ui.text.Source, slot: usize, name: *const CallSign, fallback: []u8) []const u8 {
    if (name.len != 0) return name.slice();
    const label = source.words(fallback_player);
    return std.fmt.bufPrint(fallback, "{s} {d}", .{ label, slot + 1 }) catch label;
}

fn nameAt(lobby: Lobby, source: ui.text.Source, slot: usize, fallback: []u8) []const u8 {
    if (slot >= lobby.roster.len) return "";
    return if (lobby.roster[slot]) |*pilot| pilotName(source, slot, &pilot.name, fallback) else "";
}

fn drawPlayers(lobby: *const Lobby, surface: ui.draw.Surface, source: ui.text.Source, paging: ?ui.draw.Surface) !void {
    const coop = lobby.mission != null;
    const panel = lobby.rosterPanel();
    const left = panel.x + 4;
    const right = panel.x + panel.width - 4;
    const heading = panel.y - 17;
    const list = lobby.playerWindow();
    const label: Label = if (coop) .stringOr(0x142, "STATUS") else .stringOr(0x2C2, "TEAM");
    try surface.text(.small, .{ left, heading }, source.words(players_label), .plain, .left);
    try surface.text(.small, .{ right, heading }, source.words(label), .plain, .right);
    surface.box(panel);
    if (list.count > list.shown) {
        const pager = playerPager(panel);
        if (paging) |arrows| {
            try pager.paintArrows(arrows);
            if (lobby.page_under) |which| try pager.paintLit(arrows, which);
        }
    }
    if (list.count == 0) try surface.text(.small, .{ left, panel.y }, source.words(.stringOr(0x144, "No players found.")), .plain, .left);
    var row: usize = 0;
    for (lobby.roster, 0..) |*entry, slot| {
        const pilot = if (entry.*) |*present| present else continue;
        defer row += 1;
        if (row < list.first) continue;
        if (row == list.end()) break;
        const y = panel.y + @as(i32, if (coop) 0 else 2) + @as(i32, @intCast(row - list.first)) * lobby.rowHeight();
        var fallback: [64]u8 = undefined;
        const selected = if (lobby.selectedPilot()) |adm| adm.slot == slot else false;
        const colour: ui.draw.Colour = if (slot == lobby.local_slot or selected) .bright else .plain;
        const status: Label = if (coop) ready_label else .stringOr(0x310, "N/A");
        const available: i32 = if (coop) 167 else 118;
        try surface.fitted(.small, .{ left, y }, available, pilotName(source, slot, &pilot.name, &fallback), colour, .left);
        if (lobby.teams) {
            drawSwatch(surface, pilot.team, .{ .x = right - 28, .y = y, .width = 28, .height = 11 }, 0);
        } else if (!coop or lobby.isReady(slot)) try surface.text(.small, .{ right, y }, source.words(status), .plain, .right);
    }
}

/// `multiplayer_sessions_draw` (0x0043DA40) uses the stock co-op positions and palette. The
/// transport has already opened the session. It uses the profile callsign and sets the mission
/// when the host starts a new campaign.
fn drawCoop(lobby: *const Lobby, surface: ui.draw.Surface, source: ui.text.Source) !void {
    const host = lobby.role == .host;
    const title: Label = if (host) .stringOr(0x147, "COOPERATIVE MULTIPLAYER HOST") else .stringOr(0x146, "COOPERATIVE MULTIPLAYER JOIN");
    try surface.text(.small, .{ 320, 98 }, source.words(title), .plain, .centre);
    const call: Field = .{ .box = .{ .x = 45, .y = 140, .width = 149, .height = 21 }, .label = callsign };
    var local_name: [64]u8 = undefined;
    var host_name: [64]u8 = undefined;
    if (!host) try call.draw(surface, source, lobby.nameAt(source, lobby.local_slot, &local_name), false);
    try coop_lead.draw(surface, source, if (lobby.dedicated) source.words(.stringOr(0x310, "N/A")) else lobby.nameAt(source, 0, &host_name), false);
    // multiplayer_sessions_screen starts with the installed default (0x0043D020).
    try coop_game.draw(surface, source, source.words(.stringOr(0x414, "New Session")), false);
    var number: [16]u8 = undefined;
    try coop_mission.draw(surface, source, std.fmt.bufPrint(&number, "{d}", .{lobby.mission.?}) catch unreachable, false);
    const lit = lobby.hover == .launch or lobby.hover == .ready;
    try coop_start.draw(surface, lit, !host or lobby.role.host.can_launch);
    if (host) {
        try coop_difficulty.draw(surface, source, source.words(difficultyName(lobby.difficulty)), lobby.hover == .difficulty);
        try coop_new.draw(surface, !lobby.loaded_campaign or lobby.hover == .new_campaign, true);
        try surface.text(.small, .{ 499, 300 }, source.words(.stringOr(0x148, "NEW")), .plain, .left);
        try coop_load.draw(surface, lobby.loaded_campaign or lobby.hover == .load_campaign, true);
        try surface.text(.small, .{ 499, 343 }, source.words(.stringOr(0x149, "LOAD")), .plain, .left);
        try coop_remove.draw(surface, lobby.hover == .remove, lobby.selectedPilot() != null);
        try surface.text(.small, .{ 563, 237 }, source.words(.stringOr(0x2C5, "REMOVE")), .plain, .right);
        try surface.text(.small, .{ 563, 249 }, source.words(fallback_player), .plain, .right);
        try surface.text(.small, .{ 498, 382 }, source.words(.stringOr(0x14A, "START")), .plain, .left);
        try surface.text(.small, .{ 498, 394 }, source.words(game_label), .plain, .left);
    } else {
        try surface.text(.small, .{ 494, 390 }, source.words(if (lobby.isReady(lobby.local_slot)) unready_label else ready_label), .plain, .left);
    }
}

/// The difficulty after `difficulty` as the field steps: easy, medium, hard, and round to easy,
/// as SET GAME DIFFICULTY's right arrow steps it (`pilot_roster.DifficultyDialog`).
fn harder(difficulty: Difficulty) Difficulty {
    return switch (difficulty) {
        .easy => .medium,
        .medium => .hard,
        .hard, _ => .easy,
    };
}

/// The difficulty's name, with the strings of SET GAME DIFFICULTY's table (`0x00430C6E`).
fn difficultyName(difficulty: Difficulty) Label {
    return switch (difficulty) {
        .easy => .stringOr(0x2A7, "EASY"),
        .medium, _ => .stringOr(0x11C, "MEDIUM"),
        .hard => .stringOr(0x2A8, "HARD"),
    };
}

/// `session_loadout_draw` (0x0044CB60) places setup controls and chat beside the pilot list.
/// The detailed mode and illustrated fighter pickers are OpenReliant additions.
fn drawArena(lobby: *const Lobby, surface: ui.draw.Surface, source: ui.text.Source) !void {
    const host = lobby.role == .host;
    const title: Label = if (host) .stringOr(0x2C1, "DEATHMATCH HOST") else .stringOr(0x2D3, "DEATHMATCH JOIN");
    try surface.text(.small, .{ 320, if (host) 98 else 95 }, source.words(title), .plain, .centre);
    const local: Field = .{ .box = .{ .x = 45, .y = 126, .width = 149, .height = 21 }, .label = if (host) role_label else callsign };
    var local_name: [64]u8 = undefined;
    var host_name: [64]u8 = undefined;
    try local.draw(surface, source, lobby.nameAt(source, lobby.local_slot, &local_name), false);
    const selected: Field = .{ .box = .{ .x = 45, .y = 202, .width = 149, .height = 18 }, .label = game_label };
    if (host) {
        try surface.text(.small, .{ 49, 147 }, source.words(game_label), .plain, .left);
        surface.box(mode_list);
        for (scenario_options, 0..) |label, index| {
            const colour: ui.draw.Colour = if (@backingInt(lobby.scenario) == index) .bright else .plain;
            try surface.fitted(.small, .{ 48, mode_first_y + mode_step * @as(i32, @intCast(index)) }, mode_list.width - 6, source.words(label), colour, .left);
        }
    } else {
        try arena_lead.draw(surface, source, if (lobby.dedicated) source.words(.stringOr(0x310, "N/A")) else lobby.nameAt(source, 0, &host_name), false);
        try selected.draw(surface, source, source.words(scenario_options[@backingInt(lobby.scenario)]), false);
    }
    const member = if (lobby.local_slot < lobby.roster.len) lobby.roster[lobby.local_slot] else null;
    const team = if (member) |pilot| pilot.team else .first;
    try team_field.draw(surface, source, if (lobby.teams) "" else source.words(.stringOr(0x310, "N/A")), lobby.hover == .team);
    if (lobby.teams) {
        drawSwatch(surface, team, team_field.box, 2);
        try team_arrow.draw(surface, lobby.hover == .team or lobby.team_open, true);
    }
    for (arena_switches) |setting| {
        if (setting.visible(lobby)) try setting.draw(lobby, surface, source);
    }
    try ship_field.draw(surface, source, source.words(ShipPicker.label(lobby.ship)), lobby.hover == .ship);
    try ship_arrow.draw(surface, lobby.hover == .ship, true);
    try surface.text(.small, .{ 205, 185 }, source.words(.stringOr(0x2C4, "GAME DESCRIPTION")), .plain, .left);
    surface.box(description_box);
    var room: [2048]u8 = undefined;
    const words = descriptionText(lobby.scenario, source, &room);
    const scroll = if (lobby.description_for == lobby.scenario) lobby.description_y else 0;
    try surface.within(description_text).wrapped(.small, .{ description_text.x, description_text.y - scroll }, words, .plain, .left, description_lines);
    try description_arrows.paint(surface, lobby.description_hover);
    if (host) try arena_start.draw(surface, lobby.hover == .launch, lobby.role.host.can_launch);
    // A dedicated server's two words are OpenReliant's own.
    const top: Label = if (host)
        .stringOr(0x5B6, "START")
    else if (lobby.dedicated)
        named.waiting
    else
        .stringOr(0x30E, "WAITING");
    // **Improvement:** a dedicated server has no host to wait for. Its lobby waits for pilots.
    const bottom: Label = if (host)
        .stringOr(0x5B7, "GAME")
    else if (lobby.dedicated)
        named.for_pilots
    else
        .stringOr(0x30F, "FOR HOST");
    try surface.text(.small, .{ 496, 384 }, source.words(top), .plain, .left);
    try surface.text(.small, .{ 496, 396 }, source.words(bottom), .plain, .left);
}

pub fn draw(lobby: *const Lobby, canvas: canvas_module.Canvas, art: *hud.Art, paging_art: ?*hud.Art) !void {
    const painter: skin.Painter = .{ .canvas = canvas, .art = art };
    const surface = painter.surface();
    const source = canvas.strings.source();
    const paging_painter: skin.Painter = .{ .canvas = canvas, .art = paging_art };
    const paging = if (paging_art != null) paging_painter.surface() else null;
    if (lobby.mission == null) try lobby.drawArena(surface, source) else try lobby.drawCoop(surface, source);
    try lobby.drawPlayers(surface, source, paging);
    try lobby.sceneChat().draw(surface, source, lobby.notices, lobby.older_chat, lobby.chat_hover, &lobby.editor, lobby.caret);
    const back = if (lobby.mission == null) arena_back else coop_back;
    try back.draw(surface, lobby.hover == .back, true);
    try surface.text(.small, .{ if (lobby.mission == null) 351 else 353, 421 }, source.words(cancel), .plain, .left);
    try main_menu_button.draw(surface, lobby.hover == .main_menu, true);
    try surface.text(.small, .{ 287, 441 }, source.words(.stringOr(0xBB, "MAIN MENU")), .plain, .right);
    try quit_button.draw(surface, lobby.hover == .quit, true);
    try surface.text(.small, .{ if (lobby.mission == null) 351 else 353, 441 }, source.words(.stringOr(0xBC, "QUIT")), .plain, .left);
    if (lobby.reach() != null) {
        try skin.button(setup_button).paint(surface, source.words(setup_label), true, lobby.hover == .setup);
    } else if (lobby.role == .host) {
        var number: [8]u8 = undefined;
        var port: [32]u8 = undefined;
        try surface.text(.small, .{ 460, 427 }, source.words(.stringOr(0x1A7, "PORT")), .plain, .left);
        try surface.text(.small, .{ 460, 441 }, source.filled(&port, named.udp, &.{std.mem.print(&number, "{d}", .{lobby.role.host.port}) catch unreachable}), .plain, .left);
    }
    if (lobby.mode_open) try lobby.drawModes(surface, source);
    if (lobby.setup_open) try lobby.drawSetup(surface, source);
    if (lobby.team_open and lobby.teams) for (std.enums.values(Team), 0..) |team, index| {
        const box = teamOption(team);
        surface.box(box);
        drawSwatch(surface, team, box, if (lobby.option_under == index) 0 else 2);
    };
}

fn description(mode: scenarios.Scenario) Label {
    return .stringOr(mode.descriptionString(), mode.record().description);
}

fn teamDescription(mode: scenarios.Scenario) Label {
    return .stringOr(mode.teamPlayString(), switch (mode.record().teams) {
        .most_frags => "The team with the most frags wins.",
        .controls_tower => "The tower cannot target the team carrying the relay.",
        .none => "No.",
    });
}

fn descriptionText(mode: scenarios.Scenario, source: ui.text.Source, room: []u8) []const u8 {
    const text = source.words(description(mode));
    return std.fmt.bufPrint(room, "{s}\n\n{s}\n{s}", .{ text, source.words(team_play), source.words(teamDescription(mode)) }) catch text;
}

fn drawModes(lobby: *const Lobby, surface: ui.draw.Surface, source: ui.text.Source) !void {
    const top = 107;
    const modal: Area = .{ .x = 44, .y = top, .width = 552, .height = modal_actions_y + 35 - top };
    surface.raised(modal);
    try surface.text(.title, .{ 72, 122 }, source.words(change_mode), .bright, .left);
    try choices.drawList(surface, source, modal_rows, &scenario_options, @backingInt(lobby.preview), lobby.option_under);
    const heading = scenario_options[@backingInt(lobby.preview)];
    try surface.text(.small, .{ 261, modal_rows.y + 3 }, source.words(heading), .bright, .left);
    try surface.wrapped(.small, .{ 261, details_y }, source.words(description(lobby.preview)), .plain, .left, details_lines);
    try surface.text(.small, .{ 261, team_heading_y }, source.words(team_play), .bright, .left);
    try surface.wrapped(.small, .{ 261, team_heading_y + 15 }, source.words(teamDescription(lobby.preview)), .plain, .left, .{ .width = 302, .height = 14, .most = 2 });
    try skin.button(modal_cancel).paint(surface, source.words(cancel), true, false);
    try skin.button(modal_select).paint(surface, source.words(select_mode), true, false);
}

test "the retail lobby gates launch, host options and guest readiness" {
    const guests = [_]?Pilot{ .{ .generation = 1 }, .{ .generation = 2 } };
    var lobby: Lobby = .{ .role = .guest, .roster = &guests, .local_slot = 1 };
    try std.testing.expectEqual(Control.ship, lobby.controlAt(ship_field.box.middle()).?);
    try std.testing.expectEqual(null, lobby.controlAt(mode_list.middle()));
    lobby.role = .{ .host = .{ .port = 27020 } };
    try std.testing.expectEqual(Control.mode, lobby.controlAt(mode_list.middle()).?);
    try std.testing.expectEqual(null, lobby.controlAt(arena_start.box.middle()));
    lobby.role.host.can_launch = true;
    try std.testing.expectEqual(Control.launch, lobby.controlAt(arena_start.box.middle()).?);
    lobby.role = .guest;
    lobby.mission = 1;
    try std.testing.expectEqual(Control.ready, lobby.controlAt(coop_start.box.middle()).?);
    try std.testing.expectEqual(null, lobby.controlAt(ship_field.box.middle()));
}

test "the co-op host's DIFFICULTY field steps the difficulty, and a guest has none" {
    const crew = [_]?Pilot{ .{ .generation = 1 }, .{ .generation = 2 } };
    var lobby: Lobby = .{ .role = .{ .host = .{ .port = 27020 } }, .roster = &crew, .local_slot = 0, .mission = 1 };
    try std.testing.expectEqual(Control.difficulty, lobby.controlAt(coop_difficulty.box.middle()).?);
    try std.testing.expectEqual(Difficulty.easy, lobby.difficulty);
    for ([_]Difficulty{ .medium, .hard, .easy }) |next| {
        lobby.difficulty = harder(lobby.difficulty);
        try std.testing.expectEqual(next, lobby.difficulty);
    }
    try std.testing.expectEqualStrings("HARD", difficultyName(.hard).fallback.english);
    // A guest's lobby, and an arena's, have no such field.
    lobby.role = .guest;
    try std.testing.expectEqual(null, lobby.controlAt(coop_difficulty.box.middle()));
    lobby.role = .{ .host = .{ .port = 27020 } };
    lobby.mission = null;
    try std.testing.expect(lobby.controlAt(coop_difficulty.box.middle()) != Control.difficulty);
}

test "the retail roster fits all stock slots and scrolls within its frame" {
    const names: [10]?Pilot = @splat(.{ .generation = 1 });
    var lobby: Lobby = .{ .role = .guest, .roster = &names, .local_slot = 7 };
    const panel = lobby.rosterPanel();
    try std.testing.expectEqual(8, lobby.playerWindow().shown);
    lobby.scrollPlayers(.{ .at = panel.middle(), .wheel = -8 });
    try std.testing.expectEqual(names.len, lobby.playerWindow().end());
    lobby.roster = names[0..2];
    lobby.scrollPlayers(.{});
    try std.testing.expectEqual(0, lobby.first_pilot);
    lobby.mission = 1;
    try std.testing.expectEqual(4, lobby.playerWindow().shown);
}

test "each click requests readiness once even while the mouse is held" {
    var lobby: Lobby = .{ .role = .guest, .roster = &.{}, .local_slot = 1, .mission = 1 };
    var keys: input.Keyboard = .{};
    var typed: Typed = .{};
    const click: canvas_module.Pointer = .{ .at = coop_start.box.middle(), .down = true };
    const window = canvas_module.size;
    try std.testing.expect(lobby.frame(click, &keys, &typed, window).?.ready);
    lobby.ready.set(1);
    try std.testing.expectEqual(null, lobby.frame(click, &keys, &typed, window));
    try std.testing.expectEqual(null, lobby.frame(.{}, &keys, &typed, window));
    try std.testing.expect(!lobby.frame(click, &keys, &typed, window).?.ready);
}

test "a guest in slot zero of a dedicated host starts out not ready" {
    var lobby: Lobby = .{ .role = .guest, .roster = &.{}, .local_slot = 0, .mission = 1, .dedicated = true };
    var keys: input.Keyboard = .{};
    var typed: Typed = .{};
    const click: canvas_module.Pointer = .{ .at = coop_start.box.middle(), .down = true };
    try std.testing.expect(lobby.frame(click, &keys, &typed, canvas_module.size).?.ready);
    // A player host's own pilot is always ready.
    lobby.dedicated = false;
    try std.testing.expect(lobby.isReady(0));
}

test "co-op help follows the guest's readiness and clears behind a modal" {
    var lobby: Lobby = .{ .role = .guest, .roster = &.{}, .local_slot = 1, .mission = 1 };
    const start = coop_start.box.middle();
    lobby.updateHelp(start, 1000);
    try std.testing.expectEqual(null, lobby.shown_help);
    lobby.updateHelp(start, 1100);
    try std.testing.expectEqual(0x598, lobby.shown_help.?.string);
    lobby.ready.set(1);
    lobby.updateHelp(start, 1101);
    try std.testing.expectEqual(0x5A7, lobby.shown_help.?.string);
    lobby.updateHelp(null, 1102);
    try std.testing.expectEqual(null, lobby.shown_help);
    lobby.updateHelp(start, 1103);
    try std.testing.expectEqual(null, lobby.shown_help);
}

test {
    std.testing.refAllDecls(@This());
}

test "a host chooses who its game is open to, and copies its invite" {
    var keys: input.Keyboard = .{};
    var typed: Typed = .{};
    var lobby: Lobby = .{ .role = .{ .host = .{ .port = 27020 } }, .roster = &.{}, .local_slot = 0 };
    const click = struct {
        fn at(clicked: *Lobby, held: *input.Keyboard, text: *Typed, point: [2]i32) ?Action {
            _ = clicked.frame(.{ .at = point }, held, text, .{ 640, 480 });
            return clicked.frame(.{ .at = point, .down = true }, held, text, .{ 640, 480 });
        }
    }.at;
    // A game that can only be a LAN game has no setup to open.
    try std.testing.expectEqual(null, click(&lobby, &keys, &typed, setup_button.middle()));
    try std.testing.expect(!lobby.setup_open);
    lobby.role.host.reach = .lan;
    try std.testing.expectEqual(null, click(&lobby, &keys, &typed, setup_button.middle()));
    try std.testing.expect(lobby.setup_open);
    // A LAN game can't be listed. The internet switch opens it to invited players first.
    try std.testing.expectEqual(null, click(&lobby, &keys, &typed, listed_switch.box().middle()));
    try std.testing.expectEqual(Reach.invite, click(&lobby, &keys, &typed, internet_switch.box().middle()).?.open_to);
    lobby.role.host.reach = .invite;
    try std.testing.expectEqual(Reach.public, click(&lobby, &keys, &typed, listed_switch.box().middle()).?.open_to);
    lobby.role.host.reach = .public;
    try std.testing.expectEqual(Reach.invite, click(&lobby, &keys, &typed, listed_switch.box().middle()).?.open_to);
    try std.testing.expectEqual(Reach.lan, click(&lobby, &keys, &typed, internet_switch.box().middle()).?.open_to);
    // An invite is copied only once there is one, from its button or its field.
    lobby.role.host.reach = .invite;
    lobby.role.host.invite = .preparing;
    try std.testing.expectEqual(null, click(&lobby, &keys, &typed, invite_copy.middle()));
    lobby.role.host.invite = .{ .ready = .{ .text = "orl3:directory.example/key/session" } };
    try std.testing.expect(click(&lobby, &keys, &typed, invite_copy.middle()).? == .copy_invite);
    try std.testing.expect(click(&lobby, &keys, &typed, invite_box.middle()).? == .copy_invite);
    // While it is up, the lobby under it takes no clicks, and OK closes it.
    try std.testing.expectEqual(null, click(&lobby, &keys, &typed, coop_back.box.middle()));
    try std.testing.expect(lobby.setup_open);
    try std.testing.expectEqual(null, click(&lobby, &keys, &typed, setup_done.middle()));
    try std.testing.expect(!lobby.setup_open);
    // A guest has none.
    lobby.role = .guest;
    try std.testing.expectEqual(null, click(&lobby, &keys, &typed, setup_button.middle()));
    try std.testing.expect(!lobby.setup_open);
}
