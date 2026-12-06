//! OpenReliant's own: what menu screens are laid out with, whatever game they belong to. A game
//! describes its screens as data, such as StarLancer's templates in
//! [`game/interface/menus.zig`](game/interface/menus.zig), and nothing here names a game
//! ([#1722](https://github.com/OpenReliant/openreliant/issues/1722)).
//!
//! - [`ui/screen.zig`](ui/screen.zig): where a screen laid out in units of its own stands in a
//!   window.
//! - [`ui/layout.zig`](ui/layout.zig): templates of panels, each taking a share of the panel it
//!   lies in, solved for a window.
//!
//! **Improvement:** the original lays its screens out for one size, 640 by 480.

const std = @import("std");

pub const screen = @import("ui/screen.zig");
pub const layout = @import("ui/layout.zig");

test {
    std.testing.refAllDecls(@This());
}
