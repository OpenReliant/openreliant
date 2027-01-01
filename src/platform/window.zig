//! The game's window, its events and its presentation, with SDL3: in place of the Win32 window and
//! message loop `WinMain` (`0x004A8B10`) runs, and of DirectDraw's flip.

const std = @import("std");
const builtin = @import("builtin");
const c = @import("sdl");

const on_switch = builtin.target.os.tag == .@"switch";

const keyboard = @import("keyboard.zig");
const macos = @import("macos.zig");
const menu_pad = @import("menu_pad.zig");
const sdl = @import("sdl.zig");

pub const Error = sdl.Error;
const fail = sdl.fail;

/// What happened since the last frame.
pub const Event = union(enum) {
    quit,
    /// A key went down or up, by its DirectInput scan code (`keyboard.directInput`): the key's
    /// place on the keyboard, whatever it types. Keys DirectInput has no code for are left out.
    key: struct { scan: keyboard.Key, down: bool, paste: bool = false },
    /// A joystick or gamepad was plugged in or out (`joystick`).
    controllers,
    /// The keyboard's layout changed, which names the keys otherwise (`keyboard.nameKeys`).
    keymap,
    /// The window became the active one, or stopped being it (`WM_ACTIVATEAPP`).
    active: bool,
    /// The pointer moved over the window, to a place given as fractions of its size, by a movement
    /// in the mouse's own counts, which `holdMouse` keeps coming at the window's edges.
    pointer: struct { at: [2]f32, moved: [2]f32 },
    /// A mouse button went down or up: the left or the right one, which the game reads.
    button: struct { which: Button, down: bool },
    /// The mouse's wheel turned: by notches, or parts of one, positive to scroll up, as the
    /// system's setting has the scrolling go.
    wheel: f32,
    /// A character typed while the window takes text (`takeText`), as `WM_CHAR` gives one: each
    /// character of what the system's text input makes, and a backspace, 8, at each press of the
    /// key and at each of its repeats.
    typed: u21,
    /// Alt and Enter switched the window to full screen (true) or back to a window (false).
    fullscreen: bool,

    pub const Button = enum { left, right };

    /// The character a backspace types.
    pub const backspace = 8;
};

