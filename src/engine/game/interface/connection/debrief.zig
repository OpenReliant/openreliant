//! The installed co-op ITAC screen from multiplayer_debriefing (0x004296A0).
const std = @import("std");
const game = @import("../../gameflow.zig");
const Ending = @import("../../main.zig").Ending;
const language = @import("../../language.zig");
const input = @import("../../../input.zig");
const Typed = @import("../../winmain.zig").Typed;
const canvas_module = @import("../canvas.zig");
const ui = @import("../../../ui.zig");
const Area = ui.layout.Area;
const hud = @import("../../hud.zig");
const itac = @import("../../itac.zig");
const skin = @import("../skin.zig");
const chat = @import("chat_panel.zig");
const Crew = @import("debrief_crew.zig");
const Pilot = @import("lobby.zig").Pilot;
const Debrief = @This();

pub const Action = union(enum) { choice: Crew.Choice, leave, save, message: @import("../../chat.zig").Line };
pub const History = hud.MessageList(30);
const Control = enum { leave, ready, replay, advance, save };

crew: Crew = .{},
local_slot: u8,
number: u16,
ending: Ending,
objectives_met: bool,
record: game.MissionRecord,
overall_kills: i32,
rank: game.Rank = 0,
tier: u2 = 0,
pilots: *const [Crew.size]?Pilot,
notices: *const History,
can_save: bool = false,
editor: chat.Editor = .{ .focused = true },
letter_strings: language.Language = .{ .strings = &.{} },
history_text: [4096]u8 = undefined,
history_len: usize = 0,
scroll: itac.ScrollBox = .{ .arrows = .{ .of(report_arrows[0]), .of(report_arrows[1]) }, .rect = .of(report) },
hover: ?Control = null,
report_hover: ?usize = null,
chat_hover: ?usize = null,
chat_behind: u8 = 0,
caret: bool = false,
caret_due: u32 = 0,

// multiplayer_debrief_panes (0x00424730) and multiplayer_debrief_render (0x0042A064).
const report: Area = .{ .x = 35, .y = 107, .width = 565, .height = 90 };
const report_arrows = [2]Area{
    .{ .x = 293, .y = 199, .width = 27, .height = 28 },
    .{ .x = 320, .y = 199, .width = 27, .height = 28 },
};
const report_arrow_at = [2][2]i32{ .{ 295, 201 }, .{ 321, 201 } };

// multiplayer_chat_panel (0x004AE2D0), variant 1.
const chat_arrows = [2]Area{
    .{ .x = 320, .y = 302, .width = 27, .height = 27 },
    .{ .x = 293, .y = 302, .width = 27, .height = 27 },
};
const chat_arrow_at = [2][2]i32{ .{ 321, 304 }, .{ 295, 304 } };
const chat_lines = 6;
const chat_left = 38;
const chat_latest_y = 282;
const chat_spacing = 12;
const chat_edit_y = 339;
const menu_blue = hud.rgb(0x40BCFF);
/// The debriefing's colours: its text in the ITAC's orange, its figures' names in the ITAC's
/// label colour, and its title in the menus' light blue.
const palette = skin.paletteWith(.{ .plain = itac.text_colour, .muted = itac.label_colour, .bright = menu_blue });

const Button = struct { hot: Area, label: ui.text.Ref, anchor: [2]i32, text_y: i32 };
const buttons = std.EnumArray(Control, Button).init(.{
    .leave = .{ .hot = .{ .x = 571, .y = 422, .width = 58, .height = 54 }, .label = .none, .anchor = .{ 0, 0 }, .text_y = 0 },
    .ready = .{ .hot = .{ .x = 528, .y = 362, .width = 37, .height = 27 }, .label = .stringOr(0x145, "READY"), .anchor = .{ 530, 364 }, .text_y = 368 },
    .advance = .{ .hot = .{ .x = 528, .y = 362, .width = 37, .height = 27 }, .label = .stringOr(0x39B, "NEXT MISSION"), .anchor = .{ 530, 364 }, .text_y = 368 },
    .replay = .{ .hot = .{ .x = 528, .y = 398, .width = 37, .height = 27 }, .label = .stringOr(0x296, "REPLAY MISSION"), .anchor = .{ 530, 400 }, .text_y = 403 },
    .save = .{ .hot = .{ .x = 528, .y = 438, .width = 37, .height = 27 }, .label = .stringOr(0x178, "SAVE GAME"), .anchor = .{ 530, 438 }, .text_y = 442 },
});

