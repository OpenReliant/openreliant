//! `C:\lancer\game\hud.cpp`: the head-up display drawn over the view. `hud_draw` (`0x004843B0`)
//! draws it once a frame; `mission_run` puts it in `sr + 0x88` and Surrender calls it while it
//! renders. [`hud.md`](../../../docs/engine/hud.md) describes the file.
//!
//! Ported so far: `hud_draw`'s order (`draw`), where an element stands, its text, the readouts,
//! the clock, the status lights with the devices' charges, the jump prompt, the player's target
//! with the keys that pick it (`targetKeys`, `drawTarget`), the eject marker, the scanner, the
//! ship status indicator in both its modes, the targeting cluster, the radar's rings, ranges and
//! contacts, the windows and what they show ([`hud/windows.zig`](hud/windows.zig)), and the
//! subtarget's parts picked out in red ([`hud/subtarget.zig`](hud/subtarget.zig)). Not yet: the
//! rest of `hud_draw`, whose other elements [`hud.md`](../../../docs/engine/hud.md) lists, and the
//! rest of what a multiplayer game adds: its scores, names and chat are drawn by
//! `openreliant/network/flight_frame.zig`.
//!
//! **Improvement:** The game draws the display with the processor, whichever renderer is running:
//! `hud_text` hands its line to `VFX_string_draw`, out of `vfx.dll`, which blits each glyph into a
//! pane a pixel at a time. OpenReliant draws a glyph as a textured rectangle through the device
//! instead, so on the GPU the display costs the processor nothing and scales without blurring. What
//! it draws is the same: a glyph's bytes index the font's own palette, as they do for
//! `VFX_character_draw`, and index 0 is left clear. The state is the engine's own, an overlay-layer
//! depth and its alpha blend. `--original` draws the same way, since OpenReliant draws the display
//! larger on a larger window (`UiScale`), where the game blitted it at its own size.

const std = @import("std");
const assert = std.debug.assert;
const Allocator = std.mem.Allocator;

const fnt = @import("../../formats/fnt.zig");
const png = @import("../../formats/png.zig");
const math = @import("../surrender/math.zig");
const ui = @import("../ui.zig");
const spr = @import("../../formats/spr.zig");
const tga = @import("../../formats/tga.zig");
const bigfile = @import("bigfile.zig");
const files = @import("../files.zig");
const camera = @import("camera.zig");
const gameobj = @import("gameobj.zig");
const hog_snd = @import("hog_snd.zig");
const input = @import("../input.zig");
const language = @import("language.zig");
const matmanager = @import("matmanager.zig");
const srtexture = @import("../surrender/surrenderlib/srtexture.zig");
const srd3d = @import("../surrender/srd3d/srd3d.zig");
const device = @import("../surrender/srd3d/device.zig");
const srapi = @import("../surrender/surrenderlib/srapi.zig");
const ai = @import("ai.zig");
const six_beacons = @import("dmscenarios/six_beacons.zig");
const tag_bomb = @import("dmscenarios/tag_bomb.zig");
const hunt_the_shadow = @import("dmscenarios/hunt_the_shadow.zig");
const vampires = @import("dmscenarios/vampires.zig");
const aigeneric = @import("aigeneric.zig");
const create = @import("create.zig");
const xtrabits = @import("xtrabits.zig");
const guns = @import("guns.zig");
const objects = @import("objects.zig");
const Random = @import("../random.zig").Random;
const collision = @import("collision.zig");
const Event = @import("table.zig").Event;
const sound3d = @import("sound3d.zig");
const main = @import("main.zig");
const vm = @import("../vm.zig");
const radio_module = @import("radio.zig");
const cbox = @import("cbox.zig");
const hudmovie = @import("hudmovie.zig");
const winmain = @import("winmain.zig");
const Clock = main.Clock;
const Vector = math.Vector;

const log = std.log.scoped(.hud);

pub const windows = @import("hud/windows.zig");
pub const outline = @import("hud/outline.zig");
pub const chase = @import("hud/chase.zig");
pub const damage = @import("hud/damage.zig");
pub const gunnery = @import("hud/gunnery.zig");
pub const key_prompt = @import("hud/key_prompt.zig");
pub const missile_display = @import("hud/missile_display.zig");
const players = @import("players.zig");
const ship_devices = @import("ship_devices.zig");
const missile_lock = @import("main/lock.zig");
pub const objectives_window = @import("hud/objectives_window.zig");
pub const power = @import("hud/power.zig");
pub const parts = @import("hud/parts.zig");
pub const radio = @import("hud/radio.zig");
pub const target_display = @import("hud/target_display.zig");
pub const subtarget = @import("hud/subtarget.zig");
pub const wing_status = @import("hud/wing_status.zig");

test {
    std.testing.refAllDecls(@This());
}

/// The display's sounds (`hud_beep`), samples 15 to 20 of `bank_stdsmp` (the table at
/// `0x00501C78`, each at a volume of 60).
pub const Beep = enum(u3) {
    /// Most of the display's keys: a countermeasure spent.
    done = 0,
    /// A window opening, and closing.
    opens = 1,
    closes = 2,
    /// A key that finds nothing to do: no countermeasure left.
    refused = 3,
    /// A device turning on, and off.
    on = 4,
    off = 5,

    /// The first of them in `bank_stdsmp`, and how loud they play (`0x00501C78`).
    const first_sample = 15;
    const volume = 60;
};

/// `hud_beep` (`0x0048CE70`): asks for the display's sound `which`, in the middle, in the four
/// cockpit views only (`camera.View.fromCockpit`); `view` is this frame's.
pub fn playBeep(asked: *hog_snd.commands.Commands, view: camera.View, which: Beep) void {
    if (!view.fromCockpit()) return;
    asked.add(.{ .sample = .{ .bank = .stdsmp, .index = Beep.first_sample + @as(u16, @backingInt(which)), .volume = Beep.volume } });
}

/// `playBeep` in `world`, where there is one and anything is heard in it.
pub fn beep(world: ?gameobj.World, which: Beep) void {
    const heard = world orelse return;
    playBeep(heard.sounds orelse return, heard.view(), which);
}

/// The display's sounds asked for where no world is at hand, which `draw` plays later in the same
/// frame: the windows' as they open and close (`windows.Windows`).
pub const Beeps = struct {
    queued: [capacity]Beep = undefined,
    count: u8 = 0,

    /// As many as a frame asks for; past them a sound is left out.
    const capacity = 8;

    pub fn add(beeps: *Beeps, which: Beep) void {
        if (beeps.count == capacity) return;
        beeps.queued[beeps.count] = which;
        beeps.count += 1;
    }

    /// Asks for each in turn (`playBeep`), where anything is heard, and empties the queue.
    pub fn play(beeps: *Beeps, sounds: ?*hog_snd.commands.Commands, view: camera.View) void {
        if (sounds) |asked| for (beeps.queued[0..beeps.count]) |which| playBeep(asked, view, which);
        beeps.count = 0;
    }

    pub fn slice(beeps: *const Beeps) []const Beep {
        return beeps.queued[0..beeps.count];
    }
};

/// The enemy lock's warning: `stdsmp`'s first sound on voice 1, looped, at `Beep.volume`.
const lock_warning_voice = 1;
const lock_warning_sample = 0;

/// What `hud_place` takes off the screen's size before working a place out, and what it adds back
/// afterwards. An element therefore keeps its place at any resolution.
const inset: i32 = 0x21;
const margin: i32 = 0x10;

/// The screen the game's window starts at (`0x004A85BC`), 640 by 480, which the front end fills
/// (`interface.canvas.size`).
pub const original_screen: [2]u32 = .{ 640, 480 };

/// **Improvement:** How large OpenReliant draws what it shows over a mission: the display, the
/// pause menu and the settings screen the pause menu opens, all at one size, which the settings
/// screen's UI SCALE sets. It is a percentage of the size the front end is drawn at, as large as
/// `original_screen` fits in the window, so the display keeps its proportions on any window. The
/// game drew its shapes and its glyphs at their own size whatever the window's: 100 on a 640 by 480
/// window, 80 on 800 by 600 and 62.5 on 1024 by 768, and smaller on today's larger screens.
pub const UiScale = struct {
    percent: u8 = 80,

    /// The percentages UI SCALE steps through.
    pub const steps = [_]u8{ 50, 60, 70, 80, 90, 100 };
    /// The least and the most a setting may hold.
    pub const least = steps[0];
    pub const most = steps[steps.len - 1];

    /// How many of the window's pixels one of the art's spans in a window of `screen`.
    pub fn of(ui_scale: UiScale, screen: [2]u32) f32 {
        return fit(screen, original_screen) * ui_scale.share();
    }

    /// The percentage as a share.
    pub fn share(ui_scale: UiScale) f32 {
        return @as(f32, @floatFromInt(ui_scale.percent)) / 100;
    }
};

comptime {
    // UI SCALE's arrows step to the default and back.
    assert(std.mem.findScalar(u8, &UiScale.steps, (UiScale{}).percent) != null);
}

/// How large something fits on a screen, and where it stands in its middle (`ui.screen`).
pub const fit = ui.screen.fit;
pub const centred = ui.screen.centred;

/// The menus' fonts in `resource.hog`, which the pause menu (`pause_menu_open`) and the front end
/// (`interface_init`) each open: the titles and labels, and the smaller text.
pub const large_menu_font = "interface\\optfnt.fnt";
pub const small_menu_font = "interface\\smlfnt2.fnt";

/// Where an element stands, for a fraction of the screen across and down and an offset in pixels
/// (`hud_place`, `0x00482E90`), drawn `scale` times its own size. `screen` is the window's size,
/// which the engine keeps at `sr + 0x1666` and `sr + 0x166A`.
///
/// The fraction is of the window itself, as the game takes it, so the display reaches the edges of
/// a window of any shape. What the display measures in its own pixels, the inset and the margin
/// and the offset, is what `scale` multiplies. At a scale of 1 this is the game's own arithmetic.
pub fn place(screen: [2]u32, offset: [2]i32, across: f32, down: f32, scale: f32) [2]i32 {
    var at: [2]i32 = undefined;
    for (&at, screen, offset, [2]f32{ across, down }) |*out, size, from, fraction| {
        const span = @as(f32, @floatFromInt(size)) - @as(f32, inset) * scale;
        out.* = round(span * fraction) + pixels(margin + from, scale);
    }
    return at;
}

/// The colour of a `0xRRGGBB` value, as `hud_palette_ramp` and the front end's text colour
/// (`0x004287C0`) take one to ramp their text through.
pub fn rgb(hex: u24) [3]f32 {
    var colour: [3]f32 = undefined;
    for (&colour, 0..) |*channel, at| {
        const shift: u5 = @intCast(16 - at * 8);
        channel.* = @as(f32, @floatFromInt((hex >> shift) & 0xFF)) / 255;
    }
    return colour;
}

/// `colour` at `brightness`, as `palette_ramp_brightness` scales a ramp: 1, or 0.5 for what a
/// menu dims.
pub fn atBrightness(colour: [3]f32, brightness: f32) [4]f32 {
    return .{ colour[0] * brightness, colour[1] * brightness, colour[2] * brightness, 1 };
}

test rgb {
    try std.testing.expectEqual([3]f32{ 1, 0, 0 }, rgb(0xFF0000));
    try std.testing.expectEqual([3]f32{ 0, 0, 1 }, rgb(0x0000FF));
    try std.testing.expectEqual([4]f32{ 0.5, 0, 0, 1 }, atBrightness(rgb(0xFF0000), 0.5));
}

/// `n` of the display's own pixels in the screen's, for a display drawn `scale` times its size,
/// rounded as `sr_round` rounds. At a scale of 1 they are as many.
pub fn pixels(n: i32, scale: f32) i32 {
    return round(@as(f32, @floatFromInt(n)) * scale);
}

/// `point` moved by an offset the display measures in its own pixels (`pixels`).
pub fn scaled(point: [2]i32, offset: [2]i32, scale: f32) [2]i32 {
    var at: [2]i32 = undefined;
    for (&at, point, offset) |*out, from, by| out.* = from + pixels(by, scale);
    return at;
}

test pixels {
    try std.testing.expectEqual(7, pixels(7, 1));
    try std.testing.expectEqual(-14, pixels(-7, 2));
    // Halves round to the even neighbour.
    try std.testing.expectEqual(4, pixels(3, 1.5));
    try std.testing.expectEqual(8, pixels(5, 1.5));
    try std.testing.expectEqual([2]i32{ 100 - 8, 20 }, scaled(.{ 100, 20 }, .{ -4, 0 }, 2));
}

/// How far apart the items of the display's grid stand, and where its first one does
/// (`hud_grid_place`, `0x00482F00`).
pub const grid_across: i32 = 0x30;
pub const grid_down: i32 = 0x26;
pub const grid_offset: [2]i32 = .{ -156, 0 };

/// Where the item of `index` stands in the grid: from half-way across the screen, two to a row.
/// The grid is measured in the display's own pixels, so `scale` carries it too.
pub fn gridPlace(screen: [2]u32, index: i32, scale: f32) [2]i32 {
    var at = place(screen, grid_offset, 0.5, 0, scale);
    at[0] += pixels(@rem(index, 2) * grid_across, scale);
    at[1] += pixels(@divTrunc(index, 2) * grid_down, scale);
    return at;
}

/// A float turned into an integer as `sr_round` (`0x004C3330`) does.
pub const round = math.round;

/// A point of the screen in pixels, unrounded.
pub const Point = @Vector(2, f32);

/// `point` in whole pixels.
fn pointOf(point: [2]i32) Point {
    return .{ @floatFromInt(point[0]), @floatFromInt(point[1]) };
}

/// `point` rounded to whole pixels as `sr_round` rounds.
fn whole(point: Point) Point {
    return .{ math.roundEven(point[0]), math.roundEven(point[1]) };
}

/// The character codes `font_open` caches the widths of. A glyph of a higher code is never drawn.
pub const cached_codes = fnt.engine_limit;

/// A font as the display draws with it (`font_open`, `0x00480D70`): the font, and the width of
/// every code it caches, which is every code below `cached_codes` that the font has a glyph for.
pub const Opened = struct {
    font: fnt.Font,
    widths: [cached_codes]u16,
    /// What a font with no palette of its own, as `smlfont.fnt`, is drawn with: VFX's global
    /// palette, which `hud_draw` makes of the display's set. Its bytes index the palette of the
    /// pane it is drawn into.
    global: ?*const [spr.palette_size]u8,
    /// How the glyphs' bytes become colours.
    paint: Paint = .palette,
    /// The pixel the original remap leaves clear in a paletted font.
    transparent_index: u8 = 0,
    /// What the GPU draws each code with, made as each is first drawn.
    images: [cached_codes]?srtexture.Image = @splat(null),
    /// **Improvement:** the outline font that stands in for it, drawn at the window's resolution
    /// over its layout (`outline`); none for the bitmap's glyphs alone.
    outline: ?*outline.Outline = null,
    /// For a font drawn through a palette that an outline font stands in for, the colour the
    /// outline's glyphs are drawn in, its ink (`standIn`); none for one drawn as levels of one
    /// colour, whose glyphs take the colour they are drawn in.
    ink: ?[3]u8 = null,
    /// The codes whose glyphs keep their bitmaps under an outline font, drawn in colours beside its
    /// ink (`standIn`).
    own_colours: std.bit_set.Static(cached_codes) = .empty,

    pub const Paint = union(enum) {
        /// Through the font's palette, or else VFX's global one, as the display's text is.
        palette,
        /// As levels of one colour, as the pause menu's text is. Its bytes are coverage levels
        /// that `menu_text_remap` sends to entries 1 to 15 of VFX's palette, which
        /// `hud_palette_ramp` sets to the colour times level / 15; level 0 is clear. A glyph is
        /// drawn in grey at level / 15 and tinted with the colour, which comes to the same.
        ///
        /// Level 16, which a few glyphs of the menus' fonts use, each in its first column, reads
        /// past the remap table into the byte after it: in the front end the low byte of
        /// `dialog_button` (`0x00520294`), -1, clear, while no dialog's button is under the
        /// pointer; in the pause menu the low byte of `audio_saved_effects`, a volume, which draws
        /// the pixel in whatever colour of the palette it picks.
        ///
        /// **Fix:** OpenReliant leaves level 16 clear, as the front end draws it.
        ramp,
        /// **Improvement:** in one colour, like `ramp`, for a font whose letters use the colours
        /// of its palette. Each byte is as strong as the share of its colour in the font's ink
        /// (`Ink`). Scripts write in the display's font this way, in the colour they give.
        inked: outline.Cover,
    };

    /// Takes the widths out of `font`, as `font_open` does with `VFX_character_width`, and keeps
    /// `global` for a font with no palette.
    pub fn open(read: fnt.Font, global: ?*const [spr.palette_size]u8) Opened {
        // In a page the font wasn't drawn for, a letter takes the room of its plain letter.
        var font = read;
        font.stand_ins = language.glyph_stand_ins;
        var opened: Opened = .{ .font = font, .widths = @splat(0), .global = global };
        const codes = @min(font.header.count, cached_codes);
        for (0..codes) |code| {
            const glyph = font.glyph(code) orelse continue;
            opened.widths[code] = @truncate(glyph.width);
        }
        return opened;
    }

    /// `font` opened to be drawn as levels of one colour, as the pause menu's fonts are.
    pub fn ramp(font: fnt.Font) Opened {
        var opened: Opened = .open(font, null);
        opened.paint = .ramp;
        return opened;
    }

    /// `font` opened to be drawn in one colour, the colour of the text: as levels (`ramp`), or by
    /// the share of each colour in its ink (`inked`) if most of its letters' and digits' pixels use
    /// colours of its palette, as the display's font's do.
    pub fn monochrome(font: fnt.Font) Opened {
        var opened: Opened = .ramp(font);
        const palette = font.palette orelse return opened;
        if (!indexesPalette(font)) return opened;
        const ink = Ink.of(font, palette) orelse return opened;
        opened.paint = .{ .inked = ink.cover };
        return opened;
    }

    /// `font` opened to be drawn the way `base` is, through its own palette only, since `base`'s
    /// global palette may not live as long.
    pub fn like(font: fnt.Font, base: Opened) Opened {
        var opened: Opened = .open(font, null);
        opened.paint = base.paint;
        return opened;
    }

    /// **Improvement:** gives the font the outline from `outlines` that replaces the font `name`,
    /// if there is one, fitted and drawn as `fitting` says.
    pub fn standIn(opened: *Opened, outlines: *outline.Outlines, name: []const u8) Allocator.Error!void {
        const ink = opened.fitting() orelse return;
        try opened.standInWith(outlines, name, ink);
    }

    fn standInWith(opened: *Opened, outlines: *outline.Outlines, name: []const u8, ink: Ink) Allocator.Error!void {
        opened.outline = try outlines.of(name, opened.font, &ink.cover) orelse return;
        opened.ink = ink.colour;
        opened.own_colours = ink.own_colours;
    }

    /// How an outline font is fitted over it and drawn (`Ink`). Over a font drawn in one colour,
    /// the outline is fitted by its levels and drawn in the text's colour. A font drawn
    /// through a palette has edges that fade to black, so the outline is fitted by how close each
    /// colour comes to its ink (the brightest colour of its letters and digits), and drawn in that
    /// ink. A glyph in a colour that its letters and digits don't use keeps its bitmap, like the
    /// display's glyphs that have colours of their own. Null for a font drawn through a palette
    /// that it doesn't have, or whose letters and digits are all black.
    pub fn fitting(opened: Opened) ?Ink {
        return switch (opened.paint) {
            .ramp => .{ .colour = null, .cover = outline.level_cover, .own_colours = .empty },
            .inked => |cover| .{ .colour = null, .cover = cover, .own_colours = .empty },
            .palette => .of(opened.font, opened.colours() orelse return null),
        };
    }

    /// The palette its glyphs' bytes index: its own, else VFX's global one; none for a font drawn
    /// in one colour.
    fn colours(opened: Opened) ?*const [spr.palette_size]u8 {
        return switch (opened.paint) {
            .palette => opened.font.palette orelse opened.global,
            .ramp, .inked => null,
        };
    }

    /// The grey that byte `index` of a glyph is drawn in, for a font drawn in one colour.
    fn level(opened: Opened, index: u8) u8 {
        return switch (opened.paint) {
            .inked => |cover| std.math.lossyCast(u8, @round(cover[index] * std.math.maxInt(u8))),
            .ramp, .palette => rampLevel(index),
        };
    }

    /// Whether byte `index` of a glyph draws a pixel according to its palette or coverage.
    fn draws(opened: Opened, index: u8) bool {
        return if (opened.paint == .palette) index != opened.transparent_index else opened.level(index) != 0;
    }

    /// The pixels of character `code`'s bitmap glyph that are drawn, in the glyph's own pixels:
    /// from the first column and row with one to past the last. Null for a glyph without any, or
    /// one the font can't draw (`glyphImage`).
    fn glyphInk(opened: Opened, code: u8) ?Clip {
        const glyph = opened.font.glyph(code) orelse return null;
        if (opened.paint == .palette and opened.colours() == null) return null;
        var box: ?Clip = null;
        for (glyph.pixels, 0..) |index, at| {
            if (!opened.draws(index)) continue;
            const x: f32 = @floatFromInt(at % glyph.width);
            const y: f32 = @floatFromInt(at / glyph.width);
            box = .joined(box, .{ .left = x, .top = y, .right = x + 1, .bottom = y + 1 });
        }
        return box;
    }

    /// Frees the glyphs the GPU was given.
    pub fn deinit(opened: *Opened, gpa: Allocator) void {
        for (&opened.images) |*image| if (image.*) |made| {
            made.deinit(gpa);
            image.* = null;
        };
    }

    /// How wide `text` is drawn, the sum of its codes' cached widths (`font_text_width`,
    /// `0x00480E10`). A code the font does not reach counts as nothing.
    pub fn textWidth(opened: Opened, text: []const u8) u32 {
        var width: u32 = 0;
        for (text) |code| {
            if (code < cached_codes) width += opened.widths[code];
        }
        return width;
    }
};

/// A font read whole, as `hog_load` reads one, and opened (`font_open`) to be drawn in the colour of
/// its text (`Opened.monochrome`), with the outline font that replaces it, if there is one
/// (`outline.Outlines`). These are the fonts of the front end, the pause menu, the loading screens,
/// the ITAC, the CD player and the simulator pod, and the fonts scripts write in.
pub const FontFile = struct {
    bytes: []u8,
    font: Opened,

    /// The font `name` of `archive`, and the outline of `outlines` that stands in for it.
    pub fn open(gpa: Allocator, archive: bigfile.Hog, name: []const u8, outlines: ?*outline.Outlines) !FontFile {
        const bytes = try archive.readFile(gpa, name);
        errdefer gpa.free(bytes);
        var font: Opened = .monochrome(try fnt.Font.parse(bytes));
        if (outlines) |made| try font.standIn(made, name);
        return .{ .bytes = bytes, .font = font };
    }

    /// `open`; null where the font is left out, which the log says.
    pub fn read(gpa: Allocator, archive: bigfile.Hog, name: []const u8, outlines: ?*outline.Outlines) ?FontFile {
        return open(gpa, archive, name, outlines) catch |err| {
            log.warn("{s} is left out: {s}", .{ name, @errorName(err) });
            return null;
        };
    }

    pub fn deinit(file: *FontFile, gpa: Allocator) void {
        file.font.deinit(gpa);
        gpa.free(file.bytes);
    }
};

/// Where a line of text stands from the place it is drawn at (`hud_text`, `0x00480E40`), as the
/// pause menu's items give it too (`hudoptions.menu.Item.Style`, three bits).
pub const Align = enum(u3) {
    left = 0,
    centre = 1,
    right = 2,
    _,
};

/// The sprite set the display's shapes come from: `HUDHARD.SPR` for the hardware renderers. The
/// original's software renderer takes `HUDSOFT.SPR`.
pub const hardware_shapes = "HUDHARD.SPR";

/// The block of the display's set that `hud_draw` makes VFX's global palette of every frame
/// under the hardware renderers (`0x00428410`), at the brightness `0x00569718` holds, which
/// `hud_init` sets to 1 and nothing changes. `VFX_shape_draw` draws a shape whose entry names no
/// palette with the global one, and no entry of a shipped set names one: so every shape of the
/// display is drawn with this block's palette, those after the set's second palette block
/// included, and the ships' schematics too. Nothing in the display makes another block the
/// global palette.
pub const global_palette_block = 0x77;

/// VFX's global palette as `hud_draw` sets it from the display's set, or null for a set whose
/// block there is no palette.
pub fn globalPalette(set: spr.Sprite) ?*const [spr.palette_size]u8 {
    return set.paletteAt(global_palette_block);
}

test globalPalette {
    // A set whose every entry but the last is empty, the last a palette of 6-bit levels.
    const count = global_palette_block + 1;
    const palette_at = @sizeOf(spr.Header) + count * @sizeOf(spr.DirectoryEntry);
    var bytes: [palette_at + spr.palette_size]u8 = undefined;
    const header: spr.Header = .{ .version = spr.magic.*, .shape_count = count };
    @memcpy(bytes[0..@sizeOf(spr.Header)], std.mem.asBytes(&header));
    for (0..count) |i| {
        const entry: spr.DirectoryEntry = .{ .offset = palette_at, .reserved = 0 };
        @memcpy(bytes[@sizeOf(spr.Header) + i * @sizeOf(spr.DirectoryEntry) ..][0..@sizeOf(spr.DirectoryEntry)], std.mem.asBytes(&entry));
    }
    for (bytes[palette_at..], 0..) |*level, i| level.* = @intCast(i % 64);
    const global = globalPalette(try .parse(&bytes)).?;
    try std.testing.expectEqual(@intFromPtr(&bytes[palette_at]), @intFromPtr(global));

    // Every line is drawn in its entry's colour, 6-bit levels widened; white without a palette.
    const art: Art = .{ .set = undefined, .images = &.{}, .pictured = &.{}, .zero_drawn = &.{}, .global = global };
    const entry = art.paletteColour(1);
    try std.testing.expectEqual(@as(f32, @floatFromInt(spr.expandLevel(3))) / 255, entry[0]);
    try std.testing.expectEqual(@as(f32, @floatFromInt(spr.expandLevel(5))) / 255, entry[2]);
    try std.testing.expectEqual(1, entry[3]);
    const bare: Art = .{ .set = undefined, .images = &.{}, .pictured = &.{}, .zero_drawn = &.{} };
    try std.testing.expectEqual([4]f32{ 1, 1, 1, 1 }, bare.paletteColour(1));

    // A set too short to hold the block has none.
    const empty = comptime std.mem.toBytes(spr.Header{ .version = spr.magic.*, .shape_count = 0 });
    try std.testing.expectEqual(null, globalPalette(try .parse(&empty)));
}

/// Logs each shape of the set `name` whose rows run past its block (`spr.Sprite.cutShort`), as a
/// broken set from a mod can hold: it draws nothing
/// ([#1079](https://github.com/OpenReliant/openreliant/issues/1079)).
pub fn warnCutShort(set: spr.Sprite, name: []const u8) void {
    for (0..set.count()) |index| {
        if (set.cutShort(index)) log.warn("{s}: shape {d} is cut short: its rows run past the end of its block, so it draws nothing", .{ name, index });
    }
}

/// A set of the display's shapes, with an image made of each shape when it's first drawn. No entry
/// in a shipped set names a palette, so VFX draws each shape with the global palette, which
/// `hud_draw` takes from the display's set. Without a global palette, a shape uses the nearest
/// palette at or before it in the set, as the tools show them. A mod's picture replaces a shape if
/// the mod has one (`Pictures`).
pub const Art = struct {
    set: spr.Sprite,
    images: []?srtexture.Image,
    /// Whether each of `images` was made from a picture (`Pictures`).
    pictured: []bool,
    /// The shapes whose pixels of index 0 are drawn whatever `index_zero` says (`drawZero`).
    zero_drawn: []bool,
    /// The palette every shape is drawn with: VFX's global palette.
    global: ?*const [spr.palette_size]u8 = null,
    /// OpenReliant's: where the pictures that stand in for the shapes are read from; the shapes
    /// alone without.
    pictures: ?Pictures = null,
    /// How the shapes' pixels of index 0 show, but for the shapes `drawZero` marks.
    index_zero: IndexZero = .clear,

    /// How a set's pixels of index 0 show. What a row skips stays clear either way.
    ///
    /// Not ported: index 0 drawn wherever else the game shows it
    /// ([#1053](https://github.com/OpenReliant/openreliant/issues/1053)).
    pub const IndexZero = enum {
        /// Left clear, as OpenReliant draws the sets.
        clear,
        /// Drawn in the palette's colour 0, as `VFX_shape_draw` (`winvfx16.dll`, `0x10003596`)
        /// draws every pixel of a row's runs: for a shape over a movie's frame copied into the
        /// frame drawn, as the rooms' crew are, or drawn into the frame over the picture behind
        /// it, as the ITAC's are.
        drawn,
    };

    /// Added by OpenReliant: the files whose pictures replace a set's shapes, such as the mods'
    /// files (`bigfile.Mods.pictures`), each named after its shape (`spr.pictureName`). A picture
    /// of any size is drawn over the shape's rectangle, at the shape's size (`drawImageAs`).
    ///
    /// **Improvement:** the original only draws the set's shapes, at 640x480.
    pub const Pictures = struct {
        files: srtexture.Files,
        /// The set's file name, which the pictures' names start from, and which outlives them.
        set: []const u8,
        /// The shape the first picture, numbered 0, stands for: a picture numbered `n` stands for
        /// shape `first + n`. A ship type's own pictures for some of the display's shapes start
        /// from the first of them (`create.Type.wire_frame`).
        first: usize = 0,
        /// Whether every picture is drawn over the rectangle of shape `first`, rather than its
        /// own shape's: a wire frame's pictures of its groups of guns lit, each the size of the
        /// whole frame.
        over_first: bool = false,

        /// The pictures in `mods` that replace the shapes of the set `set`.
        pub fn of(mods: *const bigfile.Mods, set: []const u8) Pictures {
            return .{ .files = mods.pictures(), .set = set };
        }
    };

    pub fn init(gpa: Allocator, set: spr.Sprite, global: ?*const [spr.palette_size]u8, pictures: ?Pictures) Allocator.Error!Art {
        const images = try gpa.alloc(?srtexture.Image, set.count());
        errdefer gpa.free(images);
        @memset(images, null);
        const pictured = try gpa.alloc(bool, set.count());
        errdefer gpa.free(pictured);
        @memset(pictured, false);
        const zero_drawn = try gpa.alloc(bool, set.count());
        @memset(zero_drawn, false);
        return .{ .set = set, .images = images, .pictured = pictured, .zero_drawn = zero_drawn, .global = global, .pictures = pictures };
    }

    pub fn deinit(art: *Art, gpa: Allocator) void {
        for (art.images) |held| if (held) |made| made.deinit(gpa);
        gpa.free(art.images);
        gpa.free(art.pictured);
        gpa.free(art.zero_drawn);
    }

    /// Draws the shape at `index` with its pixels of index 0, as `IndexZero.drawn` has them, for a
    /// set whose other shapes leave them clear. An image already made of it without them is let go
    /// of, and made again as it is next drawn.
    pub fn drawZero(art: *Art, gpa: Allocator, index: usize) void {
        if (index >= art.zero_drawn.len or art.zero_drawn[index]) return;
        art.zero_drawn[index] = true;
        if (art.pictured[index]) return;
        if (art.images[index]) |made| made.deinit(gpa);
        art.images[index] = null;
    }

    /// The shape whose rectangle the shape at `index` is drawn over: its own, or for a picture
    /// that `Pictures.over_first` places, the first's.
    fn placedAs(art: Art, index: usize) ?spr.Shape {
        const pictures = art.pictures orelse return art.shape(index);
        if (!pictures.over_first or index >= art.pictured.len or !art.pictured[index]) return art.shape(index);
        return art.shape(pictures.first);
    }

    /// Entry `index` of the palette every shape is drawn with, the colour `VFX_line_draw` draws a
    /// line of that index in; white for a set with none.
    pub fn paletteColour(art: Art, index: u8) [4]f32 {
        const palette = art.global orelse return .{ 1, 1, 1, 1 };
        var colour: [4]f32 = .{ 0, 0, 0, 1 };
        for (colour[0..3], palette[@as(usize, index) * 3 ..][0..3]) |*channel, level| {
            channel.* = @as(f32, @floatFromInt(spr.expandLevel(level))) / 255;
        }
        return colour;
    }

    pub fn shape(art: Art, index: usize) ?spr.Shape {
        if (index >= art.set.count()) return null;
        return switch (art.set.block(index)) {
            .shape => |found| found,
            else => null,
        };
    }

    /// The image of the shape at `index`, made the first time it is drawn: the picture in its place
    /// where there is one (`picture`), else the shape's own, its index 0 as `index_zero` has it.
    fn image(art: *Art, gpa: Allocator, index: usize) Error!?*srtexture.Image {
        if (index >= art.images.len) return null;
        if (art.images[index]) |*made| return made;
        const found = art.shape(index) orelse return null;
        if (try art.picture(gpa, index)) |made| {
            art.images[index] = made;
            art.pictured[index] = true;
            return &art.images[index].?;
        }
        const palette = art.global orelse art.set.paletteFor(index) orelse return null;
        var expanded: [spr.palette_size]u8 = undefined;
        spr.expandPalette(palette, &expanded);

        const count = @as(usize, found.width()) * found.height();
        const indices = try gpa.alloc(u8, count);
        defer gpa.free(indices);
        const index_zero: IndexZero = if (art.zero_drawn[index]) .drawn else art.index_zero;
        const drawn: ?[]bool = switch (index_zero) {
            .clear => null,
            .drawn => try gpa.alloc(bool, count),
        };
        defer if (drawn) |marks| gpa.free(marks);
        // The sprite reader takes a block as a shape only once all its rows decode
        // (`spr.Block.classify`), so this can't fail. A shape whose rows run out early isn't one,
        // and draws nothing, which the log doesn't say yet
        // ([#1079](https://github.com/OpenReliant/openreliant/issues/1079)).
        found.decodeInto(indices, drawn) catch return null;
        const rgba = try gpa.alloc(u8, count * 4);
        errdefer gpa.free(rgba);
        for (indices, 0..) |at, pixel| {
            const entry = expanded[@as(usize, at) * 3 ..][0..3];
            for (0..3) |channel| rgba[pixel * 4 + channel] = entry[channel];
            const shows = if (drawn) |marks| marks[pixel] else at != 0;
            rgba[pixel * 4 + 3] = if (shows) 255 else 0;
        }
        art.images[index] = try srtexture.Image.single(gpa, found.width(), found.height(), rgba);
        return &art.images[index].?;
    }

    /// The picture that stands in for the shape at `index` (`Pictures`), with its levels made; null
    /// where there is none.
    fn picture(art: Art, gpa: Allocator, index: usize) Allocator.Error!?srtexture.Image {
        const pictures = art.pictures orelse return null;
        if (index < pictures.first) return null;
        var buffer: [files.max_path]u8 = undefined;
        const name = spr.pictureName(&buffer, pictures.set, index - pictures.first) catch return null;
        const read = try pictures.files.picture(gpa, name) orelse return null;
        return try srtexture.mipmapped(gpa, read);
    }
};

/// What drawing the display can fail with: only running out of memory, since a shape that can't be
/// drawn draws nothing (`Art.image`).
pub const Error = Allocator.Error;

/// Draws the shape at `index` with its anchor at `at`, `scale` times its own size. A shape's
/// bounds are in a frame whose origin is that anchor, so they say where it hangs from the point. A
/// picture in its place covers the same (`Art.Pictures`).
pub fn drawShape(
    art: *Art,
    gpa: Allocator,
    into: device.Device,
    index: usize,
    at: [2]i32,
    colour: [4]f32,
    scale: f32,
) Error!void {
    return drawShapeWith(art, gpa, into, index, at, colour, scale, .{});
}

/// How a shape is drawn besides as it stands.
pub const Draw = struct {
    /// Flipped within its own bounds, which keep their place.
    mirror: Mirror = .{},
    /// Only what falls inside a rectangle of the screen, as a VFX pane clips what is drawn into
    /// it.
    clip: ?Clip = null,
    /// Shaken a row at a time (`hud_blit`), as the display draws what it shakes while the player
    /// is hit; null for drawn still.
    shake: ?Shake = null,
};

/// How the display shakes while the player is hit (`hud_blit`, `0x0048C6E0`): each row of a shape
/// moves right by `rowShift` of the camera's shake, `hit_shake`, or for a shape flipped both ways
/// of the interference itself, drawing from `random`.
pub const Shake = struct {
    hit_shake: f32,
    interference: f32,
    random: *Random,

    /// How far the next row of a shape flipped as `mirror` says moves.
    fn row(shake: Shake, mirror: Mirror) i32 {
        const amount = if (mirror.across and mirror.down) shake.interference else shake.hit_shake;
        return rowShift(amount, shake.random);
    }
};

/// How far a shake of `amount` moves a row, in the display's own pixels: nothing while it is not
/// above zero, and otherwise a random share of `10 * amount`, rounded as `sr_round` rounds.
pub fn rowShift(amount: f32, random: ?*Random) i32 {
    if (!(amount > 0)) return 0;
    const source = random orelse return 0;
    return math.round(source.fraction() * row_reach * amount);
}

/// How far a shake of 1 moves a row at most (`0x004DC520`).
const row_reach = 10;

/// The display's interference as the player's ship is hit (`hud_interference`, `0x00588700`):
/// while it lasts the display shakes (`Shake`) and, in the view ahead, the screen's flash shows red
/// at it (`main.flash`). The game starts it as a hit lands (`State.startInterference`), and
/// drawing keeps its level and fades it (`Shown`).
pub const Interference = struct {
    /// The tick its sound last played at (`0x00587CD0`).
    sounded_at: i32 = 0,

    /// What a hit sets it to, how far it fades a tick (`0x004DC4D0`), the buffered sound it plays
    /// at the player's ship at that loudness, and the least ticks between two, to which a random
    /// share of as many more is added.
    const hit_level: f32 = 0.3;
    const fade_per_tick: f32 = 0.005;
    const sound = 12;
    const loudness: f32 = 10000;
    const sound_gap = 15;

    /// `hud_interference_start`'s sound (`0x00494890`): at the player's ship, once more than
    /// `sound_gap` ticks and a random share of as many more have passed since the last.
    fn play(interference: *Interference, world: gameobj.World) void {
        const frame_start = world.clock.frame_start;
        const gap = world.random.below(sound_gap) + sound_gap;
        if (gap < frame_start - interference.sounded_at) {
            interference.sounded_at = frame_start;
            if (world.sounds) |asked| {
                const ship = &world.objects.slots[world.objects.player];
                asked.add(.{ .buffered = .{ .index = sound, .at = ship.drawn.position, .volume = loudness } });
            }
        }
    }

    /// What drawing keeps of the interference: its level, which each hit sets to `hit_level`
    /// (`Drawing.takeUp`), and the tick it last faded at (`0x00588728`).
    pub const Shown = struct {
        level: f32 = 0,
        faded_at: i32 = 0,

        /// `hud_interference_fade` (`0x004948F0`), once a frame at `frame_start`: `fade_per_tick`
        /// less for each tick since it last faded, to nothing. A network game's clock can go back
        /// to the host's, which fades nothing.
        pub fn fade(shown: *Shown, frame_start: i32) void {
            const ticks: f32 = @floatFromInt(@max(frame_start - shown.faded_at, 0));
            shown.level = @max(shown.level - ticks * fade_per_tick, 0);
            shown.faded_at = frame_start;
        }

        /// How the display shakes this frame, `hit_shake` the camera's shake: not at all while the
        /// interference is out.
        pub fn shake(shown: Shown, hit_shake: f32, random: *Random) ?Shake {
            if (!(shown.level > 0)) return null;
            return .{ .hit_shake = hit_shake, .interference = shown.level, .random = random };
        }
    };
};

/// Which ways `VFX_shape_draw_mirrored` flips a shape, the two low bits of its mode: 1 across, 2
/// down, 3 both. Its bit 4, drawing through a remap table, the display does not use with it.
pub const Mirror = packed struct(u2) {
    across: bool = false,
    down: bool = false,

    /// The flips of a mode as the display's tables give it.
    pub fn of(mode: u2) Mirror {
        return @bitCast(mode);
    }
};

/// A rectangle of the screen in its pixels: its left and top edges inside it, its right and
/// bottom ones not.
pub const Clip = struct {
    /// The name scripts know it by, as where an instrument draws (`Drawing.bounds`).
    pub const script_name = "HudBounds";

    left: f32,
    top: f32,
    right: f32,
    bottom: f32,

    /// What lies inside both.
    pub fn intersect(a: Clip, b: Clip) Clip {
        return .{
            .left = @max(a.left, b.left),
            .top = @max(a.top, b.top),
            .right = @min(a.right, b.right),
            .bottom = @min(a.bottom, b.bottom),
        };
    }

    /// The least rectangle that holds both.
    pub fn join(a: Clip, b: Clip) Clip {
        return .{
            .left = @min(a.left, b.left),
            .top = @min(a.top, b.top),
            .right = @max(a.right, b.right),
            .bottom = @max(a.bottom, b.bottom),
        };
    }

    /// The least rectangle that holds `other` and `box`, where there is one, as a box grows to
    /// take in what is drawn.
    pub fn joined(box: ?Clip, other: Clip) Clip {
        return if (box) |found| found.join(other) else other;
    }

    /// Whether it holds no pixel at all.
    pub fn empty(clip: Clip) bool {
        return clip.left >= clip.right or clip.top >= clip.bottom;
    }

    /// Where an edge `n` of the display's own pixels past `from` falls on the screen, for a display
    /// drawn `scale` times its size, unrounded.
    pub fn edge(from: f32, n: i32, scale: f32) f32 {
        return from + @as(f32, @floatFromInt(n)) * scale;
    }
};

test Clip {
    const a: Clip = .{ .left = 0, .top = 10, .right = 100, .bottom = 50 };
    const b: Clip = .{ .left = 20, .top = 0, .right = 200, .bottom = 40 };
    try std.testing.expectEqual(Clip{ .left = 20, .top = 10, .right = 100, .bottom = 40 }, a.intersect(b));
    try std.testing.expect(!a.intersect(b).empty());
    try std.testing.expect(a.intersect(.{ .left = 100, .top = 0, .right = 200, .bottom = 40 }).empty());
    try std.testing.expectEqual(Clip{ .left = 0, .top = 0, .right = 200, .bottom = 50 }, a.join(b));
    try std.testing.expectEqual(a, Clip.joined(null, a));
    try std.testing.expectEqual(16, Clip.edge(10, 3, 2));
}

/// Draws the shape at `index` as `drawShape` does, mirrored or clipped as `how` says.
pub fn drawShapeWith(
    art: *Art,
    gpa: Allocator,
    into: device.Device,
    index: usize,
    at: [2]i32,
    colour: [4]f32,
    scale: f32,
    how: Draw,
) Error!void {
    try drawShapeAt(art, gpa, into, index, .{ @floatFromInt(at[0]), @floatFromInt(at[1]) }, colour, scale, how);
}

/// Draws a shape at a fractional anchor so layers can share the same scaled origin.
pub fn drawShapeAt(
    art: *Art,
    gpa: Allocator,
    into: device.Device,
    index: usize,
    at: Point,
    colour: [4]f32,
    scale: f32,
    how: Draw,
) Error!void {
    _ = art.shape(index) orelse return;
    const image = try art.image(gpa, index) orelse return;
    const found = art.placedAs(index) orelse return;
    const corner: [2]f32 = .{ Clip.edge(at[0], found.header.x1, scale), Clip.edge(at[1], found.header.y1, scale) };
    drawImageAs(into, image, .{ found.width(), found.height() }, corner, colour, scale, how);
}

/// Draws `image` whole over the rectangle `edges` of the screen.
pub fn drawImageOver(into: device.Device, image: *srtexture.Image, edges: Clip, colour: [4]f32) void {
    drawImagePartOver(into, image, edges, .{ 0, 1 }, .{ 0, 1 }, colour);
}

/// Draws the part of `image` between texture coordinates `u` and `v` over the rectangle `edges` of
/// the screen.
pub fn drawImagePartOver(into: device.Device, image: *srtexture.Image, edges: Clip, u: [2]f32, v: [2]f32, colour: [4]f32) void {
    drawPart(into, image, edges, u, v, device.pack(colour), null);
}

/// Draws `image` with its top left corner at `corner` on the screen, `scale` times its own size,
/// mirrored, clipped or shaken as `how` says (`drawImageAs`).
pub fn drawImage(into: device.Device, image: *srtexture.Image, corner: [2]f32, colour: [4]f32, scale: f32, how: Draw) void {
    drawImageAs(into, image, .{ image.width(), image.height() }, corner, colour, scale, how);
}

/// Draws `image` as `drawImage` does, as though it were `size` pixels across and down, as a picture
/// in a shape's place covers the shape's: shaken, a row of `size` at a time, each moved right by
/// the shake's `Shake.row`.
pub fn drawImageAs(into: device.Device, image: *srtexture.Image, size: [2]u32, corner: [2]f32, colour: [4]f32, scale: f32, how: Draw) void {
    const width = @as(f32, @floatFromInt(size[0])) * scale;
    const height = @as(f32, @floatFromInt(size[1])) * scale;
    const u: [2]f32 = if (how.mirror.across) .{ 1, 0 } else .{ 0, 1 };
    const v: [2]f32 = if (how.mirror.down) .{ 1, 0 } else .{ 0, 1 };
    const tint = device.pack(colour);
    const shake = how.shake orelse {
        drawPart(into, image, .{ .left = corner[0], .top = corner[1], .right = corner[0] + width, .bottom = corner[1] + height }, u, v, tint, how.clip);
        return;
    };
    const rows = size[1];
    const per_row = (v[1] - v[0]) / @as(f32, @floatFromInt(rows));
    for (0..rows) |row| {
        const down: f32 = @floatFromInt(row);
        const left = corner[0] + @as(f32, @floatFromInt(shake.row(how.mirror))) * scale;
        const top = corner[1] + down * scale;
        const along: [2]f32 = .{ v[0] + per_row * down, v[0] + per_row * (down + 1) };
        drawPart(into, image, .{ .left = left, .top = top, .right = left + width, .bottom = top + scale }, u, along, tint, how.clip);
    }
}

/// The states the display draws with: over the scene, blended by what it covers, textured by
/// `texture` where there is one.
fn overlayState(texture: ?*srtexture.Image) device.State {
    return .{
        .texture = texture,
        .depth = srd3d.depth(.overlay, .alpha),
        .blend = srd3d.factors(.alpha),
    };
}

/// Draws the part of `image` between texture coordinates `u` and `v` over the rectangle `edges`
/// of the screen, cut to `clip`.
fn drawPart(into: device.Device, image: *srtexture.Image, edges: Clip, u_in: [2]f32, v_in: [2]f32, tint: u32, clip: ?Clip) void {
    var kept = edges;
    var u = u_in;
    var v = v_in;
    if (clip) |cut| {
        kept = edges.intersect(cut);
        if (kept.empty()) return;
        // Each texture coordinate follows its edge in, in the image's own proportion.
        for ([2]f32{ kept.left, kept.right }, [2]f32{ kept.top, kept.bottom }, 0..) |x, y, end| {
            u[end] = u_in[0] + (u_in[1] - u_in[0]) * (x - edges.left) / (edges.right - edges.left);
            v[end] = v_in[0] + (v_in[1] - v_in[0]) * (y - edges.top) / (edges.bottom - edges.top);
        }
    }
    const corners = [4]device.Vertex{
        .{ .x = kept.left, .y = kept.top, .z = 1, .rhw = 1, .diffuse = tint, .u = u[0], .v = v[0] },
        .{ .x = kept.right, .y = kept.top, .z = 1, .rhw = 1, .diffuse = tint, .u = u[1], .v = v[0] },
        .{ .x = kept.right, .y = kept.bottom, .z = 1, .rhw = 1, .diffuse = tint, .u = u[1], .v = v[1] },
        .{ .x = kept.left, .y = kept.bottom, .z = 1, .rhw = 1, .diffuse = tint, .u = u[0], .v = v[1] },
    };
    into.draw(overlayState(image), .fan, &corners, null);
}

/// A glyph as the GPU draws it: the font's palette, or the global one, looked up for each of its
/// bytes, or for a font drawn in one colour, its levels in grey. Made the first time the glyph
/// is drawn and kept for the rest of the run.
fn glyphImage(opened: *Opened, gpa: Allocator, code: u8) Allocator.Error!?*srtexture.Image {
    if (opened.images[code]) |*made| return made;
    const glyph = opened.font.glyph(code) orelse return null;
    const palette = opened.colours();
    if (opened.paint == .palette and palette == null) return null;
    if (glyph.width == 0 or opened.font.header.height == 0) return null;

    const rgba = try gpa.alloc(u8, glyph.pixels.len * 4);
    errdefer gpa.free(rgba);
    for (glyph.pixels, 0..) |index, at| {
        const pixel = rgba[at * 4 ..][0..4];
        // A transparent palette entry can contain magenta, as in BLK2ORNG.FNT.
        // Keep its colour out of the neighbouring texels when the GPU filters the glyph.
        if (!opened.draws(index)) {
            pixel.* = @splat(0);
            continue;
        }
        if (palette) |colours| pixel[0..3].* = paletteColour(colours, index) else @memset(pixel[0..3], opened.level(index));
        pixel[3] = 255;
    }
    var image: srtexture.Image = try .single(gpa, glyph.width, opened.font.header.height, rgba);
    // **Improvement:** text in one colour, such as the menus', magnified from its coverage
    // (`srtexture.Image.Magnify`).
    if (opened.paint != .palette) image.magnify = .coverage;
    opened.images[code] = image;
    return &opened.images[code].?;
}

/// How an outline font is fitted over a bitmap font and drawn (`Opened.fitting`).
pub const Ink = struct {
    /// The colour of the outline's strokes. None uses the caller's text colour.
    colour: ?[3]u8,
    /// How much each byte of the bitmap covers a pixel: how close its colour comes to the ink.
    cover: outline.Cover,
    /// The codes drawn in colours its digits and letters aren't.
    own_colours: std.bit_set.Static(cached_codes),

    /// The scoreboard's bitmap has black strokes with edges already blended against the orange
    /// panel. Recover the coverage from how far each palette entry darkens that background.
    fn blackOn(opened: Opened, background: [3]u8) ?Ink {
        const palette = opened.colours() orelse return null;
        const full = colourDot(background, background);
        if (full == 0) return null;
        var ink: Ink = .{ .colour = @splat(0), .cover = @splat(0), .own_colours = .empty };
        for (&ink.cover, 0..) |*share, index| {
            if (index == opened.transparent_index) continue;
            share.* = std.math.clamp(1 - colourDot(paletteColour(palette, index), background) / full, 0, 1);
        }
        return ink;
    }

    /// The ink of `font` drawn through `palette`; none where its digits and letters are all
    /// black.
    fn of(font: fnt.Font, palette: *const [spr.palette_size]u8) ?Ink {
        var inks: std.bit_set.Static(256) = .empty;
        for (outline.letters_and_digits) |code| {
            const glyph = font.glyph(code) orelse continue;
            for (glyph.pixels) |index| if (index != 0) inks.set(index);
        }
        // The letters of the game's own page are letters too: the Russian release's were redrawn
        // in other entries of the palette than the Latin ones, and would pass for symbols of
        // their own colours, which keep their bitmaps.
        for (0..@min(font.header.count, cached_codes)) |code| {
            if (!language.page.ownLetter(@intCast(code))) continue;
            const glyph = font.glyph(code) orelse continue;
            for (glyph.pixels) |index| if (index != 0) inks.set(index);
        }
        var colour: [3]u8 = @splat(0);
        var used = inks.iterator(.{});
        while (used.next()) |index| {
            const shade = paletteColour(palette, index);
            if (colourDot(shade, shade) > colourDot(colour, colour)) colour = shade;
        }
        const full = colourDot(colour, colour);
        if (full == 0) return null;
        var ink: Ink = .{ .colour = colour, .cover = @splat(0), .own_colours = .empty };
        for (ink.cover[1..], 1..) |*share, index| {
            share.* = std.math.clamp(colourDot(paletteColour(palette, index), colour) / full, 0, 1);
        }
        for (0..@min(font.header.count, cached_codes)) |code| {
            const glyph = font.glyph(code) orelse continue;
            for (glyph.pixels) |index| {
                if (index == 0 or inks.isSet(index)) continue;
                ink.own_colours.set(code);
                break;
            }
        }
        return ink;
    }
};

test Ink {
    // A and H drawn in entry 9, an orange, and `#` in entry 12, a green.
    const palette = comptime palette: {
        var colours: [spr.palette_size]u8 = @splat(0);
        colours[9 * 3 ..][0..3].* = .{ 0x3F, 0x18, 0 };
        colours[12 * 3 ..][0..3].* = .{ 0, 0x3F, 0 };
        break :palette colours;
    };
    const font: fnt.Font = try .parse(comptime outline.testing.fontInked(.{ 12, 9, 9 }, palette));
    const ink = Ink.of(font, font.palette.?).?;
    try std.testing.expectEqual([3]u8{ 255, 97, 0 }, ink.colour.?);
    try std.testing.expectEqual(1, ink.cover[9]);
    try std.testing.expectEqual(0, ink.cover[0]);
    // The green comes a third of the way towards the orange.
    try std.testing.expectApproxEqAbs(0.33, ink.cover[12], 0.01);
    try std.testing.expect(ink.own_colours.isSet('#') and !ink.own_colours.isSet('A'));
    // A font drawn all in black has none.
    try std.testing.expectEqual(null, Ink.of(font, &@as([spr.palette_size]u8, @splat(0))));
}

/// Whether most of the ink of `font`'s letters and digits uses bytes above the ramp's top, which
/// index a palette rather than give levels of one colour. A font of levels can have a few such
/// bytes (SMLFNT2.FNT does), which it draws as clear.
fn indexesPalette(font: fnt.Font) bool {
    var levels: usize = 0;
    var colours: usize = 0;
    for (outline.letters_and_digits) |code| {
        const glyph = font.glyph(code) orelse continue;
        for (glyph.pixels) |byte| switch (byte) {
            0 => {},
            1...ramp_top => levels += 1,
            else => colours += 1,
        };
    }
    return colours > levels;
}

test "Opened.fitting" {
    // A font drawn in levels is fitted by its levels, even with a palette after it, as the menus' are.
    const palette = comptime palette: {
        var colours: [spr.palette_size]u8 = @splat(0);
        colours[160 * 3 ..][0..3].* = .{ 0, 0x20, 0x3F };
        break :palette colours;
    };
    const levels: Opened = .ramp(try .parse(comptime outline.testing.fontInked(.{ 12, 9, 9 }, palette)));
    try std.testing.expectEqual(outline.level_cover, levels.fitting().?.cover);
    try std.testing.expectEqual(null, levels.fitting().?.colour);
    // A font drawn through its palette is fitted by its ink, and a copy of it drawn like it too.
    const blue: Opened = .open(try .parse(comptime outline.testing.fontInked(.{ 160, 160, 160 }, palette)), null);
    const copy: Opened = .like(blue.font, blue);
    for ([_]Opened{ blue, copy }) |opened| {
        const ink = opened.fitting().?;
        try std.testing.expectEqual(1, ink.cover[160]);
        try std.testing.expectEqual(0, ink.cover[9]);
        try std.testing.expectEqual([3]u8{ 0, 130, 255 }, ink.colour.?);
    }
    // Without a palette, it can't be fitted.
    const bare: Opened = .open(try .parse(comptime outline.testing.fontInked(.{ 160, 160, 160 }, null)), null);
    try std.testing.expectEqual(null, bare.fitting());
}

test "Opened.monochrome" {
    const palette = comptime palette: {
        var colours: [spr.palette_size]u8 = @splat(0);
        colours[160 * 3 ..][0..3].* = .{ 0, 0x20, 0x3F };
        colours[161 * 3 ..][0..3].* = .{ 0, 0x10, 0x20 };
        break :palette colours;
    };
    // Letters in palette colours are drawn by the share of each colour in the ink, and an outline
    // is fitted over them by the same shares.
    const blue: Opened = .monochrome(try .parse(comptime outline.testing.fontInked(.{ 12, 160, 160 }, palette)));
    try std.testing.expectEqual(1, blue.paint.inked[160]);
    try std.testing.expectApproxEqAbs(0.5, blue.paint.inked[161], 0.02);
    try std.testing.expectEqual(blue.paint.inked, blue.fitting().?.cover);
    try std.testing.expectEqual(null, blue.fitting().?.colour);
    // Letters in levels are drawn in levels, even with a stray byte above the ramp's top, as
    // SMLFNT2.FNT has.
    const stray: fnt.Font = try .parse(comptime stray: {
        var bytes = outline.testing.fontInked(.{ 12, 9, 9 }, palette)[0..].*;
        bytes[std.mem.lastIndexOfScalar(u8, bytes[0 .. bytes.len - palette.len], 9).?] = ramp_top + 1;
        const fixed = bytes;
        break :stray &fixed;
    });
    try std.testing.expectEqual(.ramp, Opened.monochrome(stray).paint);
    // So are letters in palette colours without a palette.
    try std.testing.expectEqual(.ramp, Opened.monochrome(try .parse(comptime outline.testing.fontInked(.{ 12, 160, 160 }, null))).paint);
}

test "glyphImage of a font drawn in one colour" {
    const gpa = std.testing.allocator;
    const palette = comptime palette: {
        var colours: [spr.palette_size]u8 = @splat(0);
        colours[160 * 3 ..][0..3].* = .{ 0, 0x20, 0x3F };
        break :palette colours;
    };
    var opened: Opened = .monochrome(try .parse(comptime outline.testing.fontInked(.{ 12, 160, 160 }, palette)));
    defer opened.deinit(gpa);
    const image = (try glyphImage(&opened, gpa, 'A')).?;
    // A's box is full grey, opaque, in the middle, and clear in the corner.
    const rgba = image.levels[0].texels;
    try std.testing.expectEqualSlices(u8, &.{ 255, 255, 255, 255 }, rgba[(3 * 6 + 2) * 4 ..][0..4]);
    try std.testing.expectEqual(0, rgba[3]);
}

/// Entry `index` of a font's `palette`, its 6-bit levels, as the sprites' palette holds them, made
/// 8-bit.
fn paletteColour(palette: *const [spr.palette_size]u8, index: usize) [3]u8 {
    var colour: [3]u8 = undefined;
    for (&colour, palette[index * 3 ..][0..3]) |*channel, level| channel.* = spr.expandLevel(level);
    return colour;
}

/// The sum of the products of two colours' channels.
fn colourDot(a: [3]u8, b: [3]u8) f32 {
    const p: @Vector(3, f32) = @floatFromInt(@as(@Vector(3, u8), a));
    const q: @Vector(3, f32) = @floatFromInt(@as(@Vector(3, u8), b));
    return @reduce(.Add, p * q);
}

/// Coverage `level` of a ramp font as a grey: 0 to 255 for the levels 0 to 15, and 0, clear, past
/// them (`Opened.Paint.ramp`).
pub fn rampLevel(level: u8) u8 {
    if (level > ramp_top) return 0;
    return @intCast(@as(u32, level) * 255 / ramp_top);
}

/// The top of the ramp `hud_palette_ramp` sets: entries 1 to 15.
const ramp_top = 15;

/// Draws `text` at `at`, tinted by `colour`, `scale` times the font's own size, and returns where
/// the line ends. `hud_text` aligns the line first; the glyphs then follow one another by their
/// own widths, as `VFX_string_draw` moves along by what each glyph returns.
pub fn drawText(
    opened: *Opened,
    gpa: Allocator,
    into: device.Device,
    at: [2]i32,
    text: []const u8,
    colour: [4]f32,
    alignment: Align,
    scale: f32,
) Allocator.Error!i32 {
    return drawTextIn(opened, gpa, into, at, text, colour, alignment, scale, null);
}

/// `drawText`, only what falls inside `clip` where there is one, as a VFX pane clips what is
/// written into it.
pub fn drawTextIn(
    opened: *Opened,
    gpa: Allocator,
    into: device.Device,
    at: [2]i32,
    text: []const u8,
    colour: [4]f32,
    alignment: Align,
    scale: f32,
    clip: ?Clip,
) Allocator.Error!i32 {
    if (text.len == 0) return at[0];
    const left: f32 = @floatFromInt(textLeft(opened.*, at[0], text, alignment, scale));
    const top: f32 = @floatFromInt(at[1]);
    const height = @as(f32, @floatFromInt(opened.font.header.height)) * scale;
    const tint = device.pack(colour);
    // **Improvement:** the outline font that stands in for the font, its glyphs drawn at this size
    // over the font's layout, in the font's ink where it is drawn through a palette, and the
    // bitmap's where it has none or the bitmap's are of their own colours (`outline`).
    const outlined = if (opened.outline) |shown| try shown.at(scale) else null;
    const outline_tint = device.pack(if (opened.ink) |ink| inked(colour, ink) else colour);
    // The edge its outline glyphs stand on, first, under every glyph of the line (`edge_width`).
    const dark_ink = if (opened.ink) |ink| std.mem.eql(u8, &ink, &.{ 0, 0, 0 }) else false;
    if (outlined != null and !dark_ink) {
        const edge_tint = device.pack(.{ 0, 0, 0, colour[3] });
        const reach = edge_width * scale;
        var line: Line = .{ .opened = opened, .text = text, .scale = scale, .x = left };
        while (line.next()) |glyph| switch (glyphShown(opened, outlined, glyph.code, glyph.left, top, scale)) {
            .quad => |quad| for (edge_directions) |direction| {
                drawPart(into, quad.image, moved(quad.edges, direction, reach), quad.u, quad.v, edge_tint, clip);
            },
            .blank, .bitmap => {},
        };
    }
    var line: Line = .{ .opened = opened, .text = text, .scale = scale, .x = left };
    while (line.next()) |glyph| {
        switch (glyphShown(opened, outlined, glyph.code, glyph.left, top, scale)) {
            .blank => continue,
            .bitmap => {},
            .quad => |quad| {
                drawPart(into, quad.image, quad.edges, quad.u, quad.v, outline_tint, clip);
                continue;
            },
        }
        const image = try glyphImage(opened, gpa, glyph.code) orelse continue;
        drawPart(into, image, .{ .left = glyph.left, .top = top, .right = glyph.left + glyph.width, .bottom = top + height }, .{ 0, 1 }, .{ 0, 1 }, tint, clip);
    }
    return @intFromFloat(line.x);
}

/// The box the letters of `text` cover where `drawText` draws it at `at`: the pixels its glyphs
/// draw, without the dark edge an outline font's glyphs stand on. Null for text without any, such
/// as spaces.
pub fn textInk(opened: *Opened, at: [2]i32, text: []const u8, alignment: Align, scale: f32) Allocator.Error!?Clip {
    const left: f32 = @floatFromInt(textLeft(opened.*, at[0], text, alignment, scale));
    const top: f32 = @floatFromInt(at[1]);
    const outlined = if (opened.outline) |shown| try shown.at(scale) else null;
    var box: ?Clip = null;
    var line: Line = .{ .opened = opened, .text = text, .scale = scale, .x = left };
    while (line.next()) |glyph| {
        const covered: Clip = switch (glyphShown(opened, outlined, glyph.code, glyph.left, top, scale)) {
            .blank => continue,
            .quad => |quad| quad.edges,
            .bitmap => bitmap: {
                const ink = opened.glyphInk(glyph.code) orelse continue;
                break :bitmap .{
                    .left = glyph.left + ink.left * scale,
                    .top = top + ink.top * scale,
                    .right = glyph.left + ink.right * scale,
                    .bottom = top + ink.bottom * scale,
                };
            },
        };
        box = .joined(box, covered);
    }
    return box;
}

/// How character `code` of a line is drawn, its place starting at `left` on a line whose top is at
/// `top`: from `outlined`, the outline font that stands in for `opened` at this size, or as its
/// bitmap glyph where there is none or the glyph keeps its own colours.
fn glyphShown(opened: *const Opened, outlined: ?outline.Sized, code: u8, left: f32, top: f32, scale: f32) outline.Shown {
    const glyphs = outlined orelse return .bitmap;
    if (opened.own_colours.isSet(code)) return .bitmap;
    return glyphs.shown(code, left, top, scale);
}

/// The glyphs of a line of text in `opened`, `scale` times its size, from `x` across: each code and
/// where it starts and how wide it is, one after another by their widths, as `VFX_string_draw` moves
/// along by what each glyph returns. A code past those `font_open` caches is left out.
const Line = struct {
    opened: *const Opened,
    text: []const u8,
    scale: f32,
    /// Where the next glyph starts, and once they have all gone by, where the line ends.
    x: f32,
    at: usize = 0,

    fn next(line: *Line) ?struct { code: u8, left: f32, width: f32 } {
        while (line.at < line.text.len) {
            const code = line.text[line.at];
            line.at += 1;
            if (code >= cached_codes) continue;
            const width = @as(f32, @floatFromInt(line.opened.widths[code])) * line.scale;
            defer line.x += width;
            return .{ .code = code, .left = line.x, .width = width };
        }
        return null;
    }
};

/// How wide the black edge an outline font's glyphs stand on is, in the bitmap's pixels. VFX
/// writes a bitmap glyph's pixels opaque to its faintest, each in its ink as far as the glyph
/// covers it and black for the rest, as the font's palette or the menus' ramp darkens it, so that
/// the game's text stands on a dark edge wherever what lies under it is lighter; an outline glyph
/// is as clear as it is faint, so the edge stands in for theirs.
const edge_width = 1;

/// The directions the edge is drawn out to from each glyph: the eight of the compass.
const edge_directions = [_][2]f32{
    .{ 1, 0 },                                .{ -1, 0 },
    .{ 0, 1 },                                .{ 0, -1 },
    .{ std.math.sqrt1_2, std.math.sqrt1_2 },  .{ std.math.sqrt1_2, -std.math.sqrt1_2 },
    .{ -std.math.sqrt1_2, std.math.sqrt1_2 }, .{ -std.math.sqrt1_2, -std.math.sqrt1_2 },
};

/// `edges` moved `reach` along `direction`.
fn moved(edges: Clip, direction: [2]f32, reach: f32) Clip {
    return .{
        .left = edges.left + direction[0] * reach,
        .right = edges.right + direction[0] * reach,
        .top = edges.top + direction[1] * reach,
        .bottom = edges.bottom + direction[1] * reach,
    };
}

/// `colour` in `ink`, as a glyph of a palette font's ink is drawn in it.
fn inked(colour: [4]f32, ink: [3]u8) [4]f32 {
    var mixed = colour;
    for (mixed[0..3], ink) |*channel, level| channel.* *= @as(f32, @floatFromInt(level)) / std.math.maxInt(u8);
    return mixed;
}

/// **Improvement:** OpenReliant's name and `version`, written in `font`, the menus' small font
/// (`small_menu_font`), dimmed and right-aligned in the bottom right corner of a window `screen`
/// pixels in size, drawn `scale` times its size as the menu that shows it is. The menus show it
/// (the front end's screens, the loading screens, the in-game options and the pause menu), but not
/// the Reliant's rooms, which are gameplay.
pub fn drawVersion(font: *Opened, gpa: Allocator, into: device.Device, screen: [2]u32, version: []const u8, scale: f32) Allocator.Error!void {
    var buffer: [64]u8 = undefined;
    const text = std.mem.print(&buffer, "OpenReliant {s}", .{version}) catch version;
    const height: i32 = @intCast(font.font.header.height);
    const at: [2]i32 = .{
        @as(i32, @intCast(screen[0])) - pixels(version_margin, scale),
        @as(i32, @intCast(screen[1])) - pixels(version_margin + height, scale),
    };
    _ = try drawText(font, gpa, into, at, text, atBrightness(version_colour, version_brightness), .right, scale);
}

/// The version's distance from the window's edges, in the display's pixels, and its colour: the
/// menus' orange at half its brightness.
const version_margin = 8;
const version_colour = rgb(0xFE851A);
const version_brightness = 0.5;

/// `text_entry_step` (`0x004812F0`), with the line set up for it each frame (`text_entry_set_up`,
/// `0x004812B0`): takes the next character typed (`winmain.Typed.pop`) into the line, the first
/// `length` of `buffer`. A backspace takes the last character off; any other goes on the end, and
/// where the line is measured (`measure`), is taken back off unless the line stays narrower than its
/// width in its font. Unmeasured, the line takes characters while it has room (`0x004813BA`).
///
/// **Fix:** the game goes on adding characters to a measured line while it stays narrow enough,
/// whatever room its buffer has, which a line of narrow characters overruns; OpenReliant stops at
/// the buffer's end.
pub fn typeInto(typed: *winmain.Typed, buffer: []u8, length: *usize, measure: ?Fit) void {
    typeCharacter(typed.pop() orelse return, buffer, length, measure);
}

pub fn typeCharacter(character: u8, buffer: []u8, length: *usize, measure: ?Fit) void {
    if (character == backspace) {
        length.* -|= 1;
        return;
    }
    if (length.* >= buffer.len) return;
    buffer[length.*] = character;
    const fits = if (measure) |measured| measured.font.textWidth(buffer[0 .. length.* + 1]) < measured.max_width else true;
    if (fits) length.* += 1;
}

/// How `typeInto` measures a line: the font it is written in, and the width it keeps narrower
/// than, in pixels.
pub const Fit = struct { font: *const Opened, max_width: u32 };

/// The character a backspace types, which `typeInto` takes as one taken off.
pub const backspace = 8;

/// The room `hud_text_wrapped` copies a line into (`0x00480FEC`).
pub const wrapped_line_room = 0x400;

/// The lines `hud_text_wrapped` (`0x00480FD0`) draws of a text: at most `max_lines` of those
/// `Wrapping` breaks it into, each ending in a hyphen where a word is broken.
pub const WrappedText = struct {
    lines: Wrapping,
    left: usize,
    buffer: [wrapped_line_room]u8 = undefined,

    pub fn init(widths: *const [cached_codes]u16, text: []const u8, width: i32, max_lines: usize) WrappedText {
        return .{ .lines = .init(widths, text, width), .left = max_lines };
    }

    /// The next line as it is drawn, or null once there is none.
    pub fn next(wrapped: *WrappedText) ?[]const u8 {
        if (wrapped.left == 0) return null;
        const line = wrapped.lines.next() orelse return null;
        wrapped.left -= 1;
        if (!line.hyphen) return line.text;
        return std.mem.print(&wrapped.buffer, "{s}-", .{line.text}) catch line.text;
    }
};

/// A line of text as `hud_text_wrapped` breaks it (`Wrapping`): what it holds of the text, and
/// whether a hyphen follows, where a word is broken.
pub const WrappedLine = struct {
    text: []const u8,
    hyphen: bool = false,
};

/// `hud_text_wrapped` (`0x00480FD0`)'s breaking of `text` into lines at most `width` of the
/// display's pixels wide, by a font's `widths` (`Opened.widths`), a code the font does not reach
/// counting as nothing.
pub const Wrapping = struct {
    widths: *const [cached_codes]u16,
    text: []const u8,
    width: i32,
    /// Where the next line starts, or null once the last is taken.
    from: ?usize,

    /// Text to break; none at all has no lines.
    pub fn init(widths: *const [cached_codes]u16, text: []const u8, width: i32) Wrapping {
        return .{ .widths = widths, .text = text, .width = width, .from = if (text.len == 0) null else 0 };
    }

    /// The next line, or null once there is none. A line holds as many letters as fit, up to a
    /// line feed, which goes. Where a letter does not fit, the line ends at the last space after
    /// its first letter, which goes; failing that after the last hyphen after its first letter,
    /// which stays, though it be the letter that does not fit; failing that a letter short of
    /// what fits, with a hyphen added, that letter starting the next line. The text's end ends the
    /// last line, which may hold nothing.
    ///
    /// **Fix:** where fewer than two letters fit, the game copies a line of no length or less,
    /// which draws a hyphen alone again and again or stops the game; OpenReliant takes a letter a
    /// line.
    pub fn next(wrapping: *Wrapping) ?WrappedLine {
        const text = wrapping.text;
        const start = wrapping.from orelse return null;
        var at = start;
        var room = wrapping.width;
        while (at < text.len and room > 0) {
            const code = text[at];
            if (code == '\n') break;
            const wide: i32 = if (code < cached_codes) wrapping.widths[code] else 0;
            if (room < wide) {
                room = 0;
            } else {
                room -= wide;
                at += 1;
            }
        }
        if (at == text.len) {
            wrapping.from = null;
            return .{ .text = text[start..at] };
        }
        if (text[at] == '\n') {
            wrapping.from = at + 1;
            return .{ .text = text[start..at] };
        }
        if (lastAfter(text, start, at, ' ')) |space| {
            wrapping.from = space + 1;
            return .{ .text = text[start..space] };
        }
        if (lastAfter(text, start, at, '-')) |hyphen| {
            wrapping.from = hyphen + 1;
            return .{ .text = text[start .. hyphen + 1] };
        }
        if (at < start + 2) {
            wrapping.from = start + 1;
            return .{ .text = text[start .. start + 1] };
        }
        wrapping.from = at - 1;
        return .{ .text = text[start .. at - 1], .hyphen = true };
    }

    /// The last place from after `start` up to `at` itself where `text` holds `code`.
    fn lastAfter(text: []const u8, start: usize, at: usize, code: u8) ?usize {
        var found = at;
        while (found > start) : (found -= 1) {
            if (text[found] == code) return found;
        }
        return null;
    }
};

test Wrapping {
    // Every letter four wide.
    const widths: [cached_codes]u16 = @splat(4);
    const Expected = struct { []const u8, bool };
    const cases = [_]struct { text: []const u8, width: i32, lines: []const Expected }{
        // It fits, or runs to a line feed.
        .{ .text = "abc", .width = 40, .lines = &.{.{ "abc", false }} },
        .{ .text = "ab\ncd", .width = 40, .lines = &.{ .{ "ab", false }, .{ "cd", false } } },
        // A space before where it stops ends the line, and goes.
        .{ .text = "ab cdef", .width = 20, .lines = &.{ .{ "ab", false }, .{ "cdef", false } } },
        // A hyphen stays with the line, even the letter that does not fit.
        .{ .text = "abcd-ef", .width = 16, .lines = &.{ .{ "abcd-", false }, .{ "ef", false } } },
        // A word too long for the line is broken a letter short, with a hyphen.
        .{ .text = "abcdefgh", .width = 16, .lines = &.{ .{ "abc", true }, .{ "def", true }, .{ "gh", false } } },
        // A space at the line's start doesn't end it.
        .{ .text = " abcdefg", .width = 16, .lines = &.{ .{ " ab", true }, .{ "cde", true }, .{ "fg", false } } },
        // A line feed last leaves a line with nothing in it.
        .{ .text = "ab\n", .width = 40, .lines = &.{ .{ "ab", false }, .{ "", false } } },
        // Too narrow for two letters, a letter a line.
        .{ .text = "abc", .width = 6, .lines = &.{ .{ "a", false }, .{ "b", false }, .{ "c", false } } },
    };
    for (cases) |case| {
        var lines: Wrapping = .init(&widths, case.text, case.width);
        for (case.lines) |expected| {
            const line = lines.next().?;
            try std.testing.expectEqualStrings(expected[0], line.text);
            try std.testing.expectEqual(expected[1], line.hyphen);
        }
        try std.testing.expectEqual(null, lines.next());
    }
    // No text, no lines.
    var none: Wrapping = .init(&widths, "", 40);
    try std.testing.expectEqual(null, none.next());
}

test WrappedText {
    const widths: [cached_codes]u16 = @splat(4);
    // A broken word's lines carry their hyphens, and no more lines are drawn than allowed.
    var lines: WrappedText = .init(&widths, "abcdefgh", 16, 2);
    try std.testing.expectEqualStrings("abc-", lines.next().?);
    try std.testing.expectEqualStrings("def-", lines.next().?);
    try std.testing.expectEqual(null, lines.next());
}

/// Where a line of `text` starts, for a line drawn at `x` with `alignment` and `scale`: `hud_text`
/// takes half its width off a centred line and the whole of it off one to the right. The width is
/// in the display's own pixels, so `scale` carries it too.
pub fn textLeft(opened: Opened, x: i32, text: []const u8, alignment: Align, scale: f32) i32 {
    const width: i32 = @intCast(opened.textWidth(text));
    const shift: i32 = switch (alignment) {
        .centre => width >> 1,
        .right => width,
        else => return x,
    };
    return x - pixels(shift, scale);
}

/// A pane as VFX draws into it (`VFX_window_construct`, `VFX_pane_construct`) over an image of
/// `size` pixels, four bytes a pixel (red, green, blue and alpha), rows from the top. The pane is
/// the whole image, and what is drawn past its edges is lost. The loadout writes its panels' text
/// into their textures this way, where the display draws its own through the device (`drawText`).
///
/// **Improvement:** the image can be a whole multiple of the original's size, `scale` times as
/// large across and down, as the loadout's panels are for a mod's larger picture. What is drawn
/// is placed in the original's pixels, and each of those is a square of the pane's; text is drawn
/// from the outline font that stands in for its font, where there is one (`drawTextInto`).
pub const Pane = struct {
    rgba: [][4]u8,
    size: [2]u32,
    /// How many of its pixels across and down stand for each of the original's.
    scale: u32 = 1,

    /// Sets the pixel at `at`, in the original's pixels, to `colour`, opaque, where it lies in the
    /// pane: the square of the pane's pixels that stands for it.
    pub fn plot(pane: Pane, at: [2]i32, colour: [3]u8) void {
        const x = std.math.cast(u32, at[0]) orelse return;
        const y = std.math.cast(u32, at[1]) orelse return;
        if (x >= pane.size[0] / pane.scale or y >= pane.size[1] / pane.scale) return;
        for (0..pane.scale) |down| {
            const row = (@as(usize, y) * pane.scale + down) * pane.size[0] + @as(usize, x) * pane.scale;
            @memset(pane.rgba[row..][0..pane.scale], .{ colour[0], colour[1], colour[2], opaque_alpha });
        }
    }

    /// The outline font that stands in for `opened` at the pane's size; none for a font without
    /// one, and none in a pane of the original's size, which keeps the bitmap glyphs as the game
    /// draws them.
    fn outlineOf(pane: Pane, opened: *const Opened) Allocator.Error!?outline.Sized {
        if (pane.scale == 1) return null;
        const shown = opened.outline orelse return null;
        return shown.at(@floatFromInt(pane.scale));
    }

    /// Where character `code` of a line is drawn when its place on the line starts at `at`, in the
    /// original's pixels: from `outlined`, the outline font at the pane's size, or as its bitmap
    /// glyph where there is none, the outline font has none for it, or it keeps its own colours.
    fn glyphPlacing(pane: Pane, opened: *const Opened, outlined: ?outline.Sized, code: u8, at: [2]f32) outline.Placing {
        const glyphs = outlined orelse return .bitmap;
        if (opened.own_colours.isSet(code)) return .bitmap;
        const scale: f32 = @floatFromInt(pane.scale);
        return glyphs.glyphAt(code, at[0] * scale, at[1] * scale, scale);
    }

    /// The outline glyph `glyph` of `atlas`, with its top left corner at `corner` in the pane's
    /// own pixels, rounded, in `colour` as far as it covers each pixel (`blend`).
    fn blendGlyph(pane: Pane, atlas: *const outline.Atlas, glyph: outline.Atlas.Placed, corner: [2]f32, colour: [3]u8) void {
        const across = atlas.image.width();
        const left: i64 = @intFromFloat(@round(corner[0]));
        const top: i64 = @intFromFloat(@round(corner[1]));
        for (0..glyph.height) |row| {
            for (0..glyph.width) |column| {
                const cover = atlas.pixels[((glyph.at[1] + row) * across + glyph.at[0] + column) * 4 + 3];
                if (cover != 0) pane.blend(.{ left + @as(i64, @intCast(column)), top + @as(i64, @intCast(row)) }, colour, cover);
            }
        }
    }

    /// Lays `colour` over the pixel at `at`, in the pane's own pixels, as far as `cover` says, from
    /// 0 for none to 255 for all, as alpha blending lays one colour over another; nothing past the
    /// pane's edges.
    fn blend(pane: Pane, at: [2]i64, colour: [3]u8, cover: u8) void {
        const x = std.math.cast(u32, at[0]) orelse return;
        const y = std.math.cast(u32, at[1]) orelse return;
        if (x >= pane.size[0] or y >= pane.size[1]) return;
        const pixel = &pane.rgba[@as(usize, y) * pane.size[0] + x];
        const most: f32 = std.math.maxInt(u8);
        const over = @as(f32, @floatFromInt(cover)) / most;
        const under = @as(f32, @floatFromInt(pixel[3])) / most * (1 - over);
        const alpha = over + under;
        if (alpha == 0) return;
        const from: @Vector(3, f32) = @floatFromInt(@as(@Vector(3, u8), pixel[0..3].*));
        const to: @Vector(3, f32) = @floatFromInt(@as(@Vector(3, u8), colour));
        const over_share: @Vector(3, f32) = @splat(over / alpha);
        const under_share: @Vector(3, f32) = @splat(under / alpha);
        const mixed: @Vector(3, u8) = @intFromFloat(@round(to * over_share + from * under_share));
        pixel.* = @as([3]u8, mixed) ++ .{@as(u8, @intFromFloat(@round(alpha * most)))};
    }

    /// `VFX_line_draw` (`winvfx16.dll`, `0x10002849`) of a line along a row or a column, as the
    /// loadout's bars draw them: every pixel from `from` to `to` in `colour`, both ends taken.
    pub fn line(pane: Pane, colour: [3]u8, from: [2]i32, to: [2]i32) void {
        assert(from[0] == to[0] or from[1] == to[1]);
        const step: [2]i32 = .{ std.math.sign(to[0] - from[0]), std.math.sign(to[1] - from[1]) };
        var at = from;
        while (true) : (at = .{ at[0] + step[0], at[1] + step[1] }) {
            pane.plot(at, colour);
            if (at[0] == to[0] and at[1] == to[1]) break;
        }
    }

    /// The alpha of a pixel drawn into a pane.
    pub const opaque_alpha = 255;
};

/// The colours `VFX_character_draw` draws a glyph in where its caller gives a remap table: each of
/// the glyph's bytes, a level of coverage, picks the table's entry, and that entry of VFX's palette
/// is drawn, save where the entry is `clear`. A level of 0 is drawn like any other; the tables
/// leave it clear.
///
/// **Unverified:** the loadout draws into textures of the device's texture format
/// (`loadout_image_convert`, `0x00446160`), and WinVFX writes a pixel 2 bytes wide only where the
/// texture's pixels are. A 16-bit texture takes the palette's colours at 16 bits, which OpenReliant
/// keeps at 8 bits a channel; a wider one would take the bare entries, a byte a pixel.
pub const Remap = struct {
    /// An entry for each level.
    table: []const u8,
    /// VFX's global palette, 8 bits a channel: in the loadout, `palette3`'s colours
    /// (`loadout_palette`, `0x004436B0`).
    palette: *const tga.Palette,

    /// The entry that leaves a level clear.
    pub const clear: u8 = 0xFF;

    /// The colour `level` is drawn in, or null where it is left clear. A level past the table is
    /// left clear, where VFX reads on past it (`Opened.Paint.ramp`).
    pub fn colour(remap: Remap, level: u8) ?[3]u8 {
        if (level >= remap.table.len) return null;
        const entry = remap.table[level];
        if (entry == clear) return null;
        return remap.palette[entry];
    }

    /// The colour of its fullest level, which a glyph's strokes are drawn in; null where it leaves
    /// that clear.
    fn fullest(remap: Remap) ?[3]u8 {
        return remap.colour(@intCast(remap.table.len -| 1));
    }

    /// The colour of the faintest level it draws past 0, which a glyph's strokes fade to at their
    /// edges; null where it draws none.
    fn faintest(remap: Remap) ?[3]u8 {
        for (1..remap.table.len) |level| {
            if (remap.colour(@intCast(level))) |found| return found;
        }
        return null;
    }
};

/// `VFX_character_draw` (`winvfx16.dll`, `0x10008819`) with a remap table: `glyph` with its top
/// left corner at `at`, in `remap`'s colours.
fn drawGlyphInto(pane: Pane, glyph: fnt.Glyph, at: [2]i32, remap: Remap) void {
    for (0..glyph.height) |row| {
        for (0..glyph.width) |column| {
            const colour = remap.colour(glyph.pixels[row * glyph.width + column]) orelse continue;
            pane.plot(.{ at[0] + @as(i32, @intCast(column)), at[1] + @as(i32, @intCast(row)) }, colour);
        }
    }
}

/// `hud_text` (`0x00480E40`) into `pane`: `text` in `opened`'s font at `at`, aligned as `alignment`
/// says, in `remap`'s colours, and returns where the line ends. The glyphs follow one another by
/// their widths, as `VFX_string_draw` (`winvfx16.dll`, `0x10008A11`) moves along; a code past those
/// `font_open` caches is left out, as `drawText` leaves it.
///
/// **Improvement:** in a pane larger than the original's (`Pane.scale`), the outline font that
/// stands in for the font draws its glyphs at the pane's size over the font's layout. A bitmap
/// glyph's strokes are drawn in the colour of the remap's fullest level and fade through the
/// others to its faintest at their edges, so an outline glyph is drawn in the fullest's colour, on
/// an edge in the faintest's, one of the original's pixels wide: the info panel's green text on a
/// dark edge, and the title's black letters edged in green.
pub fn drawTextInto(pane: Pane, opened: *const Opened, at: [2]i32, text: []const u8, remap: Remap, alignment: Align) Allocator.Error!i32 {
    if (text.len == 0) return at[0];
    const left: f32 = @floatFromInt(textLeft(opened.*, at[0], text, alignment, 1));
    const top: f32 = @floatFromInt(at[1]);
    const outlined = try pane.outlineOf(opened);
    // The edge the outline glyphs stand on, first, under every glyph of the line (`edge_width`).
    if (outlined) |glyphs| if (remap.faintest()) |edge| {
        const reach = edge_width * @as(f32, @floatFromInt(pane.scale));
        var line: Line = .{ .opened = opened, .text = text, .scale = 1, .x = left };
        while (line.next()) |glyph| switch (pane.glyphPlacing(opened, outlined, glyph.code, .{ glyph.left, top })) {
            .placed => |placed| for (edge_directions) |direction| {
                const corner = placed.corner + @as(@Vector(2, f32), direction) * @as(@Vector(2, f32), @splat(reach));
                pane.blendGlyph(glyphs.atlas, placed.glyph, corner, edge);
            },
            .blank, .bitmap => {},
        };
    };
    const ink = remap.fullest();
    var line: Line = .{ .opened = opened, .text = text, .scale = 1, .x = left };
    while (line.next()) |glyph| switch (pane.glyphPlacing(opened, outlined, glyph.code, .{ glyph.left, top })) {
        .blank => {},
        .placed => |placed| if (ink) |colour| pane.blendGlyph(outlined.?.atlas, placed.glyph, placed.corner, colour),
        .bitmap => if (opened.font.glyph(glyph.code)) |bitmap| drawGlyphInto(pane, bitmap, .{ @intFromFloat(glyph.left), at[1] }, remap),
    };
    return @intFromFloat(line.x);
}

/// `hud_text_wrapped` (`0x00480FD0`) into `pane`: `text` broken into lines at most `width` pixels
/// wide (`WrappedText`), at most `max_lines` of them, each drawn as `drawTextInto` draws a line,
/// `line_height` below the last. Returns how many lines it took, an empty one among them.
pub fn drawWrappedInto(
    pane: Pane,
    opened: *const Opened,
    at: [2]i32,
    text: []const u8,
    remap: Remap,
    alignment: Align,
    width: i32,
    line_height: i32,
    max_lines: usize,
) Allocator.Error!usize {
    var lines: WrappedText = .init(&opened.widths, text, width, max_lines);
    var taken: usize = 0;
    var y = at[1];
    while (lines.next()) |line| : (y += line_height) {
        _ = try drawTextInto(pane, opened, .{ at[0], y }, line, remap, alignment);
        taken += 1;
    }
    return taken;
}

/// A font of three codes for the tests of the drawing into a pane: `A`, three pixels wide and two
/// tall, levels 0, 15 and 1 over 2, 0 and 15; `B`, one pixel wide, level 3 over level 16; and a
/// space two pixels wide, all level 0.
fn paneTestFont() []const u8 {
    const header: fnt.Header = .{ .version = "2.\x00\x00".*, .count = 0x43, .height = 2, ._unknown_0c = 0 };
    const table_end = fnt.header_size + 0x43 * @sizeOf(u32);
    const a = std.mem.toBytes(@as(u32, 3)) ++ [_]u8{ 0, 15, 1, 2, 0, 15 };
    const b = std.mem.toBytes(@as(u32, 1)) ++ [_]u8{ 3, 16 };
    const space = std.mem.toBytes(@as(u32, 2)) ++ [_]u8{ 0, 0, 0, 0 };
    var table: [0x43]u32 = @splat(0);
    table[' '] = table_end;
    table['A'] = table_end + space.len;
    table['B'] = table_end + space.len + a.len;
    return std.mem.toBytes(header) ++ std.mem.sliceAsBytes(&table) ++ space ++ a ++ b;
}

/// A palette for the tests, entry `i` of which is `(i, 255 - i, 7)`.
fn paneTestPalette() tga.Palette {
    var palette: tga.Palette = undefined;
    for (&palette, 0..) |*entry, i| entry.* = .{ @intCast(i), @intCast(255 - i), 7 };
    return palette;
}

test drawTextInto {
    const font = try fnt.Font.parse(comptime paneTestFont());
    const opened: Opened = .open(font, null);
    const palette = paneTestPalette();
    // Level 0 clear, 1 to entry 0x40, 2 to entry 0x41, 3 clear, 15 to entry 0x4F.
    var table: [16]u8 = @splat(Remap.clear);
    table[1] = 0x40;
    table[2] = 0x41;
    table[15] = 0x4F;
    const remap: Remap = .{ .table = &table, .palette = &palette };
    const empty: [4]u8 = .{ 0, 0, 0, 0 };

    var rgba: [8 * 3][4]u8 = @splat(empty);
    const pane: Pane = .{ .rgba = &rgba, .size = .{ 8, 3 } };
    // Each glyph after the last by its width; the line ends past the last.
    try std.testing.expectEqual(7, try drawTextInto(pane, &opened, .{ 1, 1 }, "A B", remap, .left));
    const drawn = [_]struct { [2]u32, u8 }{
        .{ .{ 2, 1 }, 0x4F }, .{ .{ 3, 1 }, 0x40 }, .{ .{ 1, 2 }, 0x41 }, .{ .{ 3, 2 }, 0x4F },
    };
    for (drawn) |pixel| {
        const at = pixel[0];
        try std.testing.expectEqual([4]u8{ pixel[1], 255 - pixel[1], 7, 255 }, rgba[at[1] * 8 + at[0]]);
    }
    // What the remap leaves clear is left as it was: level 0, the `B`'s level 3, and its level 16,
    // past the table.
    var untouched: usize = 0;
    for (rgba) |pixel| {
        if (std.mem.eql(u8, &pixel, &empty)) untouched += 1;
    }
    try std.testing.expectEqual(rgba.len - drawn.len, untouched);

    // Centred, half the width comes off; to the right, all of it. A glyph cut by the pane's edge
    // keeps the part inside: the `A`'s level 2 falls off to the left.
    rgba = @splat(empty);
    try std.testing.expectEqual(3, try drawTextInto(pane, &opened, .{ 1, 0 }, "AB", remap, .centre));
    try std.testing.expectEqual([4]u8{ 0x4F, 0xB0, 7, 255 }, rgba[0]);
    try std.testing.expectEqual([4]u8{ 0x40, 0xBF, 7, 255 }, rgba[1]);
    try std.testing.expectEqual([4]u8{ 0x4F, 0xB0, 7, 255 }, rgba[8 + 1]);
    try std.testing.expectEqual(empty, rgba[8]);
    rgba = @splat(empty);
    try std.testing.expectEqual(8, try drawTextInto(pane, &opened, .{ 8, 0 }, "AA", remap, .right));
    try std.testing.expectEqual([4]u8{ 0x4F, 0xB0, 7, 255 }, rgba[3]);
    try std.testing.expectEqual([4]u8{ 0x41, 0xBE, 7, 255 }, rgba[8 + 5]);
    // Nothing to draw leaves the line where it starts.
    try std.testing.expectEqual(5, try drawTextInto(pane, &opened, .{ 5, 0 }, "", remap, .right));
}

test "text in a pane larger than the original's" {
    const gpa = std.testing.allocator;
    const palette = paneTestPalette();
    // Level 1, the faintest, to entry 0x40, and level 15, the fullest, to entry 0x4F.
    var table: [16]u8 = @splat(Remap.clear);
    table[1] = 0x40;
    table[15] = 0x4F;
    const remap: Remap = .{ .table = &table, .palette = &palette };
    const ink: [4]u8 = .{ 0x4F, 0xB0, 7, 255 };
    const edge: [4]u8 = .{ 0x40, 0xBF, 7, 255 };
    const empty: [4]u8 = .{ 0, 0, 0, 0 };
    const width = 24;
    var rgba: [width * 16][4]u8 = @splat(empty);
    const pane: Pane = .{ .rgba = &rgba, .size = .{ width, 16 }, .scale = 2 };

    // Without an outline font, each of the bitmap's pixels is a square of two by two.
    var opened: Opened = .open(try fnt.Font.parse(outline.testing.font), null);
    defer opened.deinit(gpa);
    try std.testing.expectEqual(12, try drawTextInto(pane, &opened, .{ 0, 0 }, "H#", remap, .left));
    for ([_][2]usize{ .{ 2, 4 }, .{ 3, 5 }, .{ 9, 13 }, .{ 14, 4 }, .{ 21, 13 } }) |at| {
        try std.testing.expectEqual(ink, rgba[at[1] * width + at[0]]);
    }
    try std.testing.expectEqual(empty, rgba[3 * width + 2]);
    try std.testing.expectEqual(empty, rgba[4 * width + 1]);

    // With one, H is drawn from it at the pane's size, on an edge two pixels wide, and `#`, which
    // it has no glyph for, keeps its bitmap.
    var boxes: outline.testing.Boxes = .{};
    const rasterizer = boxes.rasterizer();
    const face = rasterizer.open("face").?;
    var shown: outline.Outline = .{ .gpa = gpa, .rasterizer = rasterizer, .face = face, .file = null, .fit = (try outline.Fit.of(rasterizer, face, opened.font, &outline.level_cover, .bitmap, gpa)).? };
    defer shown.deinit();
    opened.outline = &shown;
    rgba = @splat(empty);
    try std.testing.expectEqual(12, try drawTextInto(pane, &opened, .{ 0, 0 }, "H#", remap, .left));
    const h = (try shown.at(2)).?.glyphAt('H', 0, 0, 2).placed;
    const left: usize = @intFromFloat(h.corner[0]);
    const top: usize = @intFromFloat(h.corner[1]);
    try std.testing.expectEqual(ink, rgba[top * width + left]);
    try std.testing.expectEqual(ink, rgba[(top + h.glyph.height - 1) * width + left + h.glyph.width - 1]);
    // The edge reaches two pixels out across and down, and the diagonals' 1.4 round to one.
    const right = left + h.glyph.width - 1;
    const bottom = top + h.glyph.height - 1;
    for ([_][2]usize{ .{ left, top - 1 }, .{ left, top - 2 }, .{ left - 2, top }, .{ right + 2, bottom }, .{ right + 1, bottom + 1 } }) |at| {
        try std.testing.expectEqual(edge, rgba[at[1] * width + at[0]]);
    }
    try std.testing.expectEqual(empty, rgba[(top - 3) * width + left]);
    try std.testing.expectEqual(empty, rgba[(bottom + 2) * width + right + 2]);
    try std.testing.expectEqual(ink, rgba[4 * width + 14]);

    // An outline glyph's edges blend with what lies under them: half covered over clear, its
    // colour half opaque, and over the edge, the two mixed.
    var pixel = [1][4]u8{empty};
    const one: Pane = .{ .rgba = &pixel, .size = .{ 1, 1 } };
    one.blend(.{ 0, 0 }, .{ 200, 100, 0 }, 128);
    try std.testing.expectEqual([4]u8{ 200, 100, 0, 128 }, pixel[0]);
    pixel[0] = .{ 0, 0, 0, 255 };
    one.blend(.{ 0, 0 }, .{ 200, 100, 0 }, 128);
    try std.testing.expectEqual([4]u8{ 100, 50, 0, 255 }, pixel[0]);
}

test drawWrappedInto {
    const font = try fnt.Font.parse(comptime paneTestFont());
    const opened: Opened = .open(font, null);
    const palette = paneTestPalette();
    var table: [16]u8 = @splat(Remap.clear);
    table[15] = 0x4F;
    const remap: Remap = .{ .table = &table, .palette = &palette };
    const empty: [4]u8 = .{ 0, 0, 0, 0 };
    var rgba: [8 * 8][4]u8 = @splat(empty);
    const pane: Pane = .{ .rgba = &rgba, .size = .{ 8, 8 } };

    // "AA AA" is 14 wide: at 7 a line, it breaks at the space, the second line 3 below the first.
    try std.testing.expectEqual(2, try drawWrappedInto(pane, &opened, .{ 0, 1 }, "AA AA", remap, .left, 7, 3, 3));
    for ([_][2]u32{ .{ 1, 1 }, .{ 4, 1 }, .{ 1, 4 }, .{ 4, 4 } }) |at| {
        try std.testing.expectEqual([4]u8{ 0x4F, 0xB0, 7, 255 }, rgba[at[1] * 8 + at[0]]);
    }
    // A line feed last takes a line with nothing in it, and no more lines are drawn than allowed.
    try std.testing.expectEqual(2, try drawWrappedInto(pane, &opened, .{ 0, 0 }, "A\n", remap, .left, 7, 3, 3));
    try std.testing.expectEqual(1, try drawWrappedInto(pane, &opened, .{ 0, 0 }, "AA AA", remap, .left, 7, 3, 1));
    try std.testing.expectEqual(0, try drawWrappedInto(pane, &opened, .{ 0, 0 }, "", remap, .left, 7, 3, 3));
}

test place {
    // Half of the way across is the middle of the screen, which is what the inset and the margin
    // between them come to: (640 - 0x21) / 2 rounded is 304, and 0x10 on top is 320.
    try std.testing.expectEqual([2]i32{ 320, 240 }, place(.{ 640, 480 }, .{ 0, 0 }, 0.5, 0.5, 1));
    try std.testing.expectEqual([2]i32{ 960, 540 }, place(.{ 1920, 1080 }, .{ 0, 0 }, 0.5, 0.5, 1));
    // The offset is added as it stands, and a fraction of nothing leaves only the margin.
    try std.testing.expectEqual([2]i32{ 6, 116 }, place(.{ 640, 480 }, .{ -10, 100 }, 0, 0, 1));
    // The whole way across stops a margin and an inset short of the far edge.
    try std.testing.expectEqual([2]i32{ 1903, 1063 }, place(.{ 1920, 1080 }, .{ 0, 0 }, 1, 1, 1));
}

test "a scaled element keeps its share of the window" {
    // Drawn twice its own size, what the display measures in its own pixels doubles: the margin,
    // the offset and the inset. The fraction of the window does not.
    try std.testing.expectEqual([2]i32{ 12, 232 }, place(.{ 640, 480 }, .{ -10, 100 }, 0, 0, 2));
    // Half of the way across stays within a pixel or so of the middle of the window: the inset
    // grows with the display, which moves the middle by half of it.
    try std.testing.expectEqual([2]i32{ 319, 239 }, place(.{ 640, 480 }, .{ 0, 0 }, 0.5, 0.5, 2));
    try std.testing.expectEqual([2]i32{ 1278, 718 }, place(.{ 2560, 1440 }, .{ 0, 0 }, 0.5, 0.5, 3));
    // The whole way across keeps the margin and the inset, both grown with the display.
    try std.testing.expectEqual([2]i32{ 2509, 1389 }, place(.{ 2560, 1440 }, .{ 0, 0 }, 1, 1, 3));
}

test UiScale {
    // At 100, the art stands against any window as it stood against the game's 640 by 480.
    const full: UiScale = .{ .percent = 100 };
    try std.testing.expectEqual(1, full.of(original_screen));
    // Wider than it is tall: the side with room for less wins.
    try std.testing.expectEqual(3, full.of(.{ 2560, 1440 }));
    try std.testing.expectEqual(3.2, full.of(.{ 2048, 1536 }));
    // By default, as the game drew it on 800 by 600.
    try std.testing.expectApproxEqAbs(1, (UiScale{}).of(.{ 800, 600 }), 1e-6);
    try std.testing.expectApproxEqAbs(1.8, (UiScale{}).of(.{ 1920, 1080 }), 1e-6);
    try std.testing.expectApproxEqAbs(0.625, (UiScale{ .percent = 50 }).of(.{ 800, 600 }), 1e-6);
}

test gridPlace {
    const first = gridPlace(.{ 640, 480 }, 0, 1);
    // From half-way across, less the grid's own offset.
    try std.testing.expectEqual(place(.{ 640, 480 }, grid_offset, 0.5, 0, 1), first);
    // Two to a row: the next stands a column across, the one after a row down.
    try std.testing.expectEqual([2]i32{ first[0] + grid_across, first[1] }, gridPlace(.{ 640, 480 }, 1, 1));
    try std.testing.expectEqual([2]i32{ first[0], first[1] + grid_down }, gridPlace(.{ 640, 480 }, 2, 1));
    try std.testing.expectEqual([2]i32{ first[0] + grid_across, first[1] + grid_down }, gridPlace(.{ 640, 480 }, 3, 1));
    // Scaled, the grid's own spacing grows with it.
    const larger = gridPlace(.{ 640, 480 }, 3, 2);
    const larger_first = gridPlace(.{ 640, 480 }, 0, 2);
    try std.testing.expectEqual([2]i32{ larger_first[0] + grid_across * 2, larger_first[1] + grid_down * 2 }, larger);
}

test Opened {
    const font = try fnt.Font.parse(comptime fnt.testing.font(false));
    const opened: Opened = .open(font, null);

    // Every code the font draws has its width cached, and the rest count as nothing.
    var drawn: usize = 0;
    for (0..cached_codes) |code| {
        const glyph = font.glyph(code) orelse {
            try std.testing.expectEqual(0, opened.widths[code]);
            continue;
        };
        drawn += 1;
        try std.testing.expectEqual(@as(u16, @truncate(glyph.width)), opened.widths[code]);
    }
    try std.testing.expect(drawn > 0);

    // A line is as wide as its codes together, and an empty one is nothing.
    try std.testing.expectEqual(0, opened.textWidth(""));
    const code: u8 = @intCast(for (0..cached_codes) |c| {
        if (opened.widths[c] > 0) break c;
    } else unreachable);
    const twice = [2]u8{ code, code };
    try std.testing.expectEqual(@as(u32, opened.widths[code]) * 2, opened.textWidth(&twice));
}

test textLeft {
    const opened: Opened = .open(try fnt.Font.parse(comptime fnt.testing.font(false)), null);
    const code: u8 = @intCast(for (0..cached_codes) |c| {
        if (opened.widths[c] > 0) break c;
    } else unreachable);
    const text = [2]u8{ code, code };
    const width: i32 = @intCast(opened.textWidth(&text));

    try std.testing.expectEqual(100, textLeft(opened, 100, &text, .left, 1));
    try std.testing.expectEqual(100 - (width >> 1), textLeft(opened, 100, &text, .centre, 1));
    try std.testing.expectEqual(100 - width, textLeft(opened, 100, &text, .right, 1));
    // Drawn larger, the line is wider, so a centred one starts further back.
    try std.testing.expectEqual(100 - width * 2, textLeft(opened, 100, &text, .right, 2));
}

test "a ramp font's glyphs are levels of grey" {
    // Level 0 clear, 15 white, and 16, which the game reads past its table for, clear too.
    try std.testing.expectEqual(0, rampLevel(0));
    try std.testing.expectEqual(17, rampLevel(1));
    try std.testing.expectEqual(255, rampLevel(15));
    try std.testing.expectEqual(0, rampLevel(16));

    const gpa = std.testing.allocator;
    var opened: Opened = .ramp(try fnt.Font.parse(comptime fnt.testing.font(true)));
    defer opened.deinit(gpa);
    const code: u8 = @intCast(for (0..cached_codes) |c| {
        if (opened.widths[c] > 0) break c;
    } else unreachable);
    const image = (try glyphImage(&opened, gpa, code)).?;
    const glyph = opened.font.glyph(code).?;
    for (glyph.pixels, 0..) |level, at| {
        const pixel = image.levels[0].texels[at * 4 ..][0..4];
        try std.testing.expectEqual(rampLevel(level), pixel[0]);
        try std.testing.expectEqual(pixel[0], pixel[2]);
        try std.testing.expectEqual(@as(u8, if (level == 0 or level > ramp_top) 0 else 255), pixel[3]);
    }
}

test "a transparent font palette entry contributes no colour when filtered" {
    const gpa = std.testing.allocator;
    const palette = comptime palette: {
        var colours: [spr.palette_size]u8 = @splat(0);
        colours[1 * 3 ..][0..3].* = .{ 63, 0, 61 };
        colours[2 * 3 ..][0..3].* = .{ 24, 12, 0 };
        break :palette colours;
    };
    var opened: Opened = .open(try .parse(comptime outline.testing.fontInked(.{ 1, 2, 2 }, palette)), null);
    defer opened.deinit(gpa);
    opened.transparent_index = 1;
    const against_orange = Ink.blackOn(opened, .{ 97, 48, 0 }).?;
    try std.testing.expectEqual([3]u8{ 0, 0, 0 }, against_orange.colour.?);
    try std.testing.expectEqual(1, against_orange.cover[0]);
    try std.testing.expectEqual(0, against_orange.cover[1]);
    try std.testing.expectEqual(0, against_orange.cover[2]);
    const clear = (try glyphImage(&opened, gpa, '#')).?.levels[0].texels;
    const ink = (try glyphImage(&opened, gpa, 'A')).?.levels[0].texels;
    const first_inked_pixel = (2 * 6 + 1) * 4;
    try std.testing.expectEqual([4]u8{ 0, 0, 0, 0 }, clear[first_inked_pixel..][0..4].*);
    try std.testing.expectEqual([4]u8{ 97, 48, 0, 255 }, ink[first_inked_pixel..][0..4].*);
}

test typeInto {
    const opened: Opened = .open(try fnt.Font.parse(comptime fnt.testing.font(true)), null);
    const width: u32 = opened.widths[1];
    var typed: winmain.Typed = .{};
    var buffer: [4]u8 = undefined;
    var length: usize = 0;
    const measure: Fit = .{ .font = &opened, .max_width = width * 3 };
    // Code 1 is the fixture's one glyph: two of them stay narrower than three, a third doesn't.
    for (0..3) |_| typed.push(1);
    for (0..3) |_| typeInto(&typed, &buffer, &length, measure);
    try std.testing.expectEqual(2, length);
    // A backspace takes the last off, and with nothing typed nothing changes.
    typed.push(backspace);
    typeInto(&typed, &buffer, &length, measure);
    typeInto(&typed, &buffer, &length, measure);
    try std.testing.expectEqual(1, length);
    // Code 2 has no glyph and no width, and the line stops at the buffer's end.
    for (0..6) |_| typed.push(2);
    for (0..6) |_| typeInto(&typed, &buffer, &length, measure);
    try std.testing.expectEqual(buffer.len, length);
    // Unmeasured, a line takes characters while it has room.
    length = 0;
    for (0..6) |_| typed.push(1);
    for (0..6) |_| typeInto(&typed, &buffer, &length, null);
    try std.testing.expectEqual(buffer.len, length);
}

test drawVersion {
    const gpa = std.testing.allocator;
    var opened: Opened = .open(try fnt.Font.parse(comptime fnt.testing.font(true)), null);
    defer opened.deinit(gpa);
    var recorder: device.testing.Recorder = .{ .gpa = gpa };
    defer recorder.deinit();

    // Drawn twice its size, the line ends 16 pixels in from the right edge and 16 up from the
    // foot. The fixture's code 1, the version's last character, is the only one with a glyph.
    try drawVersion(&opened, gpa, recorder.interface(), .{ 2048, 1536 }, "\x01", 2);
    try std.testing.expectEqual(1, recorder.draws.items.len);
    const width: f32 = @floatFromInt(opened.widths[1]);
    const height: f32 = @floatFromInt(opened.font.header.height);
    const corners = recorder.drawn(0);
    try std.testing.expectEqual(2048 - 16, corners[2].x);
    try std.testing.expectEqual(1536 - 16, corners[2].y);
    try std.testing.expectEqual(2048 - 16 - width * 2, corners[0].x);
    try std.testing.expectEqual(1536 - 16 - height * 2, corners[0].y);
}

test "the menus' glyphs are magnified from their coverage" {
    const gpa = std.testing.allocator;
    var recorder: device.testing.Recorder = .{ .gpa = gpa };
    defer recorder.deinit();
    // The display's text keeps the device's filter; the menus', drawn as levels of one colour, is
    // magnified from its coverage.
    var display: Opened = .open(try fnt.Font.parse(comptime fnt.testing.font(true)), null);
    defer display.deinit(gpa);
    var menus: Opened = .ramp(try fnt.Font.parse(comptime fnt.testing.font(true)));
    defer menus.deinit(gpa);
    _ = try drawText(&display, gpa, recorder.interface(), .{ 0, 0 }, "\x01", .{ 1, 1, 1, 1 }, .left, 2);
    _ = try drawText(&menus, gpa, recorder.interface(), .{ 0, 0 }, "\x01", .{ 1, 1, 1, 1 }, .left, 2);
    try std.testing.expectEqual(.sharp, display.images[1].?.magnify);
    try std.testing.expectEqual(.coverage, menus.images[1].?.magnify);
}

test "an outline font draws over the bitmap font's layout" {
    const gpa = std.testing.allocator;
    var recorder: device.testing.Recorder = .{ .gpa = gpa };
    defer recorder.deinit();
    var boxes: outline.testing.Boxes = .{};
    const rasterizer = boxes.rasterizer();
    const face = rasterizer.open("face").?;
    var opened: Opened = .ramp(try fnt.Font.parse(outline.testing.font));
    defer opened.deinit(gpa);
    var shown: outline.Outline = .{ .gpa = gpa, .rasterizer = rasterizer, .face = face, .file = null, .fit = (try outline.Fit.of(rasterizer, face, opened.font, &outline.level_cover, .bitmap, gpa)).? };
    defer shown.deinit();
    opened.outline = &shown;
    // First the black edge H stands on, its glyph eight times, a bitmap's pixel out each way; then
    // H from the outline font's atlas, centred on the bitmap's glyph, then `#`,
    // which it has no glyph for, from the bitmap's, in its own place six pixels on: the line ends
    // as the bitmap font lays it out, whatever the outline's.
    const end = try drawText(&opened, gpa, recorder.interface(), .{ 30, 100 }, "H#", .{ 1, 1, 1, 1 }, .left, 3);
    try std.testing.expectEqual(30 + 2 * 6 * 3, end);
    try std.testing.expectEqual(edge_directions.len + 2, recorder.draws.items.len);
    try std.testing.expectEqual(&shown.atlases[0].?.image, recorder.draws.items[0].state.texture.?);
    try std.testing.expectEqual(32.5 + 3, recorder.drawn(0)[0].x);
    try std.testing.expectEqual(32.5 - 3, recorder.drawn(1)[0].x);
    try std.testing.expectEqual(device.pack(.{ 0, 0, 0, 1 }), recorder.drawn(0)[0].diffuse);
    const glyph = edge_directions.len;
    try std.testing.expectEqual(&shown.atlases[0].?.image, recorder.draws.items[glyph].state.texture.?);
    try std.testing.expectEqual(32.5, recorder.drawn(glyph)[0].x);
    try std.testing.expectEqual(device.pack(.{ 1, 1, 1, 1 }), recorder.drawn(glyph)[0].diffuse);
    try std.testing.expectEqual(&opened.images['#'].?, recorder.draws.items[glyph + 1].state.texture.?);
    try std.testing.expectEqual(48, recorder.drawn(glyph + 1)[0].x);
}

test drawText {
    const gpa = std.testing.allocator;
    var opened: Opened = .open(try fnt.Font.parse(comptime fnt.testing.font(true)), null);
    defer opened.deinit(gpa);

    // A device that keeps what it was asked to draw.
    var recorder: device.testing.Recorder = .{ .gpa = gpa };
    defer recorder.deinit();

    // The fixture's code 1 is the only one with a glyph; code 0 has none and draws nothing.
    const text = [_]u8{ 1, 0, 1 };
    const ended = try drawText(&opened, gpa, recorder.interface(), .{ 10, 20 }, &text, .{ 1, 1, 1, 1 }, .left, 1);
    try std.testing.expectEqual(2, recorder.draws.items.len);
    for (recorder.draws.items) |made| {
        try std.testing.expectEqual(device.Primitive.fan, made.primitive);
        try std.testing.expectEqual(4, made.count);
    }

    // The first glyph stands where the line does, and the second follows the first's width along,
    // the code with no glyph having moved nothing.
    const width: f32 = @floatFromInt(opened.widths[1]);
    try std.testing.expectEqual(10, recorder.drawn(0)[0].x);
    try std.testing.expectEqual(20, recorder.drawn(0)[0].y);
    try std.testing.expectEqual(10 + width, recorder.drawn(1)[0].x);
    try std.testing.expectEqual(@as(i32, @intFromFloat(10 + width * 2)), ended);

    // Each is as tall as the font and as wide as the glyph, and drawn over the scene.
    const height: f32 = @floatFromInt(opened.font.header.height);
    try std.testing.expectEqual(10 + width, recorder.drawn(0)[2].x);
    try std.testing.expectEqual(20 + height, recorder.drawn(0)[2].y);
    const state = recorder.draws.items[0].state;
    try std.testing.expect(!state.depth.testing);
    try std.testing.expect(!state.depth.writing);
    try std.testing.expectEqual(srd3d.factors(.alpha), state.blend);
    try std.testing.expectEqual(overlayState(state.texture), state);

    // Drawn twice the size, a glyph covers twice as much and the line is twice as long.
    recorder.clear();
    _ = try drawText(&opened, gpa, recorder.interface(), .{ 0, 0 }, text[0..1], .{ 1, 1, 1, 1 }, .left, 2);
    try std.testing.expectEqual(width * 2, recorder.drawn(0)[2].x);
    try std.testing.expectEqual(height * 2, recorder.drawn(0)[2].y);
}

test textInk {
    // Each box of the font is 6 by 8, inked from column 1 to 4 and row 2 to 6, and a space has none.
    var opened: Opened = .monochrome(try .parse(comptime outline.testing.font));
    try std.testing.expectEqual(Clip{ .left = 11, .top = 22, .right = 27, .bottom = 27 }, (try textInk(&opened, .{ 10, 20 }, "A A", .left, 1)).?);
    // Centred, the line starts half its width before the point, and twice the size, it covers twice
    // as much.
    try std.testing.expectEqual(Clip{ .left = 2, .top = 22, .right = 18, .bottom = 27 }, (try textInk(&opened, .{ 10, 20 }, "A A", .centre, 1)).?);
    try std.testing.expectEqual(Clip{ .left = 2, .top = 4, .right = 10, .bottom = 14 }, (try textInk(&opened, .{ 0, 0 }, "H", .left, 2)).?);
    try std.testing.expectEqual(null, try textInk(&opened, .{ 10, 20 }, "  ", .left, 1));
}

test "the instruments' parts as a mod's display places them" {
    const gpa = std.testing.allocator;
    var recorder: device.testing.Recorder = .{ .gpa = gpa };
    defer recorder.deinit();
    var opened: Opened = .monochrome(try .parse(comptime outline.testing.font));
    defer opened.deinit(gpa);
    var placed: parts.Parts = .{};
    placed.placements.set(.radio_speaker, .{ .place = .{ .offset = .{ 5, 0 }, .scale = 2 }, .alignment = .right, .words = .of("H") });
    placed.placements.set(.radio_face, .{ .place = .{ .scale = 2 } });
    var pen = testing.pen(undefined, gpa, recorder.interface());
    pen.parts = &placed;

    // The speaker's name writes H, 6 pixels wide, at twice its size, ending at its place and moved
    // 5 pixels right; where it drew is noted.
    _ = try pen.partTextIn(.radio_speaker, &opened, .{ 100, 50 }, "AAA", .left);
    try std.testing.expectEqual(1, recorder.draws.items.len);
    try std.testing.expectEqual(93, recorder.last()[0].x);
    try std.testing.expectEqual(105, recorder.last()[2].x);
    try std.testing.expectEqual(66, recorder.last()[2].y);
    try std.testing.expectEqual(Clip{ .left = 93, .top = 50, .right = 105, .bottom = 66 }, placed.drawn.get(.radio_speaker).?);

    // The face, twice its size, shows whole: the window's clip grows with it from its corner.
    var rgba: [4 * 4 * 4]u8 = @splat(0);
    var level = [1]srtexture.Level{.{ .width = 4, .height = 4, .texels = &rgba }};
    var picture: srtexture.Image = .{ .levels = &level };
    recorder.clear();
    pen.partImage(.radio_face, &picture, .{ 4, 4 }, .{ 10, 10 }, .{ .clip = .{ .left = 10, .top = 10, .right = 14, .bottom = 14 } });
    try std.testing.expectEqual(18, recorder.last()[2].x);
    try std.testing.expectEqual(18, recorder.last()[2].y);

    // Hidden, it draws nothing, but where it would is noted.
    placed.placements.set(.radio_face, .{ .place = .{ .hidden = true } });
    placed.drawn = .initFill(null);
    recorder.clear();
    pen.partImage(.radio_face, &picture, .{ 4, 4 }, .{ 10, 10 }, .{});
    try std.testing.expectEqual(0, recorder.draws.items.len);
    try std.testing.expectEqual(Clip{ .left = 10, .top = 10, .right = 14, .bottom = 14 }, placed.drawn.get(.radio_face).?);
}

/// What `hud_init` loads for the display to draw with. An image is made of a shape or a glyph the
/// first time it is drawn, by the display, the pause menu or a script, so each of them draws with
/// the allocator the resources were loaded in. `deinit` frees the images with the rest.
pub const Resources = struct {
    art: Art,
    /// Read the arena sprites when the HUD first needs them.
    arena_archive: ?bigfile.Hog = null,
    outlines: ?*outline.Outlines = null,
    arena_shapes: ?@import("interface/canvas.zig").Shapes = null,
    standings_art: ?Art = null,
    standings_font: ?Opened = null,
    /// `blufont.fnt` (`0x00595490`), which every line of the display's own text is written in: the
    /// readouts, the clock, the cluster's figures, the view's name and the windows. `0x004A2AF0`
    /// opens it for the hardware renderers, and `soft_blufont.fnt`, the same letters, for the
    /// software one; OpenReliant draws the hardware display. Newtown stands in for it
    /// (`Opened.standIn`).
    font: Opened,
    /// The fonts the target's ranges are written in.
    target_fonts: TargetFonts,
    /// The power ball's tables, and the image it is drawn into.
    ball: *power.Ball,
    /// The ball the mods' displays draw (`hud.power_ball`), apart from the window's, so that both
    /// can draw in one frame.
    ///
    /// **Improvement:** OpenReliant's, for the mods' displays.
    scripts_ball: *power.Ball,

    pub const font_name = "BLUFONT.FNT";

    /// Loads what the display draws with from the resource archive: `shapes`, the display's set
    /// (`hardware_shapes`), with its global palette and the mod pictures that replace its shapes;
    /// the fonts, which `0x004A2AF0` opens, with the outline fonts from `outlines` replacing them;
    /// and the power ball, which `hud_init` works out.
    pub fn load(gpa: Allocator, archive: bigfile.Hog, shapes: spr.Sprite, outlines: ?*outline.Outlines) !Resources {
        const global = globalPalette(shapes);
        warnCutShort(shapes, hardware_shapes);
        var art: Art = try .init(gpa, shapes, global, .of(archive.mods, hardware_shapes));
        errdefer art.deinit(gpa);
        var font = try openFont(gpa, archive, font_name, global, outlines);
        errdefer closeFont(&font, gpa);
        var small = try openFont(gpa, archive, TargetFonts.small_name, global, null);
        errdefer closeFont(&small, gpa);
        var new = try openFont(gpa, archive, TargetFonts.new_name, global, null);
        errdefer closeFont(&new, gpa);
        const picture = try matmanager.readPixels(gpa, archive, power.picture_name, .multiples);
        defer picture.deinit(gpa);
        const ball: *power.Ball = try .create(gpa, picture);
        errdefer ball.destroy(gpa);
        return .{ .art = art, .arena_archive = archive, .outlines = outlines, .font = font, .target_fonts = .{ .small = small, .new = new }, .ball = ball, .scripts_ball = try .create(gpa, picture) };
    }

    /// Frees what `load` made in `gpa`, and the images made of its shapes and its fonts' glyphs.
    pub fn deinit(resources: *Resources, gpa: Allocator) void {
        if (resources.standings_art) |*art| art.deinit(gpa);
        if (resources.standings_font) |*font| closeFont(font, gpa);
        if (resources.arena_shapes) |*shapes| shapes.deinit(gpa);
        resources.art.deinit(gpa);
        closeFont(&resources.font, gpa);
        closeFont(&resources.target_fonts.small, gpa);
        closeFont(&resources.target_fonts.new, gpa);
        resources.ball.destroy(gpa);
        resources.scripts_ball.destroy(gpa);
        resources.* = undefined;
    }

    fn arenaIcons(resources: *Resources, gpa: Allocator) ?*Art {
        if (resources.arena_archive) |archive| {
            resources.arena_archive = null;
            resources.arena_shapes = @import("interface/canvas.zig").Shapes.read(gpa, &archive, "DMICONS.SPR");
            // mp_draw_target_badge restores the HUD palette before calling the scenario.
            if (resources.arena_shapes) |*shapes| shapes.art.global = resources.art.global;
            if (archive.has(standings.font_name)) {
                resources.standings_font = openFont(gpa, archive, standings.font_name, resources.art.global, null) catch null;
                if (resources.standings_font) |*font| {
                    font.transparent_index = standings.font_transparent_index;
                    if (resources.outlines) |made| if (resources.arena_shapes) |*shapes| {
                        if (shapes.art.set.paletteAt(standings.palette_block)) |palette| {
                            const background = paletteColour(palette, standings.font_background_index);
                            if (Ink.blackOn(font.*, background)) |ink| font.standInWith(made, standings.font_name, ink) catch |err| {
                                log.warn("using the bitmap scoreboard font: {s}", .{@errorName(err)});
                            };
                        }
                    };
                }
            }
        }
        return if (resources.arena_shapes) |*shapes| &shapes.art else null;
    }

    pub fn standingsArt(resources: *Resources, gpa: Allocator) !?*Art {
        if (resources.standings_art == null) {
            const icons = resources.arenaIcons(gpa) orelse return null;
            const palette = icons.set.paletteAt(standings.palette_block);
            resources.standings_art = try .init(gpa, icons.set, palette, null);
        }
        return &resources.standings_art.?;
    }

    fn openFont(gpa: Allocator, archive: bigfile.Hog, name: []const u8, global: ?*const [spr.palette_size]u8, outlines: ?*outline.Outlines) !Opened {
        const bytes = try archive.readFile(gpa, name);
        errdefer gpa.free(bytes);
        var opened: Opened = .open(try fnt.Font.parse(bytes), global);
        if (outlines) |made| try opened.standIn(made, name);
        return opened;
    }

    /// Frees a font `openFont` opened: its glyphs' images and its file.
    fn closeFont(opened: *Opened, gpa: Allocator) void {
        opened.deinit(gpa);
        gpa.free(opened.font.bytes);
    }
};

test Resources {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const font = comptime fnt.testing.font(true);
    const set = try spr.testing.paletteAndShape(gpa);
    defer gpa.free(set);
    try bigfile.testing.write(gpa, io, tmp.dir, bigfile.resource_name, &.{
        .{ .name = "DMICONS.SPR", .data = set },
        .{ .name = Resources.font_name, .data = font },
        .{ .name = TargetFonts.small_name, .data = font },
        .{ .name = TargetFonts.new_name, .data = font },
        .{ .name = power.picture_name, .data = &matmanager.testing.picture },
    });
    var archive: bigfile.Hog = try .open(gpa, io, tmp.dir, bigfile.resource_name);
    defer archive.close(gpa);
    var recorder: device.testing.Recorder = .{ .gpa = gpa, .textures = .{} };
    defer recorder.deinit();
    {
        var resources: Resources = try .load(gpa, archive, try .parse(set), null);
        defer resources.deinit(gpa);
        try std.testing.expectEqual(null, resources.arena_shapes);
        const icons = resources.arenaIcons(gpa).?;
        try std.testing.expectEqual(icons, resources.arenaIcons(gpa).?);
        try std.testing.expectEqual(resources.art.global, icons.global);
        // The images made of the shapes and glyphs drawn, as the pause menu draws them, are freed
        // with the rest.
        try drawShape(&resources.art, gpa, recorder.interface(), 1, .{ 0, 0 }, .{ 1, 1, 1, 1 }, 1);
        for ([_]*Opened{ &resources.font, &resources.target_fonts.small, &resources.target_fonts.new }) |opened| {
            _ = try drawText(opened, gpa, recorder.interface(), .{ 0, 0 }, "\x01", .{ 1, 1, 1, 1 }, .left, 1);
            try std.testing.expect(opened.images[1] != null);
        }
        try std.testing.expect(resources.art.images[1] != null);
        try std.testing.expectEqual(4, recorder.draws.items.len);
        // And the power ball's, as the power display draws it.
        recorder.textures.?.make(&resources.ball.image);
    }
    // Their textures went back to the device.
    try std.testing.expectEqual(5, recorder.textures.?.made);
    try std.testing.expectEqual(0, recorder.textures.?.held());

    // A font that can't be read makes the load fail, and frees what it had loaded.
    try bigfile.testing.write(gpa, io, tmp.dir, "broken.hog", &.{
        .{ .name = Resources.font_name, .data = font },
        .{ .name = TargetFonts.small_name, .data = font },
        .{ .name = TargetFonts.new_name, .data = "x" },
        .{ .name = power.picture_name, .data = &matmanager.testing.picture },
    });
    var broken: bigfile.Hog = try .open(gpa, io, tmp.dir, "broken.hog");
    defer broken.close(gpa);
    try std.testing.expectError(error.Truncated, Resources.load(gpa, broken, try .parse(set), null));
}

/// A ship type's own shapes, which the display draws in place of its own set's, and what their
/// images are made in: its schematic, the ship status indicator's picture of it; and for a mod's
/// type, its wire frame and its wing icon (`create.Type`).
pub const TypeArt = struct {
    art: *Art,
    gpa: Allocator,
};

/// What the display draws with in a frame, which `draw` makes once and hands each of its elements:
/// its shapes, its font and the strings, what its images and its text are made in, the device it
/// draws into, the screen's size, the colour and the scale it is drawn at, and how it shakes. The
/// windows draw with it too (`windows.Canvas`).
pub const Pen = struct {
    art: *Art,
    font: *Opened,
    strings: *const language.Language,
    gpa: Allocator,
    /// What the display draws into: Surrender's device.
    device: device.Device,
    /// The window's size (`place`).
    screen: [2]u32,
    colour: [4]f32,
    /// How many of the screen's pixels each of the display's own spans (`UiScale.of`).
    scale: f32,
    /// How the display shakes this frame (`Interference.Shown.shake`); null while it stands still.
    shake: ?Shake = null,
    /// Where the mods' displays put the instruments' parts, and where each draws (`partText`);
    /// null to draw them as the game does.
    parts: ?*parts.Parts = null,

    /// The pen at `brightness` of its colour, as `hud_draw` makes the global palette that much
    /// darker.
    pub fn dimmed(pen: Pen, brightness: f32) Pen {
        var other = pen;
        for (other.colour[0..3]) |*channel| channel.* *= brightness;
        return other;
    }

    /// The pen, drawing a ship type's own shapes, `own`, in place of the display's.
    pub fn drawing(pen: Pen, own: TypeArt) Pen {
        var other = pen;
        other.art = own.art;
        other.gpa = own.gpa;
        return other;
    }

    /// The pen, drawing `scale` times the display's own size, as a window draws at its own.
    pub fn sized(pen: Pen, scale: f32) Pen {
        var other = pen;
        other.scale = scale;
        return other;
    }

    /// Shape `index` of the display's shapes at `at`, drawn as `how` says.
    pub fn shapeWith(pen: Pen, index: usize, at: [2]i32, how: Draw) Error!void {
        try drawShapeWith(pen.art, pen.gpa, pen.device, index, at, pen.colour, pen.scale, how);
    }

    /// Shape `index` at `at`, drawn still.
    pub fn shape(pen: Pen, index: usize, at: [2]i32) Error!void {
        try pen.shapeWith(index, at, .{});
    }

    /// Shape `index` at `at`, shaken while the display shakes (`hud_blit`).
    pub fn shaky(pen: Pen, index: usize, at: [2]i32) Error!void {
        try pen.shapeWith(index, at, .{ .shake = pen.shake });
    }

    /// `words` in `font` at `at`, lined up by `alignment`; where the line ends (`drawText`).
    pub fn textIn(pen: Pen, font: *Opened, at: [2]i32, words: []const u8, alignment: Align) Allocator.Error!i32 {
        return drawText(font, pen.gpa, pen.device, at, words, pen.colour, alignment, pen.scale);
    }

    /// Draws a sprite through a part's placement and records its bounds.
    pub fn partShape(pen: Pen, part: parts.Part, index: usize, at: [2]i32) Error!void {
        const all = pen.parts orelse return pen.shape(index, at);
        const asked = all.placements.getPtrConst(part).place;
        var placing: Placing = .of(pen.device, pen.gpa, asked, pen.scale);
        defer all.note(part, placing.drawn);
        var drawn = pen.sized(pen.scale * asked.scale);
        drawn.device = placing.interface();
        try drawn.shape(index, at);
    }

    /// `words` in `font` at `at`, lined up by `alignment`, as the part `part` of its instrument:
    /// moved, scaled from `at`, aligned, given other words or hidden as the mods' displays place
    /// it, with where it draws noted (`parts`). Where the line ends, as it would be drawn at `at`.
    pub fn partTextIn(pen: Pen, part: parts.Part, font: *Opened, at: [2]i32, words: []const u8, alignment: Align) Allocator.Error!i32 {
        const all = pen.parts orelse return pen.textIn(font, at, words, alignment);
        const asked = all.placements.getPtrConst(part);
        var placing: Placing = .of(pen.device, pen.gpa, asked.place, pen.scale);
        defer all.note(part, placing.drawn);
        var drawn = pen.sized(pen.scale * asked.place.scale);
        drawn.device = placing.interface();
        const shown = if (asked.words) |*own| own.slice() else words;
        return drawn.textIn(font, at, shown, asked.alignment orelse alignment);
    }

    /// `partTextIn` in the display's font.
    pub fn partText(pen: Pen, part: parts.Part, at: [2]i32, words: []const u8, alignment: Align) Allocator.Error!i32 {
        return pen.partTextIn(part, pen.font, at, words, alignment);
    }

    /// `picture` with its top left corner at `corner` on the screen, `size` of the display's
    /// pixels across and down, drawn as `how` says (`drawImageAs`), as the part `part` of its
    /// instrument: moved, scaled from `corner` or hidden as the mods' displays place it, with
    /// where it draws noted. The clip grows with it from `corner`, so that a larger part shows as
    /// much of itself.
    pub fn partImage(pen: Pen, part: parts.Part, picture: *srtexture.Image, size: [2]u32, corner: [2]i32, how: Draw) void {
        const at: [2]f32 = .{ @floatFromInt(corner[0]), @floatFromInt(corner[1]) };
        const all = pen.parts orelse return drawImageAs(pen.device, picture, size, at, pen.colour, pen.scale, how);
        const asked = all.placements.getPtrConst(part).place;
        var placing: Placing = .of(pen.device, pen.gpa, asked, pen.scale);
        defer all.note(part, placing.drawn);
        var grown = how;
        if (how.clip) |clip| grown.clip = .{
            .left = at[0] + (clip.left - at[0]) * asked.scale,
            .top = at[1] + (clip.top - at[1]) * asked.scale,
            .right = at[0] + (clip.right - at[0]) * asked.scale,
            .bottom = at[1] + (clip.bottom - at[1]) * asked.scale,
        };
        drawImageAs(placing.interface(), picture, size, at, pen.colour, pen.scale * asked.scale, grown);
    }

    /// A line in `colour` from the pixel at `from` to the pixel at `to`, a pixel of the display's
    /// own wide (`drawLine`).
    pub fn line(pen: Pen, from: Point, to: Point, colour: [4]f32) void {
        drawLine(pen.device, from, to, colour, pen.scale);
    }

    /// Where an element stands: `across` and `down` the screen, and `offset` of the display's own
    /// pixels on (`place`).
    pub fn placed(pen: Pen, offset: [2]i32, across: f32, down: f32) [2]i32 {
        return place(pen.screen, offset, across, down, pen.scale);
    }

    /// `point` moved by `offset` of the display's own pixels (`scaled`).
    pub fn moved(pen: Pen, point: [2]i32, offset: [2]i32) [2]i32 {
        return scaled(point, offset, pen.scale);
    }

    /// `n` of the display's own pixels in the screen's (`pixels`).
    pub fn span(pen: Pen, n: i32) i32 {
        return pixels(n, pen.scale);
    }

    /// The middle of the screen.
    pub fn middle(pen: Pen) [2]i32 {
        return .{ @as(i32, @intCast(pen.screen[0])) >> 1, @as(i32, @intCast(pen.screen[1])) >> 1 };
    }

    /// `n` of the display's own pixels up from the foot of the screen.
    pub fn fromFoot(pen: Pen, n: i32) i32 {
        return @as(i32, @intCast(pen.screen[1])) - pen.span(n);
    }
};

/// The tint the display draws in: none, white, its shapes and its fonts in their own colours.
const untinted: [4]f32 = @splat(1);

pub const testing = struct {
    /// A pen that draws `art`'s shapes into `into` at the display's own size, on a screen of 640 by
    /// 480, with no strings and no font of its own.
    pub fn pen(art: *Art, gpa: Allocator, into: device.Device) Pen {
        return .{ .art = art, .font = undefined, .strings = &no_strings, .gpa = gpa, .device = into, .screen = .{ 640, 480 }, .colour = untinted, .scale = 1 };
    }

    const no_strings: language.Language = .{ .strings = &.{} };
};

/// What `hud_draw` reads of the game for a frame.
pub const Frame = struct {
    gpa: Allocator,
    /// What the display draws into: Surrender's device.
    device: device.Device,
    screen: [2]u32,
    /// How large the display is drawn.
    ui_scale: UiScale,
    /// The scene as it is drawn this frame; null before the first.
    sight: ?Sight,
    all: *create.Objects,
    player: *const input.Player,
    clock: *const Clock,
    /// Last frame's view (`camera_view_last`), and the cockpit's mode.
    last_view: camera.View,
    mode: camera.CockpitMode,
    strings: *const language.Language,
    /// The camera's shake, which shakes the power ball too, and the game's random numbers
    /// (`Random`), which the ball draws from.
    hit_shake: f32,
    random: *Random,
    /// What the mission has ready for JUMP DRIVE.
    ready: *const Readiness,
    edge_line: EdgeLine,
    multiplayer: bool = false,
    standings: ?standings.InFlight = null,
    chat_line: ?[]const u8 = null,
    relay_carrier: ?players.ControlRef = null,
    tag_bomb: ?tag_bomb.Hud = null,
    shadow: ?players.ParticipantRef = null,
    vampire_roles: ?vampires.Roles = null,
    beacon_snapshot: ?*const six_beacons.HudSnapshot = null,
    /// The sound the enemy lock's warning plays through (`Drawing.warnOfLock`); none where nothing
    /// is heard.
    sound: ?*hog_snd.Sound = null,
    /// The radio, whose window shows the speaker's face; none where nothing is heard.
    radio: ?*const radio_module.Radio = null,
    /// The speaker's face film as drawing decodes it, which follows the radio's film
    /// (`hudmovie.Picture.follow`); none where nothing draws it.
    film: ?*hudmovie.Picture = null,
    /// The game's variables, whose countdown the clock shows where the mission counts down.
    variables: ?*const vm.Variables = null,
    /// Where the mods' displays put each instrument this frame, and which they stand in for.
    placements: std.EnumArray(Instrument, Placement) = .initFill(.{}),
    /// Where the mods' displays put each part of the instruments this frame (`parts`).
    parts: std.EnumArray(parts.Part, parts.Placement) = .initFill(.{}),
    /// The bindings and the keys' names, which `WaitForKey`'s prompt shows (`key_prompt`); none
    /// where nothing reads them.
    devices: ?*const input.Devices = null,
};

/// Where a mod's display puts one of the instruments, or whether it stands in for it.
///
/// **Improvement:** OpenReliant's, for the mods' displays.
pub const Placement = struct {
    /// How far the instrument moves, in the display's own pixels (`Pen.scale`).
    offset: [2]f32 = .{ 0, 0 },
    /// How many times its own size it is drawn: the pen's scale times this, so that it is drawn
    /// sharp at that size, growing from where it is anchored on the screen as the whole display
    /// grows with the window.
    scale: f32 = 1,
    /// Whether a mod's display stands in for it, so that it isn't drawn.
    hidden: bool = false,
    /// The panel it is drawn into instead of the screen (`device.Panel`), or null for the screen.
    /// In a panel it is laid out as on the original's 640 by 480 screen, `scale` times its own
    /// size whatever the window's, and `offset` counts the panel's pixels.
    panel: ?device.Panel = null,

    /// The whole pixels of the window, or of its panel, it moves by, for a display drawn at
    /// `scale`.
    pub fn shift(placement: Placement, scale: f32) [2]f32 {
        const by: f32 = if (placement.panel != null) 1 else scale;
        return .{ @round(placement.offset[0] * by), @round(placement.offset[1] * by) };
    }
};

/// One instrument's draws on their way to the frame's device: it notes the box they cover in the
/// window, and moves them as the instrument's placement says, by whole pixels so that they stay
/// sharp, or leaves them out for an instrument a mod's display stands in for. The instrument does
/// its work either way.
const Placing = struct {
    into: device.Device,
    /// What a draw too large for the stack is moved in.
    gpa: Allocator,
    /// The whole pixels its draws move by, and the scale it draws at, times the pen's.
    shift: [2]f32,
    scale: f32,
    hidden: bool,
    /// The panel its draws go into, or null for the screen (`Placement.panel`).
    panel: ?device.Panel,
    /// The box its draws cover this frame, moved; null until it draws.
    drawn: ?Clip = null,

    /// The placing of `placement`, drawing into `into`, for something drawn at `scale`.
    fn of(into: device.Device, gpa: Allocator, placement: Placement, scale: f32) Placing {
        return .{ .into = into, .gpa = gpa, .shift = placement.shift(scale), .scale = placement.scale, .hidden = placement.hidden, .panel = placement.panel };
    }

    fn interface(placing: *Placing) device.Device {
        return .{ .ptr = placing, .vtable = &vtable };
    }

    const vtable: device.Device.VTable = .{ .begin = begin, .end = end, .draw = drawPlaced, .overlay = overlay };

    fn from(ptr: *anyopaque) *Placing {
        return @ptrCast(@alignCast(ptr));
    }

    fn begin(ptr: *anyopaque) void {
        from(ptr).into.begin();
    }

    fn end(ptr: *anyopaque) void {
        from(ptr).into.end();
    }

    fn overlay(ptr: *anyopaque) void {
        from(ptr).into.overlay();
    }

    fn drawPlaced(ptr: *anyopaque, given: device.State, primitive: device.Primitive, vertices: []const device.Vertex, indices: ?[]const u16) void {
        const placing = from(ptr);
        const shifted = placing.shift[0] != 0 or placing.shift[1] != 0;
        for (vertices) |vertex| placing.cover(vertex.x + placing.shift[0], vertex.y + placing.shift[1]);
        if (placing.hidden) return;
        var state = given;
        if (placing.panel) |panel| state.panel = panel;
        if (!shifted) return placing.into.draw(state, primitive, vertices, indices);
        // The display draws a few vertices at a time, moved on the stack. A larger draw is moved
        // in memory of its own, and left out where there is none.
        var buffer: [stack_vertices]device.Vertex = undefined;
        const room = if (vertices.len <= buffer.len) buffer[0..vertices.len] else placing.gpa.alloc(device.Vertex, vertices.len) catch return;
        defer if (room.ptr != &buffer) placing.gpa.free(room);
        for (room, vertices) |*into, vertex| {
            into.* = vertex;
            into.x += placing.shift[0];
            into.y += placing.shift[1];
        }
        placing.into.draw(state, primitive, room, indices);
    }

    /// Takes the point `x`, `y` into the box drawn.
    fn cover(placing: *Placing, x: f32, y: f32) void {
        placing.drawn = .joined(placing.drawn, .{ .left = x, .top = y, .right = x, .bottom = y });
    }
};

/// The most vertices of one draw that `Placing` moves on the stack.
const stack_vertices = 256;

/// The frame's instruments, each drawing through its `Placing`, and their parts.
pub const Placings = struct {
    each: std.EnumArray(Instrument, Placing),
    parts: parts.Parts,

    /// The frame's placings, for a display drawn at `scale`.
    fn init(frame: Frame, scale: f32) Placings {
        var placings: Placings = .{ .each = undefined, .parts = .{ .placements = frame.parts } };
        for (std.enums.values(Instrument)) |instrument| {
            placings.each.set(instrument, .of(frame.device, frame.gpa, frame.placements.get(instrument), scale));
        }
        return placings;
    }

    /// `base` for `instrument`: drawing through its placing, at its placement's scale, with its
    /// parts placed as the frame's are. In a panel it draws on the original's screen, at its
    /// placement's scale alone.
    pub fn pen(placings: *Placings, base: Pen, instrument: Instrument) Pen {
        const placing = placings.each.getPtr(instrument);
        var other = base.sized(if (placing.panel != null) placing.scale else base.scale * placing.scale);
        if (placing.panel != null) other.screen = original_screen;
        other.device = placing.interface();
        other.parts = &placings.parts;
        return other;
    }

    /// Keeps in `drawing` where each instrument and each part drew this frame (`Drawing.bounds`,
    /// `Drawing.part_bounds`).
    fn keep(placings: *const Placings, drawing: *Drawing) void {
        for (std.enums.values(Instrument)) |instrument| {
            if (placings.each.get(instrument).drawn) |box| drawing.bounds.set(instrument, box);
        }
        for (std.enums.values(parts.Part)) |part| {
            if (placings.parts.drawn.get(part)) |box| drawing.part_bounds.set(part, box);
        }
    }
};

/// What the display draws, each of which a mod's display can stand in for, move or scale
/// (`Frame.placements`).
///
/// **Improvement:** OpenReliant's, for the mods' displays. An instrument placed or stood in for
/// still does its work each frame: only what it draws changes.
pub const Instrument = enum {
    /// The name scripts know these by.
    pub const script_name = "HudInstrument";

    /// The date the player's launch types out (`Caption`).
    caption,
    /// The prompt `WaitForKey` shows (`key_prompt`).
    key_prompt,
    jump_prompt,
    /// What `drawTarget` marks in the scene: the target's brackets and range, the lead cursor and
    /// its line, the arrows toward a target or a nav point off the screen, and the corners round
    /// the ship whose line the radio's window shows.
    target_markers,
    eject_marker,
    scanner,
    /// The status lights (`drawLights`).
    lights,
    /// The view's name, in the views but the one ahead.
    view_name,
    /// The line `DisplaySubTitle` shows in the director's view (`Subtitle`).
    subtitle,
    /// The message lines.
    messages,
    nav_marker,
    /// The readouts (`Readout`).
    fuel,
    kills,
    countermeasures,
    /// The player's ship status indicator: its shields and armour.
    ship_status,
    /// The targeting cluster: the throttle, the speed and the guns' charge (`drawCluster`).
    gauges,
    /// The radar, its contacts, and its backing in the scene.
    radar,
    reticle,
    clock,
    /// The windows (`windows.Window`).
    radio,
    gunnery,
    missiles,
    target_display,
    damage,
    power,
    big_target_display,
    objectives,
    /// The radio's menu, in its window and in window 14, which shows it too.
    comms,
    wing_status,
    /// The local pilot's counter in Six Beacons.
    beacon_counter,
    /// The editable line shown while a pilot types a chat message.
    chat_input,
    /// The held arena pickup and its timer.
    arena_power_up,
    /// The arena scoreboard.
    standings,
    /// The local comms relay badge in Dark Reign.
    dark_reign_relay,
    /// The local pilot's active bomb and timer in Tag Bomb.
    tag_bomb_timer,
    /// The role badge displayed to the Shadow.
    shadow_badge,
    /// The local vampire's role badge.
    vampire_badge,
    /// The team scores above the arena standings.
    team_standings,

    /// The instrument a window is; null for the frames alone, which show nothing.
    pub fn ofWindow(window: windows.Window) ?Instrument {
        return switch (window) {
            .radio => .radio,
            .gunnery => .gunnery,
            .missiles => .missiles,
            .target => .target_display,
            .damage => .damage,
            .power => .power,
            .big_target => .big_target_display,
            .objectives => .objectives,
            .comms => .comms,
            .wing_status => .wing_status,
            .other_comms => .comms,
            ._unknown_5, ._unknown_6, ._unknown_9, ._unknown_12 => null,
        };
    }
};

/// `hud_draw` (`0x004843B0`): draws the display for a drawn frame, in the game's order, timed by
/// the ticks the drawn frame spans (`main.Clock.drawnTicks`). First come the launch's caption and
/// `WaitForKey`'s prompt. In the view ahead from the cockpit, the jump prompt, the target, the
/// eject marker, the scanner and the status lights follow. Other views show their name, and the
/// director's view its subtitle. Then come the message lines, and in the view ahead the
/// instruments: the readouts, the ship status indicator, the targeting cluster, the radar, the
/// reticle and the clock. The windows come last, as the game frame left them
/// (`windows.Windows.draw`). `drawing` holds what drawing keeps from one frame to the next, and
/// what the player aims at as the display is drawn, which the game takes as input (`Drawing.aim`):
/// the object under the reticle (`underReticle`) and whether blind fire aims (`drawReticle`).
/// Before any of it, the speaker's face film is decoded as far as the radio's timer has come
/// (`hudmovie.Picture.follow`).
///
/// The game also does its own work in `hud_draw`, which OpenReliant does in the game frame: the
/// message lines going, following the player's target, the missile lock's tone, bringing up the
/// jump prompt, the devices' charges, moving the windows on and playing their sounds
/// (`State.gameFrame`), the radar's zoom (`State.zoomRadar`), and the radio's wait for its window
/// and its closes (`radio.Radio.step`). Drawing takes up what the game has started for it as each
/// drawn frame begins (`Drawing.takeUp`).
pub fn draw(state: *const State, drawing: *Drawing, resources: *Resources, frame: Frame) Error!void {
    if (frame.film) |film| if (frame.radio) |on_air| film.follow(&on_air.movie);
    const slot = &frame.all.slots[frame.all.player];
    const live = &slot.object;
    const frame_duration = frame.clock.drawn_duration;
    const ahead = instrumented(frame.last_view);
    // What every element draws with, in the display's colour, and shaken as `hud_blit` shakes it.
    const pen: Pen = .{
        .art = &resources.art,
        .font = &resources.font,
        .strings = frame.strings,
        .gpa = frame.gpa,
        .device = frame.device,
        .screen = frame.screen,
        .colour = untinted,
        .scale = frame.ui_scale.of(frame.screen),
        .shake = drawing.interference.shake(frame.hit_shake, frame.random),
    };
    // Each instrument draws through its own placing, which the mods' displays may move or stand
    // in for, and which notes where it drew.
    var placing: Placings = .init(frame, pen.scale);
    defer placing.keep(drawing);
    drawing.flashes = .{};
    const arena_icons = if (frame.beacon_snapshot != null or frame.relay_carrier != null or frame.tag_bomb != null or frame.shadow != null or frame.vampire_roles != null)
        resources.arenaIcons(frame.gpa)
    else
        null;
    const beacons: ?six_beacons.Hud = if (frame.beacon_snapshot) |snapshot|
        .{ .snapshot = snapshot, .icons = arena_icons }
    else
        null;
    if (beacons) |view| try view.drawLocal(placing.pen(pen, .beacon_counter), frame.all);
    if (frame.relay_carrier) |carrier| {
        if (carrier.participant.slot == frame.all.player) {
            const relay = placing.pen(pen, .dark_reign_relay);
            if (arena_icons) |art|
                try relay.drawing(.{ .art = art, .gpa = frame.gpa }).shape(0x0C, relay.placed(.{ -25, 0 }, 0.5, 0));
        }
    }
    const bomb_carrier = if (frame.tag_bomb) |bomb| bomb.carrier else null;
    if (frame.tag_bomb) |bomb| {
        if (bomb_carrier) |carrier| {
            if (carrier.slot == frame.all.player)
                try bomb.drawLocal(placing.pen(pen, .tag_bomb_timer), arena_icons);
        }
    }
    if (frame.shadow) |owner| {
        if (owner.slot == frame.all.player) {
            if (arena_icons) |art| try hunt_the_shadow.drawBadge(placing.pen(pen, .shadow_badge), art);
        }
    }
    if (frame.vampire_roles) |roles| {
        if (frame.all.player < vampires.Roles.bit_length and roles.isSet(frame.all.player)) {
            if (arena_icons) |art| try vampires.drawBadge(placing.pen(pen, .vampire_badge), art);
        }
    }
    const badge: ?TargetScene.PilotBadge = if (frame.relay_carrier) |carrier|
        .{ .pilots = .{ .carrier = carrier.participant }, .icons = arena_icons, .shape = 0x11, .part = .target_markers_relay }
    else if (bomb_carrier) |carrier|
        .{ .pilots = .{ .carrier = carrier }, .icons = arena_icons, .shape = 0x0F, .part = .target_markers_bomb }
    else if (frame.vampire_roles) |roles|
        .{ .pilots = .{ .vampires = roles }, .icons = arena_icons, .shape = vampires.target_badge_shape, .part = .target_markers_vampire }
    else
        null;
    try state.caption.draw(&drawing.caption, placing.pen(pen, .caption), frame.all.mission_number, frame.clock.game_ticks);
    try state.key_prompt.draw(placing.pen(pen, .key_prompt), frame.devices);
    // Where the lead cursor stands, which the reticle closes on, and whether the enemy lock's
    // light shows.
    var lead: Cursor = .none;
    var lock_lit = false;
    const speaker = if (frame.radio) |on_air| on_air.speakingShip(&state.windows, frame.all) else null;
    if (ahead) {
        try drawing.drawJumpPrompt(state, frame.ready, placing.pen(pen, .jump_prompt), frame_duration);
        if (frame.sight) |sight| {
            const scene: TargetScene = .{
                .sight = sight,
                .all = frame.all,
                .mode = frame.mode,
                .speaker = speaker,
                .beacons = beacons,
                .pilot_badge = badge,
                .team_icons = arena_icons,
            };
            lead = try drawTarget(drawing, state, placing.pen(pen, .target_markers), &resources.target_fonts, scene, frame.edge_line);
        }
        try drawing.drawEjectMarker(state, placing.pen(pen, .eject_marker), frame_duration);
        try drawing.drawScanner(frame.player.scanner.object != null, frame.clock.game_ticks, placing.pen(pen, .scanner));
        const participant = &frame.all.player_states[frame.all.player];
        const lit = drawing.lit(state, live, participant, frame.multiplayer, frame_duration);
        try drawing.drawLights(&participant.charges, placing.pen(pen, .lights), lit, frame_duration);
        lock_lit = lit.enemy_lock;
    }
    if (frame.sound) |sound| drawing.warnOfLock(sound, lock_lit, live.missile_homing != 0);
    try drawViewName(placing.pen(pen, .view_name), frame.last_view);
    // What is said on the radio, where a mod gives its text, and who says it.
    const said = if (frame.radio) |heard| heard.subtitle(frame.clock.frame_start) else null;
    try state.subtitle.draw(placing.pen(pen, .subtitle), frame.last_view, said, ahead);
    try state.messages.draw(placing.pen(pen, .messages), &resources.target_fonts.new);
    if (ahead) try state.drawInstruments(drawing, pen, &placing, frame, lead, speaker);
    if (frame.multiplayer) {
        try drawArenaPowerUp(placing.pen(pen, .arena_power_up), resources, live, frame.clock.frame_start);
        if (frame.chat_line) |line| try drawChatInput(placing.pen(pen, .chat_input), line);
    }
    const contents: windows.Contents = .{
        .radio = if (frame.radio) |on_air| .{
            .radio = on_air,
            .picture = if (frame.film) |film| &film.picture else null,
            .hit_shake = frame.hit_shake,
            .random = frame.random,
        } else null,
        .gunnery = .{ .slot = slot, .wire_frame = state.wire_frame },
        .damage = .{ .object = live },
        .missiles = .{ .ring = &frame.all.player_states[frame.all.player].weapons.ring },
        .power = .{ .ball = resources.ball, .object = live, .hit_shake = frame.hit_shake, .random = frame.random },
        .target_display = .{
            .state = state,
            .drawing = drawing,
            .all = frame.all,
            .beacons = frame.beacon_snapshot,
            .relay = frame.relay_carrier,
            .tag_bomb = frame.tag_bomb,
            .vampire_roles = frame.vampire_roles,
            .multiplayer = frame.multiplayer,
        },
        .objectives = .{ .objectives = &state.objectives },
        .comms = .{ .menu = &frame.player.menu, .font = &resources.target_fonts.new },
        .wing_status = .{ .all = frame.all },
    };
    try state.windows.draw(pen, &placing, frame.last_view, contents, frame.all.kamovPart());
    if (frame.standings) |open| {
        const art = try resources.standingsArt(pen.gpa);
        const labels = if (resources.standings_font) |*font| font else pen.font;
        const teams: standings.TeamBoard = .collect(frame.all);
        try teams.draw(placing.pen(pen, .team_standings), art, labels, false);
        try standings.draw(placing.pen(pen, .standings), frame.all, art, labels, open, teams);
    }
    drawing.aim.under_reticle = if (frame.sight) |sight| underReticle(frame.all, .{ .sight = sight, .scale = pen.scale }) else null;
}

/// `hud_draw` (0x00486789) draws the chat line centred 106 pixels above the lower
/// HUD anchor, with an underscore at the end.
fn drawChatInput(pen: Pen, line: []const u8) !void {
    const at = pen.placed(.{ 0, -106 }, 0.5, 1);
    const end = try pen.partText(.chat_input_text, at, line, .centre);
    _ = try pen.partText(.chat_input_caret, .{ end, at[1] }, "_", .left);
}

pub const standings = @import("hud/standings.zig");

/// hud_draw (0x00486286) places the held pickup icon above the reticle. It flashes for
/// the first second. Timed effects with flag 4 count down on a small bar beside the icon.
fn drawArenaPowerUp(pen: Pen, resources: *Resources, ship: *const gameobj.GameObject, now: i32) Error!void {
    const rule = @import("deathmatch/powerups.zig").rule(ship.power_up) orelse return;
    if (ship.power_up_until != -1 and now >= ship.power_up_until) return;
    if (now -| ship.power_up_since <= 100 and @mod(now +| ship.power_up_since, 50) >= 25) return;
    const icons = resources.arenaIcons(pen.gpa) orelse return;
    const at = pen.placed(.{ -22, -95 }, 0.5, 0.5);
    try pen.drawing(.{ .art = icons, .gpa = pen.gpa }).shape(rule.icon, at);
    if (rule.timer_offset) |offset| {
        const remaining: f32 = @floatFromInt(ship.power_up_until -| now);
        const share = std.math.clamp(remaining / @as(f32, @floatFromInt(rule.ticks.?)), 0, 1);
        const start = pen.moved(at, .{ 6, offset + 37 });
        const end = pen.moved(start, .{ @intFromFloat(31 * share), 0 });
        pen.line(pointOf(start), pointOf(end), pen.art.paletteColour(3));
    }
}

/// The first gun of the group the ship has chosen (`GunMode.group`), which blind fire and the
/// charge arc look at, or null for none.
fn groupLead(slot: *const create.Slot) ?guns.GunType {
    return slot.groupLead(slot.object.gun_mode.group);
}

/// What blind fire does for the ship of `slot` this frame: nothing where it is not carried or not
/// on, or where every group of guns fires on a ship of more than one; and no aiming where the
/// chosen group is led by a Nova Cannon.
pub fn blindFire(state: *const State, slot: *const create.Slot) BlindFire {
    if (!state.blind_fire_fitted or !state.blind_fire) return .off;
    const groups = if (slot.combat) |combat| combat.gun_groups else 0;
    if (slot.object.gun_mode.all and groups != 1) return .off;
    return if (guns.GunType.leadCharges(groupLead(slot))) .excluded else .on;
}

/// Whether the charge arc shows the Nova Cannon's charge: on a Phoenix firing one group, which the
/// cannon leads.
pub fn novaShown(slot: *const create.Slot) bool {
    const object = &slot.object;
    if (!object.type.base().carriesNova()) return false;
    return !object.gun_mode.all and guns.GunType.leadCharges(groupLead(slot));
}

test "the mods' displays move, scale and stand in for instruments" {
    const gpa = std.testing.allocator;
    var recorder: device.testing.Recorder = .{ .gpa = gpa };
    defer recorder.deinit();
    var frame: Frame = undefined;
    frame.device = recorder.interface();
    frame.gpa = gpa;
    frame.placements = .initFill(.{});
    frame.placements.set(.radar, .{ .hidden = true });
    frame.placements.set(.clock, .{ .offset = .{ 10, -5 }, .scale = 1.5 });
    var placing: Placings = .init(frame, 2);
    var pen: Pen = undefined;
    pen.scale = 2;
    // One stood in for draws nothing, but notes where it would have drawn.
    drawLine(placing.pen(pen, .radar).device, .{ 0, 0 }, .{ 10, 10 }, .{ 1, 1, 1, 1 }, 1);
    try std.testing.expectEqual(0, recorder.draws.items.len);
    // One moved draws at its scale, by whole pixels of the window, and notes where.
    const clock = placing.pen(pen, .clock);
    try std.testing.expectEqual(3, clock.scale);
    drawFilled(clock.device, .{ .left = 1, .top = 2, .right = 3, .bottom = 4 }, .{ 1, 1, 1, 1 });
    try std.testing.expectEqual(1, recorder.draws.items.len);
    try std.testing.expectEqual(21, recorder.last()[0].x);
    try std.testing.expectEqual(-8, recorder.last()[0].y);
    var drawing: Drawing = .{};
    placing.keep(&drawing);
    try std.testing.expectEqual(Clip{ .left = 21, .top = -8, .right = 23, .bottom = -6 }, drawing.bounds.get(.clock).?);
    try std.testing.expect(drawing.bounds.get(.radar) != null);
    try std.testing.expectEqual(null, drawing.bounds.get(.reticle));
    // One in a panel draws into it, at its own scale on the original's screen, moved by whole
    // pixels of the panel whatever the window's scale.
    frame.placements.set(.radio, .{ .offset = .{ -29, -35 }, .scale = 3, .panel = 2 });
    var panelled: Placings = .init(frame, 2);
    const in_panel = panelled.pen(pen, .radio);
    try std.testing.expectEqual(3, in_panel.scale);
    try std.testing.expectEqual(original_screen, in_panel.screen);
    drawFilled(in_panel.device, .{ .left = 29, .top = 35, .right = 31, .bottom = 37 }, .{ 1, 1, 1, 1 });
    try std.testing.expectEqual(2, recorder.draws.items.len);
    try std.testing.expectEqual(@as(?device.Panel, 2), recorder.draws.items[1].state.panel);
    try std.testing.expectEqual(0, recorder.last()[0].x);
    try std.testing.expectEqual(0, recorder.last()[0].y);
    // The rest still draw on the screen.
    try std.testing.expectEqual(@as(?device.Panel, null), recorder.draws.items[0].state.panel);
    // Each window that shows something is an instrument; the readouts are too.
    try std.testing.expectEqual(.target_display, Instrument.ofWindow(.target).?);
    try std.testing.expectEqual(null, Instrument.ofWindow(._unknown_5));
    try std.testing.expectEqual(.kills, Readout.skull.instrument());
}

test "blind fire, and the charge arc for the Nova Cannon" {
    const barrel = guns.testing.barrel;
    var fitted = [_]guns.Fitted{ barrel(.of(.pulse_cannon)), barrel(.of(.nova_cannon)) };
    const table: [guns.max_groups]guns.Group = table: {
        var groups = guns.no_groups;
        groups[0] = .{ .first = 0 };
        groups[1] = .{ .first = 1 };
        break :table groups;
    };
    const combat = std.mem.zeroInit(create.ShipCombat, .{ .gun_groups = 2 });
    var slot: create.Slot = .{ .object = std.mem.zeroes(gameobj.GameObject), .combat = &combat, .guns = &fitted, .gun_groups = &table };
    var state: State = .{};

    // Blind fire aims where the ship carries it and has it on.
    try std.testing.expectEqual(BlindFire.off, blindFire(&state, &slot));
    state.blind_fire_fitted = true;
    try std.testing.expectEqual(BlindFire.on, blindFire(&state, &slot));
    state.blind_fire = false;
    try std.testing.expectEqual(BlindFire.off, blindFire(&state, &slot));
    state.blind_fire = true;
    // Not with every group of two firing, and not for a group the Nova Cannon leads.
    slot.object.gun_mode.all = true;
    try std.testing.expectEqual(BlindFire.off, blindFire(&state, &slot));
    slot.object.gun_mode.all = false;
    slot.object.gun_mode.group = 1;
    try std.testing.expectEqual(BlindFire.excluded, blindFire(&state, &slot));

    // The charge arc shows the cannon's charge on a Phoenix firing the cannon's group alone.
    try std.testing.expect(!novaShown(&slot));
    slot.object.type = .of(.phoenix);
    try std.testing.expect(novaShown(&slot));
    slot.object.gun_mode.all = true;
    try std.testing.expect(!novaShown(&slot));
    slot.object.gun_mode.all = false;
    slot.object.gun_mode.group = 0;
    try std.testing.expect(!novaShown(&slot));
}

/// The readouts `hud_draw` puts in a row across the top of the screen, each a shape with a number
/// centred under it. All three stand half of the way across, at the offsets it hands `hud_place`.
pub const Readout = enum {
    /// The seconds of afterburner fuel left, `afterburner_fuel` being in ticks, under a ship with
    /// its engines burning.
    fuel,
    /// The displayed pilot's kills (`skull_count`, 0x00562DF4), under a skull and crossbones.
    skull,
    /// The countermeasures left, the object's `countermeasures`, under a coil. `ShowHudIcon` can
    /// flash it (`Drawing.shows`).
    coil,

    /// Where a readout stands and what it draws there.
    pub const Spec = struct {
        /// The offset `hud_draw` hands `hud_place`, and the fraction of the screen.
        offset: [2]i32,
        across: f32,
        down: f32,
        /// The shape of the display's set drawn at that point.
        shape: u16,
        /// Where the shape hangs from it, which two of the three shift along.
        shape_offset: [2]i32 = .{ 0, 0 },
        /// Where the number is centred from the point: `0x1E` below it, and across by as much
        /// as its shape is shifted, near enough to stand under it.
        text_offset: [2]i32,
    };

    /// The instrument it is.
    pub fn instrument(readout: Readout) Instrument {
        return switch (readout) {
            .fuel => .fuel,
            .skull => .kills,
            .coil => .countermeasures,
        };
    }

    /// The part its figure is.
    pub fn figure(readout: Readout) parts.Part {
        return switch (readout) {
            .fuel => .fuel_figure,
            .skull => .kills_figure,
            .coil => .countermeasures_figure,
        };
    }

    pub fn spec(readout: Readout) Spec {
        return switch (readout) {
            .fuel => .{ .offset = .{ 0x39, 0 }, .across = 0.5, .down = 0, .shape = 0xCD, .text_offset = .{ 0x10, 0x1E } },
            .skull => .{ .offset = .{ 0x5F, 0 }, .across = 0.5, .down = 0, .shape = 0xD0, .shape_offset = .{ -4, 0 }, .text_offset = .{ 0x0B, 0x1E } },
            .coil => .{ .offset = .{ 0x98, 0 }, .across = 0.5, .down = 0, .shape = 0xCF, .shape_offset = .{ -0x1A, 0 }, .text_offset = .{ -9, 0x1E } },
        };
    }

    /// The number shown in the displayed pilot's cockpit.
    pub fn value(readout: Readout, all: *const create.Objects, player: *const input.Player) i32 {
        const slot = &all.slots[all.player];
        return switch (readout) {
            .fuel => @divTrunc(slot.object.afterburner_fuel, main.ticks_per_second),
            .skull => switch (all.player_states[all.player].membership) {
                .local_rules => player.kills.count,
                .joined => |joined| joined.kills.count,
                .vacant => 0,
            },
            .coil => slot.object.countermeasures,
        };
    }

    /// Draws the readout, showing `shown`: its shape shaken, its number still.
    pub fn draw(readout: Readout, pen: Pen, shown: i32) Error!void {
        const at = readout.spec();
        const point = pen.placed(at.offset, at.across, at.down);
        try pen.shaky(at.shape, pen.moved(point, at.shape_offset));

        var buffer: [16]u8 = undefined;
        const text = std.mem.print(&buffer, "{d}", .{shown}) catch return;
        _ = try pen.partText(readout.figure(), pen.moved(point, at.text_offset), text, .centre);
    }
};

test Readout {
    // The three stand in a row across the top, half of the way across and rising to the right.
    var last: i32 = 0;
    for ([_]Readout{ .fuel, .skull, .coil }) |readout| {
        const at = readout.spec();
        try std.testing.expectEqual(0.5, at.across);
        try std.testing.expectEqual(0, at.down);
        try std.testing.expect(at.offset[0] > last);
        last = at.offset[0];
        const point = place(.{ 640, 480 }, at.offset, at.across, at.down, 1);
        try std.testing.expectEqual([2]i32{ 320 + at.offset[0], 16 }, point);
    }
    // An offset the display measures in its own pixels grows with it.
    try std.testing.expectEqual([2]i32{ 100 - 8, 20 }, scaled(.{ 100, 20 }, .{ -4, 0 }, 2));
    try std.testing.expectEqual([2]i32{ 100 + 0x10, 20 + 0x1E }, scaled(.{ 100, 20 }, Readout.fuel.spec().text_offset, 1));
    // Each number stands under its own shape: the coil's shape and number both lie left of the
    // point, its number 9 left.
    try std.testing.expectEqual(-9, Readout.coil.spec().text_offset[0]);
    try std.testing.expectEqual(0x0B, Readout.skull.spec().text_offset[0]);
}

/// Whether the display's instruments are drawn: `hud_draw` leaves out the jump prompt, the radar,
/// the eject marker, the scanner, the status lights and everything from the readouts to the clock
/// unless last frame's view was 0, the one ahead from the cockpit, in whichever cockpit mode, the
/// chase view among them. The rest of the views get the view's name in their place.
pub fn instrumented(last_view: camera.View) bool {
    return last_view == .cockpit;
}

/// How far down `hud_draw` draws the view's name, centred half of the way across the screen. It
/// measures both from the screen's edge rather than placing the text with `hud_place`.
pub const view_name_down: i32 = 10;

/// Whether `hud_draw` names `last_view` at the top of the screen: every view but the one ahead
/// from the cockpit, and but the fly-by and the two views after it (`0x24` to `0x26`), the
/// Yamato's landing's second and the Reliant's landing's from aside.
pub fn namesView(last_view: camera.View) bool {
    return switch (last_view) {
        .cockpit, .flyby, .landing_ship, .landing_aside => false,
        else => true,
    };
}

/// The language string of `last_view`'s name, where `hud_draw` names it (`namesView`); null for
/// the rest, and for a view past the table.
pub fn viewName(last_view: camera.View) ?u16 {
    if (!namesView(last_view)) return null;
    return last_view.name();
}

/// Draws the name of `last_view` where `hud_draw` does, the view table's string for it out of the
/// pen's strings. A view past the table, or a string past the strings, draws nothing; the game
/// stops with a fatal error for either.
pub fn drawViewName(pen: Pen, last_view: camera.View) Allocator.Error!void {
    const text = pen.strings.string(viewName(last_view) orelse return) orelse return;
    _ = try pen.partText(.view_name_text, .{ pen.middle()[0], pen.span(view_name_down) }, text, .centre);
}

/// The line `DisplaySubTitle` shows (`hud_subtitle`, `0x0057BF34`): a language string, written
/// near the foot of the screen in the director's view, whichever view the script sets it in. A
/// mission's start clears it, as `hud_init` does (`0x00483AB6`).
pub const Subtitle = struct {
    /// The string shown; null for none.
    string: ?u32 = null,

    /// The string the game takes for none, which `hud_init` starts with: a blank one.
    pub const none = 0x90;
    /// How far up from the foot of the screen it stands, in the display's own pixels, centred
    /// across it (`0x00485412`).
    const up = 60;

    /// Shows `string`, as `DisplaySubTitle` does; `none` hides it.
    pub fn show(subtitle: *Subtitle, string: u32) void {
        subtitle.string = if (string == none) null else string;
    }

    /// Draws it where `hud_draw` does, after the view's name (`0x004853D1`), where last frame's
    /// view is the director's. A string past the strings draws nothing; the game stops with a fatal
    /// error for one.
    ///
    /// **Improvement:** where the script shows none, the line is what is said on the radio, which
    /// the mods' text files give (`said`, `radio.Radio.subtitle`), with the speaker's name before
    /// it, the one the radio's window shows, in every view. It is wrapped to `said_lines` lines of
    /// `said_width`. The last stands at the script's line's place, or above the instruments
    /// where the view draws them (`instruments`, `said_up`). The original shows no text for a
    /// radio line.
    pub fn draw(subtitle: Subtitle, pen: Pen, last_view: camera.View, said: ?radio_module.Radio.Said, instruments: bool) Allocator.Error!void {
        if (last_view == .director) if (subtitle.string) |string| {
            const text = pen.strings.string(string) orelse return;
            _ = try pen.partText(.subtitle_text, .{ pen.middle()[0], pen.fromFoot(up) }, text, .centre);
            return;
        };
        var buffer: [said_room]u8 = undefined;
        const heard = said orelse return;
        const text = saidLine(&buffer, heard.text, if (heard.name) |name| pen.strings.string(name) else null);
        var counted: WrappedText = .init(&pen.font.widths, text, said_width, said_lines);
        var count: i32 = 0;
        while (counted.next()) |_| count += 1;
        var lines: WrappedText = .init(&pen.font.widths, text, said_width, said_lines);
        const foot: i32 = if (instruments) said_up else up;
        var row: i32 = 1;
        while (lines.next()) |line| : (row += 1) {
            const above = (count - row) * (@as(i32, @intCast(pen.font.font.height())) + said_gap);
            _ = try pen.partText(.subtitle_text, .{ pen.middle()[0], pen.fromFoot(foot + above) }, line, .centre);
        }
    }

    /// How wide a line of what is said is at most, in the display's own pixels, of the 640 the
    /// display is across; how many lines it takes at most; and the pixels between two lines.
    const said_width = 440;
    /// How far up from the foot of the screen its last line stands in a view with the
    /// instruments, which fill the foot: between the sight and the clock.
    const said_up = 178;
    const said_lines = 2;
    const said_gap = 2;
    /// The room for a speaker's name and what they say.
    const said_room = wrapped_line_room;

    /// What the display writes for `said`: `speaker`, a colon and the text, or the text alone for
    /// a line with no name; as much of it as `buffer` holds.
    fn saidLine(buffer: []u8, said: []const u8, speaker: ?[]const u8) []const u8 {
        const name = std.mem.trim(u8, speaker orelse "", " ");
        if (name.len == 0) return said;
        var writer: std.Io.Writer = .fixed(buffer);
        writer.print("{s}: {s}", .{ name, said }) catch {};
        return writer.buffered();
    }
};

test "Subtitle.saidLine" {
    var buffer: [32]u8 = undefined;
    try std.testing.expectEqualStrings("Viper: Break right.", Subtitle.saidLine(&buffer, "Break right.", "Viper"));
    // A line that names no one, or with a blank for a name, is the text alone.
    try std.testing.expectEqualStrings("Break right.", Subtitle.saidLine(&buffer, "Break right.", null));
    try std.testing.expectEqualStrings("Break right.", Subtitle.saidLine(&buffer, "Break right.", " "));
    // What doesn't fit the room is cut.
    var small: [10]u8 = undefined;
    try std.testing.expectEqualStrings("Viper: Bre", Subtitle.saidLine(&small, "Break right.", "Viper"));
}

test Subtitle {
    var subtitle: Subtitle = .{};
    subtitle.show(0x3A0);
    try std.testing.expectEqual(0x3A0, subtitle.string);
    // The game's none hides it.
    subtitle.show(Subtitle.none);
    try std.testing.expectEqual(null, subtitle.string);
}

/// The display's message lines (`hud_messages`, `0x0057BC5C`, and `hud_message_count`,
/// `0x0057BF48`): up to four, oldest first, each shown until its time is up
/// (`hud_message_until`, `0x0056679C`). The multiplayer kill messages come through them, and a
/// message of `mission_frame`'s in a network session; nothing adds one in a single-player game.
///
/// **Fix:** the game copies a line whole into its hundred bytes, and so runs into the next line, or
/// past the last, with a longer one. OpenReliant keeps a line's first 99 bytes.
pub const Messages = MessageList(4);

/// The same bounded line storage is used for the lobby's chat history.
pub fn MessageList(comptime limit: u8) type {
    return struct {
        const List = @This();
        pub const capacity = limit;
        lines: [capacity][line_size]u8 = @splat(@splat(0)),
        lens: [capacity]u8 = @splat(0),
        count: u8 = 0,
        until: [capacity]i32 = @splat(0),

        /// The most lines there are, and the bytes each holds with its end.
        pub const line_size = 100;

        /// What each line is drawn after (`0x00502570`).
        const line_prefix = "- ";

        /// The ticks a line is shown for (`hud_message_add`).
        pub const shown_for = 1000;

        /// Where the lines stand, from the middle of the screen, and how far apart (`hud_draw`,
        /// `hud_messages_draw`).
        pub const offset: [2]i32 = .{ -0x6E, -0x8C };
        pub const spacing: i32 = 0xB;

        /// `hud_message_add` (`0x0048CEB0`): adds `text`, shown until `shown_for` ticks after
        /// `frame_start`, dropping the oldest first where there are `capacity` already.
        pub fn add(messages: *List, text: []const u8, frame_start: i32) void {
            if (messages.count == capacity) messages.drop();
            const kept = @min(text.len, line_size - 1);
            @memcpy(messages.lines[messages.count][0..kept], text[0..kept]);
            messages.lens[messages.count] = @intCast(kept);
            messages.until[messages.count] = frame_start +% shown_for;
            messages.count += 1;
        }

        /// `hud_message_drop` (`0x0048CF90`): drops the oldest, moving the others up.
        pub fn drop(messages: *List) void {
            if (messages.count == 0) return;
            @memmove(messages.lines[0 .. capacity - 1], messages.lines[1..]);
            @memmove(messages.lens[0 .. capacity - 1], messages.lens[1..]);
            @memmove(messages.until[0 .. capacity - 1], messages.until[1..]);
            messages.lens[capacity - 1] = 0;
            messages.count -= 1;
        }

        /// `hud_messages_expire` (`0x0048D010`), which `hud_draw` runs, and OpenReliant runs in the
        /// game frame (`State.gameFrame`): drops the oldest once its time is up, one a frame.
        pub fn expire(messages: *List, frame_start: i32) void {
            if (messages.count != 0 and messages.until[0] < frame_start) messages.drop();
        }

        /// The line at `at`, oldest first.
        pub fn line(messages: *const List, at: usize) []const u8 {
            return messages.lines[at][0..messages.lens[at]];
        }

        /// `hud_messages_draw` (`0x0048CF20`): each line as `- %s` (`0x00502570`) in `font`, from
        /// `offset` down, `spacing` apart, lined up on the left.
        pub fn draw(messages: *const List, pen: Pen, font: *Opened) Allocator.Error!void {
            var at = pen.placed(offset, 0.5, 0.5);
            for (0..messages.count) |index| {
                const shown = messages.line(index);
                var buffer: [line_prefix.len + line_size]u8 = undefined;
                @memcpy(buffer[0..line_prefix.len], line_prefix);
                @memcpy(buffer[line_prefix.len..][0..shown.len], shown);
                _ = try pen.partTextIn(.messages_text, font, at, buffer[0 .. line_prefix.len + shown.len], .left);
                at = pen.moved(at, .{ 0, spacing });
            }
        }
    };
}

test Messages {
    var messages: Messages = .{};
    messages.add("one", 0);
    messages.add("two", 10);
    try std.testing.expectEqual(2, messages.count);
    try std.testing.expectEqualStrings("one", messages.line(0));
    // A fifth drops the first.
    messages.add("three", 20);
    messages.add("four", 30);
    messages.add("five", 40);
    try std.testing.expectEqual(Messages.capacity, messages.count);
    try std.testing.expectEqualStrings("two", messages.line(0));
    try std.testing.expectEqualStrings("five", messages.line(3));
    try std.testing.expectEqual(10 + Messages.shown_for, messages.until[0]);
    // The oldest goes once its time is up, one a frame.
    messages.expire(10 + Messages.shown_for);
    try std.testing.expectEqual(4, messages.count);
    messages.expire(10 + Messages.shown_for + 1);
    try std.testing.expectEqual(3, messages.count);
    try std.testing.expectEqualStrings("three", messages.line(0));
    // A long line keeps its first 99 bytes.
    messages.add(&@as([150]u8, @splat('x')), 50);
    try std.testing.expectEqual(Messages.line_size - 1, messages.line(3).len);
}

/// The launch's caption (`hud_draw`, `0x00484601`): while it is on, the date of the mission being
/// flown, typed out at the foot of the screen a letter more each time `letter_ticks` of the game's
/// ticks have passed, with a cursor after it until the whole date shows. The Reliant's launch puts
/// it on as the player's ship drops out (`launch.reliant`, `State.startCaption`), and off as the
/// launch ends. It shows in every view. Drawing keeps how far it has typed (`Typing`).
pub const Caption = struct {
    /// `launch_caption_on` (`0x00569934`).
    on: bool = false,
    /// The game's tick it was put on at, from which it types.
    started_at: u32 = 0,

    /// How often a letter more shows, in the game's ticks (`0x00484665`).
    const letter_ticks = 8;
    /// Where the date stands, in the display's own pixels: from the screen's left, and up from its
    /// foot (`0x004846CE`, `0x004846C9`).
    const left = 50;
    const up = 30;
    /// The cursor after the typed letters (`0x004E86E0`).
    const cursor = "_";

    pub fn stop(caption: *Caption) void {
        caption.on = false;
    }

    /// How far drawing has typed the caption, from the tick the game put it on at
    /// (`Drawing.takeUp`).
    pub const Typing = struct {
        /// `launch_caption_due` (`0x0057BF44`): the game's tick past which the next letter shows.
        due: u32 = 0,
        /// `launch_caption_shown` (`0x005799E0`): how many of the date's letters show, one past
        /// them all once it is whole.
        shown: usize = 0,

        /// Types on through `text` at `game_ticks`: what shows of it, and whether the cursor does.
        pub fn typed(typing: *Typing, text: []const u8, game_ticks: u32) struct { []const u8, bool } {
            if (game_ticks > typing.due) {
                typing.due = game_ticks + letter_ticks;
                if (typing.shown < text.len + 1) typing.shown += 1;
            }
            return typing.showing(text);
        }

        /// What shows of `text` as far as it has typed: the letters typed so far, and whether the
        /// cursor follows them.
        pub fn showing(typing: Typing, text: []const u8) struct { []const u8, bool } {
            return .{ text[0..@min(typing.shown, text.len)], typing.shown < text.len + 1 };
        }
    };

    /// Draws the caption where `hud_draw` does, where it is on: the date of mission `mission` out of
    /// the pen's strings, typed on at `game_ticks` (`typing`).
    pub fn draw(caption: Caption, typing: *Typing, pen: Pen, mission: u16, game_ticks: u32) Allocator.Error!void {
        if (!caption.on) return;
        const text = pen.strings.string(date(mission) orelse return) orelse return;
        const shows, const with_cursor = typing.typed(text, game_ticks);
        const at: [2]i32 = .{ pen.span(left), pen.fromFoot(up) };
        const end = try pen.partText(.caption_text, at, shows, .left);
        if (with_cursor) _ = try pen.partText(.caption_cursor, .{ end, at[1] }, cursor, .left);
    }

    /// The language string of mission `mission`'s date (`mission_dates`, `0x005023D6`): the table
    /// holds the dates of missions 1 to 28, one after another from `first_date`, and nothing for
    /// mission 0 or those after.
    pub fn date(mission: u16) ?u16 {
        if (mission == 0 or mission >= dated_missions) return null;
        return first_date + mission - 1;
    }

    const first_date = 978;
    const dated_missions = 29;
};

/// The objectives of the mission being flown (`mission_objectives`, `0x00504120`): ten a mission,
/// each named by a language string from the executable's table (`objectives.rows`) and in a
/// state its script sets (`SetObjective`), which the objectives window shows
/// (`objectives_window`).
pub const Objectives = struct {
    /// The mission's row of the table, null for a mission the table has none for.
    row: ?usize = null,
    /// OpenReliant's: the names a game mode gives the mission's objectives, in the game's code
    /// page, which stand in for the table's row (`scripting.game_modes`); null where it gives none.
    own: ?*const Names = null,
    states: [per_mission]Status = @splat(.hidden),
    /// `objectives_shown` (`0x0056997E`): the objective the window shows.
    shown: Index = 0,
    /// Whether paging through the objectives found every one hidden (`0x0051CF74`), which the
    /// window then says; `mission_start` clears it (`0x004936DC`).
    none_shown: bool = false,

    pub const per_mission = 10;

    /// An objective's place among the mission's.
    pub const Index = std.math.IntFittingRange(0, per_mission - 1);

    /// The names a game mode gives a mission's objectives, null for one it names nothing for.
    pub const Names = [per_mission]?[]const u8;

    /// What names an objective: a language string of the table's, or a game mode's own text.
    pub const Name = language.Words;

    /// How the window shows an objective. **Unknown:** what else sets an objective hidden than a
    /// mission's script.
    pub const Status = enum(i16) {
        /// The name scripts know these values by.
        pub const script_name = "ObjectiveState";

        /// Not shown: paging through the window passes it over.
        hidden = 0,
        /// Shown as an objective.
        listed = 1,
        /// Shown as the current objective.
        current = 2,
        _,
    };

    /// The table's rows past the missions' own: mission 25's second part. The table is the
    /// original's, so the row is mission 25's whichever missions have second parts.
    const second_part_row = 35;
    const second_part_mission = 25;

    /// The table's row for mission `mission`, or its second part's: missions 1 to 35 in turn, then
    /// mission 25's second part (`hud_window_draw`, `0x00486CDE`). Null for the rest.
    pub fn rowOf(mission: u16, second_part: bool) ?usize {
        if (mission == second_part_mission and second_part) return second_part_row;
        if (mission == 0 or mission > second_part_row) return null;
        return mission - 1;
    }

    /// `objectives_reset` (`0x00499180`), as `hud_init` readies the display for mission `mission`,
    /// and its second part where `second_part`: the first objective is the current one, and
    /// each other that has a name is listed; the window shows the first (`0x00483AC0`). Where a
    /// game mode gives the mission's objectives names of its own, `own`, they stand in for the
    /// table's row.
    pub fn reset(objectives: *Objectives, mission: u16, second_part: bool, own: ?*const Names) void {
        objectives.* = .{ .row = rowOf(mission, second_part), .own = own };
        if (!objectives.named()) return;
        for (&objectives.states, 0..) |*state, n| {
            state.* = if (n == 0) .current else if (objectives.name(@intCast(n)) != null) .listed else .hidden;
        }
    }

    /// Whether anything names the mission's objectives: its row of the table, or a game mode.
    fn named(objectives: *const Objectives) bool {
        return objectives.row != null or objectives.own != null;
    }

    /// The first of the objectives in the current state, which PRIMARY TARGET opens the window on
    /// (`frame_controls`, `0x00414E57`); null for none.
    pub fn current(objectives: *const Objectives) ?Index {
        for (objectives.states, 0..) |state, n| {
            if (state == .current) return @intCast(n);
        }
        return null;
    }

    /// What names objective `objective`: the game mode's own name where it gives the mission
    /// names, or else the table's language string; null for one nothing names, or a mission the
    /// table has no row for.
    pub fn name(objectives: *const Objectives, objective: Index) ?Name {
        if (objectives.own) |own| return if (own[objective]) |text| .{ .text = text } else null;
        const row = objectives.row orelse return null;
        return if (objectives_table.rows[row][objective]) |string| .{ .string = string } else null;
    }

    /// OBJECTIVES WINDOW on the open window (`frame_controls`, `0x00414AD7`): the window shows the
    /// next objective that is not hidden, going round to the first after the tenth, and says
    /// there are none where every one is hidden (`none_shown`). From the tenth, though, it goes
    /// back to the first whatever its state, and leaves what it says as it was.
    ///
    /// **Fix:** the game reads the states of a mission the table has no row for from beside the
    /// table; OpenReliant finds them hidden.
    pub fn page(objectives: *Objectives) void {
        if (objectives.shown == per_mission - 1) {
            objectives.shown = 0;
            return;
        }
        var next = objectives.shown + 1;
        // Each of the ten in turn from the next; with all hidden it comes round to the next again.
        for (0..per_mission) |_| {
            if (objectives.states[next] != .hidden) break;
            next = if (next == per_mission - 1) 0 else next + 1;
        }
        objectives.shown = next;
        objectives.none_shown = objectives.states[next] == .hidden;
    }

    /// `cmd_SetObjective` (`0x00459870`): objective `objective` of the mission takes state
    /// `state`, and one made current is the one the window shows. An objective past the ten, or a
    /// mission the table has no row for, changes nothing. Returns whether it changed.
    ///
    /// **Fix:** the game writes an objective past the ten into the next mission's, and mission 0's
    /// before the table.
    pub fn set(objectives: *Objectives, objective: u32, state: Status) bool {
        if (!objectives.named() or objective >= per_mission) return false;
        objectives.states[objective] = state;
        if (state == .current) objectives.shown = @intCast(objective);
        return true;
    }
};

/// The table of the objectives' names.
pub const objectives_table = @import("hud/objectives.zig");

/// Where `hud_draw` centres the mission's clock: half of the way across, at the foot of the screen
/// and `130` up.
pub const clock_offset: [2]i32 = .{ 0, -130 };
pub const clock_across: f32 = 0.5;
pub const clock_down: f32 = 1;

/// The minutes and the seconds the clock shows (`0x004861FD`): the countdown, game variable 33,
/// none below zero, where the mission counts down (`create.Objects.countsDown`); else the time
/// played.
pub fn clockTime(all: *const create.Objects, play: main.PlayTime, variables: ?*const vm.Variables) [2]u16 {
    const counted = if (all.countsDown()) variables else null;
    const left = counted orelse return .{ play.minutes, play.seconds };
    const seconds: u32 = @intCast(@max(left.countdown, 0));
    return .{ @intCast(@min(seconds / 60, std.math.maxInt(u16))), @intCast(seconds % 60) };
}

/// Draws the mission's clock as `hud_draw` does: the minutes and the seconds, each of two figures,
/// centred at its place.
pub fn drawClock(pen: Pen, minutes: u16, seconds: u16) Allocator.Error!void {
    var buffer: [16]u8 = undefined;
    const text = std.mem.print(&buffer, "{d:0>2}:{d:0>2}", .{ minutes, seconds }) catch return;
    _ = try pen.partText(.clock_text, pen.placed(clock_offset, clock_across, clock_down), text, .centre);
}

test clockTime {
    var all: create.Objects = undefined;
    all.simulator = .{};
    all.mission_number = 1;
    const play: main.PlayTime = .{ .minutes = 3, .seconds = 7 };
    var variables: vm.Variables = .{ .countdown = 110 };
    // Most missions show the time played.
    try std.testing.expectEqual([2]u16{ 3, 7 }, clockTime(&all, play, &variables));
    // Mission 29 shows the countdown, none below zero.
    all.mission_number = create.instant_action_mission;
    try std.testing.expectEqual([2]u16{ 1, 50 }, clockTime(&all, play, &variables));
    variables.countdown = -4;
    try std.testing.expectEqual([2]u16{ 0, 0 }, clockTime(&all, play, &variables));
    // Without the variables, the time played.
    try std.testing.expectEqual([2]u16{ 3, 7 }, clockTime(&all, play, null));
}

test drawClock {
    // The clock stands at the foot of the screen, 130 of the display's own pixels up.
    const at = place(.{ 640, 480 }, clock_offset, clock_across, clock_down, 1);
    try std.testing.expectEqual([2]i32{ 320, 480 - 33 + 16 - 130 }, at);
    // Drawn larger, it keeps to the foot and rises by as much more.
    const larger = place(.{ 640, 480 }, clock_offset, clock_across, clock_down, 2);
    try std.testing.expectEqual(480 - 66 + 32 - 260, larger[1]);

    // The figures are padded to two as "%02d:%02d" does.
    var buffer: [16]u8 = undefined;
    try std.testing.expectEqualStrings("09:06", try std.mem.print(&buffer, "{d:0>2}:{d:0>2}", .{ @as(u16, 9), @as(u16, 6) }));
}

test Caption {
    var state: State = .{};
    var drawing: Drawing = .{};
    state.startCaption(100);
    drawing.takeUp(&state);
    try std.testing.expect(state.caption.on);
    const typing = &drawing.caption;
    // A letter more each time eight ticks have passed, the cursor after them until all show.
    try std.testing.expectEqualDeep(.{ "", true }, typing.typed("June", 100));
    try std.testing.expectEqualDeep(.{ "J", true }, typing.typed("June", 101));
    try std.testing.expectEqualDeep(.{ "J", true }, typing.typed("June", 109));
    try std.testing.expectEqualDeep(.{ "Ju", true }, typing.typed("June", 110));
    for (0..3) |n| _ = typing.typed("June", @intCast(120 + 10 * n));
    try std.testing.expectEqualDeep(.{ "June", false }, typing.typed("June", 150));
    // Put on again, it types from the first letter.
    state.startCaption(200);
    drawing.takeUp(&state);
    try std.testing.expectEqualDeep(.{ "", true }, typing.typed("June", 200));
    // Missions 1 to 28 have dates, in order.
    try std.testing.expectEqual(978, Caption.date(1));
    try std.testing.expectEqual(1005, Caption.date(28));
    try std.testing.expectEqual(null, Caption.date(0));
    try std.testing.expectEqual(null, Caption.date(29));
}

test Objectives {
    var objectives: Objectives = .{};
    // Mission 1 lists its two objectives, the first current.
    objectives.reset(1, false, null);
    try std.testing.expectEqual(.current, objectives.states[0]);
    try std.testing.expectEqual(.listed, objectives.states[1]);
    try std.testing.expectEqual(.hidden, objectives.states[2]);
    // Its script makes the second current, which the window then shows.
    try std.testing.expect(objectives.set(1, .current));
    try std.testing.expectEqual(1, objectives.shown);
    try std.testing.expect(objectives.set(0, .hidden));
    try std.testing.expectEqual(1, objectives.shown);
    // Past the ten, nothing changes.
    try std.testing.expect(!objectives.set(10, .listed));
    // Mission 25's second part has a row of its own; mission 0 none.
    try std.testing.expectEqual(35, Objectives.rowOf(25, true));
    try std.testing.expectEqual(24, Objectives.rowOf(25, false));
    try std.testing.expectEqual(null, Objectives.rowOf(0, false));
    objectives.reset(0, false, null);
    try std.testing.expect(!objectives.set(0, .listed));
    try std.testing.expectEqual(.hidden, objectives.states[0]);
}

test "a game mode names a mission's objectives" {
    var objectives: Objectives = .{};
    var names: Objectives.Names = @splat(null);
    names[0] = "Patrol";
    names[2] = "Land";
    // Mission 91, which the table has no row for, lists what the mode names, the first current.
    objectives.reset(91, false, &names);
    try std.testing.expectEqual(.current, objectives.states[0]);
    try std.testing.expectEqual(.hidden, objectives.states[1]);
    try std.testing.expectEqual(.listed, objectives.states[2]);
    try std.testing.expectEqualStrings("Land", objectives.name(2).?.text);
    try std.testing.expectEqual(null, objectives.name(1));
    // Its script sets them as the game's missions' scripts set theirs.
    try std.testing.expect(objectives.set(2, .current));
    try std.testing.expectEqual(2, objectives.shown);
    // Mission 1 named by the mode shows the mode's names, not the table's.
    objectives.reset(1, false, &names);
    try std.testing.expectEqualStrings("Patrol", objectives.name(0).?.text);
}

test "Objectives.page" {
    var objectives: Objectives = .{};
    // Mission 9 names all ten; hidden ones are passed over.
    objectives.reset(9, false, null);
    objectives.states[1] = .hidden;
    objectives.page();
    try std.testing.expectEqual(2, objectives.shown);
    try std.testing.expect(!objectives.none_shown);
    // Past the last not hidden, it comes round to the first.
    for (objectives.states[7..]) |*state| state.* = .hidden;
    objectives.shown = 6;
    objectives.page();
    try std.testing.expectEqual(0, objectives.shown);
    // From the tenth, it goes to the first whatever its state, leaving what it says as it was.
    objectives.states[0] = .hidden;
    objectives.shown = 9;
    objectives.none_shown = true;
    objectives.page();
    try std.testing.expectEqual(0, objectives.shown);
    try std.testing.expect(objectives.none_shown);
    // With every one hidden, it shows the next, and says none is shown.
    objectives.states = @splat(.hidden);
    objectives.shown = 3;
    objectives.none_shown = false;
    objectives.page();
    try std.testing.expectEqual(4, objectives.shown);
    try std.testing.expect(objectives.none_shown);
}

test namesView {
    try std.testing.expect(!namesView(.cockpit));
    try std.testing.expect(namesView(.cockpit_rear));
    try std.testing.expect(namesView(.external));
    try std.testing.expect(namesView(.chase));
    try std.testing.expect(!namesView(.flyby));
    try std.testing.expect(!namesView(.landing_aside));
    try std.testing.expect(namesView(.landing_tube));
    try std.testing.expect(namesView(@fromBackingInt(0x27)));
}

test instrumented {
    // The view ahead from the cockpit has the instruments; the others do not, the cockpit's own
    // side and rear views among them.
    try std.testing.expect(instrumented(.cockpit));
    try std.testing.expect(!instrumented(.cockpit_left));
    try std.testing.expect(!instrumented(.chase));
    try std.testing.expect(!instrumented(.external));
    try std.testing.expect(!instrumented(.flyby));
}

// --- The status lights -----------------------------------------------------------------------

/// The status lights `hud_draw` packs into the display's grid, in the order it draws them, each
/// valued by its shape. A light takes the next place only while its condition holds, so the ones
/// after a light that is out close up. A flashing light keeps its place while it is dark.
pub const Light = enum(u16) {
    /// The name scripts know these by.
    pub const script_name = "HudLight";

    /// MATCH SPEED holds the ship to its target's speed: `matching_speed`.
    match_speed = 0xCC,
    /// Blind fire, which aims the guns at whatever stands in the middle of the display: the ship
    /// carries it, TOGGLE BLINDFIRE has it on, and the guns are not all firing (`GunMode.all`).
    blind_fire = 0xCB,
    /// Smart targeting, which makes any ship the player fires on the target: SMART TARGET has it
    /// on.
    smart_targeting = 0xC5,
    /// The lock warning, a ship in a gun sight: `State.enemy_lock`, with no missile homing on the
    /// ship yet. It flashes, and a warning sound loops while it is shown.
    enemy_lock = 0xC3,
    /// A missile homes on the ship: its `missile_homing`. It flashes twice as fast as the lock
    /// warning, on the same count.
    missile_incoming = 0xC4,
    /// The ECM is on, with its charge as a bar under it.
    ecm = 0xC6,
    /// The ship carries a cloak, on or off, with its charge as a bar under it. Never in a
    /// multiplayer game.
    cloak = 0xC7,
    /// The spectral shields are on, with their charge as a bar under them.
    spectral_shields = 0xCA,
    /// Reverse thrust burns: the object's `reverse_thrust`.
    reverse_thrust = 0xC8,

    /// The device whose charge the light's bar shows, for the three that have one.
    pub fn charged(light: Light) ?Device {
        return switch (light) {
            .ecm => .ecm,
            .cloak => .cloak,
            .spectral_shields => .spectral_shields,
            else => null,
        };
    }
};

test "Light.charged" {
    // Each device's light shows its charge; the rest have no bar.
    inline for (comptime std.enums.values(Device)) |kind| {
        try std.testing.expectEqual(kind, @field(Light, @tagName(kind)).charged().?);
    }
    try std.testing.expectEqual(null, Light.enemy_lock.charged());
    try std.testing.expectEqual(null, Light.reverse_thrust.charged());
}

/// Which lights' conditions hold, a bit a light, named and ordered as `Light` has them.
pub const Lit = packed struct(u9) {
    match_speed: bool = false,
    blind_fire: bool = false,
    smart_targeting: bool = false,
    enemy_lock: bool = false,
    missile_incoming: bool = false,
    ecm: bool = false,
    cloak: bool = false,
    spectral_shields: bool = false,
    reverse_thrust: bool = false,

    comptime {
        for (@typeInfo(Lit).@"struct".field_names, std.enums.values(Light)) |name, light| {
            assert(std.mem.eql(u8, name, @tagName(light)));
        }
    }
};

/// What flashes in the display this frame, as `hud_draw` moves the flashes on, kept for the mods'
/// displays (`Drawing.flashes`). All dark outside the view ahead from the cockpit, where none of it
/// draws.
///
/// **Improvement:** OpenReliant's, for the scripts.
pub const Flashes = struct {
    /// The lights lit: those that show, but a flashing one only while it's lit
    /// (`Drawing.drawLights`).
    lights: Lit = .{},
    /// Whether the countermeasures readout is lit, which `ShowHudIcon` can flash (`Drawing.shows`).
    countermeasures: bool = false,
    /// The quadrants that flash on the player's schematic, and on the target's in the target
    /// display's small form (`ShipStatus.Shown.hits`).
    hits: Hits = .empty,
    target_hits: Hits = .empty,
};

/// How the display flashes a shape: lit for the first `on` ticks of every `period`.
pub const Flash = struct {
    on: i32,
    period: i32,

    /// The pace of `ShowHudIcon`'s icons, the lock warning, the jump prompt and the eject marker.
    pub const slow: Flash = .{ .on = 50, .period = 100 };
    /// The pace of the missile warning.
    pub const fast: Flash = .{ .on = 25, .period = 50 };

    /// Moves `ticks` on by a frame of `frame_duration` and says whether the shape is drawn in it.
    /// Past the period the count starts again from nothing, on a dark frame.
    pub fn step(flash: Flash, ticks: *i32, frame_duration: i32) bool {
        ticks.* += frame_duration;
        if (ticks.* < flash.on) return true;
        if (ticks.* > flash.period) ticks.* = 0;
        return false;
    }
};

/// The display's elements `ShowHudIcon` (mission command `0x5B`, `0x0045A1F0`) can light or flash
/// through `hud_icon_lit`, numbered as the command numbers them.
pub const Icon = enum(u32) {
    enemy_lock = 0,
    missile_incoming = 1,
    ecm = 2,
    /// The countermeasures readout, which is drawn anyway unless the icon flashes it.
    countermeasures = 3,
    smart_targeting = 4,
    /// The eject marker.
    ejected = 5,
    _,
};

/// What `ShowHudIcon` sets an icon to: "0 - off, 1 - on, 2 - flash".
pub const IconState = enum(u32) {
    off = 0,
    on = 1,
    flash = 2,
    _,
};

/// The icons `ShowHudIcon` sets (`0x00566558`), which `hud_init` turns off. The game's table holds
/// twenty, each an icon's state and the count its flash is at, 8 bytes apart up to `ecm_charge`
/// (`0x005665F8`); the display reads the six `Icon` names. OpenReliant keeps the states here, and
/// the flash counts with drawing (`Drawing.icon_ticks`).
pub const Icons = struct {
    pub const count = 20;
    /// The bytes each of the game's entries takes.
    const entry_size = 8;

    states: [count]IconState = @splat(.off),

    comptime {
        assert(0x00566558 + count * entry_size == 0x005665F8);
    }

    /// What `icon` is set to; off for one past the table.
    pub fn stateOf(icons: *const Icons, icon: Icon) IconState {
        return icons.states[indexOf(icon) orelse return .off];
    }

    /// Where `icon` stands in the table; null past it.
    pub fn indexOf(icon: Icon) ?usize {
        const at = @backingInt(icon);
        return if (at < count) at else null;
    }
};

const Device = ship_devices.Device;
const Charge = ship_devices.Charge;

fn chargeBarSpec(kind: Device) struct { scale: f32, down: i32 } {
    return switch (kind) {
        .ecm => .{ .scale = 1.0 / 62.0, .down = 0x23 },
        .cloak => .{ .scale = 1.0 / 312.0, .down = 0x20 },
        .spectral_shields => .{ .scale = 1.0 / 187.0, .down = 0x20 },
    };
}

/// Rounds the charge bar's length to display pixels (`0x004C3330`).
fn chargeBar(charge: Charge, kind: Device) i32 {
    const length = @as(f32, @floatFromInt(charge.ticks)) * chargeBarSpec(kind).scale;
    return if (length < 0) 0 else round(length);
}

/// The colour the charge bars are drawn in: `hud_colour(0xE7, 0x68, 0x00)` (`0x0048D780`).
pub const bar_colour: [4]f32 = .{ 0xE7.0 / 255.0, 0x68.0 / 255.0, 0, 1 };

/// Whether the mission has a jump or a warp ready for JUMP DRIVE: `jump_ready` (`0x0052A3F0`) and
/// `warp_ready` (`0x0052A3F4`). The mission sets one to `newly`, the prompt moves it on to
/// `shown`, and JUMP DRIVE (`player_jump`, `0x00412B20`) clears it as it posts the event.
pub const Ready = enum(i32) {
    no = 0,
    newly = 1,
    shown = 2,
    _,
};

/// The display's own state: `hud.cpp`'s globals, as `hud_init` sets them when it sets the display
/// up. The mission's start then fits the devices to the player's ship.
pub const State = struct {
    /// The player's subtarget picked out in red on its target's model (`hud_subtarget`).
    subtarget: subtarget.Subtarget = .{},
    /// `blind_fire_fitted` (`0x00566F8C`): whether the ship carries blind fire.
    blind_fire_fitted: bool = false,
    /// The gunnery display's wire frame of the player's ship (`0x005883C0`), which the mission's
    /// start picks for its type (`main.fitDevices`); null for a ship it has none for.
    wire_frame: ?u16 = null,
    /// `blind_fire` (`0x00579990`), which TOGGLE BLINDFIRE flips.
    blind_fire: bool = true,
    /// `smart_targeting` (`0x0056996C`), which SMART TARGET flips.
    smart_targeting: bool = false,
    /// `enemy_lock` (`0x00579988`): whether an enemy has a missile lock on the player.
    /// `mission_frame` sets it each frame when a ship whose order is Fight, against the player,
    /// has its missile ready (`aifight.FightState.missile_ready`).
    enemy_lock: bool = false,
    /// The display's interference as the player's ship is hit: when its sound last played. Drawing
    /// keeps its level (`Drawing.interference`).
    interference: Interference = .{},
    /// The date the player's launch types out.
    caption: Caption = .{},
    /// The action `WaitForKey` waits for, which the display prompts for.
    key_prompt: key_prompt.KeyPrompt = .{},
    /// The line `DisplaySubTitle` shows.
    subtitle: Subtitle = .{},
    /// The message lines.
    messages: Messages = .{},
    /// The mission's objectives.
    objectives: Objectives = .{},
    /// `player_ejected` (`0x00579986`), which the Eject Player order sets.
    ejected: bool = false,
    icons: Icons = .{},
    /// Set by `PlayFostersLastStand` (`0x00566630`) until the targeting keys play Foster's last
    /// stand (`fosters_last_stand_movie`, `MovieHold`), which OpenReliant's driver does once the
    /// frame's controls have run. A mission's start clears it, as `hud_init` does (`0x00483F00`).
    fosters_last_stand: bool = false,
    /// Where the lead cursor stands in the scene for the player's target (`hud_lead_point`,
    /// `0x0057C260`), which blind fire aims the player's shots at (`guns.shoot`). The game frame
    /// works it out (`gameFrame`).
    lead_point: Vector = @splat(0),
    /// The radar's rings (`0x0057BC50`).
    radar_rings: u16 = Radar.first_rings,
    /// The radar's range (`radar_range`, `0x0057BE00`), 0 the closest.
    radar_range: u2 = Radar.first_range,
    /// The rings moving to a new range's, or null while they are still.
    radar_zoom: ?Radar.Zoom = null,
    /// The display's windows (`0x00501D30`).
    windows: windows.Windows = .{},
    /// The player's target as the display has it (`0x005799E8`, an order's entry of which only
    /// the target's index and component are set): the target of the player's Player Control
    /// order, which `followTarget` and `targetChanged` copy.
    shown: aigeneric.Target = .none,
    /// The object the display draws as the target (`0x00569940`): the shown one, with its slot,
    /// while the player can aim at it.
    target: ?ai.ValidTarget = null,
    /// What the player aimed at as the display was last drawn, which the driver hands the game as
    /// input (`Drawing.aim`).
    aim: Aim = .{},
    lock_tone: missile_lock.Tone = .{},
    /// Whether Betty's most recent missile name has a voice to end.
    missile_name_kept: bool = false,
    /// The next tick when Betty can repeat an empty missile warning (`0x00569978`).
    missile_empty_warned_until: u32 = 0,
    /// What the game has done that drawing follows, which a mission's start leaves as it is.
    events: Events = .{},

    /// What `hud_init` sets the display's state to (`0x00483EF4` to `0x0048403A`). It runs as each
    /// mission loads (`mission_load`, at `0x004AD1B6`), a restart's too, since every mission's end
    /// frees the display (`mission_free`, `hud_free`). After it, the display has no messages, no
    /// icons and no enemy lock, and its warnings flash from the start. Foster's last stand is
    /// cleared, and the radar is at its widest range, not zooming. Each device is off and fully
    /// charged. The pilot hasn't ejected, nothing waits for a key, and the launch's caption is off.
    /// Blind fire is on, the sight is back in the middle of the screen, and Betty may say at once
    /// that the armed missile has run out (`game_ticks`). The mission's start empties the shield
    /// reserves with it, and then fits the devices to the player's ship (`main.fitDevices`).
    ///
    /// Drawing resets what it keeps as it takes the mission's start up (`Drawing.reset`), blind
    /// fire's sight among it. OpenReliant also drops the aim drawing last handed the game (`aim`),
    /// which was the mission before's.
    ///
    /// **Fix:** the game sets the voice of the missile name Betty said last to 0, so the first
    /// name she says in a mission ends whatever plays on voice 0. OpenReliant keeps no voice.
    pub fn reset(state: *State, game_ticks: u32) void {
        const fresh: State = .{};
        inline for (.{
            "messages",   "icons",   "enemy_lock", "fosters_last_stand", "radar_range", "radar_rings",
            "radar_zoom", "ejected", "key_prompt", "caption",            "blind_fire",  "aim",
        }) |name| @field(state, name) = @field(fresh, name);
        state.missile_empty_warned_until = game_ticks;
        state.missile_name_kept = false;
        state.events.missions.happen();
    }

    /// The game's own work in `hud_draw`, which OpenReliant does in the game frame
    /// (`main.missionFrame`), in `hud_draw`'s order. The oldest message line goes once its time is
    /// up (`Messages.expire`). The display follows the player's target (`followTarget`) and plays
    /// or ends the missile lock's tone (`missile_lock.Lock.sound`). In the view ahead from the
    /// cockpit, a jump or warp the mission has newly readied (`ready`) brings up the jump prompt
    /// (`readyPrompt`), and the lead point follows the target (`leadTarget`). Then the devices'
    /// charge update runs in the simulation. `finishGameFrame` then advances the windows and plays
    /// their sounds.
    ///
    /// **Improvement:** the game does this as it draws the display, over the drawn frame's ticks.
    /// OpenReliant does it once a tick, so the devices drain, the windows open and close and the
    /// message lines go at the same pace at any frame rate, and none of it depends on drawing.
    pub fn beginGameFrame(state: *State, world: gameobj.World, ready: ?*Readiness) void {
        const all = world.objects;
        const ahead = instrumented(world.player.viewing.last);
        state.messages.expire(world.clock.frame_start);
        state.followTarget(all, false);
        if (world.sounds) |asked| state.lock_tone.sound(all.player_states[all.player].weapons.lock.locked(), asked, world.view());
        if (ahead) {
            if (ready) |set| state.readyPrompt(set);
            state.leadTarget(all);
        }
    }

    pub fn finishGameFrame(state: *State, world: gameobj.World) void {
        state.windows.run(world.clock.frame_duration, world.objects.kamovPart());
        state.windows.beeps.play(world.sounds, world.view());
    }

    /// `hud_radar_zoom` (`0x004892F0`), which `hud_draw` runs after it draws the radar: in the view
    /// ahead from the cockpit, on a ship with the targeting cluster's gauges, the rings step on
    /// while they move (`stepRadarZoom`). OpenReliant runs it at the start of the next game frame,
    /// before the controls (`main.missionFrame`), so the rings drawn after a game frame are the
    /// ones the game draws in it.
    ///
    /// **Improvement:** the game steps the rings once a drawn frame. OpenReliant steps them once a
    /// tick, so the zoom takes the same time at any frame rate.
    pub fn zoomRadar(state: *State, world: gameobj.World) void {
        if (!instrumented(world.player.viewing.last)) return;
        if (Cluster.Gauges.of(&world.objects.slots[world.objects.player]) == null) return;
        stepRadarZoom(state, world.clock.game_ticks);
    }

    /// `hud_target`'s work on the game (`drawTarget`): where the lead cursor stands for the
    /// player's target (`leadPoint`), which blind fire aims the player's shots at (`lead_point`).
    /// Where there is none, the point stays where it was.
    ///
    /// **Improvement:** the game works the point out as it draws the target, and only while the
    /// target is on the screen. OpenReliant works it out in the game frame, from the objects as the
    /// game frame places them, so blind fire's shots don't depend on what is drawn. Blind fire aims
    /// only while the lead cursor is near the middle of the screen (`drawReticle`), so its shots
    /// fly at the same point.
    fn leadTarget(state: *State, all: *const create.Objects) void {
        const aimed = (state.target orelse return).resolve(all) orelse return;
        state.lead_point = leadPoint(all, aimed) orelse return;
    }

    /// Which lights show for the player's `object`, steady or flashing, as `Drawing.lit` tests them
    /// but with every icon `ShowHudIcon` sets counted as lit, and no flash moved on.
    pub fn lightsShown(state: *const State, object: *const gameobj.GameObject, pilot: *const players.State, multiplayer: bool) Lit {
        return state.lightsWith(object, pilot, multiplayer, .{ .set = &state.icons });
    }

    /// How a test of the lights reads `ShowHudIcon`'s icons: moving drawing's flashes on by a frame
    /// of `frame_duration`, as `hud_draw` does, or taking each that is set at all as lit.
    const IconTest = union(enum) {
        step: struct { drawing: *Drawing, icons: *const Icons, frame_duration: i32 },
        set: *const Icons,

        fn lit(icon_test: IconTest, icon: Icon) bool {
            return switch (icon_test) {
                .step => |step| step.drawing.iconLit(step.icons, icon, step.frame_duration),
                .set => |icons| icons.stateOf(icon) != .off,
            };
        }
    };

    fn lightsWith(state: *const State, object: *const gameobj.GameObject, pilot: *const players.State, multiplayer: bool, icons: IconTest) Lit {
        const homing = object.missile_homing != 0;
        var found: Lit = .{};
        const charges = &pilot.charges;
        found.match_speed = pilot.controls.matching_speed;
        found.blind_fire = state.blind_fire_fitted and state.blind_fire and !object.gun_mode.all;
        const smart = switch (pilot.membership) {
            .local_rules => state.smart_targeting,
            .joined => |joined| joined.smart_targeting,
            .vacant => false,
        };
        found.smart_targeting = smart or icons.lit(.smart_targeting);
        found.enemy_lock = (state.enemy_lock and !homing) or icons.lit(.enemy_lock);
        found.missile_incoming = homing or icons.lit(.missile_incoming);
        found.ecm = charges.get(.ecm).setting == .on or icons.lit(.ecm);
        found.cloak = !multiplayer and charges.get(.cloak).setting != .absent;
        found.spectral_shields = charges.get(.spectral_shields).setting == .on;
        found.reverse_thrust = object.reverse_thrust;
        return found;
    }

    /// What `hud_draw` does first each frame: shows the target of the player's orders, the Player
    /// Control order's below the current one or else the current one's.
    pub fn followTarget(state: *State, all: *const create.Objects, multiplayer: bool) void {
        const slot = &all.slots[all.player];
        const stack = slot.stack();
        var entry = slot.orders[0];
        if (stack.len > 1) for (stack[1..]) |deeper| {
            if (deeper.order == .player_control) {
                entry = deeper;
                break;
            }
        };
        state.show(all, entry.target.resolve(all), multiplayer);
    }

    /// Whether the communications window is open. Its menu then runs (`targetKeys`) and has the
    /// keys 1 to 8, so that no action bound to them counts (`input.Keyboard.numbers_taken`), as
    /// `control_active` tests the window's phase at `0x00501EE8`.
    pub fn commsOpen(state: *const State) bool {
        return state.windows.status.get(.comms).phase == .open;
    }

    /// `0x0048C580`: follows a change of the player's target. The display shows the target of the
    /// player's Player Control order, and brings up the form of the target display that shows it,
    /// held open, closing the other; with no target it closes both.
    pub fn targetChanged(state: *State, all: *create.Objects, multiplayer: bool) void {
        const entry = ai.playerControlEntry(all) orelse return;
        state.show(all, entry.target.resolve(all), multiplayer);
        const index = state.shown.slot() orelse {
            state.windows.close(.target);
            state.windows.close(.big_target);
            return;
        };
        const window = targetWindow(&all.slots[index]);
        if (state.bringUp(window, multiplayer)) state.windows.status.getPtr(window).held = true;
    }

    /// Shows `target`'s index and component, and draws its object while the player can aim at it,
    /// a friendly one cloaked too outside a multiplayer game. What the display shows is always a
    /// ship (`shown`), whatever kind `target` names.
    fn show(state: *State, all: *const create.Objects, target: aigeneric.Target, multiplayer: bool) void {
        state.shown.index = target.index;
        state.shown.component = target.component;
        const shown_ship = state.shown.slot();
        const friendly = if (shown_ship) |index| index < all.slots.len and all.slots[index].object.side == .friendly else false;
        const allowed: gameobj.GameObject.Flags = .{ .cloaked = friendly and !multiplayer };
        state.target = ai.ValidTarget.of(all, state.shown, allowed);
    }

    /// Opens `window`, one of the target display's forms, closing the other if it is up. Returns
    /// whether `window` is up.
    pub fn bringUp(state: *State, window: windows.Window, multiplayer: bool) bool {
        state.windows.close(if (window == .target) .big_target else .target);
        return state.windows.open(window, multiplayer);
    }

    /// `hud_jump_prompt`'s work on what the mission has ready (`0x00482FA0`): if the prompt it
    /// picks, a warp's before a jump's, is newly ready, it's marked as shown and the prompt comes
    /// up, which starts its flash (`Drawing.jumpPrompt`).
    pub fn readyPrompt(state: *State, ready: *Readiness) void {
        const which = ready.of(JumpPrompt.Kind.of(ready.*));
        if (which.* != .newly) return;
        which.* = .shown;
        state.events.prompts.happen();
    }

    /// Sets `icon` to `icon_state`, as `ShowHudIcon` does, its flash starting again from the
    /// beginning once drawing takes it up (`Drawing.takeUp`).
    ///
    /// **Fix:** the game writes past the table for an icon of 20 or more; OpenReliant leaves such
    /// an icon alone.
    pub fn showIcon(state: *State, icon: Icon, icon_state: IconState) void {
        const at = Icons.indexOf(icon) orelse return;
        state.icons.states[at] = icon_state;
        state.events.icons[at].happen();
    }

    /// Puts the launch's caption on at `game_ticks`, typing from its first letter
    /// (`Drawing.takeUp`).
    pub fn startCaption(state: *State, game_ticks: u32) void {
        state.caption = .{ .on = true, .started_at = game_ticks };
        state.events.captions.happen();
    }

    /// `hud_interference_start` (`0x00494890`), as `object_damage` and `object_armor_damage` hit
    /// the player's ship: the interference at its hit level, which drawing takes up
    /// (`Drawing.takeUp`), and its sound (`Interference.play`).
    pub fn startInterference(state: *State, world: gameobj.World) void {
        state.interference.play(world);
        state.events.interference_hits.happen();
    }

    /// What `hud_draw` draws only in the view ahead from the cockpit, after the view's name, with
    /// the ship whose line the radio's window names, where it shows (`speaker`).
    fn drawInstruments(state: *const State, drawing: *Drawing, pen: Pen, placing: *Placings, frame: Frame, lead: Cursor, speaker: ?u16) Error!void {
        const frame_duration = frame.clock.drawn_duration;
        const slot = &frame.all.slots[frame.all.player];
        const gauges = Cluster.Gauges.of(slot) orelse return;
        if (frame.sight) |sight| try drawNavMarker(placing.pen(pen, .nav_marker), sight, frame.all);
        for (std.enums.values(Readout)) |readout| {
            const shown = drawing.shows(state, readout, frame_duration);
            if (readout == .coil) drawing.flashes.countermeasures = shown;
            if (!shown) continue;
            try readout.draw(placing.pen(pen, readout.instrument()), readout.value(frame.all, frame.player));
        }
        const hits: NewHits = .{ .counts = &state.events.ship_hits, .seen = &drawing.ship_hits };
        const status = ShipStatus.ofPlayer(slot, frame.all.rules().kamov_wing, hits, frame.all.localPlayerState().shield_reserves);
        drawing.flashes.hits = status.hits;
        const status_pen = placing.pen(pen, .ship_status);
        try ShipStatus.draw(status, .player, status_pen, status_pen.placed(ShipStatus.offset, ShipStatus.across, ShipStatus.down), null);
        try drawCluster(placing.pen(pen, .gauges), gauges);
        try drawRadar(placing.pen(pen, .radar), state, frame.all, speaker);
        drawing.aim.blind_fire = try drawReticle(drawing, placing.pen(pen, .reticle), frame.mode, lead, blindFire(state, slot), frame_duration);
        const time = clockTime(frame.all, frame.clock.play, frame.variables);
        try drawClock(placing.pen(pen, .clock), time[0], time[1]);
    }

    /// The scanner from its first frame, as the `Scanner` command starts it (`cmd_Scanner`,
    /// `0x00459CD9`, `Drawing.takeUp`).
    pub fn restartScanner(state: *State) void {
        state.events.scans.happen();
    }
};

test "State.reset" {
    // A mission ends with the cloak on and half drained, the radar zoomed in and the pilot out.
    var state: State = .{ .smart_targeting = true, .blind_fire = false, .ejected = true, .radar_range = 0 };
    state.missile_empty_warned_until = 900;
    state.missile_name_kept = true;
    state.reset(500);
    try std.testing.expect(!state.ejected and state.blind_fire);
    try std.testing.expectEqual(Radar.first_range, state.radar_range);
    try std.testing.expectEqual(500, state.missile_empty_warned_until);
    try std.testing.expect(!state.missile_name_kept);
    // The player's own settings stay.
    try std.testing.expect(state.smart_targeting);
}

/// What the player aims at on the screen: drawing finds it as it draws the display (`Drawing.aim`),
/// and the driver hands it to the game, which takes it as input like the keys (`State.aim`). What
/// the player sees decides both.
pub const Aim = struct {
    /// The object under the reticle (`0x00566664`, `underReticle`), which TARGET UNDER RETICULE
    /// takes.
    under_reticle: ?u16 = null,
    /// Whether blind fire aims the guns at the lead cursor (`drawReticle`), which the game frame
    /// hands to the player's ship (`GameObject.blind_fire_aim`, `main.controlsFrame`).
    blind_fire: bool = false,
};

/// What the game has done that drawing follows (`Event`), counted so that drawing notices each of
/// them however many game frames pass between two drawn frames. None of them is ever set back: a
/// mission's start counts as one more (`missions`).
pub const Events = struct {
    /// The missions started (`State.reset`), each of which resets what drawing keeps
    /// (`Drawing.reset`).
    missions: Event = .{},
    /// The times the jump prompt has come up (`State.readyPrompt`), each of which starts its
    /// flash.
    prompts: Event = .{},
    /// The Eject Player orders (`aieject.playerInit`), each of which starts the eject marker's
    /// flash again.
    ejections: Event = .{},
    /// The times `ShowHudIcon` has set each icon (`State.showIcon`), each of which starts its flash
    /// again.
    icons: [Icons.count]Event = @splat(.{}),
    /// The times the launch's caption has been put on (`State.startCaption`), each of which types
    /// it from its first letter.
    captions: Event = .{},
    /// The times the `Scanner` command has started the scanner (`State.restartScanner`), each of
    /// which starts it from its first frame.
    scans: Event = .{},
    /// The hits that set the interference going (`State.startInterference`).
    interference_hits: Event = .{},
    /// The armour hits on each quadrant of the player's ship, and of its target
    /// (`object_armor_damage`), which the ship status indicator flashes.
    ship_hits: HitCounts = .initFill(.{}),
    target_hits: HitCounts = .initFill(.{}),
};

/// What drawing keeps of the display from one drawn frame to the next, apart from the display's
/// state in the game (`State`). For each of the game's events, it keeps how many it has taken up
/// under the same name.
pub const Drawing = struct {
    /// The count the jump prompt flashes by (`0x00566790`).
    prompt_ticks: i32 = 0,
    prompts: Event.Seen = .{},
    /// The count the lock and missile warnings flash by (`0x0057BC44`), which the two share.
    warning_ticks: i32 = 0,
    /// The count the eject marker flashes by (`0x00569938`).
    eject_ticks: i32 = 0,
    ejections: Event.Seen = .{},
    /// The count each of `ShowHudIcon`'s icons flashes by, the second word of each of the game's
    /// entries (`hud_icons`, `0x00566558`).
    icon_ticks: [Icons.count]i32 = @splat(0),
    icons: [Icons.count]Event.Seen = @splat(.{}),
    /// How far the launch's caption has typed.
    caption: Caption.Typing = .{},
    captions: Event.Seen = .{},
    /// The scanner's frame (`0x0057BC34`), 0 to 4, and the tick it next moves on at
    /// (`0x005667B0`).
    scanner_frame: u8 = 0,
    scanner_next: u32 = 0,
    scans: Event.Seen = .{},
    /// The display's interference as the player's ship is hit.
    interference: Interference.Shown = .{},
    interference_hits: Event.Seen = .{},
    /// The hits on the player's ship, and on its target, that the ship status indicator has drawn.
    ship_hits: HitsSeen = .initFill(.{}),
    target_hits: HitsSeen = .initFill(.{}),
    /// The voice the enemy lock's warning plays on (`enemy_lock_voice`, `0x0057BF50`) while it
    /// plays (`warnOfLock`).
    lock_warning: ?u8 = null,
    /// What each form of the target display last showed, which it closes with.
    target_pictures: target_display.Pictures = .{},
    /// What flashes this frame. Kept for the scripts.
    flashes: Flashes = .{},
    /// Where each instrument last drew, in the window's pixels, as the mods' displays place it
    /// (`Placings`); null for one that hasn't drawn yet. Kept for the scripts.
    bounds: std.EnumArray(Instrument, ?Clip) = .initFill(null),
    /// Where each part of the instruments last drew, as `bounds` (`parts`).
    part_bounds: std.EnumArray(parts.Part, ?Clip) = .initFill(null),
    /// Where blind fire's sight stands (`0x00566628`, `0x0056662C`), which `hud_init` puts back at
    /// the middle of the screen (`reset`); null until it's first drawn there.
    sight: ?[2]i32 = null,
    /// `target_under_reticle` (`0x00566550`): whether the reticle was drawn bright, a target under
    /// it or blind fire aiming at it, which the chase view's sight shows (`chase.Chase`).
    reticle_bright: bool = false,
    /// The chase view's pointer to the target this frame, where `drawTarget` has found it out of
    /// sight in the chase view; null where it doesn't show.
    chase_pointer: ?chase.Pointer = null,
    /// How the chase view's pointer to the player's nav point is rolled this frame, where
    /// `drawTarget` has found one in the chase view; null where it doesn't show.
    chase_nav_roll: ?f32 = null,
    /// Where the lead cursor last stood in the scene as it was drawn (`drawTarget`), which the
    /// chase view marks while blind fire aims at it.
    lead_point: Vector = @splat(0),
    /// What the player aims at as the display is drawn, which the driver hands the game
    /// (`State.aim`).
    aim: Aim = .{},
    missions: Event.Seen = .{},

    comptime {
        for (@typeInfo(Events).@"struct".field_names) |name| assert(@hasField(Drawing, name));
    }

    /// Takes up what the game has done since the last drawn frame (`State.events`): a mission's
    /// start resets what drawing keeps (`reset`), an Eject Player order starts the eject marker's
    /// flash again, `ShowHudIcon` an icon's, the launch's caption types from its first letter, the
    /// `Scanner` command starts the scanner from its first frame, and a hit sets the interference
    /// to its hit level. The driver has drawing take
    /// them up as each drawn frame begins, before anything is drawn. A mission's start comes first,
    /// so what the game starts after it shows. The jump prompt and the ship status indicator take
    /// up theirs as they're drawn (`jumpPrompt`, `NewHits`).
    pub fn takeUp(drawing: *Drawing, state: *const State) void {
        const events = &state.events;
        if (drawing.missions.takeUp(events.missions)) drawing.reset();
        if (drawing.ejections.takeUp(events.ejections)) drawing.eject_ticks = 0;
        for (&drawing.icons, &drawing.icon_ticks, events.icons) |*seen, *ticks, event| {
            if (seen.takeUp(event)) ticks.* = 0;
        }
        if (drawing.captions.takeUp(events.captions)) drawing.caption = .{ .due = state.caption.started_at };
        if (drawing.scans.takeUp(events.scans)) {
            drawing.scanner_frame = 0;
            drawing.scanner_next = 0;
        }
        if (drawing.interference_hits.takeUp(events.interference_hits)) drawing.interference.level = Interference.hit_level;
    }

    /// What a mission's start resets of what drawing keeps, as `hud_init` resets the display
    /// (`State.reset`): the warnings, the eject marker and the icons flash from the start, the
    /// interference is out, and blind fire's sight is back in the middle of the screen. The target
    /// display's pictures go too: they show the types of the mission before, which the mission's
    /// start lets go of (`main.startMission`). So does what the player aimed at in it (`aim`).
    fn reset(drawing: *Drawing) void {
        const fresh: Drawing = .{};
        inline for (.{ "warning_ticks", "eject_ticks", "icon_ticks", "interference", "target_pictures", "sight", "aim" }) |name| {
            @field(drawing, name) = @field(fresh, name);
        }
    }

    /// The prompt for JUMP DRIVE (`hud_jump_prompt`, `0x00482FA0`): the shape it draws for what
    /// the mission has `ready` in a frame of `frame_duration`, if any. The first frame drawn after
    /// the prompt comes up (`State.readyPrompt`) starts its flash and draws nothing.
    pub fn jumpPrompt(drawing: *Drawing, state: *const State, ready: *const Readiness, frame_duration: i32) ?u16 {
        const kind: JumpPrompt.Kind = .of(ready.*);
        if (ready.of(kind).* != .shown) return null;
        if (drawing.prompts.takeUp(state.events.prompts)) {
            drawing.prompt_ticks = 0;
            return null;
        }
        return if (Flash.slow.step(&drawing.prompt_ticks, frame_duration)) kind.shape() else null;
    }

    /// Draws the jump prompt, flashing above the middle of the screen.
    pub fn drawJumpPrompt(drawing: *Drawing, state: *const State, ready: *const Readiness, pen: Pen, frame_duration: i32) Error!void {
        const shape = drawing.jumpPrompt(state, ready, frame_duration) orelse return;
        try pen.shape(shape, pen.placed(JumpPrompt.offset, 0.5, 0.5));
    }

    /// `hud_draw`'s warning with the enemy lock's light, `showing` this frame: while it shows, the
    /// warning plays on voice 1, started again whenever that voice has finished or was stopped.
    /// Once it is out and no missile homes on the ship (`homing`), a warning still playing ends.
    ///
    /// **Fix:** the game does this only in the view ahead, as it draws the lights, so a warning
    /// playing as the view changes loops until the player looks ahead again. OpenReliant runs it in
    /// every view, the light counting as out in the others.
    pub fn warnOfLock(drawing: *Drawing, sound: *hog_snd.Sound, showing: bool, homing: bool) void {
        if (showing) {
            if (!sound.voiceIdle(lock_warning_voice)) return;
            const bank = sound.stdsmp orelse return;
            sound.playOn(lock_warning_voice, bank, lock_warning_sample, Beep.volume, hog_snd.forever, hog_snd.centre, hog_snd.own_pitch);
            drawing.lock_warning = lock_warning_voice;
        } else if (drawing.lock_warning) |voice| {
            if (homing or sound.voiceIdle(lock_warning_voice)) return;
            sound.endVoice(voice);
            drawing.lock_warning = null;
        }
    }

    /// Which lights' conditions hold for the player's `object`, tested as `hud_draw` tests them,
    /// in its order. An icon advances its flash only when `hud_draw` asks for it.
    pub fn lit(drawing: *Drawing, state: *const State, object: *const gameobj.GameObject, pilot: *const players.State, multiplayer: bool, frame_duration: i32) Lit {
        return state.lightsWith(object, pilot, multiplayer, .{ .step = .{ .drawing = drawing, .icons = &state.icons, .frame_duration = frame_duration } });
    }

    /// Whether `icon` is lit in a frame of `frame_duration` (`hud_icon_lit`, `0x00482F50`): always
    /// when on, and when flashing for the first 50 ticks of every 100. Unlike the display's other
    /// flashes, one that runs past 100 carries what it ran over into the next and is lit.
    pub fn iconLit(drawing: *Drawing, icons: *const Icons, icon: Icon, frame_duration: i32) bool {
        const at = Icons.indexOf(icon) orelse return false;
        switch (icons.states[at]) {
            .on => return true,
            .flash => {
                const ticks = &drawing.icon_ticks[at];
                ticks.* += frame_duration;
                if (ticks.* < Flash.slow.on) return true;
                if (ticks.* > Flash.slow.period) {
                    ticks.* -= Flash.slow.period;
                    return true;
                }
                return false;
            },
            else => return false,
        }
    }

    /// Whether `hud_draw` draws `readout` in a frame of `frame_duration`: the countermeasures only
    /// while their icon is not flashing them dark.
    pub fn shows(drawing: *Drawing, state: *const State, readout: Readout, frame_duration: i32) bool {
        return switch (readout) {
            .coil => state.icons.stateOf(.countermeasures) == .off or drawing.iconLit(&state.icons, .countermeasures, frame_duration),
            else => true,
        };
    }

    /// Draws the lights `lit` has, each in the next place of the grid, the warnings flashing and
    /// the devices' charges as bars under their lights.
    pub fn drawLights(drawing: *Drawing, charges: *const ship_devices.Charges, pen: Pen, shown: Lit, frame_duration: i32) Error!void {
        var index: i32 = 0;
        inline for (comptime std.enums.values(Light)) |light| {
            if (@field(shown, @tagName(light))) {
                const at = gridPlace(pen.screen, index, pen.scale);
                index += 1;
                const drawn = switch (light) {
                    .enemy_lock => Flash.slow.step(&drawing.warning_ticks, frame_duration),
                    .missile_incoming => Flash.fast.step(&drawing.warning_ticks, frame_duration),
                    else => true,
                };
                @field(drawing.flashes.lights, @tagName(light)) = drawn;
                // Every light shakes but reverse thrust's.
                const how: Draw = .{ .shake = if (light == .reverse_thrust) null else pen.shake };
                if (drawn) try pen.shapeWith(@backingInt(light), at, how);
                if (comptime light.charged()) |kind| {
                    drawBar(pen, at, chargeBarSpec(kind).down, chargeBar(charges.get(kind), kind));
                }
            }
        }
    }

    /// The eject marker (`hud_eject_marker`, `0x004830B0`): the pilot rising out of the ship,
    /// flashing under the middle of the screen once the player has ejected, or while its icon is
    /// lit.
    pub fn drawEjectMarker(drawing: *Drawing, state: *const State, pen: Pen, frame_duration: i32) Error!void {
        if (!state.ejected and !drawing.iconLit(&state.icons, .ejected, frame_duration)) return;
        const at = pen.moved(pen.placed(marker_offset, 0.5, 0.5), eject_drop);
        if (Flash.slow.step(&drawing.eject_ticks, frame_duration)) try pen.shape(eject_shape, at);
    }

    /// The scanner (`hud_scanner`, `0x00489250`): while the `Scanner` mission command has the
    /// player look for an object, a hand and the rings it sends out, drawn over the middle of the
    /// screen in five frames.
    pub fn drawScanner(drawing: *Drawing, scanning: bool, game_ticks: u32, pen: Pen) Error!void {
        if (!scanning) return;
        try pen.shape(scanner_shape + drawing.scannerFrame(game_ticks), pen.placed(marker_offset, 0.5, 0.5));
    }

    /// The scanner's frame at `game_ticks`: the next, going round, once `game_ticks` is past the
    /// tick it waits for, which is then 25 on.
    pub fn scannerFrame(drawing: *Drawing, game_ticks: u32) u8 {
        if (drawing.scanner_next < game_ticks) {
            drawing.scanner_next = game_ticks + scanner_step;
            drawing.scanner_frame = if (drawing.scanner_frame >= scanner_frames - 1) 0 else drawing.scanner_frame + 1;
        }
        return drawing.scanner_frame;
    }
};

/// What the mission has ready for JUMP DRIVE: the first two of the game's variables a script sets
/// (`vm.Variables`).
pub const Readiness = extern struct {
    jump: Ready = .no,
    warp: Ready = .no,

    /// Points to the readiness of `kind`, the jump's or the warp's. `readiness` may be a const
    /// pointer, and then so is the result.
    pub fn of(readiness: anytype, kind: JumpPrompt.Kind) @TypeOf(&readiness.jump) {
        return switch (kind) {
            .jump => &readiness.jump,
            .warp => &readiness.warp,
        };
    }

    comptime {
        assert(@sizeOf(Readiness) == 8);
    }
};

/// Where the jump prompt stands, from the middle of the screen, and its two shapes.
pub const JumpPrompt = struct {
    pub const offset: [2]i32 = .{ -16, -90 };
    pub const warp_shape: u16 = 0xC9;
    pub const jump_shape: u16 = 0xCE;

    /// Which prompt shows: the warp's where the mission has a warp ready at all, and the jump's
    /// otherwise.
    pub const Kind = enum {
        jump,
        warp,

        /// The name scripts know these by.
        pub const script_name = "HudJumpPrompt";

        /// The prompt `ready` picks (`State.readyPrompt`, `Drawing.jumpPrompt`).
        pub fn of(ready: Readiness) Kind {
            return if (ready.warp != .no) .warp else .jump;
        }

        /// The shape the prompt flashes.
        pub fn shape(kind: Kind) u16 {
            return switch (kind) {
                .jump => jump_shape,
                .warp => warp_shape,
            };
        }
    };

    /// The prompt that is up for `ready`, flashing, as `Drawing.jumpPrompt` draws it; null for
    /// none.
    pub fn shown(ready: Readiness) ?Kind {
        const kind: Kind = .of(ready);
        return switch (Readiness.of(&ready, kind).*) {
            .newly, .shown => kind,
            else => null,
        };
    }
};

test "JumpPrompt.shown" {
    // Nothing ready, no prompt; a jump ready, the jump's; a warp ready, the warp's, over a jump's.
    try std.testing.expectEqual(null, JumpPrompt.shown(.{}));
    try std.testing.expectEqual(JumpPrompt.Kind.jump, JumpPrompt.shown(.{ .jump = .shown }).?);
    try std.testing.expectEqual(JumpPrompt.Kind.warp, JumpPrompt.shown(.{ .jump = .shown, .warp = .newly }).?);
}

/// Where the eject marker and the scanner stand, from the middle of the screen; the marker hangs
/// `eject_drop` below (`hud_eject_marker`, `0x004830B0`).
pub const marker_offset: [2]i32 = .{ -16, -100 };
pub const eject_drop: [2]i32 = .{ 0, 0x26 };
pub const eject_shape: u16 = 0xC2;
pub const scanner_shape: u16 = 0xD1;
pub const scanner_frames = 5;
pub const scanner_step = 25;

/// A charge's bar: a line of the display's pixels `down` below the light's point, from one right
/// of it to `length` further.
fn drawBar(pen: Pen, at: [2]i32, down: i32, length: i32) void {
    const left = @as(f32, @floatFromInt(at[0])) + pen.scale;
    const top = @as(f32, @floatFromInt(at[1])) + @as(f32, @floatFromInt(down)) * pen.scale;
    pen.line(.{ left, top }, .{ left + @as(f32, @floatFromInt(length)) * pen.scale, top }, bar_colour);
}

/// Draws a line from the pixel at `from` to the pixel at `to`, both ends included, as
/// `VFX_line_draw` draws one, its pixels `width` across for a display drawn larger.
pub fn drawLine(into: device.Device, from: Point, to: Point, colour: [4]f32, width: f32) void {
    const half: Point = @splat(width / 2);
    // The line runs between the pixels' middles, and reaches half a pixel past each.
    const start = from + half;
    const end = to + half;
    const length = math.planeDistance(start, end);
    const along: Point = if (length > 0) (end - start) / @as(Point, @splat(length)) * half else .{ half[0], 0 };
    const across: Point = .{ -along[1], along[0] };
    fillQuad(into, .{ start - along - across, end + along - across, end + along + across, start - along + across }, colour);
}

/// Fills `edges` with `colour`, as `VFX_pane_wipe` fills a pane.
pub fn drawFilled(into: device.Device, edges: Clip, colour: [4]f32) void {
    fillQuad(into, .{ .{ edges.left, edges.top }, .{ edges.right, edges.top }, .{ edges.right, edges.bottom }, .{ edges.left, edges.bottom } }, colour);
}

/// Fills the quad whose corners run round it in order with `colour`, over the frame.
fn fillQuad(into: device.Device, corners: [4]Point, colour: [4]f32) void {
    const tint = device.pack(colour);
    var vertices: [4]device.Vertex = undefined;
    for (&vertices, corners) |*vertex, at| vertex.* = .{ .x = at[0], .y = at[1], .z = 1, .rhw = 1, .diffuse = tint };
    into.draw(overlayState(null), .fan, &vertices, null);
}

/// How far the object at `index` is from the player's ship, in whole kilometres of a thousand of
/// its units, the distance rounded first: the range the target is shown with.
pub fn kilometres(all: *const create.Objects, index: u16) i32 {
    const apart = math.distance(all.slots[all.player].drawn.position, all.slots[index].drawn.position);
    return @divTrunc(round(apart), 1000);
}

/// A range as the display writes it, `%dk`.
pub fn rangeText(buffer: *[16]u8, km: i32) []const u8 {
    return std.mem.print(buffer, "{d}{s}", .{ km, language.display_units.range }) catch "";
}

/// How much shorter each unit the missile lock's count is short of 100 makes the lead cursor's
/// line, in the display's pixels (`0x004DC928`).
pub const lock_shortening: f32 = 0.28;

/// How far MATCH SPEED follows a target (`0x00501CB4`), and the targeting keys reach from the
/// player's ship: twice as far.
pub const pick_range: f32 = 330_000;
pub const pick_reach: f32 = 2 * pick_range;

/// The form of the target display that shows the object of `slot`: the large one where its
/// type's combat stats ask for it, the small one otherwise and for an object without them.
pub fn targetWindow(slot: *const create.Slot) windows.Window {
    const combat = slot.combat orelse return .target;
    return if (combat.display == .large) .big_target else .target;
}

test "targetWindow and State.bringUp" {
    var slot: create.Slot = .{ .object = std.mem.zeroes(gameobj.GameObject) };
    try std.testing.expectEqual(windows.Window.target, targetWindow(&slot));
    const large = std.mem.zeroInit(create.ShipCombat, .{ .display = .large });
    slot.combat = &large;
    try std.testing.expectEqual(windows.Window.big_target, targetWindow(&slot));

    // Bringing one form up closes the other.
    var state: State = .{};
    try std.testing.expect(state.bringUp(.target, false));
    try std.testing.expect(state.windows.up(.target));
    try std.testing.expect(state.bringUp(.big_target, false));
    try std.testing.expect(!state.windows.up(.target));
    try std.testing.expect(state.windows.up(.big_target));
}

/// The camera and its projection, as Surrender last drew the scene with them (`sr + 0x30`, and
/// the screen's size and projection from `sr + 0x1666`): what the display finds where objects
/// stand on the screen by.
pub const Sight = struct {
    place: math.Place,
    projection: srapi.Projection,

    /// A point of the world in the camera's frame.
    pub fn view(sight: Sight, point: Vector) Vector {
        return sight.place.inverse(point);
    }

    /// Where a point in the camera's frame falls on the screen, rounded to a pixel; null for one
    /// beyond the screen's reach (`pixelOf`).
    pub fn pixel(sight: Sight, point: Vector) ?[2]i32 {
        return pixelOf(sight.projection.project(point));
    }

    /// The screen's last pixel across and down.
    pub fn last(sight: Sight) [2]i32 {
        const screen = sight.projection.screen;
        return .{ @as(i32, @intCast(screen[0])) - 1, @as(i32, @intCast(screen[1])) - 1 };
    }

    /// Whether a pixel is on the screen.
    pub fn onScreen(sight: Sight, at: [2]i32) bool {
        const edge = sight.last();
        return at[0] >= 0 and at[0] <= edge[0] and at[1] >= 0 and at[1] <= edge[1];
    }

    /// The middle of the screen, half its size rounded.
    pub fn middle(sight: Sight) [2]i32 {
        const screen = sight.projection.screen;
        return .{ round(@as(f32, @floatFromInt(screen[0])) * 0.5), round(@as(f32, @floatFromInt(screen[1])) * 0.5) };
    }
};

/// How far from the screen's corner, either way, a point the camera projects counts as a pixel.
/// Beyond it, as a point just in front of the camera's plane falls, it stands nowhere near the
/// screen: the game rounds such a point to the least `i32`, as the x87 does, and its sums with
/// that wrap, which leaves it as far from anything on the screen.
pub const pixel_reach: f32 = 1 << 24;

/// A point on the screen rounded to a pixel; null for one beyond `pixel_reach`, or for no number.
pub fn pixelOf(at: Point) ?[2]i32 {
    if (!(@abs(at[0]) < pixel_reach and @abs(at[1]) < pixel_reach)) return null;
    return .{ round(at[0]), round(at[1]) };
}

/// How near the middle of the screen, either way, an object stands for `hud_target_keys` to take
/// it as under the reticle, in the display's own pixels.
pub const reticle_reach: i32 = 0x20;

/// Where the reticle looks: the scene as it was drawn, and how much larger than its own art the
/// display is drawn on it (`UiScale.of`).
pub const Reticle = struct {
    sight: Sight,
    scale: f32,
};

/// The first object other than the player's ship that stands in front of the camera within
/// `reticle_reach` of the middle of the screen, the display drawn at the reticle's scale. One
/// whose pixel lies beyond the screen's reach (`pixelOf`), as one just in front of the camera's
/// plane, is not.
pub fn underReticle(all: *const create.Objects, reticle: Reticle) ?u16 {
    const sight = reticle.sight;
    const middle = sight.middle();
    const reach = pixels(reticle_reach, reticle.scale);
    for (all.slots[0..all.count], 0..) |*slot, index| {
        if (index == all.player or !slot.object.type.hasStats()) continue;
        const seen = sight.view(slot.drawn.position);
        if (!(seen[2] > 0)) continue;
        const at = sight.pixel(seen) orelse continue;
        if (@abs(at[0] - middle[0]) < reach and @abs(at[1] - middle[1]) < reach) return @intCast(index);
    }
    return null;
}

/// What the targeting keys read and change besides the display's own state.
pub const Keys = struct {
    devices: *input.Devices,
    player: *input.Player,
    all: *create.Objects,
    /// Last frame's view (`camera_view_last`).
    last_view: camera.View,
    multiplayer: bool,
    /// The world the keys' sounds are heard in; null where nothing is heard.
    world: ?gameobj.World = null,
    multiplayer_ordnance: bool = false,
};

/// `hud_target_keys` (`0x0048B6B0`), which `frame_controls` runs after the camera's keys. It
/// first finds the object under the reticle in the scene as it was last drawn. OpenReliant's
/// drawing finds it as it draws that scene (`underReticle`), and hands it to the game with the
/// keys (`State.aim`). Then the keys are read, in their order:
///
/// - TARGET TORPEDO steps the player's target to the next hostile Russian torpedo, Kamov or
///   Scimitar within `pick_reach`, and leaves it be if there is none.
/// - TARGET NEAREST ENEMY and TARGET NEAREST FRIENDLY, from the cockpit ahead or the chase view
///   while the player's order is Player Control, take the nearest hostile ship neither exploding
///   nor cloaked, or friendly ship not exploding, within `pick_reach`.
/// - SMART TARGET flips smart targeting.
/// - The next and previous enemy and friendly target keys, while the player's order is Player
///   Control, first bring up the target display for a target the player can aim at if neither
///   of its forms is up; otherwise they step the target (`input.cycleTarget`).
/// - The next and previous subtarget keys step the target's component
///   (`input.cycleSubtarget`).
/// - TARGET UNDER RETICULE takes the object under the reticle as the target of the player's
///   current order, and brings up its form of the target display.
/// - MISSILE WINDOW opens the missile window held and, pressed again once it is open, closes it.
/// - Outside a multiplayer game, ROTATE MISSILES CLOCKWISE and ANTICLOCKWISE open it held too and
///   turn the missile ring (`missile_display.Ring.turn`): where it turns, `MISSILESELECT` sounds at
///   the player's ship and the display beeps, and where it cannot, the display refuses; then Betty
///   says the armed missile's name.
///
/// All but the nearest and the subtarget keys, and SMART TARGET, stop MATCH SPEED; PREVIOUS
/// FRIENDLY TARGET does not. Each key sounds the display's `done` where it does what it is for and
/// `refused` where it finds nothing: TARGET TORPEDO without the player's controls, a nearest key
/// finding no ship, a step key finding no target, a subtarget key with no target listing
/// components that is not friendly, TARGET UNDER RETICULE with nothing there to aim at. SMART
/// TARGET sounds `on` or `off`, MISSILE WINDOW `done`.
///
/// Before the keys, while the radio's window is open, the radio's menu runs
/// (`radio.menu.Menu.run`).
///
/// (`chat_typing`, `0x00529FB8`) skips the targeting keys while the pilot types.
/// The online flight view handles this before it calls `targetKeys`.
pub fn targetKeys(state: *State, keys: Keys) void {
    const all = keys.all;
    const devices = keys.devices;
    if (!keys.multiplayer and state.commsOpen()) if (keys.world) |world| {
        keys.player.menu.run(.{ .world = world, .devices = devices });
    };

    if (devices.active(.target_torpedo, true)) {
        if (ai.playerControlEntry(all)) |entry| {
            beep(keys.world, .done);
            var target = entry.target.resolve(all);
            const found = input.seekTarget(all, &target, .next, .torpedo);
            entry.target = .selected(all, target);
            if (found) state.targetChanged(all, keys.multiplayer);
        } else beep(keys.world, .refused);
    }
    const current = &all.slots[all.player].orders[0];
    const controlled = current.order == .player_control;
    const looking = keys.last_view == .cockpit or keys.last_view == .chase;
    for (nearest_keys) |key| {
        if (!devices.active(key.action, true) or !looking or !controlled) continue;
        if (nearest(all, key.side)) |index| {
            beep(keys.world, .done);
            input.setPlayerTarget(state, all, @intCast(index), -1, keys.multiplayer);
        } else beep(keys.world, .refused);
    }
    if (devices.active(.smart_target, true)) {
        state.smart_targeting = !state.smart_targeting;
        beep(keys.world, if (state.smart_targeting) .on else .off);
    }
    for (step_keys) |key| {
        if (!devices.active(key.action, true) or !controlled) continue;
        if (key.stops_matching) all.player_states[all.player].controls.matching_speed = false;
        const found = switch (key.steps) {
            .target => |among| pickTarget(state, all, key.step, among, key.holds, keys.multiplayer),
            .subtarget => subtarget: {
                input.cycleSubtarget(state, all, key.step, keys.multiplayer);
                break :subtarget listsComponents(all, current.target.resolve(all));
            },
        };
        beep(keys.world, if (found) .done else .refused);
    }
    if (devices.active(.target_under_reticule, true)) {
        const under: aigeneric.Target = if (state.aim.under_reticle) |index| .at(index, null) else .none;
        const aimed = if (ai.targetValid(all, under, .{})) state.aim.under_reticle else null;
        if (aimed) |index| {
            beep(keys.world, .done);
            if (controlled) {
                current.target = current.target.retarget(all, under.index, aigeneric.Target.whole);
                _ = state.bringUp(targetWindow(&all.slots[index]), keys.multiplayer);
            }
        } else beep(keys.world, .refused);
    }

    const missiles = state.windows.status.getPtr(.missiles);
    if (devices.active(.missile_window, true)) {
        beep(keys.world, .done);
        switch (missiles.phase) {
            .shut => if (state.windows.open(.missiles, keys.multiplayer and !keys.multiplayer_ordnance)) {
                missiles.held = true;
            },
            .open => {
                missiles.held = false;
                state.windows.close(.missiles);
            },
            .opening, .closing => {},
        }
    }
    if (keys.multiplayer) return;
    for (ring_keys) |key| {
        if (!devices.active(key.action, true)) continue;
        if (state.windows.open(.missiles, keys.multiplayer)) missiles.held = true;
        const ring = &all.player_states[all.player].weapons.ring;
        const turned = ring.turn(key.turn);
        const world = keys.world orelse continue;
        if (turned) sound3d.playIn(world, null, null, all.player, .missileselect, 1, .not_reserved);
        beep(keys.world, if (turned) .done else .refused);
        if (world.sounds) |asked| ring.sayName(&state.missile_name_kept, asked);
    }
}

/// The keys that turn the missile ring, and which way each does.
const ring_keys = [_]struct { action: input.controls.Action, turn: missile_display.Turn }{
    .{ .action = .rotate_missiles_clockwise, .turn = .clockwise },
    .{ .action = .rotate_missiles_anticlockwise, .turn = .anticlockwise },
};

pub fn sampleMissileTurn(devices: *input.Devices) ?missile_display.Turn {
    var turn: ?missile_display.Turn = null;
    for (ring_keys) |key| if (devices.active(key.action, true)) {
        turn = key.turn;
    };
    return turn;
}

/// The nearest target keys, and the side each looks for.
const nearest_keys = [_]struct { action: input.controls.Action, side: gameobj.Side(i32) }{
    .{ .action = .target_nearest_enemy, .side = .hostile },
    .{ .action = .target_nearest_friendly, .side = .friendly },
};

/// The movie `PlayFostersLastStand` asks for, the Reliant's last stand, which the targeting keys
/// play from the disc's archive open (`play_bink_movie_resourced`, `0x0048C432`; `0x00502564`).
pub const fosters_last_stand_movie = "foster.bik";

/// What the targeting keys hold still while they play Foster's last stand (`0x0048C32A` to
/// `0x0048C35F`, then `0x0048C4ED` to `0x0048C51D` once it has played): the game, whose ticks and
/// script clock stop (`main.Clock.paused`), the music, the voices, the 3D voices, and the line the
/// radio says, where it says one (`speech_playing`).
///
/// Not ported, as OpenReliant's movies don't need it: the renderer's switch to 640 by 480 for the
/// movie and back, with the textures unloaded and loaded again.
pub const MovieHold = struct {
    /// Whether the radio was saying a line, which then goes on.
    speaking: bool,

    /// Holds them still. `line` plays the radio's lines (`hog_snd.commands.Commands.line`).
    pub fn begin(clock: *main.Clock, sound: *hog_snd.Sound, line: ?*cbox.Player) MovieHold {
        clock.paused = true;
        sound.pauseMusic(true);
        sound.pauseAll();
        sound3d.pause(sound, true);
        const said = line orelse return .{ .speaking = false };
        const speaking = said.playing(sound);
        if (speaking) said.pause(sound, true);
        return .{ .speaking = speaking };
    }

    pub fn end(hold: MovieHold, clock: *main.Clock, sound: *hog_snd.Sound, line: ?*cbox.Player) void {
        if (hold.speaking) if (line) |said| said.pause(sound, false);
        sound3d.pause(sound, false);
        sound.resumeAll();
        sound.pauseMusic(false);
        clock.paused = false;
    }
};

test MovieHold {
    const mss = @import("../mss.zig");
    const fat = @import("../../formats/fat.zig");
    var speaker: hog_snd.testing.Speaker = undefined;
    try speaker.init(2, null);
    const driver = speaker.mixer.driver();
    const sound = &speaker.sound;
    const bytes = comptime hog_snd.testing.bank(2);
    const v = sound.play(try fat.Bank.parse(&bytes), 1, hog_snd.loudest, hog_snd.forever, hog_snd.centre, hog_snd.own_pitch).?;
    var clock: main.Clock = .{};
    // The game and its voices stop while the movie plays, with no radio to hold.
    const hold: MovieHold = .begin(&clock, sound, null);
    try std.testing.expect(clock.paused and !hold.speaking);
    try std.testing.expectEqual(mss.Status.stopped, driver.sampleStatus(sound.voices[v].sample));
    // Then they go on.
    hold.end(&clock, sound, null);
    try std.testing.expect(!clock.paused);
    try std.testing.expectEqual(mss.Status.playing, driver.sampleStatus(sound.voices[v].sample));
}

/// The keys that step the target or its component, in the order `hud_target_keys` reads them:
/// which way each steps, and what through.
const step_keys = [_]StepKey{
    .{ .action = .next_enemy_target, .step = .next, .steps = .{ .target = .hostile }, .holds = true },
    .{ .action = .previous_enemy_target, .step = .previous, .steps = .{ .target = .hostile } },
    .{ .action = .next_subtarget, .step = .next, .steps = .subtarget },
    .{ .action = .previous_subtarget, .step = .previous, .steps = .subtarget },
    .{ .action = .next_friendly_target, .step = .next, .steps = .{ .target = .friendly } },
    .{ .action = .previous_friendly_target, .step = .previous, .steps = .{ .target = .friendly }, .stops_matching = false },
};

const StepKey = struct {
    action: input.controls.Action,
    step: input.Step,
    steps: union(enum) { target: input.Among, subtarget },
    /// Whether the target display it brings up is held open.
    holds: bool = false,
    /// Whether it stops MATCH SPEED.
    stops_matching: bool = true,
};

/// A next or previous target key: with neither form of the target display up and a target the
/// player can aim at, it brings up the target's form, held open for NEXT ENEMY TARGET alone;
/// otherwise it steps the target. Returns whether it brought the display up or found a target.
fn pickTarget(state: *State, all: *create.Objects, step: input.Step, among: input.Among, hold: bool, multiplayer: bool) bool {
    const current = all.slots[all.player].orders[0].target.resolve(all);
    const shut = state.windows.status.get(.target).phase == .shut and state.windows.status.get(.big_target).phase == .shut;
    if (shut and ai.targetValid(all, current, .{})) {
        const window = targetWindow(&all.slots[@intCast(current.index)]);
        if (state.windows.open(window, multiplayer) and hold) state.windows.status.getPtr(window).held = true;
        return true;
    }
    return input.cycleTarget(state, all, step, among, multiplayer);
}

/// Whether the player's `target` lists components and isn't friendly, which a subtarget key needs
/// to find one.
fn listsComponents(all: *const create.Objects, target: aigeneric.Target) bool {
    const index = target.slotIn(all) orelse return false;
    const object = &all.slots[index].object;
    return object.flags.components and object.side != .friendly;
}

/// The nearest ship to the player's on `side` within `pick_reach`, for the nearest target keys:
/// neither exploding nor, for a hostile one, cloaked.
fn nearest(all: *const create.Objects, side: gameobj.Side(i32)) ?usize {
    const from = all.slots[all.player].drawn.position;
    var best = pick_reach;
    var found: ?usize = null;
    for (all.slots[0..all.count], 0..) |*slot, index| {
        const object = &slot.object;
        if (index == all.player or object.type.base() == .stand_in or object.side != side) continue;
        if (object.flags.exploding or (side == .hostile and object.flags.cloaked)) continue;
        const apart = math.distance(from, slot.drawn.position);
        if (apart < best) {
            best = apart;
            found = index;
        }
    }
    return found;
}

/// A mission of a player on Player Control, for the targeting's tests.
const TargetingTest = struct {
    mission: gameobj.testing.Mission,
    devices: input.Devices = .{},
    state: State = .{},

    fn init(test_: *TargetingTest) !void {
        test_.* = .{ .mission = undefined };
        try test_.mission.init(std.testing.allocator);
        const player = try test_.mission.add(.of(.predator), @splat(0));
        try std.testing.expect(try aigeneric.push(test_.mission.orders(), player, .player_control, .none));
    }

    fn deinit(test_: *TargetingTest) void {
        test_.mission.deinit();
    }

    /// A ship of `ship_type` at `at` that the player can aim at.
    fn add(test_: *TargetingTest, ship_type: gameobj.Type, at: Vector) !u16 {
        const index = try test_.mission.add(ship_type, at);
        test_.mission.slot(index).object.flags.targetable = true;
        return index;
    }

    fn keys(test_: *TargetingTest) Keys {
        return .{
            .devices = &test_.devices,
            .player = &test_.mission.player,
            .all = test_.mission.objects,
            .last_view = .cockpit,
            .multiplayer = false,
        };
    }

    /// Presses `action`'s key, with its modifier, for one reading of the targeting keys, with what
    /// was under the reticle in the scene as `sight` drew it.
    fn tap(test_: *TargetingTest, action: input.controls.Action, sight: ?Sight) void {
        const keyboard = &test_.devices.keyboard;
        const bound = input.controls.binding(action);
        const modifier: ?u8 = switch (bound.modifier) {
            .shift => input.scan.left_shift,
            .control => input.scan.left_control,
            .alt => input.scan.left_alt,
            else => null,
        };
        keyboard.down[bound.key] = true;
        if (modifier) |held| keyboard.down[held] = true;
        test_.state.aim.under_reticle = if (sight) |drawn| underReticle(test_.mission.objects, .{ .sight = drawn, .scale = 1 }) else null;
        targetKeys(&test_.state, test_.keys());
        keyboard.down[bound.key] = false;
        if (modifier) |held| keyboard.down[held] = false;
        keyboard.read();
    }

    fn phase(test_: *TargetingTest, window: windows.Window) windows.Phase {
        return test_.state.windows.status.get(window).phase;
    }
};

/// A camera at the origin looking along Z at a screen of 640 by 480.
fn testSight() Sight {
    return .{ .place = .{}, .projection = .init(640, 480, .{ 0, 0, 1, 1 }, .{ 1, 1 }) };
}

test Sight {
    const sight = testSight();
    try std.testing.expectEqual([2]i32{ 639, 479 }, sight.last());
    try std.testing.expect(sight.onScreen(.{ 0, 0 }));
    try std.testing.expect(sight.onScreen(.{ 639, 479 }));
    try std.testing.expect(!sight.onScreen(.{ 640, 0 }));
    try std.testing.expect(!sight.onScreen(.{ -1, 5 }));
    try std.testing.expectEqual([2]i32{ 320, 240 }, sight.middle());
    // Straight ahead falls on the middle.
    try std.testing.expectEqual(sight.middle(), sight.pixel(sight.view(.{ 0, 0, 1000 })).?);
}

test "State.gameFrame" {
    var t: TargetingTest = undefined;
    try t.init();
    defer t.deinit();
    const all = t.mission.objects;
    const sabre = try t.add(.of(.sabre), .{ 0, 0, 5000 });
    all.slots[all.player].orders[0].target = .at(all, sabre, null);
    t.mission.clock.frame_duration = 1;
    _ = t.state.windows.open(.damage, false);
    t.state.messages.add("gone", t.mission.clock.frame_start - Messages.shown_for - 1);
    var ready: Readiness = .{ .jump = .newly };
    // In any view, the message line whose time is up goes, the display follows the player's
    // target, and the windows move on and play their sounds.
    t.state.beginGameFrame(t.mission.world(), &ready);
    t.state.finishGameFrame(t.mission.world());
    try std.testing.expectEqual(0, t.state.messages.count);
    try std.testing.expectEqual(sabre, t.state.target.?.slot);
    try std.testing.expectEqual(1, t.state.windows.status.get(.damage).progress);
    try std.testing.expectEqual(0, t.state.windows.beeps.slice().len);
    // The jump prompt comes up only in the view ahead.
    try std.testing.expectEqual(.newly, ready.jump);
    t.mission.player.viewing.last = .cockpit;
    t.state.beginGameFrame(t.mission.world(), &ready);
    t.state.finishGameFrame(t.mission.world());
    try std.testing.expectEqual(.shown, ready.jump);
    try std.testing.expectEqual(1, t.state.events.prompts.count);
}

test "State.zoomRadar" {
    var t: TargetingTest = undefined;
    try t.init();
    defer t.deinit();
    t.mission.player.viewing.last = .cockpit;
    try std.testing.expect(nextRadarRange(&t.state, .cockpit, 0));
    // The rings step on in the view ahead, and stand still in the others.
    t.state.zoomRadar(t.mission.world());
    try std.testing.expectEqual(Radar.first_rings - 1, t.state.radar_rings);
    t.mission.player.viewing.last = .chase;
    t.state.zoomRadar(t.mission.world());
    try std.testing.expectEqual(Radar.first_rings - 1, t.state.radar_rings);
}

test "the display follows the player's target" {
    var t: TargetingTest = undefined;
    try t.init();
    defer t.deinit();
    const all = t.mission.objects;
    const sabre = try t.add(.of(.sabre), .{ 0, 0, 5000 });
    const reliant = try t.add(.of(.reliant), .{ 0, 0, 90000 });

    // With no target, nothing is drawn.
    t.state.followTarget(all, false);
    try std.testing.expectEqual(null, t.state.target);

    // A fighter comes up in the target display's small form, held open.
    input.setPlayerTarget(&t.state, all, @intCast(sabre), -1, false);
    try std.testing.expectEqual(sabre, t.state.target.?.slot);
    try std.testing.expectEqual(.opening, t.phase(.target));
    try std.testing.expect(t.state.windows.status.get(.target).held);

    // A capital ship in the large one, which closes the small.
    input.setPlayerTarget(&t.state, all, @intCast(reliant), -1, false);
    try std.testing.expectEqual(.closing, t.phase(.target));
    try std.testing.expectEqual(.opening, t.phase(.big_target));

    // A friendly ship cloaked is drawn, outside a multiplayer game.
    all.slots[reliant].object.flags.cloaked = true;
    t.state.followTarget(all, false);
    try std.testing.expectEqual(reliant, t.state.target.?.slot);
    t.state.followTarget(all, true);
    try std.testing.expectEqual(null, t.state.target);

    // One the player can no longer aim at is still shown, but not drawn; none closes the display.
    all.slots[reliant].object.flags.cloaked = false;
    all.slots[reliant].object.flags.exploding = true;
    t.state.followTarget(all, false);
    try std.testing.expectEqual(@as(i32, reliant), t.state.shown.index);
    try std.testing.expectEqual(null, t.state.target);
    input.setPlayerTarget(&t.state, all, -1, -1, false);
    try std.testing.expectEqual(.closing, t.phase(.big_target));
}

test targetKeys {
    var t: TargetingTest = undefined;
    try t.init();
    defer t.deinit();
    const all = t.mission.objects;
    const near = try t.add(.of(.sabre), .{ 3000, 0, 5000 });
    const ahead = try t.add(.of(.sabre), .{ 0, 0, 20000 });
    const friend = try t.add(.of(.reliant), .{ 0, 40000, 0 });
    _ = try t.add(.of(.sabre), .{ 0, 0, 700000 });
    const bomber = try t.add(.of(.kamov), .{ 0, 0, -50000 });
    const current = &all.slots[all.player].orders[0].target;

    // The nearest enemy, from the cockpit.
    t.tap(.target_nearest_enemy, null);
    try std.testing.expectEqual(@as(i32, near), current.resolve(all).index);
    try std.testing.expectEqual(.opening, t.phase(.target));

    // With the display up, the next enemy target steps on, past the friend, the Kamov and the
    // Sabre out of reach, and round; and stops MATCH SPEED.
    t.mission.objects.player_states[t.mission.objects.player].controls.matching_speed = true;
    t.tap(.next_enemy_target, null);
    try std.testing.expectEqual(@as(i32, ahead), current.resolve(all).index);
    try std.testing.expect(!t.mission.objects.player_states[t.mission.objects.player].controls.matching_speed);
    t.tap(.next_enemy_target, null);
    try std.testing.expectEqual(@as(i32, bomber), current.resolve(all).index);
    t.tap(.previous_enemy_target, null);
    try std.testing.expectEqual(@as(i32, ahead), current.resolve(all).index);

    // With it shut, the key brings it up rather than stepping.
    t.state.windows = .{};
    t.tap(.next_enemy_target, null);
    try std.testing.expectEqual(@as(i32, ahead), current.resolve(all).index);
    try std.testing.expectEqual(.opening, t.phase(.target));

    // The nearest friend comes up in the large form.
    t.tap(.target_nearest_friendly, null);
    try std.testing.expectEqual(@as(i32, friend), current.resolve(all).index);
    try std.testing.expectEqual(.opening, t.phase(.big_target));

    // TARGET TORPEDO finds the Kamov.
    t.tap(.target_torpedo, null);
    try std.testing.expectEqual(@as(i32, bomber), current.resolve(all).index);

    // The Sabre dead ahead stands under the reticle; the near one stands off to the side.
    t.tap(.target_under_reticule, testSight());
    try std.testing.expectEqual(ahead, t.state.aim.under_reticle.?);
    try std.testing.expectEqual(@as(i32, ahead), current.resolve(all).index);

    // Stepping from a lone target that the player cannot aim at leaves none.
    for ([_]u16{ near, ahead, bomber }) |index| all.slots[index].object.flags.exploding = true;
    t.tap(.next_enemy_target, null);
    try std.testing.expectEqual(-1, current.resolve(all).index);
    try std.testing.expectEqual(null, t.state.target);
}

test Flash {
    // The slow flash is lit for its first 50 ticks, dark to 100, and past that starts again dark.
    var ticks: i32 = 0;
    try std.testing.expect(Flash.slow.step(&ticks, 49));
    try std.testing.expect(!Flash.slow.step(&ticks, 1));
    try std.testing.expect(!Flash.slow.step(&ticks, 50));
    try std.testing.expectEqual(100, ticks);
    try std.testing.expect(!Flash.slow.step(&ticks, 1));
    try std.testing.expectEqual(0, ticks);
    try std.testing.expect(Flash.slow.step(&ticks, 1));
    // The fast one runs at twice the pace.
    ticks = 24;
    try std.testing.expect(!Flash.fast.step(&ticks, 1));
}

test Icons {
    var state: State = .{};
    var drawing: Drawing = .{};
    const icons = &state.icons;
    // Off, an icon is dark; on, it is lit and its count stands still.
    try std.testing.expect(!drawing.iconLit(icons, .ecm, 10));
    state.showIcon(.ecm, .on);
    drawing.takeUp(&state);
    try std.testing.expect(drawing.iconLit(icons, .ecm, 10));
    try std.testing.expectEqual(0, drawing.icon_ticks[2]);
    // Flashing, it is lit to 50 and dark to 100, and what runs past 100 carries over, lit.
    state.showIcon(.ecm, .flash);
    drawing.takeUp(&state);
    try std.testing.expect(drawing.iconLit(icons, .ecm, 49));
    try std.testing.expect(!drawing.iconLit(icons, .ecm, 1));
    try std.testing.expect(drawing.iconLit(icons, .ecm, 60));
    try std.testing.expectEqual(10, drawing.icon_ticks[2]);
    // Setting it again starts the flash over, once drawing takes it up.
    state.showIcon(.ecm, .flash);
    try std.testing.expectEqual(10, drawing.icon_ticks[2]);
    drawing.takeUp(&state);
    try std.testing.expectEqual(0, drawing.icon_ticks[2]);
    try std.testing.expectEqual(.flash, icons.stateOf(.ecm));
    // Past the table, an icon is left alone, and off.
    state.showIcon(@fromBackingInt(25), .on);
    try std.testing.expect(!drawing.iconLit(icons, @fromBackingInt(25), 1));
    try std.testing.expectEqual(.off, icons.stateOf(@fromBackingInt(25)));
}

test Charge {
    // Each device starts carried, off and full, and its bar is then about 32 pixels long.
    for (std.enums.values(Device)) |kind| {
        const charge: Charge = .full(kind);
        try std.testing.expectEqual(.off, charge.setting);
        try std.testing.expectEqual(32, chargeBar(charge, kind));
        try std.testing.expectEqual(1, charge.share(kind));
    }
    // On, the spectral shields spend six ticks a tick, so ten seconds run them dry.
    var shields: Charge = .full(.spectral_shields);
    shields.setting = .on;
    try std.testing.expect(!shields.run(.spectral_shields, 999));
    try std.testing.expectEqual(6, shields.ticks);
    try std.testing.expect(shields.run(.spectral_shields, 2));
    try std.testing.expectEqual(0, shields.ticks);
    try std.testing.expectEqual(0, chargeBar(shields, .spectral_shields));
    try std.testing.expectEqual(0, shields.share(.spectral_shields));
    // Off, a device charges a tick a tick and stops at full.
    shields.setting = .off;
    try std.testing.expect(!shields.run(.spectral_shields, 7000));
    try std.testing.expectEqual(6000, shields.ticks);
    // A device the ship does not carry neither charges nor drains.
    var absent: Charge = .{ .setting = .absent, .ticks = 5 };
    try std.testing.expect(!absent.run(.ecm, 100));
    try std.testing.expectEqual(5, absent.ticks);
}

test "a shape whose rows run out early draws nothing, without an error" {
    const gpa = std.testing.allocator;
    const file = try spr.testing.paletteAndShape(gpa);
    defer gpa.free(file);
    // The shape's last row is cut short, as in a broken set from a mod.
    var art: Art = try .init(gpa, try .parse(file[0 .. file.len - 2]), null, null);
    defer art.deinit(gpa);
    var recorder: device.testing.Recorder = .{ .gpa = gpa };
    defer recorder.deinit();
    for (0..2) |_| try drawShape(&art, gpa, recorder.interface(), 1, .{ 10, 10 }, untinted, 1);
    try std.testing.expectEqual(0, recorder.draws.items.len);
    // The same shape, whole, draws.
    var good: Art = try .init(gpa, try .parse(file), null, null);
    defer good.deinit(gpa);
    try drawShape(&good, gpa, recorder.interface(), 1, .{ 10, 10 }, untinted, 1);
    try std.testing.expectEqual(1, recorder.draws.items.len);
}

test "drawLights notes the lights it lights" {
    const gpa = std.testing.allocator;
    const bytes = try spr.testing.paletteAndShape(gpa);
    defer gpa.free(bytes);
    var art: Art = try .init(gpa, try .parse(bytes), null, null);
    defer art.deinit(gpa);
    var recorder: device.testing.Recorder = .{ .gpa = gpa };
    defer recorder.deinit();
    const pen = testing.pen(&art, gpa, recorder.interface());
    var drawing: Drawing = .{};
    // The lock warning is lit for the first 50 ticks of its flash, and the ECM's light steady.
    const shown: Lit = .{ .enemy_lock = true, .ecm = true };
    try drawing.drawLights(&ship_devices.full, pen, shown, 10);
    try std.testing.expectEqual(shown, drawing.flashes.lights);
    // Past them, the warning is dark, though it keeps its place.
    try drawing.drawLights(&ship_devices.full, pen, shown, 50);
    try std.testing.expectEqual(Lit{ .ecm = true }, drawing.flashes.lights);
}

test "the lights hold as hud_draw tests them" {
    var state: State = .{};
    var pilot: players.State = .{};
    var drawing: Drawing = .{};
    var object: gameobj.GameObject = std.mem.zeroes(gameobj.GameObject);
    // A ship that carries every device but has none on shows only its cloak.
    try std.testing.expectEqual(Lit{ .cloak = true }, drawing.lit(&state, &object, &pilot, false, 1));
    // ... and not even that in a multiplayer game.
    try std.testing.expectEqual(Lit{}, drawing.lit(&state, &object, &pilot, true, 1));

    // Blind fire, carried and on, shows while the guns are not all firing.
    state.blind_fire_fitted = true;
    try std.testing.expect(drawing.lit(&state, &object, &pilot, true, 1).blind_fire);
    object.gun_mode.all = true;
    try std.testing.expect(!drawing.lit(&state, &object, &pilot, true, 1).blind_fire);

    // A missile homing on the ship takes the lock warning's place.
    state.enemy_lock = true;
    try std.testing.expect(drawing.lit(&state, &object, &pilot, true, 1).enemy_lock);
    object.missile_homing = 1;
    const both = drawing.lit(&state, &object, &pilot, true, 1);
    try std.testing.expect(!both.enemy_lock and both.missile_incoming);

    // The spectral shields show only while on; an icon lights the ECM's light without it.
    pilot.charges.getPtr(.spectral_shields).setting = .on;
    try std.testing.expect(drawing.lit(&state, &object, &pilot, true, 1).spectral_shields);
    try std.testing.expect(!drawing.lit(&state, &object, &pilot, true, 1).ecm);
    state.showIcon(.ecm, .on);
    try std.testing.expect(drawing.lit(&state, &object, &pilot, true, 1).ecm);

    pilot.membership = .{ .joined = .{ .generation = 1, .smart_targeting = true } };
    try std.testing.expect(drawing.lit(&state, &object, &pilot, true, 1).smart_targeting);
    state.smart_targeting = true;
    pilot.membership.joined.smart_targeting = false;
    try std.testing.expect(!state.lightsShown(&object, &pilot, true).smart_targeting);
}

test "an icon flashes only as it is asked for" {
    // `hud_draw` asks for the smart targeting icon only while smart targeting is off.
    var state: State = .{};
    var drawing: Drawing = .{};
    const object: gameobj.GameObject = std.mem.zeroes(gameobj.GameObject);
    state.showIcon(.smart_targeting, .flash);
    state.smart_targeting = true;
    _ = drawing.lit(&state, &object, &.{}, false, 30);
    try std.testing.expectEqual(0, drawing.icon_ticks[4]);
    state.smart_targeting = false;
    _ = drawing.lit(&state, &object, &.{}, false, 30);
    try std.testing.expectEqual(30, drawing.icon_ticks[4]);
}

test "the countermeasures readout flashes with its icon" {
    var state: State = .{};
    var drawing: Drawing = .{};
    try std.testing.expect(drawing.shows(&state, .coil, 10));
    state.showIcon(.countermeasures, .flash);
    try std.testing.expect(drawing.shows(&state, .coil, 49));
    try std.testing.expect(!drawing.shows(&state, .coil, 1));
    // The other readouts have no icon.
    try std.testing.expect(drawing.shows(&state, .fuel, 1));
}

test "the jump prompt waits a frame, and a warp comes first" {
    var state: State = .{};
    var drawing: Drawing = .{ .prompt_ticks = 70 };
    var ready: Readiness = .{ .jump = .newly, .warp = .newly };
    // Newly ready, it isn't drawn.
    try std.testing.expectEqual(null, drawing.jumpPrompt(&state, &ready, 10));
    // The game brings up the warp's prompt; the jump waits its turn.
    state.readyPrompt(&ready);
    try std.testing.expectEqual(.shown, ready.warp);
    try std.testing.expectEqual(.newly, ready.jump);
    // The first frame drawn after that starts its flash and draws nothing.
    try std.testing.expectEqual(null, drawing.jumpPrompt(&state, &ready, 10));
    try std.testing.expectEqual(0, drawing.prompt_ticks);
    // Then the warp's shape flashes.
    try std.testing.expectEqual(JumpPrompt.warp_shape, drawing.jumpPrompt(&state, &ready, 10));
    try std.testing.expectEqual(null, drawing.jumpPrompt(&state, &ready, 40));
    // With the warp taken, the jump comes up.
    ready.warp = .no;
    state.readyPrompt(&ready);
    try std.testing.expectEqual(.shown, ready.jump);
    try std.testing.expectEqual(null, drawing.jumpPrompt(&state, &ready, 10));
    try std.testing.expectEqual(JumpPrompt.jump_shape, drawing.jumpPrompt(&state, &ready, 10));
    // Shown already, it doesn't come up again.
    const prompts = state.events.prompts;
    state.readyPrompt(&ready);
    try std.testing.expectEqual(prompts, state.events.prompts);
}

test "the scanner moves on once 25 ticks have passed" {
    var state: State = .{};
    var drawing: Drawing = .{};
    // It moves on at the first tick past the one it waits for, so a frame lasts 26 ticks.
    var frames: [7]u8 = undefined;
    for (&frames, 0..) |*frame, step| frame.* = drawing.scannerFrame(@intCast(1 + step * (scanner_step + 1)));
    try std.testing.expectEqualSlices(u8, &.{ 1, 2, 3, 4, 0, 1, 2 }, &frames);
    try std.testing.expectEqual(2, drawing.scannerFrame(drawing.scanner_next));
    try std.testing.expectEqual(3, drawing.scannerFrame(drawing.scanner_next + 1));
    // The `Scanner` command starts it from its first frame, once drawing takes that up.
    state.restartScanner();
    drawing.takeUp(&state);
    try std.testing.expectEqual(1, drawing.scannerFrame(1));
}

/// The quadrants of a ship that armour hits have worn, which the ship status indicator flashes
/// (`ShipStatus.Shown.hits`).
pub const Hits = std.EnumSet(collision.Quadrant);

/// The armour hits on each quadrant of a ship (`object_armor_damage`), as the game counts them for
/// the ship status indicator (`State.events`): `ship_status_hits` (`0x00563160`) for the player's
/// own ship and `target_status_hits` (`0x005635D4`) for its target, which the game keeps as the
/// quadrants hit since the indicator last drew each.
pub const HitCounts = std.EnumArray(collision.Quadrant, Event);

/// The hits of each quadrant drawing has taken up (`Drawing`).
pub const HitsSeen = std.EnumArray(collision.Quadrant, Event.Seen);

/// The hits on a ship the ship status indicator hasn't drawn yet: those the game counted past those
/// drawing has taken up.
pub const NewHits = struct {
    counts: *const HitCounts,
    seen: *HitsSeen,

    /// The quadrants hit since the indicator last drew them, which it now has.
    fn take(new: NewHits) Hits {
        var taken: Hits = .empty;
        for (std.enums.values(collision.Quadrant)) |quadrant| {
            if (new.seen.getPtr(quadrant).takeUp(new.counts.get(quadrant))) taken.insert(quadrant);
        }
        return taken;
    }
};

/// The ship status indicator (`hud_ship_status`, `0x00489350`): a ship's schematic, with the
/// quadrants hits have worn flashing on it, and round it its shields and its armour as two rings of
/// four arcs, the shields outside. Mode 0 draws the player's own ship, which `hud_draw` places 0.3
/// of the way across, at the foot of the screen, 2 right and 44 up; mode 1 the target, in the
/// target display's small form ([`hud/target_display.zig`](hud/target_display.zig)), turned to
/// face the player: its arcs mirrored across, left for right.
pub const ShipStatus = struct {
    pub const offset: [2]i32 = .{ 2, -44 };
    pub const across: f32 = 0.3;
    pub const down: f32 = 1;

    /// Whose ship `hud_ship_status` draws, its mode.
    pub const Mode = enum(u1) { player = 0, target = 1 };

    /// The levels an arc has shapes for, one a level: a full arc's five.
    pub const arc_levels = 5;

    /// One arc of a ring: where it hangs from the point, and the shape a level of 0 would be, each
    /// level above it drawing the shape one before, `arc_levels` shapes an arc.
    pub const Arc = struct {
        offset: [2]i32,
        base: u16,

        /// **Fix:** armour or shields above the stock maximum fill the arc. Each arc has
        /// five sprites (hud_ship_status, 0x00489350). Further indices select unrelated art.
        fn shape(arc: Arc, drawn: i32) ?u16 {
            if (drawn <= 0) return null;
            return arc.base - @as(u16, @intCast(@min(drawn, arc_levels)));
        }
    };

    /// Where a mode draws each part from the indicator's point: the schematic, the hits on it, and
    /// the shields' and the armour's arcs, each in the order of the quadrants
    /// (`collision.Quadrant`): left, right, fore and aft.
    pub const Layout = struct {
        schematic: [2]i32,
        hits: [2]i32,
        shields: [4]Arc,
        armor: [4]Arc,
    };

    pub const layouts: std.EnumArray(Mode, Layout) = .init(.{
        .player = .{
            .schematic = .{ -0x22, -0x1B },
            .hits = .{ -0x22, -0x1B },
            .shields = .{
                .{ .offset = .{ -0x2D, -0x14 }, .base = 0xAD },
                .{ .offset = .{ 0x1F, -0x14 }, .base = 0xA3 },
                .{ .offset = .{ -0x17, -0x1F }, .base = 0x9E },
                .{ .offset = .{ -0x22, 0x19 }, .base = 0xA8 },
            },
            .armor = .{
                .{ .offset = .{ -0x27, -0x12 }, .base = 0x99 },
                .{ .offset = .{ 0x1B, -0x12 }, .base = 0x8F },
                .{ .offset = .{ -0x15, -0x1C }, .base = 0x8A },
                .{ .offset = .{ -0x1D, 0x16 }, .base = 0x94 },
            },
        },
        .target = .{
            .schematic = .{ -0x1C, -0x1A },
            .hits = .{ -0x1E, -0x1B },
            .shields = .{
                .{ .offset = .{ -0x26, -0x14 }, .base = 0xA3 },
                .{ .offset = .{ 0x23, -0x14 }, .base = 0xAD },
                .{ .offset = .{ -0x18, -0x1F }, .base = 0x9E },
                .{ .offset = .{ -0x13, 0x19 }, .base = 0xA8 },
            },
            .armor = .{
                .{ .offset = .{ -0x20, -0x12 }, .base = 0x8F },
                .{ .offset = .{ 0x1F, -0x12 }, .base = 0x99 },
                .{ .offset = .{ -0x15, -0x1C }, .base = 0x8A },
                .{ .offset = .{ -0xF, 0x16 }, .base = 0x94 },
            },
        },
    });

    /// The arcs for what SHIELD BALANCING has shifted beyond the fore and aft shields
    /// (`gameobj.ShieldReserves`), outside the top arc and the foot arc. `hud_ship_status` draws
    /// them for the player's own ship only, each by its reserve as `level` works it out.
    pub const reserve_arcs = struct {
        pub const fore: Arc = .{ .offset = .{ -0x1A, -0x24 }, .base = 0xB2 };
        pub const aft: Arc = .{ .offset = .{ -0x26, 0x1D }, .base = 0xB7 };
    };

    /// What `hud_ship_status` draws of a ship, worked out from it whole, so that the target display
    /// can close with it.
    pub const Shown = struct {
        /// The ship's schematic, where its type has one and the mode draws it.
        schematic: ?TypeArt = null,
        /// Whether the schematic is drawn mirrored across, and whether the hits on it are.
        schematic_mirrored: bool = false,
        hits_mirrored: bool = false,
        /// The quadrants that flash on the schematic, shapes 1 to 4 of it.
        hits: Hits = .empty,
        /// The arcs' levels, or null for a type with none.
        rings: ?Rings = null,
        /// For the player's own ship, the levels of what SHIELD BALANCING shifted fore and aft.
        reserves: ?[2]i32 = null,
    };

    /// The levels of the arcs of the two rings, in the quadrants' order.
    pub const Rings = struct {
        shields: [4]i32,
        armor: [4]i32,
    };

    /// How much of an arc is drawn: the quadrant's value over the ship's shield power, for a
    /// shield, or its armour class, for the armour, cut down to a whole number, less one, in the
    /// game's 32-bit arithmetic. An arc of 0 or less is not drawn. A ship with neither has no arcs
    /// of that kind; the game divides by zero anyway.
    pub fn level(value: f32, per_arc: i32) i32 {
        if (per_arc == 0) return 0;
        const share = value / @as(f32, @floatFromInt(per_arc));
        return std.math.lossyCast(i32, share) -% 1;
    }

    /// The rings of the ship of `slot`, or null for a comms relay or a deathmatch beacon, which
    /// have none. The armour of an invulnerable ship shows at least two arcs of its five, each
    /// level `(2 * level + 6) / 3`.
    pub fn rings(slot: *const create.Slot) ?Rings {
        const object = &slot.object;
        if (object.type.base() == .comms_relay or object.type.base() == .dm_beacon) return null;
        const combat = slot.combat orelse return null;
        var found: Rings = undefined;
        const invulnerable = object.invulnerable == .full or object.invulnerable == .player_can_hit;
        for (&found.shields, &found.armor, object.shields.values(), object.armor.values()) |*shield, *armor, has, left| {
            shield.* = level(has, combat.shield_power);
            armor.* = level(left, combat.armor_class);
            if (invulnerable) armor.* = @divTrunc(2 *% armor.* +% 6, 3);
        }
        return found;
    }

    /// The rings of the player's ship of `slot` (`rings`), and the levels of what SHIELD BALANCING
    /// has shifted fore and aft of it (`reserves`), which mode 0 draws outside them; both null for
    /// a ship without rings.
    pub fn playerRings(slot: *const create.Slot, reserves: gameobj.ShieldReserves) struct { ?Rings, ?[2]i32 } {
        const found = rings(slot) orelse return .{ null, null };
        const combat = slot.combat orelse return .{ found, null };
        return .{ found, .{ level(reserves.fore, combat.shield_power), level(reserves.aft, combat.shield_power) } };
    }

    /// Mode 0 for the player's ship of `slot`, in mission `mission`: its schematic, the new hits it
    /// takes up (`hits`) for a type the target display shows in its small form, its rings, and
    /// what SHIELD BALANCING has shifted. Where the player's wing flies Kamovs, `kamov_wing`, a
    /// Kamov's schematic is drawn mirrored across, but not its hits (`0x004895BE`, `0x00489600`).
    pub fn ofPlayer(slot: *const create.Slot, kamov_wing: bool, hits: NewHits, reserves: gameobj.ShieldReserves) Shown {
        const found, const shifted = playerRings(slot, reserves);
        var shown: Shown = .{ .rings = found, .reserves = shifted };
        const loaded = slot.type orelse return shown;
        shown.schematic = loaded.schematic orelse return shown;
        shown.schematic_mirrored = kamov_wing and slot.object.type.base() == .kamov;
        const small = if (slot.combat) |combat| combat.display == .small else false;
        if (small) shown.hits = hits.take();
        return shown;
    }

    /// Mode 1 for the target of `slot`: for a type the target display shows in its small form, its
    /// schematic, turned to face the player unless the type is hostile, and the new hits it takes
    /// up (`hits`), which a comms relay or a deathmatch beacon turned about leaves; then its rings.
    pub fn ofTarget(slot: *const create.Slot, hits: NewHits) Shown {
        var shown: Shown = .{ .rings = rings(slot) };
        const combat = slot.combat orelse return shown;
        if (combat.display != .small) return shown;
        const loaded = slot.type orelse return shown;
        shown.schematic = loaded.schematic orelse return shown;
        const mirrored = combat.side != .hostile;
        shown.schematic_mirrored = mirrored;
        shown.hits_mirrored = mirrored;
        if (!mirrored or shown.rings != null) shown.hits = hits.take();
        return shown;
    }

    /// Draws what `shown` holds in `mode`, from `point`, at the pen's size and cut to `clip`; the
    /// schematic and its hits shaken as the pen shakes, the arcs still.
    ///
    /// **Fix:** while shaken, the game draws the player's own schematic two pixels left and two
    /// down of where it draws it still, apart from its hits. OpenReliant keeps it in place.
    pub fn draw(shown: Shown, mode: Mode, pen: Pen, point: [2]i32, clip: ?Clip) Error!void {
        const layout = layouts.get(mode);
        if (shown.schematic) |schematic| {
            const own = pen.drawing(schematic);
            const how: Draw = .{ .mirror = .{ .across = shown.schematic_mirrored }, .clip = clip, .shake = pen.shake };
            try own.shapeWith(0, pen.moved(point, layout.schematic), how);
            var hits = shown.hits.iterator();
            var hit_how = how;
            hit_how.mirror.across = shown.hits_mirrored;
            while (hits.next()) |quadrant| {
                try own.shapeWith(@as(usize, @backingInt(quadrant)) + 1, pen.moved(point, layout.hits), hit_how);
            }
        }
        const found = shown.rings orelse return;
        const how: Draw = .{ .mirror = .{ .across = mode == .target }, .clip = clip };
        for (layout.shields, found.shields) |arc, drawn| try drawArc(pen, arc, drawn, point, how);
        if (shown.reserves) |shifted| {
            try drawArc(pen, reserve_arcs.fore, shifted[0], point, how);
            try drawArc(pen, reserve_arcs.aft, shifted[1], point, how);
        }
        for (layout.armor, found.armor) |arc, drawn| try drawArc(pen, arc, drawn, point, how);
    }

    /// An arc drawn `drawn` shapes from its base, if any of it is.
    fn drawArc(pen: Pen, arc: Arc, drawn: i32, point: [2]i32, how: Draw) Error!void {
        const shape = arc.shape(drawn) orelse return;
        try pen.shapeWith(shape, pen.moved(point, arc.offset), how);
    }
};

test ShipStatus {
    // A ship is created with 6 times its shield power, less one, in each quadrant: four arcs of
    // the five, which is what a quadrant keeps until its shield charges the rest of the way.
    try std.testing.expectEqual(4, ShipStatus.level(6 * 3 - 1, 3));
    try std.testing.expectEqual(5, ShipStatus.level(6 * 3, 3));
    // Down to under twice the power, none are left.
    try std.testing.expectEqual(0, ShipStatus.level(5, 3));
    // The share is cut toward zero rather than rounded, and stops at the largest `int`.
    try std.testing.expectEqual(1, ShipStatus.level(2.99 * 3, 3));
    try std.testing.expectEqual(0, ShipStatus.level(10, 0));
    try std.testing.expectEqual(std.math.maxInt(i32) - 1, ShipStatus.level(3e9, 1));

    // In both modes, the armour's arcs are shapes 0x85 to 0x98 and the shields' 0x99 to 0xAC,
    // five an arc, each arc's following on from the last's.
    for (std.enums.values(ShipStatus.Mode)) |mode| {
        const layout = ShipStatus.layouts.get(mode);
        var shapes: [8 * 5]u16 = undefined;
        var at: usize = 0;
        for (layout.armor ++ layout.shields) |arc| {
            try std.testing.expectEqual(null, arc.shape(0));
            try std.testing.expectEqual(arc.shape(ShipStatus.arc_levels), arc.shape(std.math.maxInt(i32)));
            for (1..6) |l| {
                shapes[at] = arc.shape(@intCast(l)).?;
                at += 1;
            }
        }
        std.mem.sort(u16, &shapes, {}, std.sort.asc(u16));
        for (shapes, 0..) |shape, i| try std.testing.expectEqual(0x85 + i, shape);
    }
    // The target faces the player: its left arcs are the player's right ones, on its left.
    const player = ShipStatus.layouts.get(.player);
    const target = ShipStatus.layouts.get(.target);
    try std.testing.expectEqual(player.shields[1].base, target.shields[0].base);
    try std.testing.expect(target.shields[0].offset[0] < 0 and target.armor[0].offset[0] < 0);

    // The shifted shields' arcs follow on from those: a full reserve, five times the shield
    // power, draws four of the five, 0xAE to 0xB1 fore and 0xB3 to 0xB6 aft.
    try std.testing.expectEqual(4, ShipStatus.level(5 * 3, 3));
    try std.testing.expectEqual(0xAE, ShipStatus.reserve_arcs.fore.base - 4);
    try std.testing.expectEqual(0xB3, ShipStatus.reserve_arcs.aft.base - 4);
}

test "what the instruments show, worked out without drawing" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const slot = mission.slot(try mission.add(.of(.sabre), @splat(0)));
    const combat = slot.combat.?;
    // The cluster: half throttle at a quarter of the top speed, the guns half charged.
    slot.object.throttle = 0.5;
    slot.object.speed = slot.flight.?.max_speed / 4;
    slot.object.gun_charge = combat.gun_energy / 2;
    const gauges = Cluster.Gauges.of(slot).?;
    try std.testing.expectEqual(0.5, gauges.chargeShare());
    try std.testing.expectEqual([2]i32{ round(slot.flight.?.max_speed / 2), round(slot.flight.?.max_speed / 4) }, gauges.figures());
    // The throttle's marker shows as bright as three times the gap, and not once the gap is small.
    try std.testing.expectApproxEqAbs(0.75, Cluster.throttleBrightness(0.5, 0.25).?, 1e-6);
    try std.testing.expectEqual(null, Cluster.throttleBrightness(0.5, 0.49));
    // A ship without its figures shows no instruments.
    var bare: create.Slot = .{ .object = slot.object };
    try std.testing.expectEqual(null, Cluster.Gauges.of(&bare));
    // The readouts.
    slot.object.afterburner_fuel = 3 * main.ticks_per_second + 1;
    var player: input.Player = .{};
    player.kills.count = 4;
    try std.testing.expectEqual(3, Readout.fuel.value(mission.objects, &player));
    try std.testing.expectEqual(4, Readout.skull.value(mission.objects, &player));
    // The view's name in a view the display names, and none in the view ahead.
    try std.testing.expectEqual(null, viewName(.cockpit));
    try std.testing.expectEqual(camera.View.chase.name(), viewName(.chase));
    // The caption's letters typed so far, with the cursor until the whole date shows.
    const typing: Caption.Typing = .{ .shown = 2 };
    const shows, const with_cursor = typing.showing("abc");
    try std.testing.expectEqualStrings("ab", shows);
    try std.testing.expect(with_cursor);
    // A light `ShowHudIcon` flashes shows, and reading it moves no flash on.
    var state: State = .{};
    state.showIcon(.ecm, .flash);
    const before = state.icons;
    try std.testing.expect(state.lightsShown(&slot.object, &.{}, false).ecm);
    try std.testing.expectEqual(before, state.icons);
}

test "in mission 25, a Kamov's schematic is drawn mirrored, but not its hits" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const slot = mission.slot(try mission.add(.of(.kamov), @splat(0)));
    // Its type's schematic, which is all `ofPlayer` reads of the type.
    var loaded: create.Type = undefined;
    loaded.schematic = .{ .art = undefined, .gpa = std.testing.allocator };
    slot.type = &loaded;
    const counts: HitCounts = .initFill(.{});
    var seen: HitsSeen = .initFill(.{});
    const hits: NewHits = .{ .counts = &counts, .seen = &seen };
    const shown = ShipStatus.ofPlayer(slot, true, hits, .{});
    try std.testing.expect(shown.schematic_mirrored and !shown.hits_mirrored);
    // In another mission, or in another ship, it is drawn as it is.
    try std.testing.expect(!ShipStatus.ofPlayer(slot, false, hits, .{}).schematic_mirrored);
    slot.object.type = .of(.sabre);
    try std.testing.expect(!ShipStatus.ofPlayer(slot, true, hits, .{}).schematic_mirrored);
}

test "the rings follow the shields and the armour" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const index = try mission.add(.of(.sabre), @splat(0));
    const slot = mission.slot(index);
    const combat = slot.combat.?;
    slot.object.shields = .all(combat.fullShields());
    slot.object.armor = .all(combat.fullArmor());
    slot.object.armor.left = @floatFromInt(combat.armor_class * 2);
    var found = ShipStatus.rings(slot).?;
    try std.testing.expectEqual([4]i32{ 5, 5, 5, 5 }, found.shields);
    try std.testing.expectEqual([4]i32{ 1, 5, 5, 5 }, found.armor);
    // Invulnerable, its armour shows at least two arcs.
    slot.object.armor.left = 0;
    slot.object.invulnerable = .full;
    found = ShipStatus.rings(slot).?;
    try std.testing.expectEqual(1, found.armor[0]);
    try std.testing.expectEqual(5, found.armor[1]);
    // A comms relay has no rings, and so nothing shifted for mode 0 to show.
    slot.object.type = .of(.comms_relay);
    try std.testing.expectEqual(null, ShipStatus.rings(slot));
    var own_counts: HitCounts = .initFill(.{});
    var own_seen: HitsSeen = .initFill(.{});
    const own_hits: NewHits = .{ .counts = &own_counts, .seen = &own_seen };
    const shield_power: f32 = @floatFromInt(combat.shield_power);
    try std.testing.expectEqual(null, ShipStatus.ofPlayer(slot, false, own_hits, .{ .fore = 5 * shield_power }).reserves);

    // Mode 0 shows what SHIELD BALANCING shifted as levels of the shield power.
    slot.object.type = .of(.sabre);
    own_counts.getPtr(.aft).happen();
    const player = ShipStatus.ofPlayer(slot, false, own_hits, .{ .fore = 5 * shield_power, .aft = 0 });
    try std.testing.expectEqual([2]i32{ 4, -1 }, player.reserves.?);
    try std.testing.expect(player.rings != null);
    // With no schematic loaded, the hits stay for the next time.
    try std.testing.expectEqual(null, player.schematic);
    try std.testing.expect(own_hits.take().contains(.aft));

    // Mode 1 takes the hits and leaves none behind, for a hostile target of the small form.
    var counts: HitCounts = .initFill(.{});
    var seen: HitsSeen = .initFill(.{});
    const hits: NewHits = .{ .counts = &counts, .seen = &seen };
    counts.getPtr(.fore).happen();
    const without = ShipStatus.ofTarget(slot, hits);
    // With no schematic, the hits stay for the next time.
    try std.testing.expectEqual(null, without.schematic);
    try std.testing.expect(hits.take().contains(.fore));
    try std.testing.expect(hits.take().count() == 0);
}

// --- The targeting cluster -------------------------------------------------------------------

/// The targeting cluster about the middle of the screen, which `hud_draw` draws in view 0 after
/// the ship status indicator: an arc either side, the left one for the speed and the right one
/// for the guns' charge, each lit from the foot up to its level; a marker on the left arc for the
/// speed the ship makes and another for the speed its throttle asks, each with its figure; and
/// the reticle at the middle.
pub const Cluster = struct {
    /// The left arc; the right one is the same shape drawn mirrored.
    pub const arc_shape: u16 = 0x7F;
    /// How far either arc stands from the middle: this share of the screen's width (`apart`),
    /// which `hud_draw` holds at `0x004DC8F4` for the left arc and negated at `0x004DC8F8` for the
    /// right. The arcs part as the screen widens.
    pub const spread: f32 = 0.15625;

    /// How far either arc stands from the middle of a screen `width` across: `spread` of it, cut
    /// down to a whole number.
    pub fn apart(width: i32) i32 {
        return std.math.lossyCast(i32, @as(f32, @floatFromInt(width)) * spread);
    }
    /// How far above the middle the arcs' tops stand.
    pub const up: i32 = 0x4A;
    /// How far left of its place the right arc is drawn, near the arc's own width.
    pub const mirror_shift: i32 = 0x43;
    /// The centre of the circle the markers ride, from the left arc's point, and how far out
    /// across and down they ride from it.
    pub const circle: [2]i32 = .{ 100, 80 };
    pub const reach: [2]f32 = .{ 124, 94 };
    /// A marker's angle, in degrees: 310 at nothing, less 100 at full.
    pub const empty_angle: f32 = 310;
    pub const sweep: f32 = 100;
    pub const marker_shape: u16 = 0xEA;
    /// Where a marker's figure stands from the marker, ending there.
    pub const figure_offset: [2]i32 = .{ -10, -8 };
    /// The throttle's marker shows while the throttle differs from the speed by more than this,
    /// three times over, and as bright as that, to full.
    pub const throttle_shown: f32 = 0.1;
    pub const throttle_fade: f32 = 3;

    /// An arc's fill: the lit shape below the level and the unlit one above it, both drawn at
    /// `offset` from the arc's point, into two panes a pixel above and left of it, `pane_width`
    /// wide and down to `pane_bottom` below the arcs' top.
    pub const Fill = struct { lit: u16, unlit: u16, offset: [2]i32 };
    pub const speed_fill: Fill = .{ .lit = 0xB8, .unlit = 0xB9, .offset = .{ -10, 0 } };
    pub const charge_fill: Fill = .{ .lit = 0xF9, .unlit = 0xF8, .offset = .{ 14, 0 } };
    pub const pane_width: i32 = 0x42;
    pub const pane_bottom: i32 = 0x8A;
    /// The charge arc's height in pixels, all of it lit when the guns are full.
    pub const charge_height: f32 = 0x8A;

    /// What the cluster shows: the object's throttle and speed, its type's top speed, and its
    /// guns' charge against the most it holds.
    pub const Gauges = struct {
        throttle: f32,
        speed: f32,
        max_speed: f32,
        charge: f32,
        full_charge: f32,
        /// The Nova Cannon's charge (`GameObject.nova_charge`), which the charge arc shows in
        /// place of the guns' on a Phoenix firing a group the cannon leads (`novaShown`).
        nova: ?f32 = null,

        /// What the cluster shows of the player's ship of `slot`; null for a ship without its
        /// flight or its combat figures, for which `hud_draw` draws none of the instruments.
        pub fn of(slot: *const create.Slot) ?Gauges {
            const flight = slot.flight orelse return null;
            const combat = slot.combat orelse return null;
            const object = &slot.object;
            return .{
                .throttle = object.throttle,
                .speed = object.speed,
                .max_speed = flight.max_speed,
                .charge = object.gun_charge,
                .full_charge = combat.gun_energy,
                .nova = if (novaShown(slot)) object.nova_charge else null,
            };
        }

        /// How far down from the arcs' top the charge arc is unlit: for the Nova Cannon, as far
        /// as it has charged.
        pub fn unlit(gauges: Gauges) i32 {
            if (gauges.nova) |nova| return round(nova * charge_height);
            return chargeLevel(gauges.charge, gauges.full_charge);
        }

        /// How much of the charge arc is lit, from its foot: what `unlit` leaves of its height,
        /// from 0 to 1 (`windows.litShare`). The Nova Cannon's empties the arc as it charges.
        pub fn chargeShare(gauges: Gauges) f32 {
            return windows.litShare(gauges.unlit(), @intFromFloat(charge_height));
        }

        /// The figures by the markers: the speed the throttle asks for, and the speed made.
        pub fn figures(gauges: Gauges) [2]i32 {
            return .{ round(gauges.max_speed * gauges.throttle), round(gauges.speed) };
        }
    };

    /// How bright the throttle's marker is, from the shares of the arc its throttle and speed
    /// stand at (`shares`): their gap three times over, to full; null where it doesn't show, at
    /// `throttle_shown` or less.
    pub fn throttleBrightness(throttle: f32, speed: f32) ?f32 {
        const brightness = @min(@abs(throttle - speed) * throttle_fade, 1);
        return if (brightness > throttle_shown) brightness else null;
    }

    /// Where a marker for `share` of the arc stands from the circle's centre, in the display's
    /// own pixels, rounded as `0x004C3330` does.
    pub fn markerOffset(share: f32) [2]i32 {
        const angle = (empty_angle - share * sweep) * std.math.rad_per_deg;
        return .{ round(@sin(angle) * reach[0]), round(@cos(angle) * reach[1]) };
    }

    /// How far down from the arcs' top the charge arc is unlit: all of it for no charge, none
    /// for a full one. A ship whose guns hold nothing has it all unlit; the game divides by the
    /// nothing regardless.
    pub fn chargeLevel(charge: f32, full: f32) i32 {
        if (full <= 0) return @intFromFloat(charge_height);
        return @as(i32, @intFromFloat(charge_height)) - round(charge * charge_height / full);
    }

    /// The throttle and the speed as shares of the arc: the throttle's size to 1, and the speed
    /// over the top speed to 1.
    pub fn shares(gauges: Gauges) [2]f32 {
        const throttle = @min(@abs(gauges.throttle), 1);
        const speed = if (gauges.max_speed > 0) @min(gauges.speed / gauges.max_speed, 1) else 0;
        return .{ throttle, speed };
    }
};

/// Draws the targeting cluster's arcs and markers as `hud_draw` does, from its right arc to the
/// charge's fill.
pub fn drawCluster(pen: Pen, gauges: Cluster.Gauges) Error!void {
    const middle = pen.middle();
    const apart = Cluster.apart(@intCast(pen.screen[0]));
    const top = middle[1] - pen.span(Cluster.up);
    const left: [2]i32 = .{ middle[0] - apart, top };
    const right: [2]i32 = .{ middle[0] + apart - pen.span(Cluster.mirror_shift), top };
    try pen.shapeWith(Cluster.arc_shape, right, .{ .mirror = .{ .across = true }, .shake = pen.shake });
    try pen.shaky(Cluster.arc_shape, left);

    const centre = pen.moved(left, Cluster.circle);
    const throttle, const speed = Cluster.shares(gauges);
    const asked, const made = gauges.figures();
    var buffer: [16]u8 = undefined;

    // The throttle's marker, dimmed as it nears the speed.
    if (Cluster.throttleBrightness(throttle, speed)) |brightness| {
        const dim = pen.dimmed(brightness);
        const marker = pen.moved(centre, Cluster.markerOffset(throttle));
        try dim.shape(Cluster.marker_shape, marker);
        const figure = std.mem.print(&buffer, "{d}", .{asked}) catch return;
        _ = try dim.partText(.gauges_throttle, pen.moved(marker, Cluster.figure_offset), figure, .right);
    }

    const offset = Cluster.markerOffset(speed);
    const marker = pen.moved(centre, offset);
    try pen.shape(Cluster.marker_shape, marker);
    const figure = std.mem.print(&buffer, "{d}", .{made}) catch return;
    _ = try pen.partText(.gauges_speed, pen.moved(marker, Cluster.figure_offset), figure, .right);

    // The speed's fill is lit below its marker, the charge's below its level.
    try drawFill(pen, Cluster.speed_fill, left, offset[1] + Cluster.circle[1]);
    try drawFill(pen, Cluster.charge_fill, right, gauges.unlit());
}

/// An arc's fill for `level` pixels down from the arcs' top: the lit shape into the pane from
/// a pixel above the level to the foot, then the unlit one into the pane from a pixel above the
/// top to the level, so the row they share is unlit.
fn drawFill(pen: Pen, fill: Cluster.Fill, arc: [2]i32, level: i32) Error!void {
    const scale = pen.scale;
    const at = pen.moved(arc, fill.offset);
    const x: f32 = @floatFromInt(at[0]);
    const y: f32 = @floatFromInt(at[1]);
    const edge = Clip.edge;
    const pane_left = x - scale;
    const pane_right = edge(x, Cluster.pane_width - 1, scale);
    try pen.shapeWith(fill.lit, at, .{ .clip = .{
        .left = pane_left,
        .top = edge(y, level - 1, scale),
        .right = pane_right,
        .bottom = edge(y, Cluster.pane_bottom, scale),
    } });
    try pen.shapeWith(fill.unlit, at, .{ .clip = .{
        .left = pane_left,
        .top = y - scale,
        .right = pane_right,
        .bottom = edge(y, level, scale),
    } });
}

/// The reticle at the middle of the screen, and blind fire's sight: the same shape brighter, which
/// jumps onto a target near the middle while blind fire aims the guns at it and glides back.
pub const reticle_shape: u16 = 0xD7;
pub const sight_shape: u16 = 0xD8;
/// How near the middle a target stands for the reticle to be drawn bright: within `0x10` either
/// way.
pub const under_reticle: i32 = 0x10;
/// How near the middle blind fire takes a target: within `0x46` across and `0x32` down.
pub const blind_fire_reach: [2]i32 = .{ 0x46, 0x32 };
/// How near the middle the sight comes to rest, gliding a pixel a tick.
pub const sight_rest: i32 = 2;

/// What blind fire does about a target near the middle.
pub const BlindFire = enum {
    /// The ship does not carry it, it is off, or every group of guns fires on a ship of more
    /// than one.
    off,
    /// It aims the guns at the target.
    on,
    /// It is on, but the chosen group's first gun is of type 11, which it does not aim.
    excluded,
};

/// Where the target's lead cursor stands for the reticle (`drawTarget`).
pub const Cursor = union(enum) {
    /// The target has none: there is no target, it is off the screen, or it is friendly or lists
    /// components.
    none,
    /// Beyond the screen's reach (`pixelOf`), as the aim point just in front of the camera's plane
    /// is: never near the middle.
    beyond,
    /// At a pixel.
    at: [2]i32,
};

/// Draws the reticle as `hud_draw` does in view 0, for the target's lead cursor `target_at`, and
/// says whether blind fire aims at it (`Aim.blind_fire`). The chase view draws neither the reticle
/// nor the sight.
pub fn drawReticle(
    drawing: *Drawing,
    pen: Pen,
    mode: camera.CockpitMode,
    target_at: Cursor,
    blind_fire: BlindFire,
    frame_duration: i32,
) Error!bool {
    const middle = pen.middle();
    const drawn = mode != .chase;
    if (drawn) try pen.shaky(reticle_shape, middle);
    const found: ?[2]i32 = switch (target_at) {
        .none => {
            if (drawn) try pen.shaky(reticle_shape, middle);
            drawing.reticle_bright = false;
            return false;
        },
        .beyond => null,
        .at => |at| at,
    };
    const near = pen.span(under_reticle);
    var bright = if (found) |cursor|
        cursor[0] > middle[0] - near and cursor[0] < middle[0] + near and
            cursor[1] > middle[1] - near and cursor[1] < middle[1] + near
    else
        false;
    const reach: [2]i32 = .{ pen.span(blind_fire_reach[0]), pen.span(blind_fire_reach[1]) };
    var at = middle;
    var aims = false;
    const taken: ?[2]i32 = if (found) |cursor|
        if (@abs(cursor[0] - middle[0]) < reach[0] and @abs(cursor[1] - middle[1]) < reach[1]) cursor else null
    else
        null;
    const within = taken != null;
    if (within and blind_fire == .on) {
        at = taken.?;
        drawing.sight = taken.?;
        aims = true;
        bright = true;
    } else if (!(within and blind_fire == .excluded)) {
        var sight = drawing.sight orelse middle;
        const rest = pen.span(sight_rest);
        const glide = pen.span(frame_duration);
        for (0..2) |axis| {
            if (sight[axis] < middle[axis] - rest) {
                sight[axis] += glide;
                at[axis] = sight[axis];
            } else if (sight[axis] > middle[axis] + rest) {
                sight[axis] -= glide;
                at[axis] = sight[axis];
            }
        }
        drawing.sight = sight;
    }
    if (drawn) try pen.shaky(if (bright) sight_shape else reticle_shape, at);
    drawing.reticle_bright = bright;
    return aims;
}

/// What the display draws the target with, besides its shapes: `smlfont.fnt`, for the range by
/// the marker at the screen's edge, and `newfont.fnt`, for the range by the brackets.
pub const TargetFonts = struct {
    small: Opened,
    new: Opened,

    pub const small_name = "SMLFONT.FNT";
    pub const new_name = "NEWFONT.FNT";
};

/// What the display draws the target in: the scene as it is drawn this frame, the objects, and
/// the cockpit's mode.
pub const TargetScene = struct {
    sight: Sight,
    beacons: ?six_beacons.Hud = null,
    pilot_badge: ?PilotBadge = null,
    team_icons: ?*Art = null,
    all: *const create.Objects,
    mode: camera.CockpitMode,
    /// The ship whose line the radio's window names, where it shows
    /// (`radio.Radio.speakingShip`).
    speaker: ?u16 = null,

    const PilotBadge = struct {
        pilots: union(enum) {
            carrier: players.ParticipantRef,
            vampires: vampires.Roles,
        },
        icons: ?*Art,
        shape: u8,
        part: parts.Part,

        fn includes(badge: PilotBadge, pilot: players.ParticipantRef) bool {
            return switch (badge.pilots) {
                .carrier => |carrier| std.meta.eql(carrier, pilot),
                .vampires => |roles| pilot.slot < vampires.Roles.bit_length and roles.isSet(pilot.slot),
            };
        }
    };
};

/// **Improvement:** Where the line starts that places the marker for a target out of sight on the
/// screen's edge (`drawTarget`). The game clips a line out to the edge from the arrow's tip across,
/// but from the tip of one of the arrow's wings across again for down: a slip that starts the line
/// as far down the screen as the middle is across, so the marker stands lower on the side edges
/// than the target lies, and the more the wider the window. OpenReliant starts the line at the
/// arrow's tip; `--original` starts it where the game does.
pub const EdgeLine = enum { from_tip, original };

/// What the display draws one way for a hostile target and another for the rest.
pub fn Sided(comptime T: type) type {
    return struct {
        hostile: T,
        other: T,

        pub fn of(sided: @This(), hostile: bool) T {
            return if (hostile) sided.hostile else sided.other;
        }
    };
}

/// The shapes of the target's brackets, the first of four for the corners: top left, top right,
/// bottom left and bottom right.
pub const brackets_shape: Sided(u16) = .{ .hostile = 0x126, .other = 0x122 };
/// The least the brackets, and the corners the radio marks a ship with, stand apart either way, in
/// the display's own pixels (`0x004DC624`).
pub const least_brackets: f32 = 15;
/// Where the range stands from the bottom right bracket, ending there (`0x004DC620`).
pub const range_offset: [2]i32 = .{ 10, 9 };
/// The lead cursor's shape, and how far from its middle its line starts toward the target, in
/// the display's own pixels (`0x004DC56C`).
pub const lead_shape: u16 = 0x12F;

/// The orange cross the display shows on the player's nav point (`hud_draw`).
pub const nav_marker_shape: u16 = 0x15F;

/// `hud_draw`'s marker on the player's nav point (`0x00485461` to `0x0048552B`): where the
/// player's ship points to one (`GameObject.nav_point`, a flyback marker), and the nav point stands
/// in front of the camera, `nav_marker_shape` at the pixel it falls on. The camera's frame of it is
/// `frame_camera_place` (`0x004ADAC0`), and its pixel the projection's, rounded (`sr_round`).
fn drawNavMarker(pen: Pen, sight: Sight, all: *const create.Objects) Error!void {
    try pen.shape(nav_marker_shape, navMarkerAt(sight, all) orelse return);
}

/// Where the marker on the player's nav point stands, or null where it shows none (`drawNavMarker`).
fn navMarkerAt(sight: Sight, all: *const create.Objects) ?[2]i32 {
    const ship = &all.slots[all.player];
    const nav = ship.object.nav_point.index() orelse return null;
    if (nav >= all.slots.len) return null;
    const seen = sight.view(all.slots[nav].drawn.position);
    if (!(seen[2] > 0)) return null;
    return sight.pixel(seen);
}
pub const lead_gap: f32 = 5;
/// The palette entries the arrow for a target out of sight is drawn in, the hostile one also the
/// lead cursor's line's: red, and green.
pub const line_colour: Sided(u8) = .{ .hostile = 0x26, .other = 0x62 };
/// The palette entry the pointer to the player's nav point is drawn in (`hud_target`,
/// `0x00489D9A`).
pub const nav_colour: u8 = 0x2F;
/// How far from the middle of the screen the arrow's tip and its base stand, and how far either
/// side of its base its wings reach, in the display's own pixels (`0x004DC724`, `0x004DC788`,
/// `0x004DC424`).
pub const arrow_tip: f32 = 32;
pub const arrow_back: f32 = 10;
pub const arrow_wing: f32 = 4;

/// The marker at the screen's edge for a target out of sight: its shapes, the first of four,
/// one for each edge.
pub const Edge = enum(u2) {
    bottom = 0,
    left = 1,
    right = 2,
    top = 3,

    pub const shape: Sided(u16) = .{ .hostile = 0x16C, .other = 0x170 };

    /// Where the shape and the range stand from where the line meets the edge, in the display's
    /// own pixels, and how the range is aligned; at the top and on the left the game places the
    /// shape at a set distance from the edge, which comes to the same.
    pub const Spec = struct { shape: [2]i32, text: [2]i32, alignment: Align };

    pub fn spec(edge: Edge) Spec {
        return switch (edge) {
            .top => .{ .shape = .{ 0, 12 }, .text = .{ -2, 11 }, .alignment = .centre },
            .left => .{ .shape = .{ 8, 0 }, .text = .{ 9, -6 }, .alignment = .left },
            .right => .{ .shape = .{ -6, 0 }, .text = .{ -8, -6 }, .alignment = .right },
            .bottom => .{ .shape = .{ 0, -4 }, .text = .{ -2, -16 }, .alignment = .centre },
        };
    }

    /// The edge a point on the screen's last row or column lies on, the top taking a corner of
    /// its own and the right taking any point that is on no other.
    pub fn of(at: [2]i32, last: [2]i32) Edge {
        if (at[1] == 0) return .top;
        if (at[1] >= last[1]) return .bottom;
        return if (at[0] == 0) .left else .right;
    }
};

/// `0x00489BC0`: which way on the screen the target at `at` lies from the ship at `ship`: the
/// offset to it in the ship's frame, across and down, made a unit. A target straight ahead or
/// behind, which leaves no way, is pointed at from below; the game divides by nothing there.
pub fn pointerDirection(ship: math.Place, at: Vector) [2]f32 {
    const offset = ship.inverse(at);
    const length = @sqrt(offset[0] * offset[0] + offset[1] * offset[1]);
    if (!(length > 0)) return .{ 0, 1 };
    return .{ offset[0] / length, offset[1] / length };
}

/// `0x00489C70`, which `hud_draw` runs in view 0 between the jump prompt and the eject marker:
/// draws the player's target, and returns where the lead cursor stands (`hud_target_x`,
/// `hud_target_y`), the point the reticle closes on, if it is drawn.
///
/// A target whose node (`ai.targetPart`) stands off the screen or behind the camera gets an arrow
/// from the middle of the screen pointing its way, red for a hostile one and green for the rest,
/// or in the chase view the pointer in the scene (`Drawing.chase_pointer`, `chase.Chase`), and a
/// marker where a line its way leaves the screen, with the range in kilometres. One on the
/// screen gets four brackets at the corners of its box, the component's for a subtarget, as the
/// camera sees it, with the range under them; and, if it lists no components and is not friendly,
/// the lead cursor where to aim with the guns (`leadPoint`), which it keeps (`Drawing.lead_point`),
/// and a line from it toward the target, in red.
///
/// First, where the player's ship points to a nav point (`GameObject.nav_point`), it draws the
/// same arrow its way in `nav_colour`, whether the nav point is in sight or not, or in the chase
/// view turns its pointer in the scene (`Drawing.chase_nav_roll`).
///
/// Before all of it, the corners it marks on the ship whose line the radio's window names
/// (`drawCommsMarker`).
///
/// In a network game, a target that is a pilot's ship gets the pilot's session name above its
/// brackets, and the arena's badge (`0x0048AD0C`, `mp_draw_target_badge`).
pub fn drawTarget(drawing: *Drawing, state: *const State, pen: Pen, fonts: *TargetFonts, scene: TargetScene, edge_line: EdgeLine) Error!Cursor {
    drawing.chase_pointer = null;
    drawing.chase_nav_roll = null;
    const all = scene.all;
    const sight = scene.sight;
    if (scene.speaker) |ship| try drawCommsMarker(pen, sight, all, ship);
    const ship = &all.slots[all.player];
    if (ship.object.nav_point.index()) |nav| if (nav < all.slots.len) {
        const way = pointerDirection(ship.drawn, all.slots[nav].drawn.position);
        if (scene.mode == .chase) {
            drawing.chase_nav_roll = chase.Pointer.rollToward(way);
        } else {
            drawArrow(pen, sight, way, pen.art.paletteColour(nav_colour));
        }
    };
    const aimed = (state.target orelse return .none).resolve(all) orelse return .none;
    const index = aimed.slot;
    const struck = &all.slots[index];
    const hostile = struck.object.side == .hostile;
    var buffer: [16]u8 = undefined;
    const range = rangeText(&buffer, kilometres(all, index));

    const part = ai.targetPart(all, aimed);
    const node: math.Place = if (part) |found| found.drawn() else struck.drawn;
    const seen = sight.view(node.position);
    const on_screen = if (sight.pixel(seen)) |at| sight.onScreen(at) else false;
    if (!on_screen or seen[2] < 0) {
        const way = pointerDirection(ship.drawn, node.position);
        if (scene.mode == .chase) drawing.chase_pointer = .toward(way, hostile);
        try drawOffScreen(pen, &fonts.small, sight, way, hostile, range, scene.mode, edge_line);
        return .none;
    }
    if (!(seen[2] > 0)) return .none;

    // The node's box, the component's for a subtarget, as the camera sees it.
    const box = if (part) |found| partBox(found) else objectBox(&struck.object);
    const low, const high = screenBox(sight, node, box, pen.scale);

    // The brackets dim as a missile's lock builds, and go at a tenth.
    const brightness = @min(@as(f32, @floatFromInt(all.player_states[all.player].weapons.lock.count)) * lock_dimming, 1);
    if (brightness > least_bright) try drawCorners(pen.dimmed(brightness), brackets_shape.of(hostile), .{ low, high });
    // hud_target (0x0048AD0C) draws the session name before the scenario badge.
    if (all.playerBinding(index)) |pilot| {
        if (pixelOf(low)) |corner| {
            const name_offset: [2]i32 = .{ -12, -24 }; // 0x0048AD39, 0x0048AD70
            const name = &all.player_states[index].membership.joined.name;
            _ = try pen.textIn(&fonts.new, pen.moved(corner, name_offset), name.slice(), .left);
            // mp_draw_target_badge (0x004B1650) draws the team before the arena objective.
            if (scene.team_icons) |art| if (all.player_states[index].membership.joined.team) |team| {
                try pen.drawing(.{ .art = art, .gpa = pen.gpa }).partShape(.target_markers_team_badge, standings.teamBadge(team), pen.moved(corner, .{ -26, -19 }));
            };
            if (scene.beacons) |beacons| try beacons.drawTarget(pen, &fonts.new, pilot, corner);
            if (scene.pilot_badge) |badge| {
                if (badge.includes(pilot.participant)) {
                    if (badge.icons) |art|
                        try pen.drawing(.{ .art = art, .gpa = pen.gpa }).partShape(badge.part, badge.shape, pen.moved(corner, .{ -33, 2 }));
                }
            }
        }
    }
    // The range goes by the box's far corner, which a box reaching behind the camera throws
    // beyond the screen's reach, and the range with it.
    const offset = pointOf(range_offset) * @as(Point, @splat(pen.scale));
    if (pixelOf(high)) |corner| {
        _ = try pen.partTextIn(.target_markers_range, &fonts.new, .{ corner[0] + round(offset[0]), round(high[1] + offset[1]) }, range, .right);
    }

    const lead = leadPoint(all, aimed) orelse return .none;
    drawing.lead_point = lead;
    const aim: Point = sight.projection.project(sight.view(lead));
    const cursor: Cursor = if (pixelOf(aim)) |at| .{ .at = at } else .beyond;
    if (cursor == .at) try pen.shape(lead_shape, cursor.at);
    const toward: Point = sight.projection.project(sight.view(struck.drawn.position));
    if (leadLine(aim, toward, all.player_states[all.player].weapons.lock.count, pen.scale)) |line| {
        pen.line(whole(line[0]), whole(line[1]), pen.art.paletteColour(line_colour.hostile));
    }
    return cursor;
}

/// Where the lead cursor stands for the player's target `aimed`, as `hud_target` works it out
/// (`ai.leadAim`): none for a target that lists components or is friendly, nor where a shot takes
/// too long to meet it.
fn leadPoint(all: *const create.Objects, aimed: ai.ValidTarget) ?Vector {
    const struck = &all.slots[aimed.slot].object;
    if (struck.flags.components or struck.side == .friendly) return null;
    return ai.leadAim(all, all.player, aimed, 1);
}

/// The shapes `hud_comms_marker` marks the corners of a ship with, the first of four as the
/// brackets' (`0x0048B46E`).
pub const comms_corners: u16 = 0x12A;

/// `hud_comms_marker` (`0x0048B0F0`), which `hud_target` runs first: where the middle of `ship`,
/// whose line the radio's window names, is on the screen in front of the camera, a shape from
/// `comms_corners` at each corner of its box as the camera sees it, in the display's colour.
fn drawCommsMarker(pen: Pen, sight: Sight, all: *const create.Objects, ship: u16) Error!void {
    const slot = &all.slots[ship];
    const seen = sight.view(slot.drawn.position);
    if (!(seen[2] > 0)) return;
    const at = sight.pixel(seen) orelse return;
    if (!sight.onScreen(at)) return;
    try drawCorners(pen, comms_corners, screenBox(sight, slot.drawn, objectBox(&slot.object), pen.scale));
}

/// An object's box, in its own frame.
fn objectBox(object: *const gameobj.GameObject) [2]Vector {
    return .{ object.bounds_min.vector(), object.bounds_max.vector() };
}

/// Where `box`, in the frame of `node`, falls on the screen as the camera sees it: the least and
/// the most of its corners across and down, the most at least `least_brackets` past the least
/// either way.
fn screenBox(sight: Sight, node: math.Place, box: [2]Vector, scale: f32) [2]Point {
    var low: Point = @splat(box_seed);
    var high: Point = @splat(-box_seed);
    for (0..8) |n| {
        const on: Point = sight.projection.project(sight.view(node.point(math.Corner.of(n).in(box))));
        low = @min(low, on);
        high = @max(high, on);
    }
    return .{ low, @max(high, low + @as(Point, @splat(least_brackets * scale))) };
}

/// Four shapes from `first` at the corners of `ends`, the least and the most of a box on the
/// screen: at the top left, the top right, the bottom left and the bottom right.
fn drawCorners(pen: Pen, first: usize, ends: [2]Point) Error!void {
    for (0..4) |n| {
        const corner: math.Corner = .of(n);
        try pen.shape(first + n, .{ round(ends[corner.x][0]), round(ends[corner.y][1]) });
    }
}

/// The box of the mesh a part draws at its level: none, at its origin, for a part with no mesh,
/// which the game never has a subtarget of.
fn partBox(part: *const objects.Model.Part) [2]Vector {
    const levels = part.object.levels;
    if (part.object.level >= levels.len) return .{ @splat(0), @splat(0) };
    return levels[part.object.level].mesh.bounds;
}

/// What `drawTarget` seeds the target's box on the screen with, its low corner at this across and
/// down and its high one at as much less (numbers in its code).
const box_seed: f32 = 100_000;

/// How much of their brightness the brackets keep for each unit of the missile lock's count, which
/// makes them whole at `missile_lock.idle_count` (`0x004DC730`), and the least they are drawn at
/// (`0x004DC420`).
const lock_dimming: f32 = 0.01;
const least_bright: f32 = 0.1;

comptime {
    assert(lock_dimming == 1.0 / @as(f32, missile_lock.idle_count));
}

/// The lead cursor's line: from `lead_gap` out of the cursor at `aim`, along the axis on which
/// the target at `toward` lies farther, to the target, shorter by `lock_shortening` for each unit
/// the lock's count is short of 100. None for a target within the gap on that axis, or a line
/// shortened away.
pub fn leadLine(aim: Point, toward: Point, lock: i32, scale: f32) ?[2]Point {
    const gap = lead_gap * scale;
    const at: [2]f32 = aim;
    const to: [2]f32 = toward;
    const apart: [2]f32 = aim - toward;
    const major: usize = if (@abs(apart[1]) <= @abs(apart[0])) 0 else 1;
    const minor = 1 - major;
    var start: [2]f32 = undefined;
    if (to[major] > at[major] + gap) {
        start[major] = at[major] + gap;
    } else if (to[major] < at[major] - gap) {
        start[major] = at[major] - gap;
    } else return null;
    start[minor] = (start[major] - to[major]) * apart[minor] / apart[major] + to[minor];
    const from: Point = start;
    const length = math.planeDistance(from, toward);
    const shortening = @as(f32, @floatFromInt(missile_lock.idle_count - lock)) * lock_shortening * scale;
    if (!(shortening < length)) return null;
    return .{ from, math.lerp(from, toward, (length - shortening) / length) };
}

/// The arrow from the middle of the screen toward what lies `toward` from the player's ship: its tip
/// `arrow_tip` out, and its wings `arrow_wing` either side of a point `arrow_back` nearer.
const Arrow = struct {
    tip: [2]i32,
    wings: [2][2]i32,

    fn toward(sight: Sight, way: [2]f32, scale: f32) Arrow {
        const middle = sight.middle();
        const across: [2]f32 = .{ -way[1], way[0] };
        var arrow: Arrow = undefined;
        for (0..2) |axis| {
            const out = round(way[axis] * arrow_tip * scale);
            const base = out - round(way[axis] * arrow_back * scale);
            const wing = round(across[axis] * arrow_wing * scale);
            arrow.tip[axis] = middle[axis] + out;
            arrow.wings[0][axis] = middle[axis] + base + wing;
            arrow.wings[1][axis] = middle[axis] + base - wing;
        }
        return arrow;
    }
};

/// Draws the arrow `toward` in `colour`: from its tip to each wing, and across the wings.
fn drawArrow(pen: Pen, sight: Sight, toward: [2]f32, colour: [4]f32) void {
    const arrow: Arrow = .toward(sight, toward, pen.scale);
    const tip = arrow.tip;
    const wings = arrow.wings;
    for ([3][2][2]i32{ .{ tip, wings[0] }, .{ tip, wings[1] }, .{ wings[1], wings[0] } }) |ends| {
        pen.line(pointOf(ends[0]), pointOf(ends[1]), colour);
    }
}

/// The arrow and the marker at the screen's edge for a target out of sight, which lies `toward`
/// from the player's ship. The chase view draws no arrow.
fn drawOffScreen(
    pen: Pen,
    font: *Opened,
    sight: Sight,
    toward: [2]f32,
    hostile: bool,
    range: []const u8,
    mode: camera.CockpitMode,
    edge_line: EdgeLine,
) Error!void {
    if (mode != .chase) drawArrow(pen, sight, toward, pen.art.paletteColour(line_colour.of(hostile)));

    const arrow: Arrow = .toward(sight, toward, pen.scale);
    const last = sight.last();
    var from: [2]i32 = switch (edge_line) {
        .from_tip => arrow.tip,
        .original => .{ arrow.tip[0], arrow.wings[0][0] },
    };
    var to: [2]i32 = undefined;
    for (&to, sight.middle(), last, toward) |*c, m, most, way| c.* = m + round(@as(f32, @floatFromInt(most)) * way);
    _ = xtrabits.clipLine(last, &from, &to);
    const edge: Edge = .of(to, last);
    const spec = edge.spec();
    try pen.shape(Edge.shape.of(hostile) + @backingInt(edge), pen.moved(to, spec.shape));
    _ = try pen.partTextIn(.target_markers_range, font, pen.moved(to, spec.text), range, spec.alignment);
}

/// The radar (`hud_radar`, `0x00488BD0`): its rings, the shape `hud_init` starts on and the
/// range key steps through, stand from a point placed half of the way across, at the foot of the
/// screen, 1 right and 51 up, with a contact for each object in range (`Contacts`).
pub const Radar = struct {
    pub const offset: [2]i32 = .{ 1, -51 };
    pub const across: f32 = 0.5;
    pub const down: f32 = 1;
    /// Where the rings hang from the point.
    pub const rings_offset: [2]i32 = .{ -0x42, -0x20 };
    /// The rings `hud_init` starts on (`0x0057BC50`), the widest range's.
    pub const first_rings: u16 = 0x16B;
    /// The range `hud_init` starts on (`radar_range`, `0x0057BE00`), the widest.
    pub const first_range: u2 = 2;
    /// The rings each range comes to rest on, 0 the closest: one ring with the wedge of the view
    /// ahead, two, and three. The shapes between are the steps between them.
    pub const range_rings = [3]u16{ 0x161, 0x166, 0x16B };
    /// The ticks `hud_radar_zoom` keeps its next step ahead of `game_ticks`.
    pub const zoom_ticks: u32 = 50;

    comptime {
        // The same number of steps between each range and the next.
        assert(range_rings[2] - range_rings[1] == range_rings[1] - range_rings[0]);
    }

    /// Where the rings' shape `rings` stands, in ranges: 0 at the closest range's, 1 at the
    /// middle's and 2 at the widest's, and the shapes between in even steps between them.
    pub fn ringsAt(rings: u16) f32 {
        const steps: f32 = @floatFromInt(range_rings[1] - range_rings[0]);
        return @as(f32, @floatFromInt(rings - range_rings[0])) / steps;
    }

    /// How far each range reaches (`0x00501CA8`), and the share of a unit of the world a display
    /// pixel stands for at it (`0x00501CB8`), 0 the closest. The ranges' scales run wider than
    /// their reach.
    pub const Range = struct { reach: f32, per_unit: f32 };
    pub const ranges = [3]Range{
        .{ .reach = 90_000, .per_unit = 1.0 / 150_000.0 },
        .{ .reach = 150_000, .per_unit = 1.0 / 230_000.0 },
        .{ .reach = 230_000, .per_unit = 1.0 / 330_000.0 },
    };
    /// What the scale is multiplied by across, for the height and ahead, in the order of the
    /// ship's frame's axes (`0x004DC924`, `0x004DC584`, `0x004DC920`).
    pub const spread: Vector = .{ 66, 30, 43 };

    /// What the radar shows an object as: its line's palette entry and the shape at its dot, for
    /// the player's target (`0xFF`, `0x130`), the ship whose line the radio's window names
    /// (`0xFD`, `0xE6`), a hostile ship (`0x26`, `0xE5`) and the rest (`0x62`, `0xE4`); or, for the
    /// display's nav point, a cross of four pixels.
    pub const Look = enum {
        other,
        hostile,
        speaker,
        target,
        nav_point,

        /// The name scripts know these by.
        pub const script_name = "HudContactLook";

        pub fn line(look: Look) u8 {
            return switch (look) {
                .target => 0xFF,
                .speaker => 0xFD,
                .hostile => 0x26,
                .other, .nav_point => 0x62,
            };
        }

        pub fn shape(look: Look) u16 {
            return switch (look) {
                .target => 0x130,
                .speaker => 0xE6,
                .hostile => 0xE5,
                .other, .nav_point => 0xE4,
            };
        }
    };

    /// An object on the radar: where its dot stands from the radar's point, in the display's own
    /// pixels, across and up the screen as far as it lies ahead, and lowered by its height; how far
    /// it stands below the rings' plane, which its line runs up to it from the dot, or down from
    /// the dot for one above it; and how it shows.
    pub const Contact = struct {
        at: [2]i32,
        height: i32,
        look: Look,
        /// The slot of the object it stands for.
        slot: u16,

        /// Which side of the rings' plane `hud_radar` draws it on: level with the plane or below
        /// it, before the rings; above it, after them. OpenReliant draws the nav point after them;
        /// the game, before or after them by whatever an earlier frame left in its entry of the
        /// list.
        pub fn plane(contact: Contact) Plane {
            return if (contact.look == .nav_point or contact.height < 0) .above else .below;
        }
    };

    /// The two sides of the rings' plane.
    pub const Plane = enum { below, above };

    /// The objects `hud_radar` shows, in their slots' order: the display's nav point, and every
    /// object but the display's own ship that is targetable and neither exploding, disabled,
    /// ejected nor a cloaked hostile; each within the range's reach of the display's ship. The
    /// player's target shows as the target before the ship whose line the radio's window names
    /// (`speaker`) shows as that.
    pub const Contacts = struct {
        all: *const create.Objects,
        reach: f32,
        /// The range's scale times `spread`, which `hud_radar` works out once.
        factors: Vector,
        /// The ship whose line the radio's window names (`radio.Radio.speakingShip`).
        speaker: ?usize,
        at: usize = 0,

        pub fn of(all: *const create.Objects, range: u2, speaker: ?u16) Contacts {
            const chosen = ranges[range];
            return .{ .all = all, .reach = chosen.reach, .factors = @as(Vector, @splat(chosen.per_unit)) * spread, .speaker = if (speaker) |ship| ship else null };
        }

        pub fn next(it: *Contacts) ?Contact {
            const all = it.all;
            const own = &all.slots[all.player];
            while (it.at < all.count) {
                const index = it.at;
                it.at += 1;
                const slot = &all.slots[index];
                const nav_point = own.object.nav_point == gameobj.Slot.of(@intCast(index));
                if (!nav_point and !shown(all, index)) continue;
                const apart = slot.drawn.position - own.drawn.position;
                if (!(math.length(apart) < it.reach)) continue;
                const placed = own.drawn.inverse(slot.drawn.position) * it.factors;
                const height = round(placed[1]);
                const at: [2]i32 = .{ round(placed[0]), round(-placed[2]) + height };
                const look: Look = if (nav_point)
                    .nav_point
                else if (index == own.orders[0].target.resolve(all).index)
                    .target
                else if (index == it.speaker)
                    .speaker
                else if (slot.object.side == .hostile)
                    .hostile
                else
                    .other;
                return .{ .at = at, .height = height, .look = look, .slot = @intCast(index) };
            }
            return null;
        }

        fn shown(all: *const create.Objects, index: usize) bool {
            if (index == all.player) return false;
            const flags = all.slots[index].object.flags;
            if (!flags.targetable or flags.exploding or flags.disabled or flags.ejected) return false;
            return !(flags.cloaked and all.slots[index].object.side == .hostile);
        }
    };

    /// The rings moving to a new range's: the shape they stop at (`radar_zoom_rings`,
    /// `0x005799B4`), whether they step down toward it (`radar_zoom_down`, `0x005656AC`), and the
    /// tick the step waits to be short of (`radar_zoom_next`, `0x005656A0`). `radar_zooming`
    /// (`0x00569714`) is set while they move.
    pub const Zoom = struct {
        to: u16,
        down: bool,
        next: u32,
    };
};

/// RADAR RANGES (`frame_controls`, `0x00414060`): in the view ahead from the cockpit, with the
/// rings still, the radar moves to its next range, round from the widest to the closest, and its
/// rings start moving to that range's. Returns whether it moved.
pub fn nextRadarRange(state: *State, view: camera.View, game_ticks: u32) bool {
    if (view != .cockpit or state.radar_zoom != null) return false;
    state.radar_range = if (state.radar_range >= Radar.ranges.len - 1) 0 else state.radar_range + 1;
    state.radar_zoom = .{
        .to = Radar.range_rings[state.radar_range],
        .down = state.radar_range == 0,
        .next = game_ticks + Radar.zoom_ticks,
    };
    return true;
}

/// `hud_radar_zoom` (`0x004892F0`): while the rings are moving, steps them once toward the range's
/// (`State.zoomRadar`). It steps while `game_ticks` is short of the tick it keeps `zoom_ticks`
/// ahead, and moves that tick ahead again as it steps, so the rings step every time it runs.
pub fn stepRadarZoom(state: *State, game_ticks: u32) void {
    const zoom = &(state.radar_zoom orelse return);
    if (@as(i32, @bitCast(zoom.next)) <= @as(i32, @bitCast(game_ticks))) return;
    zoom.next = game_ticks +% Radar.zoom_ticks;
    if (zoom.down) state.radar_rings -= 1 else state.radar_rings += 1;
    if (state.radar_rings == zoom.to) state.radar_zoom = null;
}

/// Draws the radar: the contacts below the rings' plane, the rings, shaken, and the contacts above.
pub fn drawRadar(pen: Pen, state: *const State, all: *const create.Objects, speaker: ?u16) Error!void {
    const point = pen.placed(Radar.offset, Radar.across, Radar.down);
    const range = state.radar_range;
    try drawContacts(pen, point, .of(all, range, speaker), .below);
    try pen.shaky(state.radar_rings, pen.moved(point, Radar.rings_offset));
    try drawContacts(pen, point, .of(all, range, speaker), .above);
}

/// The contacts on one side of the rings' plane (`Radar.Contact.plane`): each line a pixel right
/// of the dot, from the dot to the plane, and the dot's shape 2 right of it, the dot kept off the
/// screen's last row; the nav point a cross of four pixels round its dot in the display's white.
fn drawContacts(pen: Pen, point: [2]i32, contacts_in_range: Radar.Contacts, plane: Radar.Plane) Error!void {
    const bottom = @as(i32, @intCast(pen.screen[1])) - 2;
    var contacts = contacts_in_range;
    while (contacts.next()) |contact| {
        if (contact.plane() != plane) continue;
        var dot = pen.moved(point, contact.at);
        dot[1] = std.math.clamp(dot[1], 0, bottom);
        if (contact.look == .nav_point) {
            const white: [4]f32 = .{ 1, 1, 1, pen.colour[3] };
            for ([4][2]i32{ .{ 0, -1 }, .{ 0, 1 }, .{ -1, 0 }, .{ 1, 0 } }) |by| {
                const pixel = pointOf(pen.moved(dot, by));
                pen.line(pixel, pixel, white);
            }
            continue;
        }
        if (contact.height != 0) {
            // The line's far end, a pixel short of the plane.
            const toward: i32 = if (contact.height > 0) -1 else 1;
            const reach = -contact.height - toward;
            const column = pen.moved(dot, .{ 1, 0 });
            pen.line(pointOf(column), pointOf(pen.moved(column, .{ 0, reach })), pen.art.paletteColour(contact.look.line()));
        }
        try pen.shape(contact.look.shape(), pen.moved(dot, .{ 2, 0 }));
    }
}

test leadLine {
    // From five pixels out of the cursor, along the axis the target lies farther on, to the
    // target.
    const line = leadLine(.{ 100, 100 }, .{ 200, 150 }, missile_lock.idle_count, 1).?;
    try std.testing.expectEqual(Point{ 105, 102.5 }, line[0]);
    try std.testing.expectEqual(Point{ 200, 150 }, line[1]);
    // Farther down than across, it leaves by the top or the bottom.
    const steep = leadLine(.{ 100, 100 }, .{ 110, 0 }, missile_lock.idle_count, 1).?;
    try std.testing.expectEqual(95, steep[0][1]);
    // Within the gap there is none.
    try std.testing.expectEqual(null, leadLine(.{ 100, 100 }, .{ 103, 101 }, missile_lock.idle_count, 1));
    // A lock building shortens it at the target's end, to nothing.
    const shortened = leadLine(.{ 100, 100 }, .{ 200, 100 }, 50, 1).?;
    try std.testing.expectApproxEqAbs(200 - 50 * lock_shortening, shortened[1][0], 1e-3);
    try std.testing.expectEqual(null, leadLine(.{ 100, 100 }, .{ 110, 100 }, 0, 1));
}

test Edge {
    const last: [2]i32 = .{ 639, 479 };
    try std.testing.expectEqual(Edge.top, Edge.of(.{ 0, 0 }, last));
    try std.testing.expectEqual(Edge.bottom, Edge.of(.{ 300, 479 }, last));
    try std.testing.expectEqual(Edge.left, Edge.of(.{ 0, 200 }, last));
    try std.testing.expectEqual(Edge.right, Edge.of(.{ 639, 200 }, last));
    // Each edge's shape stands inside the screen from where the line meets it.
    try std.testing.expect(Edge.top.spec().shape[1] > 0 and Edge.bottom.spec().shape[1] < 0);
    try std.testing.expect(Edge.left.spec().shape[0] > 0 and Edge.right.spec().shape[0] < 0);
}

test pointerDirection {
    // A target to the right and below the nose, in the ship's own frame, however it is turned.
    const turned: math.Place = .{ .orientation = math.rotation(.z, std.math.pi / 2.0) };
    const way = pointerDirection(turned, math.transform(turned.orientation, .{ 3, 4, -10 }));
    try std.testing.expectApproxEqAbs(0.6, way[0], 1e-6);
    try std.testing.expectApproxEqAbs(0.8, way[1], 1e-6);
    // Straight behind, it points down.
    try std.testing.expectEqual([2]f32{ 0, 1 }, pointerDirection(.{}, .{ 0, 0, -10 }));
}

/// What `drawTarget`'s tests draw with: no shapes, a font, and a device that keeps what it draws.
const TargetDrawing = struct {
    recorder: device.testing.Recorder,
    art: Art,
    fonts: TargetFonts,
    /// What drawing keeps of the display.
    kept: Drawing = .{},

    fn init(drawing: *TargetDrawing, gpa: Allocator) !void {
        const empty = comptime std.mem.toBytes(spr.Header{ .version = spr.magic.*, .shape_count = 0 });
        const font = try fnt.Font.parse(comptime fnt.testing.font(true));
        drawing.* = .{
            .recorder = .{ .gpa = gpa },
            .art = try .init(gpa, try .parse(&empty), null, null),
            .fonts = .{ .small = .open(font, null), .new = .open(font, null) },
        };
    }

    fn deinit(drawing: *TargetDrawing, gpa: Allocator) void {
        drawing.recorder.deinit();
        drawing.art.deinit(gpa);
        drawing.fonts.small.deinit(gpa);
        drawing.fonts.new.deinit(gpa);
    }

    /// Draws `state`'s target in `scene`, and says where the lead cursor stands.
    fn draw(drawing: *TargetDrawing, gpa: Allocator, state: *const State, scene: TargetScene) !Cursor {
        return drawTarget(&drawing.kept, state, testing.pen(&drawing.art, gpa, drawing.recorder.interface()), &drawing.fonts, scene, .from_tip);
    }

    /// How many lines it has drawn, which are what it draws untextured.
    fn lines(drawing: *const TargetDrawing) usize {
        var count: usize = 0;
        for (drawing.recorder.draws.items) |made| count += @intFromBool(made.state.texture == null);
        return count;
    }
};

test "the player's nav point gets its marker where it stands, when it stands ahead" {
    var t: TargetingTest = undefined;
    try t.init();
    defer t.deinit();
    const all = t.mission.objects;
    const sight = testSight();
    // No nav point, no marker.
    try std.testing.expectEqual(null, navMarkerAt(sight, all));
    // Straight ahead, the marker is in the middle of the screen.
    const ahead = try t.add(.of(.marker), .{ 0, 0, 5000 });
    all.slots[all.player].object.nav_point = .of(@intCast(ahead));
    try std.testing.expectEqual(sight.middle(), navMarkerAt(sight, all).?);
    // Behind, none.
    const behind = try t.add(.of(.marker), .{ 0, 0, -5000 });
    all.slots[all.player].object.nav_point = .of(@intCast(behind));
    try std.testing.expectEqual(null, navMarkerAt(sight, all));
}

test "a target out of sight gets an arrow and a marker" {
    var t: TargetingTest = undefined;
    try t.init();
    defer t.deinit();
    const all = t.mission.objects;
    const behind = try t.add(.of(.sabre), .{ 0, 0, -5000 });
    input.setPlayerTarget(&t.state, all, @intCast(behind), -1, false);
    const gpa = std.testing.allocator;
    var drawing: TargetDrawing = undefined;
    try drawing.init(gpa);
    defer drawing.deinit(gpa);

    // From the cockpit, three lines of the arrow, and no lead cursor.
    const scene: TargetScene = .{ .sight = testSight(), .all = all, .mode = .cockpit };
    try std.testing.expectEqual(Cursor.none, try drawing.draw(gpa, &t.state, scene));
    try std.testing.expectEqual(3, drawing.lines());
    // The chase view draws none.
    drawing.recorder.clear();
    var from_behind = scene;
    from_behind.mode = .chase;
    _ = try drawing.draw(gpa, &t.state, from_behind);
    try std.testing.expectEqual(0, drawing.lines());
}

test "target displays follow the bound pilot and scenario counts" {
    var targeting: TargetingTest = undefined;
    try targeting.init();
    defer targeting.deinit();
    const all = targeting.mission.objects;
    const target = try targeting.add(.of(.sabre), .{ 0, 0, 5000 });
    const empty = try targeting.add(.of(.sabre), .{ 500, 0, 5000 });
    all.players = 3;
    const local = all.joinParticipant(all.player).?;
    const local_ship = all.bindParticipant(local, .of(all, all.player)).?;
    _ = all.bindParticipant(all.joinParticipant(empty).?, .of(all, empty)).?;
    const pilot = all.joinParticipant(target).?;
    const binding = all.bindParticipant(pilot, .of(all, target)).?;
    input.setPlayerTarget(&targeting.state, all, @intCast(target), -1, false);
    const gpa = std.testing.allocator;
    var drawing: TargetDrawing = undefined;
    try drawing.init(gpa);
    defer drawing.deinit(gpa);
    const sprites = try spr.testing.paletteAndShapes(gpa, 17);
    defer gpa.free(sprites);
    var icons: Art = try .init(gpa, try .parse(sprites), null, null);
    defer icons.deinit(gpa);

    // Use the fixture glyph for each digit and check which one each font drew.
    var font = drawing.fonts.new.font;
    var header = font.header.*;
    var offsets: ['2' + 1]u32 = @splat(0);
    @memset(offsets['0'..], font.offsets[1]);
    header.count = offsets.len;
    font.header = &header;
    font.offsets = &offsets;
    drawing.fonts.new = .open(font, null);
    drawing.fonts.small = .open(font, null);

    var snapshot: six_beacons.HudSnapshot = .{};
    snapshot.carriers[0] = binding;
    snapshot.carriers[1] = local_ship;
    snapshot.carriers[2] = local_ship;
    const scene: TargetScene = .{ .all = all, .sight = testSight(), .mode = .cockpit, .beacons = .{ .snapshot = &snapshot, .icons = &icons } };
    _ = try drawing.draw(gpa, &targeting.state, scene);
    try std.testing.expect(icons.images[0x10] != null);
    try std.testing.expect(drawing.fonts.new.images['1'] != null);
    try std.testing.expectEqual(2, drawing.recorder.draws.items.len);
    const slot = &all.slots[target];
    const low, _ = screenBox(scene.sight, slot.drawn, objectBox(&slot.object), 1);
    const corner = pixelOf(low).?;
    // The fixture's shape hangs one pixel left of its anchor. Its digit is two pixels wide.
    const x: f32 = @floatFromInt(corner[0]);
    const y: f32 = @floatFromInt(corner[1]);
    try std.testing.expectEqual(x - 34, drawing.recorder.drawn(0)[0].x);
    try std.testing.expectEqual(y + 2, drawing.recorder.drawn(0)[0].y);
    try std.testing.expectEqual(x - 25, drawing.recorder.drawn(1)[0].x);
    try std.testing.expectEqual(y + 18, drawing.recorder.drawn(1)[0].y);
    var pen = testing.pen(&drawing.art, gpa, drawing.recorder.interface());
    pen.font = &drawing.fonts.small;
    drawing.recorder.clear();
    try scene.beacons.?.drawLocal(pen, all);
    try std.testing.expect(icons.images[0x0B] != null and pen.font.images['2'] != null);
    try std.testing.expectEqual(2, drawing.recorder.draws.items.len);
    try std.testing.expectEqual(294, drawing.recorder.drawn(0)[0].x);
    try std.testing.expectEqual(16, drawing.recorder.drawn(0)[0].y);
    try std.testing.expectEqual(315, drawing.recorder.drawn(1)[0].x);
    try std.testing.expectEqual(56, drawing.recorder.drawn(1)[0].y);

    var window: target_display.Scene = .{ .state = &targeting.state, .all = all, .drawing = &drawing.kept, .beacons = &snapshot };
    try std.testing.expect(all.setParticipantName(pilot, "2"));
    try std.testing.expect(all.setParticipantName(all.playerBinding(empty).?.participant, "Rival"));
    const previous = window.small().?;
    var ordinary = scene;
    ordinary.beacons = null;
    drawing.recorder.clear();
    _ = try drawing.draw(gpa, &targeting.state, ordinary);
    try std.testing.expectEqual(1, drawing.recorder.draws.items.len);
    try std.testing.expectEqual(x - 12, drawing.recorder.drawn(0)[0].x);
    try std.testing.expectEqual(y - 24, drawing.recorder.drawn(0)[0].y);
    input.setPlayerTarget(&targeting.state, all, @intCast(empty), -1, false);
    try std.testing.expectEqual(0, window.small().?.beacons.?);
    try std.testing.expectEqual(1, previous.beacons.?);
    try std.testing.expectEqualStrings("Rival", window.small().?.pilot.?.session.slice());
    _ = try drawing.draw(gpa, &targeting.state, scene);
    try std.testing.expect(drawing.fonts.new.images['0'] != null);

    window.beacons = null;
    try std.testing.expectEqual(null, window.small().?.beacons);
    window.beacons = &snapshot;
    input.setPlayerTarget(&targeting.state, all, @intCast(target), -1, false);
    try std.testing.expect(create.Objects.leaveParticipant(targeting.mission.world(), pilot));
    drawing.recorder.clear();
    _ = try drawing.draw(gpa, &targeting.state, scene);
    try std.testing.expectEqual(0, drawing.recorder.draws.items.len);
    try std.testing.expectEqual(null, window.small().?.beacons);
    const next = all.joinParticipant(target).?;
    _ = all.bindParticipant(next, .of(all, target)).?;
    try std.testing.expect(!all.setParticipantName(pilot, "Late rename"));
    try std.testing.expectEqual(null, window.small().?.pilot);
    try std.testing.expect(all.setParticipantName(next, "Replacement"));
    try std.testing.expectEqualStrings("Replacement", window.small().?.pilot.?.session.slice());
    try std.testing.expectEqualStrings("2", previous.pilot.?.session.slice());
}

test "a hostile target ahead gets the lead cursor, whose point blind fire aims at" {
    var t: TargetingTest = undefined;
    try t.init();
    defer t.deinit();
    const all = t.mission.objects;
    // The player's guns lead a target up to 100 ticks of flight away.
    const laser = &all.gun_stats.types[guns.GunType.of(.laser_cannon).number()];
    laser.speed = 100;
    laser.lifetime = 400;
    const ahead = try t.add(.of(.sabre), .{ 0, 0, 5000 });
    all.slots[ahead].object.side = .hostile;
    all.slots[ahead].object.speed = 20;
    input.setPlayerTarget(&t.state, all, @intCast(ahead), -1, false);
    const gpa = std.testing.allocator;
    var drawing: TargetDrawing = undefined;
    try drawing.init(gpa);
    defer drawing.deinit(gpa);

    const scene: TargetScene = .{ .sight = testSight(), .all = all, .mode = .cockpit };
    try std.testing.expect(try drawing.draw(gpa, &t.state, scene) == .at);
    const lead = ai.leadAim(all, all.player, t.state.target.?, 1).?;
    try std.testing.expectEqual(lead, drawing.kept.lead_point);
    // The game frame works out the same point for blind fire's shots.
    t.state.leadTarget(all);
    try std.testing.expectEqual(lead, t.state.lead_point);
    // A friendly target gets none, and the point stays where it was.
    all.slots[ahead].object.side = .friendly;
    t.state.lead_point = @splat(0);
    t.state.leadTarget(all);
    try std.testing.expectEqual(@as(Vector, @splat(0)), t.state.lead_point);
}

test "a target whose box reaches behind the camera loses its range, not the game" {
    var t: TargetingTest = undefined;
    try t.init();
    defer t.deinit();
    const all = t.mission.objects;
    // A wide ship close ahead, the near face of its box a hair in front of the camera's plane.
    const close = try t.add(.of(.sabre), .{ 0, 0, 1000 });
    all.slots[close].object.bounds_min = .{ .x = -5000, .y = -5000, .z = -999.9999 };
    all.slots[close].object.bounds_max = .{ .x = 5000, .y = 5000, .z = 1000 };
    input.setPlayerTarget(&t.state, all, @intCast(close), -1, false);
    const gpa = std.testing.allocator;
    var drawing: TargetDrawing = undefined;
    try drawing.init(gpa);
    defer drawing.deinit(gpa);
    // Characters as wide as the game's, which a range set to the right of its corner steps back
    // across.
    @memset(&drawing.fonts.new.widths, 8);
    const scene: TargetScene = .{ .sight = testSight(), .all = all, .mode = .cockpit };
    _ = try drawing.draw(gpa, &t.state, scene);
}

test "the radar's contacts" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const all = mission.objects;
    const player = try mission.add(.of(.predator), @splat(0));
    try std.testing.expect(try aigeneric.push(mission.orders(), player, .player_control, .none));
    // Ahead and a little below, the target; to the right and above, a hostile ship; a friend;
    // and a hostile ship out of reach of the widest range.
    const target = try mission.add(.of(.sabre), .{ 0, 11000, 99000 });
    const hostile = try mission.add(.of(.sabre), .{ 33000, -22000, 0 });
    const friend = try mission.add(.of(.predator), .{ 0, 0, -66000 });
    _ = try mission.add(.of(.sabre), .{ 0, 0, 300000 });
    for ([_]u16{ target, hostile, friend, 4 }) |index| mission.slot(index).object.flags.targetable = true;
    mission.slot(player).orders[0].target = .at(all, target, null);

    var contacts: Radar.Contacts = .of(all, 2, null);
    const ahead = contacts.next().?;
    try std.testing.expectEqual(Radar.Look.target, ahead.look);
    // Ahead is up the screen: 99000 over 330000 of 43 pixels, lowered by its height, 1 below.
    try std.testing.expectEqual(1, ahead.height);
    try std.testing.expectEqual([2]i32{ 0, -13 + 1 }, ahead.at);
    const right = contacts.next().?;
    try std.testing.expectEqual(Radar.Look.hostile, right.look);
    try std.testing.expectEqual(-2, right.height);
    try std.testing.expectEqual(7, right.at[0]);
    const behind = contacts.next().?;
    try std.testing.expectEqual(Radar.Look.other, behind.look);
    try std.testing.expectEqual(9, behind.at[1]);
    try std.testing.expectEqual(null, contacts.next());

    // The ship whose line the radio's window names shows as that, unless it is the target.
    contacts = .of(all, 2, hostile);
    try std.testing.expectEqual(Radar.Look.target, contacts.next().?.look);
    try std.testing.expectEqual(Radar.Look.speaker, contacts.next().?.look);
    contacts = .of(all, 2, target);
    try std.testing.expectEqual(Radar.Look.target, contacts.next().?.look);

    // The closest range reaches less far, past the target, and draws closer at its own scale.
    contacts = .of(all, 0, null);
    try std.testing.expectEqual(Radar.Contact{ .at = .{ 15, -4 }, .height = -4, .look = .hostile, .slot = hostile }, contacts.next().?);
    try std.testing.expectEqual(Radar.Look.other, contacts.next().?.look);
    try std.testing.expectEqual(null, contacts.next());
    // A cloaked hostile, or anything exploding, is not shown.
    mission.slot(target).object.flags.cloaked = true;
    mission.slot(friend).object.flags.exploding = true;
    contacts = .of(all, 2, null);
    try std.testing.expectEqual(Radar.Look.hostile, contacts.next().?.look);
    try std.testing.expectEqual(null, contacts.next());
}

test nextRadarRange {
    var state: State = .{};
    // From the widest range the key comes round to the closest, whose rings are one; the rings
    // step there a shape a frame.
    try std.testing.expect(nextRadarRange(&state, .cockpit, 1000));
    try std.testing.expectEqual(0, state.radar_range);
    for (0..9) |_| stepRadarZoom(&state, 1000);
    try std.testing.expectEqual(0x162, state.radar_rings);
    // While they move, the key does nothing.
    try std.testing.expect(!nextRadarRange(&state, .cockpit, 1000));
    try std.testing.expectEqual(0, state.radar_range);
    stepRadarZoom(&state, 1000);
    try std.testing.expectEqual(0x161, state.radar_rings);
    try std.testing.expectEqual(null, state.radar_zoom);
    // The next range steps up to two rings; outside the view ahead the key does nothing.
    try std.testing.expect(!nextRadarRange(&state, .cockpit_rear, 1000));
    try std.testing.expectEqual(0, state.radar_range);
    try std.testing.expect(nextRadarRange(&state, .cockpit, 1000));
    for (0..5) |_| stepRadarZoom(&state, 1000);
    try std.testing.expectEqual(0x166, state.radar_rings);
    try std.testing.expectEqual(null, state.radar_zoom);
}

test "Radar.ringsAt" {
    // Each range's rings stand at the range, and the shapes between them in fifths of a range.
    for (Radar.range_rings, 0..) |rings, range| {
        try std.testing.expectEqual(@as(f32, @floatFromInt(range)), Radar.ringsAt(rings));
    }
    try std.testing.expectApproxEqAbs(0.4, Radar.ringsAt(Radar.range_rings[0] + 2), 1e-6);
    try std.testing.expectApproxEqAbs(1.8, Radar.ringsAt(Radar.range_rings[2] - 1), 1e-6);
}

test Cluster {
    // At nothing a marker rides the foot of the left arc, left of the circle's centre and below
    // it; at full it rides near the top.
    const empty = Cluster.markerOffset(0);
    try std.testing.expect(empty[0] < 0 and empty[1] > 0);
    const full = Cluster.markerOffset(1);
    try std.testing.expect(full[0] < 0 and full[1] < 0);
    try std.testing.expectEqual([2]i32{ -95, 60 }, empty);
    // Full guns light the whole charge arc; none light nothing of it.
    try std.testing.expectEqual(0, Cluster.chargeLevel(50, 50));
    try std.testing.expectEqual(0x8A, Cluster.chargeLevel(0, 50));
    try std.testing.expectEqual(0x8A / 2, Cluster.chargeLevel(25, 50));
    try std.testing.expectEqual(0x8A, Cluster.chargeLevel(10, 0));
    // The throttle counts by its size, the speed by its share of the top speed, each to 1.
    try std.testing.expectEqual([2]f32{ 1, 0.5 }, Cluster.shares(.{ .throttle = -1.5, .speed = 50, .max_speed = 100, .charge = 0, .full_charge = 0 }));
    try std.testing.expectEqual([2]f32{ 0.25, 1 }, Cluster.shares(.{ .throttle = 0.25, .speed = 300, .max_speed = 100, .charge = 0, .full_charge = 0 }));
}

test "the arcs part as the screen widens" {
    // At 640 across the arcs stand 100 either side of the middle; at 1024, 160; at 1366, 213,
    // the fraction cut off.
    try std.testing.expectEqual(100, Cluster.apart(640));
    try std.testing.expectEqual(160, Cluster.apart(1024));
    try std.testing.expectEqual(213, Cluster.apart(1366));
}

test "the sight glides back to the middle" {
    var drawing: Drawing = .{ .sight = .{ 300, 250 } };
    // With a target off the reach of blind fire, the sight moves a pixel a tick toward the
    // middle, and rests within two of it.
    var recorder: device.testing.Recorder = .{ .gpa = std.testing.allocator };
    defer recorder.deinit();
    var art: Art = .{ .set = undefined, .images = &.{}, .pictured = &.{}, .zero_drawn = &.{} };
    const pen = testing.pen(&art, std.testing.allocator, recorder.interface());
    const aims = try drawReticle(&drawing, pen, .chase, .{ .at = .{ 600, 400 } }, .on, 10);
    try std.testing.expect(!aims);
    try std.testing.expectEqual([2]i32{ 310, 240 }, drawing.sight.?);
    // Within its reach, blind fire takes the target.
    try std.testing.expect(try drawReticle(&drawing, pen, .chase, .{ .at = .{ 350, 260 } }, .on, 10));
    try std.testing.expectEqual([2]i32{ 350, 260 }, drawing.sight.?);
    // A gun it does not aim leaves the sight where it is.
    _ = try drawReticle(&drawing, pen, .chase, .{ .at = .{ 350, 260 } }, .excluded, 10);
    try std.testing.expectEqual([2]i32{ 350, 260 }, drawing.sight.?);
    // A cursor beyond the screen's reach is as far as can be: the sight glides back.
    try std.testing.expect(!try drawReticle(&drawing, pen, .chase, .beyond, .on, 10));
    try std.testing.expectEqual([2]i32{ 340, 250 }, drawing.sight.?);
    try std.testing.expect(!drawing.reticle_bright);
}

test pixelOf {
    try std.testing.expectEqual([2]i32{ 320, 240 }, pixelOf(.{ 320.4, 239.6 }).?);
    // Beyond the screen's reach, as a point a hair in front of the camera's plane projects, and
    // no number at all, count no pixel.
    try std.testing.expectEqual(null, pixelOf(.{ 3.2e9, 240 }));
    try std.testing.expectEqual(null, pixelOf(.{ 320, -std.math.inf(f32) }));
    try std.testing.expectEqual(null, pixelOf(.{ std.math.nan(f32), 240 }));
}

test "an object a hair in front of the camera's plane stands far from the reticle" {
    var t: TargetingTest = undefined;
    try t.init();
    defer t.deinit();
    const all = t.mission.objects;
    _ = try t.add(.of(.sabre), .{ 1000, 1000, 0.0001 });
    try std.testing.expectEqual(null, testSight().pixel(testSight().view(.{ 1000, 1000, 0.0001 })));
    try std.testing.expectEqual(null, underReticle(all, .{ .sight = testSight(), .scale = 1 }));
    // One dead ahead after it is still found.
    const ahead = try t.add(.of(.sabre), .{ 0, 0, 5000 });
    try std.testing.expectEqual(ahead, underReticle(all, .{ .sight = testSight(), .scale = 1 }).?);
}

test Beeps {
    var heard: hog_snd.testing.Speaker = undefined;
    const bank = comptime hog_snd.testing.bank(Beep.first_sample + std.enums.values(Beep).len);
    try heard.init(4, &bank);
    defer heard.deinit();
    var beeps: Beeps = .{};

    // Outside the cockpit's views nothing is heard, and the sounds asked for are let go.
    beeps.add(.opens);
    beeps.play(&heard.asked, .chase);
    heard.heard();
    try std.testing.expect(!heard.playing());
    try std.testing.expectEqual(0, beeps.slice().len);
    // From the cockpit they are.
    beeps.add(.opens);
    beeps.play(&heard.asked, .cockpit_left);
    heard.heard();
    try std.testing.expect(heard.playing());

    // Past as many as a frame asks for, a sound is left out.
    for (0..Beeps.capacity + 1) |_| beeps.add(.done);
    try std.testing.expectEqual(Beeps.capacity, beeps.slice().len);
}

test "the enemy lock's warning" {
    var heard: hog_snd.testing.Speaker = undefined;
    const bank = comptime hog_snd.testing.bank(1);
    try heard.init(2, &bank);
    const sound = &heard.sound;
    var drawing: Drawing = .{};

    // With the light, the warning plays on its voice.
    drawing.warnOfLock(sound, true, false);
    try std.testing.expect(sound.voicePlaying(lock_warning_voice));
    try std.testing.expectEqual(lock_warning_voice, drawing.lock_warning.?);
    // A missile homing keeps it going as the light goes out; without one it ends.
    drawing.warnOfLock(sound, false, true);
    try std.testing.expect(sound.voicePlaying(lock_warning_voice));
    drawing.warnOfLock(sound, false, false);
    try std.testing.expect(!sound.voicePlaying(lock_warning_voice));
    try std.testing.expectEqual(null, drawing.lock_warning);
}

test Interference {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    _ = try mission.add(.of(.predator), @splat(0));
    const world = mission.world();
    var state: State = .{};
    var drawing: Drawing = .{};
    const shown = &drawing.interference;

    // Still, the display doesn't shake; a hit shakes it, once drawing takes it up.
    try std.testing.expectEqual(null, shown.shake(1, &mission.random));
    mission.clock.frame_start = 100;
    state.startInterference(world);
    try std.testing.expectEqual(0, shown.level);
    drawing.takeUp(&state);
    try std.testing.expectEqual(Interference.hit_level, shown.level);
    try std.testing.expect(shown.shake(1, &mission.random) != null);
    // It fades by `fade_per_tick` a tick since it last faded, to nothing.
    shown.faded_at = 100;
    shown.fade(120);
    try std.testing.expectApproxEqAbs(Interference.hit_level - 20 * Interference.fade_per_tick, shown.level, 1e-6);
    const level = shown.level;
    shown.fade(60);
    try std.testing.expectEqual(level, shown.level);
    shown.fade(1000);
    try std.testing.expectEqual(0, shown.level);
    // A mission's start puts it out, and a hit after the start sets it going again.
    state.startInterference(world);
    drawing.takeUp(&state);
    state.reset(0);
    drawing.takeUp(&state);
    try std.testing.expectEqual(0, shown.level);
    state.reset(0);
    state.startInterference(world);
    drawing.takeUp(&state);
    try std.testing.expectEqual(Interference.hit_level, shown.level);
}

test rowShift {
    var random: Random = .{};
    try std.testing.expectEqual(0, rowShift(0, &random));
    try std.testing.expectEqual(0, rowShift(1, null));
    for (0..20) |_| {
        const shift = rowShift(2, &random);
        try std.testing.expect(shift >= 0 and shift <= 2 * row_reach);
    }
}

test "a shaken image is drawn a row at a time" {
    var recorder: device.testing.Recorder = .{ .gpa = std.testing.allocator };
    defer recorder.deinit();
    const into = recorder.interface();
    var texels: [2 * 3 * 4]u8 = @splat(0xFF);
    var level = [_]srtexture.Level{.{ .width = 2, .height = 3, .texels = &texels }};
    var image: srtexture.Image = .{ .levels = &level };
    var random: Random = .{};

    drawImage(into, &image, .{ 0, 0 }, .{ 1, 1, 1, 1 }, 1, .{});
    try std.testing.expectEqual(1, recorder.draws.items.len);
    const shake: Shake = .{ .hit_shake = 1, .interference = 0.3, .random = &random };
    drawImage(into, &image, .{ 0, 0 }, .{ 1, 1, 1, 1 }, 1, .{ .shake = shake });
    try std.testing.expectEqual(1 + 3, recorder.draws.items.len);
}

test "a mod's picture replaces a shape, drawn over the shape's rectangle" {
    const gpa = std.testing.allocator;
    const bytes = try spr.testing.paletteAndShape(gpa);
    defer gpa.free(bytes);
    // A picture for the set's shape in block 1, at four times the resolution.
    var written: std.Io.Writer.Allocating = .init(gpa);
    defer written.deinit();
    try png.writeRgba(gpa, &written.writer, 12, 8, &@as([12 * 8 * 4]u8, @splat(0xFF)));
    const pictures: srtexture.testing.Pictures = .{ .held = &.{.{ .name = "set_001.png", .bytes = written.written() }} };
    var art: Art = try .init(gpa, try .parse(bytes), null, .{ .files = pictures.files(), .set = "interface\\SET.SPR" });
    defer art.deinit(gpa);
    var own: Art = try .init(gpa, try .parse(bytes), null, null);
    defer own.deinit(gpa);

    var recorder: device.testing.Recorder = .{ .gpa = gpa };
    defer recorder.deinit();
    const into = recorder.interface();
    // At twice the size from (10, 20), the picture covers the shape's three by two pixels,
    // starting one pixel left of the point, like the shape itself.
    for ([_]*Art{ &art, &own }) |drawn| {
        try drawShape(drawn, gpa, into, 1, .{ 10, 20 }, .{ 1, 1, 1, 1 }, 2);
        const corners = recorder.last();
        try std.testing.expectEqual(8, corners[0].x);
        try std.testing.expectEqual(20, corners[0].y);
        try std.testing.expectEqual(14, corners[2].x);
        try std.testing.expectEqual(24, corners[2].y);
    }
    // The picture's pixels, with its mipmaps generated.
    try std.testing.expectEqual(12, art.images[1].?.width());
    try std.testing.expectEqual(4, art.images[1].?.levels.len);
    try std.testing.expectEqual(3, own.images[1].?.width());

    // When the display shakes, the shape is drawn one row at a time.
    var random: Random = .{};
    const before = recorder.draws.items.len;
    try drawShapeWith(&art, gpa, into, 1, .{ 10, 20 }, .{ 1, 1, 1, 1 }, 2, .{ .shake = .{ .hit_shake = 1, .interference = 0, .random = &random } });
    try std.testing.expectEqual(before + 2, recorder.draws.items.len);
}

test "Art.Pictures.first" {
    const gpa = std.testing.allocator;
    const bytes = try spr.testing.paletteAndShape(gpa);
    defer gpa.free(bytes);
    // A ship type's pictures, numbered from the shape they start at: picture 0 for shape 1.
    var written: std.Io.Writer.Allocating = .init(gpa);
    defer written.deinit();
    try png.writeRgba(gpa, &written.writer, 12, 8, &@as([12 * 8 * 4]u8, @splat(0xFF)));
    const pictures: srtexture.testing.Pictures = .{ .held = &.{.{ .name = "wire_000.png", .bytes = written.written() }} };
    var art: Art = try .init(gpa, try .parse(bytes), null, .{ .files = pictures.files(), .set = "wire", .first = 1 });
    defer art.deinit(gpa);
    try std.testing.expectEqual(12, (try art.image(gpa, 1)).?.width());
    // A shape before the first has no picture.
    try std.testing.expectEqual(null, try art.picture(gpa, 0));
}

test "a shape's pixels of index 0 show as the art has them" {
    const gpa = std.testing.allocator;
    const bytes = try spr.testing.paletteAndShape(gpa);
    defer gpa.free(bytes);
    // The shape's first row a run of index 0; its second skips two pixels and draws one.
    bytes[bytes.len - 7] = 0;
    const clear = [_]u8{ 0, 0, 0, 0, 0, 255 };
    const drawn = [_]u8{ 255, 255, 255, 0, 0, 255 };
    for ([_]Art.IndexZero{ .clear, .drawn }, [_][6]u8{ clear, drawn }) |index_zero, alphas| {
        var art: Art = try .init(gpa, try .parse(bytes), null, null);
        defer art.deinit(gpa);
        art.index_zero = index_zero;
        const image = (try art.image(gpa, 1)).?;
        for (alphas, 0..) |alpha, pixel| try std.testing.expectEqual(alpha, image.levels[0].texels[pixel * 4 + 3]);
    }
    // In a set that leaves them clear, one shape can draw them, its image made again.
    var art: Art = try .init(gpa, try .parse(bytes), null, null);
    defer art.deinit(gpa);
    _ = try art.image(gpa, 1);
    art.drawZero(gpa, 1);
    const image = (try art.image(gpa, 1)).?;
    for (drawn, 0..) |alpha, pixel| try std.testing.expectEqual(alpha, image.levels[0].texels[pixel * 4 + 3]);
}

test "an image cut to a clip keeps the part of it inside" {
    var recorder: device.testing.Recorder = .{ .gpa = std.testing.allocator };
    defer recorder.deinit();
    const into = recorder.interface();
    var texels: [4 * 2 * 4]u8 = @splat(0xFF);
    var level = [_]srtexture.Level{.{ .width = 4, .height = 2, .texels = &texels }};
    var image: srtexture.Image = .{ .levels = &level };

    // Its right half cut away: the texture's right edge moves to its middle.
    drawImage(into, &image, .{ 10, 20 }, .{ 1, 1, 1, 1 }, 1, .{ .clip = .{ .left = 0, .top = 0, .right = 12, .bottom = 100 } });
    const corners = recorder.last();
    try std.testing.expectEqual(12, corners[1].x);
    try std.testing.expectEqual(0.5, corners[1].u);
    try std.testing.expectEqual(1, corners[2].v);
    // Wholly outside, nothing is drawn.
    recorder.clear();
    drawImage(into, &image, .{ 10, 20 }, .{ 1, 1, 1, 1 }, 1, .{ .clip = .{ .left = 50, .top = 0, .right = 60, .bottom = 100 } });
    try std.testing.expectEqual(0, recorder.draws.items.len);
}
