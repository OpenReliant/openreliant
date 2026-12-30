//! **Improvement:** OpenReliant's server browser replaces StarLancer's connection providers on screen 14
//! (0x00432FC0). It uses the buttons from multiplayer_connection_draw (0x004345B0).
const std = @import("std");
const canvas_module = @import("canvas.zig");
const ui = @import("../../ui.zig");
const Area = ui.layout.Area;
const hud = @import("../hud.zig");
const language = @import("../language.zig");
const winmain = @import("../winmain.zig");
const input = @import("../../input.zig");
const menus = @import("menus.zig");
const dialog = @import("dialog.zig");
const skin = @import("skin.zig");
pub const ShipPicker = @import("connection/ship_picker.zig");
const scenarios = @import("../dmscenarios.zig");
pub const HostChoice = @import("connection/host_choice.zig");
pub const Lobby = @import("connection/lobby.zig");

/// The screen's own text, by the names a translation replaces it by.
pub const named = struct {
    pub const joined: ui.text.Ref = .of("multiplayer.joined", "JOINED");
    pub const waiting: ui.text.Ref = .of("multiplayer.waiting_for_pilots", "WAITING FOR PILOTS");
    pub const leave_hint: ui.text.Ref = .of("multiplayer.leave_hint", "MAIN MENU TO LEAVE");
    pub const no_sessions: ui.text.Ref = .of("multiplayer.no_sessions", "No sessions found");
    pub const no_internet: ui.text.Ref = .of("multiplayer.no_internet", "Internet discovery unavailable");
    pub const no_lan: ui.text.Ref = .of("multiplayer.no_lan", "LAN discovery unavailable");
    pub const refresh: ui.text.Ref = .of("multiplayer.refresh", "REFRESH");
    pub const connect: ui.text.Ref = .of("multiplayer.connect", "CONNECT");
    pub const ping: ui.text.Ref = .of("multiplayer.ping", "PING");
    pub const direct_connect: ui.text.Ref = .of("multiplayer.direct_connect", "DIRECT CONNECT");
    pub const address_hint: ui.text.Ref = .of("multiplayer.address_hint", "IP address or invite");
    /// The tooltips of the buttons OpenReliant adds.
    pub const help_connect: ui.text.Ref = .of("multiplayer.help_connect", "Connect to the host at the entered address.");
    pub const help_host: ui.text.Ref = .of("multiplayer.help_host", "Choose a co-op or deathmatch game to host.");
    /// The tooltip of a game this version can't join: `{1}` is its protocol and `{2}` this one's.
    pub const incompatible: ui.text.Ref = .of("multiplayer.incompatible", "Incompatible server version: {1} (have {2})");
};
const Connection = @This();
const tooltips = @import("../itac/tooltips.zig");

/// Where the browser's panels and controls are in a window. The browser fits the 4:3 backdrop. On
/// larger windows its text and controls grow more slowly than the window (`menus.density`), so its
/// panels hold more, leaving room for more server rows. The panels are the browser's template's
/// (`menus.browser`), and each control is placed from them.
const Layout = struct {
    pub const inset = skin.panel_inset;
    pub const footer_inset = 12;
    // Shapes 0x17 and 0x18 start one sprite pixel to the left of their anchor.
    pub const button_left_overhang = 1;
    // The button's last painted row is 13 layout units below the hit target's top.
    pub const button_last_row = 13;
    pub const row_height = 21;
    pub const Control = enum { internet, lan, refresh, host, selected, connect, fighter, back };
    pub const Point = [2]i32;

    /// The browser's panels solved for the window (`menus.browser`), which the points of the backdrop
    /// are mapped by.
    solved: ui.layout.Solved,
    share: f32,
    list: Area,
    details: Area,
    field: Area,

    pub fn init(window: [2]u32) Layout {
        const solved = menus.templateOf(.browser).solve(window, &.{});
        return .{
            .solved = solved,
            .share = solved.share,
            .list = solved.areas[menus.panel(menus.browser, "list")],
            .details = solved.areas[menus.panel(menus.browser, "details")],
            .field = solved.areas[menus.panel(menus.browser, "field")],
        };
    }

    /// The point `from` of the backdrop, on the screen the browser's text and controls are drawn on.
    pub fn point(browser: Layout, from: Point) Point {
        return browser.solved.point(from);
    }

    /// Convert a browser hit box to the backdrop's normal coordinates for stock tooltips.
    pub fn backdropRect(browser: Layout, rect: Area) Area {
        return browser.solved.onDesign(rect);
    }

    /// Where the title starts, on the backdrop. The title, the buttons and the SHIP field are
    /// drawn at full size in every window, as the other screens' are. The panels' contents are
    /// drawn at the share.
    pub const title_at: Point = .{ 48, 101 };
    const sources_y = 139;
    const navigation_y = 437;
    /// How tall the address's field is at full size, which CONNECT stands a unit below the top of.
    const field_height = 23;

    /// Where the button `which` stands on the backdrop: the lists' buttons above the panels,
    /// JOIN in the corner of the chosen game's panel, CONNECT beside the address's field, level
    /// with its middle, and MAIN MENU at the bottom.
    pub fn control(layout: Layout, which: Control) Area {
        const games = layout.backdropRect(layout.list);
        const chosen = layout.backdropRect(layout.details);
        const field = layout.backdropRect(layout.field);
        const width: i32 = switch (which) {
            .internet, .selected, .host, .back => 108,
            .refresh, .connect => 96,
            .lan => 146,
            .fighter => 140,
        };
        const x: i32, const y: i32 = switch (which) {
            .internet => .{ games.x, sources_y },
            .lan => .{ games.x + 108, sources_y },
            .refresh => .{ games.right() - width, sources_y },
            .host => .{ chosen.right() - width, sources_y },
            .selected => .{ chosen.x + footer_inset + button_left_overhang, chosen.bottom() - footer_inset - button_last_row },
            .connect => .{ chosen.x + inset, field.y + 1 + @divTrunc(field.height - field_height, 2) },
            .fighter => .{ title_at[0] + 218, navigation_y },
            .back => .{ title_at[0], navigation_y },
        };
        return .{ .x = x, .y = y, .width = width, .height = 20 };
    }

    pub fn rows(layout: Layout) usize {
        return @intCast(@divTrunc(layout.list.height - row_height - inset, row_height));
    }

    pub fn rowTop(layout: Layout, offset: usize) i32 {
        return layout.list.y + row_height + @as(i32, @intCast(offset)) * row_height;
    }
};

