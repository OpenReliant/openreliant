//! The widgets a menu is made of, laid out and drawn by a skin (`skin.zig`) on a surface
//! (`draw.zig`): a pair of arrows, a slider, a row with its label and its check box, arrows, slider
//! or text box, and the arrows that scroll a list. Each is a value that says where its parts stand,
//! so a screen finds the pointer on what it draws.

const std = @import("std");

const draw = @import("draw.zig");
const Surface = draw.Surface;
const Area = @import("layout.zig").Area;
const list_module = @import("list.zig");
const Arrow = list_module.Arrow;
const page = @import("page.zig");
const Step = page.Step;
const skin_module = @import("skin.zig");
const Skin = skin_module.Skin;
const Lit = skin_module.Lit;

/// Two things the pointer presses, the second `apart` from the first, such as a pair of arrows.
/// The pointer finds each `size` from `reach` left of its shape.
pub const Pair = struct {
    at: [2]i32,
    apart: [2]i32,
    size: [2]i32,
    reach: i32 = 0,

    /// Where the shape of the first, or of the second, stands.
    pub fn corner(pair: Pair, which: u1) [2]i32 {
        return if (which == 0) pair.at else .{ pair.at[0] + pair.apart[0], pair.at[1] + pair.apart[1] };
    }

    /// Where the pointer finds the first, or the second.
    pub fn area(pair: Pair, which: u1) Area {
        const from = pair.corner(which);
        return .{ .x = from[0] - pair.reach, .y = from[1], .width = pair.size[0], .height = pair.size[1] };
    }

    /// The one at `at`.
    pub fn itemAt(pair: Pair, at: [2]i32) ?u1 {
        for ([_]u1{ 0, 1 }) |which| if (pair.area(which).holds(at)) return which;
        return null;
    }
};

/// A pair of arrows named by the two tags of `Key`, each drawn with its own shape, and with
/// another over it while it is lit.
pub fn ArrowPair(comptime Key: type) type {
    return struct {
        pair: Pair,
        shapes: std.EnumArray(Key, Lit),

        const Arrows = @This();

        comptime {
            std.debug.assert(std.enums.values(Key).len == 2);
        }

        fn which(key: Key) u1 {
            return @intCast(std.mem.findScalar(Key, std.enums.values(Key), key).?);
        }

        /// Where the shape of the arrow `key` stands.
        pub fn corner(arrows: Arrows, key: Key) [2]i32 {
            return arrows.pair.corner(which(key));
        }

        /// Where the pointer finds the arrow `key`.
        pub fn area(arrows: Arrows, key: Key) Area {
            return arrows.pair.area(which(key));
        }

        /// The arrow at `at`.
        pub fn itemAt(arrows: Arrows, at: [2]i32) ?Key {
            return std.enums.values(Key)[arrows.pair.itemAt(at) orelse return null];
        }

        /// Both arrows, and `lit` lit.
        pub fn paint(arrows: Arrows, surface: Surface, lit: ?Key) draw.Error!void {
            for (std.enums.values(Key)) |key| {
                const shapes = arrows.shapes.get(key);
                try surface.shape(shapes.off, arrows.corner(key));
                if (lit == key) try surface.shape(shapes.lit, arrows.corner(key));
            }
        }
    };
}

/// Two halves of one box, named by the two tags of `Key`: one shape for the box, and one for each
/// half lit, drawn over it.
pub fn BoxedPair(comptime Key: type) type {
    return struct {
        pair: Pair,
        box: usize,
        lit: std.EnumArray(Key, usize),
        /// How far from the first half's the second half's lit shape is drawn, where that is not
        /// how far apart the pointer finds them.
        lit_apart: ?[2]i32 = null,

        const Halves = @This();

        comptime {
            std.debug.assert(std.enums.values(Key).len == 2);
        }

        fn which(key: Key) u1 {
            return @intCast(std.mem.findScalar(Key, std.enums.values(Key), key).?);
        }

        /// Where the pointer finds the half `key`.
        pub fn area(halves: Halves, key: Key) Area {
            return halves.pair.area(which(key));
        }

        /// The half at `at`.
        pub fn itemAt(halves: Halves, at: [2]i32) ?Key {
            return std.enums.values(Key)[halves.pair.itemAt(at) orelse return null];
        }

        /// The box, and the half `lit` lit.
        pub fn paint(halves: Halves, surface: Surface, lit: ?Key) draw.Error!void {
            try surface.shape(halves.box, halves.pair.at);
            const key = lit orelse return;
            const apart = halves.lit_apart orelse halves.pair.apart;
            const second: i32 = which(key);
            try surface.shape(halves.lit.get(key), .{ halves.pair.at[0] + second * apart[0], halves.pair.at[1] + second * apart[1] });
        }
    };
}

