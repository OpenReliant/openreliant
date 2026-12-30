//! The restart screen (`restart_screen`, `0x0043EB80`), which `WinMain` turns to after a mission of
//! the campaign the pilot did not come through (`winmain.afterMission`): REPLAY MISSION FROM
//! BRIEFING, REPLAY MISSION FROM LAUNCH and MAIN MENU, over `interface\restart.spr`'s picture. It
//! fades in by the palette's brightness, takes the first press on a choice's button, and fades out
//! again. Its drawing (`restart_screen_draw`, `0x0043ED90`) is the render hook it puts in
//! `sr + 0x88`.

const std = @import("std");

const hooks = @import("../../hooks.zig");
const input = @import("../../input.zig");
const create = @import("../create.zig");
const hud = @import("../hud.zig");
const canvas_module = @import("canvas.zig");
const skin = @import("skin.zig");
const ui = @import("../../ui.zig");
const Canvas = canvas_module.Canvas;
const Label = ui.sheet.Label;
const Pointer = canvas_module.Pointer;
const Area = ui.layout.Area;

/// The screen's shapes (`0x0051D4D0`): its picture, a lit button, and the pointer's frames.
pub const shapes_name = "interface\\restart.spr";

/// What the screen offers, in the order of its buttons.
pub const Choice = enum {
    /// The name scripts know these values by.
    pub const script_name = "RestartChoice";

    /// The choice where a script's handler stops the screen without choosing one: MAIN MENU, as
    /// Escape chooses.
    pub const stopped: Choice = .main_menu;

    /// REPLAY MISSION FROM BRIEFING: the game as the mission began (`restart_load`), and the
    /// mission's briefing.
    replay_from_briefing,
    /// REPLAY MISSION FROM LAUNCH: the game as the mission began, and the mission flown again at
    /// once.
    replay_from_launch,
    /// MAIN MENU, or Escape: the front end's main menu.
    main_menu,
};

/// `restart_screen` (`0x0043EB80`): the screen until the player chooses, which `shown` runs in a
/// loop of its own. Scripts can hook it, and choose without the screen.
pub fn choose(all: *create.Objects, shown: Shown) Choice {
    if (hooks.enter(.restart_screen, choose, .{ all, shown })) |done| return done;
    return shown.run(shown.context);
}

/// What shows the screen in a loop of its own until the player chooses (`choose`).
pub const Shown = struct {
    context: *anyopaque,
    run: *const fn (context: *anyopaque) Choice,
};

/// Where the pointer finds each choice's button (`0x0043EB8B` on).
pub const rects = std.EnumArray(Choice, Area).init(.{
    .replay_from_briefing = .{ .x = 162, .y = 371, .width = 30, .height = 21 },
    .replay_from_launch = .{ .x = 162, .y = 398, .width = 30, .height = 21 },
    .main_menu = .{ .x = 162, .y = 425, .width = 30, .height = 21 },
});

/// Where a choice's button is lit under the pointer (`0x0043EE67` to `0x0043EEA3`), and where its
/// label, a string of the game's, is written (`0x0043EEBC` on).
const lit_at = std.EnumArray(Choice, [2]i32).init(.{
    .replay_from_briefing = .{ 164, 373 },
    .replay_from_launch = .{ 164, 400 },
    .main_menu = .{ 164, 427 },
});
const labels = std.EnumArray(Choice, Label).init(.{
    .replay_from_briefing = .string(0x32D, .{ 199, 374 }, .left),
    .replay_from_launch = .string(0x32E, .{ 199, 402 }, .left),
    .main_menu = .string(0x32F, .{ 199, 428 }, .left),
});

/// The picture and the lit button (`0x0043EE37`, `0x0043EE71`), and where the picture stands
/// (`0x0043EE33`).
const picture_shape = 0x12;
const lit_shape = 0x13;
const picture_at: [2]i32 = .{ 1, 1 };

/// The labels' colour (`interface_palette_ramp`, `0x0043EEB2`): orange.
const palette = skin.paletteWith(.{ .plain = hud.rgb(0xFE851A) });

/// How much brighter the screen grows each game tick as it fades in, and darker as it fades out
/// (`0x004DC64C`): from dark to full in 30.
const fade_step: f32 = 1.0 / 30.0;

