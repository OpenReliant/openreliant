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
const tables = @import("tables.zig");
const menus = @import("menus.zig");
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
/// - A check box beside a row has its label 22 right of it, as the controls' controllers have
///   theirs (`0x0042D9F8`), and the sections of a page stand 9 apart.
/// - A text's cursor blinks as a saved game's name's does (`saved_games.blink_ticks`).
/// - A list of bindings is the controls' list (`controls_screen_draw`, `0x0042CD30`): its rows 15
///   apart, their text 5 right of each pane's left and 3 below its top (`0x0042D19D`,
///   `0x0042D202`, `0x0042D35A`), a row found 10 tall as far as 4 past the second pane
///   (`0x0042B78B` on), and a divider's two lines 6 and 7 below where a row's text starts, across
///   each pane but its last 2 units (`0x0042D421` on).
/// The video screen's first row's arrows and its first check box, as the executable's table has
/// them (`video_items`).
const video_back = tables.video_items[0];
const video_on = tables.video_items[1];
const video_check = tables.video_items[12];
/// How far right of a row's label the arrows' box stands.
const arrows_from = 21;

pub const settings: ui.skin.Skin = .{
    .row = .{ .width = 520, .edge = 255, .height = 26, .gap = 4, .value_from = 72, .heading_inset = 35, .section_gap = 9 },
    .check = .{ .box = 0x1A, .tick = 0x1B, .inset = 3, .size = video_check.width, .from = 31, .drop = 2, .label_gap = 22 },
    .arrows = .{ .box = 0x2E, .lit_back = 0x2F, .lit_on = 0x30, .from = arrows_from, .on_from = arrows_from + video_on.x - video_back.x, .raise = 1, .size = .{ video_back.width, video_back.height } },
    .slider = .{ .from = 31, .raise = 1, .knob = 0x2C, .track = 0x2D, .knob_size = .{ 15, 27 }, .track_drop = 10, .track_step = 45, .grip = 4, .travel = 135, .value_gap = 8 },
    .text_box = .{ .size = .{ 234, 18 }, .drop = -1, .inset = 4, .cursor = "_".*, .blink_ticks = saved_games.blink_ticks },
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
    .bindings = .{ .pitch = 15, .inset = .{ 5, 3 }, .hit_height = 10, .reach = 4, .divider_drop = 6, .divider_lines = 2, .divider_short = 2 },
};

/// The colours a screen writes in.
pub const Palette = std.EnumArray(ui.draw.Colour, [3]f32);

/// The front end's colours: plain text blue, bright text white, a notice gold, a warning yellow,
/// faint words a pale blue and muted words grey.
pub const front_end: Palette = .init(.{
    .plain = canvas_module.blue,
    .bright = canvas_module.white,
    .notice = canvas_module.gold,
    .warning = canvas_module.yellow,
    .failure = canvas_module.red,
    .faint = hud.rgb(0x85A7B5),
    .muted = hud.rgb(0x657078),
});

/// How far inside a multiplayer panel its text starts, on the left and the right.
pub const panel_inset = 7;

/// The front end's colours with `changes`, a colour for each name given, for a screen that
/// writes in colours of its own: `paletteWith(.{ .plain = orange })`.
pub fn paletteWith(comptime changes: anytype) Palette {
    var made = front_end;
    for (@typeInfo(@TypeOf(changes)).@"struct".field_names) |name| made.set(@field(ui.draw.Colour, name), @field(changes, name));
    return made;
}

