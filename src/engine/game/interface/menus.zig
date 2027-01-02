//! OpenReliant's: StarLancer's menus as data, which the menus' layout (`ui.layout`) solves for a
//! window ([#1722](https://github.com/OpenReliant/openreliant/issues/1722)). The templates are laid
//! out on the front end's screen (`canvas.size`), which keeps its shape in any window, and their
//! panels stand where the screens' frames stand on it.
//!
//! **Improvement:** the original's screens are laid out in its code.

const std = @import("std");
const assert = std.debug.assert;

const ui = @import("../../ui.zig");
const Template = ui.layout.Template;
const canvas = @import("canvas.zig");
const audio = @import("settings/audio.zig");
const controls_tab = @import("settings/controls.zig");
const controller = @import("settings/controller.zig");
const video = @import("settings/video.zig");
const skin_module = @import("skin.zig");

/// The smallest window OpenReliant supports. Every screen is laid out to be read and used in it.
pub const smallest_window: [2]u32 = .{ 800, 600 };

/// The sizes OpenReliant's own screens are laid out by, in the screen's units, so that they look
/// alike:
///
/// - Margins, gaps and insets are whole steps of `grid`.
/// - What a frame holds starts `inset` inside it, on every side.
/// - A control between two panels stands in the middle of the gap between them.
/// - Two things the pointer can press are `least_target` or more apart, which is 24 pixels or more
///   in the smallest window, the least that WCAG 2.2 asks between targets (success criterion
///   2.5.8).
pub const grid = 4;
pub const inset = 3 * grid;
pub const least_target = 20;

/// How large OpenReliant's own screens draw what their frames hold. In the smallest window the
/// contents are as large as the screen itself, and they are never drawn with fewer pixels than
/// there. In a window 760 pixels high or more they are drawn 1.28 pixels a unit, and grow with the
/// window's height up to 1.22 of that, so that a larger window shows more rows and longer lines.
pub const density: ui.layout.Density = .{
    .reference_height = 760,
    .least = ui.screen.fit(smallest_window, canvas.size) / text_scale,
    .most = 1.22,
    .text_scale = text_scale,
    .smallest_share = 0.5,
};
const text_scale = 1.28;

/// A list and the panel beside it, as the mods screen, the GET MODS screen and the game modes
/// have them: about where the controls tab has its two panes (`0x0042CD72`, `0x0042CD90`), but on
/// the grid, as far from the screen's left edge as from its right, and taller, from y 136 down to
/// the buttons.
pub const lists: Template = .{
    .name = "lists",
    .size = canvas.size,
    .density = density,
    .panels = &.{
        .{ .name = "head", .size = .{ .units = 136 } },
        .{ .name = "body", .size = .{ .units = 250 }, .split = .columns, .margin = .{ .left = .{ .units = 44 }, .right = .{ .units = 44 } }, .gap = .{ .units = 32 } },
        .{ .name = "list", .parent = "body", .size = .{ .weight = 324 }, .drawn = .share },
        .{ .name = "details", .parent = "body", .size = .{ .weight = 196 }, .drawn = .share },
        .{ .name = "foot", .size = .{ .weight = 1 } },
    },
};

/// The controls' list of bindings (`ui.bindings`): the actions' pane from x 45 to 369 and their
/// bindings' from 401 to 596, both from y 136 to 320, as the game frames them (`0x0042CD72`,
/// `0x0042CD90`). What they hold is drawn at the share, so a large window shows more rows.
pub const controls: Template = .{
    .name = "controls",
    .size = canvas.size,
    .density = density,
    .panels = &.{
        .{ .name = "head", .size = .{ .units = 136 } },
        .{ .name = "body", .size = .{ .units = 184 }, .split = .columns, .margin = .{ .left = .{ .units = 45 }, .right = .{ .units = 44 } }, .gap = .{ .units = 32 } },
        .{ .name = "names", .parent = "body", .size = .{ .weight = 324 }, .drawn = .share },
        .{ .name = "bound", .parent = "body", .size = .{ .weight = 195 }, .drawn = .share },
        .{ .name = "foot", .size = .{ .weight = 1 } },
    },
};

/// The multiplayer browser's: the list of games from x 48 to 432 and the chosen game's panel from
/// there to 592, both from y 161 to 359, and the address's field under the list, from y 391. The
/// panel starts 14 of its own units right of where the list ends, and the field is 23 high,
/// whatever size they are drawn at.
pub const browser: Template = .{
    .name = "browser",
    .size = canvas.size,
    .density = density,
    .panels = &.{
        .{ .name = "head", .size = .{ .units = 161 } },
        .{ .name = "body", .size = .{ .units = 198 }, .split = .columns, .margin = .{ .left = .{ .units = 48 }, .right = .{ .units = 48 } } },
        .{ .name = "list", .parent = "body", .size = .{ .weight = 384 }, .drawn = .share },
        .{ .name = "details", .parent = "body", .size = .{ .weight = 160 }, .margin = .{ .left = .{ .drawn = 14 } }, .drawn = .share },
        .{ .name = "between", .size = .{ .units = 32 } },
        .{ .name = "field", .size = .{ .drawn = 23 }, .margin = .{ .left = .{ .units = 48 }, .right = .{ .units = 208 } }, .drawn = .share },
        .{ .name = "foot", .size = .{ .weight = 1 } },
    },
};

