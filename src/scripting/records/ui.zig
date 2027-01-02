//! The menus' data as scripts see it in `openreliant.records`
//! ([#1727](https://github.com/OpenReliant/openreliant/issues/1727)): the templates the screens are
//! laid out by (`ui_templates`), the skins their rows are drawn with (`ui_skins`), the pages of
//! options (`ui_pages`), their rows (`ui_rows`) and their presets (`ui_presets`). Each entry is a
//! proxy whose fields load scripts change, as they change a record's, and the game takes them once
//! the load scripts have run (`game.interface.menus.install`).
//!
//! The records hold the game's own data until a script changes it. A change copies the list it is
//! in to the records' arena first, so a copy of the records taken before (`Records.snapshot`)
//! stays as it was.

const std = @import("std");

const openreliant = @import("openreliant");
const ui = openreliant.engine.ui;
const Row = ui.page.Row;
const Value = ui.page.Value;
const menus = openreliant.engine.game.interface.menus;
const luau = @import("../luau.zig");
const State = luau.State;
const values = @import("../values.zig");
const runtime = @import("../runtime.zig");
const records = @import("../records.zig");
const Records = records.Records;
const table = @import("table.zig");

/// The place of the entry `text` names among `Name`'s.
fn named(comptime Name: type, text: []const u8) ?usize {
    return @backingInt(std.meta.stringToEnum(Name, text) orelse return null);
}

/// Pushes the words of `ref` as the game's text has them, as a UTF-8 string.
fn pushRef(state: *State, held: *const Records, ref: ui.text.Ref) void {
    const strings = held.language(.text);
    records.pushText(state, strings.source().words(ref));
}

/// The words a script gave at `given`, kept in the game's code page.
fn keptRef(state: *State, held: *Records, given: i32, comptime label: []const u8) ui.text.Ref {
    return .{ .words = records.encoded(state, held.arena, values.read(state, []const u8, given, label), label) };
}

/// A copy of `items` in the records' arena, which a change is then made in.
fn copied(comptime T: type, state: *State, held: *Records, items: []const T, extra: usize, comptime label: []const u8) []T {
    const made = held.arena.alloc(T, items.len + extra) catch state.raise(label ++ ": out of memory", .{});
    @memcpy(made[0..items.len], items);
    return made;
}

/// Sets the fields of `into` that the table at `given` names, and leaves the rest.
fn merge(state: *State, comptime T: type, into: *T, given: i32, comptime label: []const u8) void {
    if (state.typeOf(given) != .table) state.raise(label ++ ": expected a table of fields, got {s}", .{state.typeName(given)});
    const at = state.absolute(given);
    state.pushNil();
    while (state.next(at)) {
        const key = (if (state.typeOf(-2) == .string) state.toString(-2) else null) orelse
            state.raise(label ++ ": a table of fields has names for keys, not {s}", .{state.typeName(-2)});
        const found = inline for (comptime values.shownFields(T)) |field| {
            if (std.mem.eql(u8, key, field.name)) {
                @field(into, field.name) = values.read(state, field.type, -1, label ++ "." ++ field.name);
                break true;
            }
        } else false;
        if (!found) state.raise(label ++ ": there's no field '{s}'", .{key});
        state.pop(1);
    }
}

fn fixed(state: *State, comptime label: []const u8) noreturn {
    state.raise(label ++ " can't be changed", .{});
}