/// A button: its shape at one end of its area and its label beside it, drawn no wider than the
/// room the area leaves it.
pub const Button = struct {
    area: Area,
    look: *const skin_module.Button,
    /// The end of the area the button keeps to: its shape first from the left, or its label
    /// ending at the right.
    edge: Edge = .left,

    pub const Edge = enum { left, right };

    /// The button with its label ending at its area's right edge.
    pub fn toRight(button: Button) Button {
        var changed = button;
        changed.edge = .right;
        return changed;
    }

    /// Dimmed unless `usable`, and lit while `lit`.
    pub fn paint(button: Button, given: Surface, words: []const u8, usable: bool, lit: bool) draw.Error!void {
        const surface = given.dimmedUnless(usable);
        const look = button.look;
        const width = button.area.width - look.label_from;
        const label_x, const shape_x = switch (button.edge) {
            .left => .{ button.area.x + look.label_from, button.area.x },
            .right => .{ button.area.right(), button.area.right() - @min(surface.textWidth(.small, words), width) - look.label_from },
        };
        try surface.shapeSized(if (lit) look.shapes.lit else look.shapes.off, .{ shape_x, button.area.y + look.shape_drop }, look.shape_size);
        try surface.fitted(.small, .{ label_x, button.area.y }, width, words, if (lit) .bright else .plain, if (button.edge == .right) .right else .left);
    }
};

/// Writes a line being typed in `area`: the end of `words` that fits beside `cursor`, and the
/// cursor after it while `shown`.
pub fn paintTyped(surface: Surface, area: Area, font: draw.Font, words: []const u8, cursor: []const u8, shown: bool, colour: draw.Colour) draw.Error!void {
    var line = words;
    const room = area.width - surface.textWidth(font, cursor);
    while (line.len != 0 and surface.textWidth(font, line) > room) line = line[1..];
    const inside = surface.within(area);
    try inside.text(font, .{ area.x, area.y }, line, colour, .left);
    if (shown) try inside.text(font, .{ area.x + surface.textWidth(font, line), area.y }, cursor, colour, .left);
}

/// A check box at `at` with its label `label_gap` right of it, which the pointer finds from
/// `reach` left of the box.
pub const Check = struct {
    skin: *const Skin,
    at: [2]i32,
    label_gap: i32,
    reach: i32 = 0,

    /// Where the pointer finds it.
    pub fn area(check: Check) Area {
        return .{ .x = check.at[0] - check.reach, .y = check.at[1], .width = check.skin.check.size, .height = check.skin.check.size };
    }

    /// Where its label starts.
    pub fn labelAt(check: Check) [2]i32 {
        return .{ check.at[0] + check.label_gap, check.at[1] };
    }

    /// The box alone, ticked or not.
    pub fn paintBox(check: Check, surface: Surface, ticked: bool) draw.Error!void {
        try paintCheck(surface, check.skin, .{ .x = check.at[0], .y = check.at[1], .width = check.skin.check.size, .height = check.skin.check.size }, ticked);
    }

    /// The box and `label`, both dimmed unless `usable`.
    pub fn paint(check: Check, given: Surface, label: []const u8, ticked: bool, usable: bool) draw.Error!void {
        const surface = given.dimmedUnless(usable);
        try surface.text(.small, check.labelAt(), label, .plain, .left);
        try check.paintBox(surface, ticked);
    }
};

/// The arrows that scroll a list, the up arrow at `at` and the down arrow below it.
pub const ListArrows = ArrowPair(Arrow);

pub fn listArrows(skin: *const Skin, at: [2]i32) ListArrows {
    const list = skin.list;
    return .{
        .pair = .{ .at = at, .apart = .{ 0, list.arrows_apart }, .size = list.arrows_size, .reach = list.arrows_reach },
        .shapes = .init(.{ .up = list.up, .down = list.down }),
    };
}