/// A page of options (`ui.page_screen`), as a mod's options have it: a list from x 45 to 565 with
/// its arrows in the column right of it, as the video tab's graphics list stands, from y 136 down
/// to the buttons. At full size it has room for eight rows and the two lines of the note under
/// them.
pub const page: Template = .{
    .name = "page",
    .size = canvas.size,
    .density = density,
    .panels = &.{
        .{ .name = "head", .size = .{ .units = 136 } },
        .{ .name = "list", .size = .{ .units = 288 }, .margin = .{ .left = .{ .units = 45 }, .right = .{ .units = 43 } }, .drawn = .share },
        .{ .name = "foot", .size = .{ .weight = 1 } },
    },
};

/// The settings screen's page, as the VIDEO tab has it: from x 45 to 597, with the list's arrows in
/// the column right of its rows, from y 120, under the tabs' labels, down to the buttons.
pub const settings: Template = .{
    .name = "settings",
    .size = canvas.size,
    .density = density,
    .panels = &.{
        .{ .name = "head", .size = .{ .units = 120 } },
        .{ .name = "page", .size = .{ .units = 290 }, .margin = .{ .left = .{ .units = 45 }, .right = .{ .units = 43 } }, .drawn = .share },
        .{ .name = "foot", .size = .{ .weight = 1 } },
    },
};

/// The templates, the skins and the pages of options by the names scripts know them by
/// (`records.ui_templates`, `records.ui_skins`, `records.ui_pages`).
pub const TemplateName = enum { lists, controls, browser, page, settings };
pub const SkinName = enum { settings, audio };
pub const PageName = enum { audio, controls, video, controller };

/// The menus' data that load scripts change: the game takes it once they have run (`install`), and
/// the screens read it from here as they are laid out and drawn. A screen's own fixed places, and
/// what is worked out from a template or a skin as OpenReliant is built, stay the original's.
pub const Data = struct {
    templates: std.EnumArray(TemplateName, Template) = .init(.{ .lists = lists, .controls = controls, .browser = browser, .page = page, .settings = settings }),
    skins: std.EnumArray(SkinName, ui.skin.Skin) = .init(.{ .settings = skin_module.settings, .audio = skin_module.audio }),
    pages: std.EnumArray(PageName, ui.page.Page) = .init(.{ .audio = audio.page, .controls = controls_tab.page, .video = video.page, .controller = controller.page }),

    /// What is wrong with it, if anything: a template's panels must stay as they are named and
    /// stand, and a page's own rows where they are, since the screens find them by their places.
    pub fn problem(data: Data) ?[]const u8 {
        for (std.enums.values(TemplateName)) |name| {
            const made = data.templates.get(name);
            if (made.problem()) |wrong| return wrong;
            const from = original.templates.get(name);
            if (made.panels.len != from.panels.len) return "a template keeps its panels";
            for (made.panels, from.panels) |given, first| {
                if (!std.mem.eql(u8, given.name, first.name) or !std.mem.eql(u8, given.parent, first.parent)) return "a template's panels keep their names and their places";
            }
        }
        for (std.enums.values(PageName)) |name| {
            const made = data.pages.get(name);
            if (made.problem()) |wrong| return wrong;
            const from = original.pages.get(name);
            if (made.rows.len < from.rows.len) return "a page keeps its rows";
            for (made.rows[0..from.rows.len], from.rows) |row, first| {
                if (!std.mem.eql(u8, row.key, first.key) or std.meta.activeTag(row.control) != std.meta.activeTag(first.control)) return "a page's own rows keep their keys and their kinds";
            }
        }
        return null;
    }
};

const original: Data = .{};
var live: Data = .{};

/// Makes `data` what the screens go by. It is checked first (`Data.problem`).
pub fn install(data: Data) void {
    assert(data.problem() == null);
    live = data;
}

/// The template `name` as the screens are laid out by it now, or the original's where it is
/// asked for as OpenReliant is built.
pub fn templateOf(name: TemplateName) Template {
    return if (@inComptime()) original.templates.get(name) else live.templates.get(name);
}

/// The skin `name` as the screens are drawn with it now, or the original's where it is asked for
/// as OpenReliant is built.
pub fn skin(name: SkinName) *const ui.skin.Skin {
    return if (@inComptime()) original.skins.getPtrConst(name) else live.skins.getPtrConst(name);
}

