//! OpenReliant's: StarLancer's menus as data, which the menus' layout (`ui.layout`) solves for a
//! window ([#1722](https://github.com/OpenReliant/openreliant/issues/1722)). The templates are laid
//! out on the front end's screen (`canvas.size`), which keeps its shape in any window, and their
//! panels stand where the screens' frames stand on it.
//!
//! **Improvement:** the original's screens are laid out in its code.

const std = @import("std");
const assert = std.debug.assert;

const ui = @import("../../ui.zig");
const Template = ui.layout.Template;
const canvas = @import("canvas.zig");

/// The smallest window OpenReliant supports. Every screen is laid out to be read and used in it.
pub const smallest_window: [2]u32 = .{ 800, 600 };

/// The sizes OpenReliant's own screens are laid out by, in the screen's units, so that they look
/// alike:
///
/// - Margins, gaps and insets are whole steps of `grid`.
/// - What a frame holds starts `inset` inside it, on every side.
/// - A control between two panels stands in the middle of the gap between them.
/// - Two things the pointer can press are `least_target` or more apart, which is 24 pixels or more
///   in the smallest window, the least that WCAG 2.2 asks between targets (success criterion
///   2.5.8).
pub const grid = 4;
pub const inset = 3 * grid;
pub const least_target = 20;

/// How large OpenReliant's own screens draw what their frames hold. In the smallest window the
/// contents are as large as the screen itself, and they are never drawn with fewer pixels than
/// there. In a window 760 pixels high or more they are drawn 1.28 pixels a unit, and grow with the
/// window's height up to 1.22 of that, so that a larger window shows more rows and longer lines.
pub const density: ui.layout.Density = .{
    .reference_height = 760,
    .least = ui.screen.fit(smallest_window, canvas.size) / text_scale,
    .most = 1.22,
    .text_scale = text_scale,
    .smallest_share = 0.5,
};
const text_scale = 1.28;

/// A list and the panel beside it, as the mods screen, the GET MODS screen and the game modes
/// have them: about where the controls tab has its two panes (`0x0042CD72`, `0x0042CD90`), but on
/// the grid, as far from the screen's left edge as from its right, and taller, from y 136 down to
/// the buttons.
pub const lists: Template = .{
    .name = "lists",
    .size = canvas.size,
    .density = density,
    .panels = &.{
        .{ .name = "head", .size = .{ .units = 136 } },
        .{ .name = "body", .size = .{ .units = 250 }, .split = .columns, .margin = .{ .left = .{ .units = 44 }, .right = .{ .units = 44 } }, .gap = .{ .units = 32 } },
        .{ .name = "list", .parent = "body", .size = .{ .weight = 324 }, .drawn = .share },
        .{ .name = "details", .parent = "body", .size = .{ .weight = 196 }, .drawn = .share },
        .{ .name = "foot", .size = .{ .weight = 1 } },
    },
};

/// The multiplayer browser's: the list of games from x 48 to 432 and the chosen game's panel from
/// there to 592, both from y 161 to 359, and the address's field under the list, from y 391. The
/// panel starts 14 of its own units right of where the list ends, and the field is 23 high,
/// whatever size they are drawn at.
pub const browser: Template = .{
    .name = "browser",
    .size = canvas.size,
    .density = density,
    .panels = &.{
        .{ .name = "head", .size = .{ .units = 161 } },
        .{ .name = "body", .size = .{ .units = 198 }, .split = .columns, .margin = .{ .left = .{ .units = 48 }, .right = .{ .units = 48 } } },
        .{ .name = "list", .parent = "body", .size = .{ .weight = 384 }, .drawn = .share },
        .{ .name = "details", .parent = "body", .size = .{ .weight = 160 }, .margin = .{ .left = .{ .drawn = 14 } }, .drawn = .share },
        .{ .name = "between", .size = .{ .units = 32 } },
        .{ .name = "field", .size = .{ .drawn = 23 }, .margin = .{ .left = .{ .units = 48 }, .right = .{ .units = 208 } }, .drawn = .share },
        .{ .name = "foot", .size = .{ .weight = 1 } },
    },
};

/// A page of options (`ui.page_screen`), as a mod's options have it: a list from x 45 to 565 with
/// its arrows in the column right of it, as the video tab's graphics list stands, from y 136 down
/// to the buttons. At full size it has room for eight rows and the two lines of the note under
/// them.
pub const page: Template = .{
    .name = "page",
    .size = canvas.size,
    .density = density,
    .panels = &.{
        .{ .name = "head", .size = .{ .units = 136 } },
        .{ .name = "list", .size = .{ .units = 288 }, .margin = .{ .left = .{ .units = 45 }, .right = .{ .units = 43 } }, .drawn = .share },
        .{ .name = "foot", .size = .{ .weight = 1 } },
    },
};

/// Where the panel `name` stands among `template`'s, which fails the build for a name it lacks.
pub fn panel(comptime template: Template, comptime name: []const u8) usize {
    return comptime template.find(name) orelse @compileError("the template " ++ template.name ++ " has no panel " ++ name);
}

comptime {
    for ([_]Template{ lists, browser, page }) |template| assert(template.problem() == null);
    assert(least_target * ui.screen.fit(smallest_window, canvas.size) >= 24);
}

test density {
    // The smallest window draws the contents as large as the screen.
    try std.testing.expectEqual(1, density.share(canvas.size[1], ui.screen.fit(smallest_window, canvas.size)));
    // A large window draws them smaller, so that the frames hold more.
    try std.testing.expectApproxEqAbs(0.694, density.share(canvas.size[1], ui.screen.fit(.{ 1920, 1080 }, canvas.size)), 1e-3);
    try std.testing.expectEqual(0.5, density.share(canvas.size[1], ui.screen.fit(.{ 3840, 2160 }, canvas.size)));
}

test lists {
    const Area = ui.layout.Area;
    const solved = lists.solve(smallest_window, &.{});
    try std.testing.expectEqual(Area{ .x = 44, .y = 136, .width = 324, .height = 250 }, solved.areas[panel(lists, "list")]);
    try std.testing.expectEqual(Area{ .x = 400, .y = 136, .width = 196, .height = 250 }, solved.areas[panel(lists, "details")]);
}

test browser {
    const Area = ui.layout.Area;
    const solved = browser.solve(smallest_window, &.{});
    try std.testing.expectEqual(Area{ .x = 48, .y = 161, .width = 384, .height = 198 }, solved.areas[panel(browser, "list")]);
    try std.testing.expectEqual(Area{ .x = 446, .y = 161, .width = 146, .height = 198 }, solved.areas[panel(browser, "details")]);
    try std.testing.expectEqual(Area{ .x = 48, .y = 391, .width = 384, .height = 23 }, solved.areas[panel(browser, "field")]);
}

test page {
    const Area = ui.layout.Area;
    const solved = page.solve(smallest_window, &.{});
    try std.testing.expectEqual(Area{ .x = 45, .y = 136, .width = 552, .height = 288 }, solved.areas[panel(page, "list")]);
    // A large window gives the list more units of room, for more rows.
    const large = page.solve(.{ 1920, 1080 }, &.{});
    try std.testing.expect(large.areas[panel(page, "list")].height > 400);
}
