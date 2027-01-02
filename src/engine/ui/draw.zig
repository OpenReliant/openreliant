//! What the menus draw through: a surface a game gives, which draws its shapes, writes its text
//! and outlines its boxes at positions in the units of the screen being laid out. The widgets
//! (`widgets.zig`) and the page screen (`page_screen.zig`) know no more of a game's drawing than
//! this.

const std = @import("std");
const Area = @import("layout.zig").Area;

pub const Error = std.mem.Allocator.Error;

/// The fonts a menu writes in, which the game maps to its own: the small one for most text, the
/// large one for headings, and a screen's title.
pub const Font = enum { small, large, title };

/// The colours a menu writes in: its plain text, text that is chosen, typed or a heading, a
/// notice, such as that a change waits for the next start, and a warning, such as that an action
/// has no control, faint words, such as those that stand where text is to be typed, and muted
/// words, such as a row that can't be chosen.
pub const Colour = enum { plain, bright, notice, warning, failure, faint, muted };

pub const Align = enum { left, centre, right };

/// What an area is filled with: the screen's ground, which text is written on, the ground of a
/// chosen row, the bar the game's own lists mark a chosen row with, the ground of a panel, which
/// the screen's picture shows through, the ground of what stands over a screen, such as a list of
/// choices, and the done part of a progress bar.
pub const Fill = enum { ground, chosen, marked, panel, raised, progress };

/// Which of two shapes drawn on the same place covers the other.
pub const Stack = enum { inner_over, outer_over };

/// What a line is drawn as: as the outlines are, or as a divider between two parts of a panel.
pub const Stroke = enum { outline, divider };

/// Lines of wrapped text: the widest a line is, how far apart the lines stand, and the most lines.
pub const Lines = struct { width: i32, height: i32, most: usize };

