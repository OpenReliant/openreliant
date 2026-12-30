//! A list that shows a few of its rows at a time, and scrolls.

const std = @import("std");

pub const Arrow = enum { up, down };

/// The rows a notch of the mouse's wheel scrolls a list (`Scrolled.wheel`), as the system scrolls
/// text by default.
pub const notch_rows = 3;

/// A list of `count` rows that shows `shown` of them from `first` on, counted in `Int`.
pub fn Scrolled(comptime Int: type) type {
    return struct {
        first: Int = 0,
        count: Int = 0,
        shown: Int,

        const List = @This();

        /// Scroll just far enough to keep the selected row visible.
        pub fn reveal(list: *List, at: Int) void {
            if (list.shown == 0 or at >= list.count) return;
            if (at < list.first) list.first = at else if (at >= list.end()) list.first = at - (list.shown - 1);
        }

        /// The list a row on, or back, where it holds more than it shows and the last, or the
        /// first, is not shown.
        pub fn scroll(list: *List, way: Arrow) void {
            if (list.count <= list.shown) return;
            switch (way) {
                .down => if (list.first + list.shown < list.count) {
                    list.first += 1;
                },
                .up => list.first -|= 1,
            }
        }

        /// Where the rows shown end: at the list's end, or past the last shown.
        pub fn end(list: List) Int {
            return @min(list.count, list.first + list.shown);
        }

        /// The list scrolled by the wheel's `notches`, `notch_rows` rows each, up for a notch up,
        /// as far as it scrolls.
        pub fn wheel(list: *List, notches: i32) void {
            const way: Arrow = if (notches > 0) .up else .down;
            for (0..@abs(notches) * notch_rows) |_| list.scroll(way);
        }
    };
}

/// A list that scrolls while one of its arrows, or a key, is held: at once, then a row every
/// `wait` ticks.
pub const Held = struct {
    rows: Scrolled(u8),
    /// The tick a held arrow next scrolls the list after.
    scroll_at: u32 = 0,
    /// The ticks a held arrow waits before the list scrolls another row.
    wait: u32,

    /// `count` rows, `shown` at a time, from the first, an arrow scrolling them after `ticks`.
    pub fn of(count: u8, shown: u8, ticks: u32, wait: u32) Held {
        return .{ .rows = .{ .count = count, .shown = shown }, .scroll_at = ticks, .wait = wait };
    }

    /// The list scrolled `way` a row, as an arrow held scrolls it.
    pub fn scrollHeld(list: *Held, way: Arrow, ticks: u32) void {
        if (ticks <= list.scroll_at) return;
        list.rows.scroll(way);
        list.scroll_at = ticks + list.wait;
    }

    /// The wheel's `notches` scroll the list, and a key `held` scrolls it as its arrows do.
    pub fn scrollBy(list: *Held, notches: i32, held: ?Arrow, ticks: u32) void {
        list.rows.wheel(notches);
        if (held) |way| list.scrollHeld(way, ticks);
    }

    /// The list showing `shown` rows, and no further on than its last rows.
    pub fn showing(list: Held, shown: u8) Held {
        var fitted = list;
        fitted.rows.shown = shown;
        fitted.rows.first = @min(list.rows.first, list.rows.count -| shown);
        return fitted;
    }

    /// Whether it has rows to scroll to.
    pub fn scrolls(list: Held) bool {
        return list.rows.count > list.rows.shown;
    }

    /// Where `row` stands among the rows shown, from the first, where it is shown.
    pub fn place(list: Held, row: usize) ?usize {
        if (row < list.rows.first or row >= list.rows.end()) return null;
        return row - list.rows.first;
    }
};

test Scrolled {
    var list: Scrolled(u8) = .{ .count = 10, .shown = 4 };
    list.scroll(.up);
    try std.testing.expectEqual(0, list.first);
    list.scroll(.down);
    try std.testing.expectEqual(1, list.first);
    try std.testing.expectEqual(5, list.end());
    // The wheel scrolls three rows a notch, as far as the list goes.
    list.wheel(-1);
    try std.testing.expectEqual(4, list.first);
    list.wheel(-5);
    try std.testing.expectEqual(6, list.first);
    list.wheel(9);
    try std.testing.expectEqual(0, list.first);
    // A list that shows all it holds stays.
    var short: Scrolled(u8) = .{ .count = 3, .shown = 4 };
    short.scroll(.down);
    try std.testing.expectEqual(0, short.first);
}

test Held {
    // Four rows showing two, scrolled one down: a row not shown is nowhere.
    var list: Held = .of(4, 2, 0, 5);
    list.scrollHeld(.down, 1);
    try std.testing.expectEqual(null, list.place(0));
    try std.testing.expectEqual(1, list.place(2).?);
    // Held, the arrow scrolls again only after the wait.
    list.scrollHeld(.down, 2);
    try std.testing.expectEqual(1, list.rows.first);
    list.scrollHeld(.down, 7);
    try std.testing.expectEqual(2, list.rows.first);
    // Showing more rows, it goes back as far as its last rows fill it.
    try std.testing.expectEqual(1, list.showing(3).rows.first);
    try std.testing.expect(!list.showing(4).scrolls());
    list.scrollBy(1, .down, 20);
    try std.testing.expectEqual(1, list.rows.first);
}
