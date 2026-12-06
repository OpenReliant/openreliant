//! How a menu screen is laid out in a window: a template of panels, each taking a share of the
//! panel it lies in, solved for the window so that every panel keeps its proportion at any size.
//!
//! A template is laid out in design units, such as those of StarLancer's front end, and is
//! drawn as large as fits the window (`screen.fit`). A panel is drawn in one of two ways:
//!
//! - **Full:** at the template's own size, as titles, tabs and buttons are.
//! - **Share:** its place on the background stays, but what it holds is drawn at a share of the
//!   template's size (`Density.share`). On a large window the share is below 1, so the panel has
//!   more units of room and holds more rows and longer lines.
//!
//! `solve` gives each panel's area in the units it is drawn in. For a share panel those are the
//! units of a screen drawn at the share about the design's middle (`mapped`), which is the screen
//! its contents are drawn on.

const std = @import("std");
const assert = std.debug.assert;

const screen = @import("screen.zig");

/// The most panels a template has.
pub const most_panels = 32;

/// A length, in the template's design units or in the units a panel is drawn in.
pub const Length = union(enum) {
    /// Design units.
    units: i32,
    /// Units at the size the panel is drawn: design units for a full panel, and smaller by the
    /// share for a share panel, so that what is drawn in them keeps its size.
    drawn: i32,

    pub const none: Length = .{ .units = 0 };

    /// The length in design units, for a panel drawn at `share`.
    fn design(length: Length, share: f64) f64 {
        return switch (length) {
            .units => |units| @floatFromInt(units),
            .drawn => |drawn| @as(f64, @floatFromInt(drawn)) * share,
        };
    }
};

/// How much of the panel it lies in a panel takes, along that panel's split.
pub const Size = union(enum) {
    /// A fixed number of design units.
    units: i32,
    /// A fixed number of the units the panel is drawn in (`Length.drawn`).
    drawn: i32,
    /// A share of the room the fixed and fitted panels leave, by weight.
    weight: f32,
    /// As large as its contents, which `solve` is told (`Content`).
    fit,
};

/// The room a panel keeps free inside each of its edges.
pub const Edges = struct {
    left: Length = .none,
    top: Length = .none,
    right: Length = .none,
    bottom: Length = .none,
};

/// How a panel arranges the panels that lie in it: one under the other, side by side, or not at
/// all, where it holds none.
pub const Split = enum { rows, columns, none };

/// What a panel is drawn at: the template's own size, or the density's share of it.
pub const Drawn = enum { full, share };

pub const Panel = struct {
    name: []const u8,
    /// The panel it lies in, which stands before it in the template. Empty for a panel that lies
    /// on the screen itself.
    parent: []const u8 = "",
    split: Split = .none,
    size: Size,
    /// The least a weighted panel is given, in design units.
    least: i32 = 0,
    margin: Edges = .{},
    /// The room between the panels that lie in it.
    gap: Length = .none,
    drawn: Drawn = .full,
};

/// How large a share panel's contents are drawn in a window. The contents grow with the window's
/// height, but only between `least` and `most` of their size at `reference_height`, so that a
/// large window shows more rather than larger. They are never drawn larger than the template
/// itself, or smaller than `smallest_share` of it.
pub const Density = struct {
    /// The window's height, in pixels, at which the contents are drawn `text_scale` pixels a unit.
    reference_height: f32,
    least: f32,
    most: f32,
    text_scale: f32,
    smallest_share: f32,

    /// The share of the template's size the contents are drawn at, where the template is drawn
    /// `scale` pixels a unit and is `design_height` units high.
    pub fn share(density: Density, design_height: u32, scale: f32) f32 {
        const pixels = @max(0.01, scale);
        const grown = std.math.clamp(pixels * @as(f32, @floatFromInt(design_height)) / density.reference_height, density.least, density.most);
        return std.math.clamp(grown * density.text_scale / pixels, density.smallest_share, 1);
    }
};

/// Whether a template keeps its design's shape in the window, or widens it to the window's.
pub const Shape = enum { fixed, fill };