/// The screen's state.
pub const Restart = struct {
    /// How bright it is drawn (`palette_ramp_brightness`, `0x005202F0`), from dark.
    brightness: f32 = 0,
    /// The button under the pointer (`0x005201A0`), which stays lit as the screen fades out.
    under: ?Choice = null,
    /// What was chosen, as the screen fades out, the pointer put away meanwhile (`0x0051DB50`).
    chosen: ?Choice = null,

    /// The same three outcomes serve the native buttons and a replacement
    /// page. The caller still owns the restart hook and campaign state.
    pub fn presentMenu(panel: *input.menu.Panel) ?Choice {
        panel.begin("restart", "Mission ended", "Replay the mission or leave");
        panel.reset_focus = true;
        if (panel.button("briefing", "Replay from briefing", "Return to the mission briefing")) return .replay_from_briefing;
        if (panel.button("launch", "Replay from launch", "Fly again with the same loadout")) return .replay_from_launch;
        if (panel.button("main", "Main Menu", "Leave this mission") or panel.back) return .main_menu;
        return null;
    }

    /// A pass of the screen's loop, `elapsed` game ticks after the last. Until a choice is made,
    /// it grows brighter up to full, Escape chooses MAIN MENU, and a press on a button chooses its
    /// choice at once (`0x0043EC9F`). Then it grows darker, and ends with the choice once dark, or
    /// at once as Escape is pressed again (`0x0043ECF7` on).
    pub fn frame(screen: *Restart, pointer: Pointer, devices: *input.Devices, elapsed: u32) ?Choice {
        const nav = &devices.navigation;
        if (nav.panel) |panel| return presentMenu(panel);
        const focus = nav.native();
        const escaped = devices.keyboard.pressed(input.scan.escape, .none, true) or nav.action == .back;
        const step = @as(f32, @floatFromInt(elapsed)) * fade_step;
        if (screen.chosen) |chosen| {
            if (escaped) return chosen;
            screen.brightness -= step;
            if (screen.brightness >= 0) return null;
            screen.brightness = 0;
            return chosen;
        }
        screen.brightness = @min(screen.brightness + step, 1);
        if (escaped) {
            screen.chosen = .main_menu;
            return null;
        }
        if (focus) |keys| {
            nav.hint = .{};
            screen.under = keys.choose(Choice, screen.under, std.enums.values(Choice));
            if (keys.action == .accept) screen.chosen = screen.under;
        } else if (nav.pointerVisible()) {
            screen.under = ui.layout.keyAt(Choice, &rects, pointer.at);
            if (if (nav.config.enabled) nav.clicked else pointer.down) screen.chosen = screen.under;
        }
        return null;
    }

    /// `restart_screen_draw` (`0x0043ED90`), at the screen's brightness over a cleared frame: its
    /// picture, the button under the pointer lit, and the three labels in the small font. The
    /// pointer goes over it, after what scripts draw (`drawPointer`).
    pub fn draw(screen: Restart, canvas: Canvas, art: *hud.Art) canvas_module.Error!void {
        const dimmed = screen.faded(canvas);
        try dimmed.shape(art, picture_shape, picture_at);
        if (screen.under) |under| try dimmed.shape(art, lit_shape, lit_at.get(under));
        const painter: skin.Painter = .{ .canvas = dimmed, .art = art, .palette = &palette };
        for (labels.values) |label| try label.paint(painter.surface(), canvas.strings.source(), false);
    }

    /// The end of `restart_screen_draw`: the pointer, at the screen's brightness, until a choice is
    /// made (`canvas.Canvas.drawPointer`).
    pub fn drawPointer(screen: Restart, canvas: Canvas, art: *hud.Art, pointer: Pointer) canvas_module.Error!void {
        if (screen.chosen == null) try screen.faded(canvas).drawPointer(art, pointer);
    }

    /// `canvas` at the screen's brightness.
    fn faded(screen: Restart, canvas: Canvas) Canvas {
        var at_brightness = canvas;
        at_brightness.brightness = screen.brightness;
        return at_brightness;
    }
};

test Restart {
    var devices: input.Devices = .{};
    var screen: Restart = .{};
    // It fades in over 30 ticks, and stays at full.
    try std.testing.expectEqual(null, screen.frame(.{ .at = .{ 10, 10 } }, &devices, 15));
    try std.testing.expectApproxEqAbs(0.5, screen.brightness, 1e-6);
    try std.testing.expectEqual(null, screen.frame(.{ .at = .{ 10, 10 } }, &devices, 30));
    try std.testing.expectEqual(1, screen.brightness);
    // A press on REPLAY MISSION FROM LAUNCH's button chooses it, and the screen fades out with it
    // lit, then ends.
    try std.testing.expectEqual(null, screen.frame(.{ .at = .{ 170, 405 }, .down = true }, &devices, 1));
    try std.testing.expectEqual(.replay_from_launch, screen.chosen.?);
    try std.testing.expectEqual(null, screen.frame(.{ .at = .{ 10, 10 } }, &devices, 15));
    try std.testing.expectEqual(.replay_from_launch, screen.under.?);
    try std.testing.expectEqual(.replay_from_launch, screen.frame(.{ .at = .{ 10, 10 } }, &devices, 16).?);
    // Its label is not its button: a press there chooses nothing.
    screen = .{};
    _ = screen.frame(.{ .at = .{ 250, 380 }, .down = true }, &devices, 1);
    try std.testing.expectEqual(null, screen.chosen);
}

