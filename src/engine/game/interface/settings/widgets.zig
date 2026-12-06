//! The settings screen's widgets, which its tabs are put together from: what the original's
//! settings screens draw with their shapes (`settings.shapes_name`), each placed on the front end's
//! screen, drawn, and found under the pointer. They are the menus' widgets (`ui.widgets`) with the
//! settings screen's skin (`skin.settings`), on the front end's canvas, taking the game's strings
//! and giving the screen's rectangles.
//!
//! - `Line`: a row as the video screen lays one out, its label, an arrows' box or a check box, and
//!   its value.
//! - `Box`, a check box or a radio button, and `Toggle`, one with its label beside it.
//! - `ArrowPair`: two arrows, the audio screen's (`StepArrows`) or a list's (`ListArrows`); and
//!   `UpDown`, an up and a down arrow in one box.
//! - `Slider`: the volumes' and the brightness's.
//! - `List`, the rows a list shows, which its `ListArrows` scroll; and `Pane`, a list of `Line`s in
//!   a frame, with its arrows.
//! - `heading`: the large font's words over a frame.

const std = @import("std");
const Allocator = std.mem.Allocator;

const ui = @import("../../../ui.zig");
const Area = ui.layout.Area;
const input = @import("../../../input.zig");
const hud = @import("../../hud.zig");
const canvas_module = @import("../canvas.zig");
const Canvas = canvas_module.Canvas;
const Rect = canvas_module.Rect;
const Label = canvas_module.Label;
const Arrow = canvas_module.Arrow;
const Error = canvas_module.Error;
const blue = canvas_module.blue;
const skin = @import("../skin.zig");

/// The settings screen's skin, which every widget here is laid out and drawn by.
const look = &skin.settings;

/// An arrow, which steps a choice back or on, and the choice a step from another, as the menus'
/// pages have them (`ui.page`).
pub const Step = ui.page.Step;
pub const steppedIndex = ui.page.steppedIndex;

/// The choice of `E` a step from `current`, in its order, round from the last to the first.
pub fn steppedChoice(comptime E: type, current: E, step: Step) E {
    const choices = comptime std.enums.values(E);
    return choices[steppedIndex(std.mem.findScalar(E, choices, current), choices.len, step)];
}

/// A row, as the game's video screen lays one out (`video_screen_draw`, `0x0042F440`): its label to
/// the left of x 280, its `edge`; its arrows' box or its check box right of that; and its value
/// (`skin.settings`). A row placed elsewhere keeps its columns as far from its edge.
pub const Line = struct {
    /// Where its label's text stands, from the top.
    y: i32,
    /// Where its label ends, across, which its columns stand right of.
    edge: i32 = original_edge,

    pub const original_edge = 280;
    /// The arrows' box's height, from a pixel above the label.
    pub const arrows_height = look.row.height;

    /// Where OpenReliant's lists on the settings screen's shapes, the video tab's graphics and a
    /// mod's options, end their rows' labels: 20 right of the game's lists.
    pub const list_edge = original_edge + 20;

    /// The left of those lists' frames.
    pub const frame_left = list_edge - look.row.edge;

    /// The row as the menus' widgets lay it out.
    pub fn placed(line: Line) ui.widgets.Line {
        return .endingAt(look, line.edge, line.y);
    }

    /// A line whose arrow pair starts at `at`, for screens that use only the arrows.
    pub fn withArrowsAt(at: [2]i32) Line {
        return .{ .edge = at[0] - look.arrows.from, .y = at[1] + look.arrows.raise };
    }

    pub fn label(line: Line, text: Label.Text) Label {
        return .{ .text = text, .at = line.placed().labelAt(), .alignment = .right };
    }

    pub fn value(line: Line, text: Label.Text) Label {
        return .{ .text = text, .at = line.placed().valueAt() };
    }

    /// Where the pointer finds its arrow `step`.
    pub fn arrow(line: Line, step: Step) Rect {
        return .of(line.placed().arrow(step));
    }

    /// The arrow at `at`.
    pub fn arrowAt(line: Line, at: [2]i32) ?Step {
        for (std.enums.values(Step)) |step| if (line.arrow(step).holds(at)) return step;
        return null;
    }

    /// Where the pointer finds its check box.
    pub fn boxRect(line: Line) Rect {
        return .of(line.placed().box());
    }

    pub fn drawArrows(line: Line, canvas: Canvas, art: *hud.Art) Error!void {
        try canvas.shape(art, look.arrows.box, line.placed().arrows().at);
    }

    /// Its arrow `step` lit, as under the pointer.
    pub fn drawLit(line: Line, canvas: Canvas, art: *hud.Art, step: Step) Error!void {
        const painter: skin.Painter = .{ .canvas = canvas, .art = art };
        try line.placed().paintLit(painter.surface(), step);
    }

    /// The row whole: its label, and its check box, ticked or not, or its arrows and its value,
    /// all dimmed where it can't be changed.
    pub fn draw(line: Line, canvas: Canvas, art: *hud.Art, shown: Shown) Error!void {
        const painter: skin.Painter = .{ .canvas = canvas.dimmedUnless(shown.usable), .art = art };
        try line.placed().paint(painter.surface(), .{
            .label = canvas.wordsOf(shown.label),
            .control = switch (shown.control) {
                .check => |ticked| .{ .check = ticked },
                .choice => |text| .{ .choice = canvas.wordsOf(text) },
            },
        });
    }

    /// What a row shows: its label, and its check box or its choice; dimmed where it can't be
    /// changed.
    pub const Shown = struct {
        label: Label.Text,
        control: Control,
        usable: bool = true,
    };

    pub const Control = union(enum) {
        /// A check box, ticked or not.
        check: bool,
        /// A choice the arrows step through, by its value.
        choice: Label.Text,
    };
};

