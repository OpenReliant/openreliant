//! GAME OPTIONS, screen 1 of the front end (`game_options`, `0x0042A620`), which the main menu's
//! GAME OPTIONS opens: AUDIO, CONTROL DEVICES and VIDEO by their icons, and MAIN MENU, QUIT and
//! ABOUT STARLANCER, which OpenReliant makes ABOUT OPENRELIANT (`in_game_options.About`). Its
//! drawing (`game_options_draw`, `0x0042AFB0`) is the render hook it puts in `sr + 0x88`.
//!
//! AUDIO, CONTROL DEVICES and VIDEO open the settings screen on its audio, its controls and its
//! video (`settings`).
//!
//! **Improvement:** MODS, a fourth button right of ABOUT OPENRELIANT, opens the mods screen
//! (`mod_manager`).

const std = @import("std");

const ui = @import("../../ui.zig");
const Sheet = ui.sheet.Sheet;
const Label = ui.sheet.Label;
const input = @import("../../input.zig");
const hud = @import("../hud.zig");
const canvas_module = @import("canvas.zig");
const Canvas = canvas_module.Canvas;
const Pointer = canvas_module.Pointer;
const dialog = @import("dialog.zig");
const in_game_options = @import("in_game_options.zig");
const About = in_game_options.About;
const settings = @import("settings.zig");
const skin = @import("skin.zig");

/// The screen's own text, by the names a translation replaces it by.
pub const named = struct {
    pub const mods: ui.text.Ref = .of("menu.mods", "MODS");
};

/// The menu's shapes and what it shows behind itself (`0x0042A6D7`, `0x0042A6E1`): the options'
/// picture, with the icons.
pub const shapes_name = "interface\\frntend4.spr";
pub const background_name = "interface\\main2opt.tga";

/// The menu's items, in the order of its table.
pub const Item = enum { audio, control_devices, video, main_menu, quit, about, mods };

/// The buttons' shapes, as they stand and lit (`0x0042B00B`, `0x0042B2D5`).
const button_shape = 0x1B;
const lit_button_shape = 0x1C;

/// An icon: where the pointer finds it (`0x0042A623` on), its label, in the large font under it,
/// and its shape under the pointer (`0x0042B091` on).
fn icon(area: ui.layout.Area, string: u32, label_at: [2]i32, lit_shape: usize, lit_at: [2]i32) ui.sheet.Item {
    return .{ .area = area, .lit = .{ .over = .{ .index = lit_shape, .at = lit_at } }, .label = Label.string(string, label_at, .centre).in(.large) };
}

/// A button, 25 by 16 at `at`, with its label in the small font beside it (`0x0042B3AF` on). The
/// lit shape is drawn over the button's own.
fn button(at: [2]i32, label: Label) ui.sheet.Item {
    return .{
        .area = .{ .x = at[0], .y = at[1], .width = 25, .height = 16 },
        .shape = .{ .index = button_shape, .at = at },
        .lit = .{ .over = .{ .index = lit_button_shape, .at = at } },
        .label = label,
    };
}

/// OpenReliant's own words on the menu, which a translation replaces by name.
pub const mods_label: ui.text.Ref = named.mods;

/// The menu as the toolkit lays it out: the icons, then the buttons. MODS stands right of ABOUT,
/// as QUIT stands right of MAIN MENU.
pub const sheet: Sheet(Item) = .init(.{
    .audio = icon(.{ .x = 30, .y = 165, .width = 152, .height = 127 }, 0x109, .{ 133, 319 }, 0x13, .{ 35, 155 }),
    .control_devices = icon(.{ .x = 219, .y = 165, .width = 152, .height = 127 }, 0x10A, .{ 320, 319 }, 0x14, .{ 202, 160 }),
    .video = icon(.{ .x = 408, .y = 165, .width = 152, .height = 127 }, 0x10B, .{ 511, 319 }, 0x15, .{ 392, 161 }),
    .main_menu = button(.{ 292, 441 }, .string(0xBB, .{ 288, 440 }, .right)),
    .quit = button(.{ 324, 441 }, .string(0xBC, .{ 353, 440 }, .left)),
    .about = button(.{ 292, 421 }, .{ .ref = About.title, .at = .{ 288, 420 }, .alignment = .right }),
    .mods = button(.{ 324, 421 }, .{ .ref = mods_label, .at = .{ 353, 420 } }),
});