/// A progress bar: an outline round `area`, filled from the left `inside` within it.
pub const Bar = struct {
    area: Area,
    inside: i32,

    /// How wide the filled part is when `fraction` of the work is done, from none to all.
    pub fn filled(bar: Bar, fraction: f32) i32 {
        const room: f32 = @floatFromInt(bar.area.width - 2 * bar.inside);
        return @intFromFloat(@round(std.math.clamp(fraction, 0, 1) * room));
    }

    /// Draws the outline, and the filled part where `fraction` is known.
    pub fn paint(bar: Bar, surface: Surface, fraction: ?f32) void {
        surface.box(bar.area);
        const done = bar.filled(fraction orelse return);
        surface.fill(.{ .x = bar.area.x + bar.inside, .y = bar.area.y + bar.inside, .width = done, .height = bar.area.height - 2 * bar.inside }, .progress);
    }
};

test Bar {
    const bar: Bar = .{ .area = .{ .x = 10, .y = 10, .width = 104, .height = 8 }, .inside = 2 };
    try std.testing.expectEqual(0, bar.filled(0));
    try std.testing.expectEqual(50, bar.filled(0.5));
    try std.testing.expectEqual(100, bar.filled(2));
}

/// A slider: a knob that slides `travel` to the right of `from`, over a track of marks from there
/// until `end`.
pub const Slider = struct {
    look: *const Skin.Slider,
    /// Where the knob's corner stands at the slider's start.
    from: [2]i32,
    travel: i32,
    /// Where the track's marks end.
    end: i32,

    /// A slider of the skin's own travel, its marks as far as the knob goes.
    pub fn of(look: *const Skin.Slider, from: [2]i32) Slider {
        return .{ .look = look, .from = from, .travel = look.travel, .end = from[0] + look.travel + look.knob_size[0] };
    }

    /// The knob `along` its travel from the start, where the pointer finds it.
    pub fn knob(slider: Slider, along: i32) Area {
        return .{ .x = slider.from[0] + along, .y = slider.from[1], .width = slider.look.knob_size[0], .height = slider.look.knob_size[1] };
    }

    /// How far along its travel the knob held stands, for the pointer at `x`.
    pub fn held(slider: Slider, x: i32) i32 {
        return std.math.clamp(x - slider.look.grip - slider.from[0], 0, slider.travel);
    }

    /// Where the pointer finds it: the knob's whole travel.
    pub fn reach(slider: Slider) Area {
        return .{ .x = slider.from[0], .y = slider.from[1], .width = slider.travel + slider.look.knob_size[0], .height = slider.look.knob_size[1] };
    }

    /// Where its value is written, past the knob at the end of its travel, on the row whose
    /// label stands at `y`.
    pub fn valueAt(slider: Slider, y: i32) [2]i32 {
        return .{ slider.from[0] + slider.travel + slider.look.knob_size[0] + slider.look.value_gap, y };
    }

    pub fn paintTrack(slider: Slider, surface: Surface) draw.Error!void {
        var x = slider.from[0];
        while (x < slider.end) : (x += slider.look.track_step) try surface.shape(slider.look.track, .{ x, slider.from[1] + slider.look.track_drop });
    }

    pub fn paintKnob(slider: Slider, surface: Surface, along: i32) draw.Error!void {
        const at = slider.knob(along);
        try surface.shape(slider.look.knob, .{ at.x, at.y });
    }
};

/// What a row shows: its label, and its control, dimmed where it can't be changed.
pub const Shown = struct {
    label: []const u8,
    control: Control,
    usable: bool = true,
};

pub const Control = union(enum) {
    /// A check box, ticked or not.
    check: bool,
    /// A choice the arrows step through, by its value's words.
    choice: []const u8,
    /// A slider, its knob `along` its travel, and its value's words.
    slider: struct { along: i32, words: []const u8 },
    /// A line of text in a box, and while it is typed, whether its cursor shows; null while it
    /// isn't.
    text: struct { words: []const u8, cursor: ?bool = null },
    /// No control. The label is a heading over the rows after it, and the pointer passes over it.
    heading,
};

