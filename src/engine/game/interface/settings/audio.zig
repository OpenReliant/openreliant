//! The settings screen's audio (`Audio`): the original's sound configuration, screen 3 of the front
//! end (`audio_screen`, `0x0042DAB0`), with its drawing (`audio_screen_draw`, `0x0042E2E0`), as a
//! page of options (`ui.page`) whose rows stand where the original lays them out on the front end's
//! screen. Its four volumes are dragged along their sliders, and change the sound at once; they are
//! written to `starlancer.ini` as the screen is left (`save`).
//!
//! **Improvement:** its 3D SOUND chooses how OpenAL Soft renders the 3D sounds, by the output,
//! for headphones or for speakers, where the game chooses one of Miles's 3D providers; REVERB and
//! COMPRESSOR turn OpenReliant's reverb and compressor on and off. OpenReliant's options change at
//! once, as the driver applies them (`settings.Own`).
//!
//! **Improvement:** a press anywhere along a slider brings its knob there, where the game takes
//! only a press on the knob.

const std = @import("std");
const Allocator = std.mem.Allocator;

const ui = @import("../../../ui.zig");
const Row = ui.page.Row;
const Value = ui.page.Value;
const Ref = ui.text.Ref;
const input = @import("../../../input.zig");
const profile = @import("../../../profile.zig");
const hud = @import("../../hud.zig");
const hog_snd = @import("../../hog_snd.zig");
const canvas_module = @import("../canvas.zig");
const Canvas = canvas_module.Canvas;
const menus = @import("../menus.zig");
const settings = @import("../settings.zig");
const Context = settings.Context;
const Own = settings.Own;
const skin = @import("../skin.zig");

const Volumes = hog_snd.Volumes;
const Volume = std.meta.FieldEnum(Volumes);

/// The volumes and OpenReliant's options as values, by their fields' names (`ui.fields`).
const volume_fields = ui.fields.Fields(Volumes, struct {});
const own_fields = ui.fields.Fields(Own.Audio, struct {});

/// Where the sliders' labels end (`0x0042E426` on), a little below their knob's top.
const slider_edge = 295;
const label_drop = 5;

/// A volume's row: its knob's top at `y`, from 0 to the loudest, 127.
fn volume(comptime which: Volume, y: i32, label: u32) Row {
    const key = @tagName(which);
    return .{ .key = key, .label = .{ .string = label }, .default = volume_fields.default(key), .control = .{ .slider = .{ .min = 0, .max = hog_snd.loudest, .step = 1 } }, .at = .{ slider_edge, y + label_drop } };
}

/// OpenReliant's own words on the tab, by the names a translation replaces them by.
fn own(comptime name: []const u8, comptime english: []const u8) Ref {
    return .of("settings.audio." ++ name, english);
}

/// A check box of OpenReliant's, where the controls have their controllers: its box at x 45, its
/// label right of it.
fn check(comptime key: []const u8, label: Ref, y: i32) Row {
    return .{ .key = key, .label = label, .default = own_fields.default(key), .control = .toggle, .beside = true, .at = .{ 45, y } };
}

/// The rows, each where the game's screen has it: SPEECH VOLUME, SOUND EFFECTS VOLUME, MUSIC
/// VOLUME and MASTER VOLUME (`0x0042E426` on), 3D SOUND (`0x2F0`), whose label ends at (291, 371)
/// (`0x0042E4E4` on), and OpenReliant's check boxes.
const rows = [_]Row{
    volume(.speech, 126, 0x576),
    volume(.effects, 186, 0x2EE),
    volume(.music, 246, 0x2EF),
    volume(.master, 306, 0x577),
    .{
        .key = "hrtf",
        .label = .{ .string = 0x2F0 },
        .default = own_fields.default("hrtf"),
        .control = .{ .choice = &.{
            .{ .value = .{ .text = @tagName(Own.Hrtf.auto) }, .label = own("hrtf.auto", "AUTOMATIC") },
            .{ .value = .{ .text = @tagName(Own.Hrtf.on) }, .label = own("hrtf.on", "HEADPHONES") },
            .{ .value = .{ .text = @tagName(Own.Hrtf.off) }, .label = own("hrtf.off", "SPEAKERS") },
        } },
        .at = .{ 291, 371 },
    },
    check("reverb", own("reverb", "REVERB"), 349),
    check("compressor", own("compressor", "COMPRESSOR"), 373),
};

