//! The settings screen's video (`Video`): the original's graphics configuration, screen 15 of the
//! front end (`video_screen`, `0x0042E9B0`), with its drawing (`video_screen_draw`, `0x0042F440`),
//! and OpenReliant's graphics options, as a page of the menus' toolkit (`page`, `ui.page`) with its
//! values in a store over the driver's options and the game's settings (`Kept`).
//!
//! The page has three sections. At the top, GRAPHICS, the presets' row: its arrows flip between
//! ORIGINAL, the original's look, and MODERN, OpenReliant's, and it shows CUSTOM once an option
//! differs from both. The presets set every graphics option but UI SCALE, HDR WHITE, HDR PEAK and
//! MOD EFFECTS. Below it, the graphics options in a list that scrolls, which shows three rows in the
//! smallest window and more in a larger one. Below that, RESOLUTION, FRAME RATE LIMIT, DEFAULT VIEW,
//! BRIGHTNESS and FIELD OF VIEW, with the check boxes FULL SCREEN, VSYNC, VR TRANSITIONS and CHECK
//! FOR UPDATES beside them, where the controls have their controllers.
//!
//! A change is applied and written at once, as the driver keeps it (`settings.Own`), but for the
//! options that take effect at the next start (`Own.Graphics.Running`): the original's look beneath
//! the options, the game's details, LINEAR LIGHT, COLOR DEPTH and OUTLINE FONTS. While one differs
//! from what the game runs with, RESTART TO APPLY stands on GRAPHICS' line. DEFAULT VIEW and VR
//! TRANSITIONS are written at once; the brightness changes the device's gamma ramp at once, and is
//! written as the screen is left (`save`).
//!
//! **Improvement:** RESOLUTION chooses the size OpenReliant draws its frames at, a share of the
//! window's own, where the game's chooses the display's mode. The list of graphics options is
//! OpenReliant's own, and so are its options but the game's details, which the game's video screen
//! has among its rows. FULL SCREEN, VSYNC, FRAME RATE LIMIT, FIELD OF VIEW and CHECK FOR UPDATES are
//! OpenReliant's own too. CHECK FOR UPDATES' check for a newer release takes effect at the next
//! start; its reading of the catalogue for updates to the mods, on the mods screen, takes effect at
//! once.
//!
//! Not ported: 3D RENDER MODE, which chooses the game's Direct3D device.

const std = @import("std");
const Allocator = std.mem.Allocator;

const ui = @import("../../../ui.zig");
const Ref = ui.text.Ref;
const Value = ui.page.Value;
const Row = ui.page.Row;
const Condition = ui.page.Condition;
const Step = ui.page.Step;
const steppedIndex = ui.page.steppedIndex;
const input = @import("../../../input.zig");
const profile = @import("../../../profile.zig");
const srapi = @import("../../../surrender/surrenderlib/srapi.zig");
const device = @import("../../../surrender/srd3d/device.zig");
const FrameSize = device.FrameSize;
const HdrLevels = device.HdrLevels;
const camera = @import("../../camera.zig");
const CockpitSetting = camera.CockpitSetting;
const hud = @import("../../hud.zig");
const explode = @import("../../explode.zig");
const guns = @import("../../guns.zig");
const xtrabits = @import("../../xtrabits.zig");
const canvas_module = @import("../canvas.zig");
const Canvas = canvas_module.Canvas;
const menus = @import("../menus.zig");
const mod_options = @import("../mod_options.zig");
const skin = @import("../skin.zig");
const settings = @import("../settings.zig");
const Context = settings.Context;
const Own = settings.Own;
const Display = Own.Display;
const Graphics = Own.Graphics;

/// `[Device]`, where the video settings are kept (`0x004E8628`), and the keys the screen writes:
/// the view (`0x004E8630`), the brightness (`0x004E8614`) and the transitions (`0x004E861C`).
pub const section = "Device";
pub const view_key = "View";
pub const gamma_key = "gamma";
pub const transitions_key = "Transitions";
/// The file keeps the brightness in hundredths (`0x004DC440`).
pub const gamma_scale = 100;

/// The driver's options as values, by their fields' names (`ui.fields`). A brightness in nits is
/// its number, 0 for the system's; the UI's scale is its percentage; and the colour's depth is its
/// bits, 16 or 32.
const graphics_fields = ui.fields.Fields(Graphics.Chosen, struct {
    pub const hdr_white = nits_codec;
    pub const hdr_peak = nits_codec;

    const nits_codec = struct {
        pub fn value(level: HdrLevels.Nits) ?Value {
            return .{ .number = @floatFromInt(@backingInt(level)) };
        }

        pub fn from(value_given: Value) ?HdrLevels.Nits {
            return .of(ui.fields.into(u16, value_given) orelse return null);
        }
    };

    pub const ui_scale = struct {
        pub fn value(scale: hud.UiScale) ?Value {
            return .{ .number = @floatFromInt(scale.percent) };
        }

        pub fn from(value_given: Value) ?hud.UiScale {
            return .{ .percent = ui.fields.into(u8, value_given) orelse return null };
        }
    };

    pub const sixteen_bit = struct {
        pub fn value(sixteen: bool) ?Value {
            return .{ .number = if (sixteen) 16 else 32 };
        }

        pub fn from(value_given: Value) ?bool {
            return (ui.fields.into(u8, value_given) orelse return null) == 16;
        }
    };
});

/// The display's options as values. A size is its share of the window in hundredths, or, for a
/// size in pixels, which only the settings file gives, less than nothing: its width and height
/// packed in one number. A frame rate's limit is its number, -1 for the display's rate.
const display_fields = ui.fields.Fields(Display.Chosen, struct {
    pub const size = struct {
        const side = 1 << 16;

        pub fn value(given: FrameSize) ?Value {
            return .{ .number = switch (given) {
                .share => |share| @floatFromInt(share),
                .pixels => |pixels| -@as(f64, @floatFromInt(@as(u64, @min(pixels[0], side - 1)) * side + @min(pixels[1], side - 1))),
            } };
        }

        pub fn from(value_given: Value) ?FrameSize {
            if (value_given != .number) return null;
            if (value_given.number >= 0) return .{ .share = ui.fields.into(u8, value_given) orelse return null };
            const packed_size: u64 = std.math.lossyCast(u64, -value_given.number);
            return .{ .pixels = .{ @intCast(packed_size / side % side), @intCast(packed_size % side) } };
        }
    };

    pub const frame_rate = struct {
        pub fn value(rate: ?f32) ?Value {
            return .{ .number = rate orelse -1 };
        }

        pub fn from(value_given: Value) ??f32 {
            if (value_given != .number) return null;
            return if (value_given.number < 0) @as(?f32, null) else @as(?f32, @floatCast(value_given.number));
        }
    };
});

/// The rows the game keeps, in `[Device]` and in its own state, which have no field among the
/// driver's options.
const view_row = "default_view";
const brightness_row = "brightness";
const transitions_row = "transitions";
const game_rows = [_][]const u8{ view_row, brightness_row, transitions_row };

/// OpenReliant's text `english`, which a translation replaces by the name `settings.video.` and
/// `key`.
fn own(comptime key: []const u8, comptime english: []const u8) Ref {
    return .of("settings.video." ++ key, english);
}

