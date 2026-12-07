//! The screen that shows a page (`page.zig`) in a panel of a template and sets its values. The
//! page's sections stand one under the other. A section that scrolls is a framed list with the
//! arrows that scroll it: its rows flow into the room the other sections leave, as many as fit, in
//! a second column where the panel is wide enough, and the arrows show only while there are rows
//! to scroll to. The other sections show all their rows. Under them stands a note about the row
//! under the pointer, where the page has any. A change is kept in the store at once.
//!
//! A section can keep room for a panel the game draws itself (`page.Panel`). The screen gives the
//! game its area, finds the pointer on it, and tells the game about a press there, but draws
//! nothing in it, and leaves the mouse's wheel to it while the pointer is over it.
//!
//! The game draws what stands round the page, such as a title and buttons, and gives the buttons'
//! places as `extras`, which the pointer finds with the page's own items.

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
const text = @import("text.zig");
const Ref = text.Ref;
const widgets = @import("widgets.zig");
const Line = widgets.Line;

pub const max_rows = page_module.max_options;
const max_sections = page_module.max_sections;

/// The character a backspace types, which takes the last character off a line.
pub const backspace = 8;

/// What a preset row shows while the rows match no preset, and what stands on its line while a
/// change waits for the next start.
pub const custom: Ref = .of("ui.custom", "CUSTOM");
pub const restart_to_apply: Ref = .of("ui.restart_to_apply", "RESTART TO APPLY");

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

    /// Nothing typed, for a screen whose page has no text to type.
    pub const none: Typed = .{ .context = undefined, .vtable = &.{ .pop = noCharacter, .clear = nothingToClear } };

    fn noCharacter(_: *anyopaque) ?u8 {
        return null;
    }

    fn nothingToClear(_: *anyopaque) void {}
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

/// Where the screen stands: the skin its rows are drawn with, the panel of the solved template
/// that it fills, and where its words come from.
pub const Placing = struct {
    skin: *const Skin,
    solved: layout_module.Solved,
    panel: usize,
    text: text.Source = .english,
};

/// What a layout is made for: how many rows each section lays out, or lines for a grid, and
/// whether the page has a note under it.
pub const Shape = struct {
    sections: []const page_module.Section = &.{.{}},
    rows: [max_sections]u8 = @splat(0),
    noted: bool = true,

    /// A page of one list of `count` rows, with a note.
    pub fn list(count: usize) Shape {
        var shape: Shape = .{};
        shape.rows[0] = @intCast(@min(count, max_rows));
        return shape;
    }
};