/// A check box or a radio button of the screen's shapes: the box, shape `0x1A`, and the tick in the
/// one set, `0x1B`, three pixels in (`0x0042D75E` on, `0x0042D96C` on).
///
/// The box is 17 across with its corner one pixel up and left of where it is drawn, and the tick is
/// 11 across, so the tick stands three pixels inside the box on every side, a pixel clear of its
/// line.
///
/// **Improvement:** the box and the tick are placed on the window's pixels together
/// (`Canvas.insetShapes`), so the rim round the tick is the same on every side at any size. Each
/// rounded to the window's pixels on its own, as two shapes are, the tick stands off the box's
/// middle in most windows. `--original` draws them that way.
pub const Box = struct {
    /// Its size, where the pointer finds it.
    pub const size = look.check.size;

    pub fn draw(canvas: Canvas, art: *hud.Art, at: [2]i32, ticked: bool) Error!void {
        const painter: skin.Painter = .{ .canvas = canvas, .art = art };
        try ui.widgets.paintCheck(painter.surface(), look, .{ .x = at[0], .y = at[1], .width = size, .height = size }, ticked);
    }
};

/// A check box or a radio button with its label beside it, at the box's height, as the controls
/// screen has them (`0x0042D96C` on, `0x0042D9F8` on): the controllers' labels 22 right of their
/// boxes, the check boxes' 18. Both are dimmed where it can't be changed.
pub const Toggle = struct {
    /// Where its box stands.
    at: [2]i32,
    /// How far right of the box its label starts.
    gap: i32 = controller_gap,
    /// How far left of the box the pointer finds it, as the controls' check boxes are found 4 to
    /// the left (`0x0042B70D` on), the box's width across from there.
    reach: i32 = 0,

    /// How far right of their boxes the controllers' labels start, and the check boxes'.
    pub const controller_gap = 22;
    pub const check_gap = 18;

    /// Where the pointer finds it.
    pub fn rect(toggle: Toggle) Rect {
        return .{ .x = @intCast(toggle.at[0] - toggle.reach), .y = @intCast(toggle.at[1]), .width = Box.size, .height = Box.size };
    }

    /// Its label, `text`.
    pub fn label(toggle: Toggle, text: Label.Text) Label {
        return .{ .text = text, .at = .{ toggle.at[0] + toggle.gap, toggle.at[1] } };
    }

    /// Its label, `text`, and its box, ticked or not, both dimmed where it can't be changed.
    pub fn draw(toggle: Toggle, canvas: Canvas, art: *hud.Art, text: Label.Text, ticked: bool, usable: bool) Error!void {
        const drawn = canvas.dimmedUnless(usable);
        try toggle.label(text).write(drawn, drawn.fonts.small, blue);
        try Box.draw(drawn, art, toggle.at, ticked);
    }
};

