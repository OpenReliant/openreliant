//! Pages of options, as data: a page is a title and rows, and a row is a toggle, a choice among
//! values, a number in a range set by arrows or by a slider, a line of text, or a heading over the
//! rows after it. A page can lay its rows out in sections, name the rows a row needs, and offer
//! presets, which set many rows at once. A `Store` reads and writes the rows' values by their
//! keys. The page screen (`page_screen.zig`) shows a page and sets its values.
//!
//! **Improvement:** the original's options are laid out in its code, a screen each.

const std = @import("std");

const text = @import("text.zig");
const Ref = text.Ref;

/// An arrow, which steps a choice back or on.
pub const Step = enum { back, on };

/// The choice a step from the one at `at` of `count`, round from the last to the first; from one
/// not among them, on to the first or back to the last.
pub fn steppedIndex(at: ?usize, count: usize, step: Step) usize {
    return switch (step) {
        .on => if (at) |index| (index + 1) % count else 0,
        .back => if (at) |index| (index + count - 1) % count else count - 1,
    };
}

/// The most options a page has, the most choices an option has, and the most sections a page
/// lays its rows out in.
pub const max_options = 64;
pub const max_choices = 32;
pub const max_sections = 4;

/// The value of an option: a toggle's boolean, a number, or the text of a choice. Scripts give and
/// read it as a boolean, a number or a string.
pub const Value = union(enum) {
    boolean: bool,
    number: f64,
    text: []const u8,

    pub fn eql(first: Value, second: Value) bool {
        return switch (first) {
            .boolean => |a| second == .boolean and second.boolean == a,
            .number => |a| second == .number and second.number == a,
            .text => |a| second == .text and std.mem.eql(u8, second.text, a),
        };
    }
};

/// How an option is set.
pub const Kind = enum {
    pub const script_name = "OptionKind";

    /// On or off: a check box.
    toggle,
    /// One of a list of values, each with a label of its own.
    choice,
    /// A number from `min` to `max`, a `step` at a time, which arrows step through.
    number,
    /// A number like `number`, which a knob is dragged along a slider to set, for a wide range.
    slider,
    /// A line of text the player types, of up to `text_room` characters.
    text,
    /// A heading over the options after it, which splits a long page: a label alone, with no key
    /// and no value.
    heading,
};

/// A value of a choice, and the words that stand for it.
pub const Choice = struct {
    value: Value,
    label: Ref,
};

/// Something a row needs of another row, without which it can't be changed and is dimmed: the row
/// of `key` holds `value`, or with `differs`, anything but `value`. A row that can't be changed
/// itself meets nothing.
pub const Condition = struct {
    key: []const u8,
    value: Value,
    differs: bool = false,

    /// The toggle `key` is on.
    pub fn on(key: []const u8) Condition {
        return .{ .key = key, .value = .{ .boolean = true } };
    }

    /// The row `key` holds anything but `value`.
    pub fn not(key: []const u8, value: Value) Condition {
        return .{ .key = key, .value = value, .differs = true };
    }
};

/// Whether a row can be changed, as its store says: a row the machine can't do is dimmed, and
/// one that means nothing on it is left out.
pub const State = enum { usable, dimmed, hidden };

