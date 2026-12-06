//! The options a mod's scripts offer ([#597](https://github.com/OpenReliant/openreliant/issues/597)),
//! and the screen that sets them (`ModOptions`), which the mods screen's OPTIONS button opens.
//!
//! A mod declares a page of options as OpenReliant starts: each option is a toggle, a choice among
//! values, a number in a range set by arrows or by a slider, or a line of text, with a label and a
//! default; a heading splits a long page. The page is a page of the menus (`ui.page`). The
//! scripting (`src/scripting/options.zig`) keeps the pages and the values, and the screen reaches
//! them through `Pages`.
//!
//! The screen is the menus' page screen (`ui.page_screen`) in the `page` template
//! (`menus.page`), drawn with the settings screen's shapes (`skin.settings`): a title, a framed
//! list of rows, the list's arrows while there are rows to scroll to, and the settings screen's
//! buttons: OK and MAIN MENU, RESET DEFAULTS and CANCEL CHANGES. A change is kept at once. The
//! text of the option under the pointer is written under the list. In the smallest window the list
//! shows eight rows; a larger window shows more, and a second column of them where it is wide
//! enough.
//!
//! **Improvement:** the original can't load mods.

const std = @import("std");

const ui = @import("../../ui.zig");
const PageScreen = ui.page_screen.PageScreen;
const input = @import("../../input.zig");
const hud = @import("../hud.zig");
const winmain = @import("../winmain.zig");
const canvas_module = @import("canvas.zig");
const Canvas = canvas_module.Canvas;
const Pointer = canvas_module.Pointer;
const Label = canvas_module.Label;
const menus = @import("menus.zig");
const settings = @import("settings.zig");
const skin = @import("skin.zig");

/// The page's model, the menus' (`ui.page`): an option is a row of a page.
pub const max_options = ui.page.max_options;
pub const max_choices = ui.page.max_choices;
pub const Value = ui.page.Value;
pub const Kind = ui.page.Kind;
pub const Choice = ui.page.Choice;
pub const Option = ui.page.Row;
pub const Page = ui.page.Page;
pub const text_room = ui.page.text_room;

/// The pages and values the scripting keeps, which the screen reaches. A mod is named as its folder
/// or archive is in the `mods` folder.
pub const Pages = struct {
    context: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        /// The mod's page; null where it has none.
        page: *const fn (context: *anyopaque, mod: []const u8) ?Page,
        /// The value of the option `key` of the mod: the one kept if it suits the option, else the
        /// default; null for a key the mod's page doesn't have.
        get: *const fn (context: *anyopaque, mod: []const u8, key: []const u8) ?Value,
        /// Keeps `value` as the option's, and tells the mod's scripts.
        set: *const fn (context: *anyopaque, mod: []const u8, key: []const u8, value: Value) void,
    };

    pub fn page(pages: Pages, mod: []const u8) ?Page {
        return pages.vtable.page(pages.context, mod);
    }

    pub fn get(pages: Pages, mod: []const u8, key: []const u8) ?Value {
        return pages.vtable.get(pages.context, mod, key);
    }

    pub fn set(pages: Pages, mod: []const u8, key: []const u8, value: Value) void {
        pages.vtable.set(pages.context, mod, key, value);
    }
};

/// The values of one mod's page, as the page screen reads and keeps them.
const ModStore = struct {
    pages: Pages,
    mod: []const u8,

    fn store(kept: *ModStore) ui.page.Store {
        return .{ .context = kept, .vtable = &.{ .get = get, .set = set } };
    }

    fn get(context: *anyopaque, key: []const u8) ?Value {
        const kept: *ModStore = @ptrCast(@alignCast(context));
        return kept.pages.get(kept.mod, key);
    }

    fn set(context: *anyopaque, key: []const u8, value: Value) void {
        const kept: *ModStore = @ptrCast(@alignCast(context));
        kept.pages.set(kept.mod, key, value);
    }
};

/// The title, in the place of the settings screen's tabs.
const title_at: [2]i32 = .{ 320, settings.title_y };

/// The settings screen's buttons, which the page screen finds the pointer on as its extras, in
/// the order of `settings.Button`.
const buttons = std.enums.values(settings.Button);
const button_areas = areas: {
    var each: [buttons.len]ui.layout.Area = undefined;
    for (&each, buttons) |*area, button| area.* = button.rect().area();
    break :areas each;
};

/// What the pointer finds: one of the buttons, as an extra in the order of `settings.Button`, or
/// an item of the list.
pub const Item = ui.page_screen.Item;

