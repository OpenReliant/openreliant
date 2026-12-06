//! What the menus draw through: a surface a game gives, which draws its shapes, writes its text
//! and outlines its boxes at positions in the units of the screen being laid out. The widgets
//! (`widgets.zig`) and the page screen (`page_screen.zig`) know no more of a game's drawing than
//! this.

const std = @import("std");
const Area = @import("layout.zig").Area;

pub const Error = std.mem.Allocator.Error;

/// The fonts a menu writes in, which the game maps to its own.
pub const Font = enum { small, large };

/// The colours a menu writes in: its plain text, and text that is chosen, typed or a heading.
pub const Colour = enum { plain, bright };

pub const Align = enum { left, centre, right };

/// Lines of wrapped text: the widest a line is, how far apart the lines stand, and the most lines.
pub const Lines = struct { width: i32, height: i32, most: usize };

pub const Surface = struct {
    context: *const anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        /// Draws the shape `index` of the skin's set at `at`.
        shape: *const fn (context: *const anyopaque, index: usize, at: [2]i32) Error!void,
        /// Draws the square shape `outer` at `at`, and `inner` where one is given, `inset` inside
        /// it on every side, the two on the same pixels so that the rim is even.
        inset_shapes: *const fn (context: *const anyopaque, outer: usize, inner: ?usize, at: [2]i32, inset: i32) Error!void,
        text: *const fn (context: *const anyopaque, font: Font, at: [2]i32, words: []const u8, colour: Colour, alignment: Align) Error!void,
        wrapped: *const fn (context: *const anyopaque, font: Font, at: [2]i32, words: []const u8, colour: Colour, alignment: Align, lines: Lines) Error!void,
        /// How wide `words` are in `font`.
        text_width: *const fn (context: *const anyopaque, font: Font, words: []const u8) i32,
        /// Outlines `area`.
        box: *const fn (context: *const anyopaque, area: Area) void,
    };

    pub fn shape(surface: Surface, index: usize, at: [2]i32) Error!void {
        return surface.vtable.shape(surface.context, index, at);
    }

    pub fn insetShapes(surface: Surface, outer: usize, inner: ?usize, at: [2]i32, inset: i32) Error!void {
        return surface.vtable.inset_shapes(surface.context, outer, inner, at, inset);
    }

    pub fn text(surface: Surface, font: Font, at: [2]i32, words: []const u8, colour: Colour, alignment: Align) Error!void {
        return surface.vtable.text(surface.context, font, at, words, colour, alignment);
    }

    pub fn wrapped(surface: Surface, font: Font, at: [2]i32, words: []const u8, colour: Colour, alignment: Align, lines: Lines) Error!void {
        return surface.vtable.wrapped(surface.context, font, at, words, colour, alignment, lines);
    }

    pub fn textWidth(surface: Surface, font: Font, words: []const u8) i32 {
        return surface.vtable.text_width(surface.context, font, words);
    }

    pub fn box(surface: Surface, area: Area) void {
        surface.vtable.box(surface.context, area);
    }
};
