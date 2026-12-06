//! The screen that shows a page (`page.zig`) in a panel of a template and sets its values: a
//! framed list of the page's rows, the arrows that scroll it, and a note about the row under the
//! pointer. The rows flow into the panel: as many as fit, in a second column where the panel is
//! wide enough, and the list's arrows show only while there are rows to scroll to. A change is
//! kept in the store at once.
//!
//! The game draws what stands round the list, such as a title and buttons, and gives the buttons'
//! places as `extras`, which the pointer finds with the list's own items.

const std = @import("std");

const draw = @import("draw.zig");
const Surface = draw.Surface;
const layout_module = @import("layout.zig");
const Area = layout_module.Area;
const list_module = @import("list.zig");
const Arrow = list_module.Arrow;
const List = list_module.Held;
const page_module = @import("page.zig");
const Page = page_module.Page;
const Row = page_module.Row;
const Value = page_module.Value;
const Store = page_module.Store;
const Step = page_module.Step;
const Skin = @import("skin.zig").Skin;
const widgets = @import("widgets.zig");
const Line = widgets.Line;

pub const max_rows = page_module.max_options;

/// The character a backspace types, which takes the last character off a line.
pub const backspace = 8;

/// The characters typed since the last pass, which a text's row takes while it is typed.
pub const Typed = struct {
    context: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        /// The next character typed; null for no more.
        pop: *const fn (context: *anyopaque) ?u8,
        /// Lets go of what was typed.
        clear: *const fn (context: *anyopaque) void,
    };
};

/// What a pass of the screen reads.
pub const Input = struct {
    /// Where the pointer is on the template's design, whether its button is down, and how far its
    /// wheel turned.
    pointer: [2]i32 = .{ 0, 0 },
    down: bool = false,
    wheel: i32 = 0,
    /// Whether Escape and Enter were pressed, and the arrow key held, which scrolls the list.
    escape: bool = false,
    enter: bool = false,
    scroll: ?Arrow = null,
    /// The timer's ticks, which a held arrow scrolls by and a cursor blinks by.
    ticks: u32 = 0,
    typed: Typed,
};

/// Where the screen stands: the skin its rows are drawn with, and the panel of the solved
/// template that it fills.
pub const Placing = struct {
    skin: *const Skin,
    solved: layout_module.Solved,
    panel: usize,
};

/// How a page of `count` rows lies in its panel.
pub const Layout = struct {
    skin: *const Skin,
    frame: Area,
    columns: u8,
    /// The rows a column holds, and the rows each column shows now.
    per_column: u8,
    column_rows: u8,
    column_width: i32,
    /// Where the note is written: its middle, and its lines.
    note_at: [2]i32,
    note_lines: draw.Lines,

    pub fn of(placing: Placing, count: usize) Layout {
        const skin = placing.skin;
        const panel = placing.solved.areas[placing.panel];
        const width = @max(skin.row.width, panel.width - skin.list.arrows_room);
        const per_column = skin.rowsIn(panel.height - skin.noteRoom());
        const rows: i32 = @intCast(@max(1, count));
        // No more columns than the rows need, and no more rows in a column than the page has.
        const columns = std.math.clamp(@divTrunc(rows + per_column - 1, per_column), 1, @max(1, @divTrunc(width, skin.row.width)));
        const column_rows = @min(per_column, @divTrunc(rows + columns - 1, columns));
        const frame: Area = .{ .x = panel.x, .y = panel.y, .width = width, .height = skin.frameHeight(column_rows) };
        return .{
            .skin = skin,
            .frame = frame,
            .columns = @intCast(columns),
            .per_column = @intCast(@min(per_column, max_rows)),
            .column_rows = @intCast(@min(column_rows, max_rows)),
            .column_width = @divTrunc(width, columns),
            .note_at = .{ panel.x + @divTrunc(panel.width, 2), frame.bottom() + skin.note.gap },
            .note_lines = .{ .width = width, .height = skin.note.line_height, .most = skin.note.lines },
        };
    }

    /// The rows it shows at once.
    pub fn shown(layout: Layout) u8 {
        return @intCast(@min(@as(u16, layout.columns) * layout.per_column, max_rows));
    }

    /// The line of the row shown `place`th: down the first column, then down the next.
    pub fn line(layout: Layout, place: usize) Line {
        const column: i32 = @intCast(place / layout.column_rows);
        const row: i32 = @intCast(place % layout.column_rows);
        const skin = layout.skin;
        return .{
            .skin = skin,
            .left = layout.frame.x + column * layout.column_width + @divTrunc(layout.column_width - skin.row.width, 2),
            .y = skin.firstRow(layout.frame.y) + row * skin.pitch(),
        };
    }

    /// The arrows that scroll the list, right of the frame's top.
    pub fn arrows(layout: Layout) widgets.ListArrows {
        return widgets.listArrows(layout.skin, .{ layout.frame.right() + layout.skin.list.arrows_gap, layout.frame.y });
    }
};