pub const background = "interface\\sinfade.tga";
pub const shapes = "interface\\frntend3.spr";
pub const Source = enum { internet, lan };
/// The longest address or invite the field takes.
pub const max_target = 224;
pub const Server = struct {
    name: []const u8,
    description: []const u8,
    mode: []const u8,
    players: u16,
    capacity: u16,
    ping_ms: ?u16 = null,
    target: []const u8,
    protocol: ?u32 = null,
};
const chat = @import("../chat.zig");

pub const Debrief = @import("connection/debrief.zig");
pub const DebriefCrew = @import("connection/debrief_crew.zig");

pub const Action = union(enum) { send_chat: chat.Line, back, quit, host_lan: HostChoice.Kind, leave_session, launch_session, new_campaign, load_campaign, save_campaign, lobby_ready: bool, remove_lobby_pilot: Lobby.Admission, debrief_choice: DebriefCrew.Choice, choose_ship: scenarios.Fighter, choose_team: Lobby.Team, team_play: bool, arena_option: @import("../deathmatch.zig").Options.Setting, join: []const u8, open_to: Lobby.Reach, copy_invite };
pub const Label = ui.text.Ref;

/// The address or invite typed. An invite through a directory holds its URL, a key and a
/// session, which is longer than any address.
address: language.Text(max_target) = .{},
message: Label = .none,
busy: bool = false,
/// Set while the pilot has joined a server that starts its arena by itself and waits for more
/// pilots: the list then says so in place of the servers.
/// **Improvement:** OpenReliant's own, for its dedicated servers.
waiting: ?Waiting = null,
host_available: bool = false,
discovery_available: bool = false,
refresh_requested: bool = false,
host_choice: ?HostChoice = null,
lobby: ?Lobby = null,
debrief: ?Debrief = null,
fighter: scenarios.Fighter = .predator,
ship_picker: ?ShipPicker = null,
source: Source = .internet,
// The discovery source owns the strings while its list is displayed.
listings: std.EnumArray(Source, []const Server) = .initFill(&.{}),
selected: usize = 0,
first: usize = 0,
editing: bool = true,
hover: ?Layout.Control = null,
quit_prompt: ?dialog.Confirm = null,
help: tooltips.Tooltips = .{},
shown_help: ?tooltips.Tooltip = null,
protocol: ?u16 = null,
compatibility_help: [80]u8 = undefined,

/// How many pilots have joined the server waited on, and how many it takes.
pub const Waiting = struct {
    joined: u8,
    limit: u8,

    /// The lines the list shows while the pilot waits.
    fn lines(waiting: Waiting, source: ui.text.Source, buffer: *[48]u8) [3][]const u8 {
        const joined = source.words(named.joined);
        const count = std.fmt.bufPrint(buffer, "{d} / {d} {s}", .{ waiting.joined, waiting.limit, joined }) catch joined;
        return .{ source.words(named.waiting), count, source.words(named.leave_hint) };
    }
};

pub fn updateHelp(screen: *Connection, source: ui.text.Source, at: [2]i32, window: [2]u32, ticks: u32) void {
    screen.shown_help = null;
    if (screen.ship_picker != null or screen.quit_prompt != null or screen.lobby != null or screen.debrief != null or screen.busy) {
        screen.help = .{};
        return;
    }
    if (screen.host_choice != null) {
        if (screen.help.update(&HostChoice.help, at, ticks)) |index| screen.shown_help = HostChoice.help[index];
        return;
    }
    const layout = Layout.init(window);
    const list = screen.servers();
    const point = layout.point(at);
    const first = @min(screen.first, list.len -| layout.rows());
    if (layout.list.holds(point) and point[1] >= layout.rowTop(0)) {
        const row: usize = @intCast(@divTrunc(point[1] - layout.rowTop(0), Layout.row_height));
        const index = first + row;
        if (row < layout.rows() and index < list.len and !screen.compatible(list[index])) {
            const rect: Area = .{ .x = layout.list.x, .y = layout.rowTop(row), .width = layout.list.width, .height = Layout.row_height };
            var numbers: [2][12]u8 = undefined;
            const label = source.filled(&screen.compatibility_help, named.incompatible, &.{
                std.mem.print(&numbers[0], "{d}", .{list[index].protocol.?}) catch unreachable,
                std.mem.print(&numbers[1], "{d}", .{screen.protocol.?}) catch unreachable,
            });
            const tips = [_]tooltips.Tooltip{.{ .rect = .of(layout.backdropRect(rect)), .string = std.math.maxInt(u16), .fallback = label }};
            if (screen.help.update(&tips, at, ticks)) |tip| screen.shown_help = tips[tip];
            return;
        }
    }
    // multiplayer_connection_screen registers provider and session help at 0x004338E8.
    const tips = [_]tooltips.Tooltip{
        .{ .rect = .of(layout.control(.internet)), .string = 0x583, .fallback = "Browse Internet games." },
        .{ .rect = .of(layout.control(.lan)), .string = 0x580, .fallback = "Browse games on the local network." },
        .{ .rect = .of(layout.backdropRect(layout.field)), .string = 0x589, .fallback = "Enter the host's IP address." },
        .own(.of(layout.control(.connect)), named.help_connect),
        .{ .rect = .of(layout.control(.selected)), .string = 0x586, .fallback = "Join the selected game." },
        .own(.of(if (screen.host_available) layout.control(.host) else .{}), named.help_host),
        .{ .rect = .of(layout.control(.fighter)), .string = 0x5A3, .fallback = "Choose a fighter to fly." },
    };
    if (screen.help.update(&tips, at, ticks)) |index| screen.shown_help = tips[index];
}