/// The size of the contents of a panel whose size is `fit`, along the split of the panel it lies
/// in, in the units it is drawn in.
pub const Content = struct {
    panel: []const u8,
    size: i32,
};

pub const Template = struct {
    name: []const u8,
    /// The design size its panels' units are in.
    size: [2]u32,
    shape: Shape = .fixed,
    density: Density,
    /// Its panels, each after the panel it lies in.
    panels: []const Panel,

    /// What is wrong with the template, if anything.
    pub fn problem(template: Template) ?[]const u8 {
        if (template.panels.len > most_panels) return "a template has too many panels";
        if (template.size[0] == 0 or template.size[1] == 0) return "a template needs a size";
        for (template.panels, 0..) |panel, at| {
            if (panel.name.len == 0) return "a panel needs a name";
            if (findIn(template.panels[0..at], panel.name) != null) return "two panels have the same name";
            if (panel.parent.len != 0) {
                const parent = findIn(template.panels[0..at], panel.parent) orelse return "a panel lies in a panel that doesn't stand before it";
                if (template.panels[parent].split == .none) return "a panel lies in a panel that isn't split";
            }
            switch (panel.size) {
                .weight => |weight| if (!(weight > 0) or !std.math.isFinite(weight)) return "a panel's weight must be above 0",
                .units, .drawn => |length| if (length < 0) return "a panel's size can't be below 0",
                .fit => {},
            }
        }
        return null;
    }

    /// Where the panel `name` stands among its panels; null for none.
    pub fn find(template: Template, name: []const u8) ?usize {
        return findIn(template.panels, name);
    }

    /// The design size in a window of `window`: its own, or for a template that fills the window,
    /// its own height with the width the window's shape gives it, or its own width with the height,
    /// whichever keeps all of its own design on the screen.
    pub fn designIn(template: Template, window: [2]u32) [2]u32 {
        if (template.shape == .fixed or window[0] == 0 or window[1] == 0) return template.size;
        const scale = screen.fit(window, template.size);
        var design = template.size;
        for (&design, window) |*units, pixels| units.* = @max(units.*, @as(u32, @intFromFloat(@round(@as(f32, @floatFromInt(pixels)) / scale))));
        return design;
    }

    /// The template solved for a window of `window`. `contents` gives the size of each panel that
    /// fits its contents; one it leaves out takes no room.
    pub fn solve(template: Template, window: [2]u32, contents: []const Content) Solved {
        const design = template.designIn(window);
        return template.solveAt(design, template.density.share(design[1], screen.fit(window, design)), contents);
    }

    /// The template solved for a design of `design` units, with its share panels drawn at `share`.
    pub fn solveAt(template: Template, design: [2]u32, share: f32, contents: []const Content) Solved {
        assert(template.problem() == null);
        var solved: Solved = .{ .share = share, .design = design, .count = template.panels.len };
        var slots: [most_panels]Slot = undefined;
        const whole: Slot = .{ .from = .{ 0, 0 }, .extent = .{ @floatFromInt(design[0]), @floatFromInt(design[1]) } };
        const solver: Solver = .{ .template = template, .share = share, .contents = contents };
        // The panels of the screen itself are split in rows.
        solver.place("", .rows, .none, whole, &slots);
        for (template.panels, 0..) |panel, at| {
            const inside = slots[at].within(panel.margin, solver.shareOf(panel));
            slots[at] = inside;
            solver.place(panel.name, panel.split, panel.gap, inside, &slots);
            solved.areas[at] = inside.area(design, solver.shareOf(panel));
        }
        return solved;
    }
};