/// The templates (`ui.layout.Template`), by number or by name.
pub const templates = struct {
    pub const script_name = "UiTemplate";
    pub const each = "Each of the menus' templates";
    pub const entries_about = "The templates the menus' screens are laid out by, by number or by name: `lists` (the mods, GET MODS and the game modes), `controls` (the list of key bindings), `browser` (the multiplayer games), `page` (a mod's options) and `settings` (the settings' page). Load scripts change the sizes of their panels.";
    pub const list_name = "ui_templates";
    pub const described = "the menus' templates";
    pub const item_noun = "a template";
    pub const list_tag = @backingInt(runtime.Tag.ui_templates);
    pub const item_tag = @backingInt(runtime.Tag.ui_template);

    pub fn count(_: *const Records) usize {
        return std.enums.values(menus.TemplateName).len;
    }

    pub fn placeNamed(_: *State, _: *const Records, text: []const u8) ?usize {
        return named(menus.TemplateName, text);
    }

    const proxies = table.Table(@This());
    pub const register = proxies.register;
    pub const push = proxies.push;

    pub const Field = enum { name, panels };

    /// How a panel's size is counted (`ui.layout.Size`).
    pub const Sized = enum {
        units,
        drawn,
        weight,
        fit,

        pub const script_name = "UiPanelSize";
    };

    /// A panel as scripts read it, with every field, and give it, with its name and the fields to
    /// change. Lengths are in the screen's units, or in the units its contents are drawn in where
    /// the template has them so.
    pub const Panel = struct {
        name: []const u8,
        size: ?f32 = null,
        sized: ?Sized = null,
        least: ?i32 = null,
        left: ?i32 = null,
        top: ?i32 = null,
        right: ?i32 = null,
        bottom: ?i32 = null,
        gap: ?i32 = null,
    };
    const Panels = values.List(Panel, ui.layout.most_panels);

    pub fn TypeOf(comptime field: Field) type {
        return switch (field) {
            .name => []const u8,
            .panels => Panels,
        };
    }

    pub fn about(field: Field) []const u8 {
        return switch (field) {
            .name => "The template's name. It can't be changed.",
            .panels => "Its panels, from the top. `size` is counted as `sized` says: in `units` of the screen, in `drawn` units of its contents, as a `weight` of the room the fixed panels leave, or to `fit` what it holds. `least` is the smallest a weighted panel gets, `left`, `top`, `right` and `bottom` its margins, and `gap` the room between the panels inside it. Assign a list of panels with their names and the fields to change. Panels can't be added, removed or renamed.",
        };
    }

    fn length(given: ui.layout.Length) i32 {
        return switch (given) {
            inline else => |units| units,
        };
    }

    /// `given` with the number `to`, counted as it was.
    fn lengthOf(given: ui.layout.Length, to: ?i32) ui.layout.Length {
        const number = to orelse return given;
        return switch (given) {
            .units => .{ .units = number },
            .drawn => .{ .drawn = number },
        };
    }

    fn scripted(panel: ui.layout.Panel) Panel {
        return .{
            .name = panel.name,
            .size = switch (panel.size) {
                .units, .drawn => |units| @floatFromInt(units),
                .weight => |weight| weight,
                .fit => null,
            },
            .sized = switch (panel.size) {
                inline else => |_, tag| @field(Sized, @tagName(tag)),
            },
            .least = panel.least,
            .left = length(panel.margin.left),
            .top = length(panel.margin.top),
            .right = length(panel.margin.right),
            .bottom = length(panel.margin.bottom),
            .gap = length(panel.gap),
        };
    }

    pub fn getField(state: *State, item: table.Item, field: Field) void {
        const template = item.records.menus.templates.values[item.place];
        switch (field) {
            .name => values.push(state, []const u8, template.name),
            .panels => {
                var list: Panels = .{};
                for (template.panels) |panel| list.append(scripted(panel));
                values.push(state, Panels, list);
            },
        }
    }

    pub fn setField(state: *State, item: table.Item, field: Field, given: i32) void {
        const label = script_name ++ ".panels";
        if (field == .name) fixed(state, script_name ++ ".name");
        const template = &item.records.menus.templates.values[item.place];
        const before = template.panels;
        const panels = copied(ui.layout.Panel, state, item.records, before, 0, label);
        const changes = values.read(state, Panels, given, label);
        for (changes.slice()) |change| {
            const panel = for (panels) |*panel| {
                if (std.mem.eql(u8, panel.name, change.name)) break panel;
            } else state.raise(label ++ ": the template {s} has no panel '{s}'", .{ template.name, change.name });
            const sized = change.sized orelse scripted(panel.*).sized.?;
            const size = change.size orelse scripted(panel.*).size orelse 0;
            panel.size = switch (sized) {
                .units => .{ .units = @intFromFloat(@round(size)) },
                .drawn => .{ .drawn = @intFromFloat(@round(size)) },
                .weight => .{ .weight = size },
                .fit => .fit,
            };
            if (change.least) |least| panel.least = least;
            panel.margin = .{
                .left = lengthOf(panel.margin.left, change.left),
                .top = lengthOf(panel.margin.top, change.top),
                .right = lengthOf(panel.margin.right, change.right),
                .bottom = lengthOf(panel.margin.bottom, change.bottom),
            };
            panel.gap = lengthOf(panel.gap, change.gap);
        }
        template.panels = panels;
        if (template.problem()) |problem| {
            template.panels = before;
            state.raise(label ++ ": {s}", .{problem});
        }
    }
};

