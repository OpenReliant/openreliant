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
//! - [`ui/fields.zig`](ui/fields.zig): a struct's fields as a page's values.
//! - [`ui/text.zig`](ui/text.zig): the words a menu shows, by reference, which a translation
//!   replaces by name.
//! - [`ui/draw.zig`](ui/draw.zig): the surface a game gives the widgets to draw on.
//! - [`ui/skin.zig`](ui/skin.zig): the shapes and sizes a game's widgets are drawn with.
//! - [`ui/widgets.zig`](ui/widgets.zig): a row's label and control, and a list's arrows.
//! - [`ui/press.zig`](ui/press.zig): when a button's press counts.
//! - [`ui/list.zig`](ui/list.zig): a list that shows some of its rows and scrolls.
//! - [`ui/sheet.zig`](ui/sheet.zig): a screen's fixed items as data: where the pointer finds each,
//!   its shape and its label.
//! - [`ui/page_screen.zig`](ui/page_screen.zig): the screen that shows a page in a panel.
//! - [`ui/bindings.zig`](ui/bindings.zig): a list of names and what each is bound to, in two
//!   panels.
//!
//! **Improvement:** the original lays each screen out in that screen's code.

const std = @import("std");

pub const screen = @import("ui/screen.zig");
pub const layout = @import("ui/layout.zig");
pub const page = @import("ui/page.zig");
pub const fields = @import("ui/fields.zig");
pub const text = @import("ui/text.zig");
pub const draw = @import("ui/draw.zig");
pub const skin = @import("ui/skin.zig");
pub const widgets = @import("ui/widgets.zig");
pub const press = @import("ui/press.zig");
pub const list = @import("ui/list.zig");
pub const sheet = @import("ui/sheet.zig");
pub const page_screen = @import("ui/page_screen.zig");
pub const bindings = @import("ui/bindings.zig");

test {
    std.testing.refAllDecls(@This());
}
