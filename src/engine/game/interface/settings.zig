//! OpenReliant's settings screen (`Settings`), which stands in for the original's settings screens
//! wherever they open: GAME OPTIONS' and the in-game options' AUDIO, CONTROL DEVICES and VIDEO
//! (screens 3, 16 and 15 of the front end), and the pause menu's. It is laid out as the original's
//! are, on the front end's screen with their shapes (`shapes_name`), with a tab for each in place
//! of their titles, and their buttons: OK and MAIN MENU, or CONTINUE in the pause menu, RESET
//! DEFAULTS and CANCEL CHANGES, which act on the tab shown.
//!
//! The tabs: the audio ([`settings/audio.zig`](settings/audio.zig)), the controls
//! ([`settings/controls.zig`](settings/controls.zig)), and the video
//! ([`settings/video.zig`](settings/video.zig)), a page of the menus' toolkit (`ui.page`) that holds
//! the game's video settings and OpenReliant's graphics options.

const std = @import("std");
const builtin = @import("builtin");
const Allocator = std.mem.Allocator;

const input = @import("../../input.zig");
const mod_options = @import("mod_options.zig");
const winmain = @import("../winmain.zig");
const profile = @import("../../profile.zig");
const device = @import("../../surrender/srd3d/device.zig");
const HdrLevels = device.HdrLevels;
const srapi = @import("../../surrender/surrenderlib/srapi.zig");
const camera = @import("../camera.zig");
const explode = @import("../explode.zig");
const guns = @import("../guns.zig");
const xtrabits = @import("../xtrabits.zig");
const hud = @import("../hud.zig");
const hog_snd = @import("../hog_snd.zig");
const canvas_module = @import("canvas.zig");
const Canvas = canvas_module.Canvas;
const Pointer = canvas_module.Pointer;

const dialog = @import("dialog.zig");
const menus = @import("menus.zig");
const skin = @import("skin.zig");
const ui = @import("../../ui.zig");
const Area = ui.layout.Area;

pub const audio = @import("settings/audio.zig");
pub const controls = @import("settings/controls.zig");
pub const video = @import("settings/video.zig");

const log = std.log.scoped(.interface);

/// The shapes the screen draws with: the audio and video screens' (`audio_screen`, `0x0042DAC4`),
/// which hold the controls screen's widgets too, but for the buttons, which take a smoother palette
/// than screen 16's own.
pub const shapes_name = "interface\\frntend5.spr";

/// The tabs, in the order the strip shows them.
pub const Tab = enum {
    audio,
    controls,
    video,

    /// The words that name it: its page's title, the string the menus' icon for it has unless a
    /// load script changed it (`records.ui_pages`).
    fn ref(tab: Tab) ui.text.Ref {
        return menus.pageOf(switch (tab) {
            .audio => .audio,
            .controls => .controls,
            .video => .video,
        }).title;
    }

    /// Its label, where the game's screens write their titles (`0x0042CDA9`), each above its
    /// icon's column in GAME OPTIONS (`0x0042B320` on), found round it, as wide as it is. The one
    /// of the tab shown is bright, and another turns gold under the pointer. With `mods` tabs of
    /// mods' pages after the game's three, the strip spaces them all evenly (`stripItem`).
    fn item(tab: Tab, shown: bool, mods: usize) ui.sheet.Item {
        if (mods != 0) return stripItem(tab.ref(), @backingInt(tab), game_tabs + mods, shown);
        const centre: i32, const half_width: i32 = switch (tab) {
            .audio => .{ 133, 50 },
            .controls => .{ 320, 80 },
            .video => .{ 511, 50 },
        };
        const label: ui.sheet.Label = .{ .ref = tab.ref(), .at = .{ centre, title_y }, .alignment = .centre, .font = .large };
        return .{
            .area = .{ .x = centre - half_width, .y = title_y - tab_above, .width = 2 * half_width, .height = tab_height },
            .label = if (shown) label.lighting(.bright).coloured(.bright) else label.lighting(.notice),
        };
    }
};

const game_tabs = std.enums.values(Tab).len;

/// The most tabs of mods' pages the strip shows after the game's three. A label that is wider
/// than its share of the strip is drawn narrower.
pub const most_mod_tabs = 5;

/// The strip while mods' pages are tabs: as wide as the page under it (`menus.settings`).
const strip: Area = .{ .x = 45, .y = title_y - tab_above, .width = 552, .height = tab_height };

/// The label `index` of a strip of `count` that are spaced evenly: centred in its share of the
/// strip, made to fit it less the menus' inset, and found over the whole of its share.
///
/// **Improvement:** the game has three tabs. A mod's page whose `parent` is `"settings"` adds one.
fn stripItem(ref: ui.text.Ref, index: usize, count: usize, shown: bool) ui.sheet.Item {
    const width = @divTrunc(strip.width, @as(i32, @intCast(count)));
    const left = strip.x + width * @as(i32, @intCast(index));
    const fitted: ui.sheet.Label = .{ .ref = ref, .at = .{ left + @divTrunc(width, 2), title_y }, .alignment = .centre, .font = .large };
    const label = fitted.fitted(width - menus.inset);
    return .{
        .area = .{ .x = left, .y = strip.y, .width = width, .height = strip.height },
        .label = if (shown) label.lighting(.bright).coloured(.bright) else label.lighting(.notice),
    };
}

/// The labels' row, and where the pointer finds a label: from a little above it, as high as the
/// large font's letters.
pub const title_y = 95;
const tab_above = 4;
const tab_height = 20;

/// The menu the screen opened from, which its second button and its movies follow.
pub const From = enum { game_options, in_game_options, pause_menu };

/// How the screen ends: OK, or Escape, back to the menu it opened from; MAIN MENU to the main menu;
/// CONTINUE back to the mission.
pub const End = enum { back, main_menu, continue_mission };

/// The movie that leads into the screen from `from` on `tab`, and the background it shows: the one
/// GAME OPTIONS plays as an icon is chosen, which fades the icons out of its picture (`0x0042A798`,
/// `0x0042A7C9`), and the in-game options' (`0x0043973A`, `0x00439770`, `0x0043978B`). The pause
/// menu has neither: the screen stands over the mission.
pub fn opening(from: From, tab: Tab) ?struct { movie: []const u8, background: []const u8 } {
    return switch (from) {
        .game_options => .{ .movie = "interface\\optfade.bik", .background = "interface\\optfade.tga" },
        .in_game_options => .{ .movie = "interface\\igofade.bik", .background = switch (tab) {
            .audio, .video => "interface\\igoptfad.tga",
            .controls => "interface\\igofade.tga",
        } },
        .pause_menu => null,
    };
}