/// The surface the menus' widgets draw on: a canvas of the front end, the shapes of the screen
/// shown, and the colours it writes in.
pub const Painter = struct {
    canvas: Canvas,
    /// The shapes it draws; without them it draws no shapes.
    art: ?*hud.Art,
    palette: *const Palette = &front_end,

    pub fn surface(painter: *const Painter) ui.draw.Surface {
        return .{ .context = painter, .vtable = &.{ .shape = shape, .inset_shapes = insetShapes, .text = text, .wrapped = wrapped, .fitted = fitted, .text_width = textWidth, .line_count = lineCount, .line = line, .box = box, .fill = fill, .swatch = swatch } };
    }

    /// The canvas as `state` has the surface draw: dimmed, and cut.
    fn canvasIn(painter: *const Painter, state: ui.draw.Surface.State) Canvas {
        const dimmed = painter.canvas.dimmedUnless(!state.dimmed);
        return if (state.clip) |clip| dimmed.within(clip) else dimmed;
    }

    fn from(context: *const anyopaque) *const Painter {
        return @ptrCast(@alignCast(context));
    }

    fn fontOf(painter: *const Painter, font: ui.draw.Font) *hud.Opened {
        return switch (font) {
            .small => painter.canvas.fonts.small,
            .large, .title => painter.canvas.fonts.large,
        };
    }

    fn colourOf(painter: *const Painter, colour: ui.draw.Colour) [3]f32 {
        return painter.palette.get(colour);
    }

    fn alignOf(alignment: ui.draw.Align) hud.Align {
        return switch (alignment) {
            .left => .left,
            .centre => .centre,
            .right => .right,
        };
    }

    fn shape(context: *const anyopaque, index: usize, at: [2]i32, size: f32, state: ui.draw.Surface.State) ui.draw.Error!void {
        const painter = from(context);
        try painter.canvasIn(state).shapeSized(painter.art orelse return, index, at, size);
    }

    fn insetShapes(context: *const anyopaque, outer: usize, inner: ?usize, at: [2]i32, inset: i32, stack: ui.draw.Stack, state: ui.draw.Surface.State) ui.draw.Error!void {
        const painter = from(context);
        const canvas = painter.canvasIn(state);
        const art = painter.art orelse return;
        switch (stack) {
            .inner_over => try canvas.insetShapes(art, outer, inner, at, inset),
            // The outer shape's frame starts `inset` up and left of `at`, and covers the inner
            // shape's edge (`session_loadout_draw`, `0x0044D898`, `0x0044D91A`).
            .outer_over => {
                const sprite = art.shape(outer) orelse return;
                const factor = canvas.scale();
                const anchor = canvas.point(at);
                const overhang = hud.round(@as(f32, @floatFromInt(inset)) * factor);
                const corner = [2]i32{ anchor[0] - overhang, anchor[1] - overhang };
                const size_pixels = hud.round(@as(f32, @floatFromInt(sprite.width())) * factor);
                if (inner) |index| try canvas.squareShape(art, index, anchor, size_pixels - 2 * overhang);
                try canvas.squareShape(art, outer, corner, size_pixels);
            },
        }
    }

    fn text(context: *const anyopaque, font: ui.draw.Font, at: [2]i32, words: []const u8, colour: ui.draw.Colour, alignment: ui.draw.Align, state: ui.draw.Surface.State) ui.draw.Error!void {
        const painter = from(context);
        try painter.canvasIn(state).textSized(painter.fontOf(font), at, words, painter.colourOf(colour), alignOf(alignment), sizeOf(font));
    }

    /// How large a font's text is written: a title 1.37 times the large font's size.
    fn sizeOf(font: ui.draw.Font) f32 {
        return switch (font) {
            .small, .large => 1,
            .title => title_size,
        };
    }
    const title_size = 1.37;

    fn fitted(context: *const anyopaque, font: ui.draw.Font, at: [2]i32, width: i32, row: ?i32, words: []const u8, colour: ui.draw.Colour, alignment: ui.draw.Align, state: ui.draw.Surface.State) ui.draw.Error!void {
        const painter = from(context);
        const canvas = painter.canvasIn(state);
        const opened = painter.fontOf(font);
        const measured: f32 = @floatFromInt(@max(1, opened.textWidth(words)));
        const fit = @min(1, @as(f32, @floatFromInt(width)) / measured);
        const scale = canvas.scale();
        var point = canvas.point(at);
        if (row) |height| {
            point[1] += hud.round(try canvas_module.centredInkOffset(opened, @as(f32, @floatFromInt(height)) * scale, scale * fit));
        } else {
            // Words drawn narrower stay in the middle of the line they would fill at full size.
            point[1] += hud.round(@as(f32, @floatFromInt(opened.font.header.height)) * scale * (1 - fit) / 2);
        }
        _ = try hud.drawTextIn(opened, canvas.gpa, canvas.target, point, words, hud.atBrightness(painter.colourOf(colour), canvas.brightness), alignOf(alignment), scale * fit, null);
    }

    fn wrapped(context: *const anyopaque, font: ui.draw.Font, at: [2]i32, words: []const u8, colour: ui.draw.Colour, alignment: ui.draw.Align, lines: ui.draw.Lines, state: ui.draw.Surface.State) ui.draw.Error!void {
        const painter = from(context);
        try painter.canvasIn(state).wrapped(painter.fontOf(font), at, words, painter.colourOf(colour), alignOf(alignment), .{ .width = lines.width, .height = lines.height, .most = lines.most });
    }

    fn textWidth(context: *const anyopaque, font: ui.draw.Font, words: []const u8) i32 {
        return @intCast(from(context).fontOf(font).textWidth(words));
    }

    fn lineCount(context: *const anyopaque, font: ui.draw.Font, words: []const u8, lines: ui.draw.Lines) usize {
        return (Canvas.Lines{ .width = lines.width, .height = lines.height, .most = lines.most }).count(from(context).fontOf(font), words);
    }

    fn line(context: *const anyopaque, start: [2]i32, end: [2]i32, stroke: ui.draw.Stroke) void {
        from(context).canvas.line(start, end, switch (stroke) {
            .outline => canvas_module.blue,
            .divider => divider_colour,
        });
    }
    const divider_colour = hud.rgb(0x324A55);
    const raised_colour = hud.rgb(0x09171D);
    /// A panel's ground: dark, and two thirds opaque.
    const panel_colour: [4]f32 = .{ 0.015, 0.033, 0.048, 0.67 };

    fn box(context: *const anyopaque, area: Area) void {
        from(context).canvas.frame(area);
    }

    /// The ground is black, a chosen row's the front end's muted blue, and the game's own bar
    /// pure blue (`VFX_pane_wipe`).
    fn fill(context: *const anyopaque, area: Area, kind: ui.draw.Fill) void {
        if (area.width <= 0 or area.height <= 0) return;
        const canvas = from(context).canvas;
        const colour = switch (kind) {
            .ground => canvas_module.black,
            .chosen => canvas_module.selected_row_colour,
            .marked => canvas_module.marked_row_colour,
            .raised => raised_colour,
            .progress => canvas_module.gold,
            .panel => {
                const start = canvas.point(.{ area.x, area.y });
                const end = canvas.point(.{ area.right(), area.bottom() });
                hud.drawFilled(canvas.target, .{ .left = @floatFromInt(start[0]), .top = @floatFromInt(start[1]), .right = @floatFromInt(end[0]), .bottom = @floatFromInt(end[1]) }, panel_colour);
                return;
            },
        };
        // What stands over a screen is filled as far as its outline's far edges.
        const past: i32 = if (kind == .raised) 0 else 1;
        canvas.wipe(.{ area.x, area.y }, .{ area.right() - past, area.bottom() - past }, colour);
    }

    fn swatch(context: *const anyopaque, area: Area, rgb: [3]f32) void {
        if (area.width <= 0 or area.height <= 0) return;
        from(context).canvas.wipe(.{ area.x, area.y }, .{ area.right() - 1, area.bottom() - 1 }, rgb);
    }
};

