//! Gamepads in the menus and the movies, added by OpenReliant: the original's screens take only a
//! mouse and a keyboard. The window hands out what a gamepad does there as the pointer's, the
//! mouse's and the keyboard's own events (`Window.poll`), so that every screen works with it:
//!
//! - In the menus, the left stick moves the pointer, the A button clicks, the B button and the
//!   Start button are Escape, the D-pad is the arrow keys and the right stick is the wheel.
//! - In a movie, any button is Escape, which ends it.
//! - In flight, where the game reads the gamepad itself, the Start button is Escape, which opens
//!   the pause menu, and the D-pad with the Back button held gives keys that a mission needs and
//!   that the gamepad's bindings have no button left for.

const std = @import("std");
const c = @import("sdl");

const Event = @import("window.zig").Event;
const Key = @import("keyboard.zig").Key;

/// What the window shows, which decides what the buttons do.
pub const Use = enum { menus, movie, flight };

/// What the buttons stand in for.
const Output = enum {
    click,
    escape,
    up,
    down,
    left,
    right,
    jump_drive,
    comms,
    objectives,
    next_missile,

    fn event(output: Output, down: bool) Event {
        const key: Key = switch (output) {
            .click => return .{ .button = .{ .which = .left, .down = down } },
            .escape => .escape,
            .up => .up,
            .down => .down,
            .left => .left,
            .right => .right,
            .jump_drive => .j,
            .comms => .c,
            .objectives => .b,
            .next_missile => .period,
        };
        return .{ .key = .{ .scan = key, .down = down } };
    }
};

const Outputs = std.EnumSet(Output);

/// A button, by what it is for rather than where it is: a Nintendo gamepad has A and B the other
/// way round.
const Button = enum { a, b, start, back, up, down, left, right, other };

/// What the gamepads read, all of them together: the buttons held, and the sticks from -1 to 1.
const Reading = struct {
    buttons: std.EnumSet(Button) = .empty,
    left: @Vector(2, f32) = .{ 0, 0 },
    right: @Vector(2, f32) = .{ 0, 0 },

    fn outputs(reading: Reading, use: Use) Outputs {
        const held = reading.buttons;
        var wanted: Outputs = .empty;
        switch (use) {
            .movie => wanted.setPresent(.escape, held.count() > 0),
            .menus => {
                wanted.setPresent(.click, held.contains(.a));
                wanted.setPresent(.escape, held.contains(.b) or held.contains(.start));
                wanted.setPresent(.up, held.contains(.up));
                wanted.setPresent(.down, held.contains(.down));
                wanted.setPresent(.left, held.contains(.left));
                wanted.setPresent(.right, held.contains(.right));
            },
            .flight => {
                wanted.setPresent(.escape, held.contains(.start));
                const more = held.contains(.back);
                wanted.setPresent(.jump_drive, more and held.contains(.up));
                wanted.setPresent(.objectives, more and held.contains(.down));
                wanted.setPresent(.comms, more and held.contains(.left));
                wanted.setPresent(.next_missile, more and held.contains(.right));
            },
        }
        return wanted;
    }

    fn idle(reading: Reading) bool {
        return reading.buttons.count() == 0 and @reduce(.And, reading.left == @Vector(2, f32){ 0, 0 });
    }
};

/// The most gamepads read at once.
const most_pads = 8;
/// How long a reading lasts, in nanoseconds, so that a loop that polls until nothing is left ends.
const reading_lasts = 4 * std.time.ns_per_ms;
/// The longest step the pointer moves in one go, in seconds, after a wait.
const longest_step = 0.05;
/// The part of a stick's travel around its centre that counts as the centre.
const dead_zone = 0.15;
/// The pointer's speed with the stick pushed all the way, in heights of the window a second.
const pointer_speed = 1.2;
/// The wheel's, in notches a second.
const wheel_speed = 12;