/// OpenReliant's own options the screen shows, which the driver keeps: how it reads them, and has a
/// change written to `starlancer.ini`'s `[OpenReliant]` and applied at once.
pub const Own = struct {
    /// The mods' pages of options, whose tabs the screen shows; none shows no mod's tab.
    pages: ?mod_options.Pages = null,
    /// The characters typed into the window, which a mod's text option takes.
    typed: ?*winmain.Typed = null,
    context: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        audio: *const fn (context: *anyopaque) Audio,
        setAudio: *const fn (context: *anyopaque, audio: Audio) void,
        display: *const fn (context: *anyopaque) Display,
        setDisplay: *const fn (context: *anyopaque, chosen: Display.Chosen) void,
        graphics: *const fn (context: *anyopaque) Graphics,
        setGraphics: *const fn (context: *anyopaque, chosen: Graphics.Chosen) void,
    };

    /// The sound's options: how OpenAL Soft renders the 3D sounds, for headphones (HRTF) by the
    /// output, always or never; its reverb; and the master bus's compressor.
    pub const Audio = struct {
        hrtf: Hrtf = .auto,
        reverb: bool = true,
        compressor: bool = true,
        /// Whether OpenAL Soft plays the sound, whose the HRTF and the reverb are; the software
        /// Miles of `--original` has neither.
        openal: bool = true,
    };

    pub const Hrtf = enum { auto, on, off };

    /// The display's options and the check for a newer release, which the video tab's rows hold:
    /// what the screen chooses, and what the driver tells, which choosing leaves as it is.
    pub const Display = struct {
        chosen: Chosen = .{},
        told: Told = .{},

        pub const Chosen = struct {
            /// The size the frames are drawn at.
            size: device.FrameSize = .window,
            /// Whether the window fills the display.
            fullscreen: bool = false,
            /// Frames a second at most: null for the display's rate where vsync is off, 0 for no
            /// limit.
            frame_rate: ?f32 = null,
            /// Whether the display paces the frames.
            vsync: bool = true,
            /// How far the views the player flies in see up and down, in degrees
            /// (`camera.factorsFor`).
            field_of_view: f32 = camera.original_field_of_view,
            /// Whether OpenReliant checks for a newer release of itself as it starts, which the
            /// main menu shows the player (`main_menu.Release`), and whether the mods screen reads
            /// the catalogue of mods for updates to the installed mods (`mod_manager`).
            update_check: bool = true,
        };

        pub const Told = struct {
            /// The window's own size, which a share of it is of.
            window: [2]u32 = canvas_module.size,
            /// The display's refresh rate, where it is known.
            refresh_rate: ?f32 = null,
        };
    };

    /// The graphics' options: what the screen chooses; what the game runs with of those that take
    /// effect at the next start, which choosing leaves as it is; and the most samples a pixel the
    /// GPU draws with.
    pub const Graphics = struct {
        chosen: Chosen = .{},
        running: Running = .{},
        most_samples: u8 = 8,
        /// Whether HDR's brightness can be set: not on macOS, which sets white itself.
        hdr_levels: bool = builtin.target.os.tag != .macos,

        pub const Chosen = struct {
            /// Whether the original's look and sound lie beneath the options, as `--original` gives
            /// them: what the screen has no row for follows it.
            original: bool = false,
            /// The game's own details (`winmain.Details`), which the presets leave at their
            /// highest.
            texture_detail: xtrabits.TextureDetail = .high,
            graphic_detail: explode.Detail = .high,
            light_maps: bool = true,
            pixel_lighting: bool = true,
            linear_light: bool = true,
            /// Whether the material maps of mod textures are used.
            materials: bool = true,
            shadows: Shadows = .high,
            cockpit_shadows: bool = true,
            shot_lights: guns.ShotLights = .every_shot,
            /// Whether the steady lights of ships and stations shine as lights rather than baked
            /// into their hulls (`srofiles.Settings.real_lights`).
            real_lights: bool = true,
            bloom: bool = true,
            /// Whether the sun's light is drawn in the space between the ships: its shafts, its
            /// glare and the glow of dust.
            volumetric_light: bool = true,
            /// Whether highlights go brighter than white on a display in HDR.
            hdr: bool = true,
            /// How bright white and the highlights are in HDR.
            hdr_white: HdrLevels.Nits = .system,
            hdr_peak: HdrLevels.Nits = .system,
            dither: bool = true,
            filter: Filter = .crisp,
            /// Samples a pixel, for smooth edges: 1, 2, 4 or 8.
            samples: u8 = 4,
            sixteen_bit: bool = false,
            smooth_motion: bool = true,
            /// Whether the interface's text is drawn from outline fonts.
            outline_fonts: bool = true,
            /// How large the display and the pause menu are drawn.
            ui_scale: hud.UiScale = .{},
            /// Whether the mods' shaders draw.
            mod_effects: bool = true,

            /// The options the presets leave as they are: the UI's scale and HDR's brightness, which
            /// suit the player's display rather than make a look, and the mods' shaders, which are
            /// part of the mods, like their textures.
            pub const kept = [_][]const u8{ "ui_scale", "hdr_white", "hdr_peak", "mod_effects" };

            /// The preset these options match, if any, whatever the options it keeps.
            pub fn preset(chosen: Chosen) ?Preset {
                for (std.enums.values(Preset)) |each| if (std.meta.eql(chosen, chosen.withPreset(each))) return each;
                return null;
            }

            /// The options of `wanted`, keeping `chosen`'s that the presets leave alone.
            pub fn withPreset(chosen: Chosen, wanted: Preset) Chosen {
                var applied = wanted.chosen();
                inline for (kept) |name| @field(applied, name) = @field(chosen, name);
                return applied;
            }
        };

        /// What the game runs with of the options that take effect at the next start: the base,
        /// the game's details, linear light, 16-bit colour and HDR, which change the GPU's formats,
        /// and the fonts.
        pub const Running = struct {
            original: bool = false,
            texture_detail: xtrabits.TextureDetail = .high,
            graphic_detail: explode.Detail = .high,
            light_maps: bool = true,
            real_lights: bool = true,
            linear_light: bool = true,
            sixteen_bit: bool = false,
            hdr: bool = true,
            outline_fonts: bool = true,

            /// What a game started with `chosen` runs with.
            pub fn of(chosen: Chosen) Running {
                var running: Running = undefined;
                inline for (@typeInfo(Running).@"struct".field_names) |name| @field(running, name) = @field(chosen, name);
                return running;
            }
        };

        pub const Shadows = enum { off, low, high };
        pub const Filter = enum { original, trilinear, crisp };

        /// The options at either end: the original's look, and OpenReliant's, every improvement on.
        pub const Preset = enum {
            original,
            modern,

            /// Its options: OpenReliant's defaults, or `--original`'s.
            pub fn chosen(preset: Preset) Chosen {
                return switch (preset) {
                    .modern => .{},
                    .original => .{
                        .original = true,
                        .pixel_lighting = false,
                        .linear_light = false,
                        .materials = false,
                        .shadows = .off,
                        .shot_lights = .latest_two,
                        .real_lights = false,
                        .bloom = false,
                        .volumetric_light = false,
                        .hdr = false,
                        .dither = false,
                        .filter = .original,
                        .samples = 1,
                        .sixteen_bit = true,
                        .smooth_motion = false,
                        .outline_fonts = false,
                    },
                };
            }
        };

        /// Whether an option that takes effect at the next start differs from what the game runs
        /// with.
        pub fn waits(options: Graphics) bool {
            return !std.meta.eql(Running.of(options.chosen), options.running);
        }
    };

    pub fn audio(own: Own) Audio {
        return own.vtable.audio(own.context);
    }

    pub fn setAudio(own: Own, chosen: Audio) void {
        own.vtable.setAudio(own.context, chosen);
    }

    pub fn display(own: Own) Display {
        return own.vtable.display(own.context);
    }

    pub fn setDisplay(own: Own, chosen: Display.Chosen) void {
        own.vtable.setDisplay(own.context, chosen);
    }

    pub fn graphics(own: Own) Graphics {
        return own.vtable.graphics(own.context);
    }

    pub fn setGraphics(own: Own, chosen: Graphics.Chosen) void {
        own.vtable.setGraphics(own.context, chosen);
    }
};

