//! Pages of options, as data: a page is a title and rows, and a row is a toggle, a choice among
//! values, a number in a range set by arrows or by a slider, a line of text, or a heading over the
//! rows after it. A `Store` reads and writes the rows' values by their keys. The page screen
//! (`page_screen.zig`) shows a page and sets its values.
//!
//! **Improvement:** the original's options are laid out in its code, a screen each.

const std = @import("std");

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

/// The most options a page has, and the most choices an option has.
pub const max_options = 64;
pub const max_choices = 32;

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
    label: []const u8,
};

/// One row of a page: an option, or a heading.
pub const Row = struct {
    /// What scripts read it by.
    key: []const u8,
    /// The words beside it on the screen.
    label: []const u8,
    /// A line about it, written under the list while the pointer is on it; empty for none.
    description: []const u8,
    default: Value,
    control: Control,

    pub const Control = union(Kind) {
        toggle,
        choice: []const Choice,
        number: Range,
        slider: Range,
        text,
        heading,

        /// The range of a number or a slider.
        pub fn rangeOf(control: Control) ?Range {
            return switch (control) {
                .number, .slider => |numbers| numbers,
                .toggle, .choice, .text, .heading => null,
            };
        }
    };

    pub const Range = struct { min: f64, max: f64, step: f64 };

    /// What is wrong with the option as declared, if anything.
    pub fn problem(option: Row) ?[]const u8 {
        if (option.label.len == 0) return "an option needs a label";
        if (option.control == .heading) return null;
        if (option.key.len == 0) return "an option needs a key";
        switch (option.control) {
            .heading => {},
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
                    if (choice.label.len == 0) return "a choice needs a label";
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
            .toggle, .number, .slider, .text, .heading => return null,
        };
        for (choices, 0..) |choice, at| if (choice.value.eql(value)) return at;
        return null;
    }

    /// `value` if it suits the option, else the default. A choice gives its own copy of the value,
    /// so that it lasts as long as the option; a number is brought into its range.
    pub fn fit(option: Row, value: Value) Value {
        switch (option.control) {
            .toggle => return if (value == .boolean) value else option.default,
            .heading => return option.default,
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
            .text, .heading => return current,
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

    /// The words that show `value`: a choice's label, or a number written out. Empty for a toggle,
    /// whose check box shows it.
    pub fn words(option: Row, value: Value, buffer: *[number_words]u8) []const u8 {
        switch (option.control) {
            .toggle, .heading => return "",
            .text => return if (value == .text) value.text else "",
            .choice => return if (option.indexOf(value)) |at| option.control.choice[at].label else "",
            .number, .slider => return if (value == .number) std.mem.print(buffer, "{d}", .{value.number}) catch "" else "",
        }
    }

    /// How far along a slider's `travel` its knob stands for `value`; 0 for another kind of
    /// option.
    pub fn along(option: Row, value: Value, travel: i32) i32 {
        const range = option.control.rangeOf() orelse return 0;
        const number = if (value == .number) value.number else range.min;
        const share = (std.math.clamp(number, range.min, range.max) - range.min) / (range.max - range.min);
        return @intFromFloat(@round(share * @as(f64, @floatFromInt(travel))));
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

/// A page of rows under a title. A heading row starts a section of the rows after it.
pub const Page = struct {
    title: []const u8,
    rows: []const Row,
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
    };

    pub fn get(store: Store, key: []const u8) ?Value {
        return store.vtable.get(store.context, key);
    }

    pub fn set(store: Store, key: []const u8, value: Value) void {
        store.vtable.set(store.context, key, value);
    }
};

/// A text row's line, as a screen holds it while it is shown and typed.
pub const Text = struct {
    bytes: [text_room]u8 = undefined,
    len: usize = 0,

    pub fn slice(text: *const Text) []const u8 {
        return text.bytes[0..text.len];
    }

    /// Holds `words`, as much of them as it has room for.
    pub fn set(text: *Text, words: []const u8) void {
        text.len = @min(words.len, text_room);
        @memcpy(text.bytes[0..text.len], words[0..text.len]);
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
    .{ .value = .{ .number = 0.2 }, .label = "20%" },
    .{ .value = .{ .number = 0.35 }, .label = "35%" },
    .{ .value = .{ .number = 0.5 }, .label = "50%" },
};

pub const test_rows = [_]Row{
    .{ .key = "show", .label = "SHOW PANEL", .description = "Shows the panel.", .default = .{ .boolean = true }, .control = .toggle },
    .{ .key = "flee", .label = "FLEE AT", .description = "", .default = .{ .number = 0.35 }, .control = .{ .choice = &test_choices } },
    .{ .key = "regroup", .label = "REGROUP AFTER", .description = "", .default = .{ .number = 20 }, .control = .{ .number = .{ .min = 5, .max = 60, .step = 5 } } },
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
    const tenths: Row = .{ .key = "t", .label = "T", .description = "", .default = .{ .number = 0 }, .control = .{ .number = .{ .min = 0, .max = 1, .step = 0.1 } } };
    var value: Value = .{ .number = 0 };
    for (0..3) |_| value = tenths.stepped(value, .on);
    try std.testing.expectEqual(Value{ .number = 0.3 }, value);
    var buffer: [number_words]u8 = undefined;
    try std.testing.expectEqualStrings("0.3", tenths.words(value, &buffer));
    try std.testing.expectEqualStrings("35%", flee.words(.{ .number = 0.35 }, &buffer));
    try std.testing.expectEqualStrings("", test_rows[0].words(.{ .boolean = true }, &buffer));
}

test "a heading needs a label, but no key" {
    const heading: Row = .{ .key = "", .label = "COMBAT", .description = "", .default = .{ .boolean = false }, .control = .heading };
    try std.testing.expectEqual(null, heading.problem());
    var unnamed = heading;
    unnamed.label = "";
    try std.testing.expectEqualStrings("an option needs a label", unnamed.problem().?);
}

test "a slider's knob stands for a number on its steps" {
    const range: Row = .{ .key = "range", .label = "RANGE", .description = "", .default = .{ .number = 1000 }, .control = .{ .slider = .{ .min = 0, .max = 5000, .step = 100 } } };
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
    const callsign: Row = .{ .key = "callsign", .label = "CALL SIGN", .description = "", .default = .{ .text = "Viper" }, .control = .text };
    try std.testing.expectEqual(null, callsign.problem());
    var long = callsign;
    long.default = .{ .text = &@as([text_room + 1]u8, @splat('a')) };
    try std.testing.expectEqualStrings("a text's default is too long", long.problem().?);
}

test "choices of different kinds, and repeated ones, are refused" {
    var row = test_rows[1];
    const mixed = [_]Choice{ .{ .value = .{ .number = 1 }, .label = "ONE" }, .{ .value = .{ .text = "two" }, .label = "TWO" } };
    row.control = .{ .choice = &mixed };
    row.default = .{ .number = 1 };
    try std.testing.expectEqualStrings("a choice's values must all be numbers, or all strings", row.problem().?);
    const repeated = [_]Choice{ .{ .value = .{ .text = "a" }, .label = "A" }, .{ .value = .{ .text = "a" }, .label = "B" } };
    row.control = .{ .choice = &repeated };
    row.default = .{ .text = "a" };
    try std.testing.expectEqualStrings("a choice's values must differ", row.problem().?);
    row.control = .{ .choice = &.{} };
    try std.testing.expectEqualStrings("a choice needs choices", row.problem().?);
}