/// One row of a page: an option, or a heading.
pub const Row = struct {
    /// What scripts read it by.
    key: []const u8,
    /// The words beside it on the screen.
    label: Ref,
    /// A line about it, written under the list while the pointer is on it; none for none.
    description: Ref = .none,
    default: Value,
    control: Control,
    /// What it needs of other rows, else it is dimmed.
    requires: []const Condition = &.{},
    /// The section of the page it lies in, by its place among them.
    section: u8 = 0,
    /// Its column, in a section laid out as a grid (`Section.grid`). A row whose column is past
    /// the one of the row before it in its section stands on that row's line; any other row
    /// starts a new line.
    column: u8 = 0,
    /// A toggle that stands left of its section's rows, one beside each from the top, its label
    /// right of its box.
    beside: bool = false,
    /// Whether it is laid out. A row that isn't still holds its value, which presets set.
    shown: bool = true,
    /// A place of its own, for a page whose layout is fixed: where its label ends and its top, or
    /// for a toggle beside the rows, its box's corner, in the units its panel is drawn in. Null
    /// lays it out with its section's rows.
    at: ?[2]i32 = null,
    /// For a toggle beside the rows whose box isn't its skin's.
    box: ?Box = null,

    /// A check box of a row's own: how far right of it its label starts, and how far left of it
    /// the pointer finds it.
    pub const Box = struct { label_gap: i32, reach: i32 = 0 };

    /// How a row is set: the kinds scripts declare (`Kind`), and two more that a game's own pages
    /// use.
    pub const Control = union(enum) {
        toggle,
        choice: []const Choice,
        number: Range,
        slider: Range,
        text,
        heading,
        /// A value its store steps and writes out, for choices that depend on the machine, such
        /// as the sizes a window offers (`Store.step`, `Store.words`).
        stepped,
        /// The page's presets: its arrows set the rows of the next preset, and it shows the
        /// preset the rows match, if any. It has no key and no value.
        preset,

        /// The range of a number or a slider.
        pub fn rangeOf(control: Control) ?Range {
            return switch (control) {
                .number, .slider => |numbers| numbers,
                .toggle, .choice, .text, .heading, .stepped, .preset => null,
            };
        }

        /// Whether it holds a value under its row's key.
        pub fn hasValue(control: Control) bool {
            return switch (control) {
                .heading, .preset => false,
                .toggle, .choice, .number, .slider, .text, .stepped => true,
            };
        }
    };

    pub const Range = struct { min: f64, max: f64, step: f64 };

    /// What is wrong with the option as declared, if anything.
    pub fn problem(option: Row) ?[]const u8 {
        if (option.label.isNone()) return "an option needs a label";
        if (!option.control.hasValue()) return null;
        if (option.key.len == 0) return "an option needs a key";
        if (option.beside and option.control != .toggle) return "only a toggle stands beside the rows";
        if (option.box != null and !option.beside) return "only a toggle beside the rows has a box of its own";
        switch (option.control) {
            .heading, .preset, .stepped => {},
            .toggle => if (option.default != .boolean) return "a toggle's default must be a boolean",
            .text => {
                if (option.default != .text) return "a text's default must be a string";
                if (option.default.text.len > text_room) return "a text's default is too long";
            },
            .choice => |choices| {
                if (choices.len == 0) return "a choice needs choices";
                if (choices.len > max_choices) return "a choice has too many choices";
                for (choices, 0..) |choice, at| {
                    if (choice.value == .boolean) return "a choice's values are numbers or strings";
                    if (choice.label.isNone()) return "a choice needs a label";
                    if (std.meta.activeTag(choices[0].value) != std.meta.activeTag(choice.value)) return "a choice's values must all be numbers, or all strings";
                    for (choices[0..at]) |before| if (before.value.eql(choice.value)) return "a choice's values must differ";
                }
                if (option.indexOf(option.default) == null) return "a choice's default must be one of its values";
            },
            .number, .slider => |range| {
                if (option.default != .number) return "a number's default must be a number";
                if (!std.math.isFinite(range.min) or !std.math.isFinite(range.max) or !std.math.isFinite(range.step)) return "a number's range must be finite";
                if (range.min >= range.max) return "a number's min must be below its max";
                if (range.step <= 0) return "a number's step must be above 0";
                if (option.default.number < range.min or option.default.number > range.max) return "a number's default must be within its range";
            },
        }
        return null;
    }

    /// Where `value` stands among a choice's values; null for none, and for another kind of option.
    fn indexOf(option: Row, value: Value) ?usize {
        const choices = switch (option.control) {
            .choice => |listed| listed,
            .toggle, .number, .slider, .text, .heading, .stepped, .preset => return null,
        };
        for (choices, 0..) |choice, at| if (choice.value.eql(value)) return at;
        return null;
    }

    /// `value` if it suits the option, else the default. A choice gives its own copy of the value,
    /// so that it lasts as long as the option; a number is brought into its range.
    pub fn fit(option: Row, value: Value) Value {
        switch (option.control) {
            .toggle => return if (value == .boolean) value else option.default,
            .heading, .preset => return option.default,
            .stepped => return if (std.meta.activeTag(value) == std.meta.activeTag(option.default)) value else option.default,
            .text => return if (value == .text and value.text.len <= text_room) value else option.default,
            .choice => |choices| return if (option.indexOf(value)) |at| choices[at].value else option.default,
            .number, .slider => |range| return if (value == .number and std.math.isFinite(value.number)) .{ .number = std.math.clamp(value.number, range.min, range.max) } else option.default,
        }
    }

    /// The value an arrow takes `current` to: the next or the last choice, round from one end to the
    /// other, or a step more or less in the range, as far as it goes.
    pub fn stepped(option: Row, current: Value, step: Step) Value {
        switch (option.control) {
            .toggle => return .{ .boolean = !(current == .boolean and current.boolean) },
            .text, .heading, .stepped, .preset => return current,
            .choice => |choices| return choices[steppedIndex(option.indexOf(current), choices.len, step)].value,
            .number, .slider => |range| {
                const now = if (current == .number) current.number else range.min;
                const moved = switch (step) {
                    .on => now + range.step,
                    .back => now - range.step,
                };
                return .{ .number = tidy(std.math.clamp(moved, range.min, range.max)) };
            },
        }
    }

    /// The words that show `value`: a choice's label, or a number written out. None for a toggle,
    /// whose check box shows it, and for the kinds whose words come from elsewhere.
    pub fn words(option: Row, value: Value, buffer: *[number_words]u8) Ref {
        switch (option.control) {
            .toggle, .heading, .stepped, .preset => return .none,
            .text => return if (value == .text) .{ .words = value.text } else .none,
            .choice => return if (option.indexOf(value)) |at| option.control.choice[at].label else .none,
            .number, .slider => return if (value == .number) .{ .words = std.mem.print(buffer, "{d}", .{value.number}) catch "" } else .none,
        }
    }

    /// How far along a slider's `travel` its knob stands for `value`, cut to a whole pixel; 0 for
    /// another kind of option.
    pub fn along(option: Row, value: Value, travel: i32) i32 {
        const range = option.control.rangeOf() orelse return 0;
        const number = if (value == .number) value.number else range.min;
        const share = (std.math.clamp(number, range.min, range.max) - range.min) / (range.max - range.min);
        return @intFromFloat(@floor(share * @as(f64, @floatFromInt(travel))));
    }

    /// The value of a slider's knob `at` along its `travel`: its share of the range, on a step
    /// from `min`.
    pub fn atAlong(option: Row, at: i32, travel: i32) Value {
        const range = option.control.rangeOf() orelse return option.default;
        const share = @as(f64, @floatFromInt(std.math.clamp(at, 0, travel))) / @as(f64, @floatFromInt(travel));
        const steps = @round(share * (range.max - range.min) / range.step);
        return .{ .number = tidy(std.math.clamp(range.min + steps * range.step, range.min, range.max)) };
    }
};