/// The game's video settings, where the driver keeps them, which the video changes.
pub const Video = struct {
    /// What the camera views, whose cockpit setting is the options' (`cockpit_mode_setting`),
    /// which a mission starts in.
    viewing: *camera.Viewing,
    /// Surrender's state, whose brightness (`sr + 0x15FA`) the device's gamma ramp follows.
    surrender: *srapi.Context,
    /// Whether the device has a gamma ramp (`sr + 0x38` bit 0), without which the brightness is
    /// hidden.
    gamma: bool,
    /// Whether the movies between the front end's screens play (`transitions`, `0x005D5E80`).
    transitions: *bool,
};

/// The movie played as the screen, opened from `from`, ends by `end`: back, the icons fade in again
/// (`0x0042C4E2`, `0x0042C4EB`); to the main menu, the menu's own movie (`0x0042C541`,
/// `0x0042C54A`).
pub fn leavingMovie(from: From, end: End) ?[]const u8 {
    return switch (from) {
        .game_options => switch (end) {
            .back => "interface\\optfade2.bik",
            .main_menu => "interface\\opfad2mm.bik",
            .continue_mission => null,
        },
        .in_game_options => switch (end) {
            .back => "interface\\igofade2.bik",
            .main_menu => "interface\\igof2mm.bik",
            .continue_mission => null,
        },
        .pause_menu => null,
    };
}

/// The buttons, which the original's settings screens share.
pub const Button = enum {
    ok,
    /// MAIN MENU, or CONTINUE in the pause menu, as the pause menu's own screens have it.
    leave,
    reset_defaults,
    cancel_changes,

    /// Where the pointer finds it (`0x0042B69A` on), and where its shape and its label stand
    /// (`0x0042D019` on).
    pub fn rect(button: Button) Area {
        return switch (button) {
            .ok => .{ .x = 199, .y = 422, .width = 120, .height = 15 },
            .leave => .{ .x = 199, .y = 443, .width = 120, .height = 15 },
            .reset_defaults => .{ .x = 329, .y = 422, .width = 100, .height = 15 },
            .cancel_changes => .{ .x = 329, .y = 443, .width = 100, .height = 15 },
        };
    }

    /// The button with the label the screens give it, MAIN MENU or CONTINUE as `from` says.
    pub fn shown(button: Button, from: From) ui.sheet.Item {
        return button.labelled(.{ .string = switch (button) {
            .ok => 0x316,
            .leave => if (from == .pause_menu) continue_string else main_menu_string,
            .reset_defaults => 0x183,
            .cancel_changes => 0x5A9,
        } });
    }

    /// The button in its place with `text` as its label: the left column's labels end left of
    /// their shapes, and the right column's start right of them.
    pub fn labelled(button: Button, text: ui.text.Ref) ui.sheet.Item {
        const at: [2]i32, const label: ui.sheet.Label = switch (button) {
            .ok => .{ .{ 299, 422 }, .{ .ref = text, .at = .{ 292, 421 }, .alignment = .right } },
            .leave => .{ .{ 299, 443 }, .{ .ref = text, .at = .{ 292, 442 }, .alignment = .right } },
            .reset_defaults => .{ .{ 329, 422 }, .{ .ref = text, .at = .{ 357, 421 } } },
            .cancel_changes => .{ .{ 329, 443 }, .{ .ref = text, .at = .{ 357, 442 } } },
        };
        return .button(button_shapes, button.rect(), at, label.lighting(.bright));
    }
};

const main_menu_string = 0xBB;
const continue_string = 0x180;

/// The buttons' shapes, and lit under the pointer (`0x0042D109`, `0x0042D709`).
pub const button_shapes: ui.skin.Lit = .{ .off = 0x28, .lit = 0x29 };

/// What Escape asks where a binding has changed (`0x0042C4BA`): Would you like to save your
/// changes before leaving this screen?
const save_question = 0x5AB;