/// multiplayer_debrief_text (0x00425240) shares the singleplayer report and pickup text.
/// The ending notices for a pilot who is out come from LANGUAGE.DLL.
pub fn setNarrative(debrief: *Debrief, game_strings: language.Language, itac_strings: language.Language) void {
    debrief.letter_strings = itac_strings;
    var writer: std.Io.Writer = .fixed(&debrief.history_text);
    const ending = switch (debrief.ending) {
        .destroyed => game_strings.stringOr(0x53F, "You have been killed"),
        .captured => game_strings.stringOr(0x540, "You have been captured"),
        .friendly_fire => game_strings.stringOr(0x541, "You have been executed"),
        ._unknown_7, .total_failure => game_strings.stringOr(0x566, "You have been kicked off the ship."),
        else => null,
    };
    if (ending) |line| {
        writer.writeAll(line) catch {};
    } else if (debrief.ending == .rescued) {
        itac.debriefing.writePickup(&writer, itac_strings, debrief.objectives_met, 1);
    } else {
        itac.writeNarrative(&writer, itac_strings, itac.debriefing.textOf(debrief.record, debrief.number));
    }
    debrief.history_len = writer.end;
}

fn visible(debrief: *const Debrief, control: Control) bool {
    const is_lead = debrief.crew.lead == debrief.local_slot;
    return switch (control) {
        .leave, .save => true,
        .ready => !is_lead,
        .replay => is_lead,
        .advance => is_lead and debrief.crew.eligible.count() != 0,
    };
}

pub fn updateText(debrief: *Debrief, font: *hud.Opened, pointer: canvas_module.Pointer, tick: u32) void {
    debrief.scroll.reach(debrief.scroll.lines().count(font, debrief.history_text[0..debrief.history_len]));
    debrief.report_hover = ui.layout.areaAt(&report_arrows, pointer.at);
    if (report.holds(pointer.at) or debrief.report_hover != null) debrief.scroll.wheel(pointer.wheel);
    debrief.scroll.update(tick, pointer);
    if (tick > debrief.caret_due) {
        debrief.caret = !debrief.caret;
        debrief.caret_due = tick +| 25;
    }
}

pub fn frame(debrief: *Debrief, pointer: canvas_module.Pointer, keys: *input.Keyboard, typed: *Typed) ?Action {
    // The original checks Escape before calling multiplayer_chat_panel (0x00429A1C).
    if (keys.pressed(input.scan.escape, .none, true)) return .leave;
    debrief.chat_hover = ui.layout.areaAt(&chat_arrows, pointer.at);
    if (pointer.down) if (debrief.chat_hover) |arrow| {
        const furthest = debrief.notices.count -| chat_lines;
        debrief.chat_behind = if (arrow == 0) @min(furthest, debrief.chat_behind + 1) else debrief.chat_behind -| 1;
    };
    // The retail debrief takes chat input throughout the screen.
    if (debrief.editor.edit(keys, typed)) |line|
        return .{ .message = line };
    debrief.hover = for (std.enums.values(Control)) |control| {
        if (debrief.visible(control) and buttons.get(control).hot.holds(pointer.at)) break control;
    } else null;
    if (!pointer.down) return null;
    const control = debrief.hover orelse return null;
    const choice: Crew.Choice = switch (control) {
        .leave => return .leave,
        .save => return if (debrief.can_save) .save else null,
        .ready => .ready,
        .replay => .replay,
        .advance => .advance,
    };
    return if (debrief.crew.permits(debrief.local_slot, choice)) .{ .choice = choice } else null;
}

