//! A screen's fixed items as data (`Sheet`): for each, where the pointer finds it, the shape it is
//! drawn with as it stands and under the pointer, and its label. A screen whose layout is fixed,
//! such as a menu of buttons, declares a sheet, draws it, and finds the pointer on it; what a
//! chosen item does stays in the screen's own code.
//!
//! The positions are in the units of the screen being laid out, as a template's panels are.

const std = @import("std");

const draw = @import("draw.zig");
const Surface = draw.Surface;
const Area = @import("layout.zig").Area;
const skin = @import("skin.zig");
const text = @import("text.zig");

/// A shape of the screen's set, and where its top left corner stands.
pub const Shape = struct {
    index: usize,
    at: [2]i32,
};

/// Words at a point: left of it, right of it or centred on it, in a font, in one colour as they
/// stand and another while their item is under the pointer. With `lines` they are broken into
/// lines, each placed at the point as one line is.
pub const Label = struct {
    ref: text.Ref,
    at: [2]i32,
    alignment: draw.Align = .left,
    font: draw.Font = .small,
    colour: draw.Colour = .plain,
    /// The colour under the pointer; null keeps `colour`.
    lit: ?draw.Colour = null,
    /// Whether the label under the pointer is also written as it stands, under its item's lit
    /// shape, which shows where the shape lets it through.
    lit_over: bool = false,
    lines: ?draw.Lines = null,
    /// The width the words are made to fit, narrower where they are wider; null draws them as
    /// they are.
    fit: ?i32 = null,

    /// The game's string `id` at `at`.
    pub fn string(id: u32, at: [2]i32, alignment: draw.Align) Label {
        return .{ .ref = .{ .string = id }, .at = at, .alignment = alignment };
    }

    /// The label in the font `font`.
    pub fn in(label: Label, font: draw.Font) Label {
        var changed = label;
        changed.font = font;
        return changed;
    }

    /// The label broken into `lines`.
    pub fn wrapped(label: Label, lines: draw.Lines) Label {
        var changed = label;
        changed.lines = lines;
        return changed;
    }

    /// The label made to fit `width`.
    pub fn fitted(label: Label, width: i32) Label {
        var changed = label;
        changed.fit = width;
        return changed;
    }

    /// The label in `colour` as it stands.
    pub fn coloured(label: Label, colour: draw.Colour) Label {
        var changed = label;
        changed.colour = colour;
        return changed;
    }

    /// The label turning `colour` under the pointer.
    pub fn lighting(label: Label, colour: draw.Colour) Label {
        var changed = label;
        changed.lit = colour;
        return changed;
    }

    pub fn paint(label: Label, surface: Surface, source: text.Source, under: bool) draw.Error!void {
        const colour = if (under) label.lit orelse label.colour else label.colour;
        const words = source.words(label.ref);
        if (label.lines) |lines| return surface.wrapped(label.font, label.at, words, colour, label.alignment, lines);
        if (label.fit) |width| return surface.fitted(label.font, label.at, width, words, colour, label.alignment);
        try surface.text(label.font, label.at, words, colour, label.alignment);
    }
};

/// What an item is drawn with while it is under the pointer.
pub const Lit = union(enum) {
    /// Nothing more.
    none,
    /// A shape over the item's own.
    over: Shape,
    /// A shape in place of the item's own.
    instead: Shape,
};