pub const Window = struct {
    handle: *c.SDL_Window,
    gpu: *c.SDL_GPUDevice,
    mode: Mode,
    /// Whether it takes text (`takeText`), the text the system's input made that `poll` has yet to
    /// hand out a character at a time, and a backspace to hand out after its key.
    taking_text: bool = false,
    text: [text_room]u8 = undefined,
    text_left: []const u8 = &.{},
    backspace_owed: bool = false,
    /// A quit taken while the window only drained events, still to reach the game.
    quit_owed: bool = false,
    /// When the pointer last moved over the window (`nanoseconds`), and whether the system's
    /// pointer shows over it (`showPointer`).
    pointer_moved_at: u64 = 0,
    pointer_shown: bool = true,
    /// What gamepads do in the menus and the movies.
    pad: menu_pad.MenuPad = .{},

    /// The most of one of the system's text events kept, the room SDL gives one.
    const text_room = 32;

    pub const Mode = enum {
        windowed,
        fullscreen,
        capture,

        fn flags(mode: Mode) c.SDL_WindowFlags {
            const common = c.SDL_WINDOW_RESIZABLE | c.SDL_WINDOW_HIGH_PIXEL_DENSITY | if (on_switch) c.SDL_WINDOW_VULKAN else 0;
            return common | switch (mode) {
                .windowed => 0,
                .fullscreen => c.SDL_WINDOW_FULLSCREEN,
                .capture => c.SDL_WINDOW_HIDDEN,
            };
        }
    };

    /// Create an interactive window or a hidden window that supplies the capture size.
    pub fn open(title: [*:0]const u8, width: u32, height: u32, mode: Mode) Error!Window {
        if (builtin.target.os.tag == .macos) {
            if (mode == .capture) _ = c.SDL_SetHintWithPriority(c.SDL_HINT_MAC_BACKGROUND_APP, "1", c.SDL_HINT_OVERRIDE);
            macos.ignoreSavedState();
        }
        if (!c.SDL_Init(c.SDL_INIT_VIDEO)) return fail("SDL_Init");
        errdefer c.SDL_Quit();
        const handle = c.SDL_CreateWindow(title, @intCast(width), @intCast(height), mode.flags()) orelse return fail("SDL_CreateWindow");
        errdefer c.SDL_DestroyWindow(handle);
        if (builtin.target.os.tag == .macos and mode != .capture) macos.fillMenus();
        // The formats the game's shader comes in: Vulkan's everywhere it runs, Metal's on Apple's
        // systems.
        const formats = c.SDL_GPU_SHADERFORMAT_SPIRV | c.SDL_GPU_SHADERFORMAT_MSL;
        const gpu = c.SDL_CreateGPUDevice(formats, false, if (on_switch) "vulkan" else null) orelse return fail("SDL_CreateGPUDevice");
        errdefer c.SDL_DestroyGPUDevice(gpu);
        if (mode != .capture and !c.SDL_ClaimWindowForGPUDevice(gpu, handle)) return fail("SDL_ClaimWindowForGPUDevice");
        if (mode != .capture and !c.SDL_InitSubSystem(c.SDL_INIT_GAMEPAD)) std.log.scoped(.sdl).warn("no gamepad works in the menus: {s}", .{c.SDL_GetError()});
        return .{ .handle = handle, .gpu = gpu, .mode = mode, .pointer_moved_at = nanoseconds() };
    }

    /// Shows `pictures`, PNG files of one picture, as the window's icon, and on macOS as the
    /// application's in the Dock: the first at the size for a display at 100%, the others larger,
    /// for denser displays. On Windows, SDL gives the window the executable's own icon in all its
    /// sizes, which this would replace with a single one, so the window keeps that. A system that
    /// can't take a window's icon, such as a Wayland compositor without the protocol for it, shows
    /// its own.
    pub fn setIcon(window: Window, pictures: []const []const u8) void {
        if (builtin.target.os.tag == .windows or window.mode == .capture) return;
        const icon = iconOf(pictures) catch return;
        defer c.SDL_DestroySurface(icon);
        _ = c.SDL_SetWindowIcon(window.handle, icon);
    }

    pub fn close(window: *Window) void {
        window.pad.close();
        if (window.mode != .capture) c.SDL_ReleaseWindowFromGPUDevice(window.gpu, window.handle);
        c.SDL_DestroyGPUDevice(window.gpu);
        c.SDL_DestroyWindow(window.handle);
        c.SDL_Quit();
    }

    /// The window's size in points, which the game draws at.
    pub fn size(window: Window) [2]u32 {
        var width: c_int = 0;
        var height: c_int = 0;
        _ = c.SDL_GetWindowSize(window.handle, &width, &height);
        return .{ @intCast(@max(width, 1)), @intCast(@max(height, 1)) };
    }

    /// Gathers the system's events into the window's queue, where they wait for `poll`, so that the
    /// system sees the window answer while the game loads, as the game's message pump has it.
    pub fn pump(window: *Window) void {
        _ = window;
        c.SDL_PumpEvents();
    }

    /// Pumps and takes the waiting events, as the game's message pump has it: the system sees the
    /// window answer, so it can be raised from the dock or the task bar while the game loads. A
    /// quit that arrives now waits for `poll`, so the game still hears it.
    pub fn drain(window: *Window) void {
        window.pump();
        while (window.pollSystem()) |event| {
            if (event == .quit) window.quit_owed = true;
        }
    }

    /// The next event waiting, from the system or from a gamepad that stands in for the mouse and
    /// the keyboard (`menu_pad`), or null.
    pub fn poll(window: *Window) ?Event {
        if (window.pollSystem()) |event| return event;
        return if (window.mode == .capture) null else window.pad.next(window.size(), nanoseconds());
    }

    /// The next event waiting from the system, or null. Alt and Enter, added for OpenReliant, switch between the
    /// window and the full screen, and reach the game only as the switch (`Event.fullscreen`).
    fn pollSystem(window: *Window) ?Event {
        if (window.quit_owed) {
            window.quit_owed = false;
            return .quit;
        }
        if (window.backspace_owed) {
            window.backspace_owed = false;
            return .{ .typed = Event.backspace };
        }
        if (window.nextTyped()) |character| return .{ .typed = character };
        var event: c.SDL_Event = undefined;
        while (c.SDL_PollEvent(&event)) {
            switch (event.type) {
                c.SDL_EVENT_QUIT => return .quit,
                c.SDL_EVENT_KEY_DOWN, c.SDL_EVENT_KEY_UP => {
                    if (event.key.scancode == c.SDL_SCANCODE_RETURN and event.key.mod & c.SDL_KMOD_ALT != 0) {
                        if (event.key.down and !event.key.repeat and window.mode != .capture) return .{ .fullscreen = window.toggleFullscreen() };
                        continue;
                    }
                    if (window.taking_text and event.key.down and event.key.scancode == c.SDL_SCANCODE_BACKSPACE) window.backspace_owed = true;
                    const scan = keyboard.directInput(event.key.scancode) orelse continue;
                    const paste = event.key.down and !event.key.repeat and event.key.scancode == c.SDL_SCANCODE_V and event.key.mod & (c.SDL_KMOD_CTRL | c.SDL_KMOD_GUI) != 0;
                    return .{ .key = .{ .scan = scan, .down = event.key.down, .paste = paste } };
                },
                c.SDL_EVENT_TEXT_INPUT => {
                    if (!window.taking_text) continue;
                    const made = std.mem.span(event.text.text);
                    const kept = made[0..@min(made.len, text_room)];
                    @memcpy(window.text[0..kept.len], kept);
                    window.text_left = window.text[0..kept.len];
                    if (window.nextTyped()) |character| return .{ .typed = character };
                },
                c.SDL_EVENT_JOYSTICK_ADDED, c.SDL_EVENT_JOYSTICK_REMOVED => return .controllers,
                c.SDL_EVENT_GAMEPAD_ADDED => window.pad.add(event.gdevice.which),
                c.SDL_EVENT_GAMEPAD_REMOVED => window.pad.remove(event.gdevice.which),
                c.SDL_EVENT_KEYMAP_CHANGED => return .keymap,
                c.SDL_EVENT_WINDOW_FOCUS_GAINED => return .{ .active = true },
                c.SDL_EVENT_WINDOW_FOCUS_LOST => return .{ .active = false },
                c.SDL_EVENT_MOUSE_MOTION => {
                    window.pointer_moved_at = nanoseconds();
                    const points = window.size();
                    const at: [2]f32 = .{
                        event.motion.x / @as(f32, @floatFromInt(points[0])),
                        event.motion.y / @as(f32, @floatFromInt(points[1])),
                    };
                    window.pad.place(at);
                    return .{ .pointer = .{
                        .at = at,
                        .moved = .{ event.motion.xrel, event.motion.yrel },
                    } };
                },
                c.SDL_EVENT_MOUSE_BUTTON_DOWN, c.SDL_EVENT_MOUSE_BUTTON_UP => {
                    const which: Event.Button = switch (event.button.button) {
                        c.SDL_BUTTON_LEFT => .left,
                        c.SDL_BUTTON_RIGHT => .right,
                        else => continue,
                    };
                    return .{ .button = .{ .which = which, .down = event.button.down } };
                },
                c.SDL_EVENT_MOUSE_WHEEL => return .{ .wheel = event.wheel.y },
                else => {},
            }
        }
        return null;
    }

    /// The next character of the text the system's input made, or null once it is all handed out.
    /// A byte that starts no character of UTF-8, and a character cut short, are passed over.
    fn nextTyped(window: *Window) ?u21 {
        while (window.text_left.len > 0) {
            const length = std.unicode.utf8ByteSequenceLength(window.text_left[0]) catch {
                window.text_left = window.text_left[1..];
                continue;
            };
            if (length > window.text_left.len) {
                window.text_left = &.{};
                return null;
            }
            const bytes = window.text_left[0..length];
            window.text_left = window.text_left[length..];
            var code_points = (std.unicode.Utf8View.init(bytes) catch continue).iterator();
            return code_points.nextCodepoint();
        }
        return null;
    }

    /// Takes the text typed into the window from now on, character by character (`Event.typed`),
    /// or stops taking it, as a line to type into comes and goes. The system may show its own
    /// keyboard or its input's window while the window takes text.
    pub fn takeText(window: *Window, on: bool) void {
        if (window.taking_text == on) return;
        window.taking_text = on;
        window.text_left = &.{};
        window.backspace_owed = false;
        _ = if (on) c.SDL_StartTextInput(window.handle) else c.SDL_StopTextInput(window.handle);
    }

    /// Shows the system's pointer over the window, or hides it: where the game draws its own
    /// (`drawn`), in full screen, and once it has rested over the window (`pointerShows`). It
    /// shows again as soon as it moves. A gamepad moves the pointer while the game draws one.
    pub fn showPointer(window: *Window, drawn: bool) void {
        window.pad.use = if (drawn) .menus else .flight;
        if (window.mode == .capture) return;
        const shown = pointerShows(drawn, window.fillsDisplay(), nanoseconds() -| window.pointer_moved_at);
        if (shown == window.pointer_shown) return;
        window.pointer_shown = shown;
        _ = if (shown) c.SDL_ShowCursor() else c.SDL_HideCursor();
    }

    /// Holds the mouse to the window, its pointer hidden, as DirectInput's exclusive mouse is held
    /// while the game is in the foreground, or lets it go.
    pub fn holdMouse(window: Window, held: bool) Error!void {
        if (!c.SDL_SetWindowRelativeMouseMode(window.handle, held)) return fail("SDL_SetWindowRelativeMouseMode");
    }

    /// Whether the window fills the display.
    pub fn fillsDisplay(window: Window) bool {
        return c.SDL_GetWindowFlags(window.handle) & c.SDL_WINDOW_FULLSCREEN != 0;
    }

    /// Fills the display, or goes back to the window.
    pub fn setFullscreen(window: *Window, on: bool) void {
        if (window.mode == .capture) return;
        if (!c.SDL_SetWindowFullscreen(window.handle, on)) std.log.scoped(.sdl).warn("SDL_SetWindowFullscreen: {s}", .{c.SDL_GetError()});
    }

    /// Switches between full screen and a window. Returns true if the window now fills the display.
    fn toggleFullscreen(window: *Window) bool {
        const on = !window.fillsDisplay();
        window.setFullscreen(on);
        return on;
    }

    /// The refresh rate of the display the window is on, in frames a second, or null where SDL
    /// does not know it.
    pub fn refreshRate(window: Window) ?f32 {
        const display = c.SDL_GetDisplayForWindow(window.handle);
        if (display == 0) return null;
        const mode = c.SDL_GetCurrentDisplayMode(display);
        if (mode == null or !(mode.*.refresh_rate > 0)) return null;
        return mode.*.refresh_rate;
    }
};