/// A pair of arrows of the screen's shapes, keyed by `Key`, each lit under the pointer: the first
/// at `at`, the second `layout.apart` from it, each found `layout.size` from `layout.reach` left of
/// its shape.
pub fn ArrowPair(comptime Key: type, comptime layout: PairLayout(Key)) type {
    return struct {
        /// Where the first arrow's shape stands.
        at: [2]i32,

        const Arrows = @This();

        /// The pair as the menus' widgets lay it out.
        pub fn placed(arrows: Arrows) ui.widgets.ArrowPair(Key) {
            return .{ .pair = .{ .at = arrows.at, .apart = layout.apart, .size = layout.size, .reach = layout.reach }, .shapes = layout.shapes };
        }

        /// Where the pointer finds the arrow `key`.
        pub fn rect(arrows: Arrows, key: Key) Rect {
            return .of(arrows.placed().area(key));
        }

        /// The arrow at `at`.
        pub fn itemAt(arrows: Arrows, at: [2]i32) ?Key {
            for (std.enums.values(Key)) |key| if (arrows.rect(key).holds(at)) return key;
            return null;
        }

        /// Both arrows, and `lit` lit.
        pub fn draw(arrows: Arrows, canvas: Canvas, art: *hud.Art, lit: ?Key) Error!void {
            const painter: skin.Painter = .{ .canvas = canvas, .art = art };
            try arrows.placed().paint(painter.surface(), lit);
        }
    };
}

/// How an `ArrowPair` is laid out, and the shapes each arrow is drawn with, as it stands and lit.
pub fn PairLayout(comptime Key: type) type {
    return struct {
        apart: [2]i32,
        size: [2]i32,
        reach: i32 = 0,
        shapes: std.EnumArray(Key, ui.skin.Lit),
    };
}

/// A pair of arrows, as the audio screen's 3D SOUND has them (`0x0042E4E4` on): back, shape `0x13`,
/// and on, `0x14`, 22 right of it, lit under the pointer with `0x15` and `0x16`, each found 19 by 26.
pub const StepArrows = ArrowPair(Step, .{
    .apart = .{ 22, 0 },
    .size = .{ 19, 26 },
    .shapes = .init(.{
        .back = .{ .off = 0x13, .lit = 0x15 },
        .on = .{ .off = 0x14, .lit = 0x16 },
    }),
});

/// A list's arrows, as the controls' list has them (`0x0042D8CA` on): the up arrow above the down
/// arrow, each lit under the pointer, and found from 4 pixels left of its shape (`0x0042B69A` on),
/// as the skin has them (`skin.settings.list`).
pub const ListArrows = ArrowPair(Arrow, .{
    .apart = .{ 0, look.list.arrows_apart },
    .size = look.list.arrows_size,
    .reach = look.list.arrows_reach,
    .shapes = .init(.{ .up = look.list.up, .down = look.list.down }),
});