/// How many bytes a number written out for the screen takes at most.
pub const number_words = 32;

/// The most characters a text option holds, which its box fits in the small font.
pub const text_room = 24;

/// A number with the rounding of repeated steps taken off, such as 0.30000000000000004.
fn tidy(number: f64) f64 {
    const places = 1e6;
    return @round(number * places) / places;
}

/// A part of a page, which holds the rows that name it. A section that scrolls is a framed list,
/// which shows as many of its rows as it has room for, in up to `most_columns` columns. One that
/// doesn't scroll shows all its rows, one under the other, and takes its room first.
///
/// A section with a `panel` holds no rows: it keeps room for something the game draws itself,
/// such as live readings, and takes that room first too.
///
/// A section with a `grid` lays its rows out in columns, several on a line (`Row.column`). It
/// doesn't scroll.
pub const Section = struct {
    scrolls: bool = true,
    most_columns: u8 = 2,
    panel: ?Panel = null,
    grid: ?Grid = null,
};

/// Room in a page for something the game draws and handles itself: a name the game finds it by,
/// and its height, in the units its panel is drawn in. The page screen gives the game its area
/// (`PageScreen.panelArea`) and tells it about presses on it, and draws nothing there. A panel
/// that `fills` also takes the room the other sections leave, where none scrolls, so that it
/// grows with the window.
pub const Panel = struct {
    name: []const u8,
    height: i32,
    fills: bool = false,
};