/// What a pass of the screen reads, and changes.
pub const Context = struct {
    pointer: Pointer,
    keyboard: *input.Keyboard,
    /// The characters typed, which a text option takes while it is typed.
    typed: *winmain.Typed,
    /// The timer's ticks (`game_ticks`), which a held arrow scrolls the list by.
    ticks: u32,
    pages: Pages,
    /// The window's size in pixels, which the page is laid out for.
    window: [2]u32 = menus.smallest_window,
};

/// The characters typed, as the page screen takes them.
const typed_vtable: ui.page_screen.Typed.VTable = .{
    .pop = struct {
        fn pop(context: *anyopaque) ?u8 {
            return @as(*winmain.Typed, @ptrCast(@alignCast(context))).pop();
        }
    }.pop,
    .clear = struct {
        fn clear(context: *anyopaque) void {
            @as(*winmain.Typed, @ptrCast(@alignCast(context))).clear();
        }
    }.clear,
};

comptime {
    std.debug.assert(ui.page_screen.backspace == hud.backspace);
}

/// Where the page stands in a window of `window`: the list's panel of the `page` template, drawn
/// with the settings screen's shapes.
pub fn placing(window: [2]u32) ui.page_screen.Placing {
    return .{ .skin = &skin.settings, .solved = menus.page.solve(window, &.{}), .panel = menus.panel(menus.page, "list") };
}

/// The screen's state.
pub const ModOptions = struct {
    /// The mod whose page it shows.
    mod: []const u8 = "",
    shown: PageScreen = .{},

    /// Opens the page of `mod`; false where it has none.
    pub fn enter(screen: *ModOptions, mod: []const u8, context: Context) bool {
        const page = context.pages.page(mod) orelse return false;
        var kept: ModStore = .{ .pages = context.pages, .mod = mod };
        screen.* = .{ .mod = mod };
        screen.shown.open(page, kept.store(), context.ticks);
        return true;
    }

    /// Whether a text is being typed, which takes what the keyboard types.
    pub fn takesText(screen: *const ModOptions) bool {
        return screen.shown.takesText();
    }

    /// What the page screen reads of `context`: the pointer, Escape, Enter while a text is typed,
    /// and Up and Down held, which scroll the list as its arrows do (`widgets.heldArrow`).
    fn read(screen: *const ModOptions, context: Context) ui.page_screen.Input {
        const keyboard = context.keyboard;
        const typing = screen.takesText();
        return .{
            .pointer = context.pointer.at,
            .down = context.pointer.down,
            .wheel = context.pointer.wheel,
            .escape = keyboard.pressed(input.scan.escape, .none, true),
            .enter = typing and keyboard.pressed(@backingInt(input.Key.enter), .none, true),
            .scroll = if (typing) null else settings.widgets.heldArrow(keyboard),
            .ticks = context.ticks,
            .typed = .{ .context = context.typed, .vtable = &typed_vtable },
        };
    }

    /// A pass of the screen's loop: how it ends, once it does.
    pub fn frame(screen: *ModOptions, context: Context) ?settings.End {
        var kept: ModStore = .{ .pages = context.pages, .mod = screen.mod };
        const store = kept.store();
        const outcome = screen.shown.pass(screen.read(context), store, placing(context.window), &button_areas) orelse return null;
        switch (outcome) {
            .escape => return .back,
            .extra => |at| switch (buttons[at]) {
                .ok => return .back,
                .leave => return .main_menu,
                .reset_defaults => screen.shown.reset(store),
                .cancel_changes => screen.shown.cancel(store),
            },
        }
        return null;
    }

    /// What the pointer finds at `at` in a window of `window`: the buttons, then the list's items.
    pub fn itemAt(screen: *const ModOptions, window: [2]u32, at: [2]i32) ?Item {
        return screen.shown.itemAt(placing(window), &button_areas, at);
    }

    /// The screen's drawing, over the background: the title, the list, the buttons, the one under
    /// the pointer lit, the text of the option under it, and OpenReliant's version. The pointer
    /// goes over it all, after what scripts draw (`canvas.Canvas.drawPointer`).
    pub fn draw(screen: *const ModOptions, canvas: Canvas, art: *hud.Art) canvas_module.Error!void {
        try (Label{ .text = .{ .words = screen.shown.page.title }, .at = title_at, .alignment = .centre }).write(canvas, canvas.fonts.large, canvas_module.white);
        const placed = placing(canvas.window);
        // The list's panel is drawn at the template's share, so that a large window shows more.
        const painter: skin.Painter = .{ .canvas = canvas.drawnAt(placed.solved.share), .art = art };
        try screen.shown.paint(painter.surface(), placed);
        for (buttons, 0..) |button, at| {
            try button.shown(.game_options).draw(canvas, art, settings.button_shapes, std.meta.eql(screen.shown.lit, Item{ .extra = at }));
        }
        try canvas.drawVersion();
    }
};

