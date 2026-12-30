//! OpenReliant's game modes screen (`GameModes`), which the main menu's GAME MODES button opens: the
//! game modes the mods' scripts register (`scripting.game_modes`,
//! [#560](https://github.com/OpenReliant/openreliant/issues/560)). Each runs its missions in turn,
//! with the mod's rules, and comes back to the main menu. A campaign carries on from the mission
//! the player reached.
//!
//! It is laid out as the mods screen is (`mod_manager`): the list of the modes in its frame, with the
//! lists' arrows, the chosen mode in the frame beside it, and two of the settings screen's buttons:
//! PLAY, where OK stands, and MAIN MENU.
//!
//! **Improvement:** the original has no game modes but its campaign, INSTANT ACTION and
//! multiplayer.

const std = @import("std");

const input = @import("../../input.zig");
const hud = @import("../hud.zig");
const canvas_module = @import("canvas.zig");
const Canvas = canvas_module.Canvas;
const Pointer = canvas_module.Pointer;
const Arrow = canvas_module.Arrow;
const settings = @import("settings.zig");
const skin = @import("skin.zig");
const ui = @import("../../ui.zig");
const mod_manager = @import("mod_manager.zig");
const language = @import("../language.zig");

/// The screen's own text, by the names a translation replaces it by.
pub const named = struct {
    pub const choose: ui.text.Ref = .of("modes.choose", "CHOOSE A GAME MODE");
    pub const empty: ui.text.Ref = .of("modes.empty", "NO GAME MODES");
    pub const title: ui.text.Ref = .of("modes.title", "GAME MODES");
    pub const play: ui.text.Ref = .of("modes.play", "PLAY");
    /// The mod a mode comes from: `{1}` is the mod's name.
    pub const from: ui.text.Ref = .of("modes.from", "FROM {1}");
    /// How many missions a mode flies, `{1}`: one, or more.
    pub const mission: ui.text.Ref = .of("modes.mission", "{1} MISSION");
    pub const missions: ui.text.Ref = .of("modes.missions", "{1} MISSIONS");
    /// The same for a mode that flies them again and again.
    pub const mission_loop: ui.text.Ref = .of("modes.mission_loop", "{1} MISSION, AGAIN AND AGAIN");
    pub const missions_loop: ui.text.Ref = .of("modes.missions_loop", "{1} MISSIONS, AGAIN AND AGAIN");
    /// A campaign: the mission it carries on from, `{1}`, of its `{2}`.
    pub const campaign: ui.text.Ref = .of("modes.campaign", "CAMPAIGN, MISSION {1} OF {2}");
};

const Layout = mod_manager.Layout;

/// The movie that leads into the screen from the main menu and the background it shows: the
/// mods screen's.
pub const opening = mod_manager.opening;

/// The most modes the list holds; a screen counts its rows in a byte, as the game's lists do.
pub const capacity = std.math.maxInt(u8);

/// A game mode, as the screen shows it.
pub const Mode = struct {
    /// Stable, qualified ID from the script registry. Standalone lists can
    /// omit it and use their fixed position for the duration of the screen.
    name: ?[]const u8 = null,
    /// The title and description shown to the player.
    label: []const u8,
    description: []const u8 = "",
    /// The name of the mod that registered it, how many missions it flies, and how it flies them.
    mod: []const u8,
    missions: usize,
    kind: Kind = .once,
    /// For a campaign, the place of the mission it carries on from.
    reached: usize = 0,

    pub const Kind = enum {
        /// Its missions once each, then back to the main menu.
        once,
        /// Its missions again and again, until the player leaves one.
        loop,
        /// Its missions in order, a lost one flown again, carrying on from the mission reached.
        campaign,
    };

    /// What the panel says of its missions, in `source`'s words, written into `buffer`.
    fn missionsText(mode: Mode, source: ui.text.Source, buffer: []u8) []const u8 {
        var numbers: [2][20]u8 = undefined;
        const count = std.mem.print(&numbers[0], "{d}", .{mode.missions}) catch unreachable;
        const one = mode.missions == 1;
        return switch (mode.kind) {
            .once => source.filled(buffer, if (one) named.mission else named.missions, &.{count}),
            .loop => source.filled(buffer, if (one) named.mission_loop else named.missions_loop, &.{count}),
            .campaign => source.filled(buffer, named.campaign, &.{ std.mem.print(&numbers[1], "{d}", .{mode.reached + 1}) catch unreachable, count }),
        };
    }
};

