//! OpenReliant's own: when a button's press counts, for the screens, menus and movies.

const std = @import("std");

/// A button's press that counts only once the button has come up since what it acts on began. A
/// press that ended the previous screen or movie, and is still held, does nothing in the new one.
pub const FreshPress = struct {
    /// Whether the button has stayed down since it began, or since its press was taken.
    held: bool = true,

    /// The first press counts, even one already held.
    pub const ready: FreshPress = .{ .held = false };

    /// Whether the button, down where `down` has it, counts as pressed: down, and having come up
    /// since it began.
    pub fn pressed(press: *FreshPress, down: bool) bool {
        if (!down) press.held = false;
        return down and !press.held;
    }

    /// Uses up the press: it counts for nothing more until the button has come up.
    pub fn take(press: *FreshPress) void {
        press.held = true;
    }

    /// Whether the button, down where `down` has it, has just gone down. Each press counts once,
    /// however long it is held.
    pub fn began(press: *FreshPress, down: bool) bool {
        defer press.held = down;
        return down and !press.held;
    }
};

test FreshPress {
    var press: FreshPress = .{};
    // Held over from before, the press counts only once the button has come up.
    try std.testing.expect(!press.pressed(true));
    try std.testing.expect(!press.pressed(false));
    try std.testing.expect(press.pressed(true));
    try std.testing.expect(press.pressed(true));
    // Once taken, it counts again only as a new press.
    press.take();
    try std.testing.expect(!press.pressed(true));
    try std.testing.expect(!press.pressed(false));
    try std.testing.expect(press.pressed(true));
}

test "FreshPress.began" {
    var press: FreshPress = .{};
    try std.testing.expect(!press.began(true));
    try std.testing.expect(!press.began(false));
    try std.testing.expect(press.began(true));
    try std.testing.expect(!press.began(true));
    try std.testing.expect(!press.began(false));
    try std.testing.expect(press.began(true));
}