pub fn takesText(screen: *const Connection) bool {
    if (screen.host_choice != null or screen.ship_picker != null or screen.quit_prompt != null) return false;
    if (screen.debrief) |debrief| return debrief.editor.focused;
    if (screen.lobby) |lobby| return lobby.editor.focused and !lobby.mode_open;
    return screen.editing and !screen.busy;
}

fn servers(screen: *const Connection) []const Server {
    return screen.listings.get(screen.source);
}

/// Shows `rows` as the list of `source`. The selection stays on the same game when a refresh
/// changes the order or the player counts.
pub fn replaceListings(screen: *Connection, source: Source, rows: []const Server) void {
    const shown = screen.listings.get(source);
    const selected = if (screen.source == source and screen.selected < shown.len) shown[screen.selected].target else null;
    var match: ?usize = null;
    if (selected) |target| for (rows, 0..) |row, index| {
        if (std.mem.eql(u8, target, row.target)) {
            match = index;
            break;
        }
    };
    screen.listings.set(source, rows);
    if (screen.source == source) {
        screen.selected = match orelse 0;
        if (match == null) screen.first = 0;
    }
}

fn compatible(screen: *const Connection, server: Server) bool {
    return if (screen.protocol) |ours| if (server.protocol) |theirs| ours == theirs else true else true;
}

fn enabled(screen: *const Connection, control: Layout.Control) bool {
    return switch (control) {
        .back => true,
        .internet, .lan, .fighter => !screen.busy,
        .connect => !screen.busy and screen.address.len != 0,
        .selected => !screen.busy and screen.selected < screen.servers().len and screen.compatible(screen.servers()[screen.selected]),
        .host => screen.host_available and !screen.busy,
        .refresh => screen.discovery_available and !screen.busy,
    };
}

pub fn presentMenu(screen: *Connection, p: *input.menu.Panel, words: ui.text.Source) ?Action {
    if (screen.quit_prompt != null) {
        const yes = p.question("quit", "Exit game?", "Close OpenReliant") orelse return null;
        screen.quit_prompt = null;
        return if (yes) .quit else null;
    }
    if (screen.ship_picker != null) {
        p.begin("ships", "Choose ship", "Choose your fighter");
        for (std.enums.values(scenarios.Fighter)) |ship| {
            if (p.button(@tagName(ship), words.words(ShipPicker.label(ship)), "Select ship")) {
                screen.ship_picker = null;
                if (screen.lobby) |*lobby| {
                    lobby.ship = ship;
                    return .{ .choose_ship = ship };
                }
                screen.fighter = ship;
                return null;
            }
        }
        if (p.button("back", "Back", "Keep your current ship") or p.back) screen.ship_picker = null;
        return null;
    }
    if (screen.debrief) |*d| {
        p.begin("debrief", "Debriefing", d.history_text[0..d.history_len]);
        p.browse = true;
        for (std.enums.values(DebriefCrew.Choice)) |choice| {
            if (d.crew.permits(d.local_slot, choice) and p.button(@tagName(choice), @tagName(choice), "Mission outcome")) return .{ .debrief_choice = choice };
        }
        if (d.can_save and p.button("save", "Save Game", "Save this campaign")) return .save_campaign;
        if (presentChat(p, d.notices)) |line| return .{ .send_chat = line };
        if (p.button("back", "Leave", "Leave the session") or p.back) return .leave_session;
        return null;
    }
    if (screen.lobby) |*lobby| {
        if (lobby.presentMenu(p, words)) |action| return switch (action) {
            .leave => .leave_session,
            .main_menu => .back,
            .quit => blk: {
                screen.quit_prompt = .{ .message = .{ .string = @import("main_menu.zig").quit_question } };
                break :blk null;
            },
            .launch => .launch_session,
            .new_campaign => .new_campaign,
            .load_campaign => .load_campaign,
            .ready => |x| .{ .lobby_ready = x },
            .remove => |x| .{ .remove_lobby_pilot = x },
            .send_chat => |x| .{ .send_chat = x },
            .choose_team => |x| .{ .choose_team = x },
            .team_play => |x| .{ .team_play = x },
            .arena_option => |x| .{ .arena_option = x },
            .open_to => |x| .{ .open_to = x },
            .copy_invite => .copy_invite,
            .choose_ship => blk: {
                screen.ship_picker = .{ .preview = lobby.ship };
                break :blk null;
            },
        };
        if (presentChat(p, lobby.notices)) |line| return .{ .send_chat = line };
        return null;
    }
    if (screen.host_choice != null) {
        p.begin("host", "Host session", "Choose a session type");
        if (p.button("deathmatch", "Deathmatch", "Start a LAN arena")) {
            screen.host_choice = null;
            return .{ .host_lan = .deathmatch };
        }
        if (p.button("coop", "Cooperative", "Start a co-op campaign")) {
            screen.host_choice = null;
            return .{ .host_lan = .cooperative };
        }
        if (p.button("back", "Back", "Server browser") or p.back) screen.host_choice = null;
        return null;
    }
    p.begin("network", "Multiplayer", words.words(screen.message));
    if (p.button("back", "Main Menu", "Return to main menu") or p.back) return .back;
    if (screen.waiting) |waiting| {
        var buf: [48]u8 = undefined;
        const lines = waiting.lines(words, &buf);
        _ = p.row("waiting", lines[0], lines[1], lines[2], .disabled);
        return null;
    }
    if (screen.busy) {
        _ = p.row("status", "Connecting", "", "", .disabled);
        return null;
    }
    if (p.row("source", "Find games", if (screen.source == .lan) "LAN" else "Internet", "Change discovery source", .adjust)) {
        screen.source = if (screen.source == .internet) .lan else .internet;
        screen.first = 0;
        screen.selected = 0;
        screen.refresh_requested = true;
    }
    if (screen.enabled(.refresh) and p.button("refresh", "Refresh", "Check for servers")) screen.refresh_requested = true;
    if (p.row("ship", "Ship", words.words(ShipPicker.label(screen.fighter)), "Choose fighter", .action)) screen.ship_picker = .{ .preview = screen.fighter };
    if (p.field("address", "Address", screen.address.slice(), "Enter an address or invitation", max_target)) screen.address.set(p.argument.get());
    if (p.row("connect", "Connect", "", "Connect to the address", if (screen.enabled(.connect)) .action else .disabled)) return .{ .join = screen.address.slice() };
    if (p.row("host", "Host session", "", "Create a multiplayer session", if (screen.enabled(.host)) .action else .disabled)) screen.host_choice = .{};
    for (screen.servers(), 0..) |server, i| {
        var buf: [96]u8 = undefined;
        const about = std.mem.print(&buf, "{s} {d}/{d}", .{ server.mode, server.players, server.capacity }) catch "";
        var id: [40]u8 = undefined;
        if (p.row(std.mem.print(&id, "server-{x}", .{std.hash.Wyhash.hash(0, server.target)}) catch continue, server.name, about, server.description, if (screen.compatible(server)) .action else .disabled)) screen.selected = i;
    }
    if (screen.enabled(.selected) and p.button("join", "Join selected", screen.servers()[screen.selected].name)) return .{ .join = screen.servers()[screen.selected].target };
    return null;
}
pub fn presentChat(p: *input.menu.Panel, history: ?*const @import("connection/chat_panel.zig").History) ?chat.Line {
    if (p.field("chat", "Send message", "", "Type a message to send", chat.capacity)) {
        var line: chat.Line = .{};
        line.set(chat.trim(p.argument.get()));
        if (line.len != 0) return line;
    }
    if (history) |lines| for (0..lines.count) |i| {
        const words = lines.line(lines.count - i - 1);
        var id: [32]u8 = undefined;
        _ = p.row(std.mem.print(&id, "message-{d}", .{i}) catch continue, words, "", "", .heading);
    };
    return null;
}