pub const MenuPad = struct {
    pads: [most_pads]?*c.SDL_Gamepad = @splat(null),
    use: Use = .menus,
    /// Where the pointer is, as fractions of the window.
    at: @Vector(2, f32) = .{ 0.5, 0.5 },
    /// Whether the game has been told where the pointer is, and whether it has moved since.
    placed: bool = false,
    moved: bool = false,
    wheel: f32 = 0,
    /// What the buttons held stand for, and what of it the game has been told.
    wanted: Outputs = .empty,
    told: Outputs = .empty,
    read_at: u64 = 0,

    /// Takes the gamepad `id`, which was connected.
    pub fn add(menu: *MenuPad, id: c.SDL_JoystickID) void {
        for (&menu.pads) |*slot| {
            if (slot.* != null) continue;
            slot.* = c.SDL_OpenGamepad(id);
            return;
        }
    }

    pub fn remove(menu: *MenuPad, id: c.SDL_JoystickID) void {
        for (&menu.pads) |*slot| {
            const pad = slot.* orelse continue;
            if (c.SDL_GetGamepadID(pad) != id) continue;
            c.SDL_CloseGamepad(pad);
            slot.* = null;
        }
    }

    pub fn close(menu: *MenuPad) void {
        for (&menu.pads) |*slot| if (slot.*) |pad| {
            c.SDL_CloseGamepad(pad);
            slot.* = null;
        };
    }

    /// Notes that the mouse or a finger moved the pointer to `at`, which the stick goes on from.
    pub fn place(menu: *MenuPad, at: [2]f32) void {
        menu.at = at;
        menu.placed = true;
    }

    /// The next thing the gamepads did at `now`, in nanoseconds, over a window `size` across and
    /// down, or null.
    pub fn next(menu: *MenuPad, size: [2]u32, now: u64) ?Event {
        if (menu.due()) |event| return event;
        if (now -| menu.read_at < reading_lasts) return null;
        const seconds = @min(@as(f32, @floatFromInt(now -| menu.read_at)) / std.time.ns_per_s, longest_step);
        menu.read_at = now;
        menu.take(menu.read(), size, seconds);
        return menu.due();
    }

    fn take(menu: *MenuPad, reading: Reading, size: [2]u32, seconds: f32) void {
        menu.wanted = reading.outputs(menu.use);
        if (menu.use != .menus) return;
        const across = @as(f32, @floatFromInt(size[1])) / @as(f32, @floatFromInt(size[0]));
        const step = reading.left * @as(@Vector(2, f32), @splat(seconds * pointer_speed)) * @Vector(2, f32){ across, 1 };
        const at = std.math.clamp(menu.at + step, @as(@Vector(2, f32), @splat(0)), @as(@Vector(2, f32), @splat(1)));
        if (@reduce(.Or, at != menu.at) or (!menu.placed and !reading.idle())) menu.moved = true;
        menu.at = at;
        menu.wheel -= reading.right[1] * seconds * wheel_speed;
    }

    /// An event the last reading still owes the game: the pointer first, so that a click is where
    /// it is.
    fn due(menu: *MenuPad) ?Event {
        if (menu.moved) {
            menu.moved = false;
            menu.placed = true;
            return .{ .pointer = .{ .at = menu.at, .moved = .{ 0, 0 } } };
        }
        if (menu.wheel != 0) {
            defer menu.wheel = 0;
            return .{ .wheel = menu.wheel };
        }
        var changed = menu.wanted.xorWith(menu.told).iterator();
        const output = changed.next() orelse return null;
        menu.told.toggle(output);
        return output.event(menu.told.contains(output));
    }

    fn read(menu: *MenuPad) Reading {
        var reading: Reading = .{};
        for (menu.pads) |slot| {
            const pad = slot orelse continue;
            const nintendo = labelsSwapped(pad);
            for (0..c.SDL_GAMEPAD_BUTTON_COUNT) |index| {
                const button: c.SDL_GamepadButton = @intCast(index);
                if (!c.SDL_GetGamepadButton(pad, button)) continue;
                reading.buttons.insert(switch (button) {
                    c.SDL_GAMEPAD_BUTTON_SOUTH => if (nintendo) .b else .a,
                    c.SDL_GAMEPAD_BUTTON_EAST => if (nintendo) .a else .b,
                    c.SDL_GAMEPAD_BUTTON_START => .start,
                    c.SDL_GAMEPAD_BUTTON_BACK => .back,
                    c.SDL_GAMEPAD_BUTTON_DPAD_UP => .up,
                    c.SDL_GAMEPAD_BUTTON_DPAD_DOWN => .down,
                    c.SDL_GAMEPAD_BUTTON_DPAD_LEFT => .left,
                    c.SDL_GAMEPAD_BUTTON_DPAD_RIGHT => .right,
                    else => .other,
                });
            }
            reading.left = further(reading.left, stick(pad, c.SDL_GAMEPAD_AXIS_LEFTX, c.SDL_GAMEPAD_AXIS_LEFTY));
            reading.right = further(reading.right, stick(pad, c.SDL_GAMEPAD_AXIS_RIGHTX, c.SDL_GAMEPAD_AXIS_RIGHTY));
        }
        return reading;
    }
};