/// What a frame of the screen reads, and changes.
pub const Context = struct {
    selection: ?ui.page_screen.Selection = null,
    /// The pointer, its button down where the press is the screen's to take.
    pointer: Pointer,
    devices: *input.Devices,
    /// `starlancer.ini`, which the settings are written to.
    settings_file: *profile.File,
    /// The timer's ticks (`game_ticks`), which a held arrow scrolls the list by.
    ticks: u32,
    /// The sound, whose volumes the audio changes; none changes none.
    sound: ?*hog_snd.Sound = null,
    /// OpenReliant's own options; none shows them as they come.
    own: ?Own = null,
    /// The game's video settings; none leaves the video as it is.
    video: ?Video = null,
    /// The window's size in pixels, which the video's page is laid out for.
    window: [2]u32 = menus.smallest_window,
    /// Where the pages' words come from.
    text: ui.text.Source = .english,
};

/// What the pointer finds: a tab's label, a button, or an item of the tab shown.
const Item = union(enum) {
    tab: Tab,
    /// The tab of a mod's page, by its place among them.
    mod_tab: u8,
    button: Button,
};

/// The screen's state.
pub const Settings = struct {
    focused: usize = 0,
    from: From = .game_options,
    tab: Tab = .controls,
    audio: audio.Audio = .{},
    controls: controls.Controls = .{},
    video: video.Video = .{},
    /// The tab's label under the pointer, gold.
    lit_tab: ?Tab = null,
    /// The mods whose pages are tabs, and their titles, as the last pass found them.
    mod_names: [most_mod_tabs][]const u8 = undefined,
    mod_titles: [most_mod_tabs]ui.text.Ref = undefined,
    mod_count: u8 = 0,
    /// The mod's tab shown in place of `tab`, its page, and the mod's tab under the pointer.
    mod_tab: ?u8 = null,
    mod_page: ui.page_screen.PageScreen = .{},
    lit_mod: ?u8 = null,
    /// The button under the pointer, lit (`0x0051DB44`).
    lit: ?Button = null,
    /// Whether the press that chose an item is still down, which chooses nothing more until it
    /// comes up (`0x0042BB37`).
    held: bool = false,
    /// Escape's question, while it is up.
    question: ?dialog.Confirm = null,
    /// The window's size at the last pass, which the video's page is drawn for.
    window: [2]u32 = menus.smallest_window,

    /// Opens the screen from `from` on `tab`, each tab as its screen opens.
    pub fn enter(screen: *Settings, from: From, tab: Tab, context: Context) void {
        screen.* = .{ .from = from, .tab = tab };
        screen.audio.enter(context);
        screen.controls.enter(context);
        screen.video.enter(context);
    }

    /// A pass of the screen's loop (`controls_screen`, `0x0042BB08` on); how it ends, once it
    /// does. What it can't write to the settings file is logged.
    pub fn frame(screen: *Settings, context: Context) ?End {
        return screen.pass(context) catch |err| {
            log.warn("the settings are not kept: {s}", .{@errorName(err)});
            return null;
        };
    }

    /// The joystick read, as the controls screen's loop reads it (`0x0042BB17`); the questions up
    /// take the pass. Then Escape, which asks first where a binding has
    /// changed; the audio's knobs, the keys and the wheel that scroll the lists, and the pages,
    /// which take the pointer where it is on neither a tab's label nor a button; then the
    /// item under the pointer, chosen as the pointer's button goes down, and lit while it is up;
    /// then the waiting row's keys and buttons.
    ///
    /// **Improvement:** Escape while a row waits only ends the wait, the old binding back where it
    /// took nothing; the game leaves the screen.
    fn pass(screen: *Settings, context: Context) Allocator.Error!?End {
        const devices = context.devices;
        const bindings = &screen.controls;
        screen.window = context.window;
        screen.findMods(context);
        // **Improvement:** leave button capture in charge of its own input. In particular,
        // Back and the shoulders are valid flight bindings while a row waits for a button.
        if (screen.from != .in_game_options) if (devices.navigation.panel) |panel| return screen.presentMenu(context, panel);
        const nav = &devices.navigation;
        if (screen.from != .in_game_options and nav.config.enabled) {
            if (bindings.waiting != null or nav.native() != null) {
                return screen.navigate(context, nav.native() orelse .{});
            }
        } else devices.joystick.read();
        const escaped = devices.keyboard.pressed(input.scan.escape, .none, true);
        if (screen.question) |*question| {
            const answer = question.frame(context.pointer, escaped) orelse return null;
            return screen.answerSave(context, answer);
        }
        if (bindings.busy(context, escaped)) return null;
        if (escaped and screen.mod_tab != null and screen.mod_page.takesText()) {
            // Escape ends the typing of a mod's text option, and leaves nothing.
            screen.passMod(context, false, true);
            return null;
        }
        if (escaped) {
            if (bindings.waiting != null) {
                bindings.endWait(devices);
                return null;
            }
            return screen.back(context);
        }
        var pointer = context.pointer;
        if (pointer.down and screen.held) pointer.down = false else screen.held = false;
        screen.lit = null;
        screen.lit_tab = null;
        screen.lit_mod = null;
        const page_holds: ?bool = if (screen.mod_tab != null) screen.mod_page.held or screen.mod_page.dragged != null else switch (screen.tab) {
            .audio => screen.audio.holdsPress(),
            .controls => screen.controls.holdsPress(),
            .video => screen.video.holdsPress(),
        };
        if (page_holds) |holds| {
            // A press that began on the page stays the page's until it comes up, so that a knob
            // dragged over a button doesn't press it.
            const pages = holds or screen.frameItemAt(pointer.at) == null;
            if (screen.mod_tab != null) screen.passMod(context, pointer.down and pages, false) else switch (screen.tab) {
                .audio => screen.audio.pass(context, pointer.down and pages),
                .controls => try bindings.pass(context, pointer.down and pages),
                .video => try screen.video.pass(context, pointer.down and pages),
            }
            if (pages) pointer.down = false;
        }
        const under = screen.frameItemAt(pointer.at) orelse return null;
        if (!pointer.down) {
            switch (under) {
                .tab => |tab| screen.lit_tab = tab,
                .mod_tab => |at| screen.lit_mod = at,
                .button => |button| screen.lit = button,
            }
        } else {
            screen.held = true;
            switch (under) {
                .tab => |tab| if (tab != screen.tab or screen.mod_tab != null) {
                    bindings.endWait(devices);
                    screen.tab = tab;
                    screen.mod_tab = null;
                },
                .mod_tab => |at| if (screen.mod_tab != at) {
                    bindings.endWait(devices);
                    screen.openMod(at, context);
                },
                .button => |button| return screen.perform(context, button),
            }
        }
        return null;
    }

    fn changeTab(screen: *Settings, context: Context, step: ui.page.Step) void {
        const index: usize = if (screen.mod_tab) |at| game_tabs + @as(usize, at) else @backingInt(screen.tab);
        const next = ui.page.steppedIndex(index, game_tabs + @as(usize, screen.mod_count), step);
        if (next >= game_tabs) screen.openMod(@intCast(next - game_tabs), context) else {
            screen.tab = @fromBackingInt(@intCast(next));
            screen.mod_tab = null;
        }
        screen.focused = 0;
    }

    // A tab has up to three groups in order: bindings, option rows, frame buttons.
    // The same PageScreen and button handlers own edits from all input devices.
    fn navigate(screen: *Settings, given: Context, focus: input.navigation.Focus) Allocator.Error!?End {
        var context = given;
        context.selection = .{};
        const devices = context.devices;
        const bindings = &screen.controls;
        const nav = &devices.navigation;
        nav.hint = .{};
        if (screen.question) |*question| {
            const answer = question.respond(context.pointer, false, nav.native()) orelse return null;
            return screen.answerSave(context, answer);
        }
        bindings.refresh(devices);
        if (bindings.conflict != null) {
            _ = bindings.busy(context, false);
            if (bindings.conflict == null) bindings.finishCapture(devices);
            return null;
        }
        if (bindings.waiting != null) {
            bindings.capture(context, null);
            return null;
        }
        const action = focus.action;
        if (screen.mod_tab != null and screen.mod_page.takesText()) {
            screen.passMod(context, false, action == .back);
            return null;
        }
        if (action == .back) return screen.back(context);
        if (action == .previous_page or action == .next_page) screen.changeTab(context, if (action == .next_page) .on else .back);
        screen.lit = null;
        screen.lit_tab = null;
        screen.lit_mod = null;
        screen.held = false;
        const page = if (screen.mod_tab != null) &screen.mod_page else switch (screen.tab) {
            .audio => &screen.audio.shown,
            .controls => &bindings.shown,
            .video => &screen.video.shown,
        };
        const binding_count: usize = if (screen.mod_tab == null and screen.tab == .controls) bindings.list.rows.count else 0;
        const buttons = [_]Button{ .ok, .reset_defaults, .leave, .cancel_changes };
        const footer = binding_count + page.page.rows.len;
        const count = footer + buttons.len;
        var at = @min(screen.focused, count - 1);
        if (action == .up or action == .down) at = focus.index(at, count);
        const jump = at < binding_count and (action == .left or action == .right);
        if (jump) at = if (action == .left) footer else binding_count;
        while (at < footer) {
            if (at < binding_count) {
                if (controls.Controls.hasBinding(devices, at)) break;
            } else if (page.selectable(at - binding_count)) break;
            at = ui.page.steppedIndex(at, count, if (action == .up) .back else .on);
        }
        screen.focused = at;
        nav.hint = .{ .tabs = true };
        if (at < binding_count) {
            nav.hint.?.label = "Bind";
            bindings.selectBinding(context, at, action == .accept);
            return null;
        }
        bindings.focused = null;
        if (at >= footer) {
            screen.lit = buttons[at - footer];
            page.focused = null;
            page.lit = null;
            if (action == .accept) return screen.perform(context, screen.lit.?);
            return null;
        }
        context.selection = .{ .row = @intCast(at - binding_count), .change = if (jump) null else focus.change() };
        if (screen.mod_tab != null) screen.passMod(context, false, false) else switch (screen.tab) {
            .audio => screen.audio.pass(context, false),
            .controls => try bindings.pass(context, false),
            .video => try screen.video.pass(context, false),
        }
        return null;
    }

    // Both the original buttons and named menu rows use these operations.
    fn perform(screen: *Settings, context: Context, button: Button) Allocator.Error!?End {
        const devices = context.devices;
        const bindings = &screen.controls;
        switch (button) {
            .ok => return try screen.leave(.back, context),
            .leave => return try screen.leave(if (screen.from == .pause_menu) .continue_mission else .main_menu, context),
            .reset_defaults => if (screen.mod_tab != null) screen.restoreMod(context, .defaults) else switch (screen.tab) {
                .audio => try screen.audio.reset(context),
                .controls => try bindings.reset(devices, context.settings_file),
                .video => try screen.video.reset(context),
            },
            .cancel_changes => if (screen.mod_tab != null) screen.restoreMod(context, .opened) else switch (screen.tab) {
                .audio => screen.audio.cancel(context),
                .controls => bindings.cancel(devices),
                .video => try screen.video.cancel(context),
            },
        }
        return null;
    }

    fn back(screen: *Settings, context: Context) Allocator.Error!?End {
        if (screen.controls.changed) {
            screen.question = .{ .message = .{ .string = save_question } };
            return null;
        }
        return try screen.leave(.back, context);
    }

    fn answerSave(screen: *Settings, context: Context, save: bool) Allocator.Error!?End {
        screen.question = null;
        if (!save) screen.controls.reload(context.devices, context.settings_file.profile);
        return try screen.leave(.back, context);
    }

    fn presentMenu(screen: *Settings, context: Context, p: *input.menu.Panel) Allocator.Error!?End {
        const bindings = &screen.controls;
        if (screen.question != null) {
            const yes = p.question("save_controls", "Save controls?", "Keep changes to the bindings") orelse return null;
            return screen.answerSave(context, yes);
        }
        if (bindings.showing_bindings) {
            bindings.listBindings(context, p);
            return null;
        }
        const id = if (screen.mod_tab) |at| screen.mod_names[at] else @tagName(screen.tab);
        const title = if (screen.mod_tab) |at| context.text.words(screen.mod_titles[at]) else switch (screen.tab) {
            .controls => @as([]const u8, "Controls"),
            .video => "Video",
            .audio => "Audio",
        };
        p.begin(id, title, "Left and right adjust settings");
        p.tabs = true;
        if (p.back) return screen.back(context);
        if (p.action == .next_page or p.action == .previous_page) {
            screen.changeTab(context, if (p.action == .next_page) .on else .back);
            return null;
        }
        if (screen.modStore(context)) |held| {
            var kept = held;
            screen.mod_page.presentMenu(p, kept.store(), context.text);
        } else switch (screen.tab) {
            .audio => try screen.audio.presentMenu(context, p),
            .controls => {
                if (p.button("bindings", "Set Controls", "Change keyboard and controller bindings")) bindings.showing_bindings = true;
                try bindings.presentMenu(context, p);
            },
            .video => try screen.video.presentMenu(context, p),
        }
        for (0..screen.mod_count) |at| {
            if (screen.mod_tab == @as(u8, @intCast(at))) continue;
            if (p.button(screen.mod_names[at], context.text.words(screen.mod_titles[at]), "Mod options")) screen.openMod(@intCast(at), context);
        }
        if (p.button("reset", "Reset defaults", "Restore the defaults for this page")) return screen.perform(context, .reset_defaults);
        if (p.button("revert", "Cancel changes", "Undo edits on this page")) return screen.perform(context, .cancel_changes);
        if (p.button("ok", "Accept", "Save changes and return")) return screen.perform(context, .ok);
        const paused = screen.from == .pause_menu;
        if (p.button("leave", if (paused) "Continue" else "Main Menu", "Save changes and leave settings")) return screen.perform(context, .leave);
        return null;
    }

    /// Leaves by `end`, each tab's settings written (`save_key_config`, `0x0042E0AE` on, and
    /// `0x0042F0AF` on).
    ///
    /// **Fix:** leaving puts back the binding of a row waiting with nothing taken, where the game
    /// writes the action unbound.
    fn leave(screen: *Settings, end: End, context: Context) Allocator.Error!End {
        screen.controls.endWait(context.devices);
        try screen.controls.save(context.devices, context.settings_file);
        try screen.audio.save(context);
        try screen.video.save(context);
        return end;
    }

    /// The mods whose pages are tabs of the settings, as the pages have them now.
    fn findMods(screen: *Settings, context: Context) void {
        screen.mod_count = 0;
        const pages = (context.own orelse return).pages orelse return;
        const names = pages.tabs(mod_options.settings_parent, &screen.mod_names);
        for (names, screen.mod_titles[0..names.len]) |name, *title| title.* = if (pages.page(name)) |page| page.title else .none;
        screen.mod_count = @intCast(names.len);
        if (screen.mod_tab) |shown| if (shown >= screen.mod_count) {
            screen.mod_tab = null;
        };
    }

    /// The label of the mod's tab `place`, after the game's three.
    fn modItem(screen: Settings, place: usize, shown: bool) ui.sheet.Item {
        return stripItem(screen.mod_titles[place], game_tabs + place, game_tabs + screen.mod_count, shown);
    }

    /// The values of the mod whose tab is shown.
    fn modStore(screen: Settings, context: Context) ?mod_options.ModStore {
        const pages = (context.own orelse return null).pages orelse return null;
        return .{ .pages = pages, .mod = screen.mod_names[screen.mod_tab orelse return null] };
    }

    /// Shows the tab of the mod `place`, its page as its values are now.
    fn openMod(screen: *Settings, place: u8, context: Context) void {
        screen.mod_tab = place;
        var kept = screen.modStore(context) orelse return;
        const page = kept.pages.page(kept.mod) orelse return;
        screen.mod_page = .{};
        screen.mod_page.open(page, kept.store(), context.ticks);
    }

    /// A pass of the mod's page shown, as the video's page takes one, with `down` whether the
    /// pointer's press is the page's to take. A text option takes what is typed, Enter and Escape.
    fn passMod(screen: *Settings, context: Context, down: bool, escape: bool) void {
        var kept = screen.modStore(context) orelse return;
        const keyboard = &context.devices.keyboard;
        const typing = screen.mod_page.takesText();
        const typed = if (context.own) |own| own.typed else null;
        _ = screen.mod_page.pass(.{
            .selection = context.selection,
            .pointer = context.pointer.at,
            .down = down,
            .wheel = context.pointer.wheel,
            .escape = escape,
            .enter = typing and (keyboard.pressed(@backingInt(input.Key.enter), .none, true) or (context.selection != null and context.devices.navigation.action == .accept)),
            .scroll = if (typing) null else canvas_module.heldArrow(keyboard),
            .ticks = context.ticks,
            .typed = if (typed) |queue| mod_options.typedOf(queue) else .none,
        }, kept.store(), video.placing(context.window, context.text), &.{});
    }

    /// RESET DEFAULTS and CANCEL CHANGES on a mod's page: its options at their defaults, or as
    /// the tab opened.
    fn restoreMod(screen: *Settings, context: Context, to: enum { defaults, opened }) void {
        var kept = screen.modStore(context) orelse return;
        switch (to) {
            .defaults => screen.mod_page.reset(kept.store()),
            .opened => screen.mod_page.cancel(kept.store()),
        }
    }

    /// The tab's label or the button at `at`, which every tab has.
    fn frameItemAt(screen: Settings, at: [2]i32) ?Item {
        for (std.enums.values(Tab)) |tab| if (tab.item(false, screen.mod_count).area.?.holds(at)) return .{ .tab = tab };
        for (0..screen.mod_count) |place| if (screen.modItem(place, false).area.?.holds(at)) return .{ .mod_tab = @intCast(place) };
        for (std.enums.values(Button)) |button| if (button.rect().holds(at)) return .{ .button = button };
        return null;
    }

    /// The screen's drawing (`controls_screen_draw`, `0x0042CD30`, `audio_screen_draw`,
    /// `0x0042E2E0`, `video_screen_draw`, `0x0042F440`): the tabs' labels, the shown one white and
    /// one under the pointer gold, the tab, the buttons, the one under the pointer lit, Escape's
    /// question where it is up, and OpenReliant's version. The pointer goes over it all, after
    /// what scripts draw (`canvas.Canvas.drawPointer`).
    pub fn draw(screen: Settings, canvas: Canvas, art: *hud.Art, dialog_art: *hud.Art, shown: Shown) canvas_module.Error!void {
        const game_shown = screen.mod_tab == null;
        for (std.enums.values(Tab)) |tab| try skin.paintItem(canvas, art, tab.item(game_shown and tab == screen.tab, screen.mod_count), screen.lit_tab == tab);
        for (0..screen.mod_count) |place| {
            const at: u8 = @intCast(place);
            try skin.paintItem(canvas, art, screen.modItem(place, screen.mod_tab == at), screen.lit_mod == at);
        }
        for (std.enums.values(Button)) |button| try skin.paintItem(canvas, art, button.shown(screen.from), screen.lit == button);
        if (screen.mod_tab != null) {
            // A mod's page stands where the video's does, drawn at the template's share.
            const placed = video.placing(screen.window, canvas.strings.source());
            const painter: skin.Painter = .{ .canvas = canvas.drawnAt(placed.solved.share), .art = art };
            try screen.mod_page.paint(painter.surface(), placed);
        } else switch (screen.tab) {
            .audio => try screen.audio.draw(canvas, art),
            .controls => try screen.controls.draw(canvas, art, dialog_art, shown.devices),
            .video => try screen.video.draw(canvas, art, screen.window),
        }
        if (screen.question) |question| try question.draw(canvas, dialog_art);
        try canvas.drawVersion();
    }
};