pub fn frame(screen: *Connection, mouse: canvas_module.Pointer, keys: *input.Keyboard, typed: *winmain.Typed, window: [2]u32) ?Action {
    return screen.navigate(mouse, keys, typed, window, null);
}

pub fn navigate(screen: *Connection, mouse: canvas_module.Pointer, keys: *input.Keyboard, typed: *winmain.Typed, window: [2]u32, focus: ?input.navigation.Focus) ?Action {
    if (screen.quit_prompt) |*prompt| {
        typed.clear();
        const confirmed = prompt.respond(mouse, keys.pressed(input.scan.escape, .none, true), focus) orelse return null;
        screen.quit_prompt = null;
        return if (confirmed) .quit else null;
    }
    if (screen.host_choice) |*choice| {
        typed.clear();
        const action = (if (focus) |f| choice.navigate(f) else choice.frame(mouse, keys)) orelse return null;
        screen.host_choice = null;
        return switch (action) {
            .cancel => null,
            .deathmatch => .{ .host_lan = .deathmatch },
            .cooperative => .{ .host_lan = .cooperative },
        };
    }
    if (screen.ship_picker) |*picker| {
        typed.clear();
        const action = (if (focus) |f| picker.navigate(f) else picker.frame(mouse, keys.pressed(input.scan.escape, .none, true))) orelse return null;
        screen.ship_picker = null;
        switch (action) {
            .cancel => return null,
            .select => |ship| {
                if (screen.lobby) |*lobby| {
                    lobby.ship = ship;
                    return .{ .choose_ship = ship };
                }
                screen.fighter = ship;
                return null;
            },
        }
    }
    if (screen.debrief) |*debrief| return switch ((if (focus) |f| debrief.navigate(f) else debrief.frame(mouse, keys, typed)) orelse return null) {
        .leave => .leave_session,
        .save => .save_campaign,
        .choice => |choice| .{ .debrief_choice = choice },
        .message => |line| .{ .send_chat = line },
    };
    if (screen.lobby) |*lobby| return switch ((if (focus) |f| lobby.navigate(f) else lobby.frame(mouse, keys, typed, window)) orelse return null) {
        .leave => .leave_session,
        .main_menu => .back,
        .quit => ask: {
            screen.quit_prompt = .{ .message = .{ .string = @import("main_menu.zig").quit_question } };
            break :ask null;
        },
        .launch => .launch_session,
        .new_campaign => .new_campaign,
        .load_campaign => .load_campaign,
        .ready => |ready| .{ .lobby_ready = ready },
        .remove => |pilot| .{ .remove_lobby_pilot = pilot },
        .send_chat => |line| .{ .send_chat = line },
        .choose_team => |team| .{ .choose_team = team },
        .team_play => |playing| .{ .team_play = playing },
        .arena_option => |setting| .{ .arena_option = setting },
        .open_to => |reach| .{ .open_to = reach },
        .copy_invite => .copy_invite,
        .choose_ship => open: {
            screen.ship_picker = .{ .preview = lobby.ship };
            break :open null;
        },
    };
    const layout = Layout.init(window);
    const at = layout.point(mouse.at);
    const escape = keys.pressed(input.scan.escape, .none, true);
    if (focus) |f| {
        if (f.action == .back) return .back;
        const list = screen.servers();
        if (!screen.busy and list.len != 0 and (f.action == .left or f.action == .right)) {
            screen.selected = f.index(screen.selected, list.len);
            var scroll: canvas_module.Scrolled(usize) = .{ .first = screen.first, .count = list.len, .shown = layout.rows() };
            scroll.reveal(screen.selected);
            screen.first = scroll.first;
        }
        var choices: [std.enums.values(Layout.Control).len]Layout.Control = undefined;
        var n: usize = 0;
        for (std.enums.values(Layout.Control)) |control| {
            if (!screen.enabled(control)) continue;
            choices[n] = control;
            n += 1;
        }
        const vertical: input.navigation.Focus = .{ .action = if (f.action == .left or f.action == .right) null else f.action };
        screen.hover = vertical.choose(Layout.Control, screen.hover, choices[0..n]);
    } else {
        screen.hover = for (std.enums.values(Layout.Control)) |control| {
            if (screen.enabled(control) and layout.control(control).holds(mouse.at)) break control;
        } else null;
    }
    const activate = if (focus) |f| f.action == .accept else mouse.down;
    if (escape or (activate and screen.hover == .back)) return .back;
    if (screen.busy) return null;
    if (activate) {
        if (screen.hover) |control| switch (control) {
            .internet, .lan => {
                screen.source = if (control == .internet) .internet else .lan;
                screen.refresh_requested = true;
                screen.first = 0;
                screen.selected = 0;
                screen.editing = false;
            },
            .fighter => {
                screen.ship_picker = .{ .preview = screen.fighter };
                screen.editing = false;
                return null;
            },
            .selected => return .{ .join = screen.servers()[screen.selected].target },
            .refresh => screen.refresh_requested = true,
            .connect => return .{ .join = screen.address.slice() },
            .host => {
                screen.host_choice = .{};
                screen.editing = false;
                return null;
            },
            else => {},
        } else if (layout.field.holds(at)) {
            screen.editing = true;
        }
    }
    const list = screen.servers();
    var scroll: canvas_module.Scrolled(usize) = .{ .first = @min(screen.first, list.len -| layout.rows()), .count = list.len, .shown = layout.rows() };
    if (focus == null and layout.list.holds(at)) {
        scroll.wheel(mouse.wheel);
        if (mouse.down and at[1] >= layout.rowTop(0)) {
            const index = scroll.first + @as(usize, @intCast(@divTrunc(at[1] - layout.rowTop(0), Layout.row_height)));
            if (index < scroll.end()) {
                screen.selected = index;
                screen.editing = false;
            }
        }
    }
    screen.first = scroll.first;
    while (typed.pop()) |ch| {
        if (!screen.editing) continue;
        if (ch == 8) {
            screen.address.len -|= 1;
        } else if (std.ascii.isPrint(ch) and screen.address.len < screen.address.bytes.len) {
            screen.address.bytes[screen.address.len] = ch;
            screen.address.len += 1;
        }
    }
    if (focus != null) return null;
    if (keys.pressed(@backingInt(input.Key.enter), .none, true) or keys.pressed(@backingInt(input.Key.keypad_enter), .none, true)) {
        if (screen.editing and screen.enabled(.connect)) return .{ .join = screen.address.slice() };
        if (!screen.editing and screen.enabled(.selected)) return .{ .join = list[screen.selected].target };
    }
    return null;
}

