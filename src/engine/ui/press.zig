const std = @import("std");

/// A press counts only once the button has come up, so one held over from the last screen doesn't.
pub const FreshPress = struct {
    held: bool = true,

    pub const ready: FreshPress = .{ .held = false };

    pub fn pressed(press: *FreshPress, down: bool) bool {
        if (!down) press.held = false;
        return down and !press.held;
    }

    /// Uses up the press, until the button comes up.
    pub fn take(press: *FreshPress) void {
        press.held = true;
    }

    /// Whether the button has just gone down.
    pub fn began(press: *FreshPress, down: bool) bool {
        defer press.held = down;
        return down and !press.held;
    }
};

test FreshPress {
    var press: FreshPress = .{};
    try std.testing.expect(!press.pressed(true));
    try std.testing.expect(!press.pressed(false));
    try std.testing.expect(press.pressed(true));
    try std.testing.expect(press.pressed(true));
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
