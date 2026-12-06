//! A skin: the shapes a game's menus are drawn with, and their measures, as data. The widgets
//! (`widgets.zig`) lay a row out and draw it by a skin, so a game or a mod describes how its
//! options look without code.

/// A pair of shapes: the one drawn, and the one drawn over it under the pointer.
pub const Lit = struct { off: u32, lit: u32 };

/// A button with its label beside it: its shapes, how far from the edge of its area its label
/// starts, how far below the area's top its shape is drawn, and how large.
pub const Button = struct {
    shapes: Lit,
    label_from: i32,
    shape_drop: i32 = 0,
    shape_size: f32 = 1,
};

const list_module = @import("list.zig");

pub const Skin = struct {
    row: Row,
    check: Check,
    arrows: Arrows,
    slider: Slider,
    text_box: TextBox,
    list: List,
    note: Note,
    bindings: Bindings,

    /// A list of `count` rows that shows `shown` at once, scrolling as the skin's lists do.
    pub fn listOf(skin: Skin, count: usize, shown: usize, ticks: u32) list_module.Held {
        return .of(@intCast(count), @intCast(shown), ticks, skin.list.scroll_ticks);
    }

    /// How far apart the tops of two rows of a list stand.
    pub fn pitch(skin: Skin) i32 {
        return skin.row.height + skin.row.gap;
    }

    /// How tall the frame of a list of `rows` rows is.
    pub fn frameHeight(skin: Skin, rows: i32) i32 {
        return skin.frameBorder() + (rows - 1) * skin.pitch() + skin.row.height;
    }

    /// How much taller than its rows a list's frame is: its line and the room inside it, above
    /// and below.
    pub fn frameBorder(skin: Skin) i32 {
        return 2 * skin.list.line + 2 * skin.list.inside - 1;
    }

    /// How many rows a list has room for in `height`, one at least.
    pub fn rowsIn(skin: Skin, height: i32) i32 {
        return @max(1, @divTrunc(height - skin.frameBorder() - skin.row.height, skin.pitch()) + 1);
    }

    /// Where the label of the first row of a list stands, whose frame's top is `top`.
    pub fn firstRow(skin: Skin, top: i32) i32 {
        return top + skin.list.line + skin.list.inside + 1;
    }

    /// How tall a section of `rows` rows that doesn't scroll is.
    pub fn sectionHeight(skin: Skin, rows: i32) i32 {
        return if (rows == 0) 0 else (rows - 1) * skin.pitch() + skin.row.height;
    }

    /// Where the label of the first row of a section that doesn't scroll stands, whose top is
    /// `top`: where the arrows' box of a row starts there.
    pub fn firstLine(skin: Skin, top: i32) i32 {
        return top + skin.arrows.raise;
    }

    /// How much room the note under a list takes.
    pub fn noteRoom(skin: Skin) i32 {
        return skin.note.gap + @as(i32, @intCast(skin.note.lines)) * skin.note.line_height;
    }

    /// A row of a page. Its label ends at its edge, `edge` right of the row's left, and its
    /// control and value stand right of the edge.
    pub const Row = struct {
        /// How wide a row is, label and control.
        width: i32,
        /// How far right of the row's left its label ends.
        edge: i32,
        /// How tall a row is, and the room between two rows.
        height: i32,
        gap: i32,
        /// How far right of the edge its value is written.
        value_from: i32,
        /// How far right of the row's left a heading starts.
        heading_inset: i32,
        /// The room between two sections of a page.
        section_gap: i32,
    };

    /// A check box: its box, and the tick `inset` inside it on every side. It stands `from` right
    /// of the row's edge and `drop` below the label's top, and the pointer finds it `size` across.
    /// One that stands beside the rows has its label `label_gap` right of its box.
    pub const Check = struct {
        box: u32,
        tick: u32,
        inset: i32,
        size: i32,
        from: i32,
        drop: i32,
        label_gap: i32,
    };

    /// Two arrows that step a choice back and on: one shape for the box of both, or `box` for the
    /// first and `on` for the second, and one for each lit. They stand `from` right of the row's
    /// edge and `raise` above the label's top; the pointer finds each `size`, the second `on_from`
    /// right of the edge.
    pub const Arrows = struct {
        box: u32,
        on: ?u32 = null,
        lit_back: u32,
        lit_on: u32,
        from: i32,
        on_from: i32,
        raise: i32,
        size: [2]i32,
    };

    /// A slider: a knob that slides `travel` to the right, over a track of marks `track_step`
    /// apart, `track_drop` below the knob's top. It starts `from` right of the row's edge, its
    /// knob's top `raise` above the label's. The pointer holds the knob `grip` right of its left
    /// edge, and the value is written `value_gap` past the knob's last place.
    pub const Slider = struct {
        from: i32,
        raise: i32,
        knob: u32,
        track: u32,
        knob_size: [2]i32,
        track_drop: i32,
        track_step: i32,
        grip: i32,
        travel: i32,
        value_gap: i32,
    };

    /// The box a line of text is typed in: it stands where the arrows' box would, `drop` below
    /// the label's top, the text `inset` inside it, ending in the character `cursor` while it is typed.
    pub const TextBox = struct {
        size: [2]i32,
        drop: i32,
        inset: i32,
        cursor: [1]u8,
        /// The ticks the cursor shows for, and then hides for.
        blink_ticks: u32,
    };

    /// A list of rows in a frame: the frame's line is `line` thick and the rows stand `inside` it.
    /// The list's arrows, an up arrow above a down arrow `arrows_apart` below it, stand
    /// `arrows_gap` right of the frame at its top, in a column `arrows_room` wide; the pointer
    /// finds each `arrows_size` from `arrows_reach` left of its shape.
    pub const List = struct {
        line: i32,
        inside: i32,
        up: Lit,
        down: Lit,
        arrows_apart: i32,
        arrows_size: [2]i32,
        arrows_reach: i32,
        arrows_gap: i32,
        arrows_room: i32,
        /// The ticks a held arrow waits before the list scrolls another row.
        scroll_ticks: u32,
    };

    /// The note under a list, about the row under the pointer: `gap` below the frame, in at most
    /// `lines` lines `line_height` apart.
    pub const Note = struct {
        gap: i32,
        line_height: i32,
        lines: u32,
    };

    /// A list of bindings (`bindings.zig`): its rows stand `pitch` apart, their text `inset`
    /// inside each panel, and the pointer finds a row `hit_height` tall, as far as `reach` past
    /// the second panel. A divider is `divider_lines` lines, one under the other from
    /// `divider_drop` below where a row's text starts, across each panel but its last
    /// `divider_short` units.
    pub const Bindings = struct {
        pitch: i32,
        inset: [2]i32,
        hit_height: i32,
        reach: i32,
        divider_drop: i32,
        divider_lines: u32,
        divider_short: i32,
    };
};