const labels = std.EnumArray(Layout.Control, Label).init(.{
    .internet = .stringOr(0xFD, "INTERNET"),
    .lan = .stringOr(0xFC, "LAN"),
    .refresh = named.refresh,
    .host = .stringOr(0x13C, "HOST GAME"),
    .selected = .stringOr(0x13B, "JOIN GAME"),
    .connect = named.connect,
    .fighter = choose_label,
    .back = .stringOr(0xBB, "MAIN MENU"),
});
const title: Label = .stringOr(0x16D, "MULTIPLAYER");
const details: Label = .stringOr(0xE6, "SERVER INFO");
const headers = [4]Label{
    .stringOr(0x137, "SERVER"),
    .stringOr(0x139, "MODE"),
    .stringOr(0x138, "PILOTS"),
    named.ping,
};

fn cells(surface: ui.draw.Surface, layout: Layout, y: i32, words: [4][]const u8, colour: ui.draw.Colour, text_offset: ?i32) !void {
    const list = layout.list;
    var columns: [5]i32 = undefined;
    for (&columns, [_]i32{ 0, 46, 68, 88, 100 }) |*column, percent| column.* = @divTrunc(list.width * percent, 100);
    for (words, columns[0..4], columns[1..], 0..) |word, left, right, i| {
        const cell: Area = .{ .x = list.x + left + Layout.inset, .y = y, .width = right - left - 2 * Layout.inset, .height = Layout.row_height };
        const alignment: ui.draw.Align = if (i == 3) .right else if (i == 2) .centre else .left;
        const x = switch (alignment) {
            .right => cell.right(),
            .centre => cell.middle()[0],
            .left => cell.x,
        };
        if (text_offset) |offset| {
            try surface.within(cell).text(.small, .{ x, y + offset }, word, colour, alignment);
        } else {
            try surface.fitted(.small, .{ x, y }, cell.width, word, colour, alignment);
        }
    }
}