/// What the pointer finds.
pub const Item = union(enum) {
    /// One of the places the game gives, by its place among them.
    extra: usize,
    scroll: Arrow,
    check: u8,
    step: Stepped,
    /// A slider's row, which the pointer holds the knob of.
    slide: u8,
    /// A text's row, whose line the pointer is on.
    text: u8,

    pub const Stepped = struct { row: u8, step: Step };

    /// The row it is on; none for an arrow of the list or an extra.
    pub fn row(item: Item) ?usize {
        return switch (item) {
            .extra, .scroll => null,
            .check, .slide, .text => |on| on,
            .step => |stepped| stepped.row,
        };
    }
};

/// How a pass ends, where it ends in something the game goes by.
pub const Outcome = union(enum) {
    /// Escape was pressed, with no text being typed.
    escape,
    /// The extra at this place was pressed.
    extra: usize,
};

pub const PageScreen = struct {
    page: Page = .{ .title = "", .rows = &.{} },
    /// The values now, and as the screen opened, which `cancel` puts back; a text row's are its
    /// lines, in `texts` and `kept_texts` (`valueOf`).
    values: [max_rows]Value = undefined,
    kept: [max_rows]Value = undefined,
    texts: [max_rows]page_module.Text = undefined,
    kept_texts: [max_rows]page_module.Text = undefined,
    list: List = .of(0, 1, 0, 0),
    /// The item under the pointer, lit while its button is up.
    lit: ?Item = null,
    /// Whether the press that chose an item is still down.
    held: bool = false,
    /// The slider's row whose knob the pointer holds, while its button is down.
    dragged: ?u8 = null,
    /// The text's row being typed, its line as the typing began, which Escape puts back, and its
    /// cursor, which turns on and off.
    typing: ?u8 = null,
    typed_from: page_module.Text = .{},
    cursor_shown: bool = true,
    blink_at: u32 = 0,

    /// Shows `page`, with the values `store` keeps for it.
    pub fn open(screen: *PageScreen, page: Page, store: Store, ticks: u32) void {
        screen.* = .{ .page = page, .list = .of(@intCast(page.rows.len), 1, ticks, 0) };
        for (page.rows, 0..) |row, at| {
            const value = store.get(row.key) orelse row.default;
            screen.values[at] = value;
            if (row.control == .text) screen.texts[at].set(value.text);
        }
        screen.kept = screen.values;
        screen.kept_texts = screen.texts;
    }

    /// The value of row `at`.
    pub fn valueOf(screen: *const PageScreen, at: usize) Value {
        return if (screen.page.rows[at].control == .text) .{ .text = screen.texts[at].slice() } else screen.values[at];
    }

    /// Whether a text is being typed, which takes what the keyboard types.
    pub fn takesText(screen: *const PageScreen) bool {
        return screen.typing != null;
    }

    /// The list as `layout` shows it: as many rows as it has room for, scrolling as the skin
    /// says.
    fn listIn(screen: *const PageScreen, layout: Layout) List {
        var list = screen.list.showing(layout.shown());
        list.wait = layout.skin.list.scroll_ticks;
        return list;
    }

    /// The layout in `placing`, with the list showing as many rows as it has room for.
    fn fit(screen: *PageScreen, placing: Placing) Layout {
        const layout: Layout = .of(placing, screen.page.rows.len);
        screen.list = screen.listIn(layout);
        return layout;
    }

    /// A pass of the screen: what it ends in, where the game goes by it. `extras` are places on
    /// the template's design that the pointer finds before the list's items.
    pub fn pass(screen: *PageScreen, input: Input, store: Store, placing: Placing, extras: []const Area) ?Outcome {
        const layout = screen.fit(placing);
        if (screen.typing) |row| if (screen.typeText(row, input, store, layout.skin)) return null;
        if (input.escape) return .escape;
        // A knob held follows the pointer, wherever it goes, until the button is up.
        if (screen.dragged) |row| {
            if (input.down) {
                screen.slide(row, input, store, placing, layout);
                return null;
            }
            screen.dragged = null;
        }
        var down = input.down;
        if (down and screen.held) down = false else screen.held = false;
        screen.lit = null;
        screen.list.scrollBy(input.wheel, input.scroll, input.ticks);
        const under = screen.itemIn(screen.list, layout, placing, extras, input.pointer) orelse return null;
        if (!down) {
            screen.lit = under;
            return null;
        }
        screen.held = true;
        switch (under) {
            .extra => |at| return .{ .extra = at },
            .scroll => |way| {
                screen.list.scrollHeld(way, input.ticks);
                screen.held = false;
            },
            .check => |row| screen.change(row, screen.page.rows[row].stepped(screen.values[row], .on), store),
            .step => |stepped| screen.change(stepped.row, screen.page.rows[stepped.row].stepped(screen.values[stepped.row], stepped.step), store),
            .slide => |row| {
                screen.dragged = row;
                screen.slide(row, input, store, placing, layout);
            },
            .text => |row| screen.startTyping(row, input, layout.skin),
        }
        return null;
    }

    /// Typing a text: the cursor blinks, and the line takes what is typed. Enter keeps it, and
    /// Escape puts back what it was. A click anywhere keeps it too, and goes on to what it is on.
    /// True where the pass is done with.
    fn typeText(screen: *PageScreen, row: u8, input: Input, store: Store, skin: *const Skin) bool {
        if (input.escape) {
            screen.texts[row] = screen.typed_from;
            screen.typing = null;
            return true;
        }
        if (input.enter) {
            screen.endTyping(row, store);
            return true;
        }
        if (input.ticks > screen.blink_at) {
            screen.blink_at = input.ticks + skin.text_box.blink_ticks;
            screen.cursor_shown = !screen.cursor_shown;
        }
        if (input.typed.vtable.pop(input.typed.context)) |character| {
            const text = &screen.texts[row];
            if (character == backspace) {
                text.len -|= 1;
            } else if (text.len < text.bytes.len) {
                text.bytes[text.len] = character;
                text.len += 1;
            }
        }
        // The press that started the typing doesn't end it.
        if (!input.down) {
            screen.held = false;
        } else if (!screen.held) {
            screen.endTyping(row, store);
            return false;
        }
        return true;
    }
    /// Starts typing the text on row `row`, the cursor shown.
    fn startTyping(screen: *PageScreen, row: u8, input: Input, skin: *const Skin) void {
        screen.typing = row;
        screen.typed_from = screen.texts[row];
        screen.cursor_shown = true;
        screen.blink_at = input.ticks + skin.text_box.blink_ticks;
        input.typed.vtable.clear(input.typed.context);
    }

    /// Keeps the line typed on row `row`, where it changed.
    fn endTyping(screen: *PageScreen, row: u8, store: Store) void {
        screen.typing = null;
        if (!std.mem.eql(u8, screen.texts[row].slice(), screen.typed_from.slice())) {
            store.set(screen.page.rows[row].key, screen.valueOf(row));
        }
    }

    /// Makes row `at` hold `value`, and tells the store where that is a change.
    fn change(screen: *PageScreen, at: usize, value: Value, store: Store) void {
        const row = screen.page.rows[at];
        if (row.control == .heading or screen.valueOf(at).eql(value)) return;
        if (row.control == .text) screen.texts[at].set(value.text) else screen.values[at] = value;
        store.set(row.key, screen.valueOf(at));
    }

    /// Every row back to its default.
    pub fn reset(screen: *PageScreen, store: Store) void {
        for (screen.page.rows, 0..) |row, at| screen.change(at, row.default, store);
    }

    /// Every row back to what it held as the screen opened.
    pub fn cancel(screen: *PageScreen, store: Store) void {
        for (screen.page.rows, 0..) |row, at| {
            screen.change(at, if (row.control == .text) .{ .text = screen.kept_texts[at].slice() } else screen.kept[at], store);
        }
    }

    /// Moves the knob of the slider on row `row` to the pointer, where the row is shown.
    fn slide(screen: *PageScreen, row: u8, input: Input, store: Store, placing: Placing, layout: Layout) void {
        const shown_at = screen.list.place(row) orelse return;
        const along = layout.line(shown_at).slider().held(placing.solved.point(input.pointer)[0]);
        screen.change(row, screen.page.rows[row].atAlong(along, layout.skin.slider.travel), store);
    }

    /// What the pointer finds at `at` of the template's design: the extras, then the list's items.
    pub fn itemAt(screen: *const PageScreen, placing: Placing, extras: []const Area, at: [2]i32) ?Item {
        const layout: Layout = .of(placing, screen.page.rows.len);
        return screen.itemIn(screen.listIn(layout), layout, placing, extras, at);
    }

    fn itemIn(screen: *const PageScreen, list: List, layout: Layout, placing: Placing, extras: []const Area, at: [2]i32) ?Item {
        for (extras, 0..) |extra, index| if (extra.holds(at)) return .{ .extra = index };
        const inside = placing.solved.point(at);
        if (list.scrolls()) if (layout.arrows().itemAt(inside)) |way| return .{ .scroll = way };
        for (list.rows.first..list.rows.end(), 0..) |row, shown_at| {
            const line = layout.line(shown_at);
            switch (screen.page.rows[row].control) {
                .toggle => if (line.box().holds(inside)) return .{ .check = @intCast(row) },
                .choice, .number => if (line.arrowAt(inside)) |step| return .{ .step = .{ .row = @intCast(row), .step = step } },
                .slider => if (line.slider().reach().holds(inside)) return .{ .slide = @intCast(row) },
                .text => if (line.textBox().holds(inside)) return .{ .text = @intCast(row) },
                .heading => {},
            }
        }
        return null;
    }

    /// What row `at` shows: its label, and its check box or its value, written in `words`. A slider's
    /// knob has `travel` to move along.
    fn shownRow(screen: *const PageScreen, at: usize, travel: i32, words: *[page_module.number_words]u8) widgets.Shown {
        const row = screen.page.rows[at];
        const value = screen.valueOf(at);
        return .{
            .label = row.label,
            .control = switch (row.control) {
                .toggle => .{ .check = value == .boolean and value.boolean },
                .choice, .number => .{ .choice = row.words(value, words) },
                .slider => .{ .slider = .{ .along = row.along(value, travel), .words = row.words(value, words) } },
                .text => .{ .text = .{ .words = value.text, .cursor = if (screen.typing != null and screen.typing.? == at) screen.cursor_shown else null } },
                .heading => .heading,
            },
        };
    }
    /// The list in its frame, the item under the pointer lit, the list's arrows while it scrolls,
    /// and the note of the row under the pointer. `surface` draws in the panel's own units.
    pub fn paint(screen: *const PageScreen, surface: Surface, placing: Placing) draw.Error!void {
        const layout: Layout = .of(placing, screen.page.rows.len);
        const list = screen.listIn(layout);
        surface.box(layout.frame);
        for (list.rows.first..list.rows.end(), 0..) |row, shown_at| {
            var words: [page_module.number_words]u8 = undefined;
            try layout.line(shown_at).paint(surface, screen.shownRow(row, layout.skin.slider.travel, &words));
        }
        var lit_arrow: ?Arrow = null;
        if (screen.lit) |item| switch (item) {
            .scroll => |way| lit_arrow = way,
            .step => |stepped| if (list.place(stepped.row)) |shown_at| try layout.line(shown_at).paintLit(surface, stepped.step),
            .extra, .check, .slide, .text => {},
        };
        if (list.scrolls()) try layout.arrows().paint(surface, lit_arrow);
        if (screen.lit) |item| if (item.row()) |row| {
            try surface.wrapped(.small, layout.note_at, screen.page.rows[row].description, .plain, .centre, layout.note_lines);
        };
    }
};