/// What the screen shows the state of as it is drawn.
pub const Shown = struct {
    devices: *const input.Devices,
};

/// What the tabs' tests stand a driver in with.
pub const testing = struct {
    /// OpenReliant's options as a driver keeps them: what it was last given, and how often.
    pub const Recorder = struct {
        audio: Own.Audio = .{},
        display: Own.Display = .{},
        graphics: Own.Graphics = .{},
        given: usize = 0,

        pub fn own(recorder: *Recorder) Own {
            return .{ .context = recorder, .vtable = &.{
                .audio = getAudio,
                .setAudio = setAudio,
                .display = getDisplay,
                .setDisplay = setDisplay,
                .graphics = getGraphics,
                .setGraphics = setGraphics,
            } };
        }

        fn from(context: *anyopaque) *Recorder {
            return @ptrCast(@alignCast(context));
        }

        fn getAudio(context: *anyopaque) Own.Audio {
            return from(context).audio;
        }

        fn setAudio(context: *anyopaque, chosen: Own.Audio) void {
            const recorder = from(context);
            recorder.audio = chosen;
            recorder.given += 1;
        }

        fn getDisplay(context: *anyopaque) Own.Display {
            return from(context).display;
        }

        fn setDisplay(context: *anyopaque, chosen: Own.Display.Chosen) void {
            const recorder = from(context);
            recorder.display.chosen = chosen;
            recorder.given += 1;
        }

        fn getGraphics(context: *anyopaque) Own.Graphics {
            return from(context).graphics;
        }

        fn setGraphics(context: *anyopaque, chosen: Own.Graphics.Chosen) void {
            const recorder = from(context);
            recorder.graphics.chosen = chosen;
            recorder.given += 1;
        }
    };
};