pub fn draw(screen: *const Connection, original: canvas_module.Canvas, art: *hud.Art, dialog_art: *hud.Art, paging_art: ?*hud.Art, fighters: ShipPicker.Art, ticks: u32) !void {
    const layout = Layout.init(original.window);
    var canvas = original;
    canvas.share = layout.share;
    art.global = art.set.paletteAt(0x12);
    defer art.global = art.set.paletteAt(0);
    if (screen.lobby) |*lobby| {
        try lobby.draw(original, art, paging_art);
    } else {
        try screen.drawBrowser(original, canvas, art, layout, ticks);
        if (screen.host_choice) |choice| try choice.draw(original, art, dialog_art);
    }
    if (screen.ship_picker) |picker| try picker.draw(original, art, fighters);
    if (screen.quit_prompt) |prompt| try prompt.draw(original, dialog_art);
}

/// Draws the browser: the title, the buttons and the SHIP field on `backdrop`, at full size, and
/// the panels with their contents on `canvas`, at the share.
fn drawBrowser(screen: *const Connection, backdrop: canvas_module.Canvas, canvas: canvas_module.Canvas, art: *hud.Art, layout: Layout, ticks: u32) !void {
    const painter: skin.Painter = .{ .canvas = canvas, .art = art };
    const surface = painter.surface();
    const full_painter: skin.Painter = .{ .canvas = backdrop, .art = art };
    const full = full_painter.surface();
    const source = canvas.strings.source();
    try full.text(.title, Layout.title_at, source.words(title), .bright, .left);
    surface.panel(layout.list);
    surface.panel(layout.details);
    surface.panel(layout.field);
    try screen.drawList(surface, source, layout, try canvas.rowTextOffset(canvas.fonts.small, Layout.row_height));
    try screen.drawDetails(surface, source, layout);
    try screen.drawAddress(surface, source, layout, ticks);
    for (std.enums.values(Layout.Control)) |control| {
        if (control == .fighter) continue;
        const lit = screen.hover == control or switch (control) {
            .internet => screen.source == .internet,
            .lan => screen.source == .lan,
            .selected => screen.enabled(.selected),
            else => false,
        };
        const button = skin.button(layout.control(control));
        const placed = switch (control) {
            .refresh, .host => button.toRight(),
            else => button,
        };
        try placed.paint(full, source.words(labels.get(control)), screen.enabled(control), lit);
    }
    const choose = layout.control(.fighter);
    try full.text(.small, .{ choose.x - 9, choose.y }, source.words(choose_label), .plain, .right);
    try skin.button(choose).paint(full, source.words(ShipPicker.label(screen.fighter)), !screen.busy, screen.ship_picker != null or screen.hover == .fighter);
}
const choose_label: Label = .stringOr(0x2C3, "SHIP");

fn drawList(screen: *const Connection, surface: ui.draw.Surface, source: ui.text.Source, layout: Layout, text_offset: i32) !void {
    if (screen.waiting) |waiting| {
        var buffer: [48]u8 = undefined;
        const centre = layout.list.middle();
        const lines = waiting.lines(source, &buffer);
        for (lines, 0..) |line, row| {
            const y = centre[1] + (@as(i32, @intCast(row)) - 1) * (Layout.row_height + 4) - Layout.row_height / 2;
            try surface.text(.small, .{ centre[0], y }, line, if (row == 2) .plain else .bright, .centre);
        }
        return;
    }
    var column_names: [headers.len][]const u8 = undefined;
    for (&column_names, headers) |*name, label| name.* = source.words(label);
    try cells(surface, layout, layout.list.y + 3, column_names, .faint, null);
    const list = screen.servers();
    const first = @min(screen.first, list.len -| layout.rows());
    for (list[first..][0..@min(list.len - first, layout.rows())], first..) |server, i| {
        const y = layout.rowTop(i - first);
        const chosen = i == screen.selected;
        if (chosen) surface.fill(layout.list.rowWithin(2, y, Layout.row_height), .chosen);
        var counts: [16]u8 = undefined;
        const Latency = @typeInfo(@FieldType(Server, "ping_ms")).optional.child;
        var ping: [std.fmt.count("{d}", .{std.math.maxInt(Latency)})]u8 = undefined;
        const population = std.fmt.bufPrint(&counts, "{d} / {d}", .{ server.players, server.capacity }) catch unreachable;
        const latency = if (server.ping_ms) |ms| std.fmt.bufPrint(&ping, "{d}", .{ms}) catch unreachable else "?";
        const colour: ui.draw.Colour = if (!screen.compatible(server)) .muted else if (chosen) .bright else .plain;
        try cells(surface, layout, y, .{ server.name, server.mode, population, latency }, colour, text_offset);
    }
    if (list.len == 0) {
        const empty: Label = switch (screen.source) {
            .internet => if (screen.discovery_available) named.no_sessions else named.no_internet,
            // The LAN search needs only the network, which hosting needs too.
            .lan => if (screen.host_available) named.no_sessions else named.no_lan,
        };
        try surface.text(.small, .{ layout.list.x + Layout.inset, layout.rowTop(0) + text_offset }, source.words(empty), .plain, .left);
    }
}

fn drawDetails(screen: *const Connection, surface: ui.draw.Surface, source: ui.text.Source, layout: Layout) !void {
    const list = screen.servers();
    const info = layout.details;
    const body = surface.within(.{ .x = info.x + Layout.inset, .y = info.y + 2, .width = info.width - 2 * Layout.inset, .height = layout.point(.{ 0, layout.control(.selected).y })[1] - info.y - 4 });
    const chosen = if (screen.selected < list.len) list[screen.selected] else null;
    const heading_at: [2]i32 = .{ info.x + Layout.inset, info.y + 3 };
    if (chosen) |server| {
        try body.text(.small, heading_at, server.name, .bright, .left);
    } else {
        try surface.fitted(.small, heading_at, info.width - 2 * Layout.inset, source.words(details), .bright, .left);
    }
    surface.divider(.{ info.x + 2, layout.rowTop(0) }, .{ info.right() - 2, layout.rowTop(0) });
    if (chosen) |s| try body.wrapped(.small, .{ info.x + Layout.inset, layout.rowTop(0) + 2 }, s.description, .plain, .left, .{ .width = info.width - 2 * Layout.inset, .height = 16, .most = layout.rows() });
}