/// multiplayer_debrief_render (0x00429DC0). The background already contains the
/// arrows, report frame, and exit control. The renderer adds text and the active shapes.
pub fn draw(debrief: *const Debrief, canvas: canvas_module.Canvas, panel_font: *hud.Opened, original: ?*hud.Art) !void {
    const strings = canvas.strings.*;
    const source = strings.source();
    const font = canvas.fonts.small;
    const previous_palette = if (original) |stock| stock.global else null;
    defer if (original) |stock| {
        stock.global = previous_palette;
    };
    const painter: skin.Painter = .{ .canvas = canvas, .art = original, .palette = &palette };
    const surface = painter.surface();
    // The chat and the roster are written in the panels' font.
    var panels = canvas;
    panels.fonts.small = panel_font;
    const panel_painter: skin.Painter = .{ .canvas = panels, .art = null, .palette = &palette };
    const panel = panel_painter.surface();
    try surface.text(.large, .{ 167, 22 }, source.words(.stringOr(0x313, "DEBRIEFING")), .bright, .left);
    var recipient_buffer: [64]u8 = undefined;
    const recipient = debrief.name(source, debrief.local_slot, &recipient_buffer);
    try itac.debriefing.drawLetterHeader(canvas, font, debrief.letter_strings, .{ 35, 65 }, recipient);
    try debrief.scroll.drawText(canvas, font, .of(report), .of(report), debrief.history_text[0..debrief.history_len]);
    if (debrief.scroll.more(false)) {
        var buffer: [64]u8 = undefined;
        const more = std.fmt.bufPrint(&buffer, "({s})", .{debrief.letter_strings.stringOr(0x78C, "more")}) catch "(more)";
        try surface.text(.small, .{ 600, 193 }, more, .plain, .right);
    }
    if (original) |stock| {
        stock.global = stock.set.paletteAt(0x17);
        if (debrief.report_hover) |arrow| try surface.shape(0x18 + arrow, report_arrow_at[arrow]);
        if (debrief.chat_hover) |arrow| try surface.shape(0x19 - arrow, chat_arrow_at[arrow]);
    }
    try debrief.drawChat(surface, panel, source);
    try debrief.drawFigures(surface, source);
    try debrief.drawCrew(panel, source);
    for (std.enums.values(Control)) |control| {
        if (control == .leave or !debrief.visible(control)) continue;
        const button = buttons.get(control);
        // Next, Replay and Save use the same square sprite pair (0x0042A0EE, 0x0042A129, 0x0042A1CB).
        try surface.shape(if (debrief.hover == control) 0x1A else 0x1B, button.anchor);
        try surface.text(.small, .{ 517, button.text_y }, source.words(button.label), .plain, .right);
    }
}

fn name(debrief: *const Debrief, source: ui.text.Source, slot: usize, buffer: []u8) []const u8 {
    if (debrief.pilots[slot]) |*pilot| if (pilot.name.len != 0) return pilot.name.slice();
    const label = source.words(.stringOr(0xBF, "Pilot"));
    return std.fmt.bufPrint(buffer, "{s} {d}", .{ label, slot + 1 }) catch label;
}

fn drawChat(debrief: *const Debrief, surface: ui.draw.Surface, panel: ui.draw.Surface, source: ui.text.Source) !void {
    const end = debrief.notices.count - debrief.chat_behind;
    const count = @min(chat_lines, end);
    const pane = panel.within(.{ .x = chat_left, .y = 219, .width = 572, .height = 81 });
    for (0..count) |row| {
        const y = chat_latest_y - chat_spacing * @as(i32, @intCast(row));
        try pane.text(.small, .{ chat_left, y }, debrief.notices.line(end - row - 1), .plain, .left);
    }
    const label = source.words(.stringOr(0x295, "MESSAGE:"));
    try surface.text(.small, .{ chat_left, chat_edit_y }, label, .plain, .left);
    const entry_x = chat_left + 4 + surface.textWidth(.small, label);
    // The line is typed in the panels' font.
    if (entry_x < 612) try chat.drawDraft(panel, .{ .x = entry_x, .y = chat_edit_y, .width = 612 - entry_x, .height = 19 }, .small, &debrief.editor, debrief.caret, .plain);
}