test leavingMovie {
    try std.testing.expectEqualStrings("interface\\optfade2.bik", leavingMovie(.game_options, .back).?);
    try std.testing.expectEqualStrings("interface\\igof2mm.bik", leavingMovie(.in_game_options, .main_menu).?);
    try std.testing.expectEqual(null, leavingMovie(.pause_menu, .back));
    try std.testing.expectEqual(null, opening(.pause_menu, .controls));
    try std.testing.expectEqualStrings("interface\\igoptfad.tga", opening(.in_game_options, .audio).?.background);
}

test Settings {
    const gpa = std.testing.allocator;
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var devices: input.Devices = .{};
    var file: profile.File = .{ .arena = arena.allocator(), .profile = .empty };
    var screen: Settings = .{};
    const at = struct {
        fn context(on: *input.Devices, settings_file: *profile.File, x: i32, y: i32, down: bool) Context {
            return .{ .pointer = .{ .at = .{ x, y }, .down = down }, .devices = on, .settings_file = settings_file, .ticks = 0 };
        }
    }.context;
    screen.enter(.pause_menu, .controls, at(&devices, &file, 0, 0, false));
    // The pointer over OK lights it; a click leaves, the bindings, unchanged, left as the file has
    // them.
    try std.testing.expectEqual(null, screen.frame(at(&devices, &file, 250, 430, false)));
    try std.testing.expectEqual(Button.ok, screen.lit.?);
    try std.testing.expectEqual(End.back, screen.frame(at(&devices, &file, 250, 430, true)).?);
    try std.testing.expectEqual(null, file.profile.value("KeyConfig", "COCKPIT CAMERA"));
    // In the pause menu, the second button continues the mission.
    screen.enter(.pause_menu, .controls, at(&devices, &file, 0, 0, false));
    try std.testing.expectEqual(End.continue_mission, screen.frame(at(&devices, &file, 250, 450, true)).?);
    // A row waiting with nothing taken gets its binding back as the screen is left (a fix).
    screen.enter(.game_options, .controls, at(&devices, &file, 0, 0, false));
    try std.testing.expectEqual(null, screen.frame(at(&devices, &file, 100, 143, true)));
    try std.testing.expectEqual(0, devices.bindings.get(.cockpit_camera).key);
    _ = screen.frame(at(&devices, &file, 250, 450, false));
    try std.testing.expectEqual(End.main_menu, screen.frame(at(&devices, &file, 250, 450, true)).?);
    try std.testing.expectEqual(2, devices.bindings.get(.cockpit_camera).key);
    // The press that chose stays spent until it comes up: held over the first row, it doesn't
    // choose it again, nor end the wait.
    screen.enter(.game_options, .controls, at(&devices, &file, 0, 0, false));
    _ = screen.frame(at(&devices, &file, 100, 143, true));
    _ = screen.frame(at(&devices, &file, 10, 10, true));
    try std.testing.expect(screen.controls.waiting != null);
    // A key taken counts as a change, which Escape asks about once the wait is over, the first
    // Escape ending it; NO reads the file again.
    devices.keyboard.down[@backingInt(input.Key.f9)] = true;
    _ = screen.frame(at(&devices, &file, 10, 10, false));
    try std.testing.expectEqual(@backingInt(input.Key.f9), devices.bindings.get(.cockpit_camera).key);
    devices.keyboard.down[@backingInt(input.Key.f9)] = false;
    devices.keyboard.down[input.scan.escape] = true;
    try std.testing.expectEqual(null, screen.frame(at(&devices, &file, 10, 10, false)));
    try std.testing.expect(screen.controls.waiting == null and screen.question == null);
    devices.keyboard.latched[input.scan.escape] = false;
    try std.testing.expectEqual(null, screen.frame(at(&devices, &file, 10, 10, false)));
    try std.testing.expect(screen.question != null);
    _ = screen.frame(at(&devices, &file, 340, 275, true));
    try std.testing.expectEqual(End.back, screen.frame(at(&devices, &file, 340, 275, false)).?);
    try std.testing.expectEqual(2, devices.bindings.get(.cockpit_camera).key);
}