/// A template for the tests: a list panel 560 by 200 from (40, 100), drawn at the share.
const test_template: layout_module.Template = .{
    .name = "test",
    .size = .{ 640, 480 },
    .density = .{ .reference_height = 760, .least = 1, .most = 1.2, .text_scale = 1.25, .smallest_share = 0.5 },
    .panels = &.{
        .{ .name = "head", .size = .{ .units = 100 } },
        .{ .name = "list", .size = .{ .units = 200 }, .margin = .{ .left = .{ .units = 40 }, .right = .{ .units = 40 } }, .drawn = .share },
        .{ .name = "foot", .size = .{ .weight = 1 } },
    },
};

fn testPlacing(share: f32) Placing {
    return .{ .skin = &widgets.test_skin, .solved = test_template.solveAt(test_template.size, share, &.{}), .panel = 1 };
}

/// What the tests type with.
const TestTyped = struct {
    characters: [8]u8 = undefined,
    count: usize = 0,

    fn typed(queue: *TestTyped) Typed {
        return .{ .context = queue, .vtable = &.{ .pop = pop, .clear = clear } };
    }

    fn push(queue: *TestTyped, character: u8) void {
        queue.characters[queue.count] = character;
        queue.count += 1;
    }

    fn pop(context: *anyopaque) ?u8 {
        const queue: *TestTyped = @ptrCast(@alignCast(context));
        if (queue.count == 0) return null;
        const first = queue.characters[0];
        std.mem.copyForwards(u8, queue.characters[0 .. queue.count - 1], queue.characters[1..queue.count]);
        queue.count -= 1;
        return first;
    }

    fn clear(context: *anyopaque) void {
        const queue: *TestTyped = @ptrCast(@alignCast(context));
        queue.count = 0;
    }
};