/// Whether the right face button is the one marked A. SDL has no mark for the Switch's own
/// controllers, which are all like that.
fn labelsSwapped(pad: *c.SDL_Gamepad) bool {
    if (@import("builtin").target.os.tag == .@"switch") return true;
    return c.SDL_GetGamepadButtonLabel(pad, c.SDL_GAMEPAD_BUTTON_EAST) == c.SDL_GAMEPAD_BUTTON_LABEL_A;
}

fn stick(pad: *c.SDL_Gamepad, x: c.SDL_GamepadAxis, y: c.SDL_GamepadAxis) @Vector(2, f32) {
    return curved(.{
        @as(f32, @floatFromInt(c.SDL_GetGamepadAxis(pad, x))) / std.math.maxInt(i16),
        @as(f32, @floatFromInt(c.SDL_GetGamepadAxis(pad, y))) / std.math.maxInt(i16),
    });
}

/// A stick's position with the dead zone taken out, and finer near the centre.
fn curved(raw: @Vector(2, f32)) @Vector(2, f32) {
    const length = @sqrt(@reduce(.Add, raw * raw));
    if (length <= dead_zone) return .{ 0, 0 };
    const travel = @min((length - dead_zone) / (1 - dead_zone), 1);
    return raw * @as(@Vector(2, f32), @splat(travel * travel / length));
}

fn further(one: @Vector(2, f32), other: @Vector(2, f32)) @Vector(2, f32) {
    return if (@reduce(.Add, other * other) > @reduce(.Add, one * one)) other else one;
}

test curved {
    try std.testing.expectEqual(@Vector(2, f32){ 0, 0 }, curved(.{ 0.1, -0.1 }));
    try std.testing.expectApproxEqAbs(-1, curved(.{ -1, 0 })[0], 1e-6);
    try std.testing.expect(curved(.{ 0.5, 0 })[0] < 0.25);
}

test "any button ends a movie" {
    var menu: MenuPad = .{ .use = .movie };
    menu.take(.{ .buttons = .initOne(.other) }, .{ 800, 600 }, 0.01);
    const press = menu.due().?.key;
    try std.testing.expectEqual(Key.escape, press.scan);
    try std.testing.expect(press.down);
    try std.testing.expectEqual(null, menu.due());
    // The button held as the menus follow shows the pointer, lets Escape go and presses nothing.
    menu.use = .menus;
    menu.take(.{ .buttons = .initOne(.other) }, .{ 800, 600 }, 0.01);
    try std.testing.expectEqual([2]f32{ 0.5, 0.5 }, menu.due().?.pointer.at);
    try std.testing.expect(!menu.due().?.key.down);
    try std.testing.expectEqual(null, menu.due());
}

test "the stick moves the pointer, and A clicks where it is" {
    var menu: MenuPad = .{};
    menu.take(.{ .buttons = .initOne(.a), .left = .{ 1, 0 } }, .{ 1000, 500 }, 0.05);
    const pointer = menu.due().?.pointer;
    try std.testing.expectApproxEqAbs(0.53, pointer.at[0], 1e-5);
    try std.testing.expectEqual(0.5, pointer.at[1]);
    try std.testing.expect(menu.due().?.button.down);
    try std.testing.expectEqual(null, menu.due());
    menu.take(.{}, .{ 1000, 500 }, 0.05);
    try std.testing.expect(!menu.due().?.button.down);
    try std.testing.expectEqual(null, menu.due());
}

test "in flight, only Start and the D-pad with Back held press keys" {
    const plain: Reading = .{ .buttons = .initMany(&.{ .a, .b, .up }), .left = .{ 1, 1 } };
    try std.testing.expectEqual(0, plain.outputs(.flight).count());
    const more: Reading = .{ .buttons = .initMany(&.{ .back, .up, .start }) };
    try std.testing.expectEqual(Outputs.initMany(&.{ .escape, .jump_drive }), more.outputs(.flight));
}