/// The audio screen's rows (`audio_screen_draw`, `0x0042E2E0`), which differ from the video
/// screen's:
///
/// - A slider starts 18 right of its label's end, its knob's top 5 above the label's, and its knob
///   has the 175 pixels of travel the game gives a volume (`0x0042E426` on, `0x0042E5E3` on).
/// - The arrows are two shapes, `0x13` and `0x14`, lit with `0x15` and `0x16`, 9 right of the
///   label's end and 2 above its top, each found 19 by 26, the second 22 right of the first, and
///   the choice is written 55 right (`0x0042E4E4` on).
pub const audio: ui.skin.Skin = audio: {
    var made = settings;
    made.row.value_from = 55;
    made.arrows = .{ .box = 0x13, .on = 0x14, .lit_back = 0x15, .lit_on = 0x16, .from = 9, .on_from = 31, .raise = 2, .size = .{ 19, 26 } };
    made.slider.from = 18;
    made.slider.raise = 5;
    made.slider.travel = 175;
    break :audio made;
};

/// The skin `name` as the screens are drawn with it now: the original's, or what load scripts
/// have made of it (`menus.Data`).
pub fn of(name: menus.SkinName) *const ui.skin.Skin {
    return menus.skin(name);
}

/// Calls `method` of `widget` with a surface over `canvas` and the shapes of `art`, and `args`
/// after it: `with(canvas, art, ui.widgets.ListArrows.paint, arrows, .{lit})`.
pub fn with(canvas: Canvas, art: *hud.Art, comptime method: anytype, widget: anytype, args: anytype) canvas_module.Error!void {
    const painter: Painter = .{ .canvas = canvas, .art = art };
    return @call(.auto, method, .{ widget, painter.surface() } ++ args);
}