test "capture windows start hidden and outside fullscreen" {
    const flags = Window.Mode.capture.flags();
    try std.testing.expect(flags & c.SDL_WINDOW_HIDDEN != 0);
    try std.testing.expect(flags & c.SDL_WINDOW_FULLSCREEN == 0);
    try std.testing.expect(Window.Mode.windowed.flags() & c.SDL_WINDOW_HIDDEN == 0);
    try std.testing.expect(Window.Mode.fullscreen.flags() & c.SDL_WINDOW_FULLSCREEN != 0);
}

/// Holds frames to a rate where the display does not: with vsync off, or at a rate asked for.
pub const Pacer = struct {
    /// When the next frame may start, in nanoseconds on SDL's clock.
    next: u64 = 0,

    /// Waits until the next frame may start at `rate` frames a second.
    pub fn wait(pacer: *Pacer, rate: f32) void {
        const wanted = pacer.delay(c.SDL_GetTicksNS(), rate);
        if (wanted > 0) c.SDL_DelayPrecise(wanted);
    }

    /// How long to wait at `now` for the next frame to start at `rate` frames a second: until a
    /// period after the last started, or not at all when this frame ran late, the next then
    /// starting a period from now.
    fn delay(pacer: *Pacer, now: u64, rate: f32) u64 {
        const period: u64 = @intFromFloat(std.time.ns_per_s / std.math.clamp(@as(f64, rate), 1, 10_000));
        const start = @max(pacer.next, now);
        pacer.next = start + period;
        return start - now;
    }
};