/// The columns of a section laid out as a grid, from the left.
pub const Grid = struct {
    columns: []const Column,

    /// A column: where the label of its rows ends, from the left of a row, and the heading
    /// written once over its controls. The rows of a column with a heading show no label of
    /// their own.
    pub const Column = struct {
        edge: i32,
        heading: Ref = .none,
    };
};

/// A value for a row, by its key.
pub const KeyValue = struct {
    key: []const u8,
    value: Value,
};

/// Values for many rows at once, which a `preset` row sets. A row no preset names is left as it
/// is.
pub const Preset = struct {
    name: []const u8,
    label: Ref,
    values: []const KeyValue,
};

/// A page of rows under a title. A heading row stands over the rows after it.
pub const Page = struct {
    title: Ref,
    rows: []const Row,
    /// The screen the page is a tab of, by its name; none for a page shown by itself.
    parent: []const u8 = "",
    /// The sections its rows lie in, from the top: one list that scrolls, unless it says
    /// otherwise. At most one of them scrolls.
    sections: []const Section = &.{.{}},
    presets: []const Preset = &.{},

    /// The row of `key`, by its place.
    pub fn find(page: Page, key: []const u8) ?usize {
        for (page.rows, 0..) |row, at| if (row.control.hasValue() and std.mem.eql(u8, row.key, key)) return at;
        return null;
    }

    /// The section of the panel `name`, by its place.
    pub fn findPanel(page: Page, name: []const u8) ?usize {
        for (page.sections, 0..) |section, at| if (section.panel) |panel| if (std.mem.eql(u8, panel.name, name)) return at;
        return null;
    }

    /// Every text the page shows: its title, its rows' labels, notes and choices, and its presets'
    /// labels. `text.namedOf` finds the named ones among them.
    pub fn refs(comptime page: Page) []const Ref {
        comptime {
            var all: []const Ref = &.{page.title};
            for (page.rows) |row| {
                all = all ++ [_]Ref{ row.label, row.description };
                switch (row.control) {
                    .choice => |choices| for (choices) |choice| {
                        all = all ++ [_]Ref{choice.label};
                    },
                    else => {},
                }
            }
            for (page.presets) |preset| all = all ++ [_]Ref{preset.label};
            for (page.sections) |section| if (section.grid) |grid| for (grid.columns) |column| {
                all = all ++ [_]Ref{column.heading};
            };
            return all;
        }
    }

    /// What is wrong with the page as declared, beyond its rows' own problems (`Row.problem`), if
    /// anything.
    pub fn problem(page: Page) ?[]const u8 {
        if (page.rows.len > max_options) return "a page has too many rows";
        if (page.sections.len == 0 or page.sections.len > max_sections) return "a page has one to four sections";
        var scrolling: usize = 0;
        for (page.sections, 0..) |section, at| {
            scrolling += @intFromBool(section.scrolls);
            const panel = section.panel orelse continue;
            if (section.scrolls) return "a panel's section doesn't scroll";
            if (panel.name.len == 0) return "a panel needs a name";
            if (panel.height <= 0) return "a panel needs a height";
            if (section.grid != null) return "a panel's section has no grid";
            for (page.sections[0..at]) |before| if (before.panel) |other| if (std.mem.eql(u8, other.name, panel.name)) return "two panels have the same name";
        }
        if (scrolling > 1) return "only one section of a page scrolls";
        for (page.sections) |section| if (section.grid) |grid| {
            if (section.scrolls) return "a grid doesn't scroll";
            if (grid.columns.len == 0) return "a grid needs columns";
        };
        for (page.rows, 0..) |row, at| {
            if (row.section >= page.sections.len) return "a row names a section the page lacks";
            if (page.sections[row.section].panel != null) return "a panel's section holds no rows";
            const columns = if (page.sections[row.section].grid) |grid| grid.columns.len else 1;
            if (row.column >= columns) return "a row names a column its section lacks";
            if (row.column != 0 and (row.beside or row.at != null)) return "a row in a column stands on its line";
            if (row.control == .preset and page.presets.len == 0) return "a preset row needs presets";
            if (row.control.hasValue()) for (page.rows[0..at]) |before| {
                if (before.control.hasValue() and std.mem.eql(u8, before.key, row.key)) return "two rows have the same key";
            };
            for (row.requires) |needed| if (page.find(needed.key) == null) return "a row needs a row the page lacks";
        }
        for (page.presets) |preset| for (preset.values) |each| {
            const at = page.find(each.key) orelse return "a preset names a row the page lacks";
            if (page.rows[at].control == .text) return "a preset can't set a text";
        };
        return null;
    }
};