/// What the tests keep pages with: one mod's page, and the values set.
pub const Recorder = struct {
    mod: []const u8,
    kept: ui.page.Recorder,

    pub fn pages(recorder: *Recorder) Pages {
        return .{ .context = recorder, .vtable = &.{ .page = pageOf, .get = getValue, .set = setValue } };
    }

    fn from(context: *anyopaque) *Recorder {
        return @ptrCast(@alignCast(context));
    }

    fn pageOf(context: *anyopaque, mod: []const u8) ?Page {
        return if (std.mem.eql(u8, mod, from(context).mod)) from(context).kept.page else null;
    }

    fn getValue(context: *anyopaque, mod: []const u8, key: []const u8) ?Value {
        _ = mod;
        return from(context).kept.store().get(key);
    }

    fn setValue(context: *anyopaque, mod: []const u8, key: []const u8, value: Value) void {
        _ = mod;
        from(context).kept.store().set(key, value);
    }
};

pub const test_options = ui.page.test_rows;

/// A click at `at` on `screen`: the pointer there with its button up, then down.
fn click(screen: *ModOptions, keyboard: *input.Keyboard, pages: Pages, at: [2]i32) ?settings.End {
    var typed: winmain.Typed = .{};
    var context: Context = .{ .pointer = .{ .at = at }, .keyboard = keyboard, .typed = &typed, .ticks = 0, .pages = pages };
    _ = screen.frame(context);
    context.pointer.down = true;
    return screen.frame(context);
}

test "in the smallest window the page stands where the video tab's graphics list does" {
    const Area = ui.layout.Area;
    const placed = placing(menus.smallest_window);
    try std.testing.expectEqual(1, placed.solved.share);
    // A page of more rows than fit shows eight, in the frame and on the lines of the video tab's
    // graphics list (`settings.widgets.Pane.settingsList`).
    const layout: ui.page_screen.Layout = .of(placed, max_options);
    const pane: settings.widgets.Pane = .settingsList(136, 8);
    try std.testing.expectEqual(8, layout.shown());
    try std.testing.expectEqual(Area{ .x = 45, .y = 136, .width = 520, .height = 247 }, layout.frame);
    try std.testing.expectEqual(pane.frame, layout.frame);
    try std.testing.expectEqual([2]i32{ 570, 136 }, layout.arrows().pair.at);
    try std.testing.expectEqual(pane.arrows.at, layout.arrows().pair.at);
    // The first row's label ends at x 300, its arrows and its check box right of that, and the
    // rows stand 30 apart.
    const first = layout.line(0);
    try std.testing.expectEqual([2]i32{ 300, 143 }, first.labelAt());
    try std.testing.expectEqual(Area{ .x = 321, .y = 142, .width = 12, .height = 23 }, first.arrow(.back));
    try std.testing.expectEqual(Area{ .x = 338, .y = 142, .width = 12, .height = 23 }, first.arrow(.on));
    try std.testing.expectEqual(Area{ .x = 331, .y = 145, .width = 16, .height = 16 }, first.box());
    try std.testing.expectEqual(Area{ .x = 321, .y = 142, .width = 234, .height = 18 }, first.textBox());
    try std.testing.expectEqual([2]i32{ 372, 143 }, first.valueAt());
    for (0..8) |place| try std.testing.expectEqual(pane.line(place).placed(), layout.line(place));
    try std.testing.expectEqual(173, layout.line(1).y);
    // The note has its two lines above the buttons' labels' foot.
    try std.testing.expect(layout.note_at[1] + 2 * layout.note_lines.height <= settings.Button.ok.rect().y + settings.Button.ok.rect().height);
    // A large window shows more rows.
    try std.testing.expect(ui.page_screen.Layout.of(placing(.{ 1920, 1080 }), max_options).shown() > 8);
}