/// Words that several rows show for their values.
const off: Ref = .of("settings.value.off", "OFF");
const low: Ref = .of("settings.value.low", "LOW");
const high: Ref = .of("settings.value.high", "HIGH");
const system: Ref = .of("settings.value.system", "SYSTEM");
const none: Ref = .of("settings.value.none", "NONE");
const native: Ref = .of("settings.value.native", "NATIVE");
const display_rate: Ref = .of("settings.value.display", "DISPLAY");
const nits_unit: Ref = .of("settings.value.nits", "NITS");
const samples_unit: Ref = .of("settings.value.samples", "SAMPLES");

/// The text the store writes its values with, which the page itself doesn't name.
pub const value_text = [_]Ref{ off, system, none, native, display_rate, nits_unit, samples_unit, ui.page_screen.custom, ui.page_screen.restart_to_apply };

/// The game's words for a texture or a graphic detail (`0x0042F44C` on): LOW, MEDIUM and HIGH.
///
/// **Improvement:** TEXTURE DETAIL steps through all three of the file's, LOW, MEDIUM and HIGH,
/// where the game's screen steps between the first two. A texture detail the game doesn't know,
/// which caps nothing, shows as HIGH.
const detail_labels = [_]Ref{ .{ .string = 0x11D }, .{ .string = 0x11C }, .{ .string = 0x11B } };

/// The sections, from the top: GRAPHICS, the graphics options' list, and the display's rows.
const Section = enum(u8) { presets, graphics, display };

const sections = [_]ui.page.Section{ .{ .scrolls = false }, .{}, .{ .scrolls = false } };

/// The default of the row `key`: its field's.
fn defaultOf(comptime key: []const u8) Value {
    return if (comptime graphics_fields.has(key)) graphics_fields.default(key) else display_fields.default(key);
}

fn toggle(comptime key: []const u8, label: Ref, in: Section, requires: []const Condition) Row {
    return .{ .key = key, .label = label, .default = defaultOf(key), .control = .toggle, .section = @backingInt(in), .requires = requires };
}

/// A row whose arrows step through the tags of the enum `E`, in their order, each shown as its
/// label in `labels`.
fn choice(comptime key: []const u8, label: Ref, comptime E: type, comptime labels: []const Ref, requires: []const Condition) Row {
    const choices = comptime choices: {
        const tags = std.enums.values(E);
        std.debug.assert(tags.len == labels.len);
        var made: [tags.len]ui.page.Choice = undefined;
        for (&made, tags, labels) |*each, tag, words| each.* = .{ .value = .{ .text = @tagName(tag) }, .label = words };
        const final = made;
        break :choices &final;
    };
    return .{ .key = key, .label = label, .default = defaultOf(key), .control = .{ .choice = choices }, .section = @backingInt(Section.graphics), .requires = requires };
}

/// A row the store steps and writes out (`Kept.step`, `Kept.words`).
fn stepped_row(comptime key: []const u8, label: Ref, in: Section, comptime default: ?Value, requires: []const Condition) Row {
    return .{ .key = key, .label = label, .default = default orelse defaultOf(key), .control = .stepped, .section = @backingInt(in), .requires = requires };
}

const graphics_section: Section = .graphics;
const display_section: Section = .display;

/// The rows. GRAPHICS; then the graphics options, from the top: the game's own details, as its
/// video screen has them (TEXTURE DETAIL, GRAPHIC DETAIL and LIGHT MAPS, strings `0x110`, `0x111`
/// and `0x114`), then the lighting, the shadows and the shots' lights, then the frame's look, then
/// the motion, the text and the UI's size; then the display's rows, the game's RESOLUTION, DEFAULT
/// VIEW and BRIGHTNESS (`0x10E`, `0x28A`, `0x113`) in the game's order, with OpenReliant's FRAME
/// RATE LIMIT after RESOLUTION and FIELD OF VIEW last, and the check boxes beside them, the game's
/// VR TRANSITIONS (`0x2D4`) among them.
///
/// A row is dimmed without what it needs: the shadows and the material maps are drawn only where
/// each pixel is lit, the cockpit's shadows only with the shadows, the volumetric light only with
/// the bloom, whose passes it is part of, HDR only in linear light, its brightness only with HDR,
/// and 16-bit colour keeps the original's light (`platform.gpu.Settings`).
///
/// The base, the original's look beneath the options, has no row on the screen: the presets set
/// it.
const rows = [_]Row{
    .{ .key = "", .label = own("graphics", "GRAPHICS"), .default = .{ .boolean = false }, .control = .preset, .section = @backingInt(Section.presets) },
    choice("texture_detail", .{ .string = 0x110 }, xtrabits.TextureDetail, &detail_labels, &.{}),
    choice("graphic_detail", .{ .string = 0x111 }, explode.Detail, &detail_labels, &.{}),
    toggle("light_maps", .{ .string = 0x114 }, graphics_section, &.{}),
    toggle("pixel_lighting", own("pixel_lighting", "PER-PIXEL LIGHTING"), graphics_section, &.{}),
    toggle("linear_light", own("linear_light", "LINEAR LIGHT"), graphics_section, &.{.not("sixteen_bit", .{ .number = 16 })}),
    toggle("materials", own("materials", "MATERIALS"), graphics_section, &.{.on("pixel_lighting")}),
    choice("shadows", own("shadows", "SHADOWS"), Graphics.Shadows, &.{ off, low, high }, &.{.on("pixel_lighting")}),
    toggle("cockpit_shadows", own("cockpit_shadows", "COCKPIT SHADOWS"), graphics_section, &.{ .on("pixel_lighting"), .not("shadows", .{ .text = "off" }) }),
    choice("shot_lights", own("shot_lights", "SHOT LIGHTS"), guns.ShotLights, &.{ own("shot_lights.latest_two", "LATEST TWO"), own("shot_lights.every_shot", "EVERY SHOT") }, &.{}),
    toggle("real_lights", own("real_lights", "REAL LIGHTS"), graphics_section, &.{}),
    toggle("bloom", own("bloom", "BLOOM"), graphics_section, &.{}),
    toggle("volumetric_light", own("volumetric_light", "VOLUMETRIC LIGHT"), graphics_section, &.{.on("bloom")}),
    toggle("hdr", own("hdr", "HDR"), graphics_section, &.{.on("linear_light")}),
    stepped_row("hdr_white", own("hdr_white", "HDR WHITE"), graphics_section, null, &.{.on("hdr")}),
    stepped_row("hdr_peak", own("hdr_peak", "HDR PEAK"), graphics_section, null, &.{.on("hdr")}),
    toggle("dither", own("dither", "DITHER"), graphics_section, &.{}),
    choice("filter", own("filter", "TEXTURE FILTER"), Graphics.Filter, &.{ own("filter.original", "ORIGINAL"), own("filter.trilinear", "TRILINEAR"), own("filter.crisp", "CRISP") }, &.{}),
    stepped_row("samples", own("anti_aliasing", "ANTI-ALIASING"), graphics_section, null, &.{}),
    .{
        .key = "sixteen_bit",
        .label = own("color_depth", "COLOR DEPTH"),
        .default = defaultOf("sixteen_bit"),
        .control = .{ .choice = &.{
            .{ .value = .{ .number = 32 }, .label = own("color_depth.bits32", "32-BIT") },
            .{ .value = .{ .number = 16 }, .label = own("color_depth.bits16", "16-BIT") },
        } },
        .section = @backingInt(Section.graphics),
    },
    toggle("smooth_motion", own("smooth_motion", "SMOOTH MOTION"), graphics_section, &.{}),
    toggle("outline_fonts", own("outline_fonts", "OUTLINE FONTS"), graphics_section, &.{}),
    stepped_row("ui_scale", own("ui_scale", "UI SCALE"), graphics_section, null, &.{}),
    toggle("mod_effects", own("mod_effects", "MOD EFFECTS"), graphics_section, &.{}),
    hidden: {
        var base = toggle("original", own("original", "ORIGINAL LOOK"), graphics_section, &.{});
        base.shown = false;
        break :hidden base;
    },
    stepped_row("size", .{ .string = 0x10E }, display_section, null, &.{}),
    stepped_row("frame_rate", own("frame_rate", "FRAME RATE LIMIT"), display_section, null, &.{}),
    stepped_row(view_row, .{ .string = 0x28A }, display_section, .{ .number = @floatFromInt(@backingInt(default_view)) }, &.{}),
    .{ .key = brightness_row, .label = .{ .string = 0x113 }, .default = .{ .number = default_brightness }, .control = .{ .slider = brightness_range }, .section = @backingInt(Section.display) },
    .{ .key = "field_of_view", .label = own("field_of_view", "FIELD OF VIEW"), .default = defaultOf("field_of_view"), .control = .{ .slider = field_of_view_range }, .section = @backingInt(Section.display) },
    beside("fullscreen", own("fullscreen", "FULL SCREEN"), null),
    beside("vsync", own("vsync", "VSYNC"), null),
    beside(transitions_row, .{ .string = 0x2D4 }, .{ .boolean = default_transitions }),
    beside("update_check", own("update_check", "CHECK FOR UPDATES"), null),
};

