//! OpenReliant's own: what menu screens are laid out with, whatever game they belong to. A game
//! describes its screens as data, such as StarLancer's templates in
//! [`game/interface/menus.zig`](game/interface/menus.zig), and nothing here names a game
//! ([#1722](https://github.com/OpenReliant/openreliant/issues/1722)).
//!
//! - [`ui/screen.zig`](ui/screen.zig): where a screen laid out in units of its own stands in a
//!   window.
//! - [`ui/layout.zig`](ui/layout.zig): templates of panels, each taking a share of the panel it
//!   lies in, solved for a window.
//! - [`ui/page.zig`](ui/page.zig): a page of rows that each set a value, and the store that keeps
//!   the values.
//! - [`ui/draw.zig`](ui/draw.zig): the surface a game gives the widgets to draw on.
//! - [`ui/skin.zig`](ui/skin.zig): the shapes and sizes a game's widgets are drawn with.
//! - [`ui/widgets.zig`](ui/widgets.zig): a row's label and control, and a list's arrows.
//! - [`ui/list.zig`](ui/list.zig): a list that shows some of its rows and scrolls.
//! - [`ui/page_screen.zig`](ui/page_screen.zig): the screen that shows a page in a panel.
//!
//! **Improvement:** the original lays its screens out for one size, 640 by 480.

const std = @import("std");

pub const screen = @import("ui/screen.zig");
pub const layout = @import("ui/layout.zig");
pub const page = @import("ui/page.zig");
pub const draw = @import("ui/draw.zig");
pub const skin = @import("ui/skin.zig");
pub const widgets = @import("ui/widgets.zig");
pub const list = @import("ui/list.zig");
pub const page_screen = @import("ui/page_screen.zig");

test {
    std.testing.refAllDecls(@This());
}