/// A screen in the tests, with what it reads.
const Tested = struct {
    screen: PageScreen = .{},
    recorder: page_module.Recorder,
    queue: TestTyped = .{},
    placing: Placing = testPlacing(1),
    extras: []const Area = &.{},

    fn open(tested: *Tested) void {
        tested.screen.open(tested.recorder.page, tested.recorder.store(), 0);
    }

    fn pass(tested: *Tested, read: Input) ?Outcome {
        return tested.screen.pass(read, tested.recorder.store(), tested.placing, tested.extras);
    }

    fn input(tested: *Tested, at: [2]i32, down: bool) Input {
        return .{ .pointer = at, .down = down, .typed = tested.queue.typed() };
    }

    /// A click at `at` of the design: the pointer there with its button up, then down.
    fn click(tested: *Tested, at: [2]i32) ?Outcome {
        _ = tested.pass(tested.input(at, false));
        return tested.pass(tested.input(at, true));
    }

    /// A click in the middle of `area` of the screen the panel is drawn on.
    fn clickIn(tested: *Tested, area: Area) ?Outcome {
        return tested.click(tested.placing.solved.onDesign(area).middle());
    }

    fn line(tested: *Tested, place_shown: usize) Line {
        return Layout.of(tested.placing, tested.recorder.page.rows.len).line(place_shown);
    }
};