/// A check box beside the display's rows.
fn beside(comptime key: []const u8, label: Ref, comptime default: ?Value) Row {
    return .{ .key = key, .label = label, .default = default orelse defaultOf(key), .control = .toggle, .section = @backingInt(Section.display), .beside = true };
}

/// The brightness's range (`0x004DC408`, `0x004DC480`), in the hundredths the file keeps it in,
/// and the field of view's, in whole degrees.
const brightness_range: Row.Range = .{ .min = 0.5, .max = 2, .step = 1.0 / @as(comptime_float, gamma_scale) };
const field_of_view_range: Row.Range = .{ .min = camera.least_field_of_view, .max = camera.most_field_of_view, .step = 1 };

/// The presets, ORIGINAL and MODERN, each with the options the driver has for it
/// (`Graphics.Preset.chosen`) but those the presets leave as they are (`Graphics.Chosen.kept`).
const presets = presets: {
    const all = std.enums.values(Graphics.Preset);
    var made: [all.len]ui.page.Preset = undefined;
    for (&made, all) |*each, preset| each.* = .{
        .name = @tagName(preset),
        .label = switch (preset) {
            .original => own("preset.original", "ORIGINAL"),
            .modern => own("preset.modern", "MODERN"),
        },
        .values = graphics_fields.values(preset.chosen(), &Graphics.Chosen.kept),
    };
    const final = made;
    break :presets final;
};

/// The VIDEO tab's page. Its title is the tab's label, which the settings screen writes.
pub const page: ui.page.Page = .{ .title = .{ .string = 0x10B }, .rows = &rows, .sections = &sections, .presets = &presets };

comptime {
    @setEvalBranchQuota(100_000);
    // The page is declared well, each of the driver's options has a row, and each row an option
    // or a setting of the game's.
    if (page.problem()) |problem| @compileError(problem);
    for (rows) |row| if (row.problem()) |problem| @compileError(row.key ++ ": " ++ problem);
    const display_names = @typeInfo(Display.Chosen).@"struct".field_names;
    const graphics_names = @typeInfo(Graphics.Chosen).@"struct".field_names;
    if (graphics_fields.mismatch(&rows, display_names ++ game_rows)) |problem| @compileError(problem);
    if (display_fields.mismatch(&rows, graphics_names ++ game_rows)) |problem| @compileError(problem);
}

/// Where the page stands in a window of `window`: the page's panel of the settings' template,
/// drawn at the template's share, with the settings screen's skin and the words of `text`.
pub fn placing(window: [2]u32, text: ui.text.Source) ui.page_screen.Placing {
    return .{ .skin = skin.of(.settings), .solved = menus.templateOf(.settings).solve(window, &.{}), .panel = menus.panel(menus.settings, "page"), .text = text };
}

/// What RESET DEFAULTS sets: the game's defaults for the view and the transitions (`0x004E5C08`,
/// `0x004E5C0C`), and the brightness of `[Device] Gamma`'s default, 100 (`0x0042EEFE`).
const default_view: CockpitSetting = .cockpit;
const default_transitions = true;
const default_brightness: f32 = 1;

/// FIELD OF VIEW's value, written past its slider: its whole degrees, and the degree sign of the
/// game's code page, 1252, which the menus' fonts have.
fn degreesText(degrees: f32, buffer: []u8) []const u8 {
    return std.mem.print(buffer, "{d}" ++ degree_sign, .{hud.round(degrees)}) catch "";
}
const degree_sign = "\xB0";

/// DEFAULT VIEW's value (`0x0042F8A6`): COCKPIT VIEW, CHASE VIEW or NO COCKPIT VIEW. A setting the
/// game doesn't know shows the last.
fn viewName(setting: CockpitSetting) u32 {
    return switch (setting) {
        .cockpit => 0x28B,
        .chase => 0x28C,
        else => 0x57F,
    };
}

/// The setting a step from `setting` (`0x0042EDFC`, `0x0042EE53`): on past the last to the first,
/// and back before the first to the last. Each looks only at the end it goes toward, so a setting
/// the game doesn't know goes back by one.
fn stepped(setting: CockpitSetting, step: Step) CockpitSetting {
    const last: i64 = std.enums.values(CockpitSetting).len - 1;
    const number: i64 = @backingInt(setting);
    return switch (step) {
        .on => if (number + 1 > last) @fromBackingInt(0) else @fromBackingInt(@intCast(number + 1)),
        .back => if (number - 1 < 0) @fromBackingInt(last) else @fromBackingInt(@intCast(number - 1)),
    };
}

/// The shares of the window's own size RESOLUTION steps through, from the window's own. Those that
/// come to fewer rows than the front end's screen has, 480, are left out.
const shares = [_]u8{ 100, 75, 50, 25 };

/// The frames' size a step from `display`'s, through the shares the window offers.
fn steppedSize(display: Display, step: Step) FrameSize {
    var offered: [shares.len]u8 = undefined;
    var count: usize = 0;
    for (shares) |share| {
        const lines = (FrameSize{ .share = share }).of(display.told.window)[1];
        if (share == 100 or lines >= canvas_module.size[1]) {
            offered[count] = share;
            count += 1;
        }
    }
    const at: ?usize = switch (display.chosen.size) {
        .share => |share| std.mem.findScalar(u8, offered[0..count], share),
        .pixels => null,
    };
    return .{ .share = offered[steppedIndex(at, count, step)] };
}

/// RESOLUTION's value: the frames' size in pixels, as the game writes the display's mode
/// (`0x004E8638`), and NATIVE before the window's own.
fn sizeText(display: Display, text: ui.text.Source, buffer: []u8) []const u8 {
    const pixels = display.chosen.size.of(display.told.window);
    const whole = std.meta.eql(display.chosen.size, FrameSize.window);
    const written = if (whole)
        std.mem.print(buffer, "{s} ({d}x{d})", .{ text.words(native), pixels[0], pixels[1] })
    else
        std.mem.print(buffer, "{d}x{d}", .{ pixels[0], pixels[1] });
    return written catch "";
}