/// Where a page's values are kept: the game's settings, a mod's options, or anything else that
/// holds a value for a key.
pub const Store = struct {
    context: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        /// The value kept for `key`, if it suits its row, else the row's default; null for a key
        /// the store doesn't have.
        get: *const fn (context: *anyopaque, key: []const u8) ?Value,
        /// Keeps `value` for `key`, and tells whoever goes by it.
        set: *const fn (context: *anyopaque, key: []const u8, value: Value) void,
        /// Whether the row of `key` can be changed on this machine. Without it every row can.
        state: ?*const fn (context: *anyopaque, key: []const u8) State = null,
        /// Whether the value of `key` differs from what the game runs with until it starts again.
        /// Without it none does.
        waits: ?*const fn (context: *anyopaque, key: []const u8) bool = null,
        /// The value a step from `current`, for a `stepped` row.
        step: ?*const fn (context: *anyopaque, key: []const u8, current: Value, by: Step) Value = null,
        /// The words that show `value` of `key`, written in `buffer` where they are made up; null
        /// leaves them to the row. A `stepped` row's words come from here.
        words: ?*const fn (context: *anyopaque, key: []const u8, value: Value, buffer: *[text_room]u8) ?Ref = null,
    };

    pub fn get(store: Store, key: []const u8) ?Value {
        return store.vtable.get(store.context, key);
    }

    pub fn set(store: Store, key: []const u8, value: Value) void {
        store.vtable.set(store.context, key, value);
    }

    pub fn state(store: Store, key: []const u8) State {
        return if (store.vtable.state) |ask| ask(store.context, key) else .usable;
    }

    pub fn waits(store: Store, key: []const u8) bool {
        return if (store.vtable.waits) |ask| ask(store.context, key) else false;
    }

    pub fn step(store: Store, key: []const u8, current: Value, by: Step) Value {
        return if (store.vtable.step) |ask| ask(store.context, key, current, by) else current;
    }

    pub fn words(store: Store, key: []const u8, value: Value, buffer: *[text_room]u8) ?Ref {
        return if (store.vtable.words) |ask| ask(store.context, key, value, buffer) else null;
    }
};

/// A text row's line, as a screen holds it while it is shown and typed.
pub const Text = struct {
    bytes: [text_room]u8 = undefined,
    len: usize = 0,

    pub fn slice(line: *const Text) []const u8 {
        return line.bytes[0..line.len];
    }

    /// Holds `words`, as much of them as it has room for. They may be the line's own.
    pub fn set(line: *Text, words: []const u8) void {
        line.len = @min(words.len, text_room);
        @memmove(line.bytes[0..line.len], words[0..line.len]);
    }
};