/// The title, SELECT AN OPTION (`0x0042B2F3`).
const title: Label = Label.string(0x108, .{ 320, 95 }, .centre).in(.large);

/// The question QUIT asks (`0x0042A766`): Do you really want to Quit?
const quit_question = 0x374;

/// The movie MAIN MENU and Escape play before the main menu (`0x0042A832`).
pub const to_main_menu = "interface\\opt2main.bik";

/// Where the menu leads.
pub const Choice = union(enum) {
    /// MAIN MENU, or Escape: `to_main_menu`, then the main menu.
    main_menu,
    /// QUIT, answered YES.
    quit,
    /// MODS: the mods screen.
    mods,
    /// AUDIO, CONTROL DEVICES and VIDEO: the settings screen, on its audio (screen 3), its controls
    /// (screen 16) or its video (screen 15).
    settings: settings.Tab,
};

/// The menu's state.
pub const GameOptions = struct {
    /// The item under the pointer (`roster_item`, `0x00520130`).
    under: ?Item = null,
    show_mods: bool = true,
    /// QUIT's question, and ABOUT OPENRELIANT's box, while either is up.
    confirm: ?dialog.Confirm = null,
    about: ?About = null,

    /// A pass of the menu's loop (`0x0042A709` on): Escape and MAIN MENU go to the main menu, AUDIO,
    /// CONTROL DEVICES and VIDEO to the settings screen, MODS to the mods screen, QUIT asks first,
    /// and ABOUT opens its box.
    /// While QUIT's question or ABOUT OPENRELIANT's box is up, it takes the pass.
    pub fn frame(menu: *GameOptions, pointer: Pointer, keyboard: *input.Keyboard) ?Choice {
        return menu.navigate(pointer, keyboard, null, true);
    }

    fn shown(menu: GameOptions) Sheet(Item).Shown {
        var visible: Sheet(Item).Shown = .full;
        visible.setPresent(.mods, menu.show_mods);
        return visible;
    }

    pub fn navigate(menu: *GameOptions, pointer: Pointer, keyboard: *input.Keyboard, focus: ?input.navigation.Focus, mods: bool) ?Choice {
        menu.show_mods = mods;
        const escaped = keyboard.pressed(input.scan.escape, .none, true) or (focus != null and focus.?.action == .back);
        if (menu.about) |*about| {
            if (if (focus) |f| escaped or f.action == .accept else about.frame(pointer, escaped)) menu.about = null;
            return null;
        }
        if (menu.confirm) |*confirm| {
            const answer = confirm.respond(pointer, escaped, focus) orelse return null;
            menu.confirm = null;
            return if (answer) .quit else null;
        }
        if (escaped) return .main_menu;
        if (focus) |f| {
            const with_mods = [_]Item{ .audio, .control_devices, .video, .about, .mods, .main_menu, .quit };
            menu.under = f.choose(Item, menu.under, if (mods) &with_mods else &.{ .audio, .control_devices, .video, .about, .main_menu, .quit });
            if (f.action != .accept) return null;
        } else {
            menu.under = sheet.itemAt(menu.shown(), pointer.at);
            if (!pointer.down) return null;
        }
        return menu.activate(menu.under orelse return null);
    }

    pub fn presentMenu(menu: *GameOptions, panel: *input.menu.Panel, mods: bool) ?Choice {
        if (menu.about != null) {
            panel.begin("about", "About OpenReliant", "OpenReliant / StarLancer engine");
            if (panel.button("back", "Back", "Return to options") or panel.back) menu.about = null;
            return null;
        }
        if (menu.confirm != null) {
            const answer = panel.quit() orelse return null;
            menu.confirm = null;
            return if (answer) .quit else null;
        }
        panel.begin("options", "Options", "Select a category");
        if (panel.button("audio", "Audio", "Volumes and sound processing")) return menu.activate(.audio);
        if (panel.button("controls", "Controls", "Input device and key bindings")) return menu.activate(.control_devices);
        if (panel.button("video", "Video", "Display and graphics settings")) return menu.activate(.video);
        if (mods and panel.button("mods", "Mods", "Manage installed mods")) return menu.activate(.mods);
        if (panel.button("about", "About", "About OpenReliant")) return menu.activate(.about);
        if (panel.button("back", "Main Menu", "Return to the main menu") or panel.back) return .main_menu;
        if (panel.button("quit", "Exit Game", "Close OpenReliant")) return menu.activate(.quit);
        return null;
    }

    fn activate(menu: *GameOptions, chosen: Item) ?Choice {
        switch (chosen) {
            .audio => return .{ .settings = .audio },
            .control_devices => return .{ .settings = .controls },
            .video => return .{ .settings = .video },
            .main_menu => return .main_menu,
            .quit => menu.confirm = .{ .message = .{ .string = quit_question } },
            .about => menu.about = .{},
            .mods => return .mods,
        }
        return null;
    }

    /// `game_options_draw` (`0x0042AFB0`), over the menu's background: the buttons, the item under
    /// the pointer lit, the title and the labels, ABOUT OPENRELIANT's box or QUIT's question where
    /// either is up, and OpenReliant's version. The pointer goes over it all, after what scripts
    /// draw (`canvas.Canvas.drawPointer`). The game writes the label under the pointer white
    /// before the labels, which write over it in blue, so it stays blue.
    pub fn draw(menu: GameOptions, canvas: Canvas, art: *hud.Art, dialog_art: *hud.Art, about_art: *hud.Art) canvas_module.Error!void {
        const painter: skin.Painter = .{ .canvas = canvas, .art = art };
        const surface = painter.surface();
        const text = canvas.strings.source();
        try sheet.paintShapes(surface, menu.shown(), menu.under);
        try title.paint(surface, text, false);
        try sheet.paintLabels(surface, text, menu.shown(), menu.under);
        if (menu.about) |about| try about.draw(canvas, about_art);
        if (menu.confirm) |confirm| try confirm.draw(canvas, dialog_art);
        try canvas.drawVersion();
    }
};