/// The limits FRAME RATE LIMIT steps through: the display's rate, a few rates displays run at, and
/// none.
const frame_rates = [_]?f32{ null, 30, 60, 120, 144, 240, 0 };

fn steppedRate(rate: ?f32, step: Step) ?f32 {
    const at = for (frame_rates, 0..) |listed, index| {
        if (std.meta.eql(listed, rate)) break index;
    } else null;
    return frame_rates[steppedIndex(at, frame_rates.len, step)];
}

/// FRAME RATE LIMIT's value: DISPLAY, with the display's rate where it is known; NONE; or the rate.
fn rateText(rate: ?f32, refresh_rate: ?f32, text: ui.text.Source, buffer: []u8) []const u8 {
    const limit = rate orelse {
        const shown = text.words(display_rate);
        return std.mem.print(buffer, "{s} ({d})", .{ shown, hud.round(refresh_rate orelse return shown) }) catch shown;
    };
    if (limit == 0) return text.words(none);
    return std.mem.print(buffer, "{d}", .{hud.round(limit)}) catch "";
}

/// A brightness a step from `level`, through `steps`; from one between them, on to the first or
/// back to the last.
fn steppedNits(steps: []const HdrLevels.Nits, level: HdrLevels.Nits, step: Step) HdrLevels.Nits {
    return steps[steppedIndex(std.mem.findScalar(HdrLevels.Nits, steps, level), steps.len, step)];
}

/// A brightness as its row shows it: SYSTEM, its nits, or CUSTOM for one the row doesn't step to,
/// which a setting may hold.
fn nitsText(steps: []const HdrLevels.Nits, level: HdrLevels.Nits, text: ui.text.Source, buffer: []u8) []const u8 {
    if (std.mem.findScalar(HdrLevels.Nits, steps, level) == null) return text.words(ui.page_screen.custom);
    if (level == .system) return text.words(system);
    return std.mem.print(buffer, "{d} {s}", .{ @backingInt(level), text.words(nits_unit) }) catch "";
}

/// The UI's scale a step from `scale`, through `hud.UiScale.steps`; from a percentage between
/// them, on to the first or back to the last.
fn steppedScale(scale: hud.UiScale, step: Step) hud.UiScale {
    const steps = &hud.UiScale.steps;
    return .{ .percent = steps[steppedIndex(std.mem.findScalar(u8, steps, scale.percent), steps.len, step)] };
}

/// UI SCALE's value: its percentage, as a setting may hold it.
fn percentText(scale: hud.UiScale, buffer: []u8) []const u8 {
    return std.mem.print(buffer, "{d}%", .{std.math.clamp(scale.percent, hud.UiScale.least, hud.UiScale.most)}) catch "";
}

/// The samples a pixel ANTI-ALIASING steps through, as many as the GPU offers.
const sample_counts = [_]u8{ 1, 2, 4, 8 };

/// The samples a pixel the frames are drawn with: as many as chosen, up to the most the GPU offers.
fn drawnSamples(graphics: Graphics) u8 {
    return @min(graphics.chosen.samples, graphics.most_samples);
}

fn steppedSamples(graphics: Graphics, step: Step) u8 {
    const offered = (std.mem.findScalar(u8, &sample_counts, graphics.most_samples) orelse sample_counts.len - 1) + 1;
    return sample_counts[steppedIndex(std.mem.findScalar(u8, &sample_counts, drawnSamples(graphics)), offered, step)];
}

/// ANTI-ALIASING's value: OFF for one sample a pixel, which a count the row doesn't step to shows
/// as too, or the samples.
fn samplesText(samples: u8, text: ui.text.Source, buffer: []u8) []const u8 {
    if (samples == 1 or std.mem.findScalar(u8, &sample_counts, samples) == null) return text.words(off);
    return std.mem.print(buffer, "{d} {s}", .{ samples, text.words(samples_unit) }) catch "";
}

/// Sets the options' cockpit setting, and the cockpit mode the setting stands for, as the pause
/// menu's video screen sets them (`pause_screen_video`, `0x0048F260`); a mission's start sets the
/// mode so anyway. A setting that changes is written to `[Device]` (`0x0042EE3F`).
fn setView(video: settings.Video, setting: CockpitSetting, file: *profile.File) Allocator.Error!void {
    const viewing = video.viewing;
    viewing.cockpit_mode = setting.mode();
    if (viewing.cockpit_setting == setting) return;
    viewing.cockpit_setting = setting;
    try file.writeInt(section, view_key, @backingInt(setting));
}

/// Turns the transitions on or off; a change is written to `[Device]` (`0x0042EFC9` on).
fn setTransitions(video: settings.Video, on: bool, file: *profile.File) Allocator.Error!void {
    if (video.transitions.* == on) return;
    video.transitions.* = on;
    try file.writeInt(section, transitions_key, @intFromBool(on));
}

/// The rows whose values the store steps and writes out itself, and the sliders whose values it
/// writes.
const Special = enum { size, frame_rate, default_view, samples, hdr_white, hdr_peak, ui_scale, field_of_view, brightness };