test Layout {
    // Three rows in a panel with room for six: the frame is as tall as its rows.
    const few: Layout = .of(testPlacing(1), 3);
    try std.testing.expectEqual(Area{ .x = 40, .y = 100, .width = 528, .height = 79 }, few.frame);
    try std.testing.expectEqual(1, few.columns);
    try std.testing.expectEqual(6, few.shown());
    // The rows stand in the middle of the frame, inside its line, one under the other.
    try std.testing.expectEqual(104, few.line(0).left);
    try std.testing.expectEqual(107, few.line(0).y);
    try std.testing.expectEqual(131, few.line(1).y);
    // The note stands under the frame, in the panel's middle.
    try std.testing.expectEqual([2]i32{ 320, 189 }, few.note_at);
    // More rows than fit: the frame is as tall as the rows it has room for.
    const many: Layout = .of(testPlacing(1), 10);
    try std.testing.expectEqual(6, many.shown());
    try std.testing.expectEqual(11 + 5 * 24 + 20, many.frame.height);
    try std.testing.expect(many.frame.bottom() + 40 <= 300);
    try std.testing.expectEqual([2]i32{ 573, 100 }, many.arrows().pair.at);
    // At half the size the panel holds more rows, and a second column where the rows need one.
    const large: Layout = .of(testPlacing(0.5), 10);
    try std.testing.expectEqual(1, large.columns);
    try std.testing.expectEqual(14, large.shown());
    const wide: Layout = .of(testPlacing(0.5), 20);
    try std.testing.expectEqual(2, wide.columns);
    try std.testing.expectEqual(10, wide.column_rows);
    try std.testing.expectEqual(wide.line(0).y, wide.line(10).y);
    try std.testing.expectEqual(wide.line(0).left + wide.column_width, wide.line(10).left);
}