test "the screen shows a mod's page, and its buttons end it or put values back" {
    var recorder: Recorder = .{ .mod = "wingmen", .kept = .{ .page = .{ .title = "WINGMEN", .rows = &test_options } } };
    recorder.kept.values[1] = .{ .number = 0.5 };
    const pages = recorder.pages();
    var keyboard: input.Keyboard = .{};
    var typed: winmain.Typed = .{};
    var screen: ModOptions = .{};
    var context: Context = .{ .pointer = .{}, .keyboard = &keyboard, .typed = &typed, .ticks = 0, .pages = pages };
    // A mod with no page has none to show.
    try std.testing.expect(!screen.enter("other", context));
    try std.testing.expect(screen.enter("wingmen", context));
    try std.testing.expectEqual(Value{ .number = 0.5 }, screen.shown.valueOf(1));
    try std.testing.expectEqual(0, recorder.kept.sets);
    // The rows are the page screen's: the check box turns the toggle over, and an arrow steps.
    const layout: ui.page_screen.Layout = .of(placing(context.window), test_options.len);
    try std.testing.expectEqual(null, click(&screen, &keyboard, pages, layout.line(0).box().middle()));
    try std.testing.expectEqual(Value{ .boolean = false }, recorder.kept.values[0].?);
    try std.testing.expectEqual(null, click(&screen, &keyboard, pages, layout.line(1).arrow(.on).middle()));
    try std.testing.expectEqual(Value{ .number = 0.2 }, recorder.kept.values[1].?);
    try std.testing.expectEqual(2, recorder.kept.sets);
    // CANCEL CHANGES puts the values back as the screen opened them, RESET DEFAULTS the defaults.
    try std.testing.expectEqual(null, click(&screen, &keyboard, pages, settings.Button.cancel_changes.rect().centre()));
    try std.testing.expectEqual(Value{ .boolean = true }, recorder.kept.values[0].?);
    try std.testing.expectEqual(Value{ .number = 0.5 }, recorder.kept.values[1].?);
    try std.testing.expectEqual(null, click(&screen, &keyboard, pages, settings.Button.reset_defaults.rect().centre()));
    try std.testing.expectEqual(Value{ .number = 0.35 }, recorder.kept.values[1].?);
    // The pointer over a button lights it.
    context.pointer = .{ .at = settings.Button.ok.rect().centre() };
    _ = screen.frame(context);
    try std.testing.expectEqual(Item{ .extra = @backingInt(settings.Button.ok) }, screen.shown.lit.?);
    // OK, MAIN MENU and Escape end the screen.
    try std.testing.expectEqual(settings.End.back, click(&screen, &keyboard, pages, settings.Button.ok.rect().centre()).?);
    try std.testing.expectEqual(settings.End.main_menu, click(&screen, &keyboard, pages, settings.Button.leave.rect().centre()).?);
    keyboard.down[input.scan.escape] = true;
    context.pointer = .{};
    try std.testing.expectEqual(settings.End.back, screen.frame(context).?);
}

test "a text option takes the keyboard's characters, and Enter keeps the line" {
    const options = [_]Option{.{ .key = "callsign", .label = "CALL SIGN", .description = "", .default = .{ .text = "Viper" }, .control = .text }};
    var recorder: Recorder = .{ .mod = "pilot", .kept = .{ .page = .{ .title = "PILOT", .rows = &options } } };
    const pages = recorder.pages();
    var keyboard: input.Keyboard = .{};
    var typed: winmain.Typed = .{};
    var screen: ModOptions = .{};
    var context: Context = .{ .pointer = .{}, .keyboard = &keyboard, .typed = &typed, .ticks = 0, .pages = pages };
    try std.testing.expect(screen.enter("pilot", context));
    const box = ui.page_screen.Layout.of(placing(context.window), options.len).line(0).textBox().middle();
    try std.testing.expectEqual(null, click(&screen, &keyboard, pages, box));
    try std.testing.expect(screen.takesText());
    context.pointer = .{ .at = box };
    for ("s!" ++ [_]u8{hud.backspace}) |character| {
        typed.push(character);
        _ = screen.frame(context);
    }
    // Escape puts the line back, and leaves the screen open.
    keyboard.down[input.scan.escape] = true;
    try std.testing.expectEqual(null, screen.frame(context));
    keyboard.down[input.scan.escape] = false;
    try std.testing.expect(!screen.takesText());
    try std.testing.expectEqual(0, recorder.kept.sets);
    try std.testing.expectEqual(null, click(&screen, &keyboard, pages, box));
    typed.push('2');
    _ = screen.frame(context);
    keyboard.down[@backingInt(input.Key.enter)] = true;
    _ = screen.frame(context);
    try std.testing.expectEqualStrings("Viper2", recorder.kept.values[0].?.text);
}