fn drawFigures(debrief: *const Debrief, surface: ui.draw.Surface, source: ui.text.Source) !void {
    const labels = [_]ui.text.Ref{
        .stringOr(0x1DA, "Mission Kills"),
        .stringOr(0x1DB, "Overall Kills"),
        .stringOr(0x1DC, "Rank"),
        .stringOr(0x1DD, "Level"),
    };
    var mission_kills: [16]u8 = undefined;
    var overall_kills: [16]u8 = undefined;
    const values = [_][]const u8{
        std.fmt.bufPrint(&mission_kills, "{d}", .{debrief.record.kills}) catch unreachable,
        std.fmt.bufPrint(&overall_kills, "{d}", .{debrief.overall_kills}) catch unreachable,
        source.words(.stringOr(game.rank_names[debrief.rank], "2nd Lieutenant")),
        source.words(.stringOr(game.tier_names[debrief.tier], "Bronze")),
    };
    for (labels, values, 0..) |label, value, row| {
        const y = 376 + @as(i32, @intCast(row)) * 17;
        try surface.text(.small, .{ 36, y }, source.words(label), .muted, .left);
        try surface.text(.small, .{ 202, y }, value, .plain, .right);
    }
}

fn drawCrew(debrief: *const Debrief, panel: ui.draw.Surface, source: ui.text.Source) !void {
    // multiplayer_debrief_render selects the ITAC orange ramp before drawing the roster (0x0042A2DA).
    try panel.text(.small, .{ 225, 364 }, source.words(.stringOr(0x141, "PLAYERS")), .plain, .left);
    const roster = panel.within(.{ .x = 225, .y = 381, .width = 155, .height = 57 });
    var seats = debrief.crew.present.iterator(.{});
    var y: i32 = 381;
    while (seats.next()) |slot| : (y += 13) {
        var call_sign: [64]u8 = undefined;
        const words = debrief.name(source, slot, &call_sign);
        const restart = source.words(.stringOr(0x181, "RESTART"));
        var label: [64]u8 = undefined;
        const state = if (slot == debrief.crew.lead or debrief.crew.ready.isSet(slot)) state: {
            const text = if (debrief.crew.eligible.isSet(slot)) source.words(.stringOr(0x145, "READY")) else restart;
            break :state std.ascii.upperString(&label, text[0..@min(label.len, text.len)]);
        } else "";
        const reserved = panel.textWidth(.small, restart);
        var shortened = words;
        while (shortened.len > 0 and panel.textWidth(.small, shortened) >= 145 - reserved)
            shortened = shortened[0 .. shortened.len - 1];
        try roster.text(.small, .{ 225, y }, shortened, .plain, .left);
        if (state.len != 0) try roster.text(.small, .{ 379, y }, state, .plain, .right);
    }
}

test "READY is sent once while the mouse is held" {
    const Connection = @import("../connection.zig");
    const pilots: [Crew.size]?Pilot = @splat(null);
    const notices: History = .{};
    var screen: Connection = .{ .debrief = .{
        .crew = .{ .present = .{ .mask = 0b11 } },
        .local_slot = 1,
        .number = 1,
        .ending = .playing,
        .objectives_met = true,
        .record = .{},
        .overall_kills = 0,
        .pilots = &pilots,
        .notices = &notices,
    } };
    var keys: input.Keyboard = .{};
    var typed: Typed = .{};
    const at = buttons.get(.ready).hot.middle();
    const window = canvas_module.size;
    try std.testing.expectEqual(.ready, Connection.testing.click(&screen, at, &keys, &typed, window).?.debrief_choice);
    // The host's word that the pilot is ready hasn't come back yet.
    try std.testing.expectEqual(null, screen.frame(.{ .at = at, .down = true }, &keys, &typed, window));
}