/// An up arrow over a down arrow in one gold box of the screen's shapes: the box, shape `0x2A`, 26 by
/// 33, whose halves light under the pointer with `0x2B`, the up arrow, and `0x27`, the down arrow,
/// each 26 by 16, the down arrow 17 below the up arrow. It is a different pair from the lists'
/// arrows, which scroll.
///
/// **Improvement:** the game's screens don't draw this box.
pub const UpDown = struct {
    /// Where the box's corner stands.
    at: [2]i32,

    const box_shape = 0x2A;
    const lit_shapes: std.EnumArray(Arrow, usize) = .init(.{ .up = 0x2B, .down = 0x27 });
    /// The box's size, and each arrow's, where the pointer finds it.
    pub const box_size: [2]i32 = .{ 26, 33 };
    pub const size: [2]i32 = .{ 26, 16 };
    /// How far below the up arrow the down arrow stands.
    const down_from = 17;

    fn halves(box: UpDown) ui.widgets.Pair {
        return .{ .at = box.at, .apart = .{ 0, down_from }, .size = size };
    }

    /// Where the pointer finds an arrow.
    pub fn rect(box: UpDown, way: Arrow) Rect {
        return .of(box.halves().area(@backingInt(way)));
    }

    /// The arrow at `at`.
    pub fn itemAt(box: UpDown, at: [2]i32) ?Arrow {
        for (std.enums.values(Arrow)) |way| if (box.rect(way).holds(at)) return way;
        return null;
    }

    /// The box, and the arrow `lit` lit.
    pub fn draw(box: UpDown, canvas: Canvas, art: *hud.Art, lit: ?Arrow) Error!void {
        try canvas.shape(art, box_shape, box.at);
        if (lit) |way| try canvas.shape(art, lit_shapes.get(way), box.halves().corner(@backingInt(way)));
    }

    comptime {
        std.debug.assert(@backingInt(Arrow.up) == 0 and @backingInt(Arrow.down) == 1);
    }
};

/// A slider of the screen's shapes, as the audio's volumes and the video's brightness have it: a
/// knob, shape `0x2C`, 15 by 27, which slides `travel` to the right of where it starts, 175 on the
/// game's screens (`original_travel`), and a track, shape `0x2D`, 10 below the knob's top, every 45
/// from where the knob starts until `end` (`0x0042E5E3` on, `0x0042FA39` on). The pointer holds the
/// knob 4 pixels to the right of its left edge (`0x0042DEB3`, `0x0042EB27`). The shapes and the
/// measures are the skin's (`skin.settings.slider`).
pub const Slider = struct {
    /// Where the knob's corner stands at the slider's start.
    from: [2]i32,
    /// Where the track's marks end.
    end: i32,
    travel: i32 = original_travel,

    pub const original_travel = 175;

    /// The slider as the menus' widgets lay it out.
    pub fn placed(slider: Slider) ui.widgets.Slider {
        return .{ .look = &look.slider, .from = slider.from, .travel = slider.travel, .end = slider.end };
    }

    /// The knob `along` its travel from the start, where the pointer finds it.
    pub fn knob(slider: Slider, along: i32) Rect {
        return .of(slider.placed().knob(along));
    }

    /// How far along its travel the knob held stands, for the pointer at `x`.
    pub fn held(slider: Slider, x: i32) i32 {
        return slider.placed().held(x);
    }

    pub fn drawTrack(slider: Slider, canvas: Canvas, art: *hud.Art) Error!void {
        const painter: skin.Painter = .{ .canvas = canvas, .art = art };
        try slider.placed().paintTrack(painter.surface());
    }

    pub fn drawKnob(slider: Slider, canvas: Canvas, art: *hud.Art, along: i32) Error!void {
        const painter: skin.Painter = .{ .canvas = canvas, .art = art };
        try slider.placed().paintKnob(painter.surface(), along);
    }

    /// OpenReliant's: where its value is written, past the knob at the end of its travel, on the
    /// row whose label stands at `y`.
    pub fn valueLabel(slider: Slider, y: i32, text: Label.Text) Label {
        return .{ .text = text, .at = slider.placed().valueAt(y) };
    }
};

/// Writes `label` as a heading over a frame, in the large font, blue, as the controls' FUNCTION and
/// CONTROL (`0x0042CFC0`, `0x0042CFEC`).
pub fn heading(canvas: Canvas, label: Label) Allocator.Error!void {
    try label.write(canvas, canvas.fonts.large, blue);
}

/// The rows a list of the screen's shows, a few at a time, as the controls' list shows its own:
/// its arrows scroll it a row, and again each `scroll_ticks` while one is held (`0x0042BD09`,
/// `0x0042BD2C`).
pub const List = ui.list.Held;
pub const scroll_ticks = look.list.scroll_ticks;

/// A list of `count` rows, `shown` at a time, from the first, an arrow scrolling them after
/// `ticks`.
pub fn list(count: u8, shown: u8, ticks: u32) List {
    return .of(count, shown, ticks, scroll_ticks);
}