/// The title, in the place of the settings screen's tabs.
const title: ui.sheet.Label = .{ .ref = named.title, .at = .{ 320, settings.title_y }, .alignment = .centre, .font = .large, .colour = .bright };

/// What the panel says when no mode is chosen, and what the list says when there are none.
/// The buttons, which are the settings screen's, PLAY standing where its OK does.
pub const Button = enum {
    play,
    leave,

    fn settingsButton(button: Button) settings.Button {
        return switch (button) {
            .play => .ok,
            .leave => .leave,
        };
    }

    fn rect(button: Button) ui.layout.Area {
        return button.settingsButton().rect();
    }

    fn shown(button: Button) ui.sheet.Item {
        return switch (button) {
            .play => button.settingsButton().labelled(named.play),
            .leave => button.settingsButton().shown(.game_options),
        };
    }
};

/// What the pointer finds on the screen.
pub const Item = union(enum) {
    button: Button,
    scroll: Arrow,
    /// A row's name, which chooses it, by the row's place in the list.
    choose: u8,
};

/// What a pass of the screen reads.
pub const Context = struct {
    focus: ?input.navigation.Focus = null,
    pointer: Pointer,
    keyboard: *input.Keyboard,
    /// The timer's ticks (`game_ticks`), which a held arrow scrolls the list by.
    ticks: u32,
    modes: []const Mode,
    /// The window's size in pixels, which the screen is laid out for (`Layout.forWindow`).
    window: [2]u32 = canvas_module.size,
};

/// How the screen ends.
pub const Leave = union(enum) {
    /// MAIN MENU or Escape.
    main_menu,
    /// PLAY: the mode of this place in the list.
    play: u8,
};