/// A row placed on the screen: its left, and the top of its label's text.
pub const Line = struct {
    skin: *const Skin,
    left: i32,
    y: i32,

    /// The row whose arrows' box stands at `at`, for arrows that stand alone, such as a pager's.
    pub fn withArrowsAt(skin: *const Skin, at: [2]i32) Line {
        return .endingAt(skin, at[0] - skin.arrows.from, at[1] + skin.arrows.raise);
    }

    /// The row whose label ends at `edge`.
    pub fn endingAt(skin: *const Skin, edge_at: i32, y: i32) Line {
        return .{ .skin = skin, .left = edge_at - skin.row.edge, .y = y };
    }

    /// Where its label ends, which its control and value stand right of.
    pub fn edge(line: Line) i32 {
        return line.left + line.skin.row.edge;
    }

    /// Where its label is written from, to the left, and its value, to the right.
    pub fn labelAt(line: Line) [2]i32 {
        return .{ line.edge(), line.y };
    }

    pub fn valueAt(line: Line) [2]i32 {
        return .{ line.edge() + line.skin.row.value_from, line.y };
    }

    /// Its arrows: the halves of one box, which step its choice back and on.
    pub fn arrows(line: Line) Pair {
        const look = line.skin.arrows;
        return .{ .at = .{ line.edge() + look.from, line.y - look.raise }, .apart = .{ look.on_from - look.from, 0 }, .size = look.size };
    }

    /// Where the pointer finds its arrow `step`.
    pub fn arrow(line: Line, step: Step) Area {
        return line.arrows().area(@backingInt(step));
    }

    /// The arrow at `at`.
    pub fn arrowAt(line: Line, at: [2]i32) ?Step {
        return @fromBackingInt(@intCast(line.arrows().itemAt(at) orelse return null));
    }

    /// Where its check box stands, and where the pointer finds it.
    pub fn box(line: Line) Area {
        const check = line.skin.check;
        return .{ .x = line.edge() + check.from, .y = line.y + check.drop, .width = check.size, .height = check.size };
    }

    /// Its slider, right of its edge.
    pub fn slider(line: Line) Slider {
        return .of(&line.skin.slider, .{ line.edge() + line.skin.slider.from, line.y - line.skin.slider.raise });
    }

    /// The box a text's row writes its line in, which the pointer finds it by.
    pub fn textBox(line: Line) Area {
        const text_box = line.skin.text_box;
        return .{ .x = line.edge() + line.skin.arrows.from, .y = line.y + text_box.drop, .width = text_box.size[0], .height = text_box.size[1] };
    }

    /// Where the row ends, across.
    pub fn right(line: Line) i32 {
        return line.left + line.skin.row.width;
    }

    /// The check box beside the row.
    pub fn beside(line: Line) Check {
        return .{ .skin = line.skin, .at = .{ line.left, line.y }, .label_gap = line.skin.check.label_gap };
    }

    /// The check box beside the row, as `box` has it where it isn't the skin's.
    pub fn besideAs(line: Line, given: ?page.Row.Box) Check {
        var check = line.beside();
        if (given) |own| {
            check.label_gap = own.label_gap;
            check.reach = own.reach;
        }
        return check;
    }

    /// The arrows' box alone.
    pub fn paintArrows(line: Line, surface: Surface) draw.Error!void {
        try surface.shape(line.skin.arrows.box, line.arrows().at);
        if (line.skin.arrows.on) |second| try surface.shape(second, line.arrows().corner(1));
    }

    /// The row whole: its label, and its check box, its arrows and value, its slider and value,
    /// or its text in its box; or a heading's label alone.
    pub fn paint(line: Line, given: Surface, shown: Shown) draw.Error!void {
        const skin = line.skin;
        const surface = given.dimmedUnless(shown.usable);
        if (shown.control != .heading) try surface.text(.small, line.labelAt(), shown.label, .plain, .right);
        switch (shown.control) {
            .check => |ticked| try paintCheck(surface, skin, line.box(), ticked),
            .choice => |words| {
                try line.paintArrows(surface);
                try surface.text(.small, line.valueAt(), words, .plain, .left);
            },
            .slider => |slid| {
                const placed = line.slider();
                try placed.paintTrack(surface);
                try placed.paintKnob(surface, slid.along);
                try surface.text(.small, placed.valueAt(line.y), slid.words, .plain, .left);
            },
            .text => |typed| {
                surface.box(line.textBox());
                const at: [2]i32 = .{ line.edge() + skin.arrows.from + skin.text_box.inset, line.y };
                const colour: draw.Colour = if (typed.cursor == null) .plain else .bright;
                try surface.text(.small, at, typed.words, colour, .left);
                if (typed.cursor == true) try surface.text(.small, .{ at[0] + surface.textWidth(.small, typed.words), at[1] }, &skin.text_box.cursor, .bright, .left);
            },
            .heading => try surface.text(.small, .{ line.left + skin.row.heading_inset, line.y }, shown.label, .bright, .left),
        }
    }

    /// Its arrow `step` lit, as under the pointer.
    pub fn paintLit(line: Line, surface: Surface, step: Step) draw.Error!void {
        const lit = switch (step) {
            .back => line.skin.arrows.lit_back,
            .on => line.skin.arrows.lit_on,
        };
        try surface.shape(lit, line.arrows().corner(@backingInt(step)));
    }
};