/// A panel's area in the units it is drawn in: design units for a full panel, and for a share panel
/// the units of the screen its contents are drawn on (`mapped`).
pub const Area = struct {
    x: i32 = 0,
    y: i32 = 0,
    width: i32 = 0,
    height: i32 = 0,

    pub fn right(area: Area) i32 {
        return area.x + area.width;
    }

    pub fn bottom(area: Area) i32 {
        return area.y + area.height;
    }

    pub fn middle(area: Area) [2]i32 {
        return .{ area.x + @divTrunc(area.width, 2), area.y + @divTrunc(area.height, 2) };
    }

    /// The part the two areas share; an area of no width or height where they share none.
    pub fn intersect(first: Area, second: Area) Area {
        const x = @max(first.x, second.x);
        const y = @max(first.y, second.y);
        return .{ .x = x, .y = y, .width = @max(0, @min(first.right(), second.right()) - x), .height = @max(0, @min(first.bottom(), second.bottom()) - y) };
    }

    /// The ground of a row `height` tall from `y`, inside the frame the area is, whose line is
    /// `line` thick: as wide as the frame's inside, and cut where it would cover the line.
    pub fn rowWithin(frame: Area, line: i32, y: i32, height: i32) Area {
        const edges = 2 * line - 1;
        const inner: Area = .{ .x = frame.x + line, .y = frame.y + line, .width = frame.width - edges, .height = frame.height - edges };
        return inner.intersect(.{ .x = inner.x, .y = y, .width = inner.width, .height = height });
    }

    /// Whether the point `at` lies inside it, its edges left out: the pointer on the line round a
    /// button is not on the button.
    pub fn holds(area: Area, at: [2]i32) bool {
        return at[0] > area.x and at[0] < area.right() and at[1] > area.y and at[1] < area.bottom();
    }
};

/// The first of `areas` that holds the point `at` (`Area.holds`), where the areas overlap.
pub fn areaAt(areas: []const Area, at: [2]i32) ?usize {
    for (areas, 0..) |area, index| if (area.holds(at)) return index;
    return null;
}

/// The key of the first of `areas` that holds the point `at`.
pub fn keyAt(comptime Key: type, areas: *const std.EnumArray(Key, Area), at: [2]i32) ?Key {
    const index = areaAt(&areas.values, at) orelse return null;
    return std.EnumArray(Key, Area).Indexer.keyForIndex(index);
}

test keyAt {
    const Side = enum { left, right };
    const areas = std.EnumArray(Side, Area).init(.{ .left = .{ .width = 10, .height = 10 }, .right = .{ .x = 10, .width = 10, .height = 10 } });
    try std.testing.expectEqual(.left, keyAt(Side, &areas, .{ 5, 5 }));
    try std.testing.expectEqual(.right, keyAt(Side, &areas, .{ 15, 5 }));
    // The edge between the two belongs to neither.
    try std.testing.expectEqual(null, keyAt(Side, &areas, .{ 10, 5 }));
}

/// A template solved for a window.
pub const Solved = struct {
    /// The share its share panels are drawn at.
    share: f32,
    /// The design size it was solved for (`Template.designIn`).
    design: [2]u32,
    /// The panels' areas, in the template's order.
    areas: [most_panels]Area = @splat(.{}),
    count: usize,

    /// The point `at` of the design, on the screen a share panel's contents are drawn on.
    pub fn point(solved: Solved, at: [2]i32) [2]i32 {
        return pointAt(solved.design, at, solved.share);
    }

    /// `area` of the screen a share panel's contents are drawn on, in design units: `point`'s
    /// inverse, for what is found or drawn on the design, such as a tooltip.
    pub fn onDesign(solved: Solved, area: Area) Area {
        const from = pointAt(solved.design, .{ area.x, area.y }, 1 / solved.share);
        const to = pointAt(solved.design, .{ area.right(), area.bottom() }, 1 / solved.share);
        return .{ .x = from[0], .y = from[1], .width = to[0] - from[0], .height = to[1] - from[1] };
    }
};

/// The design coordinate `value` on a screen drawn at `share` about `centre`: as far from the
/// centre in pixels, so further in units where the share is below 1.
pub fn mapped(value: f64, centre: f64, share: f64) i32 {
    return @intFromFloat(centre + @round(tidy((value - centre) / share)));
}

/// The point `at` of a design of `design` units, on a screen drawn at `share` about its middle.
pub fn pointAt(design: [2]u32, at: [2]i32, share: f32) [2]i32 {
    var point: [2]i32 = undefined;
    for (&point, at, design) |*on, value, across| on.* = mapped(@floatFromInt(value), @floatFromInt(across / 2), share);
    return point;
}