/// The page's store for one pass of the screen: the driver's options as it has them, the game's
/// video settings, and what the pass changes. The driver is given the options once, as the pass
/// ends (`flush`), however many rows a preset set.
pub const Kept = struct {
    context: Context,
    graphics: Graphics,
    display: Display,
    graphics_changed: bool = false,
    display_changed: bool = false,
    /// What went wrong writing the settings file, which `flush` returns.
    failed: ?Allocator.Error = null,

    pub fn of(context: Context) Kept {
        return .{
            .context = context,
            .graphics = if (context.own) |driver| driver.graphics() else .{},
            .display = if (context.own) |driver| driver.display() else .{},
        };
    }

    pub fn store(kept: *Kept) ui.page.Store {
        return .{ .context = kept, .vtable = &.{ .get = get, .set = set, .state = state, .waits = waits, .step = step, .words = words } };
    }

    /// Gives the driver the options the pass changed, which it applies and writes.
    pub fn flush(kept: *Kept) Allocator.Error!void {
        if (kept.context.own) |driver| {
            if (kept.graphics_changed) driver.setGraphics(kept.graphics.chosen);
            if (kept.display_changed) driver.setDisplay(kept.display.chosen);
        }
        kept.graphics_changed = false;
        kept.display_changed = false;
        if (kept.failed) |err| return err;
    }

    fn from(context: *anyopaque) *Kept {
        return @ptrCast(@alignCast(context));
    }

    /// The mods' pages of options, whose values the rows that join the page read and set.
    fn mods(kept: *const Kept) ?mod_options.Pages {
        return (kept.context.own orelse return null).pages;
    }

    fn is(key: []const u8, name: []const u8) bool {
        return std.mem.eql(u8, key, name);
    }

    fn get(context: *anyopaque, key: []const u8) ?Value {
        const kept = from(context);
        if (graphics_fields.get(kept.graphics.chosen, key)) |value| return value;
        if (display_fields.get(kept.display.chosen, key)) |value| return value;
        if (mod_options.split(key)) |option| return (kept.mods() orelse return null).get(option.mod, option.key);
        const video = kept.context.video orelse return null;
        if (is(key, view_row)) return .{ .number = @floatFromInt(@backingInt(video.viewing.cockpit_setting)) };
        if (is(key, brightness_row)) return .{ .number = video.surrender.brightness };
        if (is(key, transitions_row)) return .{ .boolean = video.transitions.* };
        return null;
    }

    /// The driver's options change in the store's copy, for `flush` to give. The view and the
    /// transitions are set and written at once, and the brightness set, where the device has a
    /// gamma ramp.
    fn set(context: *anyopaque, key: []const u8, value: Value) void {
        const kept = from(context);
        if (graphics_fields.has(key)) {
            kept.graphics_changed = graphics_fields.set(&kept.graphics.chosen, key, value) or kept.graphics_changed;
            return;
        }
        if (display_fields.has(key)) {
            kept.display_changed = display_fields.set(&kept.display.chosen, key, value) or kept.display_changed;
            return;
        }
        if (mod_options.split(key)) |option| {
            if (kept.mods()) |pages| pages.set(option.mod, option.key, value);
            return;
        }
        const video = kept.context.video orelse return;
        const file = kept.context.settings_file;
        if (is(key, view_row)) {
            const setting = ui.fields.into(u32, value) orelse return;
            setView(video, @fromBackingInt(setting), file) catch |err| {
                kept.failed = err;
            };
        } else if (is(key, transitions_row)) {
            setTransitions(video, ui.fields.into(bool, value) orelse return, file) catch |err| {
                kept.failed = err;
            };
        } else if (is(key, brightness_row)) {
            if (video.gamma) video.surrender.brightness = ui.fields.into(f32, value) orelse return;
        }
    }

    /// The brightness is left out where the device has no gamma ramp or the game's video settings
    /// are not given, and HDR's brightness is dimmed where the system doesn't leave it to the
    /// player.
    fn state(context: *anyopaque, key: []const u8) ui.page.State {
        const kept = from(context);
        if (is(key, brightness_row)) {
            const video = kept.context.video orelse return .hidden;
            return if (video.gamma) .usable else .hidden;
        }
        if ((is(key, "hdr_white") or is(key, "hdr_peak")) and !kept.graphics.hdr_levels) return .dimmed;
        return .usable;
    }

    /// Whether the option `key` takes effect at the next start, and differs from what the game
    /// runs with.
    fn waits(context: *anyopaque, key: []const u8) bool {
        const kept = from(context);
        inline for (@typeInfo(Graphics.Running).@"struct".field_names) |name| {
            if (is(key, name)) return !std.meta.eql(@field(kept.graphics.chosen, name), @field(kept.graphics.running, name));
        }
        return false;
    }

    fn step(context: *anyopaque, key: []const u8, current: Value, by: Step) Value {
        const kept = from(context);
        var graphics = kept.graphics.chosen;
        var display = kept.display.chosen;
        switch (std.meta.stringToEnum(Special, key) orelse return current) {
            .size => display.size = steppedSize(kept.display, by),
            .frame_rate => display.frame_rate = steppedRate(display.frame_rate, by),
            .default_view => {
                const setting: CockpitSetting = @fromBackingInt(ui.fields.into(u32, current) orelse return current);
                return .{ .number = @floatFromInt(@backingInt(stepped(setting, by))) };
            },
            .samples => graphics.samples = steppedSamples(kept.graphics, by),
            .hdr_white => graphics.hdr_white = steppedNits(&HdrLevels.white_steps, graphics.hdr_white, by),
            .hdr_peak => graphics.hdr_peak = steppedNits(&HdrLevels.peak_steps, graphics.hdr_peak, by),
            .ui_scale => graphics.ui_scale = steppedScale(graphics.ui_scale, by),
            .field_of_view, .brightness => return current,
        }
        return graphics_fields.get(graphics, key) orelse display_fields.get(display, key) orelse current;
    }

    fn words(context: *anyopaque, key: []const u8, value: Value, buffer: *[ui.page.text_room]u8) ?Ref {
        const kept = from(context);
        const text = kept.context.text;
        const graphics = kept.graphics.chosen;
        return switch (std.meta.stringToEnum(Special, key) orelse return null) {
            .size => .{ .words = sizeText(kept.display, text, buffer) },
            .frame_rate => .{ .words = rateText(kept.display.chosen.frame_rate, kept.display.told.refresh_rate, text, buffer) },
            .default_view => .{ .string = viewName(@fromBackingInt(ui.fields.into(u32, value) orelse @backingInt(default_view))) },
            .samples => .{ .words = samplesText(drawnSamples(kept.graphics), text, buffer) },
            .hdr_white => .{ .words = nitsText(&HdrLevels.white_steps, graphics.hdr_white, text, buffer) },
            .hdr_peak => .{ .words = nitsText(&HdrLevels.peak_steps, graphics.hdr_peak, text, buffer) },
            .ui_scale => .{ .words = percentText(graphics.ui_scale, buffer) },
            .field_of_view => .{ .words = degreesText(kept.display.chosen.field_of_view, buffer) },
            .brightness => .none,
        };
    }
};

/// The tab's state: the page as the screen shows it.
pub const Video = struct {
    shown: ui.page_screen.PageScreen = .{},

    /// `video_screen`'s start: the page with the settings as they are, which CANCEL CHANGES puts
    /// back (`0x0042EA41` on).
    pub fn enter(tab: *Video, context: Context) void {
        var kept: Kept = .of(context);
        var shown_page = menus.pageOf(.video);
        // The options of the mods whose page joins the video's go in the graphics' list.
        if (kept.mods()) |pages| shown_page.rows = pages.joined(mod_options.video_parent, shown_page.rows, @backingInt(graphics_section));
        tab.shown.open(shown_page, kept.store(), context.ticks);
    }

    /// A pass of the tab (`0x0042EB15` on, `0x0042EC50`): the pointer on the page, the wheel and
    /// the keys that scroll the list, and the knob held, with `down` whether the pointer's press is
    /// the page's to take. The settings are read again each pass, since Alt and Enter and the
    /// window's size change them too.
    pub fn pass(tab: *Video, context: Context, down: bool) Allocator.Error!void {
        var kept: Kept = .of(context);
        _ = tab.shown.pass(.{
            .selection = context.selection,
            .pointer = context.pointer.at,
            .down = down,
            .wheel = context.pointer.wheel,
            .scroll = canvas_module.heldArrow(&context.devices.keyboard),
            .ticks = context.ticks,
            .typed = .none,
        }, kept.store(), placing(context.window, context.text), &.{});
        try kept.flush();
    }

    pub fn presentMenu(tab: *Video, context: Context, p: *@import("../../../input/menu.zig").Panel) Allocator.Error!void {
        var kept: Kept = .of(context);
        tab.shown.presentMenu(p, kept.store(), context.text);
        try kept.flush();
    }

    /// Whether a press that began on the page is still down: on an item, or holding a knob.
    pub fn holdsPress(tab: *const Video) bool {
        return tab.shown.held or tab.shown.dragged != null;
    }

    /// RESET DEFAULTS (`0x0042EEAA`): the view from the cockpit, the transitions on, and the
    /// brightness 1 where the device has a gamma ramp; and OpenReliant's display options and
    /// graphics options at theirs, MODERN.
    ///
    /// **Fix:** the game shows the view and the transitions reset, but takes the view for itself
    /// only as OK or MAIN MENU start its renderer again, which they do only where the mode or the
    /// detail has changed too, and the transitions never, and writes neither. OpenReliant sets
    /// them, and writes them at once.
    ///
    /// **Fix:** the game puts the brightness's knob in the middle of its track, which is 1.25,
    /// where it means 1, the file's 100 it sets beside it.
    pub fn reset(tab: *Video, context: Context) Allocator.Error!void {
        var kept: Kept = .of(context);
        tab.shown.reset(kept.store());
        try kept.flush();
    }

    /// CANCEL CHANGES (`0x0042F015`): the settings as the screen opened, the brightness where the
    /// device has a gamma ramp.
    ///
    /// **Fix:** the game shows the view and the transitions it opened with, but keeps for itself,
    /// and in the file, those chosen since, which it set and wrote as they were chosen. OpenReliant
    /// puts them back, and writes them.
    pub fn cancel(tab: *Video, context: Context) Allocator.Error!void {
        var kept: Kept = .of(context);
        tab.shown.cancel(kept.store());
        try kept.flush();
    }

    /// As the screen is left, by Escape, OK or MAIN MENU (`0x0042F2B3`, `0x0042F0AF`): the
    /// brightness written to `[Device]` in hundredths, whether the device has a gamma ramp or not.
    pub fn save(_: Video, context: Context) Allocator.Error!void {
        const video = context.video orelse return;
        try context.settings_file.writeInt(section, gamma_key, hud.round(video.surrender.brightness * gamma_scale));
    }

    /// The page (`video_screen_draw`, `0x0042F440`), laid out for a window of `window` and drawn at
    /// the template's share, so that a large window shows more of the graphics options.
    pub fn draw(tab: Video, canvas: Canvas, art: *hud.Art, window: [2]u32) canvas_module.Error!void {
        const placed = placing(window, canvas.strings.source());
        const painter: skin.Painter = .{ .canvas = canvas.drawnAt(placed.solved.share), .art = art };
        try tab.shown.paint(painter.surface(), placed);
    }
};