test Pacer {
    var pacer: Pacer = .{};
    // At 100 frames a second: the first frame goes at once, and a quick one waits out its period.
    try std.testing.expectEqual(0, pacer.delay(1_000_000_000, 100));
    try std.testing.expectEqual(6_000_000, pacer.delay(1_004_000_000, 100));
    // A late frame goes at once, and the next is timed from it.
    try std.testing.expectEqual(0, pacer.delay(1_050_000_000, 100));
    try std.testing.expectEqual(10_000_000, pacer.delay(1_050_000_000, 100));
}

/// How long the pointer rests over a window before the system's pointer hides.
const pointer_rest: u64 = 2 * std.time.ns_per_s;

/// Whether the system's pointer shows over the window: not where the game draws its own (`drawn`),
/// nor in full screen, where the original's screen showed none, nor once it has rested for
/// `pointer_rest` (`rested` nanoseconds).
fn pointerShows(drawn: bool, full_screen: bool, rested: u64) bool {
    return !drawn and !full_screen and rested < pointer_rest;
}

test pointerShows {
    // In a window, the pointer shows while it moves, and hides once it rests.
    try std.testing.expect(pointerShows(false, false, 0));
    try std.testing.expect(pointerShows(false, false, pointer_rest - 1));
    try std.testing.expect(!pointerShows(false, false, pointer_rest));
    // Never where the game draws its own, nor in full screen.
    try std.testing.expect(!pointerShows(true, false, 0));
    try std.testing.expect(!pointerShows(false, true, 0));
}