/// The audio as a page. Every row has a place of its own, so no section scrolls.
pub const page: ui.page.Page = .{ .title = .{ .string = 0x109 }, .rows = &rows, .sections = &.{.{ .scrolls = false }} };

comptime {
    if (page.problem()) |problem| @compileError(problem);
}

/// The row of the effects' volume, whose knob let go tries the volume.
const effects_row: u8 = @intCast(page.find(@tagName(Volume.effects)).?);

/// The sound `stdsmp.fat` plays, once, in the middle, at its own pitch, as the effects' knob is let
/// go, to try the volume (`0x0042DF22`).
const test_sound = 14;

/// The order the volumes are written in as the screen is left (`0x0042E0AE` on).
const saved = [_]Volume{ .effects, .music, .speech, .master };

/// Where the page lies: the settings screen's panel at full size in any window, since its rows
/// keep the places the game's screen gives them.
fn placing(text: ui.text.Source) ui.page_screen.Placing {
    return .{ .skin = skin.of(.audio), .solved = menus.templateOf(.settings).solveAt(canvas_module.size, 1, &.{}), .panel = menus.panel(menus.settings, "page"), .text = text };
}

/// The page's store for one pass of the screen: the sound's volumes, which change as they are set,
/// and OpenReliant's options, which the driver is given as the pass ends (`flush`).
const Kept = struct {
    context: Context,
    own: Own.Audio,
    own_changed: bool = false,

    fn of(context: Context) Kept {
        return .{ .context = context, .own = if (context.own) |driver| driver.audio() else .{} };
    }

    fn store(kept: *Kept) ui.page.Store {
        return .{ .context = kept, .vtable = &.{ .get = get, .set = set, .state = state, .words = words } };
    }

    fn flush(kept: *Kept) void {
        if (kept.own_changed) if (kept.context.own) |driver| driver.setAudio(kept.own);
        kept.own_changed = false;
    }

    fn from(context: *anyopaque) *Kept {
        return @ptrCast(@alignCast(context));
    }

    fn get(context: *anyopaque, key: []const u8) ?Value {
        const kept = from(context);
        if (volume_fields.has(key)) return volume_fields.get(if (kept.context.sound) |sound| sound.volumes else .{}, key);
        return own_fields.get(kept.own, key);
    }

    /// **Improvement:** every volume changes as its knob moves, where the game changes the music
    /// and the master volume so, and the effects' and the speech's as the screen is left.
    ///
    /// **Improvement:** the volume is the knob's place over its travel, exactly, where the game
    /// multiplies by its rounded reciprocal (`0x004DC6A4`). The knob stands at its volume's place
    /// cut to a whole pixel, as the game cuts it (`0x0042DAF1` on).
    fn set(context: *anyopaque, key: []const u8, value: Value) void {
        const kept = from(context);
        if (volume_fields.has(key)) {
            const sound = kept.context.sound orelse return;
            if (volume_fields.set(&sound.volumes, key, value)) sound.applyVolumes();
            return;
        }
        kept.own_changed = own_fields.set(&kept.own, key, value) or kept.own_changed;
    }

    /// The HRTF and the reverb are OpenAL Soft's, which the software Miles of `--original` hasn't:
    /// they are dimmed without it.
    fn state(context: *anyopaque, key: []const u8) ui.page.State {
        const needs_openal = std.mem.eql(u8, key, "hrtf") or std.mem.eql(u8, key, "reverb");
        return if (needs_openal and !from(context).own.openal) .dimmed else .usable;
    }

    /// A volume shows its knob alone.
    fn words(_: *anyopaque, key: []const u8, _: Value, _: *[ui.page.text_room]u8) ?Ref {
        return if (volume_fields.has(key)) .none else null;
    }
};