fn drawAddress(screen: *const Connection, surface: ui.draw.Surface, source: ui.text.Source, layout: Layout, ticks: u32) !void {
    const field = layout.field;
    try surface.text(.small, .{ field.x, field.y - 22 }, source.words(direct_connect), .bright, .left);
    const typed: Area = .{ .x = field.x + Layout.inset, .y = field.y + 3, .width = field.width - 2 * Layout.inset, .height = field.height - 3 };
    if (screen.address.len == 0) {
        try surface.within(field).text(.small, .{ typed.x, typed.y }, source.words(address_hint), .faint, .left);
    } else {
        try ui.widgets.paintTyped(surface, typed, .small, screen.address.slice(), "_", screen.editing and !screen.busy and ticks % 50 < 25, .bright);
    }
    const right = layout.details.right();
    try surface.wrapped(.small, .{ field.x, field.bottom() + 2 }, source.words(screen.message), .plain, .left, .{ .width = right - field.x, .height = 16, .most = 2 });
}
const direct_connect: Label = named.direct_connect;
const address_hint: Label = named.address_hint;

test "browser labels use the installed language and fall back for missing strings" {
    const strings: language.Language = .{ .strings = &.{ "Beitreten", " " } };
    const source = strings.source();
    try std.testing.expectEqualStrings("Beitreten", source.words(.stringOr(1, "Join")));
    try std.testing.expectEqualStrings("Host", source.words(.stringOr(2, "Host")));
    try std.testing.expectEqualStrings("Connect", source.words(.{ .words = "Connect" }));
}

test "a server with a different protocol cannot be joined from the list" {
    const incompatible: Server = .{
        .name = "Old server",
        .description = "",
        .mode = "Deathmatch",
        .players = 0,
        .capacity = 8,
        .target = "127.0.0.1:27020",
        .protocol = 27,
    };
    var screen: Connection = .{ .protocol = 28 };
    screen.listings.set(.internet, &.{incompatible});
    try std.testing.expect(!screen.enabled(.selected));
    const layout = Layout.init(.{ 800, 600 });
    const point = layout.backdropRect(.{ .x = layout.list.x, .y = layout.rowTop(0), .width = layout.list.width, .height = Layout.row_height }).middle();
    screen.updateHelp(.english, point, .{ 800, 600 }, 1000);
    screen.updateHelp(.english, point, .{ 800, 600 }, 1100);
    try std.testing.expectEqualStrings("Incompatible server version: 27 (have 28)", screen.shown_help.?.fallback);
}

test "the browser only offers hosting when the transport is available" {
    const size = [2]u32{ 640, 480 };
    const layout = Layout.init(size);
    const click: canvas_module.Pointer = .{ .at = layout.control(.host).middle(), .down = true };
    var screen: Connection = .{};
    var keys: input.Keyboard = .{};
    var typed: winmain.Typed = .{};
    try std.testing.expectEqual(null, screen.frame(click, &keys, &typed, size));

    screen.host_available = true;
    try std.testing.expectEqual(null, screen.frame(click, &keys, &typed, size));
    try std.testing.expect(screen.host_choice != null);
    keys.down[@backingInt(input.Key.enter)] = true;
    keys.read();
    try std.testing.expect(screen.frame(.{}, &keys, &typed, size).? == .host_lan);
    try std.testing.expectEqual(null, screen.host_choice);
    screen.busy = true;
    try std.testing.expectEqual(null, screen.frame(click, &keys, &typed, size));
}

test "a LAN game of another protocol revision can't be joined, as on the Internet list" {
    const older: Server = .{ .name = "Rook", .description = "", .mode = "Co-op", .players = 1, .capacity = 4, .target = "a", .protocol = 36 };
    var screen: Connection = .{ .source = .lan, .protocol = 37 };
    screen.replaceListings(.lan, &.{older});
    try std.testing.expect(!screen.compatible(older));
    try std.testing.expect(!screen.enabled(.selected));
    var current = older;
    current.protocol = 37;
    screen.replaceListings(.lan, &.{current});
    try std.testing.expect(screen.enabled(.selected));
}

test "a refreshed list keeps the selected game, and another list leaves it alone" {
    const first: Server = .{ .name = "Rook", .description = "", .mode = "Co-op", .players = 1, .capacity = 4, .target = "a" };
    const second: Server = .{ .name = "Falcon", .description = "", .mode = "Tag Bomb", .players = 2, .capacity = 8, .target = "b" };
    var screen: Connection = .{ .source = .lan };
    screen.replaceListings(.lan, &.{ first, second });
    screen.selected = 1;
    // The refresh lists Falcon first now.
    screen.replaceListings(.lan, &.{ second, first });
    try std.testing.expectEqual(0, screen.selected);
    // The Internet list changes without moving the LAN selection.
    screen.replaceListings(.internet, &.{first});
    try std.testing.expectEqual(0, screen.selected);
    // A game that is gone takes the selection back to the top.
    screen.selected = 1;
    screen.first = 1;
    screen.replaceListings(.lan, &.{second});
    try std.testing.expectEqual(0, screen.selected);
    try std.testing.expectEqual(0, screen.first);
}