/// The game's video settings, for the tests: what the camera views, Surrender's state, and the
/// transitions.
const GameVideo = struct {
    viewing: camera.Viewing = .{},
    surrender: srapi.Context = .{ .projection = undefined },
    transitions: bool = true,

    fn video(kept: *GameVideo, gamma: bool) settings.Video {
        return .{ .viewing = &kept.viewing, .surrender = &kept.surrender, .gamma = gamma, .transitions = &kept.transitions };
    }
};

/// The tab in the tests, with a driver and the game's settings standing in.
const Tested = struct {
    arena: std.heap.ArenaAllocator,
    file: profile.File = undefined,
    devices: input.Devices = .{},
    recorder: settings.testing.Recorder = .{},
    game: GameVideo = .{},
    gamma: bool = true,
    window: [2]u32 = menus.smallest_window,
    ticks: u32 = 0,
    tab: Video = .{},

    fn init(tested: *Tested) void {
        tested.file = .{ .arena = tested.arena.allocator(), .profile = .empty };
        tested.tab.enter(tested.context(.{}));
    }

    fn context(tested: *Tested, pointer: canvas_module.Pointer) Context {
        return .{ .pointer = pointer, .devices = &tested.devices, .settings_file = &tested.file, .ticks = tested.ticks, .own = tested.recorder.own(), .video = tested.game.video(tested.gamma), .window = tested.window };
    }

    fn row(key: []const u8) usize {
        return page.find(key).?;
    }

    /// The line of the row `key`, the list scrolled until it shows.
    fn line(tested: *Tested, key: []const u8) ui.widgets.Line {
        const placed = placing(tested.window, .english);
        const list = &tested.tab.shown.list;
        list.rows.first = 0;
        while (tested.tab.shown.lineOf(placed, row(key)) == null) list.rows.first += 1;
        return tested.tab.shown.lineOf(placed, row(key)).?;
    }

    /// GRAPHICS' line, the presets' row, which is the page's first.
    fn presetLine(tested: *Tested) ui.widgets.Line {
        return tested.tab.shown.lineOf(placing(tested.window, .english), 0).?;
    }

    /// A click in the middle of `area` of the page's panel: the pointer there with its button up,
    /// then down.
    fn click(tested: *Tested, area: ui.layout.Area) !void {
        const at = placing(tested.window, .english).solved.onDesign(area).middle();
        try tested.tab.pass(tested.context(.{ .at = at }), false);
        try tested.tab.pass(tested.context(.{ .at = at, .down = true }), true);
        try tested.tab.pass(tested.context(.{ .at = at }), false);
    }

    fn words(tested: *Tested, key: []const u8) ![]const u8 {
        try tested.tab.pass(tested.context(.{}), false);
        var kept: Kept = .of(tested.context(.{}));
        var buffer: [ui.page.text_room]u8 = undefined;
        const ref = kept.store().words(key, kept.store().get(key).?, &buffer) orelse return "";
        return tested.arena.allocator().dupe(u8, ui.text.Source.english.words(ref));
    }
};

test "in the smallest window the tab's rows stand as the game's screen lays them out" {
    var tested: Tested = .{ .arena = .init(std.testing.allocator) };
    defer tested.arena.deinit();
    tested.init();
    const placed = placing(menus.smallest_window, .english);
    const layout = tested.tab.shown.layoutIn(placed);
    // GRAPHICS at y 121, its label ending at x 300. The list's frame a gap below its arrows, from
    // y 155 to 252, showing three rows from 162, 30 apart, with the list's arrows right of it.
    const presets_line = tested.tab.shown.lineOf(placed, 0).?;
    try std.testing.expectEqual([2]i32{ 300, 121 }, presets_line.labelAt());
    try std.testing.expectEqual(ui.layout.Area{ .x = 45, .y = 155, .width = 520, .height = 97 }, layout.frame);
    try std.testing.expectEqual(3, layout.shown());
    try std.testing.expectEqual(162, tested.line("texture_detail").y);
    try std.testing.expectEqual(222, tested.tab.shown.lineOf(placed, Tested.row("light_maps")).?.y);
    try std.testing.expectEqual([2]i32{ 570, 155 }, layout.arrows().pair.at);
    // The display's rows a gap below the frame, from y 262, with the check boxes at x 45.
    try std.testing.expectEqual(262, tested.line("size").y);
    try std.testing.expectEqual(322, tested.line(view_row).y);
    try std.testing.expectEqual(352, tested.line(brightness_row).y);
    try std.testing.expectEqual(382, tested.line("field_of_view").y);
    try std.testing.expectEqual(ui.layout.Area{ .x = 45, .y = 322, .width = 16, .height = 16 }, tested.line(transitions_row).beside().area());
    try std.testing.expectEqual(ui.layout.Area{ .x = 45, .y = 352, .width = 16, .height = 16 }, tested.line("update_check").beside().area());
    // The last knob stands above the buttons.
    const knob = tested.line("field_of_view").slider().knob(0);
    try std.testing.expect(knob.bottom() < settings.Button.ok.rect().y);
    // MOD EFFECTS, the last of the list, shows once the list is scrolled to its end.
    try std.testing.expectEqual(222, tested.line("mod_effects").y);
}

test "a larger window shows more of the graphics options, and all of them in two columns" {
    var tested: Tested = .{ .arena = .init(std.testing.allocator) };
    defer tested.arena.deinit();
    tested.init();
    const listed = rows.len - 1 - 5 - 4 - 1;
    try std.testing.expectEqual(23, listed);
    const large = tested.tab.shown.layoutIn(placing(.{ 1920, 1080 }, .english));
    try std.testing.expectEqual(1, large.columns);
    try std.testing.expectEqual(7, large.shown());
    const largest = tested.tab.shown.layoutIn(placing(.{ 3840, 2160 }, .english));
    try std.testing.expectEqual(2, largest.columns);
    try std.testing.expect(largest.shown() >= listed);
}

test degreesText {
    // Whole degrees, the game's 64 among them, with the code page's degree sign.
    var buffer: [8]u8 = undefined;
    try std.testing.expectEqualStrings("64\xB0", degreesText(camera.original_field_of_view, &buffer));
    try std.testing.expectEqualStrings("94\xB0", degreesText(camera.most_field_of_view, &buffer));
}