/// The tab: the page shown, with the game's state and the driver's behind it.
pub const Audio = struct {
    shown: ui.page_screen.PageScreen = .{},

    /// `audio_screen`'s start: the page with the volumes and the options as they are, which
    /// CANCEL CHANGES puts back.
    pub fn enter(tab: *Audio, context: Context) void {
        var kept: Kept = .of(context);
        tab.shown.open(menus.pageOf(.audio), kept.store(), context.ticks);
    }

    /// A pass of the tab (`0x0042DEA4` on, `0x0042DC3C`): the pointer on the page, with `down`
    /// whether its press is the page's to take. The knob held follows the pointer and changes its
    /// volume at once, and the effects' knob let go tries its volume.
    pub fn pass(tab: *Audio, context: Context, down: bool) void {
        var kept: Kept = .of(context);
        const dragged = tab.shown.dragged;
        _ = tab.shown.pass(.{
            .selection = context.selection,
            .pointer = context.pointer.at,
            .down = down,
            .wheel = 0,
            .scroll = null,
            .ticks = context.ticks,
            .typed = .none,
        }, kept.store(), placing(context.text), &.{});
        kept.flush();
        if (dragged == effects_row and tab.shown.dragged == null) if (context.sound) |sound| {
            _ = sound.playStandard(test_sound, sound.volumes.effects, hog_snd.once, hog_snd.centre, hog_snd.own_pitch);
        };
    }

    pub fn presentMenu(tab: *Audio, context: Context, p: *@import("../../../input/menu.zig").Panel) Allocator.Error!void {
        var kept: Kept = .of(context);
        tab.shown.presentMenu(p, kept.store(), context.text);
        kept.flush();
    }

    /// Whether a press that began on the page is still down: on an item, or holding a knob.
    pub fn holdsPress(tab: *const Audio) bool {
        return tab.shown.held or tab.shown.dragged != null;
    }

    /// RESET DEFAULTS (`0x0042DC43` on): the volumes at their defaults, written at once, and
    /// OpenReliant's options at theirs.
    pub fn reset(tab: *Audio, context: Context) Allocator.Error!void {
        var kept: Kept = .of(context);
        tab.shown.reset(kept.store());
        kept.flush();
        try tab.save(context);
    }

    /// CANCEL CHANGES (`0x0042DDDA` on): the volumes and OpenReliant's options as the screen opened.
    pub fn cancel(tab: *Audio, context: Context) void {
        var kept: Kept = .of(context);
        tab.shown.cancel(kept.store());
        kept.flush();
    }

    /// As the screen is left: the volumes written to `[Sound]` (`0x0042E0AE` on).
    pub fn save(_: *Audio, context: Context) Allocator.Error!void {
        const sound = context.sound orelse return;
        for (saved) |which| try context.settings_file.writeInt(Volumes.section, Volumes.keys.get(which), switch (which) {
            inline else => |named| @field(sound.volumes, @tagName(named)),
        });
    }

    /// The page (`audio_screen_draw`, `0x0042E2E0`): the sliders with their labels, 3D SOUND with
    /// its arrows, the one under the pointer lit, and its choice, and OpenReliant's check boxes,
    /// dimmed where they can't be used.
    pub fn draw(tab: Audio, canvas: Canvas, art: *hud.Art) canvas_module.Error!void {
        const painter: skin.Painter = .{ .canvas = canvas, .art = art };
        try tab.shown.paint(painter.surface(), placing(canvas.strings.source()));
    }
};

const Recorder = settings.testing.Recorder;

/// A press and its letting go at `at`.
fn click(tab: *Audio, context: *Context, at: [2]i32) void {
    context.pointer = .{ .at = at, .down = true };
    tab.pass(context.*, true);
    context.pointer.down = false;
    tab.pass(context.*, false);
}

test "the rows stand where the game's screen has them" {
    var tab: Audio = .{};
    var recorder: ui.page.Recorder = .{ .page = page };
    tab.shown.open(page, recorder.store(), 0);
    const placed = placing(.english);
    // The music's slider starts at (313, 246), and 3D SOUND's arrows at (300, 369) and 322.
    const music = tab.shown.lineOf(placed, page.find("music").?).?;
    try std.testing.expectEqual([2]i32{ 313, 246 }, music.slider().from);
    try std.testing.expectEqual([2]i32{ 295, 251 }, music.labelAt());
    const hrtf = tab.shown.lineOf(placed, page.find("hrtf").?).?;
    try std.testing.expectEqual(ui.layout.Area{ .x = 300, .y = 369, .width = 19, .height = 26 }, hrtf.arrow(.back));
    try std.testing.expectEqual(ui.layout.Area{ .x = 322, .y = 369, .width = 19, .height = 26 }, hrtf.arrow(.on));
    try std.testing.expectEqual([2]i32{ 346, 371 }, hrtf.valueAt());
    const reverb = tab.shown.lineOf(placed, page.find("reverb").?).?;
    try std.testing.expectEqual(ui.layout.Area{ .x = 45, .y = 349, .width = 16, .height = 16 }, reverb.beside().area());
    try std.testing.expectEqual([2]i32{ 67, 349 }, reverb.beside().labelAt());
}

