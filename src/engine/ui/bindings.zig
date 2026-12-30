//! A list of bindings: each row a name and what it is bound to, such as an action and its key. The
//! names stand in one framed panel and what they are bound to in the panel beside it, and the list
//! shows as many rows as the panels have room for. A row waits for something to bind while the
//! game says so. What a row holds comes from the game (`Source`), and its measures from the skin
//! (`Skin.Bindings`).

const std = @import("std");

const draw = @import("draw.zig");
const Surface = draw.Surface;
const Area = @import("layout.zig").Area;
const list_module = @import("list.zig");
const Arrow = list_module.Arrow;
const Skin = @import("skin.zig").Skin;
const widgets = @import("widgets.zig");

/// The room for a row's name, and for what it is bound to.
pub const name_room = 128;
pub const bound_room = 96;

/// One row of the list.
pub const Row = union(enum) {
    /// A line across both panels, between two groups of rows.
    divider,
    entry: Entry,

    pub const Entry = struct {
        name: []const u8,
        /// What it is bound to, or the words that stand for nothing.
        bound: []const u8,
        state: State = .bound,
        focused: bool = false,
    };

    /// A row waiting for something to bind is bright, and one bound to nothing has a warning
    /// where its binding would stand.
    pub const State = enum { bound, unbound, waiting };
};

/// Where the rows come from.
pub const Source = struct {
    context: *const anyopaque,
    /// The row `at`, its words written in the buffers where they are made up.
    row: *const fn (context: *const anyopaque, at: usize, name: *[name_room]u8, bound: *[bound_room]u8) Row,
};

/// What the pointer finds: an arrow that scrolls the list, or a row, counted from the first shown.
pub const Item = union(enum) {
    arrow: Arrow,
    row: u8,
};

/// The list as it lies in its two panels.
pub const Layout = struct {
    skin: *const Skin,
    names: Area,
    bound: Area,

    /// The rows the panels have room for, one at least.
    pub fn shown(layout: Layout) u8 {
        const look = layout.skin.bindings;
        return @intCast(std.math.clamp(@divTrunc(layout.names.height - look.inset[1], look.pitch), 1, std.math.maxInt(u8)));
    }

    /// Where the text of the row shown `row`th starts, in the names' panel.
    pub fn rowAt(layout: Layout, row: usize) [2]i32 {
        const look = layout.skin.bindings;
        return .{ layout.names.x + look.inset[0], layout.names.y + look.inset[1] + @as(i32, @intCast(row)) * look.pitch };
    }

    /// Where the pointer finds the row shown `row`th: from its name to past the bindings' panel.
    pub fn rowArea(layout: Layout, row: usize) Area {
        const look = layout.skin.bindings;
        const at = layout.rowAt(row);
        return .{ .x = at[0], .y = at[1], .width = layout.bound.right() + look.reach - at[0], .height = look.hit_height };
    }

    /// The arrows that scroll the list, right of the names' panel at its top.
    pub fn arrows(layout: Layout) widgets.ListArrows {
        return widgets.listArrows(layout.skin, .{ layout.names.right() + layout.skin.list.arrows_gap, layout.names.y });
    }

    /// What the pointer finds at `at`, of a list that shows `rows` rows: the arrows, which stand
    /// over the first rows, then the rows.
    pub fn itemAt(layout: Layout, rows: usize, at: [2]i32) ?Item {
        if (layout.arrows().itemAt(at)) |arrow| return .{ .arrow = arrow };
        for (0..@min(rows, layout.shown())) |row| if (layout.rowArea(row).holds(at)) return .{ .row = @intCast(row) };
        return null;
    }

    /// The panels, the rows `list` shows, and the arrows, `lit` lit.
    pub fn paint(layout: Layout, surface: Surface, list: list_module.Held, source: Source, lit: ?Arrow) draw.Error!void {
        const look = layout.skin.bindings;
        surface.box(layout.names);
        surface.box(layout.bound);
        for (list.rows.first..list.rows.end(), 0..) |at, row| {
            const from = layout.rowAt(row);
            var name: [name_room]u8 = undefined;
            var bound: [bound_room]u8 = undefined;
            switch (source.row(source.context, at, &name, &bound)) {
                .divider => for ([_]Area{ layout.names, layout.bound }) |panel| {
                    for (0..look.divider_lines) |line| {
                        const y = from[1] + look.divider_drop + @as(i32, @intCast(line));
                        surface.line(.{ panel.x, y }, .{ panel.right() - look.divider_short, y });
                    }
                },
                .entry => |entry| {
                    if (entry.focused) surface.fill(layout.rowArea(row), .chosen);
                    const colour: draw.Colour = if (entry.focused or entry.state == .waiting) .bright else .plain;
                    try surface.text(.small, from, entry.name, colour, .left);
                    try surface.text(.small, .{ layout.bound.x + look.inset[0], from[1] }, entry.bound, if (entry.state == .unbound) .warning else colour, .left);
                },
            }
        }
        try layout.arrows().paint(surface, lit);
    }
};

const test_skin = @import("widgets.zig").test_skin;

test Layout {
    const layout: Layout = .{ .skin = &test_skin, .names = .{ .x = 40, .y = 100, .width = 300, .height = 184 }, .bound = .{ .x = 370, .y = 100, .width = 200, .height = 184 } };
    const look = test_skin.bindings;
    const rows = layout.shown();
    try std.testing.expectEqual(@divTrunc(184 - look.inset[1], look.pitch), rows);
    // The arrows stand over the first rows, and are found first.
    const up = layout.arrows().area(.up).middle();
    try std.testing.expectEqual(Item{ .arrow = .up }, layout.itemAt(rows, up).?);
    // A row is found from its name to past the bindings' panel, and only while the list has it.
    const second = layout.rowArea(1);
    try std.testing.expectEqual(Item{ .row = 1 }, layout.itemAt(rows, .{ second.x + 1, second.y + 1 }).?);
    try std.testing.expectEqual(Item{ .row = 1 }, layout.itemAt(rows, .{ layout.bound.right(), second.y + 1 }).?);
    try std.testing.expectEqual(null, layout.itemAt(1, .{ second.x + 1, second.y + 1 }));
    // Taller panels show more rows.
    var taller = layout;
    taller.names.height = 400;
    try std.testing.expect(taller.shown() > rows);
}