/// One item of a sheet. Each part is optional: a label alone is a title, an area alone a place
/// the pointer finds. An item whose words take two lines has a second label.
pub const Item = struct {
    /// Where the pointer finds it; null for an item that is only shown.
    area: ?Area = null,
    shape: ?Shape = null,
    lit: Lit = .none,
    label: ?Label = null,
    second: ?Label = null,

    /// A button: found by the pointer in `area`, drawn at `at` with the shape `shapes.off`, or
    /// `shapes.lit` in its place under the pointer, with its label.
    pub fn button(shapes: skin.Lit, area: Area, at: [2]i32, label: Label) Item {
        return .{ .area = area, .shape = .{ .index = shapes.off, .at = at }, .lit = .{ .instead = .{ .index = shapes.lit, .at = at } }, .label = label };
    }

    /// Draws the item whole: its shape, then its labels. Under the pointer, a label that asks for
    /// it (`Label.lit_over`) is written as it stands first, under the lit shape.
    pub fn paint(item: Item, surface: Surface, source: text.Source, under: bool) draw.Error!void {
        if (under) try item.paintUnderLit(surface, source);
        try item.paintShape(surface, under);
        try item.paintLabels(surface, source, under);
    }

    /// The labels that are written as they stand under the lit shape.
    fn paintUnderLit(item: Item, surface: Surface, source: text.Source) draw.Error!void {
        for ([_]?Label{ item.label, item.second }) |label| if (label) |words| {
            if (words.lit_over) try words.paint(surface, source, false);
        };
    }

    fn paintLabels(item: Item, surface: Surface, source: text.Source, under: bool) draw.Error!void {
        for ([_]?Label{ item.label, item.second }) |label| if (label) |words| try words.paint(surface, source, under);
    }

    /// The shape as the item stands, where it has one.
    fn paintShape(item: Item, surface: Surface, under: bool) draw.Error!void {
        const replaced = under and item.lit == .instead;
        if (!replaced) if (item.shape) |shape| try surface.shape(shape.index, shape.at);
        if (under) switch (item.lit) {
            .none => {},
            .over, .instead => |shape| try surface.shape(shape.index, shape.at),
        };
    }
};

/// The items of a screen, one for each tag of `Key`, in the tags' order.
pub fn Sheet(comptime Key: type) type {
    return struct {
        items: std.EnumArray(Key, Item),

        const Self = @This();
        pub const Shown = std.EnumSet(Key);

        pub fn init(items: std.enums.EnumFieldStruct(Key, Item, null)) Self {
            return .{ .items = .init(items) };
        }

        pub fn get(sheet: *const Self, key: Key) Item {
            return sheet.items.get(key);
        }

        /// The first item, in the tags' order, that the pointer finds at `at`, among those of
        /// `shown`.
        pub fn itemAt(sheet: *const Self, shown: Shown, at: [2]i32) ?Key {
            for (std.enums.values(Key)) |key| {
                if (!shown.contains(key)) continue;
                const area = sheet.items.get(key).area orelse continue;
                if (area.holds(at)) return key;
            }
            return null;
        }

        /// Draws the items of `shown`: every shape first, the one of `under` as it is under the
        /// pointer, then every label, so that no shape covers a label.
        pub fn paint(sheet: *const Self, surface: Surface, source: text.Source, shown: Shown, under: ?Key) draw.Error!void {
            if (under) |key| if (shown.contains(key)) try sheet.items.get(key).paintUnderLit(surface, source);
            try sheet.paintShapes(surface, shown, under);
            try sheet.paintLabels(surface, source, shown, under);
        }

        pub fn paintShapes(sheet: *const Self, surface: Surface, shown: Shown, under: ?Key) draw.Error!void {
            for (std.enums.values(Key)) |key| {
                if (shown.contains(key)) try sheet.items.get(key).paintShape(surface, under == key);
            }
        }

        pub fn paintLabels(sheet: *const Self, surface: Surface, source: text.Source, shown: Shown, under: ?Key) draw.Error!void {
            for (std.enums.values(Key)) |key| {
                if (shown.contains(key)) try sheet.items.get(key).paintLabels(surface, source, under == key);
            }
        }
    };
}

test Sheet {
    const Key = enum { title, ok, cancel };
    const sheet: Sheet(Key) = .init(.{
        .title = .{ .label = .{ .ref = .{ .words = "OPTIONS" }, .at = .{ 320, 95 }, .alignment = .centre, .font = .large } },
        .ok = .{ .area = .{ .x = 292, .y = 421, .width = 25, .height = 16 }, .shape = .{ .index = 1, .at = .{ 292, 421 } }, .lit = .{ .instead = .{ .index = 2, .at = .{ 292, 421 } } } },
        .cancel = .{ .area = .{ .x = 292, .y = 441, .width = 25, .height = 16 } },
    });
    // The pointer finds an item by its area, and passes over one that only shows or isn't shown.
    try std.testing.expectEqual(Key.ok, sheet.itemAt(.full, .{ 300, 430 }).?);
    try std.testing.expectEqual(null, sheet.itemAt(.full, .{ 320, 100 }));
    try std.testing.expectEqual(null, sheet.itemAt(.initMany(&.{ .title, .ok }), .{ 300, 450 }));
    try std.testing.expectEqual(Key.cancel, sheet.itemAt(.full, .{ 300, 450 }).?);
}