/// What the tests keep a page's values with: the page, and the values set.
pub const Recorder = struct {
    page: Page,
    values: [max_options]?Value = @splat(null),
    sets: usize = 0,

    pub fn store(recorder: *Recorder) Store {
        return .{ .context = recorder, .vtable = &.{ .get = getValue, .set = setValue } };
    }

    fn from(context: *anyopaque) *Recorder {
        return @ptrCast(@alignCast(context));
    }

    fn getValue(context: *anyopaque, key: []const u8) ?Value {
        const recorder = from(context);
        for (recorder.page.rows, 0..) |row, at| {
            if (std.mem.eql(u8, row.key, key)) return recorder.values[at];
        }
        return null;
    }

    fn setValue(context: *anyopaque, key: []const u8, value: Value) void {
        const recorder = from(context);
        recorder.sets += 1;
        for (recorder.page.rows, 0..) |row, at| {
            if (std.mem.eql(u8, row.key, key)) recorder.values[at] = value;
        }
    }
};

pub const test_choices = [_]Choice{
    .{ .value = .{ .number = 0.2 }, .label = .{ .words = "20%" } },
    .{ .value = .{ .number = 0.35 }, .label = .{ .words = "35%" } },
    .{ .value = .{ .number = 0.5 }, .label = .{ .words = "50%" } },
};

pub const test_rows = [_]Row{
    .{ .key = "show", .label = .{ .words = "SHOW PANEL" }, .description = .{ .words = "Shows the panel." }, .default = .{ .boolean = true }, .control = .toggle },
    .{ .key = "flee", .label = .{ .words = "FLEE AT" }, .default = .{ .number = 0.35 }, .control = .{ .choice = &test_choices } },
    .{ .key = "regroup", .label = .{ .words = "REGROUP AFTER" }, .default = .{ .number = 20 }, .control = .{ .number = .{ .min = 5, .max = 60, .step = 5 } } },
};

test Row {
    const flee = test_rows[1];
    const regroup = test_rows[2];
    // Declared well, and badly.
    for (test_rows) |row| try std.testing.expectEqual(null, row.problem());
    var bad = flee;
    bad.default = .{ .number = 0.4 };
    try std.testing.expectEqualStrings("a choice's default must be one of its values", bad.problem().?);
    bad = regroup;
    bad.control = .{ .number = .{ .min = 5, .max = 5, .step = 1 } };
    try std.testing.expectEqualStrings("a number's min must be below its max", bad.problem().?);
    bad.control = .{ .number = .{ .min = 5, .max = 60, .step = 0 } };
    try std.testing.expectEqualStrings("a number's step must be above 0", bad.problem().?);
    bad.default = .{ .number = 100 };
    bad.control = regroup.control;
    try std.testing.expectEqualStrings("a number's default must be within its range", bad.problem().?);
    bad = test_rows[0];
    bad.default = .{ .number = 1 };
    try std.testing.expectEqualStrings("a toggle's default must be a boolean", bad.problem().?);
    // A saved value that doesn't suit is the default, and a number is brought into its range.
    try std.testing.expectEqual(Value{ .number = 0.35 }, flee.fit(.{ .number = 0.3 }));
    try std.testing.expectEqual(Value{ .number = 0.5 }, flee.fit(.{ .number = 0.5 }));
    try std.testing.expectEqual(Value{ .number = 60 }, regroup.fit(.{ .number = 1000 }));
    try std.testing.expectEqual(Value{ .number = 20 }, regroup.fit(.{ .text = "soon" }));
    try std.testing.expectEqual(Value{ .boolean = true }, test_rows[0].fit(.{ .number = 1 }));
    // Arrows: a choice goes round, a number stops at its ends, and a toggle turns over.
    try std.testing.expectEqual(Value{ .number = 0.5 }, flee.stepped(.{ .number = 0.35 }, .on));
    try std.testing.expectEqual(Value{ .number = 0.2 }, flee.stepped(.{ .number = 0.5 }, .on));
    try std.testing.expectEqual(Value{ .number = 55 }, regroup.stepped(.{ .number = 50 }, .on));
    try std.testing.expectEqual(Value{ .number = 60 }, regroup.stepped(.{ .number = 60 }, .on));
    try std.testing.expectEqual(Value{ .number = 5 }, regroup.stepped(.{ .number = 5 }, .back));
    try std.testing.expectEqual(Value{ .boolean = false }, test_rows[0].stepped(.{ .boolean = true }, .on));
    // Steps of a tenth stay tidy.
    const tenths: Row = .{ .key = "t", .label = .{ .words = "T" }, .default = .{ .number = 0 }, .control = .{ .number = .{ .min = 0, .max = 1, .step = 0.1 } } };
    var value: Value = .{ .number = 0 };
    for (0..3) |_| value = tenths.stepped(value, .on);
    try std.testing.expectEqual(Value{ .number = 0.3 }, value);
    var buffer: [number_words]u8 = undefined;
    try std.testing.expectEqualStrings("0.3", tenths.words(value, &buffer).words);
    try std.testing.expectEqualStrings("35%", flee.words(.{ .number = 0.35 }, &buffer).words);
    try std.testing.expectEqual(Ref.none, test_rows[0].words(.{ .boolean = true }, &buffer));
}

