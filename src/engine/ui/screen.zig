//! Where a screen laid out in units of its own stands in a window: how large it is drawn so that
//! it fits and keeps its shape, and where its corner is.

const std = @import("std");

/// How many times larger than `base` what is drawn for it comes out on `screen`, by whichever side
/// has room for less, so that it keeps its shape.
pub fn fit(screen: [2]u32, base: [2]u32) f32 {
    var least: f32 = std.math.floatMax(f32);
    for (screen, base) |size, across| least = @min(least, @as(f32, @floatFromInt(size)) / @as(f32, @floatFromInt(across)));
    return least;
}

/// Where the top left corner of something `base` pixels across and down stands on `screen`, drawn
/// `scale` times its size in the middle.
pub fn centred(screen: [2]u32, base: [2]u32, scale: f32) [2]f32 {
    var corner: [2]f32 = undefined;
    for (&corner, screen, base) |*at, size, across| at.* = (@as(f32, @floatFromInt(size)) - @as(f32, @floatFromInt(across)) * scale) / 2;
    return corner;
}

/// Where a screen stands in a window: how many of the window's pixels one of the screen's units
/// spans, and where the screen's top left corner is.
pub const Placement = struct {
    scale: f32,
    corner: [2]f32,

    /// A screen of `size` units in a window of `window`, `share` as large as fits in it (`fit`), in
    /// its middle.
    pub fn of(size: [2]u32, window: [2]u32, share: f32) Placement {
        const scale = fit(window, size) * share;
        return .{ .scale = scale, .corner = centred(window, size, scale) };
    }

    /// The window's pixel at the point `at` of the screen.
    pub fn inWindow(placed: Placement, at: [2]f32) [2]f32 {
        return @as(@Vector(2, f32), placed.corner) + @as(@Vector(2, f32), at) * @as(@Vector(2, f32), @splat(placed.scale));
    }

    /// The point of the screen at the window's pixel `at`.
    pub fn onScreen(placed: Placement, at: [2]f32) [2]f32 {
        return (@as(@Vector(2, f32), at) - @as(@Vector(2, f32), placed.corner)) / @as(@Vector(2, f32), @splat(placed.scale));
    }
};

test fit {
    try std.testing.expectEqual(1.25, fit(.{ 800, 600 }, .{ 640, 480 }));
    try std.testing.expectEqual(2, fit(.{ 1280, 960 }, .{ 640, 480 }));
    // A wider window has room for no more than its height gives.
    try std.testing.expectEqual(2.25, fit(.{ 1920, 1080 }, .{ 640, 480 }));
}

test Placement {
    // In a wider window the screen stands in the middle, with room on both sides.
    const placed: Placement = .of(.{ 640, 480 }, .{ 1920, 960 }, 1);
    try std.testing.expectEqual(2, placed.scale);
    try std.testing.expectEqual([2]f32{ 320, 0 }, placed.corner);
    try std.testing.expectEqual([2]f32{ 960, 480 }, placed.inWindow(.{ 320, 240 }));
    try std.testing.expectEqual([2]f32{ 320, 240 }, placed.onScreen(.{ 960, 480 }));
    // At half the size that fits, it keeps its middle.
    const half: Placement = .of(.{ 640, 480 }, .{ 1920, 960 }, 0.5);
    try std.testing.expectEqual(1, half.scale);
    try std.testing.expectEqual([2]f32{ 960, 480 }, half.inWindow(.{ 320, 240 }));
}