/// `value` with the rounding of the solver's sums taken off, so that a length that comes out a
/// whole number of units is one.
fn tidy(value: f64) f64 {
    const places = 1e6;
    return @round(value * places) / places;
}

fn findIn(panels: []const Panel, name: []const u8) ?usize {
    for (panels, 0..) |panel, at| if (std.mem.eql(u8, panel.name, name)) return at;
    return null;
}

/// A panel's place in design units, before it is rounded to the units it is drawn in.
const Slot = struct {
    from: [2]f64,
    extent: [2]f64,

    /// The slot inside `margin`, for a panel drawn at `share`.
    fn within(slot: Slot, margin: Edges, share: f64) Slot {
        const left = margin.left.design(share);
        const top = margin.top.design(share);
        return .{
            .from = .{ slot.from[0] + left, slot.from[1] + top },
            .extent = .{
                @max(0, slot.extent[0] - left - margin.right.design(share)),
                @max(0, slot.extent[1] - top - margin.bottom.design(share)),
            },
        };
    }

    /// The slot's area in the units of a panel drawn at `share`: each edge mapped, so that panels
    /// that meet in the design meet there too.
    fn area(slot: Slot, design: [2]u32, share: f64) Area {
        var from: [2]i32 = undefined;
        var to: [2]i32 = undefined;
        for (&from, &to, slot.from, slot.extent, design) |*start, *end, at, extent, across| {
            const centre: f64 = @floatFromInt(across / 2);
            start.* = mapped(at, centre, share);
            end.* = mapped(at + extent, centre, share);
        }
        return .{ .x = from[0], .y = from[1], .width = to[0] - from[0], .height = to[1] - from[1] };
    }
};

const Solver = struct {
    template: Template,
    share: f64,
    contents: []const Content,

    /// The share `panel` is drawn at.
    fn shareOf(solver: Solver, panel: Panel) f64 {
        return switch (panel.drawn) {
            .full => 1,
            .share => solver.share,
        };
    }

    /// What `panel` takes along its parent's split before the weights share out the rest, in
    /// design units; null for a weighted panel.
    fn fixed(solver: Solver, panel: Panel) ?f64 {
        const share = solver.shareOf(panel);
        return switch (panel.size) {
            .weight => null,
            .units => |units| @floatFromInt(units),
            .drawn => |drawn| @as(f64, @floatFromInt(drawn)) * share,
            .fit => for (solver.contents) |content| {
                if (std.mem.eql(u8, content.panel, panel.name)) break @as(f64, @floatFromInt(content.size)) * share;
            } else 0,
        };
    }

    /// Gives the panels that lie in `parent` their slots, in `inside`, along `split`.
    fn place(solver: Solver, parent: []const u8, split: Split, gap: Length, inside: Slot, slots: *[most_panels]Slot) void {
        const axis: usize = switch (split) {
            .columns => 0,
            .rows => 1,
            .none => return,
        };
        const panels = solver.template.panels;
        // The share the gap is drawn at is the parent's own.
        const parent_share = if (findIn(panels, parent)) |at| solver.shareOf(panels[at]) else 1;
        const between = gap.design(parent_share);

        // The fixed and fitted panels take their sizes, and the weights share the rest. A weighted
        // panel that would get less than its least takes its least, and the others share again.
        var sizes: [most_panels]?f64 = @splat(null);
        var children: usize = 0;
        for (panels, 0..) |panel, at| {
            if (!std.mem.eql(u8, panel.parent, parent)) continue;
            children += 1;
            sizes[at] = solver.fixed(panel);
        }
        if (children == 0) return;
        const room = @max(0, inside.extent[axis] - between * @as(f64, @floatFromInt(children - 1)));
        while (true) {
            var taken: f64 = 0;
            var weights: f64 = 0;
            for (panels, 0..) |panel, at| {
                if (!std.mem.eql(u8, panel.parent, parent)) continue;
                if (sizes[at]) |size| taken += size else weights += panel.size.weight;
            }
            const left = @max(0, room - taken);
            const short = for (panels, 0..) |panel, at| {
                if (!std.mem.eql(u8, panel.parent, parent) or sizes[at] != null) continue;
                const least: f64 = @floatFromInt(panel.least);
                if (left * @as(f64, panel.size.weight) / weights < least) break at;
            } else {
                for (panels, 0..) |panel, at| {
                    if (!std.mem.eql(u8, panel.parent, parent) or sizes[at] != null) continue;
                    sizes[at] = left * @as(f64, panel.size.weight) / weights;
                }
                break;
            };
            sizes[short] = @floatFromInt(panels[short].least);
        }

        var along = inside.from[axis];
        for (panels, 0..) |panel, at| {
            if (!std.mem.eql(u8, panel.parent, parent)) continue;
            var slot = inside;
            slot.from[axis] = along;
            slot.extent[axis] = sizes[at].?;
            slots[at] = slot;
            along += sizes[at].? + between;
        }
    }
};