test "a heading needs a label, but no key" {
    const heading: Row = .{ .key = "", .label = .{ .words = "COMBAT" }, .default = .{ .boolean = false }, .control = .heading };
    try std.testing.expectEqual(null, heading.problem());
    var unnamed = heading;
    unnamed.label = .none;
    try std.testing.expectEqualStrings("an option needs a label", unnamed.problem().?);
}

test "a slider's knob stands for a number on its steps" {
    const range: Row = .{ .key = "range", .label = .{ .words = "RANGE" }, .default = .{ .number = 1000 }, .control = .{ .slider = .{ .min = 0, .max = 5000, .step = 100 } } };
    const travel = 135;
    try std.testing.expectEqual(null, range.problem());
    try std.testing.expectEqual(27, range.along(.{ .number = 1000 }, travel));
    try std.testing.expectEqual(travel, range.along(.{ .number = 9000 }, travel));
    try std.testing.expectEqual(Value{ .number = 0 }, range.atAlong(0, travel));
    try std.testing.expectEqual(Value{ .number = 5000 }, range.atAlong(travel, travel));
    try std.testing.expectEqual(Value{ .number = 2500 }, range.atAlong(travel / 2, travel));
    try std.testing.expectEqual(Value{ .number = 1000 }, range.atAlong(range.along(.{ .number = 1000 }, travel), travel));
}

test "a text's default fits its line" {
    const callsign: Row = .{ .key = "callsign", .label = .{ .words = "CALL SIGN" }, .default = .{ .text = "Viper" }, .control = .text };
    try std.testing.expectEqual(null, callsign.problem());
    var long = callsign;
    long.default = .{ .text = &@as([text_room + 1]u8, @splat('a')) };
    try std.testing.expectEqualStrings("a text's default is too long", long.problem().?);
}

test "choices of different kinds, and repeated ones, are refused" {
    var row = test_rows[1];
    const mixed = [_]Choice{ .{ .value = .{ .number = 1 }, .label = .{ .words = "ONE" } }, .{ .value = .{ .text = "two" }, .label = .{ .words = "TWO" } } };
    row.control = .{ .choice = &mixed };
    row.default = .{ .number = 1 };
    try std.testing.expectEqualStrings("a choice's values must all be numbers, or all strings", row.problem().?);
    const repeated = [_]Choice{ .{ .value = .{ .text = "a" }, .label = .{ .words = "A" } }, .{ .value = .{ .text = "a" }, .label = .{ .words = "B" } } };
    row.control = .{ .choice = &repeated };
    row.default = .{ .text = "a" };
    try std.testing.expectEqualStrings("a choice's values must differ", row.problem().?);
    row.control = .{ .choice = &.{} };
    try std.testing.expectEqualStrings("a choice needs choices", row.problem().?);
}