test "the screen shows a page, and keeps each change at once" {
    const extras = [_]Area{.{ .x = 200, .y = 420, .width = 100, .height = 15 }};
    var tested: Tested = .{ .recorder = .{ .page = .{ .title = "WINGMEN", .rows = &page_module.test_rows } }, .extras = &extras };
    tested.recorder.values[1] = .{ .number = 0.5 };
    tested.open();
    const screen = &tested.screen;
    // The values kept, and the defaults for those not kept.
    try std.testing.expectEqual(Value{ .boolean = true }, screen.valueOf(0));
    try std.testing.expectEqual(Value{ .number = 0.5 }, screen.valueOf(1));
    try std.testing.expectEqual(Value{ .number = 20 }, screen.valueOf(2));
    try std.testing.expectEqual(0, tested.recorder.sets);
    // The check box turns the toggle over; the choice's arrows go on and round; the number's step.
    try std.testing.expectEqual(null, tested.clickIn(tested.line(0).box()));
    try std.testing.expectEqual(Value{ .boolean = false }, tested.recorder.values[0].?);
    try std.testing.expectEqual(null, tested.clickIn(tested.line(1).arrow(.on)));
    try std.testing.expectEqual(Value{ .number = 0.2 }, tested.recorder.values[1].?);
    try std.testing.expectEqual(null, tested.clickIn(tested.line(2).arrow(.back)));
    try std.testing.expectEqual(Value{ .number = 15 }, tested.recorder.values[2].?);
    try std.testing.expectEqual(3, tested.recorder.sets);
    // A press held does nothing more, and with the button up the item under the pointer is lit.
    const on_arrow = tested.line(2).arrow(.back).middle();
    _ = tested.pass(tested.input(on_arrow, true));
    try std.testing.expectEqual(3, tested.recorder.sets);
    _ = tested.pass(tested.input(on_arrow, false));
    try std.testing.expectEqual(Item{ .step = .{ .row = 2, .step = .back } }, screen.lit.?);
    // `cancel` puts the values back as the screen opened them, `reset` the defaults; a value
    // already there isn't set again.
    screen.cancel(tested.recorder.store());
    try std.testing.expectEqual(Value{ .boolean = true }, tested.recorder.values[0].?);
    try std.testing.expectEqual(Value{ .number = 0.5 }, tested.recorder.values[1].?);
    try std.testing.expectEqual(Value{ .number = 20 }, tested.recorder.values[2].?);
    try std.testing.expectEqual(6, tested.recorder.sets);
    screen.reset(tested.recorder.store());
    try std.testing.expectEqual(Value{ .number = 0.35 }, tested.recorder.values[1].?);
    try std.testing.expectEqual(7, tested.recorder.sets);
    // The game's own places and Escape end the pass with what the game goes by.
    try std.testing.expectEqual(Outcome{ .extra = 0 }, tested.click(extras[0].middle()).?);
    var escape = tested.input(.{ 0, 0 }, false);
    escape.escape = true;
    try std.testing.expectEqual(Outcome.escape, tested.pass(escape).?);
}