const test_density: Density = .{ .reference_height = 760, .least = 1.25 / 1.28, .most = 1.22, .text_scale = 1.28, .smallest_share = 0.5 };

const test_template: Template = .{
    .name = "test",
    .size = .{ 640, 480 },
    .density = test_density,
    .panels = &.{
        .{ .name = "head", .size = .{ .units = 136 } },
        .{ .name = "body", .size = .{ .units = 250 }, .split = .columns, .margin = .{ .left = .{ .units = 45 }, .right = .{ .units = 44 } }, .gap = .{ .units = 32 } },
        .{ .name = "list", .parent = "body", .size = .{ .weight = 324 }, .drawn = .share },
        .{ .name = "details", .parent = "body", .size = .{ .weight = 195 }, .drawn = .share },
        .{ .name = "note", .size = .fit, .drawn = .share },
        .{ .name = "foot", .size = .{ .weight = 1 } },
    },
};

test "a template solved at full size" {
    try std.testing.expectEqual(null, test_template.problem());
    const solved = test_template.solve(.{ 800, 600 }, &.{.{ .panel = "note", .size = 15 }});
    try std.testing.expectEqual(1, solved.share);
    try std.testing.expectEqual(Area{ .x = 0, .y = 0, .width = 640, .height = 136 }, solved.areas[test_template.find("head").?]);
    // The weighted columns share what the margins and the gap leave.
    try std.testing.expectEqual(Area{ .x = 45, .y = 136, .width = 324, .height = 250 }, solved.areas[test_template.find("list").?]);
    try std.testing.expectEqual(Area{ .x = 401, .y = 136, .width = 195, .height = 250 }, solved.areas[test_template.find("details").?]);
    // The fitted panel takes its contents' size, and the weighted one the rest.
    try std.testing.expectEqual(Area{ .x = 0, .y = 386, .width = 640, .height = 15 }, solved.areas[test_template.find("note").?]);
    try std.testing.expectEqual(Area{ .x = 0, .y = 401, .width = 640, .height = 79 }, solved.areas[test_template.find("foot").?]);
}

test "a share panel has more units of room on a large window" {
    const solved = test_template.solve(.{ 3840, 2160 }, &.{});
    try std.testing.expectEqual(0.5, solved.share);
    // The full panels keep their units.
    try std.testing.expectEqual(Area{ .x = 0, .y = 0, .width = 640, .height = 136 }, solved.areas[test_template.find("head").?]);
    // The list keeps its place on the background, which is twice as many of its own units.
    const list = solved.areas[test_template.find("list").?];
    try std.testing.expectEqual(Area{ .x = -230, .y = 32, .width = 648, .height = 500 }, list);
    try std.testing.expectEqual([2]i32{ list.x, list.y }, solved.point(.{ 45, 136 }));
    try std.testing.expectEqual(Area{ .x = 45, .y = 136, .width = 324, .height = 250 }, solved.onDesign(list));
    // A fitted panel with no contents takes no room.
    try std.testing.expectEqual(0, solved.areas[test_template.find("note").?].height);
}