test Page {
    const shadows: Row = .{ .key = "shadows", .label = .{ .words = "SHADOWS" }, .default = .{ .boolean = true }, .control = .toggle, .requires = &.{.on("lighting")} };
    const lighting: Row = .{ .key = "lighting", .label = .{ .words = "LIGHTING" }, .default = .{ .boolean = true }, .control = .toggle };
    const look: Row = .{ .key = "", .label = .{ .words = "LOOK" }, .default = .{ .boolean = false }, .control = .preset, .section = 1 };
    const plain: Preset = .{ .name = "plain", .label = .{ .words = "PLAIN" }, .values = &.{ .{ .key = "lighting", .value = .{ .boolean = false } }, .{ .key = "shadows", .value = .{ .boolean = false } } } };
    const page: Page = .{ .title = .{ .words = "VIDEO" }, .rows = &.{ lighting, shadows, look }, .sections = &.{ .{}, .{ .scrolls = false } }, .presets = &.{plain} };
    try std.testing.expectEqual(null, page.problem());
    try std.testing.expectEqual(1, page.find("shadows").?);
    // A preset row has no key to find.
    try std.testing.expectEqual(null, page.find(""));
    var bad = page;
    bad.presets = &.{};
    try std.testing.expectEqualStrings("a preset row needs presets", bad.problem().?);
    bad = page;
    bad.sections = &.{ .{}, .{} };
    try std.testing.expectEqualStrings("only one section of a page scrolls", bad.problem().?);
    bad = page;
    bad.rows = &.{ shadows, look };
    try std.testing.expectEqualStrings("a row needs a row the page lacks", bad.problem().?);
    bad = page;
    bad.rows = &.{ lighting, lighting, shadows, look };
    try std.testing.expectEqualStrings("two rows have the same key", bad.problem().?);
    bad = page;
    bad.presets = &.{.{ .name = "odd", .label = .{ .words = "ODD" }, .values = &.{.{ .key = "bloom", .value = .{ .boolean = true } }} }};
    try std.testing.expectEqualStrings("a preset names a row the page lacks", bad.problem().?);
}

test "a grid lays rows out in its columns" {
    const grid: Section = .{ .scrolls = false, .grid = .{ .columns = &.{ .{ .edge = 100 }, .{ .edge = 250, .heading = .{ .words = "ON" } } } } };
    const choice: Row = .{ .key = "a", .label = .{ .words = "A" }, .default = .{ .number = 0 }, .control = .stepped };
    const on: Row = .{ .key = "a_on", .label = .{ .words = "A ON" }, .default = .{ .boolean = true }, .control = .toggle, .column = 1 };
    const page: Page = .{ .title = .{ .words = "GRID" }, .rows = &.{ choice, on }, .sections = &.{grid} };
    try std.testing.expectEqual(null, page.problem());
    var bad = page;
    bad.sections = &.{.{}};
    try std.testing.expectEqualStrings("a row names a column its section lacks", bad.problem().?);
    bad.sections = &.{.{ .grid = grid.grid }};
    try std.testing.expectEqualStrings("a grid doesn't scroll", bad.problem().?);
}

test "a panel's section holds no rows, and doesn't scroll" {
    const live: Section = .{ .scrolls = false, .panel = .{ .name = "live", .height = 100 } };
    const shown: Row = .{ .key = "shown", .label = .{ .words = "SHOWN" }, .default = .{ .boolean = true }, .control = .toggle, .section = 1 };
    const page: Page = .{ .title = .{ .words = "LIVE" }, .rows = &.{shown}, .sections = &.{ live, .{} } };
    try std.testing.expectEqual(null, page.problem());
    try std.testing.expectEqual(0, page.findPanel("live").?);
    try std.testing.expectEqual(null, page.findPanel("dead"));
    var bad = page;
    bad.rows = &.{.{ .key = "shown", .label = .{ .words = "SHOWN" }, .default = .{ .boolean = true }, .control = .toggle }};
    try std.testing.expectEqualStrings("a panel's section holds no rows", bad.problem().?);
    bad = page;
    bad.sections = &.{ .{ .panel = .{ .name = "live", .height = 100 } }, .{ .scrolls = false } };
    try std.testing.expectEqualStrings("a panel's section doesn't scroll", bad.problem().?);
    bad.sections = &.{ live, live, .{} };
    try std.testing.expectEqualStrings("two panels have the same name", bad.problem().?);
    bad.sections = &.{ .{ .scrolls = false, .panel = .{ .name = "live", .height = 0 } }, .{} };
    try std.testing.expectEqualStrings("a panel needs a height", bad.problem().?);
}