/// The arrow key held on `keyboard`, Up or Down, which scrolls a list as its arrows do
/// (`List.scrollBy`).
///
/// **Improvement:** the game's lists scroll by their arrows alone.
pub fn heldArrow(keyboard: *input.Keyboard) ?Arrow {
    if (keyboard.pressed(@backingInt(input.Key.up), .none, false)) return .up;
    if (keyboard.pressed(@backingInt(input.Key.down), .none, false)) return .down;
    return null;
}

/// A list of `Line`s in a frame, as the controls' list is framed and scrolled by its arrows: the
/// rows shown stand `spacing` apart from `first` down, their labels ending at `edge`.
pub const Pane = struct {
    frame: Area,
    arrows: ListArrows,
    /// Where the first row shown has its label, from the top.
    first: i32,
    spacing: i32,
    edge: i32 = Line.original_edge,

    /// How far apart the rows of OpenReliant's lists on the settings screen's shapes stand
    /// (`settingsList`).
    pub const list_spacing = look.pitch();

    /// One of OpenReliant's lists, showing `rows` rows from `top`: a frame from `Line.frame_left`,
    /// as tall as the rows, the rows' labels ending at `Line.list_edge`, and the list's arrows
    /// right of its top, all by the skin's measures.
    pub fn settingsList(top: i32, rows: i32) Pane {
        const frame: Area = .{ .x = Line.frame_left, .y = top, .width = look.row.width, .height = look.frameHeight(rows) };
        return .{
            .frame = frame,
            .arrows = .{ .at = .{ frame.right() + look.list.arrows_gap, top } },
            .first = look.firstRow(top),
            .spacing = list_spacing,
            .edge = Line.list_edge,
        };
    }

    /// What the pointer finds on it: one of its arrows, or a row's arrow or check box, the row by
    /// its place in the list.
    pub const Item = union(enum) {
        scroll: Arrow,
        step: Stepped,
        check: u8,
    };

    pub const Stepped = ui.page_screen.Item.Stepped;

    /// The line of the row shown `place`th from the top.
    pub fn line(pane: Pane, place: usize) Line {
        return .{ .y = pane.first + @as(i32, @intCast(place)) * pane.spacing, .edge = pane.edge };
    }

    /// The item at `at`, among the rows of `shown` that `rows` shows.
    pub fn itemAt(pane: Pane, rows: List, shown: []const Line.Shown, at: [2]i32) ?Item {
        if (pane.arrows.itemAt(at)) |arrow| return .{ .scroll = arrow };
        for (rows.rows.first..rows.rows.end(), 0..) |row, place| {
            const placed = pane.line(place);
            switch (shown[row].control) {
                .check => if (placed.boxRect().holds(at)) return .{ .check = @intCast(row) },
                .choice => if (placed.arrowAt(at)) |step| return .{ .step = .{ .row = @intCast(row), .step = step } },
            }
        }
        return null;
    }

    /// The frame, the rows of `shown` that `rows` shows, the arrow of `lit`'s lit, and the list's
    /// arrows, the one of `lit` lit.
    pub fn draw(pane: Pane, canvas: Canvas, art: *hud.Art, rows: List, shown: []const Line.Shown, lit: ?Item) Error!void {
        canvas.frame(pane.frame);
        for (rows.rows.first..rows.rows.end(), 0..) |row, place| try pane.line(place).draw(canvas, art, shown[row]);
        var lit_arrow: ?Arrow = null;
        if (lit) |item| switch (item) {
            .scroll => |arrow| lit_arrow = arrow,
            .step => |stepped| if (rows.place(stepped.row)) |place| try pane.line(place).drawLit(canvas, art, stepped.step),
            .check => {},
        };
        try pane.arrows.draw(canvas, art, lit_arrow);
    }
};

test steppedChoice {
    const Three = enum { a, b, c };
    try std.testing.expectEqual(Three.b, steppedChoice(Three, .a, .on));
    try std.testing.expectEqual(Three.a, steppedChoice(Three, .c, .on));
    try std.testing.expectEqual(Three.c, steppedChoice(Three, .a, .back));
    // One not among them steps on to the first, or back to the last.
    try std.testing.expectEqual(0, steppedIndex(null, 3, .on));
    try std.testing.expectEqual(2, steppedIndex(null, 3, .back));
}