test "the tabs' labels switch the tab" {
    const gpa = std.testing.allocator;
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var devices: input.Devices = .{};
    var file: profile.File = .{ .arena = arena.allocator(), .profile = .empty };
    var screen: Settings = .{};
    const context: Context = .{ .pointer = .{}, .devices = &devices, .settings_file = &file, .ticks = 0 };
    screen.enter(.game_options, .controls, context);
    // A row waits; AUDIO's label, clicked, shows the audio, the wait over.
    var clicked = context;
    clicked.pointer = .{ .at = .{ 100, 143 }, .down = true };
    _ = screen.frame(clicked);
    try std.testing.expect(screen.controls.waiting != null);
    clicked.pointer = .{ .at = .{ 133, 100 } };
    _ = screen.frame(clicked);
    try std.testing.expectEqual(Tab.audio, screen.lit_tab.?);
    clicked.pointer.down = true;
    _ = screen.frame(clicked);
    try std.testing.expectEqual(Tab.audio, screen.tab);
    try std.testing.expectEqual(null, screen.controls.waiting);
    try std.testing.expectEqual(input.controls.binding(.cockpit_camera).key, devices.bindings.get(.cockpit_camera).key);
}

test "a mod's page is a tab of the settings" {
    const gpa = std.testing.allocator;
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var devices: input.Devices = .{};
    var file: profile.File = .{ .arena = arena.allocator(), .profile = .empty };
    var options: testing.Recorder = .{};
    var pilot: mod_options.Recorder = .{ .mod = "pilot", .kept = .{ .page = .{ .title = .{ .words = "PILOT" }, .rows = &mod_options.test_options, .parent = mod_options.settings_parent } } };
    var own = options.own();
    var screen: Settings = .{};
    var context: Context = .{ .pointer = .{}, .devices = &devices, .settings_file = &file, .ticks = 0, .own = own };
    screen.enter(.game_options, .video, context);

    // Without a mod's page the game's three tabs stand where the game has them.
    _ = screen.frame(context);
    try std.testing.expectEqual(0, screen.mod_count);
    try std.testing.expectEqual(Area{ .x = 83, .y = 91, .width = 100, .height = 20 }, Tab.audio.item(false, 0).area.?);

    // With one, the four share the strip evenly, the mod's last.
    own.pages = pilot.pages();
    context.own = own;
    _ = screen.frame(context);
    try std.testing.expectEqual(1, screen.mod_count);
    try std.testing.expectEqual(Area{ .x = 45, .y = 91, .width = 138, .height = 20 }, Tab.audio.item(false, 1).area.?);
    const tab = screen.modItem(0, false).area.?;
    try std.testing.expectEqual(Area{ .x = 459, .y = 91, .width = 138, .height = 20 }, tab);

    // Its label, clicked, shows its page; the first row's box, clicked, turns the option off.
    context.pointer = .{ .at = tab.middle(), .down = true };
    _ = screen.frame(context);
    try std.testing.expectEqual(0, screen.mod_tab.?);
    context.pointer.down = false;
    _ = screen.frame(context);
    const line = screen.mod_page.lineOf(video.placing(context.window, context.text), 0).?;
    context.pointer = .{ .at = line.box().middle(), .down = true };
    _ = screen.frame(context);
    try std.testing.expectEqual(mod_options.Value{ .boolean = false }, pilot.kept.store().get("show").?);
    context.pointer.down = false;
    _ = screen.frame(context);

    // RESET DEFAULTS puts it back, and a game's tab shows the game's page again.
    context.pointer = .{ .at = Button.reset_defaults.rect().middle(), .down = true };
    _ = screen.frame(context);
    try std.testing.expectEqual(mod_options.Value{ .boolean = true }, pilot.kept.store().get("show").?);
    context.pointer.down = false;
    _ = screen.frame(context);
    context.pointer = .{ .at = Tab.audio.item(false, 1).area.?.middle(), .down = true };
    _ = screen.frame(context);
    try std.testing.expectEqual(null, screen.mod_tab);
    try std.testing.expectEqual(Tab.audio, screen.tab);
}