/// A check box of the skin at `at`, ticked or not.
pub fn paintCheck(surface: Surface, skin: *const Skin, at: Area, ticked: bool) draw.Error!void {
    try surface.insetShapes(skin.check.box, if (ticked) skin.check.tick else null, .{ at.x, at.y }, skin.check.inset);
}

comptime {
    // A step's place in a row's arrows is its tag's number.
    std.debug.assert(@backingInt(Step.back) == 0 and @backingInt(Step.on) == 1);
}

/// A skin for tests, with the measures of no game.
pub const test_skin: Skin = .{
    .row = .{ .width = 400, .edge = 200, .height = 20, .gap = 4, .value_from = 60, .heading_inset = 10, .section_gap = 8 },
    .check = .{ .box = 1, .tick = 2, .inset = 3, .size = 16, .from = 30, .drop = 2, .label_gap = 20 },
    .arrows = .{ .box = 3, .lit_back = 4, .lit_on = 5, .from = 20, .on_from = 36, .raise = 1, .size = .{ 12, 20 } },
    .slider = .{ .from = 30, .raise = 1, .knob = 6, .track = 7, .knob_size = .{ 14, 20 }, .track_drop = 8, .track_step = 40, .grip = 4, .travel = 100, .value_gap = 8 },
    .text_box = .{ .size = .{ 150, 18 }, .drop = -1, .inset = 4, .cursor = "_".*, .blink_ticks = 10 },
    .list = .{ .line = 2, .inside = 4, .up = .{ .off = 8, .lit = 10 }, .down = .{ .off = 9, .lit = 11 }, .arrows_apart = 20, .arrows_size = .{ 28, 16 }, .arrows_reach = 4, .arrows_gap = 5, .arrows_room = 32, .scroll_ticks = 5 },
    .note = .{ .gap = 10, .line_height = 15, .lines = 2 },
    .bindings = .{ .pitch = 15, .inset = .{ 5, 3 }, .hit_height = 10, .reach = 4, .divider_drop = 6, .divider_lines = 2, .divider_short = 2 },
};

test Line {
    const line: Line = .{ .skin = &test_skin, .left = 50, .y = 100 };
    try std.testing.expectEqual(250, line.edge());
    // The arrows' halves, the check box, the slider and the text box stand right of the edge.
    try std.testing.expectEqual(Area{ .x = 270, .y = 99, .width = 12, .height = 20 }, line.arrow(.back));
    try std.testing.expectEqual(Step.on, line.arrowAt(.{ 290, 105 }).?);
    try std.testing.expectEqual(null, line.arrowAt(.{ 260, 105 }));
    try std.testing.expectEqual(Area{ .x = 280, .y = 102, .width = 16, .height = 16 }, line.box());
    try std.testing.expectEqual(Area{ .x = 280, .y = 99, .width = 114, .height = 20 }, line.slider().reach());
    try std.testing.expectEqual([2]i32{ 402, 100 }, line.slider().valueAt(line.y));
    try std.testing.expectEqual(Area{ .x = 270, .y = 99, .width = 150, .height = 18 }, line.textBox());
    // The knob held follows the pointer, as far as its travel.
    try std.testing.expectEqual(0, line.slider().held(200));
    try std.testing.expectEqual(46, line.slider().held(330));
    try std.testing.expectEqual(100, line.slider().held(900));
}

test ListArrows {
    const arrows = listArrows(&test_skin, .{ 500, 100 });
    try std.testing.expectEqual(Arrow.up, arrows.itemAt(arrows.area(.up).middle()).?);
    try std.testing.expectEqual(Arrow.down, arrows.itemAt(.{ 500, 125 }).?);
    try std.testing.expectEqual(null, arrows.itemAt(.{ 500, 140 }));
}