/// The screen's state.
pub const GameModes = struct {
    /// The modes, which live as long as OpenReliant runs, and how many of them the list shows.
    modes: []const Mode = &.{},
    count: u8 = 0,
    /// The row chosen, which the panel shows and PLAY plays.
    chosen: ?u8 = null,
    list: ui.list.Held = skin.list(0, mod_manager.shown_rows, 0),
    /// The item under the pointer, lit while its button is up.
    lit: ?Item = null,
    /// Whether the press that chose an item is still down, which chooses nothing more until it
    /// comes up.
    held: bool = false,

    /// Opens the screen, the first mode chosen.
    pub fn enter(screen: *GameModes, context: Context) void {
        screen.* = .{ .modes = context.modes, .count = @intCast(@min(context.modes.len, capacity)) };
        screen.list = skin.list(screen.count, Layout.forWindow(context.window).shown_rows, context.ticks);
        if (screen.count > 0) screen.chosen = 0;
    }

    /// Choosing a mode only changes the details. Bind Play to the chosen
    /// mode so an earlier command cannot launch a different selection.
    pub fn presentMenu(screen: *GameModes, panel: *input.menu.Panel, source: ui.text.Source) ?Leave {
        panel.begin("modes", "Game Modes", "Choose a mode to see what it plays");
        var key: [input.menu.id_room]u8 = undefined;
        for (screen.modes[0..screen.count], 0..) |mode, i| {
            const id = mode.name orelse (std.mem.print(&key, "mode{d}", .{i}) catch unreachable);
            const at: u8 = @intCast(i);
            if (panel.row(id, mode.label, mode.mod, mode.description, .action)) screen.chosen = at;
            if (screen.chosen == at) panel.selection = @intCast(panel.count);
        }
        if (screen.chosen) |i| {
            const mode = screen.modes[i];
            const id = std.mem.print(&key, "play-{d}", .{i}) catch unreachable;
            var summary: [mod_manager.name_buffer]u8 = undefined;
            const verb = if (mode.kind == .campaign and mode.reached > 0) "Resume" else "Play";
            if (panel.button(id, verb, mode.missionsText(source, &summary))) return .{ .play = i };
        }
        if (panel.button("back", "Back", "Return to the main menu") or panel.back) return .main_menu;
        return null;
    }

    /// A pass of the screen's loop: how it ends, once it does. Escape leaves for the main menu, as
    /// MAIN MENU does. The wheel and the keys scroll the list, then the item under the pointer is
    /// chosen as the pointer's button goes down, and lit while it is up.
    pub fn frame(screen: *GameModes, context: Context) ?Leave {
        if (context.keyboard.pressed(input.scan.escape, .none, true)) return .main_menu;
        var pointer = context.pointer;
        if (pointer.down and screen.held) pointer.down = false else screen.held = false;
        screen.lit = null;
        const layout: Layout = .forWindow(context.window);
        layout.fit(&screen.list);
        if (context.focus) |focus| {
            if (focus.action == .back) return .main_menu;
            if (screen.list.rows.count == 0) {
                screen.lit = .{ .button = .leave };
                return if (focus.action == .accept) .main_menu else null;
            }
            const at = focus.index(screen.chosen orelse 0, screen.list.rows.count);
            screen.chosen = @intCast(at);
            screen.list.rows.reveal(@intCast(at));
            screen.lit = .{ .button = .play };
            return if (focus.action == .accept) .{ .play = @intCast(at) } else null;
        }
        screen.list.scrollBy(pointer.wheel, canvas_module.heldArrow(context.keyboard), context.ticks);
        const under = screen.itemIn(layout, pointer.at) orelse return null;
        if (!pointer.down) {
            screen.lit = under;
            return null;
        }
        screen.held = true;
        switch (under) {
            .button => |button| switch (button) {
                .play => if (screen.chosen) |row| return .{ .play = row },
                .leave => return .main_menu,
            },
            .scroll => |way| {
                screen.list.scrollHeld(way, context.ticks);
                screen.held = false;
            },
            .choose => |row| screen.chosen = row,
        }
        return null;
    }

    /// What the pointer finds at `at` on the full size screen (`Layout.backdrop`).
    pub fn itemAt(screen: GameModes, at: [2]i32) ?Item {
        return screen.itemIn(.backdrop, at);
    }

    /// What the pointer finds at `at` with the screen laid out as `layout`: the buttons, then the
    /// list's arrows, then the rows shown. `at` is on the full size screen, where the buttons
    /// stand; the list is found on the layout's canvas.
    fn itemIn(screen: GameModes, layout: Layout, at: [2]i32) ?Item {
        for (std.enums.values(Button)) |button| if (button.rect().holds(at)) return .{ .button = button };
        const inside = layout.point(at);
        if (layout.arrows.itemAt(inside)) |arrow| return .{ .scroll = arrow };
        for (screen.list.rows.first..screen.list.rows.end(), 0..) |row, place| {
            if (nameRect(layout, place).holds(inside)) return .{ .choose = @intCast(row) };
        }
        return null;
    }

    /// The screen's drawing, over the background: the title, the list and the panel, the buttons,
    /// the one under the pointer lit, and OpenReliant's version. The pointer goes over it all,
    /// after what scripts draw (`canvas.Canvas.drawPointer`).
    pub fn draw(screen: GameModes, canvas: Canvas, art: *hud.Art) canvas_module.Error!void {
        const modes = screen.modes;
        const layout: Layout = .forWindow(canvas.window);
        const inner = layout.inner(canvas);
        try skin.with(canvas, art, ui.sheet.Label.paint, title, .{ canvas.strings.source(), false });
        inner.frame(layout.list_frame);
        inner.frame(layout.details_frame);
        try screen.drawList(inner, layout, art, modes);
        try screen.drawDetails(inner, layout, modes);
        for (std.enums.values(Button)) |button| {
            const shown = button.shown();
            const playable = button != .play or screen.chosen != null;
            try skin.paintItem(canvas.dimmedUnless(playable), art, shown, std.meta.eql(screen.lit, Item{ .button = button }));
        }
        try canvas.drawVersion();
    }

    /// The rows shown, each a mode's label, the chosen one white, and the arrows, the one under the
    /// pointer lit.
    fn drawList(screen: GameModes, canvas: Canvas, layout: Layout, art: *hud.Art, modes: []const Mode) canvas_module.Error!void {
        const painter: skin.Painter = .{ .canvas = canvas, .art = art };
        const surface = painter.surface();
        if (screen.count == 0) try surface.text(.small, layout.listMiddle(), canvas.strings.source().words(named.empty), .plain, .centre);
        for (screen.list.rows.first..screen.list.rows.end(), 0..) |at, place| {
            const is_chosen = if (screen.chosen) |chosen| chosen == at else false;
            const colour: ui.draw.Colour = if (is_chosen) .bright else .plain;
            const rect = nameRect(layout, place);
            try surface.wrapped(.small, .{ rect.x + name_inside, rect.y }, modes[at].label, colour, .left, .{ .width = nameWidth(layout), .height = mod_manager.row_spacing, .most = 1 });
        }
        const lit_arrow: ?Arrow = if (screen.lit) |lit| switch (lit) {
            .scroll => |arrow| arrow,
            .button, .choose => null,
        } else null;
        try skin.with(canvas, art, ui.widgets.ListArrows.paint, layout.arrows, .{lit_arrow});
    }

    /// The chosen mode: its label, the mod it comes from, how many missions it runs, and what it
    /// says of itself.
    fn drawDetails(screen: GameModes, canvas: Canvas, layout: Layout, modes: []const Mode) canvas_module.Error!void {
        const painter: skin.Painter = .{ .canvas = canvas, .art = null };
        const surface = painter.surface();
        const chosen = screen.chosen orelse return surface.text(.small, layout.detailsMiddle(), canvas.strings.source().words(named.choose), .plain, .centre);
        const mode = modes[chosen];
        const lines = layout.details_lines;
        const x = layout.details_frame.x + mod_manager.details_inside;
        var y = layout.details_frame.y + mod_manager.details_inside;
        var buffer: [mod_manager.name_buffer]u8 = undefined;
        try surface.wrapped(.small, .{ x, y }, mode.label, .bright, .left, lines);
        y += lines.height;
        // The mod's name comes from its manifest, in UTF-8.
        var encoded: [mod_manager.name_buffer]u8 = undefined;
        const from = canvas.strings.source().filled(&buffer, named.from, &.{mode.mod});
        try surface.wrapped(.small, .{ x, y }, language.encodeOrKeep(&encoded, from), .plain, .left, lines);
        y += lines.height;
        try surface.wrapped(.small, .{ x, y }, mode.missionsText(canvas.strings.source(), &buffer), .plain, .left, lines);
        y += lines.height;
        if (mode.description.len > 0) try surface.wrapped(.small, .{ x, y }, mode.description, .plain, .left, layout.description_lines);
    }
};