test stepped {
    try std.testing.expectEqual(CockpitSetting.chase, stepped(.cockpit, .on));
    try std.testing.expectEqual(CockpitSetting.none, stepped(.cockpit, .back));
    try std.testing.expectEqual(CockpitSetting.cockpit, stepped(.none, .on));
    // A setting the game doesn't know goes on to the first, and back by one.
    try std.testing.expectEqual(CockpitSetting.cockpit, stepped(@fromBackingInt(4), .on));
    try std.testing.expectEqual(@as(CockpitSetting, @fromBackingInt(4)), stepped(@fromBackingInt(5), .back));
}

test steppedSize {
    // A 2560 by 1440 window offers its own size, 75% and 50%; 25%, 360 rows, is too few.
    var display: Display = .{ .told = .{ .window = .{ 2560, 1440 } } };
    display.chosen.size = steppedSize(display, .on);
    try std.testing.expectEqual(FrameSize{ .share = 75 }, display.chosen.size);
    display.chosen.size = steppedSize(display, .on);
    display.chosen.size = steppedSize(display, .on);
    try std.testing.expectEqual(FrameSize.window, display.chosen.size);
    try std.testing.expectEqual(FrameSize{ .share = 50 }, steppedSize(display, .back));
    // A size of its own goes on to the window's.
    display.chosen.size = .{ .pixels = .{ 800, 600 } };
    try std.testing.expectEqual(FrameSize.window, steppedSize(display, .on));
    // A window too small for any share offers only its own.
    display = .{ .told = .{ .window = .{ 800, 600 } } };
    try std.testing.expectEqual(FrameSize.window, steppedSize(display, .on));
    var buffer: [40]u8 = undefined;
    try std.testing.expectEqualStrings("NATIVE (800x600)", sizeText(display, .english, &buffer));
    display = .{ .chosen = .{ .size = .{ .share = 50 } }, .told = .{ .window = .{ 2560, 1440 } } };
    try std.testing.expectEqualStrings("1280x720", sizeText(display, .english, &buffer));
}

test "a size in pixels and a frame rate's limit are kept as numbers" {
    var chosen: Display.Chosen = .{ .size = .{ .pixels = .{ 1280, 720 } }, .frame_rate = 144 };
    const size = display_fields.get(chosen, "size").?;
    try std.testing.expect(size.number < 0);
    chosen.size = .window;
    try std.testing.expect(display_fields.set(&chosen, "size", size));
    try std.testing.expectEqual(FrameSize{ .pixels = .{ 1280, 720 } }, chosen.size);
    try std.testing.expect(display_fields.set(&chosen, "frame_rate", .{ .number = -1 }));
    try std.testing.expectEqual(null, chosen.frame_rate);
    // The colour's depth is its bits, and a brightness its nits.
    var graphics: Graphics.Chosen = .{};
    try std.testing.expectEqual(Value{ .number = 32 }, graphics_fields.get(graphics, "sixteen_bit").?);
    try std.testing.expect(graphics_fields.set(&graphics, "sixteen_bit", .{ .number = 16 }));
    try std.testing.expect(graphics.sixteen_bit);
    try std.testing.expect(graphics_fields.set(&graphics, "hdr_white", .{ .number = 203 }));
    try std.testing.expectEqual(HdrLevels.Nits.of(203), graphics.hdr_white);
}

test "the frame rate's steps" {
    // The display's rate, the listed rates, then none, round again; a rate not listed goes on to
    // the display's.
    try std.testing.expectEqual(30, steppedRate(null, .on).?);
    try std.testing.expectEqual(0, steppedRate(null, .back).?);
    try std.testing.expectEqual(null, steppedRate(0, .on));
    try std.testing.expectEqual(null, steppedRate(50, .on));
    var buffer: [40]u8 = undefined;
    try std.testing.expectEqualStrings("DISPLAY (120)", rateText(null, 119.88, .english, &buffer));
    try std.testing.expectEqualStrings("DISPLAY", rateText(null, null, .english, &buffer));
    try std.testing.expectEqualStrings("NONE", rateText(0, 60, .english, &buffer));
    try std.testing.expectEqualStrings("144", rateText(144, 60, .english, &buffer));
}

test steppedScale {
    // Through the steps, round from the last to the first; from a percentage between them, on to
    // the first or back to the last.
    try std.testing.expectEqual(90, steppedScale(.{}, .on).percent);
    try std.testing.expectEqual(70, steppedScale(.{}, .back).percent);
    try std.testing.expectEqual(50, steppedScale(.{ .percent = 100 }, .on).percent);
    try std.testing.expectEqual(50, steppedScale(.{ .percent = 75 }, .on).percent);
    try std.testing.expectEqual(100, steppedScale(.{ .percent = 75 }, .back).percent);
    var buffer: [8]u8 = undefined;
    try std.testing.expectEqualStrings("80%", percentText(.{}, &buffer));
    try std.testing.expectEqualStrings("75%", percentText(.{ .percent = 75 }, &buffer));
}

test steppedNits {
    const steps = &HdrLevels.white_steps;
    try std.testing.expectEqual(HdrLevels.Nits.of(80), steppedNits(steps, .system, .on));
    try std.testing.expectEqual(HdrLevels.Nits.of(300), steppedNits(steps, .system, .back));
    try std.testing.expectEqual(HdrLevels.Nits.system, steppedNits(steps, .of(90), .on));
    var buffer: [16]u8 = undefined;
    try std.testing.expectEqualStrings("SYSTEM", nitsText(steps, .system, .english, &buffer));
    try std.testing.expectEqualStrings("203 NITS", nitsText(steps, .of(203), .english, &buffer));
    try std.testing.expectEqualStrings("CUSTOM", nitsText(steps, .of(90), .english, &buffer));
}