/// The skins (`ui.skin.Skin`), by number or by name.
pub const skins = struct {
    pub const script_name = "UiSkin";
    pub const each = "Each of the menus' skins";
    pub const entries_about = "The skins the menus' rows and lists are drawn with, by number or by name: `settings` (the settings, the mods' options and the lists) and `audio` (the AUDIO tab). Load scripts change their shapes and their measures, which are in the screen's units.";
    pub const list_name = "ui_skins";
    pub const described = "the menus' skins";
    pub const item_noun = "a skin";
    pub const list_tag = @backingInt(runtime.Tag.ui_skins);
    pub const item_tag = @backingInt(runtime.Tag.ui_skin);

    pub fn count(_: *const Records) usize {
        return std.enums.values(menus.SkinName).len;
    }

    pub fn placeNamed(_: *State, _: *const Records, text: []const u8) ?usize {
        return named(menus.SkinName, text);
    }

    const proxies = table.Table(@This());
    pub const register = proxies.register;
    pub const push = proxies.push;

    /// A skin's groups of measures: the fields of `ui.skin.Skin`.
    pub const Field = std.meta.FieldEnum(ui.skin.Skin);

    pub fn TypeOf(comptime field: Field) type {
        return @FieldType(ui.skin.Skin, @tagName(field));
    }

    pub fn about(field: Field) []const u8 {
        return switch (field) {
            .row => "A row of a page: how wide it is, where its label ends (`edge`), its height and the gap to the next, where its value is written, where a heading starts, and the gap between two sections.",
            .check => "A check box: the shapes of its box and its tick, how far inside the box the tick stands, how large the pointer finds it, where it stands by its row's edge, and how far right of it a label beside it starts.",
            .arrows => "The two arrows that step a choice: their shapes, plain and lit, where they stand by the row's edge, and how large the pointer finds each.",
            .slider => "A slider: the shapes of its knob and of the marks of its track, how far the knob travels, and where it stands by the row's edge.",
            .text_box => "The box a line of text is typed in: its size, the room inside it, the cursor's character and how long it shows and hides.",
            .list => "A framed list: how thick its frame is, the room inside it, the shapes of its arrows, where they stand, and how many ticks a held arrow waits before the next row.",
            .note => "The note under a list about the row under the pointer: how far below the list it starts, and its lines.",
            .bindings => "The list of key bindings: how far apart its rows are, where their text starts inside each panel, how tall the pointer finds a row, and the lines of a divider.",
        };
    }

    pub fn getField(state: *State, item: table.Item, field: Field) void {
        const skin = item.records.menus.skins.values[item.place];
        switch (field) {
            inline else => |group| values.push(state, TypeOf(group), @field(skin, @tagName(group))),
        }
    }

    /// Sets the measures the table at `given` names, and leaves the group's others.
    pub fn setField(state: *State, item: table.Item, field: Field, given: i32) void {
        const skin = &item.records.menus.skins.values[item.place];
        switch (field) {
            inline else => |group| merge(state, TypeOf(group), &@field(skin, @tagName(group)), given, script_name ++ "." ++ @tagName(group)),
        }
    }
};