/// How far left of a row's name the pointer finds it, and how far before the list's arrows the
/// name ends. Names start where the mods screen's do, past their check boxes.
const name_inside = 2;
const name_margin = 8;

/// How wide a row's name can be before the list's arrows.
fn nameWidth(layout: Layout) i32 {
    return layout.list_frame.right() - layout.boxX() - name_margin;
}

/// Where the pointer finds the name of the row shown `place`th from the top.
fn nameRect(layout: Layout, place: usize) ui.layout.Area {
    return .{
        .x = layout.boxX() - name_inside,
        .y = layout.rowTop(place),
        .width = nameWidth(layout) + 2 * name_inside,
        .height = skin.settings.check.size,
    };
}

test "a mode is chosen, played, and the screen left" {
    var keyboard: input.Keyboard = .{};
    const modes = [_]Mode{
        .{ .label = "ARENA", .mod = "arena", .missions = 1 },
        .{ .label = "GAUNTLET", .mod = "arena", .missions = 3 },
    };
    var screen: GameModes = .{};
    const context: Context = .{ .pointer = .{}, .keyboard = &keyboard, .ticks = 0, .modes = &modes };
    screen.enter(context);
    try std.testing.expectEqual(0, screen.chosen.?);
    // The second row chosen, then PLAY.
    const second = nameRect(.backdrop, 1);
    var pressed = context;
    pressed.pointer = .{ .at = .{ second.x + 4, second.y + 2 }, .down = true };
    try std.testing.expectEqual(null, screen.frame(pressed));
    try std.testing.expectEqual(1, screen.chosen.?);
    pressed.pointer = .{ .at = .{ 250, 428 } };
    _ = screen.frame(pressed);
    pressed.pointer.down = true;
    try std.testing.expectEqual(Leave{ .play = 1 }, screen.frame(pressed).?);
    // Escape leaves for the main menu.
    keyboard.down[input.scan.escape] = true;
    try std.testing.expectEqual(Leave.main_menu, screen.frame(context).?);
}

