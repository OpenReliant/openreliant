//! OpenReliant's: how StarLancer's menus look, as data for the menus' widgets (`ui.widgets`), and
//! the surface they draw on, over the front end's canvas
//! ([#1722](https://github.com/OpenReliant/openreliant/issues/1722)).
//!
//! **Improvement:** the original draws each screen's rows in that screen's code.

const std = @import("std");

const ui = @import("../../ui.zig");
const Area = ui.layout.Area;
const hud = @import("../hud.zig");
const canvas_module = @import("canvas.zig");
const Canvas = canvas_module.Canvas;
const saved_games = @import("saved_games.zig");

/// The rows of the settings screen's shapes (`FRNTEND5.SPR`), as the game's video screen lays one
/// out (`video_screen_draw`, `0x0042F440`) and OpenReliant's lists frame them:
///
/// - A row's label ends 255 right of its left. Its arrows' box, shape `0x2E`, stands 21 right of
///   that and a pixel above the label (`0x0042F903` on); the pointer finds its halves 12 by 23, the
///   second 38 right (`video_items`, `0x004E76F0`), and they light with `0x2F` and `0x30`
///   (`0x0042FD3D` on). Its value is written 72 right (`0x0042F744` on).
/// - A check box, shape `0x1A`, stands 31 right and two pixels below the label (`0x0042FC89` on),
///   with its tick, `0x1B`, three pixels inside it (`0x0042D75E` on).
/// - A slider's knob, shape `0x2C`, 15 by 27, slides over marks of shape `0x2D`, 45 apart and 10
///   below its top (`0x0042E5E3` on), and the pointer holds it 4 pixels right of its left edge
///   (`0x0042DEB3`). OpenReliant's rows give it 135 pixels of travel, so that a long value fits
///   beside it.
/// - A list's arrows are the controls' list's (`0x0042D8CA` on): the up arrow, shape `0x1E`, above
///   the down arrow, `0x1F`, 20 below it, lit with `0x20` and `0x21`, each found 28 by 16 from 4
///   pixels left of its shape (`0x0042B69A` on). A held arrow scrolls a row every 5 ticks
///   (`0x0042BD2C`).
/// - A text's cursor blinks as a saved game's name's does (`saved_games.blink_ticks`).
pub const settings: ui.skin.Skin = .{
    .row = .{ .width = 520, .edge = 255, .height = 26, .gap = 4, .value_from = 72, .heading_inset = 35 },
    .check = .{ .box = 0x1A, .tick = 0x1B, .inset = 3, .size = 16, .from = 31, .drop = 2 },
    .arrows = .{ .box = 0x2E, .lit_back = 0x2F, .lit_on = 0x30, .from = 21, .on_from = 38, .raise = 1, .size = .{ 12, 23 } },
    .slider = .{ .knob = 0x2C, .track = 0x2D, .knob_size = .{ 15, 27 }, .track_drop = 10, .track_step = 45, .grip = 4, .travel = 135, .value_gap = 8 },
    .text_box = .{ .size = .{ 234, 18 }, .drop = -1, .inset = 4, .cursor = "_", .blink_ticks = saved_games.blink_ticks },
    .list = .{
        .line = 2,
        .inside = 4,
        .up = .{ .off = 0x1E, .lit = 0x20 },
        .down = .{ .off = 0x1F, .lit = 0x21 },
        .arrows_apart = 20,
        .arrows_size = .{ 28, 16 },
        .arrows_reach = 4,
        .arrows_gap = 5,
        .arrows_room = 32,
        .scroll_ticks = 5,
    },
    .note = .{ .gap = 10, .line_height = 15, .lines = 2 },
};

/// The surface the menus' widgets draw on: a canvas of the front end, and the shapes of the screen
/// shown. Plain text is the front end's blue, and bright text white.
pub const Painter = struct {
    canvas: Canvas,
    art: *hud.Art,

    pub fn surface(painter: *const Painter) ui.draw.Surface {
        return .{ .context = painter, .vtable = &.{ .shape = shape, .inset_shapes = insetShapes, .text = text, .wrapped = wrapped, .text_width = textWidth, .box = box } };
    }

    fn from(context: *const anyopaque) *const Painter {
        return @ptrCast(@alignCast(context));
    }

    fn fontOf(painter: *const Painter, font: ui.draw.Font) *hud.Opened {
        return switch (font) {
            .small => painter.canvas.fonts.small,
            .large => painter.canvas.fonts.large,
        };
    }

    fn colourOf(colour: ui.draw.Colour) [3]f32 {
        return switch (colour) {
            .plain => canvas_module.blue,
            .bright => canvas_module.white,
        };
    }

    fn alignOf(alignment: ui.draw.Align) hud.Align {
        return switch (alignment) {
            .left => .left,
            .centre => .centre,
            .right => .right,
        };
    }

    fn shape(context: *const anyopaque, index: usize, at: [2]i32) ui.draw.Error!void {
        const painter = from(context);
        try painter.canvas.shape(painter.art, index, at);
    }

    fn insetShapes(context: *const anyopaque, outer: usize, inner: ?usize, at: [2]i32, inset: i32) ui.draw.Error!void {
        const painter = from(context);
        try painter.canvas.insetShapes(painter.art, outer, inner, at, inset);
    }

    fn text(context: *const anyopaque, font: ui.draw.Font, at: [2]i32, words: []const u8, colour: ui.draw.Colour, alignment: ui.draw.Align) ui.draw.Error!void {
        const painter = from(context);
        try painter.canvas.text(painter.fontOf(font), at, words, colourOf(colour), alignOf(alignment));
    }

    fn wrapped(context: *const anyopaque, font: ui.draw.Font, at: [2]i32, words: []const u8, colour: ui.draw.Colour, alignment: ui.draw.Align, lines: ui.draw.Lines) ui.draw.Error!void {
        const painter = from(context);
        try painter.canvas.wrapped(painter.fontOf(font), at, words, colourOf(colour), alignOf(alignment), .{ .width = lines.width, .height = lines.height, .most = lines.most });
    }

    fn textWidth(context: *const anyopaque, font: ui.draw.Font, words: []const u8) i32 {
        return @intCast(from(context).fontOf(font).textWidth(words));
    }

    fn box(context: *const anyopaque, area: Area) void {
        from(context).canvas.frame(area);
    }
};

comptime {
    // A row's control and value fit right of its label.
    std.debug.assert(settings.row.edge + settings.arrows.from + settings.text_box.size[0] <= settings.row.width);
}