/// The PNG files `pictures` as one icon, which SDL decodes: the first, with the others as its larger
/// versions (`Window.setIcon`).
fn iconOf(pictures: []const []const u8) Error!*c.SDL_Surface {
    const icon = try pngSurface(pictures[0]);
    errdefer c.SDL_DestroySurface(icon);
    for (pictures[1..]) |picture| {
        const larger = try pngSurface(picture);
        defer c.SDL_DestroySurface(larger);
        if (!c.SDL_AddSurfaceAlternateImage(icon, larger)) return fail("SDL_AddSurfaceAlternateImage");
    }
    return icon;
}

/// The PNG file `bytes` as a surface.
fn pngSurface(bytes: []const u8) Error!*c.SDL_Surface {
    const stream = c.SDL_IOFromConstMem(bytes.ptr, bytes.len) orelse return fail("SDL_IOFromConstMem");
    return c.SDL_LoadPNG_IO(stream, true) orelse fail("SDL_LoadPNG_IO");
}

test iconOf {
    const gpa = std.testing.allocator;
    const png = @import("openreliant").png;
    const orange = [4]u8{ 240, 138, 44, 255 };
    var small: std.Io.Writer.Allocating = .init(gpa);
    defer small.deinit();
    try png.writeRgba(gpa, &small.writer, 1, 1, &orange);
    var large: std.Io.Writer.Allocating = .init(gpa);
    defer large.deinit();
    const pixels: [4][4]u8 = @splat(orange);
    try png.writeRgba(gpa, &large.writer, 2, 2, std.mem.asBytes(&pixels));
    // The first picture is the icon, and the larger one comes with it.
    const icon = try iconOf(&.{ small.written(), large.written() });
    defer c.SDL_DestroySurface(icon);
    try std.testing.expectEqual(1, icon.w);
    var count: c_int = 0;
    const images = c.SDL_GetSurfaceImages(icon, &count) orelse return error.TestUnexpectedResult;
    defer c.SDL_free(@ptrCast(images));
    try std.testing.expectEqual(2, count);
    try std.testing.expectEqual(2, images[1].*.w);
}

/// Nanoseconds since SDL started, which the game's ticks are counted from (`ticks`).
pub fn nanoseconds() u64 {
    return c.SDL_GetTicksNS();
}

/// Nanoseconds in each of the game's ticks: `tick_timer` runs 100 times a second.
pub const tick_nanoseconds = 10_000_000;

/// Hundredths of a second since SDL started: the game's ticks.
pub fn ticks() u64 {
    return nanoseconds() / tick_nanoseconds;
}

/// A moment on the local calendar and clock.
pub const LocalTime = struct {
    year: i32,
    /// 1 to 12.
    month: u8,
    /// 1 to 31.
    day: u8,
    hour: u8,
    minute: u8,
    /// 0 to 6, from Sunday.
    day_of_week: u8,
};

/// The moment `since_1970` nanoseconds after 1970 began in UTC, on the local calendar and clock
/// (`SDL_TimeToDateTime`); null where the system can't tell it.
pub fn localTime(since_1970: i64) ?LocalTime {
    var time: c.SDL_DateTime = undefined;
    if (!c.SDL_TimeToDateTime(since_1970, &time, true)) return null;
    return .{
        .year = time.year,
        .month = std.math.cast(u8, time.month) orelse return null,
        .day = std.math.cast(u8, time.day) orelse return null,
        .hour = std.math.cast(u8, time.hour) orelse return null,
        .minute = std.math.cast(u8, time.minute) orelse return null,
        .day_of_week = std.math.cast(u8, time.day_of_week) orelse return null,
    };
}

/// Opens `url` in the system's web browser (`SDL_OpenURL`); a failure is logged.
pub fn openUrl(url: [:0]const u8) Error!void {
    if (!c.SDL_OpenURL(url)) return fail("SDL_OpenURL");
}

/// Puts `text` on the clipboard (`SDL_SetClipboardText`), for the player to paste elsewhere.
pub fn setClipboard(text: [:0]const u8) Error!void {
    if (!c.SDL_SetClipboardText(text)) return fail("SDL_SetClipboardText");
}

/// Copy clipboard text into a bounded field when the player asks to paste.
pub fn clipboard(buffer: []u8) ?[]const u8 {
    const bytes = c.SDL_GetClipboardText() orelse return null;
    defer c.SDL_free(bytes);
    const text = std.mem.trim(u8, std.mem.span(bytes), " \r\n\t");
    if (text.len == 0 or text.len > buffer.len) return null;
    for (text) |ch| if (!std.ascii.isPrint(ch)) return null;
    @memcpy(buffer[0..text.len], text);
    return buffer[0..text.len];
}