test "lengths in drawn units keep their size at any share" {
    const template: Template = .{
        .name = "test",
        .size = .{ 640, 480 },
        .density = test_density,
        .panels = &.{
            .{ .name = "above", .size = .{ .units = 391 } },
            .{ .name = "field", .size = .{ .drawn = 23 }, .margin = .{ .left = .{ .drawn = 14 } }, .drawn = .share },
            .{ .name = "below", .size = .{ .weight = 1 } },
        },
    };
    for ([_]f32{ 1, 0.85, 0.69, 0.5 }) |share| {
        const solved = template.solveAt(template.size, share, &.{});
        const field = solved.areas[template.find("field").?];
        try std.testing.expectEqual(23, field.height);
        try std.testing.expectEqual(solved.point(.{ 0, 391 })[1], field.y);
        try std.testing.expectEqual(solved.point(.{ 0, 0 })[0] + 14, field.x);
    }
}

test "a weighted panel keeps its least" {
    const template: Template = .{
        .name = "test",
        .size = .{ 400, 100 },
        .density = test_density,
        .panels = &.{
            .{ .name = "row", .size = .{ .weight = 1 }, .split = .columns },
            .{ .name = "wide", .parent = "row", .size = .{ .weight = 3 } },
            .{ .name = "narrow", .parent = "row", .size = .{ .weight = 1 }, .least = 150 },
        },
    };
    const solved = template.solveAt(template.size, 1, &.{});
    try std.testing.expectEqual(250, solved.areas[template.find("wide").?].width);
    try std.testing.expectEqual(Area{ .x = 250, .y = 0, .width = 150, .height = 100 }, solved.areas[template.find("narrow").?]);
}

test "a template that fills the window widens its design" {
    var template = test_template;
    try std.testing.expectEqual([2]u32{ 640, 480 }, template.designIn(.{ 1920, 1080 }));
    template.shape = .fill;
    try std.testing.expectEqual([2]u32{ 853, 480 }, template.designIn(.{ 1920, 1080 }));
    try std.testing.expectEqual([2]u32{ 640, 480 }, template.designIn(.{ 800, 600 }));
    // A taller window gives it height in place of width.
    try std.testing.expectEqual([2]u32{ 640, 1280 }, template.designIn(.{ 480, 960 }));
    // The weighted columns take the extra width.
    const solved = template.solve(.{ 1920, 1080 }, &.{});
    const head = solved.areas[template.find("head").?];
    try std.testing.expectEqual(853, head.width);
}

test "Density.share" {
    // In the window the density is set for, the contents are drawn as large as the design.
    try std.testing.expectEqual(1, test_density.share(480, 1.25));
    // On a large window they are drawn at a smaller share, down to the smallest.
    try std.testing.expectApproxEqAbs(0.694, test_density.share(480, 2.25), 1e-3);
    try std.testing.expectEqual(0.5, test_density.share(480, 4.5));
}

test "Template.problem" {
    var template = test_template;
    template.panels = &.{ .{ .name = "a", .size = .fit }, .{ .name = "a", .size = .fit } };
    try std.testing.expectEqualStrings("two panels have the same name", template.problem().?);
    template.panels = &.{ .{ .name = "child", .parent = "later", .size = .fit }, .{ .name = "later", .size = .fit, .split = .rows } };
    try std.testing.expectEqualStrings("a panel lies in a panel that doesn't stand before it", template.problem().?);
    template.panels = &.{ .{ .name = "leaf", .size = .fit }, .{ .name = "child", .parent = "leaf", .size = .fit } };
    try std.testing.expectEqualStrings("a panel lies in a panel that isn't split", template.problem().?);
}

test "Area.rowWithin" {
    // A row's ground meets both inner sides, and stops at the frame's line above and below.
    const frame: Area = .{ .x = 45, .y = 126, .width = 530, .height = 36 };
    try std.testing.expectEqual(Area{ .x = 47, .y = 128, .width = 527, .height = 16 }, frame.rowWithin(2, 126, 18));
    try std.testing.expectEqual(Area{ .x = 47, .y = 144, .width = 527, .height = 17 }, frame.rowWithin(2, 144, 18));
}