test "leaving pause retires its controls and only a new restart choice can run" {
    var panel: input.menu.Panel = .{ .allocator = std.testing.allocator };
    defer panel.reset();
    var devices: input.Devices = .{};
    const nav = &devices.navigation;
    nav.config.enabled = true;
    nav.panel = &panel;
    var screen: Restart = .{};
    var pad: input.navigation.Pad = .{ .id = 1, .family = .xbox };
    nav.update(&devices, .pause, 0, pad, false);
    pad.buttons = input.navigation.mask(.south);
    nav.update(&devices, .pause, 10, pad, false);
    panel.begin("pause", "Paused", "");
    _ = panel.button("leave", "Leave mission", "");
    try std.testing.expect(panel.select("leave", .accept, null));
    nav.leavePage();
    try std.testing.expect(panel.view(0) == null and !panel.pending and nav.action == null);
    nav.update(&devices, .menu, 20, pad, false);
    nav.update(&devices, .menu, 30, pad, false);
    try std.testing.expectEqual(null, nav.action);
    try std.testing.expectEqual(null, screen.frame(.{}, &devices, 1));
    try std.testing.expectEqualStrings("restart", panel.view(0).?.id);
    try std.testing.expect(!panel.select("leave", .accept, null));
    for ([_][]const u8{ "briefing", "launch", "main" }, std.enums.values(Choice)) |id, expected| {
        try std.testing.expect(panel.select(id, .accept, null));
        try std.testing.expectEqual(expected, screen.frame(.{}, &devices, 1).?);
        try std.testing.expectEqual(null, screen.frame(.{}, &devices, 1));
    }
    try std.testing.expect(panel.select(null, .back, null));
    try std.testing.expectEqual(Choice.main_menu, screen.frame(.{}, &devices, 1).?);
    nav.leavePage();
    try std.testing.expectEqual(null, panel.view(0));
}

test "native restart uses focus while the cursor rests on another choice" {
    var devices: input.Devices = .{};
    const nav = &devices.navigation;
    nav.config.enabled = true;
    const pointer: Pointer = .{ .at = .{ 170, 430 } };
    var screen: Restart = .{};
    var pad: input.navigation.Pad = .{ .id = 1, .family = .xbox };
    nav.update(&devices, .menu, 0, pad, false);
    _ = screen.frame(pointer, &devices, 30);
    try std.testing.expectEqual(Choice.replay_from_briefing, screen.under.?);
    pad.buttons = input.navigation.mask(.dpad_down);
    nav.update(&devices, .menu, 10, pad, false);
    _ = screen.frame(pointer, &devices, 1);
    try std.testing.expectEqual(Choice.replay_from_launch, screen.under.?);
    pad.buttons = 0;
    devices.keyboard.down[@backingInt(input.Key.enter)] = true;
    nav.update(&devices, .menu, 20, pad, false);
    _ = screen.frame(pointer, &devices, 1);
    try std.testing.expectEqual(Choice.replay_from_launch, screen.frame(pointer, &devices, 31).?);
    screen = .{};
    devices.mouse.buttons.left = true;
    nav.update(&devices, .menu, 30, pad, true);
    _ = screen.frame(pointer, &devices, 1);
    try std.testing.expectEqual(Choice.main_menu, screen.chosen.?);
}

test "Restart.drawPointer" {
    const gpa = std.testing.allocator;
    const device = @import("../../surrender/srd3d/device.zig");
    const language = @import("../language.zig");
    const spr = @import("../../../formats/spr.zig");
    var recorder: device.testing.Recorder = .{ .gpa = gpa };
    defer recorder.deinit();
    const strings: language.Language = .{ .strings = &.{} };
    var font: hud.Opened = undefined;
    const drawn: Canvas = .{ .gpa = gpa, .target = recorder.interface(), .window = .{ 640, 480 }, .fonts = .{ .large = &font, .small = &font }, .strings = &strings };
    // A set with a shape for each of the pointer's.
    const bytes = try spr.testing.paletteAndShapes(gpa, 17);
    defer gpa.free(bytes);
    var art: hud.Art = try .init(gpa, try .parse(bytes), null, null);
    defer art.deinit(gpa);
    // The pointer shows until a choice is made.
    var screen: Restart = .{};
    try screen.drawPointer(drawn, &art, .{ .at = .{ 100, 100 } });
    try std.testing.expectEqual(1, recorder.draws.items.len);
    screen.chosen = .main_menu;
    try screen.drawPointer(drawn, &art, .{ .at = .{ 100, 100 } });
    try std.testing.expectEqual(1, recorder.draws.items.len);
}