/// The pages of options (`ui.page.Page`), by number or by name.
pub const pages = struct {
    pub const script_name = "UiPage";
    pub const each = "Each of the game's pages of options";
    pub const entries_about = "The settings' pages, by number or by name: `audio`, `controls` and `video`. A mod adds a page of its own with `options.register_page`.";
    pub const list_name = "ui_pages";
    pub const described = "the pages of options";
    pub const item_noun = "a page";
    pub const list_tag = @backingInt(runtime.Tag.ui_pages);
    pub const item_tag = @backingInt(runtime.Tag.ui_page);

    pub fn count(_: *const Records) usize {
        return std.enums.values(menus.PageName).len;
    }

    pub fn placeNamed(_: *State, _: *const Records, text: []const u8) ?usize {
        return named(menus.PageName, text);
    }

    const proxies = table.Table(@This());
    pub const register = proxies.register;
    pub const push = proxies.push;

    pub const Field = enum { name, title, parent };

    pub fn TypeOf(comptime _: Field) type {
        return []const u8;
    }

    pub fn about(field: Field) []const u8 {
        return switch (field) {
            .name => "The page's name. It can't be changed.",
            .title => "Its title, which its tab of the settings shows.",
            .parent => "The screen it is a tab of: `settings`. It can't be changed.",
        };
    }

    pub fn getField(state: *State, item: table.Item, field: Field) void {
        switch (field) {
            .name => values.push(state, []const u8, @tagName(std.enums.values(menus.PageName)[item.place])),
            .title => pushRef(state, item.records, item.records.menus.pages.values[item.place].title),
            .parent => values.push(state, []const u8, "settings"),
        }
    }

    pub fn setField(state: *State, item: table.Item, field: Field, given: i32) void {
        switch (field) {
            .name => fixed(state, script_name ++ ".name"),
            .title => item.records.menus.pages.values[item.place].title = keptRef(state, item.records, given, script_name ++ ".title"),
            .parent => fixed(state, script_name ++ ".parent"),
        }
    }
};

/// Where an entry of a list that runs through every page stands: its page, and its place there.
const Placed = struct {
    page: usize,
    at: usize,

    /// The entry `place` of the lists `lengths` gives each page, one after the other.
    fn of(lengths: [page_count]usize, place: usize) Placed {
        var before: usize = 0;
        for (lengths, 0..) |length, page| {
            if (place < before + length) return .{ .page = page, .at = place - before };
            before += length;
        }
        unreachable;
    }

    fn name(placed: Placed) []const u8 {
        return @tagName(std.enums.values(menus.PageName)[placed.page]);
    }
};
const page_count = std.enums.values(menus.PageName).len;

/// The entry `text` names as `page.name`, such as `video.bloom`, among the lists whose entries
/// `nameOf` names.
fn placeIn(held: *const Records, text: []const u8, comptime lengthOf: fn (ui.page.Page) usize, comptime nameOf: fn (ui.page.Page, usize) []const u8) ?usize {
    const dot = std.mem.findScalar(u8, text, '.') orelse return null;
    const page = named(menus.PageName, text[0..dot]) orelse return null;
    var before: usize = 0;
    for (held.menus.pages.values[0..page]) |earlier| before += lengthOf(earlier);
    const shown = held.menus.pages.values[page];
    for (0..lengthOf(shown)) |at| if (std.mem.eql(u8, nameOf(shown, at), text[dot + 1 ..])) return before + at;
    return null;
}