test {
    std.testing.refAllDecls(@This());
}

test "native controls report capture progress and restore the original binding on hold" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var file: profile.File = .{ .arena = arena.allocator(), .profile = .empty };
    var devices: input.Devices = .{};
    const nav = &devices.navigation;
    nav.* = .{ .config = .{ .enabled = true }, .context = .settings, .owner = .pad, .pad = .{ .id = 1, .family = .xbox } };
    const ctx: Context = .{ .pointer = .{}, .devices = &devices, .settings_file = &file, .ticks = 0 };
    var screen: Settings = .{};
    screen.enter(.game_options, .controls, ctx);
    const original = devices.bindings.get(.cockpit_camera).key;
    nav.action = .accept;
    _ = screen.frame(ctx);
    try std.testing.expect(screen.controls.waiting != null);
    nav.action = null;
    _ = screen.frame(ctx);
    nav.action = .back;
    nav.pad.?.buttons = input.navigation.mask(.east);
    nav.now_ms = 100;
    _ = screen.frame(ctx);
    nav.action = null;
    nav.now_ms = 1600;
    _ = screen.frame(ctx);
    try std.testing.expectEqual(@as(f32, 0.5), nav.hint.?.progress);
    nav.now_ms = 3100;
    _ = screen.frame(ctx);
    try std.testing.expectEqual(@as(f32, 1), nav.hint.?.progress);
    try std.testing.expect(screen.controls.waiting == null and screen.controls.conflict == null);
    try std.testing.expectEqual(original, devices.bindings.get(.cockpit_camera).key);
    nav.pad.?.buttons = 0;
    nav.action = .next_page;
    _ = screen.frame(ctx);
    try std.testing.expectEqual(Tab.video, screen.tab);
}