/// The page `name` as its screen shows it now, or the original's where it is asked for as
/// OpenReliant is built.
pub fn pageOf(name: PageName) ui.page.Page {
    return if (@inComptime()) original.pages.get(name) else live.pages.get(name);
}

/// OpenReliant's own text on the menus, by its names, with the English each shows. A translation
/// replaces a text by its name (`language.text_files.Files.named`), so the names stay as they are.
pub const named_text = ui.text.namedOf(video.page.refs() ++ video.value_text ++ audio.page.refs() ++ controller.page.refs() ++ own_text ++ @import("mod_catalogue.zig").failure_text);

/// The text the screens declare as their own (`ui.text.refsIn`).
const own_text = blk: {
    var refs: []const ui.text.Ref = &.{};
    for ([_]type{
        @import("main_menu.zig").named,
        controller.named,
        controls_tab.named,
        @import("game_options.zig").named,
        @import("in_game_options.zig").named,
        @import("mod_manager.zig").named,
        @import("mod_catalogue.zig").named,
        @import("game_modes.zig").named,
        @import("connection.zig").named,
        @import("connection/lobby.zig").named,
        @import("../hudoptions/multiplayer.zig").named,
    }) |screen| refs = refs ++ ui.text.refsIn(screen);
    break :blk refs;
};

/// Where the panel `name` stands among `template`'s, which fails the build for a name it lacks.
pub fn panel(comptime template: Template, comptime name: []const u8) usize {
    return comptime template.find(name) orelse @compileError("the template " ++ template.name ++ " has no panel " ++ name);
}

comptime {
    for ([_]Template{ lists, controls, browser, page, settings }) |template| assert(template.problem() == null);
    assert(least_target * ui.screen.fit(smallest_window, canvas.size) >= 24);
}

test density {
    // The smallest window draws the contents as large as the screen.
    try std.testing.expectEqual(1, density.share(canvas.size[1], ui.screen.fit(smallest_window, canvas.size)));
    // A large window draws them smaller, so that the frames hold more.
    try std.testing.expectApproxEqAbs(0.694, density.share(canvas.size[1], ui.screen.fit(.{ 1920, 1080 }, canvas.size)), 1e-3);
    try std.testing.expectEqual(0.5, density.share(canvas.size[1], ui.screen.fit(.{ 3840, 2160 }, canvas.size)));
}

test lists {
    const Area = ui.layout.Area;
    const solved = lists.solve(smallest_window, &.{});
    try std.testing.expectEqual(Area{ .x = 44, .y = 136, .width = 324, .height = 250 }, solved.areas[panel(lists, "list")]);
    try std.testing.expectEqual(Area{ .x = 400, .y = 136, .width = 196, .height = 250 }, solved.areas[panel(lists, "details")]);
}

test controls {
    const Area = ui.layout.Area;
    // The two panes stand where the game frames them.
    const solved = controls.solve(smallest_window, &.{});
    try std.testing.expectEqual(Area{ .x = 45, .y = 136, .width = 324, .height = 184 }, solved.areas[panel(controls, "names")]);
    try std.testing.expectEqual(Area{ .x = 401, .y = 136, .width = 195, .height = 184 }, solved.areas[panel(controls, "bound")]);
}

test browser {
    const Area = ui.layout.Area;
    const solved = browser.solve(smallest_window, &.{});
    try std.testing.expectEqual(Area{ .x = 48, .y = 161, .width = 384, .height = 198 }, solved.areas[panel(browser, "list")]);
    try std.testing.expectEqual(Area{ .x = 446, .y = 161, .width = 146, .height = 198 }, solved.areas[panel(browser, "details")]);
    try std.testing.expectEqual(Area{ .x = 48, .y = 391, .width = 384, .height = 23 }, solved.areas[panel(browser, "field")]);
}

test settings {
    const Area = ui.layout.Area;
    const solved = settings.solve(smallest_window, &.{});
    try std.testing.expectEqual(Area{ .x = 45, .y = 120, .width = 552, .height = 290 }, solved.areas[panel(settings, "page")]);
}

test named_text {
    // Every name is there once: a row's label, a choice's and a preset's, and the words the store
    // writes.
    for ([_][]const u8{ "settings.video.shadows", "settings.video.filter.crisp", "settings.video.preset.modern", "settings.value.off", "ui.custom", "ui.restart_to_apply" }) |name| {
        var found: usize = 0;
        for (named_text) |each| found += @intFromBool(std.mem.eql(u8, each.name, name));
        try std.testing.expectEqual(1, found);
    }
}

test page {
    const Area = ui.layout.Area;
    const solved = page.solve(smallest_window, &.{});
    try std.testing.expectEqual(Area{ .x = 45, .y = 136, .width = 552, .height = 288 }, solved.areas[panel(page, "list")]);
    // A large window gives the list more units of room, for more rows.
    const large = page.solve(.{ 1920, 1080 }, &.{});
    try std.testing.expect(large.areas[panel(page, "list")].height > 400);
}