/// The rows of the pages (`ui.page.Row`), one page after the other.
pub const rows = struct {
    pub const script_name = "UiRow";
    pub const each = "Each row of the game's pages of options";
    pub const entries_about = "The rows of the settings' pages, by number, the audio's first, then the controls' and the video's, or by the page's name and the row's key, such as `records.ui_rows[\"video.bloom\"]`. Load scripts change how a row is shown. A mod's option goes on a page of the game's with its `page` field (`options.register_page`).";
    pub const list_name = "ui_rows";
    pub const described = "the rows of the pages of options";
    pub const item_noun = "a row";
    pub const list_tag = @backingInt(runtime.Tag.ui_rows);
    pub const item_tag = @backingInt(runtime.Tag.ui_row);

    fn lengthOf(page: ui.page.Page) usize {
        return page.rows.len;
    }

    fn keyOf(page: ui.page.Page, at: usize) []const u8 {
        return page.rows[at].key;
    }

    fn lengths(held: *const Records) [page_count]usize {
        var each_page: [page_count]usize = undefined;
        for (&each_page, held.menus.pages.values) |*length, page| length.* = page.rows.len;
        return each_page;
    }

    pub fn count(held: *const Records) usize {
        var all: usize = 0;
        for (lengths(held)) |length| all += length;
        return all;
    }

    pub fn placeNamed(_: *State, held: *const Records, text: []const u8) ?usize {
        return placeIn(held, text, lengthOf, keyOf);
    }

    const proxies = table.Table(@This());
    pub const register = proxies.register;
    pub const push = proxies.push;

    pub const Field = enum { page, key, kind, label, description, default, shown, section, at };

    /// How a row is set (`ui.page.Row.Control`).
    pub const Kind = enum {
        toggle,
        choice,
        number,
        slider,
        text,
        heading,
        stepped,
        preset,

        pub const script_name = "UiRowKind";
    };

    pub fn TypeOf(comptime field: Field) type {
        return switch (field) {
            .page, .key, .label, .description => []const u8,
            .kind => Kind,
            .default => Value,
            .shown => bool,
            .section => u8,
            .at => ?[2]i32,
        };
    }

    pub fn about(field: Field) []const u8 {
        return switch (field) {
            .page => "The name of the page it is on. It can't be changed.",
            .key => "Its key, which names its setting. It can't be changed.",
            .kind => "How it is set. It can't be changed.",
            .label => "The words beside it.",
            .description => "The line about it under the list while the pointer is on it; empty for none.",
            .default => "The value RESET DEFAULTS gives it, which must suit its kind.",
            .shown => "Whether it is laid out. A row that isn't keeps its value, and presets still set it.",
            .section => "The section of its page it lies in, from 0.",
            .at => "A place of its own on the screen, x and y in the screen's units: where its label ends and its top, or for a check box beside the rows, its box's corner. `nil` lays it out with its section's rows.",
        };
    }

    pub fn getField(state: *State, item: table.Item, field: Field) void {
        const placed: Placed = .of(lengths(item.records), item.place);
        const row = item.records.menus.pages.values[placed.page].rows[placed.at];
        switch (field) {
            .page => values.push(state, []const u8, placed.name()),
            .key => values.push(state, []const u8, row.key),
            .kind => values.push(state, Kind, switch (row.control) {
                inline else => |_, tag| @field(Kind, @tagName(tag)),
            }),
            .label => pushRef(state, item.records, row.label),
            .description => pushRef(state, item.records, row.description),
            .default => values.push(state, Value, row.default),
            .shown => values.push(state, bool, row.shown),
            .section => values.push(state, u8, row.section),
            .at => values.push(state, ?[2]i32, row.at),
        }
    }

    pub fn setField(state: *State, item: table.Item, field: Field, given: i32) void {
        const held = item.records;
        const placed: Placed = .of(lengths(held), item.place);
        const page = &held.menus.pages.values[placed.page];
        const before = page.rows;
        const made = copied(Row, state, held, before, 0, script_name);
        const row = &made[placed.at];
        switch (field) {
            .page => fixed(state, script_name ++ ".page"),
            .key => fixed(state, script_name ++ ".key"),
            .kind => fixed(state, script_name ++ ".kind"),
            .label => row.label = keptRef(state, held, given, script_name ++ ".label"),
            .description => {
                const words = keptRef(state, held, given, script_name ++ ".description");
                row.description = if (words.words.len == 0) .none else words;
            },
            .default => row.default = switch (values.read(state, Value, given, script_name ++ ".default")) {
                .text => |text| .{ .text = table.kept([]const u8, state, held, text, script_name ++ ".default") },
                else => |value| value,
            },
            .shown => row.shown = values.read(state, bool, given, script_name ++ ".shown"),
            .section => row.section = values.read(state, u8, given, script_name ++ ".section"),
            .at => row.at = values.read(state, ?[2]i32, given, script_name ++ ".at"),
        }
        page.rows = made;
        if (row.problem() orelse page.problem()) |problem| {
            page.rows = before;
            state.raise(script_name ++ ".{t}: {s}", .{ field, problem });
        }
    }
};