/// How a page lies in its panel.
pub const Layout = struct {
    skin: *const Skin,
    /// The page's whole panel, which a panel section is as wide as.
    panel: Area,
    /// The frame of the section that scrolls, and which section that is, if any.
    frame: Area,
    scrolling: ?u8,
    columns: u8,
    /// The rows a column of the list holds, and the rows each of its columns shows.
    per_column: u8,
    column_rows: u8,
    column_width: i32,
    /// Where each section starts, from the top, how tall it is, and where the rows of those that
    /// don't scroll start, across.
    tops: [max_sections]i32,
    heights: [max_sections]i32,
    left: i32,
    /// Where the note is written: its middle, and its lines.
    note_at: [2]i32,
    note_lines: draw.Lines,

    pub fn of(placing: Placing, shape: Shape) Layout {
        const skin = placing.skin;
        const panel = placing.solved.areas[placing.panel];
        const width = @max(skin.row.width, panel.width - skin.list.arrows_room);
        // The sections that don't scroll take their rows' room first, and the list what is left.
        var scrolling: ?u8 = null;
        var most_columns: i32 = 1;
        var fixed: i32 = 0;
        var filled: i32 = 0;
        for (shape.sections, 0..) |section, at| {
            if (section.scrolls) {
                scrolling = @intCast(at);
                most_columns = @max(1, section.most_columns);
            } else fixed += sectionHeight(skin, section, shape.rows[at]);
            if (section.scrolls or section.panel != null or shape.rows[at] > 0) filled += 1;
        }
        const gaps = @max(0, filled - 1) * skin.row.section_gap;
        const note: i32 = if (shape.noted) skin.noteRoom() else 0;
        const left_over = panel.height - fixed - gaps - note;
        const per_column = skin.rowsIn(left_over);
        // Where no section scrolls, a panel that fills takes the room left over.
        var filling: ?usize = null;
        if (scrolling == null) for (shape.sections, 0..) |section, at| {
            const own = section.panel orelse continue;
            if (own.fills) {
                filling = at;
                break;
            }
        };
        const rows: i32 = @max(1, if (scrolling) |at| shape.rows[at] else 0);
        // No more columns than the rows need, and no more rows in a column than the page has.
        const columns = std.math.clamp(@divTrunc(rows + per_column - 1, per_column), 1, @min(most_columns, @max(1, @divTrunc(width, skin.row.width))));
        const column_rows = @min(per_column, @divTrunc(rows + columns - 1, columns));
        var tops: [max_sections]i32 = @splat(panel.y);
        var heights: [max_sections]i32 = @splat(0);
        var frame: Area = .{ .x = panel.x, .y = panel.y, .width = width, .height = 0 };
        var y = panel.y;
        var bottom = panel.y;
        for (shape.sections, 0..) |section, at| {
            tops[at] = y;
            var height = if (section.scrolls) skin.frameHeight(column_rows) else sectionHeight(skin, section, shape.rows[at]);
            if (filling == at) height += @max(0, left_over);
            heights[at] = height;
            if (section.scrolls) frame = .{ .x = panel.x, .y = y, .width = width, .height = height };
            if (height == 0) continue;
            bottom = y + height;
            y = bottom + skin.row.section_gap;
        }
        return .{
            .skin = skin,
            .panel = panel,
            .frame = frame,
            .scrolling = scrolling,
            .columns = @intCast(columns),
            .per_column = @intCast(@min(per_column, max_rows)),
            .column_rows = @intCast(@min(column_rows, max_rows)),
            .column_width = @divTrunc(width, columns),
            .tops = tops,
            .heights = heights,
            .left = panel.x + @divTrunc(width - skin.row.width, 2),
            .note_at = .{ panel.x + @divTrunc(panel.width, 2), bottom + skin.note.gap },
            .note_lines = .{ .width = width, .height = skin.note.line_height, .most = skin.note.lines },
        };
    }

    /// How tall a section that doesn't scroll is: its panel's height, or its rows', or a grid's
    /// lines' and its headings'.
    fn sectionHeight(skin: *const Skin, section: page_module.Section, rows: u8) i32 {
        if (section.panel) |panel| return panel.height;
        if (rows == 0) return 0;
        return headingRoom(skin, section) + skin.sectionHeight(rows);
    }

    /// The room a grid's headings take over its lines: a line of the note's, where it has any.
    fn headingRoom(skin: *const Skin, section: page_module.Section) i32 {
        const grid = section.grid orelse return 0;
        for (grid.columns) |column| if (!column.heading.isNone()) return skin.note.line_height;
        return 0;
    }

    /// The area of the panel section `section`, as wide as the page.
    pub fn panelOf(layout: Layout, section: usize) Area {
        return .{ .x = layout.panel.x, .y = layout.tops[section], .width = layout.panel.width, .height = layout.heights[section] };
    }

    /// The line of the grid `section`'s row in `column` on its line `place`, from the top.
    pub fn gridLine(layout: Layout, section: page_module.Section, at: usize, column: usize, place: usize) Line {
        const skin = layout.skin;
        const y = skin.firstLine(layout.tops[at]) + headingRoom(skin, section) + @as(i32, @intCast(place)) * skin.pitch();
        return .endingAt(skin, layout.left + section.grid.?.columns[column].edge, y);
    }

    /// Where the heading of the grid `section`'s `column` is written: over its controls, at the
    /// top of the section.
    pub fn gridHeadingAt(layout: Layout, section: page_module.Section, at: usize, column: usize) [2]i32 {
        return .{ layout.left + section.grid.?.columns[column].edge + layout.skin.check.from, layout.tops[at] };
    }

    /// The rows the list shows at once.
    pub fn shown(layout: Layout) u8 {
        return @intCast(@min(@as(u16, layout.columns) * layout.per_column, max_rows));
    }

    /// The line of the list's row shown `place`th: down the first column, then down the next.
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

    /// The line of the row `place`th from the top of `section`, which doesn't scroll.
    pub fn lineIn(layout: Layout, section: usize, place: usize) Line {
        const skin = layout.skin;
        return .{ .skin = skin, .left = layout.left, .y = skin.firstLine(layout.tops[section]) + @as(i32, @intCast(place)) * skin.pitch() };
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
    /// A panel the game draws, by its section.
    panel: u8,

    pub const Stepped = struct { row: u8, step: Step };

    /// The row it is on; none for an arrow of the list, an extra or a panel.
    pub fn row(item: Item) ?usize {
        return switch (item) {
            .extra, .scroll, .panel => null,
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
    /// A panel the game draws was pressed.
    panel: PanelPress,
};

/// A press on a panel the game draws: its section, and where the pointer is, in the units the
/// panel is drawn in, as its area is (`PageScreen.panelArea`).
pub const PanelPress = struct {
    section: u8,
    at: [2]i32,
};

/// Where a row stands: on a line of its own, or as a check box beside a line.
const Place = union(enum) {
    line: Line,
    beside: Line,
};

/// A page as it lies in a panel for a pass: the layout, where each row stands, if it shows, and
/// the list as the layout shows it.
const Arranged = struct {
    layout: Layout,
    list: List,
    places: [max_rows]?Place,
};

/// Where the words of a row's value come from: the row itself, the line the store wrote, or a
/// reference the store gave.
const Said = union(enum) { row, line, ref: Ref };

pub const PageScreen = struct {
    page: Page = .{ .title = .none, .rows = &.{} },
    /// The values, and as the screen opened, which `cancel` puts back; a text row's are its
    /// lines, in `texts` and `kept_texts` (`valueOf`).
    values: [max_rows]Value = undefined,
    kept: [max_rows]Value = undefined,
    texts: [max_rows]page_module.Text = undefined,
    kept_texts: [max_rows]page_module.Text = undefined,
    /// What the store says of each row: whether it can be changed, and the words of its value,
    /// which for a row that isn't a text's are in `texts` where the store wrote them.
    states: [max_rows]page_module.State = @splat(.usable),
    said: [max_rows]Said = @splat(.row),
    /// Whether a value waits for the next start.
    waiting: bool = false,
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
        screen.* = .{ .page = page, .list = .of(0, 1, ticks, 0) };
        for (page.rows, 0..) |row, at| {
            screen.values[at] = row.default;
            if (row.control == .text) screen.texts[at].set(row.default.text);
        }
        screen.read(store);
        screen.kept = screen.values;
        screen.kept_texts = screen.texts;
    }

    /// Reads from `store` what it says of each row: its value, which something else may have
    /// changed, whether it can be changed, the words of its value, and whether it waits for the
    /// next start. A text being typed keeps its line.
    fn read(screen: *PageScreen, store: Store) void {
        screen.waiting = false;
        for (screen.page.rows, 0..) |row, at| {
            if (!row.control.hasValue()) continue;
            screen.states[at] = store.state(row.key);
            screen.waiting = screen.waiting or store.waits(row.key);
            if (row.control == .text) {
                if (screen.typing == null or screen.typing.? != at) if (store.get(row.key)) |value| screen.texts[at].set(value.text);
                continue;
            }
            if (store.get(row.key)) |value| screen.values[at] = value;
            var buffer: [page_module.text_room]u8 = undefined;
            screen.said[at] = if (store.words(row.key, screen.values[at], &buffer)) |ref| switch (ref) {
                .words => |written| said: {
                    screen.texts[at].set(written);
                    break :said .line;
                },
                .none, .string, .named, .fallback => .{ .ref = ref },
            } else .row;
        }
    }

    /// The value of row `at`.
    pub fn valueOf(screen: *const PageScreen, at: usize) Value {
        return if (screen.page.rows[at].control == .text) .{ .text = screen.texts[at].slice() } else screen.values[at];
    }

    /// Whether a text is being typed, which takes what the keyboard types.
    pub fn takesText(screen: *const PageScreen) bool {
        return screen.typing != null;
    }

    /// Whether row `at` is laid out: not one the page keeps off the screen, or the store hides.
    fn laidOut(screen: *const PageScreen, at: usize) bool {
        return screen.page.rows[at].shown and screen.states[at] != .hidden;
    }

    /// Whether row `at` can be changed: its store lets it, and the rows it needs hold what it
    /// needs of them and can be changed themselves.
    pub fn usable(screen: *const PageScreen, at: usize) bool {
        return screen.usableWithin(at, max_rows);
    }

    fn usableWithin(screen: *const PageScreen, at: usize, depth: usize) bool {
        if (screen.states[at] != .usable) return false;
        // Rows that need each other in a ring can't be changed.
        if (depth == 0) return false;
        for (screen.page.rows[at].requires) |needed| {
            const other = screen.page.find(needed.key) orelse return false;
            if (!screen.usableWithin(other, depth - 1)) return false;
            if (screen.valueOf(other).eql(needed.value) == needed.differs) return false;
        }
        return true;
    }

    /// The preset the rows match, by its place: every row it names holds its value.
    pub fn preset(screen: *const PageScreen) ?usize {
        presets: for (screen.page.presets, 0..) |each, at| {
            for (each.values) |named| {
                const row = screen.page.find(named.key) orelse continue :presets;
                if (!screen.valueOf(row).eql(named.value)) continue :presets;
            }
            return at;
        }
        return null;
    }

    /// What the layout is made for: the rows each section lays out, and a note where a row has
    /// one.
    fn shape(screen: *const PageScreen) Shape {
        var made: Shape = .{ .sections = screen.page.sections, .noted = false };
        var columns: [max_sections]?u8 = @splat(null);
        for (screen.page.rows, 0..) |row, at| {
            if (!row.description.isNone()) made.noted = true;
            if (!screen.laidOut(at) or row.beside or row.at != null) continue;
            if (!startsLine(&columns, row)) continue;
            made.rows[row.section] += 1;
        }
        return made;
    }

    /// Whether `row` starts a new line of its section: unless its column is past the one of the
    /// row laid out before it there (`Row.column`). `columns` keeps each section's last column.
    fn startsLine(columns: *[max_sections]?u8, row: Row) bool {
        defer columns[row.section] = row.column;
        const last = columns[row.section] orelse return true;
        return row.column <= last;
    }

    /// The page as it lies in `placing`: the list showing as many rows as it has room for,
    /// scrolling as the skin says, and each row where it stands.
    fn arrange(screen: *const PageScreen, placing: Placing) Arranged {
        const made = screen.shape();
        const layout: Layout = .of(placing, made);
        var list = screen.list;
        list.rows.count = if (layout.scrolling) |at| made.rows[at] else 0;
        list = list.showing(layout.shown());
        list.wait = layout.skin.list.scroll_ticks;
        var arranged: Arranged = .{ .layout = layout, .list = list, .places = @splat(null) };
        var lines: [max_sections]u8 = @splat(0);
        var besides: [max_sections]u8 = @splat(0);
        var columns: [max_sections]?u8 = @splat(null);
        for (screen.page.rows, 0..) |row, at| {
            if (!screen.laidOut(at)) continue;
            const section = row.section;
            const scrolls = layout.scrolling == section;
            const kind = screen.page.sections[section];
            if (kind.grid != null and !row.beside and row.at == null) {
                if (startsLine(&columns, row)) lines[section] += 1;
                arranged.places[at] = .{ .line = layout.gridLine(kind, section, row.column, lines[section] - 1) };
                continue;
            }
            if (row.at) |own| {
                arranged.places[at] = if (row.beside) .{ .beside = .{ .skin = layout.skin, .left = own[0], .y = own[1] } } else .{ .line = .endingAt(layout.skin, own[0], own[1]) };
                continue;
            }
            if (row.beside) {
                if (!scrolls) arranged.places[at] = .{ .beside = layout.lineIn(section, besides[section]) };
                besides[section] += 1;
                continue;
            }
            if (!scrolls) {
                arranged.places[at] = .{ .line = layout.lineIn(section, lines[section]) };
            } else if (list.place(lines[section])) |place| {
                arranged.places[at] = .{ .line = layout.line(place) };
            }
            lines[section] += 1;
        }
        return arranged;
    }

    /// A pass of the screen: what it ends in, where the game goes by it. `extras` are places on
    /// the template's design that the pointer finds before the page's items.
    pub fn pass(screen: *PageScreen, input: Input, store: Store, placing: Placing, extras: []const Area) ?Outcome {
        screen.read(store);
        var arranged = screen.arrange(placing);
        screen.list = arranged.list;
        const skin = arranged.layout.skin;
        if (screen.typing) |row| if (screen.typeText(row, input, store, skin)) return null;
        if (input.escape) return .escape;
        // A knob held follows the pointer, wherever it goes, until the button is up.
        if (screen.dragged) |row| {
            if (input.down) {
                screen.slide(row, input, store, placing, arranged);
                return null;
            }
            screen.dragged = null;
        }
        var down = input.down;
        if (down and screen.held) down = false else screen.held = false;
        screen.lit = null;
        // The wheel over a panel is the game's.
        const over_panel = screen.panelIn(arranged.layout, placing.solved.point(input.pointer)) != null;
        screen.list.scrollBy(if (over_panel) 0 else input.wheel, input.scroll, input.ticks);
        if (screen.list.rows.first != arranged.list.rows.first) arranged = screen.arrange(placing);
        const under = screen.itemIn(arranged, placing, extras, input.pointer) orelse return null;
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
            .step => |stepped| screen.step(stepped, store),
            .slide => |row| {
                screen.dragged = row;
                screen.slide(row, input, store, placing, arranged);
            },
            .text => |row| screen.startTyping(row, input, skin),
            .panel => |section| return .{ .panel = .{ .section = section, .at = placing.solved.point(input.pointer) } },
        }
        // The store has the last word on a value it was given, such as one of a group of which
        // only one is on.
        screen.read(store);
        return null;
    }

    /// An arrow of a row: the next preset's values for a preset's row, the store's next value for
    /// a row it steps, and the row's own next value for the others.
    fn step(screen: *PageScreen, stepped: Item.Stepped, store: Store) void {
        const row = screen.page.rows[stepped.row];
        switch (row.control) {
            .preset => {
                const presets = screen.page.presets;
                const next = presets[page_module.steppedIndex(screen.preset(), presets.len, stepped.step)];
                for (next.values) |named| if (screen.page.find(named.key)) |at| screen.change(at, named.value, store);
            },
            .stepped => screen.change(stepped.row, store.step(row.key, screen.values[stepped.row], stepped.step), store),
            .toggle, .choice, .number, .slider, .text, .heading => screen.change(stepped.row, row.stepped(screen.values[stepped.row], stepped.step), store),
        }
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
            const line = &screen.texts[row];
            if (character == backspace) {
                line.len -|= 1;
            } else if (line.len < line.bytes.len) {
                line.bytes[line.len] = character;
                line.len += 1;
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
        if (!row.control.hasValue() or screen.valueOf(at).eql(value)) return;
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
    fn slide(screen: *PageScreen, row: u8, input: Input, store: Store, placing: Placing, arranged: Arranged) void {
        const line = switch (arranged.places[row] orelse return) {
            .line => |line| line,
            .beside => return,
        };
        const along = line.slider().held(placing.solved.point(input.pointer)[0]);
        screen.change(row, screen.page.rows[row].atAlong(along, arranged.layout.skin.slider.travel), store);
    }

    /// The layout of the page in `placing`.
    pub fn layoutIn(screen: *const PageScreen, placing: Placing) Layout {
        return .of(placing, screen.shape());
    }

    /// The line row `at` stands on in `placing`, or stands beside; null while it doesn't show.
    pub fn lineOf(screen: *const PageScreen, placing: Placing, at: usize) ?Line {
        return switch (screen.arrange(placing).places[at] orelse return null) {
            .line, .beside => |line| line,
        };
    }

    /// The area of the panel `name` in `placing`, in the units it is drawn in; null for a name the
    /// page has no panel by.
    pub fn panelArea(screen: *const PageScreen, placing: Placing, name: []const u8) ?Area {
        const section = screen.page.findPanel(name) orelse return null;
        return screen.layoutIn(placing).panelOf(section);
    }

    /// The panel section at `at`, in the units the panel is drawn in.
    fn panelIn(screen: *const PageScreen, layout: Layout, at: [2]i32) ?u8 {
        for (screen.page.sections, 0..) |section, index| {
            if (section.panel == null) continue;
            if (layout.panelOf(index).holds(at)) return @intCast(index);
        }
        return null;
    }

    /// What the pointer finds at `at` of the template's design: the extras, then the page's items.
    pub fn itemAt(screen: *const PageScreen, placing: Placing, extras: []const Area, at: [2]i32) ?Item {
        return screen.itemIn(screen.arrange(placing), placing, extras, at);
    }

    fn itemIn(screen: *const PageScreen, arranged: Arranged, placing: Placing, extras: []const Area, at: [2]i32) ?Item {
        for (extras, 0..) |extra, index| if (extra.holds(at)) return .{ .extra = index };
        const inside = placing.solved.point(at);
        if (arranged.list.scrolls()) if (arranged.layout.arrows().itemAt(inside)) |way| return .{ .scroll = way };
        for (screen.page.rows, 0..) |row, index| {
            const place = arranged.places[index] orelse continue;
            if (!screen.usable(index)) continue;
            const on: u8 = @intCast(index);
            switch (place) {
                .beside => |line| if (line.besideAs(row.box).area().holds(inside)) return .{ .check = on },
                .line => |line| switch (row.control) {
                    .toggle => if (line.box().holds(inside)) return .{ .check = on },
                    .choice, .number, .stepped, .preset => if (line.arrowAt(inside)) |way| return .{ .step = .{ .row = on, .step = way } },
                    .slider => if (line.slider().reach().holds(inside)) return .{ .slide = on },
                    .text => if (line.textBox().holds(inside)) return .{ .text = on },
                    .heading => {},
                },
            }
        }
        if (screen.panelIn(arranged.layout, inside)) |section| return .{ .panel = section };
        return null;
    }

    /// The words of the value of row `at`, written in `words` where they are made up.
    fn valueWords(screen: *const PageScreen, at: usize, source: text.Source, words: *[page_module.number_words]u8) []const u8 {
        const row = screen.page.rows[at];
        if (row.control == .preset) return source.words(if (screen.preset()) |matched| screen.page.presets[matched].label else custom);
        return switch (screen.said[at]) {
            .row => source.words(row.words(screen.valueOf(at), words)),
            .line => screen.texts[at].slice(),
            .ref => |ref| source.words(ref),
        };
    }

    /// What row `at` shows: its label, and its check box or its value, written in `words`,
    /// dimmed where it can't be changed. A slider's knob has `travel` to move along.
    fn shownRow(screen: *const PageScreen, at: usize, source: text.Source, travel: i32, words: *[page_module.number_words]u8) widgets.Shown {
        const row = screen.page.rows[at];
        const value = screen.valueOf(at);
        return .{
            .label = source.words(row.label),
            .usable = screen.usable(at),
            .control = switch (row.control) {
                .toggle => .{ .check = value == .boolean and value.boolean },
                .choice, .number, .stepped, .preset => .{ .choice = screen.valueWords(at, source, words) },
                .slider => .{ .slider = .{ .along = row.along(value, travel), .words = screen.valueWords(at, source, words) } },
                .text => .{ .text = .{ .words = value.text, .cursor = if (screen.typing != null and screen.typing.? == at) screen.cursor_shown else null } },
                .heading => .heading,
            },
        };
    }

    /// The page: the list in its frame and the other sections' rows, the item under the pointer
    /// lit, the list's arrows while it scrolls, the notice on a preset's line while a change
    /// waits for the next start, and the note of the row under the pointer. `surface` draws in
    /// the panel's own units.
    pub fn paint(screen: *const PageScreen, surface: Surface, placing: Placing) draw.Error!void {
        const arranged = screen.arrange(placing);
        const layout = arranged.layout;
        const source = placing.text;
        if (layout.scrolling != null) surface.box(layout.frame);
        for (screen.page.rows, 0..) |row, at| {
            const place = arranged.places[at] orelse continue;
            var words: [page_module.number_words]u8 = undefined;
            var shown = screen.shownRow(at, source, layout.skin.slider.travel, &words);
            // A grid's column with a heading shows that once, in place of its rows' labels.
            if (screen.page.sections[row.section].grid) |grid| if (!grid.columns[row.column].heading.isNone()) {
                shown.label = "";
            };
            switch (place) {
                .beside => |line| try line.besideAs(row.box).paint(surface, shown.label, shown.control.check, shown.usable),
                .line => |line| {
                    try line.paint(surface, shown);
                    if (row.control == .preset and screen.waiting) try surface.text(.small, .{ line.right(), line.y }, source.words(restart_to_apply), .notice, .right);
                },
            }
        }
        for (screen.page.sections, 0..) |section, at| {
            const grid = section.grid orelse continue;
            if (layout.heights[at] == 0) continue;
            for (grid.columns, 0..) |column, index| {
                if (column.heading.isNone()) continue;
                try surface.text(.small, layout.gridHeadingAt(section, at, index), source.words(column.heading), .plain, .left);
            }
        }
        var lit_arrow: ?Arrow = null;
        if (screen.lit) |item| switch (item) {
            .scroll => |way| lit_arrow = way,
            .step => |stepped| if (arranged.places[stepped.row]) |place| switch (place) {
                .line => |line| try line.paintLit(surface, stepped.step),
                .beside => {},
            },
            .extra, .check, .slide, .text, .panel => {},
        };
        if (arranged.list.scrolls()) try layout.arrows().paint(surface, lit_arrow);
        if (screen.lit) |item| if (item.row()) |row| {
            try surface.wrapped(.small, layout.note_at, source.words(screen.page.rows[row].description), .plain, .centre, layout.note_lines);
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

    /// The line of row `at`, which shows.
    fn line(tested: *Tested, at: usize) Line {
        return tested.screen.lineOf(tested.placing, at).?;
    }
};

test Layout {
    // Three rows in a panel with room for six: the frame is as tall as its rows.
    const few: Layout = .of(testPlacing(1), .list(3));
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
    const many: Layout = .of(testPlacing(1), .list(10));
    try std.testing.expectEqual(6, many.shown());
    try std.testing.expectEqual(11 + 5 * 24 + 20, many.frame.height);
    try std.testing.expect(many.frame.bottom() + 40 <= 300);
    try std.testing.expectEqual([2]i32{ 573, 100 }, many.arrows().pair.at);
    // At half the size the panel holds more rows, and a second column where the rows need one.
    const large: Layout = .of(testPlacing(0.5), .list(10));
    try std.testing.expectEqual(1, large.columns);
    try std.testing.expectEqual(14, large.shown());
    const wide: Layout = .of(testPlacing(0.5), .list(20));
    try std.testing.expectEqual(2, wide.columns);
    try std.testing.expectEqual(10, wide.column_rows);
    try std.testing.expectEqual(wide.line(0).y, wide.line(10).y);
    try std.testing.expectEqual(wide.line(0).left + wide.column_width, wide.line(10).left);
}

test "the screen shows a page, and keeps each change at once" {
    const extras = [_]Area{.{ .x = 200, .y = 420, .width = 100, .height = 15 }};
    var tested: Tested = .{ .recorder = .{ .page = .{ .title = .{ .words = "WINGMEN" }, .rows = &page_module.test_rows } }, .extras = &extras };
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
    var tested: Tested = .{ .recorder = .{ .page = .{ .title = .{ .words = "WINGMEN" }, .rows = &page_module.test_rows } }, .placing = testPlacing(0.5) };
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
        .{ .key = "", .label = .{ .words = "COMBAT" }, .default = .{ .boolean = false }, .control = .heading },
        page_module.test_rows[0],
    };
    var tested: Tested = .{ .recorder = .{ .page = .{ .title = .{ .words = "WINGMEN" }, .rows = &rows } } };
    tested.open();
    var words: [page_module.number_words]u8 = undefined;
    try std.testing.expectEqual(widgets.Control.heading, tested.screen.shownRow(0, .english, 100, &words).control);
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
    const rows = [_]Row{.{ .key = "range", .label = .{ .words = "RANGE" }, .default = .{ .number = 1000 }, .control = .{ .slider = .{ .min = 0, .max = 5000, .step = 100 } } }};
    var tested: Tested = .{ .recorder = .{ .page = .{ .title = .{ .words = "RADAR" }, .rows = &rows } } };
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
        .{ .key = "callsign", .label = .{ .words = "CALL SIGN" }, .default = .{ .text = "Viper" }, .control = .text },
        page_module.test_rows[0],
    };
    var tested: Tested = .{ .recorder = .{ .page = .{ .title = .{ .words = "PILOT" }, .rows = &rows } } };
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
    var tested: Tested = .{ .recorder = .{ .page = .{ .title = .{ .words = "LONG" }, .rows = &rows } } };
    tested.open();
    const screen = &tested.screen;
    const layout: Layout = .of(tested.placing, .list(rows.len));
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
    var short: Tested = .{ .recorder = .{ .page = .{ .title = .{ .words = "SHORT" }, .rows = &page_module.test_rows } } };
    short.open();
    try std.testing.expectEqual(null, short.screen.itemAt(short.placing, &.{}, layout.arrows().area(.down).middle()));
}

/// A page in three sections, as a game's own settings have them: a preset's row, a list that
/// scrolls, and rows under it with a check box beside the first.
const sectioned = struct {
    const sections = [_]page_module.Section{ .{ .scrolls = false }, .{}, .{ .scrolls = false } };
    const rows = [_]Row{
        .{ .key = "", .label = .{ .words = "LOOK" }, .default = .{ .boolean = false }, .control = .preset },
        .{ .key = "lighting", .label = .{ .words = "LIGHTING" }, .default = .{ .boolean = true }, .control = .toggle, .section = 1 },
        .{ .key = "shadows", .label = .{ .words = "SHADOWS" }, .default = .{ .boolean = true }, .control = .toggle, .section = 1, .requires = &.{.on("lighting")} },
        .{ .key = "soft", .label = .{ .words = "SOFT SHADOWS" }, .default = .{ .boolean = false }, .control = .toggle, .section = 1, .requires = &.{.on("shadows")} },
        .{ .key = "base", .label = .{ .words = "BASE" }, .default = .{ .boolean = false }, .control = .toggle, .section = 1, .shown = false },
        .{ .key = "size", .label = .{ .words = "SIZE" }, .default = .{ .number = 100 }, .control = .stepped, .section = 2 },
        .{ .key = "fullscreen", .label = .{ .words = "FULL SCREEN" }, .default = .{ .boolean = false }, .control = .toggle, .section = 2, .beside = true },
        .{ .key = "gamma", .label = .{ .words = "GAMMA" }, .default = .{ .number = 1 }, .control = .{ .slider = .{ .min = 0, .max = 2, .step = 1 } }, .section = 2 },
    };
    const presets = [_]page_module.Preset{
        .{ .name = "plain", .label = .{ .words = "PLAIN" }, .values = &.{ .{ .key = "base", .value = .{ .boolean = true } }, .{ .key = "lighting", .value = .{ .boolean = false } }, .{ .key = "shadows", .value = .{ .boolean = false } } } },
        .{ .name = "fine", .label = .{ .words = "FINE" }, .values = &.{ .{ .key = "base", .value = .{ .boolean = false } }, .{ .key = "lighting", .value = .{ .boolean = true } }, .{ .key = "shadows", .value = .{ .boolean = true } } } },
    };
    const page: Page = .{ .title = .{ .words = "VIDEO" }, .rows = &rows, .sections = &sections, .presets = &presets };

    /// A store over a recorder, which also hides the gamma, steps the size by halves, writes it
    /// out, and says the base waits for the next start.
    const Machine = struct {
        recorder: page_module.Recorder = .{ .page = page },
        gamma: bool = true,

        fn store(machine: *Machine) Store {
            return .{ .context = machine, .vtable = &.{ .get = get, .set = set, .state = state, .waits = waits, .step = step, .words = words } };
        }

        fn from(context: *anyopaque) *Machine {
            return @ptrCast(@alignCast(context));
        }

        fn get(context: *anyopaque, key: []const u8) ?Value {
            return from(context).recorder.store().get(key);
        }

        fn set(context: *anyopaque, key: []const u8, value: Value) void {
            from(context).recorder.store().set(key, value);
        }

        fn state(context: *anyopaque, key: []const u8) page_module.State {
            return if (std.mem.eql(u8, key, "gamma") and !from(context).gamma) .hidden else .usable;
        }

        fn waits(context: *anyopaque, key: []const u8) bool {
            const kept = get(context, key) orelse return false;
            return std.mem.eql(u8, key, "base") and kept.boolean;
        }

        fn step(_: *anyopaque, _: []const u8, current: Value, by: Step) Value {
            return .{ .number = switch (by) {
                .on => current.number / 2,
                .back => current.number * 2,
            } };
        }

        fn words(_: *anyopaque, key: []const u8, value: Value, buffer: *[page_module.text_room]u8) ?Ref {
            if (!std.mem.eql(u8, key, "size")) return null;
            return .{ .words = std.mem.print(buffer, "{d}%", .{value.number}) catch "" };
        }
    };
};

test "a page's sections stand one under the other, the list between them" {
    try std.testing.expectEqual(null, sectioned.page.problem());
    var machine: sectioned.Machine = .{};
    var screen: PageScreen = .{};
    screen.open(sectioned.page, machine.store(), 0);
    const placing = testPlacing(1);
    const layout = screen.layoutIn(placing);
    // The preset's row at the panel's top, the list's frame a gap under it, and the last
    // section a gap under the frame. The list has room for what the others leave, and is as
    // tall as its three rows: the row kept off the screen takes none.
    try std.testing.expectEqual(101, screen.lineOf(placing, 0).?.y);
    try std.testing.expectEqual(Area{ .x = 40, .y = 128, .width = 528, .height = 79 }, layout.frame);
    try std.testing.expectEqual(135, screen.lineOf(placing, 1).?.y);
    try std.testing.expectEqual(null, screen.lineOf(placing, 4));
    try std.testing.expectEqual(216, screen.lineOf(placing, 5).?.y);
    try std.testing.expectEqual(240, screen.lineOf(placing, 7).?.y);
    // The check box stands beside the first row of its section, at the row's left.
    const beside = screen.lineOf(placing, 6).?;
    try std.testing.expectEqual(Area{ .x = 104, .y = 216, .width = 16, .height = 16 }, beside.beside().area());
    try std.testing.expectEqual(Item{ .check = 6 }, screen.itemAt(placing, &.{}, beside.beside().area().middle()).?);
    // No row has a description, so no room is kept for a note.
    try std.testing.expect(!screen.shape().noted);
    // A row the store hides takes no line.
    machine.gamma = false;
    screen.open(sectioned.page, machine.store(), 0);
    try std.testing.expectEqual(null, screen.lineOf(placing, 7));
}

test "a preset sets its rows, and a row is dimmed without the rows it needs" {
    var machine: sectioned.Machine = .{};
    var screen: PageScreen = .{};
    var queue: TestTyped = .{};
    const store = machine.store();
    const placing = testPlacing(1);
    screen.open(sectioned.page, store, 0);
    const click = struct {
        fn at(tested: *PageScreen, typed: Typed, kept: Store, placed: Placing, point: [2]i32) void {
            _ = tested.pass(.{ .pointer = point, .typed = typed }, kept, placed, &.{});
            _ = tested.pass(.{ .pointer = point, .down = true, .typed = typed }, kept, placed, &.{});
        }
    }.at;
    var words: [page_module.number_words]u8 = undefined;
    // The defaults match FINE. Its arrow on sets PLAIN's values, the row off the screen too,
    // which waits for the next start.
    try std.testing.expectEqual(1, screen.preset().?);
    try std.testing.expect(!screen.waiting);
    click(&screen, queue.typed(), store, placing, screen.lineOf(placing, 0).?.arrow(.on).middle());
    try std.testing.expectEqual(0, screen.preset().?);
    try std.testing.expectEqual(Value{ .boolean = true }, machine.recorder.values[4].?);
    try std.testing.expectEqual(Value{ .boolean = false }, machine.recorder.values[1].?);
    try std.testing.expectEqualStrings("PLAIN", screen.valueWords(0, .english, &words));
    _ = screen.pass(.{ .typed = queue.typed() }, store, placing, &.{});
    try std.testing.expect(screen.waiting);
    // Without the lighting, the shadows can't be changed, nor what needs them: the pointer finds
    // nothing on their boxes, and they are drawn dimmed.
    try std.testing.expect(!screen.usable(2) and !screen.usable(3));
    try std.testing.expectEqual(null, screen.itemAt(placing, &.{}, screen.lineOf(placing, 2).?.box().middle()));
    try std.testing.expect(!screen.shownRow(2, .english, 100, &words).usable);
    // The lighting back on, the rows match no preset: CUSTOM. The preset's arrow back sets the
    // last one.
    click(&screen, queue.typed(), store, placing, screen.lineOf(placing, 1).?.box().middle());
    try std.testing.expect(screen.usable(2) and !screen.usable(3));
    try std.testing.expectEqual(null, screen.preset());
    try std.testing.expectEqualStrings("CUSTOM", screen.valueWords(0, .english, &words));
    click(&screen, queue.typed(), store, placing, screen.lineOf(placing, 0).?.arrow(.back).middle());
    try std.testing.expectEqual(1, screen.preset().?);
    // The store steps a row of its own, and writes its value out.
    click(&screen, queue.typed(), store, placing, screen.lineOf(placing, 5).?.arrow(.on).middle());
    try std.testing.expectEqual(Value{ .number = 50 }, machine.recorder.values[5].?);
    _ = screen.pass(.{ .typed = queue.typed() }, store, placing, &.{});
    try std.testing.expectEqualStrings("50%", screen.valueWords(5, .english, &words));
    // `cancel` puts every row back, the one off the screen too.
    screen.cancel(store);
    try std.testing.expectEqual(Value{ .boolean = false }, machine.recorder.values[4].?);
    try std.testing.expectEqual(Value{ .number = 100 }, machine.recorder.values[5].?);
}

test "a panel the game draws takes its room, and the game its presses and the wheel" {
    const rows = comptime blk: {
        var made: [8]Row = undefined;
        for (&made, 0..) |*row, at| row.* = .{ .key = &[_]u8{'a' + at}, .label = .{ .words = "ROW" }, .default = .{ .boolean = false }, .control = .toggle, .section = 1 };
        break :blk made;
    };
    const page: Page = .{
        .title = .{ .words = "LIVE" },
        .rows = &rows,
        .sections = &.{ .{ .scrolls = false, .panel = .{ .name = "live", .height = 80 } }, .{} },
    };
    comptime std.debug.assert(page.problem() == null);
    var tested: Tested = .{ .recorder = .{ .page = page } };
    tested.open();
    // The panel stands at the top, as wide as the page's panel, and the list under it, a section's
    // gap below.
    const area = tested.screen.panelArea(tested.placing, "live").?;
    try std.testing.expectEqual(Area{ .x = 40, .y = 100, .width = 560, .height = 80 }, area);
    try std.testing.expectEqual(null, tested.screen.panelArea(tested.placing, "dead"));
    const layout = tested.screen.layoutIn(tested.placing);
    try std.testing.expectEqual(area.bottom() + widgets.test_skin.row.section_gap, layout.frame.y);
    try std.testing.expect(layout.frame.bottom() <= 300);
    // The rows don't all fit under it: the list scrolls.
    _ = tested.pass(tested.input(.{ 0, 0 }, false));
    try std.testing.expect(tested.screen.list.scrolls());
    // A press on the panel is the game's, where the panel is drawn.
    const inside: [2]i32 = .{ area.x + 10, area.y + 20 };
    try std.testing.expectEqual(Item{ .panel = 0 }, tested.screen.itemAt(tested.placing, &.{}, inside).?);
    try std.testing.expectEqual(Outcome{ .panel = .{ .section = 0, .at = inside } }, tested.click(inside).?);
    // The wheel over the panel leaves the list where it is, and over the list scrolls it.
    var wheeled = tested.input(inside, false);
    wheeled.wheel = -1;
    _ = tested.pass(wheeled);
    try std.testing.expectEqual(0, tested.screen.list.rows.first);
    wheeled.pointer = layout.frame.middle();
    _ = tested.pass(wheeled);
    try std.testing.expect(tested.screen.list.rows.first > 0);
    // In a large window it is drawn smaller, and holds the same room in its own units.
    tested.placing = testPlacing(0.5);
    const smaller = tested.screen.panelArea(tested.placing, "live").?;
    try std.testing.expectEqual(80, smaller.height);
    try std.testing.expectEqual(Item{ .panel = 0 }, tested.screen.itemAt(tested.placing, &.{}, tested.placing.solved.onDesign(smaller).middle()).?);
}

test "a grid puts rows side by side under their headings, and a panel that fills takes the rest" {
    const grid: page_module.Section = .{ .scrolls = false, .grid = .{ .columns = &.{ .{ .edge = 80 }, .{ .edge = 200, .heading = .{ .words = "ON" } } } } };
    const rows = [_]Row{
        .{ .key = "a", .label = .{ .words = "A" }, .default = .{ .number = 0 }, .control = .{ .number = .{ .min = 0, .max = 9, .step = 1 } }, .section = 1 },
        .{ .key = "a_on", .label = .{ .words = "A ON" }, .default = .{ .boolean = false }, .control = .toggle, .section = 1, .column = 1 },
        .{ .key = "b", .label = .{ .words = "B" }, .default = .{ .number = 0 }, .control = .{ .number = .{ .min = 0, .max = 9, .step = 1 } }, .section = 1 },
        .{ .key = "b_on", .label = .{ .words = "B ON" }, .default = .{ .boolean = false }, .control = .toggle, .section = 1, .column = 1 },
    };
    const page: Page = .{
        .title = .{ .words = "GRID" },
        .rows = &rows,
        .sections = &.{ .{ .scrolls = false, .panel = .{ .name = "live", .height = 40, .fills = true } }, grid },
    };
    comptime std.debug.assert(page.problem() == null);
    var tested: Tested = .{ .recorder = .{ .page = page } };
    tested.open();
    // Two lines, each with its number and its box, the box's line the number's, under the
    // heading.
    const a = tested.line(0);
    const a_on = tested.line(1);
    const b = tested.line(2);
    try std.testing.expectEqual(a.y, a_on.y);
    try std.testing.expectEqual(a.y + widgets.test_skin.pitch(), b.y);
    try std.testing.expect(a_on.box().x > a.arrow(.on).right());
    // The panel fills what the grid leaves: down to the grid, a section's gap above it.
    const area = tested.screen.panelArea(tested.placing, "live").?;
    const layout = tested.screen.layoutIn(tested.placing);
    try std.testing.expectEqual(layout.tops[1] - widgets.test_skin.row.section_gap, area.bottom());
    try std.testing.expectEqual(tested.placing.solved.areas[1].bottom(), layout.tops[1] + layout.heights[1]);
    try std.testing.expect(area.height > 40);
    // The box of the second line is found, and clicked turns its option on.
    _ = tested.clickIn(tested.line(3).box());
    try std.testing.expectEqual(Value{ .boolean = true }, tested.recorder.store().get("b_on").?);
}