test Line {
    const line: Line = .{ .y = 129 };
    // The arrows' halves, found a pixel above the label, and the box two below it.
    try std.testing.expectEqual(Step.back, line.arrowAt(.{ 305, 135 }).?);
    try std.testing.expectEqual(Step.on, line.arrowAt(.{ 322, 135 }).?);
    try std.testing.expectEqual(null, line.arrowAt(.{ 340, 135 }));
    try std.testing.expectEqual(Rect{ .x = 311, .y = 131, .width = 16, .height = 16 }, line.boxRect());
    // Placed elsewhere, its columns as far from its edge.
    const moved: Line = .{ .y = 129, .edge = 300 };
    try std.testing.expectEqual(Step.back, moved.arrowAt(.{ 325, 135 }).?);
    try std.testing.expectEqual([2]i32{ 372, 129 }, moved.value(.{ .words = "" }).at);
}

test Toggle {
    // The controls' check boxes are found from 4 pixels left of the box, their labels 18 right.
    const check: Toggle = .{ .at = .{ 349, 325 }, .gap = Toggle.check_gap, .reach = 4 };
    try std.testing.expectEqual(Rect{ .x = 345, .y = 325, .width = 16, .height = 16 }, check.rect());
    try std.testing.expectEqual([2]i32{ 367, 325 }, check.label(.{ .words = "" }).at);
}

test UpDown {
    const box: UpDown = .{ .at = .{ 372, 364 } };
    try std.testing.expectEqual(Rect{ .x = 372, .y = 381, .width = 26, .height = 16 }, box.rect(.down));
    try std.testing.expectEqual(Arrow.up, box.itemAt(.{ 380, 370 }).?);
    try std.testing.expectEqual(Arrow.down, box.itemAt(.{ 380, 390 }).?);
    try std.testing.expectEqual(null, box.itemAt(.{ 380, 380 }));
    try std.testing.expectEqual(null, box.itemAt(.{ 410, 370 }));
}

test StepArrows {
    // The audio screen's, found 19 by 26 from x 300 and 322.
    const arrows: StepArrows = .{ .at = .{ 300, 369 } };
    try std.testing.expectEqual(Rect{ .x = 322, .y = 369, .width = 19, .height = 26 }, arrows.rect(.on));
    try std.testing.expectEqual(Step.back, arrows.itemAt(.{ 305, 375 }).?);
}

test "the lists' arrows and panes" {
    // The controls' arrows, found 28 by 16 from x 370.
    const arrows: ListArrows = .{ .at = .{ 374, 136 } };
    try std.testing.expectEqual(Rect{ .x = 370, .y = 156, .width = 28, .height = 16 }, arrows.rect(.down));
    try std.testing.expectEqual(Arrow.up, arrows.itemAt(.{ 380, 143 }).?);
    // A pane of four rows showing two, scrolled one down: its second row shown is the list's third.
    const pane: Pane = .{ .frame = .{ .x = 45, .y = 136, .width = 300, .height = 60 }, .arrows = arrows, .first = 140, .spacing = 26 };
    var rows = list(4, 2, 0);
    rows.scrollHeld(.down, 1);
    const shown = [_]Line.Shown{
        .{ .label = .{ .words = "A" }, .control = .{ .check = true } },
        .{ .label = .{ .words = "B" }, .control = .{ .choice = .{ .words = "ON" } } },
        .{ .label = .{ .words = "C" }, .control = .{ .choice = .{ .words = "OFF" } } },
        .{ .label = .{ .words = "D" }, .control = .{ .check = false } },
    };
    try std.testing.expectEqual(Pane.Item{ .step = .{ .row = 1, .step = .on } }, pane.itemAt(rows, &shown, .{ 322, 145 }).?);
    try std.testing.expectEqual(Pane.Item{ .step = .{ .row = 2, .step = .back } }, pane.itemAt(rows, &shown, .{ 305, 171 }).?);
    try std.testing.expectEqual(Pane.Item{ .scroll = .down }, pane.itemAt(rows, &shown, .{ 380, 160 }).?);
}