/// The presets of the pages (`ui.page.Preset`), one page after the other.
pub const presets = struct {
    pub const script_name = "UiPreset";
    pub const each = "Each preset of the game's pages of options";
    pub const entries_about = std.fmt.comptimePrint("The presets a page's preset row steps through, by number, or by the page's name and the preset's, such as `records.ui_presets[\"video.modern\"]`: the video's ORIGINAL and MODERN. Load scripts change them, and add presets after the last, up to {d} in all, which go on the video's page.", .{most});
    pub const list_name = "ui_presets";
    pub const described = "the presets of the pages of options";
    pub const item_noun = "a preset";
    pub const list_tag = @backingInt(runtime.Tag.ui_presets);
    pub const item_tag = @backingInt(runtime.Tag.ui_preset);
    pub const most = 16;

    /// The page new presets go on: the one whose presets end the list, as the pages after it have
    /// none.
    const growing = menus.PageName.video;

    comptime {
        for (std.enums.values(menus.PageName)[@backingInt(growing) + 1 ..]) |after| std.debug.assert(menus.pageOf(after).presets.len == 0);
    }

    fn lengthOf(page: ui.page.Page) usize {
        return page.presets.len;
    }

    fn nameOf(page: ui.page.Page, at: usize) []const u8 {
        return page.presets[at].name;
    }

    fn lengths(held: *const Records) [page_count]usize {
        var each_page: [page_count]usize = undefined;
        for (&each_page, held.menus.pages.values) |*length, page| length.* = page.presets.len;
        return each_page;
    }

    pub fn count(held: *const Records) usize {
        var all: usize = 0;
        for (lengths(held)) |length| all += length;
        return all;
    }

    pub fn placeNamed(_: *State, held: *const Records, text: []const u8) ?usize {
        return placeIn(held, text, lengthOf, nameOf);
    }

    /// Adds a preset after the last, which sets nothing until it is given values.
    pub fn append(state: *State, held: *Records) void {
        const page = &held.menus.pages.values[@backingInt(growing)];
        const made = copied(ui.page.Preset, state, held, page.presets, 1, script_name);
        made[made.len - 1] = .{ .name = "", .label = .none, .values = &.{} };
        page.presets = made;
    }

    const proxies = table.Table(@This());
    pub const register = proxies.register;
    pub const push = proxies.push;

    pub const Field = enum { page, name, label, values };

    const Values = values.List(ui.page.KeyValue, ui.page.max_options);

    pub fn TypeOf(comptime field: Field) type {
        return switch (field) {
            .page, .name, .label => []const u8,
            .values => Values,
        };
    }

    pub fn about(field: Field) []const u8 {
        return switch (field) {
            .page => "The name of the page it is on. It can't be changed.",
            .name => "Its name, which scripts find it by.",
            .label => "The words its row shows while the page's rows match it.",
            .values => "The values it sets, each a row's `key` and its `value`. A row it doesn't name stays as it is. Assign a list of the values to change or add.",
        };
    }

    pub fn getField(state: *State, item: table.Item, field: Field) void {
        const placed: Placed = .of(lengths(item.records), item.place);
        const preset = item.records.menus.pages.values[placed.page].presets[placed.at];
        switch (field) {
            .page => values.push(state, []const u8, placed.name()),
            .name => values.push(state, []const u8, preset.name),
            .label => pushRef(state, item.records, preset.label),
            .values => {
                var list: Values = .{};
                for (preset.values) |value| list.append(value);
                values.push(state, Values, list);
            },
        }
    }

    pub fn setField(state: *State, item: table.Item, field: Field, given: i32) void {
        const held = item.records;
        const placed: Placed = .of(lengths(held), item.place);
        const page = &held.menus.pages.values[placed.page];
        const before = page.presets;
        const made = copied(ui.page.Preset, state, held, before, 0, script_name);
        const preset = &made[placed.at];
        switch (field) {
            .page => fixed(state, script_name ++ ".page"),
            .name => preset.name = table.kept([]const u8, state, held, values.read(state, []const u8, given, script_name ++ ".name"), script_name ++ ".name"),
            .label => preset.label = keptRef(state, held, given, script_name ++ ".label"),
            .values => {
                const label = script_name ++ ".values";
                const changes = values.read(state, Values, given, label);
                const set = copied(ui.page.KeyValue, state, held, preset.values, changes.len, label);
                var held_count = preset.values.len;
                for (changes.slice()) |change| {
                    const at = page.find(change.key) orelse state.raise(label ++ ": the page has no row '{s}'", .{change.key});
                    const value: Value = switch (change.value) {
                        .text => |text| .{ .text = table.kept([]const u8, state, held, text, label) },
                        else => change.value,
                    };
                    if (!page.rows[at].fit(value).eql(value)) state.raise(label ++ ": the value of '{s}' doesn't suit its row", .{change.key});
                    const kept: ui.page.KeyValue = .{ .key = page.rows[at].key, .value = value };
                    for (set[0..held_count]) |*known| {
                        if (std.mem.eql(u8, known.key, kept.key)) {
                            known.* = kept;
                            break;
                        }
                    } else {
                        set[held_count] = kept;
                        held_count += 1;
                    }
                }
                preset.values = set[0..held_count];
            },
        }
        page.presets = made;
        if (page.problem()) |problem| {
            page.presets = before;
            state.raise(script_name ++ ".{t}: {s}", .{ field, problem });
        }
    }
};