pub const Surface = struct {
    context: *const anyopaque,
    vtable: *const VTable,
    state: State = .{},

    /// How a surface draws: dimmed, as a row that can't be changed is, and cut to an area, past
    /// which nothing of what it draws shows.
    pub const State = struct {
        dimmed: bool = false,
        clip: ?Area = null,
    };

    pub const VTable = struct {
        /// Draws the shape `index` of the skin's set at `at`, dimmed or not.
        shape: *const fn (context: *const anyopaque, index: usize, at: [2]i32, size: f32, state: State) Error!void,
        /// Draws the square shape `outer` at `at`, and `inner` where one is given, `inset` inside
        /// it on every side, the two on the same pixels so that the rim is even. `stack` says
        /// which of the two covers the other's edge.
        inset_shapes: *const fn (context: *const anyopaque, outer: usize, inner: ?usize, at: [2]i32, inset: i32, stack: Stack, state: State) Error!void,
        text: *const fn (context: *const anyopaque, font: Font, at: [2]i32, words: []const u8, colour: Colour, alignment: Align, state: State) Error!void,
        wrapped: *const fn (context: *const anyopaque, font: Font, at: [2]i32, words: []const u8, colour: Colour, alignment: Align, lines: Lines, state: State) Error!void,
        /// Writes `words` no wider than `width`, drawn smaller where they are wider; in the middle
        /// of a row `row` high from `at` where one is given.
        fitted: *const fn (context: *const anyopaque, font: Font, at: [2]i32, width: i32, row: ?i32, words: []const u8, colour: Colour, alignment: Align, state: State) Error!void,
        /// How wide `words` are in `font`.
        text_width: *const fn (context: *const anyopaque, font: Font, words: []const u8) i32,
        /// How many lines `words` break into in `font`, laid out as `lines` says.
        line_count: *const fn (context: *const anyopaque, font: Font, words: []const u8, lines: Lines) usize,
        /// Draws a line a pixel thick from `from` to `to`, both included.
        line: *const fn (context: *const anyopaque, from: [2]i32, to: [2]i32, stroke: Stroke) void,
        /// Outlines `area`.
        box: *const fn (context: *const anyopaque, area: Area) void,
        fill: *const fn (context: *const anyopaque, area: Area, with: Fill) void,
        /// Fills `area` with the colour `rgb`, each part from 0 to 1, such as a team's colour.
        swatch: *const fn (context: *const anyopaque, area: Area, rgb: [3]f32) void,
    };

    /// The surface, dimmed unless `usable`.
    pub fn dimmedUnless(surface: Surface, usable: bool) Surface {
        var changed = surface;
        changed.state.dimmed = surface.state.dimmed or !usable;
        return changed;
    }

    /// The surface cut to `area`, within any cut it has already.
    pub fn within(surface: Surface, area: Area) Surface {
        var changed = surface;
        changed.state.clip = if (surface.state.clip) |outer| outer.intersect(area) else area;
        return changed;
    }

    pub fn shape(surface: Surface, index: usize, at: [2]i32) Error!void {
        return surface.vtable.shape(surface.context, index, at, 1, surface.state);
    }

    /// The shape `index` drawn `size` times as large as the screen draws its shapes.
    pub fn shapeSized(surface: Surface, index: usize, at: [2]i32, size: f32) Error!void {
        return surface.vtable.shape(surface.context, index, at, size, surface.state);
    }

    pub fn insetShapes(surface: Surface, outer: usize, inner: ?usize, at: [2]i32, inset: i32) Error!void {
        return surface.vtable.inset_shapes(surface.context, outer, inner, at, inset, .inner_over, surface.state);
    }

    /// `insetShapes` with the inner shape under the outer one, whose frame covers its edge.
    pub fn insetShapesUnder(surface: Surface, outer: usize, inner: ?usize, at: [2]i32, inset: i32) Error!void {
        return surface.vtable.inset_shapes(surface.context, outer, inner, at, inset, .outer_over, surface.state);
    }

    pub fn text(surface: Surface, font: Font, at: [2]i32, words: []const u8, colour: Colour, alignment: Align) Error!void {
        return surface.vtable.text(surface.context, font, at, words, colour, alignment, surface.state);
    }

    pub fn wrapped(surface: Surface, font: Font, at: [2]i32, words: []const u8, colour: Colour, alignment: Align, lines: Lines) Error!void {
        return surface.vtable.wrapped(surface.context, font, at, words, colour, alignment, lines, surface.state);
    }

    pub fn fitted(surface: Surface, font: Font, at: [2]i32, width: i32, words: []const u8, colour: Colour, alignment: Align) Error!void {
        return surface.vtable.fitted(surface.context, font, at, width, null, words, colour, alignment, surface.state);
    }

    /// `words` fitted to `cell`'s width, in the middle of its height.
    pub fn fittedIn(surface: Surface, font: Font, cell: Area, words: []const u8, colour: Colour) Error!void {
        return surface.vtable.fitted(surface.context, font, .{ cell.x, cell.y }, cell.width, cell.height, words, colour, .left, surface.state);
    }

    pub fn textWidth(surface: Surface, font: Font, words: []const u8) i32 {
        return surface.vtable.text_width(surface.context, font, words);
    }

    /// `words` as they fit in `width` at full size: whole, or cut short and ended with "...",
    /// written in `buffer`.
    pub fn cut(surface: Surface, font: Font, buffer: []u8, words: []const u8, width: i32) []const u8 {
        if (surface.textWidth(font, words) <= width) return words;
        const ellipsis = "...";
        var kept = @min(words.len, buffer.len -| ellipsis.len);
        while (kept > 0) : (kept -= 1) {
            const shown = std.fmt.bufPrint(buffer, "{s}" ++ ellipsis, .{std.mem.trimEnd(u8, words[0..kept], " ")}) catch continue;
            if (surface.textWidth(font, shown) <= width) return shown;
        }
        return "";
    }

    /// How many lines `wrapped` writes `words` in, at most `lines.most`.
    pub fn lineCount(surface: Surface, font: Font, words: []const u8, lines: Lines) usize {
        return surface.vtable.line_count(surface.context, font, words, lines);
    }

    pub fn line(surface: Surface, from: [2]i32, to: [2]i32) void {
        surface.vtable.line(surface.context, from, to, .outline);
    }

    /// A divider from `from` to `to`.
    pub fn divider(surface: Surface, from: [2]i32, to: [2]i32) void {
        surface.vtable.line(surface.context, from, to, .divider);
    }

    pub fn box(surface: Surface, area: Area) void {
        surface.vtable.box(surface.context, area);
    }

    pub fn fill(surface: Surface, area: Area, with: Fill) void {
        surface.vtable.fill(surface.context, area, with);
    }

    pub fn swatch(surface: Surface, area: Area, rgb: [3]f32) void {
        surface.vtable.swatch(surface.context, area, rgb);
    }

    /// A panel: its ground, which the screen's picture shows through, and its outline.
    pub fn panel(surface: Surface, area: Area) void {
        surface.fill(area, .panel);
        surface.box(area);
    }

    /// What stands over a screen, such as a list of choices: its ground and its outline.
    pub fn raised(surface: Surface, area: Area) void {
        surface.fill(area, .raised);
        surface.box(area);
    }
};