test "the knobs change the volumes as they are dragged" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var file: profile.File = .{ .arena = arena.allocator(), .profile = .empty };
    var devices: input.Devices = .{};
    var sound: hog_snd.Sound = .{};
    var context: Context = .{ .pointer = .{}, .devices = &devices, .settings_file = &file, .ticks = 0, .sound = &sound };
    var tab: Audio = .{};
    tab.enter(context);
    // The music's knob, at 80, stands from x 423: the pointer's button down on it holds it, and it
    // follows the pointer, the volume with it.
    context.pointer = .{ .at = .{ 427, 260 }, .down = true };
    tab.pass(context, true);
    try std.testing.expectEqual(page.find("music").?, tab.shown.dragged.?);
    try std.testing.expectEqual(80, sound.volumes.music);
    context.pointer.at = .{ 340, 262 };
    tab.pass(context, true);
    try std.testing.expectEqual(17, sound.volumes.music);
    // Past the track's start, nothing.
    context.pointer.at = .{ 100, 262 };
    tab.pass(context, true);
    try std.testing.expectEqual(0, sound.volumes.music);
    // Let go, it is held no more; CANCEL CHANGES puts the volume back, and leaving writes it.
    context.pointer.down = false;
    tab.pass(context, false);
    try std.testing.expect(!tab.holdsPress());
    tab.cancel(context);
    try std.testing.expectEqual(80, sound.volumes.music);
    sound.volumes.speech = 100;
    try tab.save(context);
    try std.testing.expectEqualStrings("100", file.profile.value("Sound", "Speechvolume").?);
}

test "3D SOUND's arrows and the check boxes change OpenReliant's options" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var file: profile.File = .{ .arena = arena.allocator(), .profile = .empty };
    var devices: input.Devices = .{};
    var sound: hog_snd.Sound = .{};
    var recorder: Recorder = .{};
    var context: Context = .{ .pointer = .{}, .devices = &devices, .settings_file = &file, .ticks = 0, .sound = &sound, .own = recorder.own() };
    var tab: Audio = .{};
    tab.enter(context);
    // The arrows step round AUTOMATIC, HEADPHONES and SPEAKERS, each step given to the driver.
    click(&tab, &context, .{ 330, 380 });
    try std.testing.expectEqual(.on, recorder.audio.hrtf);
    click(&tab, &context, .{ 305, 380 });
    click(&tab, &context, .{ 305, 380 });
    try std.testing.expectEqual(.off, recorder.audio.hrtf);
    click(&tab, &context, .{ 50, 355 });
    try std.testing.expect(!recorder.audio.reverb);
    try std.testing.expectEqual(4, recorder.given);
    // RESET DEFAULTS sets them back, and the volumes, which it writes at once.
    sound.volumes.master = 3;
    tab.enter(context);
    try tab.reset(context);
    try std.testing.expectEqual(Own.Audio{}, recorder.audio);
    try std.testing.expectEqualStrings("127", file.profile.value("Sound", "Mastervolume").?);
    // With the software Miles, the HRTF and the reverb are dimmed, and stay as they are.
    recorder.audio = .{ .openal = false };
    tab.enter(context);
    click(&tab, &context, .{ 330, 380 });
    click(&tab, &context, .{ 50, 355 });
    try std.testing.expectEqual(Own.Hrtf.auto, recorder.audio.hrtf);
    try std.testing.expect(recorder.audio.reverb);
    click(&tab, &context, .{ 50, 379 });
    try std.testing.expect(!recorder.audio.compressor);
}

test "native row adjustment changes the live mixer and cancel restores its opening value" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var file: profile.File = .{ .arena = arena.allocator(), .profile = .empty };
    var devices: input.Devices = .{};
    var sound: hog_snd.Sound = .{};
    const context: Context = .{
        .pointer = .{},
        .devices = &devices,
        .settings_file = &file,
        .ticks = 0,
        .sound = &sound,
        .selection = .{ .row = @intCast(page.find("music").?), .change = .back },
    };
    var tab: Audio = .{};
    tab.enter(context);
    tab.pass(context, false);
    try std.testing.expectEqual(79, sound.volumes.music);
    tab.cancel(context);
    try std.testing.expectEqual(80, sound.volumes.music);
}