test "the presets set every option but those they leave, and the rows change them" {
    var tested: Tested = .{ .arena = .init(std.testing.allocator) };
    defer tested.arena.deinit();
    tested.init();
    const screen = &tested.tab.shown;
    const Preset = Graphics.Preset;
    try std.testing.expectEqual(@backingInt(Preset.modern), screen.preset().?);
    // The presets leave UI SCALE, HDR's brightness and MOD EFFECTS as they are.
    tested.recorder.graphics.chosen.ui_scale = .{ .percent = 100 };
    tested.recorder.graphics.chosen.hdr_white = .of(203);
    tested.recorder.graphics.chosen.mod_effects = false;
    try tested.tab.pass(tested.context(.{}), false);
    try std.testing.expectEqual(@backingInt(Preset.modern), screen.preset().?);
    // GRAPHICS' arrow on flips MODERN to ORIGINAL, the original's look, which waits for the next
    // start. The driver is given the options once.
    const given = tested.recorder.given;
    try tested.click(tested.presetLine().arrow(.on));
    var original = Preset.original.chosen();
    original.ui_scale = .{ .percent = 100 };
    original.hdr_white = .of(203);
    original.mod_effects = false;
    try std.testing.expectEqual(original, tested.recorder.graphics.chosen);
    try std.testing.expectEqual(given + 1, tested.recorder.given);
    try std.testing.expectEqual(@backingInt(Preset.original), screen.preset().?);
    try std.testing.expect(screen.waiting);
    // With each vertex lit, the shadows can't change: they are dimmed, and the pointer finds
    // nothing on their arrows.
    const shadows = Tested.row("shadows");
    try std.testing.expect(!screen.usable(shadows));
    try tested.click(tested.line("shadows").arrow(.on));
    try std.testing.expectEqual(Graphics.Shadows.off, tested.recorder.graphics.chosen.shadows);
    // BLOOM's box turns it on, and the options are CUSTOM.
    try std.testing.expect(!screen.usable(Tested.row("volumetric_light")));
    try tested.click(tested.line("bloom").box());
    try std.testing.expect(tested.recorder.graphics.chosen.bloom);
    try std.testing.expectEqual(null, screen.preset());
    // VOLUMETRIC LIGHT can be changed only with the bloom, whose passes it is part of.
    try std.testing.expect(screen.usable(Tested.row("volumetric_light")));
    // HDR needs linear light, which 16-bit colour has none of, and its brightness needs HDR and a
    // system that leaves it to the player.
    try std.testing.expect(!screen.usable(Tested.row("linear_light")) and !screen.usable(Tested.row("hdr")));
    // From CUSTOM, GRAPHICS' arrow back sets MODERN.
    try tested.click(tested.presetLine().arrow(.back));
    try std.testing.expectEqual(@backingInt(Preset.modern), screen.preset().?);
    try std.testing.expect(screen.usable(Tested.row("hdr")));
    try std.testing.expectEqual(tested.recorder.graphics.hdr_levels, screen.usable(Tested.row("hdr_white")));
    tested.recorder.graphics.hdr_levels = false;
    try tested.tab.pass(tested.context(.{}), false);
    try std.testing.expect(!screen.usable(Tested.row("hdr_white")));
    // RESET DEFAULTS sets OpenReliant's defaults, MODERN, which the game runs with; CANCEL CHANGES
    // puts back what the screen opened with.
    try tested.click(tested.presetLine().arrow(.on));
    try tested.tab.reset(tested.context(.{}));
    try std.testing.expectEqual(Graphics.Chosen{}, tested.recorder.graphics.chosen);
    try tested.tab.pass(tested.context(.{}), false);
    try std.testing.expect(!screen.waiting);
    try tested.click(tested.presetLine().arrow(.on));
    try tested.tab.cancel(tested.context(.{}));
    try std.testing.expectEqual(Graphics.Chosen{}, tested.recorder.graphics.chosen);
}

test "the arrows step the choices, and the list scrolls" {
    var tested: Tested = .{ .arena = .init(std.testing.allocator), .recorder = .{ .graphics = .{ .most_samples = 4 }, .display = .{ .told = .{ .window = .{ 1920, 1080 } } } } };
    defer tested.arena.deinit();
    tested.init();
    // As many samples as the GPU offers: on from 4 round to OFF, back to 2.
    try tested.click(tested.line("samples").arrow(.on));
    try std.testing.expectEqual(1, tested.recorder.graphics.chosen.samples);
    try std.testing.expectEqualStrings("OFF", try tested.words("samples"));
    try tested.click(tested.line("samples").arrow(.back));
    try tested.click(tested.line("samples").arrow(.back));
    try std.testing.expectEqual(2, tested.recorder.graphics.chosen.samples);
    try std.testing.expectEqualStrings("2 SAMPLES", try tested.words("samples"));
    // COLOR DEPTH waits for the next start.
    try tested.click(tested.line("sixteen_bit").arrow(.on));
    try std.testing.expect(tested.recorder.graphics.chosen.sixteen_bit);
    try tested.tab.pass(tested.context(.{}), false);
    try std.testing.expect(tested.tab.shown.waiting);
    // RESOLUTION steps through the shares the window offers, FRAME RATE LIMIT through its rates,
    // and FULL SCREEN and VSYNC turn over; the driver applies each at once.
    try tested.click(tested.line("size").arrow(.on));
    try std.testing.expectEqual(FrameSize{ .share = 75 }, tested.recorder.display.chosen.size);
    try std.testing.expectEqualStrings("1440x810", try tested.words("size"));
    try tested.click(tested.line("frame_rate").arrow(.back));
    try std.testing.expectEqual(0, tested.recorder.display.chosen.frame_rate.?);
    try tested.click(tested.line("fullscreen").beside().area());
    try tested.click(tested.line("vsync").beside().area());
    try std.testing.expect(tested.recorder.display.chosen.fullscreen and !tested.recorder.display.chosen.vsync);
    // The wheel scrolls the list three rows a notch, as far as it goes.
    tested.tab.shown.list.rows.first = 0;
    try tested.tab.pass(tested.context(.{ .wheel = -1 }), false);
    try std.testing.expectEqual(3, tested.tab.shown.list.rows.first);
}

test "the view and the transitions are written at once, and the brightness as the screen is left" {
    var tested: Tested = .{ .arena = .init(std.testing.allocator) };
    defer tested.arena.deinit();
    tested.init();
    // DEFAULT VIEW's arrow on: the chase view, set and written.
    try tested.click(tested.line(view_row).arrow(.on));
    try std.testing.expectEqual(CockpitSetting.chase, tested.game.viewing.cockpit_setting);
    try std.testing.expectEqualStrings("1", tested.file.profile.value(section, view_key).?);
    // VR TRANSITIONS' box turns them off.
    try tested.click(tested.line(transitions_row).beside().area());
    try std.testing.expect(!tested.game.transitions);
    try std.testing.expectEqualStrings("0", tested.file.profile.value(section, transitions_key).?);
    // The brightness's knob held at the end of its travel is 2, set at once; it is written, in
    // hundredths, as the screen is left.
    const reach = tested.line(brightness_row).slider().reach();
    try tested.click(.{ .x = reach.right() - 2, .y = reach.y, .width = 2, .height = reach.height });
    try std.testing.expectEqual(2, tested.game.surrender.brightness);
    try std.testing.expectEqual(null, tested.file.profile.value(section, gamma_key));
    try tested.tab.save(tested.context(.{}));
    try std.testing.expectEqualStrings("200", tested.file.profile.value(section, gamma_key).?);
    // The field of view's knob at its start is the least, in whole degrees, applied at once.
    const view = tested.line("field_of_view").slider().reach();
    try tested.click(.{ .x = view.x, .y = view.y, .width = 2, .height = view.height });
    try std.testing.expectEqual(camera.least_field_of_view, tested.recorder.display.chosen.field_of_view);
    try std.testing.expectEqualStrings("34\xB0", try tested.words("field_of_view"));
    // RESET DEFAULTS puts the view, the transitions and the brightness back, and CANCEL CHANGES
    // what the screen opened with.
    try tested.tab.reset(tested.context(.{}));
    try std.testing.expectEqual(default_view, tested.game.viewing.cockpit_setting);
    try std.testing.expect(tested.game.transitions);
    try std.testing.expectEqual(default_brightness, tested.game.surrender.brightness);
    try std.testing.expectEqual(Display.Chosen{}, tested.recorder.display.chosen);
}

test "the brightness has no row where the device has no gamma ramp" {
    var tested: Tested = .{ .arena = .init(std.testing.allocator), .gamma = false };
    defer tested.arena.deinit();
    tested.init();
    const placed = placing(menus.smallest_window, .english);
    try std.testing.expectEqual(null, tested.tab.shown.lineOf(placed, Tested.row(brightness_row)));
    // The list takes the room: it shows a fourth row, and the display's rows start a row lower.
    try std.testing.expectEqual(4, tested.tab.shown.layoutIn(placed).shown());
    try std.testing.expectEqual(292, tested.line("size").y);
    try std.testing.expectEqual(382, tested.line("field_of_view").y);
}