test GameOptions {
    var keyboard: input.Keyboard = .{};
    var menu: GameOptions = .{};
    // The icons lead to the settings screen.
    try std.testing.expectEqual(Choice{ .settings = .controls }, menu.frame(.{ .at = .{ 300, 200 }, .down = true }, &keyboard).?);
    try std.testing.expectEqual(Choice{ .settings = .audio }, menu.frame(.{ .at = .{ 100, 200 }, .down = true }, &keyboard).?);
    try std.testing.expectEqual(Choice{ .settings = .video }, menu.frame(.{ .at = .{ 500, 200 }, .down = true }, &keyboard).?);
    // MAIN MENU at once; QUIT asks first.
    try std.testing.expectEqual(.main_menu, menu.frame(.{ .at = .{ 300, 450 }, .down = true }, &keyboard).?);
    try std.testing.expectEqual(null, menu.frame(.{ .at = .{ 330, 450 }, .down = true }, &keyboard));
    try std.testing.expect(menu.confirm != null);
    _ = menu.frame(.{ .at = .{ 295, 275 }, .down = true }, &keyboard);
    try std.testing.expectEqual(.quit, menu.frame(.{ .at = .{ 295, 275 } }, &keyboard).?);
    // MODS leads to the mods screen.
    try std.testing.expectEqual(.mods, menu.frame(.{ .at = .{ 335, 430 }, .down = true }, &keyboard).?);
    // ABOUT opens its box, which Escape closes; then Escape leads to the main menu.
    menu = .{};
    _ = menu.frame(.{ .at = .{ 300, 430 }, .down = true }, &keyboard);
    try std.testing.expect(menu.about != null);
    keyboard.down[input.scan.escape] = true;
    try std.testing.expectEqual(null, menu.frame(.{}, &keyboard));
    try std.testing.expectEqual(null, menu.about);
    keyboard.latched[input.scan.escape] = false;
    try std.testing.expectEqual(.main_menu, menu.frame(.{}, &keyboard).?);
}