test "the pointer finds the rows where a large window draws them" {
    var tested: Tested = .{ .recorder = .{ .page = .{ .title = "WINGMEN", .rows = &page_module.test_rows } }, .placing = testPlacing(0.5) };
    tested.open();
    // The panel's contents are drawn at half the size, so its check box is half as large on the
    // design, and stands elsewhere.
    const box = tested.placing.solved.onDesign(tested.line(0).box());
    try std.testing.expectEqual(8, box.width);
    try std.testing.expectEqual(null, tested.click(box.middle()));
    try std.testing.expectEqual(Value{ .boolean = false }, tested.recorder.values[0].?);
}

test "a heading takes no value, and the pointer passes over it" {
    const rows = [_]Row{
        .{ .key = "", .label = "COMBAT", .description = "", .default = .{ .boolean = false }, .control = .heading },
        page_module.test_rows[0],
    };
    var tested: Tested = .{ .recorder = .{ .page = .{ .title = "WINGMEN", .rows = &rows } } };
    tested.open();
    var words: [page_module.number_words]u8 = undefined;
    try std.testing.expectEqual(widgets.Control.heading, tested.screen.shownRow(0, 100, &words).control);
    // The pointer finds nothing on a heading's row, where a row's arrows or box would be.
    try std.testing.expectEqual(null, tested.screen.itemAt(tested.placing, &.{}, tested.line(0).box().middle()));
    try std.testing.expectEqual(null, tested.screen.itemAt(tested.placing, &.{}, tested.line(0).arrow(.on).middle()));
    // The row under it works, and `reset` sets no value for the heading.
    try std.testing.expectEqual(null, tested.clickIn(tested.line(1).box()));
    tested.screen.reset(tested.recorder.store());
    try std.testing.expectEqual(2, tested.recorder.sets);
    try std.testing.expectEqual(null, tested.recorder.values[0]);
}

test "a slider's knob follows the pointer while it is held" {
    const rows = [_]Row{.{ .key = "range", .label = "RANGE", .description = "", .default = .{ .number = 1000 }, .control = .{ .slider = .{ .min = 0, .max = 5000, .step = 100 } } }};
    var tested: Tested = .{ .recorder = .{ .page = .{ .title = "RADAR", .rows = &rows } } };
    tested.open();
    const reach = tested.line(0).slider().reach();
    // A press at the track's end moves the knob there.
    try std.testing.expectEqual(null, tested.click(.{ reach.right() - 2, reach.y + 5 }));
    try std.testing.expectEqual(Value{ .number = 5000 }, tested.recorder.values[0].?);
    // Held, the knob follows the pointer even off the row, until the button is up.
    _ = tested.pass(tested.input(.{ reach.x, 400 }, true));
    try std.testing.expectEqual(Value{ .number = 0 }, tested.recorder.values[0].?);
    _ = tested.pass(tested.input(.{ reach.x + 80, 400 }, false));
    try std.testing.expectEqual(null, tested.screen.dragged);
    try std.testing.expectEqual(Value{ .number = 0 }, tested.recorder.values[0].?);
}

