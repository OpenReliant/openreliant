//! The multiplayer browser fits the 4:3 backdrop. On larger windows its text and controls grow more
//! slowly than the window (`menus.density`), so its panels hold more, leaving room for more server
//! rows. The panels are the browser's template's (`menus.browser`).
const ui = @import("../canvas.zig");
const templates = @import("../../../ui.zig").layout;
const menus = @import("../menus.zig");

pub const Layout = @This();
pub const inset = 7;
pub const footer_inset = 12;
// Shapes 0x17 and 0x18 start one sprite pixel to the left of their anchor.
pub const button_left_overhang = 1;
// The button's last painted row is 13 layout units below the hit target's top.
pub const button_last_row = 13;
pub const row_height = 21;
pub const text_scale = menus.density.text_scale;
pub const label_offset = 25;
pub const Control = enum { internet, lan, refresh, host, selected, connect, back };
pub const Point = [2]i32;

/// The browser's panels solved for the window (`menus.browser`), which the points of the backdrop
/// are mapped by.
solved: templates.Solved,
share: f32,
list: ui.Rect,
details: ui.Rect,
field: ui.Rect,

pub fn init(window: [2]u32) Layout {
    const solved = menus.browser.solve(window, &.{});
    return .{
        .solved = solved,
        .share = solved.share,
        .list = rectOf(solved.areas[menus.panel(menus.browser, "list")]),
        .details = rectOf(solved.areas[menus.panel(menus.browser, "details")]),
        .field = rectOf(solved.areas[menus.panel(menus.browser, "field")]),
    };
}

fn rectOf(area: templates.Area) ui.Rect {
    return .{ .x = @intCast(area.x), .y = @intCast(area.y), .width = @intCast(area.width), .height = @intCast(area.height) };
}

/// The point `from` of the backdrop, on the screen the browser's text and controls are drawn on.
pub fn point(browser: Layout, from: Point) Point {
    return browser.solved.point(from);
}

/// Convert a browser hit box to the backdrop's normal coordinates for stock tooltips.
pub fn backdropRect(browser: Layout, rect: ui.Rect) ui.Rect {
    return rectOf(browser.solved.onDesign(.{ .x = rect.x, .y = rect.y, .width = rect.width, .height = rect.height }));
}

pub fn title(layout: Layout) Point {
    return layout.point(.{ 48, 101 });
}

pub fn control(layout: Layout, which: Control) ui.Rect {
    const list = layout.list;
    const details = layout.details;
    const source_y: i16 = @intCast(layout.point(.{ 0, 139 })[1]);
    const width: i16 = switch (which) {
        .internet, .selected, .host, .back => 108,
        .refresh, .connect => 96,
        .lan => 146,
    };
    const x: i16, const y: i16 = switch (which) {
        .internet => .{ list.x, source_y },
        .lan => .{ list.x + 108, source_y },
        .refresh => .{ list.x + list.width - width, source_y },
        .host => .{ details.x + details.width - width, source_y },
        .selected => .{ details.x + footer_inset + button_left_overhang, details.y + details.height - footer_inset - button_last_row },
        .connect => .{ details.x + inset, layout.field.y + 1 },
        .back => .{ list.x, @intCast(layout.point(.{ 0, 437 })[1]) },
    };
    return .{ .x = x, .y = y, .width = width, .height = 20 };
}

pub fn rows(layout: Layout) usize {
    return @intCast(@divTrunc(layout.list.height - row_height - inset, row_height));
}

pub fn rowTop(layout: Layout, offset: usize) i16 {
    return layout.list.y + row_height + @as(i16, @intCast(offset)) * row_height;
}