test "the menus' records" {
    const bind = @import("../bind.zig");
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var held: Records = try .init(arena.allocator(), .{ .ships = &.{}, .ship_types = &.{}, .guns = &.{}, .missiles = &.{}, .pilots = &.{}, .faces = &.{}, .text = &.{}, .itac_text = &.{} });
    held.text = try arena.allocator().alloc([]const u8, 0x600);
    @memset(held.text, "");
    held.text[0x10B - 1] = "VIDEO";
    const state = State.create(luau.testing.allocate, null).?;
    defer state.close();
    state.openLibraries();
    records.register(state);
    records.push(state, &held, true);
    state.setGlobal("records");
    state.sandbox();
    const thread = state.newSandboxedThread();
    const before = held.menus;

    // A template's panels by name: a change names the panel and what changes of it.
    try bind.testing.runSource(thread,
        \\local lists = records.ui_templates.lists
        \\assert(tostring(lists) == "UiTemplate" and lists.name == "lists" and #records.ui_templates == 5)
        \\local list = lists.panels[3]
        \\assert(list.name == "list" and list.size == 324 and list.sized == "weight")
        \\lists.panels = { { name = "list", size = 400 }, { name = "body", left = 20 } }
        \\assert(lists.panels[3].size == 400 and lists.panels[2].left == 20 and lists.panels[2].right == 44)
    );
    try std.testing.expectEqual(ui.layout.Size{ .weight = 400 }, held.menus.templates.get(.lists).panels[2].size);
    try std.testing.expectEqual(ui.layout.Size{ .weight = 324 }, before.templates.get(.lists).panels[2].size);
    try bind.testing.expectSourceError(thread, "records.ui_templates.lists.panels = { { name = 'side' } }", "UiTemplate.panels: the template lists has no panel 'side'");
    try bind.testing.expectSourceError(thread, "records.ui_templates.lists.name = 'x'", "UiTemplate.name can't be changed");

    // A skin's measures by group: a change leaves the group's others.
    try bind.testing.runSource(thread,
        \\local skin = records.ui_skins.settings
        \\assert(skin.row.height == 26 and skin.text_box.cursor == "_" and skin.list.up.off == 0x1E)
        \\skin.row = { height = 30, gap = 2 }
        \\skin.list = { up = { off = 5, lit = 6 } }
        \\assert(skin.row.height == 30 and skin.row.width == 520 and skin.list.up.lit == 6)
    );
    try std.testing.expectEqual(30, held.menus.skins.get(.settings).row.height);
    try std.testing.expectEqual(26, held.menus.skins.get(.audio).row.height);
    try bind.testing.expectSourceError(thread, "records.ui_skins.settings.row = { tall = 3 }", "UiSkin.row: there's no field 'tall'");

    // A page's title, its rows by the page's name and their key, and its presets.
    try bind.testing.runSource(thread,
        \\local video = records.ui_pages.video
        \\assert(video.name == "video" and video.title == "VIDEO" and video.parent == "settings")
        \\video.title = "DISPLAY"
        \\local bloom = records.ui_rows["video.bloom"]
        \\assert(bloom.page == "video" and bloom.key == "bloom" and bloom.kind == "toggle" and bloom.label == "BLOOM")
        \\bloom.label = "GLOW"
        \\bloom.default = false
        \\assert(bloom.label == "GLOW" and bloom.default == false and bloom.shown)
        \\assert(records.ui_rows["audio.music"].at[2] == 251)
        \\local modern = records.ui_presets["video.modern"]
        \\assert(modern.page == "video" and modern.name == "modern")
        \\modern.values = { { key = "bloom", value = false } }
        \\local count = #records.ui_presets
        \\records.ui_presets[count + 1] = { name = "plain", label = "PLAIN", values = { { key = "bloom", value = false } } }
        \\assert(#records.ui_presets == count + 1 and records.ui_presets["video.plain"].label == "PLAIN")
    );
    const video = held.menus.pages.get(.video);
    try std.testing.expectEqualStrings("DISPLAY", video.title.words);
    try std.testing.expectEqualStrings("GLOW", video.rows[video.find("bloom").?].label.words);
    try std.testing.expectEqualStrings("plain", video.presets[video.presets.len - 1].name);
    try std.testing.expectEqual(null, held.menus.problem());
    // The game's own stays as it was, and so does a copy of the records taken before.
    try std.testing.expectEqual(ui.text.Ref{ .string = 0x10B }, before.pages.get(.video).title);
    try bind.testing.expectSourceError(thread, "records.ui_rows['video.bloom'].default = 3", "UiRow.default: a toggle's default must be a boolean");
    try bind.testing.expectSourceError(thread, "records.ui_rows['video.bloom'].key = 'x'", "UiRow.key can't be changed");
    try bind.testing.expectSourceError(thread, "records.ui_presets['video.modern'].values = { { key = 'nothing', value = 1 } }", "UiPreset.values: the page has no row 'nothing'");
}