test "browser selection and direct entry submit independent targets" {
    const size = [2]u32{ 640, 480 };
    const layout = Layout.init(size);
    const server: Server = .{
        .name = "Squadron",
        .description = "Friday games",
        .mode = "Training",
        .players = 1,
        .capacity = 3,
        .target = "192.0.2.1:27020",
    };
    var screen: Connection = .{};
    screen.listings.set(.internet, &.{server});
    screen.address.set("[::1]:27021");
    var keys: input.Keyboard = .{};
    var typed: winmain.Typed = .{};
    _ = screen.frame(.{ .at = .{ layout.list.x + Layout.inset, layout.rowTop(0) + 4 }, .down = true }, &keys, &typed, size);
    const join = screen.frame(.{ .at = layout.control(.selected).middle(), .down = true }, &keys, &typed, size).?;
    try std.testing.expectEqualStrings(server.target, join.join);
    _ = screen.frame(.{ .at = layout.control(.lan).middle(), .down = true }, &keys, &typed, size);
    try std.testing.expect(!screen.enabled(.selected));
    _ = screen.frame(.{ .at = layout.field.middle(), .down = true }, &keys, &typed, size);
    typed.push(8);
    typed.push('0');
    keys.down[@backingInt(input.Key.enter)] = true;
    keys.read();
    try std.testing.expectEqualStrings("[::1]:27020", screen.frame(.{}, &keys, &typed, size).?.join);
    screen.busy = true;
    keys.down[input.scan.escape] = true;
    keys.read();
    try std.testing.expect(screen.frame(.{}, &keys, &typed, size).? == .back);
}

test "the browser's navigation stands on the backdrop at full size in a large window" {
    const size: [2]u32 = .{ 1920, 1080 };
    const layout: Layout = .init(size);
    try std.testing.expect(layout.share < 1);
    var screen: Connection = .{};
    var keys: input.Keyboard = .{};
    var typed: winmain.Typed = .{};
    // The buttons are found where they are drawn, in the backdrop's units.
    const back = layout.control(.back);
    try std.testing.expectEqual(Layout.title_at[0], back.x);
    _ = screen.frame(.{ .at = back.middle() }, &keys, &typed, size);
    try std.testing.expectEqual(Layout.Control.back, screen.hover.?);
    _ = screen.frame(.{ .at = layout.control(.lan).middle() }, &keys, &typed, size);
    try std.testing.expectEqual(Layout.Control.lan, screen.hover.?);
    // SHIP opens the picker from its place beside MAIN MENU.
    _ = screen.frame(.{ .at = layout.control(.fighter).middle(), .down = true }, &keys, &typed, size);
    try std.testing.expect(screen.ship_picker != null);
}

test "browser panels, columns of controls and hit targets keep their alignment" {
    for ([_][2]u32{ .{ 640, 480 }, .{ 960, 720 }, .{ 1440, 810 }, .{ 1080, 1920 }, .{ 3840, 2160 } }) |size| {
        const layout = Layout.init(size);
        try std.testing.expectEqual(layout.list.y, layout.details.y);
        try std.testing.expectEqual(layout.list.height, layout.details.height);
        try std.testing.expectEqual(layout.list.x, layout.field.x);
        try std.testing.expectEqual(layout.list.width, layout.field.width);
        const refresh = layout.control(.refresh);
        const host = layout.control(.host);
        try std.testing.expectEqual(layout.control(.internet).y, host.y);
        try std.testing.expectEqual(layout.control(.lan).y, host.y);
        try std.testing.expectEqual(refresh.y, host.y);
        // The buttons stand on the backdrop, against the panels' edges there.
        const games = layout.backdropRect(layout.list);
        const chosen = layout.backdropRect(layout.details);
        try std.testing.expectEqual(games.right(), refresh.x + refresh.width);
        try std.testing.expectEqual(chosen.right(), host.x + host.width);
        const join = layout.control(.selected);
        const left_gap = join.x - Layout.button_left_overhang - chosen.x;
        const bottom_gap = chosen.bottom() - (join.y + Layout.button_last_row);
        try std.testing.expectEqual(Layout.footer_inset, left_gap);
        try std.testing.expectEqual(left_gap, bottom_gap);
        try std.testing.expect(join.y + join.height <= chosen.bottom());
        try std.testing.expect(join.x + join.width <= chosen.right());
        // CONNECT is level with the middle of the address's field.
        const field = layout.backdropRect(layout.field);
        const connect = layout.control(.connect);
        try std.testing.expect(@abs((connect.y + 11) - @divTrunc(field.y + field.bottom(), 2)) <= 1);
        const back = layout.control(.back);
        try std.testing.expect(back.y + back.height <= @as(i32, @intCast(canvas_module.size[1])));
    }
    try std.testing.expect(Layout.init(.{ 1440, 810 }).rows() > Layout.init(.{ 640, 480 }).rows());
}

test {
    std.testing.refAllDecls(@This());
}

test "Waiting.lines" {
    var buffer: [48]u8 = undefined;
    const lines = (Waiting{ .joined = 1, .limit = 8 }).lines(.english, &buffer);
    try std.testing.expectEqualStrings("WAITING FOR PILOTS", lines[0]);
    try std.testing.expectEqualStrings("1 / 8 JOINED", lines[1]);
    // The longest count still fits.
    _ = (Waiting{ .joined = 255, .limit = 255 }).lines(.english, &buffer);
}

test "native browser skips unavailable actions and restores focus after the fighter picker" {
    var screen: Connection = .{ .host_available = false, .discovery_available = false };
    var keys: input.Keyboard = .{};
    var typed: winmain.Typed = .{};
    const window = [2]u32{ 800, 600 };
    const actions = [_]input.navigation.Action{ .down, .down, .accept, .right, .back };
    for (actions) |action| _ = screen.navigate(.{}, &keys, &typed, window, .{ .action = action });
    try std.testing.expect(screen.ship_picker == null and screen.hover == .fighter);
    try std.testing.expect(screen.navigate(.{}, &keys, &typed, window, .{ .action = .back }).? == .back);
}