/// A list of `count` rows showing `shown` at once, which scrolls as the settings screen's do.
pub fn list(count: usize, shown: usize, ticks: u32) ui.list.Held {
    return of(.settings).listOf(count, shown, ticks);
}

/// The arrows that scroll a list, at `at`.
pub fn listArrows(at: [2]i32) ui.widgets.ListArrows {
    return ui.widgets.listArrows(of(.settings), at);
}

/// The settings screen's arrows alone at `at`, as a pager has them.
pub fn pager(at: [2]i32) ui.widgets.Line {
    return .withArrowsAt(of(.settings), at);
}

/// A check box at `at`, its label `label_gap` right of it, found from `reach` left of it.
pub fn check(at: [2]i32, label_gap: i32, reach: i32) ui.widgets.Check {
    return .{ .skin = of(.settings), .at = at, .label_gap = label_gap, .reach = reach };
}

/// How far right of its box a check box's label starts: the controls' controllers' (`0x0042D9F8`)
/// and the controls' check boxes' (`0x0042D7C4` on).
pub const controller_gap = settings.check.label_gap;
pub const check_gap = 18;

/// An up arrow and a down arrow in one box (`0x2A`), each lit in its half (`0x2B`, `0x27`), 26 by
/// 16, the lower 17 down; the box is 26 by 33.
pub fn moveArrows(at: [2]i32) ui.widgets.BoxedPair(ui.list.Arrow) {
    return .{ .pair = .{ .at = at, .apart = .{ 0, 17 }, .size = .{ 26, 16 } }, .box = 0x2A, .lit = .init(.{ .up = 0x2B, .down = 0x27 }) };
}
pub const move_arrows_size: [2]i32 = .{ 26, 33 };

/// The multiplayer screens' button (`multiplayer_connection_draw`, `0x004345B0`): shape `0x17`,
/// `0x18` lit, 2 below its area's top and drawn as large as the screen at full size draws it, with its
/// label 25 from the area's edge.
pub const multiplayer_button: ui.skin.Button = .{ .shapes = .{ .off = 0x17, .lit = 0x18 }, .label_from = 25, .shape_drop = 2, .shape_size = 1.0 / menus.density.text_scale };

/// A multiplayer screen's button in `area`, its shape at the area's left.
pub fn button(area: Area) ui.widgets.Button {
    return .{ .area = area, .look = &multiplayer_button };
}

/// The arrows that scroll the multiplayer screens' text, one over the other in one shape (`0x19`),
/// each lit in its half (`0x1A`, `0x16`): the pointer finds them 28 by 14, 15 apart, and the lower
/// one is lit 17 below the box's top.
pub fn scrollArrows(at: [2]i32) ui.widgets.BoxedPair(ui.list.Arrow) {
    return .{ .pair = .{ .at = at, .apart = .{ 0, 15 }, .size = .{ 28, 14 } }, .box = 0x19, .lit = .init(.{ .up = 0x1A, .down = 0x16 }), .lit_apart = .{ 0, 17 } };
}

/// Draws `item` on `canvas` with the shapes of `art`, as it is under the pointer or not.
pub fn paintItem(canvas: Canvas, art: *hud.Art, item: ui.sheet.Item, under: bool) canvas_module.Error!void {
    const painter: Painter = .{ .canvas = canvas, .art = art };
    try item.paint(painter.surface(), canvas.strings.source(), under);
}

comptime {
    // A row's control and value fit right of its label.
    std.debug.assert(settings.row.edge + settings.arrows.from + settings.text_box.size[0] <= settings.row.width);
}