test "menu selection previews a registered mode and only its own Play command launches it" {
    const modes = [_]Mode{
        .{ .name = "alpha:run", .label = "Practice", .mod = "Alpha", .missions = 1 },
        .{ .name = "beta:run", .label = "Practice", .mod = "Beta", .missions = 3, .kind = .campaign, .reached = 1 },
    };
    var panel: input.menu.Panel = .{ .allocator = std.testing.allocator };
    defer panel.reset();
    var screen: GameModes = .{ .modes = &modes, .count = modes.len, .chosen = 0 };
    try std.testing.expectEqual(null, screen.presentMenu(&panel, .english));
    try std.testing.expect(panel.select("beta:run", .accept, null));
    try std.testing.expectEqual(null, screen.presentMenu(&panel, .english));
    try std.testing.expectEqual(2, panel.selection.?);
    try std.testing.expectEqualStrings("Beta", panel.view(2).?.value);
    try std.testing.expectEqualStrings("Resume", panel.view(3).?.label);
    try std.testing.expectEqualStrings("CAMPAIGN, MISSION 2 OF 3", panel.view(3).?.note);
    try std.testing.expect(panel.select("play-1", .accept, null));
    screen.chosen = 0;
    try std.testing.expectEqual(null, screen.presentMenu(&panel, .english));
    try std.testing.expect(panel.select("play-0", .accept, null));
    try std.testing.expectEqual(Leave{ .play = 0 }, screen.presentMenu(&panel, .english).?);
    screen = .{};
    try std.testing.expectEqual(null, screen.presentMenu(&panel, .english));
    try std.testing.expectEqual(null, panel.selection);
    try std.testing.expect(panel.select("back", .accept, null));
    try std.testing.expectEqual(Leave.main_menu, screen.presentMenu(&panel, .english).?);
}

test "the panel says how a mode flies its missions" {
    var buffer: [mod_manager.name_buffer]u8 = undefined;
    try std.testing.expectEqualStrings("1 MISSION", (Mode{ .label = "A", .mod = "a", .missions = 1 }).missionsText(.english, &buffer));
    try std.testing.expectEqualStrings("3 MISSIONS, AGAIN AND AGAIN", (Mode{ .label = "A", .mod = "a", .missions = 3, .kind = .loop }).missionsText(.english, &buffer));
    try std.testing.expectEqualStrings("CAMPAIGN, MISSION 2 OF 3", (Mode{ .label = "A", .mod = "a", .missions = 3, .kind = .campaign, .reached = 1 }).missionsText(.english, &buffer));
}

test "with no modes, PLAY plays nothing" {
    var keyboard: input.Keyboard = .{};
    var screen: GameModes = .{};
    const context: Context = .{ .pointer = .{ .at = .{ 250, 428 }, .down = true }, .keyboard = &keyboard, .ticks = 0, .modes = &.{} };
    screen.enter(context);
    try std.testing.expectEqual(null, screen.chosen);
    try std.testing.expectEqual(null, screen.frame(context));
}