test "a text is typed in its box, kept with Enter or a click, and put back with Escape" {
    const rows = [_]Row{
        .{ .key = "callsign", .label = "CALL SIGN", .description = "", .default = .{ .text = "Viper" }, .control = .text },
        page_module.test_rows[0],
    };
    var tested: Tested = .{ .recorder = .{ .page = .{ .title = "PILOT", .rows = &rows } } };
    tested.open();
    const screen = &tested.screen;
    const box = tested.line(0).textBox().middle();
    // A click in the box starts typing; what is typed goes on the end, and backspace takes off.
    try std.testing.expectEqual(null, tested.click(box));
    try std.testing.expect(screen.takesText());
    for ("s!" ++ [_]u8{backspace}) |character| {
        tested.queue.push(character);
        _ = tested.pass(tested.input(box, false));
    }
    try std.testing.expectEqualStrings("Vipers", screen.valueOf(0).text);
    try std.testing.expectEqual(0, tested.recorder.sets);
    // Escape puts it back, and leaves the screen open.
    var keys = tested.input(box, false);
    keys.escape = true;
    try std.testing.expectEqual(null, tested.pass(keys));
    try std.testing.expectEqualStrings("Viper", screen.valueOf(0).text);
    try std.testing.expect(!screen.takesText());
    // Enter keeps it.
    try std.testing.expectEqual(null, tested.click(box));
    tested.queue.push('2');
    _ = tested.pass(tested.input(box, false));
    keys = tested.input(box, false);
    keys.enter = true;
    _ = tested.pass(keys);
    try std.testing.expectEqualStrings("Viper2", tested.recorder.values[0].?.text);
    try std.testing.expectEqual(1, tested.recorder.sets);
    // A click elsewhere keeps it too, and does what it's on: the toggle turns over.
    try std.testing.expectEqual(null, tested.click(box));
    tested.queue.push('3');
    _ = tested.pass(tested.input(box, false));
    _ = tested.pass(tested.input(tested.line(1).box().middle(), true));
    try std.testing.expectEqualStrings("Viper23", tested.recorder.values[0].?.text);
    try std.testing.expectEqual(Value{ .boolean = false }, tested.recorder.values[1].?);
    // `cancel` puts the line back as the screen opened it.
    screen.cancel(tested.recorder.store());
    try std.testing.expectEqualStrings("Viper", screen.valueOf(0).text);
}

test "a page with more rows than fit scrolls, by its arrows, the wheel and a held key" {
    var rows: [10]Row = undefined;
    for (&rows, 0..) |*row, at| {
        row.* = page_module.test_rows[0];
        row.key = "abcdefghij"[at..][0..1];
    }
    var tested: Tested = .{ .recorder = .{ .page = .{ .title = "LONG", .rows = &rows } } };
    tested.open();
    const screen = &tested.screen;
    const layout: Layout = .of(tested.placing, rows.len);
    // The arrows scroll a row for a press, and again after the skin's ticks while held.
    var held = tested.input(layout.arrows().area(.down).middle(), true);
    held.ticks = 1;
    _ = tested.pass(held);
    try std.testing.expectEqual(1, screen.list.rows.first);
    _ = tested.pass(held);
    try std.testing.expectEqual(1, screen.list.rows.first);
    held.ticks = 7;
    _ = tested.pass(held);
    try std.testing.expectEqual(2, screen.list.rows.first);
    // The row a box stands on is the one shown there.
    held = tested.input(.{ 0, 0 }, false);
    _ = tested.pass(held);
    try std.testing.expectEqual(null, tested.clickIn(layout.line(0).box()));
    try std.testing.expectEqual(Value{ .boolean = false }, tested.recorder.values[2].?);
    // The wheel scrolls as far as the list goes, and a held key a row.
    held.wheel = -5;
    _ = tested.pass(held);
    try std.testing.expectEqual(4, screen.list.rows.first);
    held.wheel = 0;
    held.scroll = .up;
    held.ticks = 20;
    _ = tested.pass(held);
    try std.testing.expectEqual(3, screen.list.rows.first);
    // A page whose rows all show has no arrows for the pointer to find.
    var short: Tested = .{ .recorder = .{ .page = .{ .title = "SHORT", .rows = &page_module.test_rows } } };
    short.open();
    try std.testing.expectEqual(null, short.screen.itemAt(short.placing, &.{}, layout.arrows().area(.down).middle()));
}
