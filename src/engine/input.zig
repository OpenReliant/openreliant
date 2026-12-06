//! Player input as the game reads it: DirectInput's device states, the control bindings, and the
//! setting that picks the device the player steers with. [`input/controls.zig`](input/controls.zig)
//! transcribes the actions and their default bindings. **Unknown:** the source files. The device
//! code lies between `DPSession.cpp`'s and `srAPI.cpp`'s, the player's controls between
//! `airipper.cpp`'s and `jump.cpp`'s.

const std = @import("std");
const log = std.log.scoped(.input);
const assert = std.debug.assert;

const layout = @import("../formats/layout.zig");
const profile = @import("profile.zig");
const language = @import("game/language.zig");

pub const controls = @import("input/controls.zig");
pub const force = @import("input/force.zig");
pub const power = @import("input/power.zig");
pub const flight = @import("input/flight.zig");

/// DirectInput's `DIJOYSTATE`, which the game polls the joystick into at `joystick` each simulation
/// step. The game sets the axes to run from -1000 to 1000.
pub const JoystickState = extern struct {
    x: i32,
    y: i32,
    z: i32,
    rx: i32,
    ry: i32,
    rz: i32,
    sliders: [2]i32,
    pov: [max_hats]u32,
    /// Nonzero while the button is down.
    buttons: [max_buttons]u8,

    /// The most hats and buttons it holds.
    pub const max_hats = 4;
    pub const max_buttons = 32;

    /// The value DirectInput reports for a centered hat.
    pub const centred: u32 = 0xFFFF_FFFF;

    /// The value DirectInput reports for a button down: its high bit.
    pub const pressed: u8 = 0x80;

    comptime {
        assert(@offsetOf(JoystickState, "rz") == 0x14);
        assert(@offsetOf(JoystickState, "buttons") == 0x30);
        assert(@sizeOf(JoystickState) == 0x50);
    }

    /// The first 32 buttons of the stick, as `JoystickState` holds them, as a set.
    pub fn buttonSet(state: *const JoystickState) ButtonSet {
        var set: ButtonSet = .empty;
        for (state.buttons, 0..) |button, number| set.setValue(number, button != 0);
        return set;
    }

    /// Where hat `n` points, in hundredths of a degree clockwise from forward, or null while it is
    /// centred.
    pub fn hat(state: JoystickState, n: usize) ?u32 {
        return if (state.pov[n] == centred) null else state.pov[n];
    }

    /// Where `axis`'s value lies.
    pub fn axis(state: *JoystickState, which: Axis) *i32 {
        return switch (which) {
            .x => &state.x,
            .y => &state.y,
            .z => &state.z,
            .rx => &state.rx,
            .ry => &state.ry,
            .rz => &state.rz,
            .slider => &state.sliders[0],
            .second_slider => &state.sliders[1],
        };
    }
};

/// Added by OpenReliant: the most controllers the game reads buttons from, the stick and up to 16
/// others (`platform.joystick.max_named`), and the most buttons it reads on each. `JoystickState`
/// holds only the first 32 buttons of the stick, as DirectInput's `DIJOYSTATE` does.
pub const max_controllers = 17;
pub const max_controller_buttons = 256;

/// The buttons down on each controller the game reads, the stick's first, by their numbers.
pub const Presses = [max_controllers]ButtonSet;
pub const ButtonSet = std.bit_set.Static(max_controller_buttons);
pub const no_presses: Presses = @splat(.empty);

/// OpenReliant's: the most axes of each controller that the CONTROLLER tab shows.
pub const max_raw_axes = 16;

/// OpenReliant's: each controller's axes as SDL reports them, from -32768 to 32767, before the
/// game's ranges and dead zone, the stick's first. The CONTROLLER tab shows them.
pub const RawAxes = [max_controllers][max_raw_axes]i16;
pub const no_raw_axes: RawAxes = @splat(@splat(0));

/// OpenReliant's: what the game uses an axis for.
pub const AxisRole = enum { x, y, throttle, twist };

/// OpenReliant's: an axis of a controller read with the stick, the stick being controller 0.
pub const AxisAt = struct { controller: u8 = 0, axis: u8 };

/// OpenReliant's: the axis each role is read from, or null for none.
pub const AxisRoles = std.EnumArray(AxisRole, ?AxisAt);

/// A joystick button: the controller it is on, 0 for the stick and then the others in the order
/// `Joystick.others` and `Devices.unattached` list them, and its number there.
pub const Button = struct {
    controller: u16 = 0,
    number: u8,
};

/// The button bound in `binding`, or null for none.
pub fn buttonOf(binding: controls.Binding) ?Button {
    const number = binding.button orelse return null;
    return .{ .controller = binding.controller, .number = number };
}

/// Binds `button` in `binding`, or no button for null.
pub fn setButton(binding: *controls.Binding, button: ?Button) void {
    binding.button = if (button) |held| held.number else null;
    binding.controller = if (button) |held| held.controller else 0;
}

/// The name `starlancer.ini` gives a controller other than the stick, in `Controllers` and before
/// `BUTTON` in a binding, kept in place so that it outlives the file's text.
pub const ControllerName = struct {
    bytes: [max_len]u8 = undefined,
    len: u8 = 0,

    pub const max_len = 64;

    /// `text`, cut to `max_len` bytes.
    pub fn of(text: []const u8) ControllerName {
        var name: ControllerName = .{ .len = @intCast(@min(text.len, max_len)) };
        @memcpy(name.bytes[0..name.len], text[0..name.len]);
        return name;
    }

    pub fn slice(name: *const ControllerName) []const u8 {
        return name.bytes[0..name.len];
    }
};

/// A controller the game reads with the stick: the name `starlancer.ini` gives it, its device's
/// name, and how many buttons it has.
pub const OtherController = struct {
    name: ControllerName = .{},
    device: ControllerName = .{},
    /// What `Controllers` should hold to name it, where it doesn't name it yet; empty otherwise.
    spec: ControllerName = .{},
    /// How many axes it has (`max_raw_axes` at most).
    axes: u8 = 0,
    buttons: u16 = 0,
};

/// A joystick's axes, in `DIJOYSTATE` order. DirectInput identifies an axis by its offset in
/// `DIJOYSTATE`.
pub const Axis = enum(u3) {
    x,
    y,
    /// The throttle, on most joysticks that have one.
    z,
    rx,
    ry,
    /// The twist.
    rz,
    /// The first slider, where some joysticks put the throttle.
    slider,
    second_slider,

    /// The range `joystick_object_found` (`0x004BD050`) sets for the axis, or null for axes the
    /// game doesn't set up or read.
    pub fn range(which: Axis) ?[2]i32 {
        return switch (which) {
            .x, .y, .rz => .{ -1000, 1000 },
            .z, .slider => .{ 0, 1000 },
            .rx, .ry, .second_slider => null,
        };
    }
};

/// The dead zone `joystick_object_found` sets for the whole device, in hundredths of a percent of
/// each axis's travel from the center: 10%. OpenReliant reads `DeadZone` from `starlancer.ini` to
/// change it.
pub const default_dead_zone: u16 = 1000;

/// A joystick device: OpenReliant's replacement for `joystick_device` (`0x005DDD24`), the game's
/// `IDirectInputDevice7`, with the calls the game makes on it. The platform implements it for each
/// connected controller, including gamepads.
pub const JoystickDevice = struct {
    context: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        capabilities: *const fn (context: *anyopaque) Capabilities,
        setRange: *const fn (context: *anyopaque, axis: Axis, min: i32, max: i32) void,
        setDeadZone: *const fn (context: *anyopaque, zone: u16) void,
        /// Also fills `presses` (added by OpenReliant): every button of the stick, past the 32
        /// that `state` holds, and those of the other controllers.
        poll: *const fn (context: *anyopaque, state: *JoystickState, presses: *Presses) error{Unplugged}!void,
        /// OpenReliant's: turns the motors of a controller that rumbles.
        rumble: *const fn (context: *anyopaque, motors: force.Motors) void,
        /// OpenReliant's: reads every controller's axes as SDL reports them. Null for a device
        /// that has none to show.
        rawAxes: ?*const fn (context: *anyopaque, axes: *RawAxes) void = null,
    };

    /// What `joystick_found` needs from the device: the counts from `GetCapabilities`, the axes
    /// `EnumObjects` reports, and the product name from DirectInput's enumeration.
    pub const Capabilities = struct {
        name: []const u8,
        axes: std.EnumSet(Axis),
        /// `DIDEVCAPS.dwButtons`. OpenReliant reads up to `max_controller_buttons`, where the game
        /// reads the 32 `JoystickState` holds.
        buttons: u16,
        /// `DIDEVCAPS.dwPOVs`, at most 4.
        hats: u8,
        /// Added by OpenReliant: whether the controller is a gamepad. A gamepad's buttons are
        /// numbered as in `GamepadButton`, and it has its own default bindings.
        kind: Kind = .joystick,
        /// Added by OpenReliant: whether it rumbles, which is how OpenReliant plays the force
        /// feedback (`force`), in place of DirectInput's force feedback (`DIDC_FORCEFEEDBACK`).
        rumbles: bool = false,
        /// Added by OpenReliant: the other controllers the game reads with the stick, whose
        /// buttons the bindings can name. The names only need to last until `Joystick.open`
        /// returns.
        others: []const Other = &.{},
        /// Added by OpenReliant: the name `Controllers` gives the stick, which the controls screen
        /// shows in place of JOY; empty for none.
        stick_name: []const u8 = "",
        /// Added by OpenReliant: how many axes the stick has, and the axis each role is read from.
        axis_count: u8 = 0,
        roles: AxisRoles = .initFill(null),

        /// `spec` is what `Controllers` should hold to name a controller it doesn't name yet, and
        /// empty for one it names.
        pub const Other = struct { name: []const u8, device: []const u8 = "", spec: []const u8 = "", buttons: u16, axes: u8 = 0 };
    };

    pub const Kind = enum { joystick, gamepad };

    pub fn capabilities(device: JoystickDevice) Capabilities {
        return device.vtable.capabilities(device.context);
    }

    /// `SetProperty(DIPROP_RANGE)` for one axis: the values it reports at either end of its travel.
    pub fn setRange(device: JoystickDevice, axis: Axis, min: i32, max: i32) void {
        device.vtable.setRange(device.context, axis, min, max);
    }

    /// `SetProperty(DIPROP_DEADZONE)` for the whole device: how far an axis can move from its
    /// center, in hundredths of a percent of its travel, and still read as centered.
    pub fn setDeadZone(device: JoystickDevice, zone: u16) void {
        device.vtable.setDeadZone(device.context, zone);
    }

    /// `Poll` and `GetDeviceState`, and every controller's buttons into `presses`. Fails if the
    /// device has been disconnected.
    pub fn poll(device: JoystickDevice, state: *JoystickState, presses: *Presses) error{Unplugged}!void {
        return device.vtable.poll(device.context, state, presses);
    }

    /// Turns the motors as hard as `motors` says, until the next call.
    pub fn rumble(device: JoystickDevice, motors: force.Motors) void {
        device.vtable.rumble(device.context, motors);
    }
};

/// The game's joystick globals: the device (`joystick_device`), its state (`joystick`,
/// `0x00588340`), the axes that were set up (`joystick_axes`), the button and hat counts
/// (`joystick_buttons`, `joystick_hats`), the name (`joystick_name`), and the latches
/// `control_active` uses to count each press only once (`button_latched`, `0x005DDC98`).
pub const Joystick = struct {
    device: ?JoystickDevice = null,
    state: JoystickState = idle,
    axes: JoystickAxes = std.mem.zeroes(JoystickAxes),
    /// The stick's buttons. The game reads at most the 32 of `JoystickState`, OpenReliant up to
    /// `max_controller_buttons`.
    buttons: u16 = 0,
    hats: u8 = 0,
    name: []const u8 = "",
    kind: JoystickDevice.Kind = .joystick,
    /// Whether the device rumbles (`force_feedback`, `0x0050E1A4`, for OpenReliant's rumble).
    rumbles: bool = false,
    /// OpenReliant's: the other controllers read with the stick, whose buttons are controllers 1
    /// on in `Button`.
    others: [max_controllers - 1]OtherController = @splat(.{}),
    other_count: u8 = 0,
    /// OpenReliant's: the name `Controllers` gives the stick, or empty for JOY.
    stick_name: ControllerName = .{},
    /// OpenReliant's: how many axes the stick has, the axis each role is read from, and every
    /// controller's axes as the last read found them (`RawAxes`).
    axis_count: u8 = 0,
    roles: AxisRoles = .initFill(null),
    raw: RawAxes = no_raw_axes,
    /// OpenReliant's: every controller's buttons down, as the last read found them. In the game,
    /// `state` holds the only buttons it reads.
    pressed: Presses = no_presses,
    latched: Presses = no_presses,
    /// OpenReliant's: the presses of the buttons that the other side has taken, which count as
    /// taken here too (`Keyboard.taken`).
    taken: Presses = no_presses,
    /// OpenReliant's: the state the main thread last polled, while a joystick is attached, for the
    /// game frames' joystick, which has no device of its own (`Devices.takeUp`). A read takes it in
    /// place of polling. Null for the main thread's joystick, which polls its device.
    handed: ?Handed = null,

    pub const Handed = struct { state: JoystickState, pressed: Presses, raw: RawAxes = no_raw_axes };

    /// The state when there is no device: all zero, as `read_joystick` leaves it.
    const idle = std.mem.zeroes(JoystickState);

    /// `joystick_found` (`0x004BD190`): stores the device's button and hat counts and its name,
    /// then, as `joystick_object_found` does, sets the range of each axis the game uses, marks it
    /// in `axes`, and sets the dead zone to `zone`. Not yet ported: turning off the centering
    /// spring of a force feedback joystick.
    ///
    /// OpenReliant's: the log then names the device, with its counts and the buttons down as it
    /// opened, which shows a button or a switch that stays down. The stick keeps up to
    /// `max_controller_buttons` buttons, and the other controllers read with it are kept too.
    pub fn open(joystick: *Joystick, device: JoystickDevice, zone: u16) void {
        const found = device.capabilities();
        joystick.* = .{
            .device = device,
            .buttons = @min(found.buttons, max_controller_buttons),
            .hats = @min(found.hats, JoystickState.max_hats),
            .name = found.name,
            .kind = found.kind,
            .rumbles = found.rumbles,
            .stick_name = .of(found.stick_name),
            .axis_count = @min(found.axis_count, max_raw_axes),
            .roles = found.roles,
        };
        for (found.others[0..@min(found.others.len, joystick.others.len)]) |other| {
            joystick.others[joystick.other_count] = .{ .name = .of(other.name), .device = .of(other.device), .spec = .of(other.spec), .buttons = @min(other.buttons, max_controller_buttons), .axes = @min(other.axes, max_raw_axes) };
            joystick.other_count += 1;
        }
        var axes = found.axes.iterator();
        while (axes.next()) |axis| {
            const range = axis.range() orelse continue;
            device.setRange(axis, range[0], range[1]);
            device.setDeadZone(zone);
            switch (axis) {
                inline else => |known| @field(joystick.axes, @tagName(known)) = true,
            }
        }
        var first = idle;
        var presses = no_presses;
        device.poll(&first, &presses) catch return;
        log.info("{s} is the {s}: {d} buttons, {d} hats; buttons down as it opened: {f}", .{ found.name, @tagName(found.kind), joystick.buttons, joystick.hats, ButtonsDown{ .set = &presses[0], .count = joystick.buttons } });
        for (joystick.others[0..joystick.other_count], presses[1..][0..joystick.other_count]) |*other, *on_it| {
            log.info("{s} is read with it: {d} buttons; buttons down as it opened: {f}", .{ other.name.slice(), other.buttons, ButtonsDown{ .set = on_it, .count = other.buttons } });
        }
    }

    /// The first `count` buttons down in `set`, for a log line: `2, 8`, or `none`.
    pub const ButtonsDown = struct {
        set: *const ButtonSet,
        count: u16,

        pub fn format(listed: ButtonsDown, writer: *std.Io.Writer) std.Io.Writer.Error!void {
            var any = false;
            for (0..listed.count) |number| {
                if (!listed.set.isSet(number)) continue;
                try writer.print("{s}{d}", .{ if (any) ", " else "", number });
                any = true;
            }
            if (!any) try writer.writeAll("none");
        }
    };

    /// Removes the device, for example when it has been disconnected; the joystick then reads as
    /// idle.
    pub fn close(joystick: *Joystick) void {
        joystick.* = .{};
    }

    /// `read_joystick` (`0x004BD300`): reads the device's state (all zero without a device), then
    /// clears the latches of the released buttons, its own and those the other side took
    /// (`taken`). A disconnected device is closed. The game frames' joystick takes the state the
    /// main thread handed over instead (`handed`).
    pub fn read(joystick: *Joystick) void {
        if (joystick.handed) |polled| {
            joystick.state = polled.state;
            joystick.pressed = polled.pressed;
            joystick.raw = polled.raw;
        } else {
            joystick.state = idle;
            joystick.pressed = no_presses;
            const device = joystick.device orelse return;
            device.poll(&joystick.state, &joystick.pressed) catch {
                joystick.close();
                return;
            };
            if (device.vtable.rawAxes) |rawAxes| rawAxes(device.context, &joystick.raw);
        }
        for (&joystick.latched, &joystick.taken, joystick.pressed) |*latched, *taken, now| {
            latched.setIntersection(now);
            taken.setIntersection(now);
        }
    }

    /// Whether a joystick is attached: the device itself, or for the game frames' joystick the
    /// state handed over with it.
    pub fn attached(joystick: Joystick) bool {
        return joystick.device != null or joystick.handed != null;
    }

    /// Turns the motors of a device that rumbles as hard as `motors` says.
    pub fn rumble(joystick: *const Joystick, motors: force.Motors) void {
        const device = joystick.device orelse return;
        if (joystick.rumbles) device.rumble(motors);
    }

    /// Whether the stick's button `number` is pressed. In the game, numbers beyond the 32 buttons
    /// of `JoystickState` never are; OpenReliant reads up to `max_controller_buttons`.
    pub fn down(joystick: *const Joystick, number: u8) bool {
        return joystick.held(.{ .number = number });
    }

    /// Whether `button` is pressed, on the stick or another controller. A button of a controller
    /// that isn't attached never is.
    pub fn held(joystick: *const Joystick, button: Button) bool {
        if (button.controller >= max_controllers) return false;
        return joystick.pressed[button.controller].isSet(button.number);
    }

    /// The name the controls screen shows for controller `controller` in place of JOY: the name
    /// `Controllers` gives the stick, or another controller's; null for JOY.
    pub fn shownName(joystick: *const Joystick, controller: u16) ?[]const u8 {
        if (controller == 0) return if (joystick.stick_name.len > 0) joystick.stick_name.slice() else null;
        return joystick.otherName(controller);
    }

    /// The name of controller `controller`, or null for the stick or one that isn't attached.
    pub fn otherName(joystick: *const Joystick, controller: u16) ?[]const u8 {
        if (controller == 0 or controller > joystick.other_count) return null;
        return joystick.others[controller - 1].name.slice();
    }

    /// How many buttons controller `controller` has, the stick's for 0, or 0 for one that isn't
    /// attached.
    pub fn buttonCount(joystick: *const Joystick, controller: u16) u16 {
        if (controller == 0) return joystick.buttons;
        if (controller > joystick.other_count) return 0;
        return joystick.others[controller - 1].buttons;
    }

    /// The controllers the joystick reads, the stick's first: 1 and the others.
    pub fn controllerCount(joystick: *const Joystick) u8 {
        return 1 + joystick.other_count;
    }

    /// How many axes controller `controller` has, the stick's for 0, or 0 for one that isn't
    /// attached.
    pub fn axisCount(joystick: *const Joystick, controller: u8) u8 {
        if (controller == 0) return joystick.axis_count;
        if (controller > joystick.other_count) return 0;
        return joystick.others[controller - 1].axes;
    }

    /// The role the game reads `at` as, or null for an axis it doesn't read.
    pub fn roleOf(joystick: *const Joystick, at: AxisAt) ?AxisRole {
        for (std.enums.values(AxisRole)) |role| {
            if (joystick.roles.get(role)) |source| if (std.meta.eql(source, at)) return role;
        }
        return null;
    }
};

/// Which of the joystick's axes the game set up: a byte for each axis, in the order of
/// `JoystickState`, which `joystick_object_found` sets when it gives the axis a range.
pub const JoystickAxes = extern struct {
    x: bool,
    y: bool,
    /// The throttle, when the joystick has one.
    z: bool,
    /// Never set: the game gives the axis no range and never reads it.
    rx: bool,
    /// Never set, like `rx`.
    ry: bool,
    /// The twist.
    rz: bool,
    /// The first slider, which the game reads as the throttle without a Z axis.
    slider: bool,
    /// Never set, like `rx`.
    second_slider: bool,

    comptime {
        // Each flag sits at its axis's offset in `JoystickState` over four.
        assert(@offsetOf(JoystickAxes, "rz") == @offsetOf(JoystickState, "rz") / 4);
        assert(@offsetOf(JoystickAxes, "slider") == @offsetOf(JoystickState, "sliders") / 4);
        assert(@sizeOf(JoystickAxes) == @offsetOf(JoystickState, "pov") / 4);
    }
};

/// DirectInput's `DIMOUSESTATE2`, which the game reads the mouse into at `mouse` each simulation
/// step: the movement since the previous read, and eight buttons.
pub const MouseState = extern struct {
    x: i32,
    y: i32,
    z: i32,
    /// Bit 7 is set while the button is down.
    buttons: [8]u8,

    comptime {
        assert(@offsetOf(MouseState, "buttons") == 0xC);
        assert(@sizeOf(MouseState) == 0x14);
    }
};

/// One action's bindings, an entry of `control_bindings`;
/// [`input/controls.zig`](input/controls.zig) lists the actions and the bindings the game starts
/// with.
pub const ControlBinding = extern struct {
    /// A DirectInput scan code (`DIK_*`), an index into `keyboard`.
    key: u16,
    modifier: Modifier,
    /// The action's name, which `starlancer.ini` keys its bindings by.
    name: [0x28]u8,
    /// The language string of the action's name as the controls screens show it.
    string: u16,
    /// The key's name, which the game copies in from `key_names` as it loads the bindings.
    key_name: [0x1E]u8,
    /// A joystick button, or -1 for none.
    button: i16,

    /// The modifier held with the key: either of its two keys, left or right, counts.
    pub const Modifier = enum(u16) {
        none = 0,
        shift = 1,
        control = 2,
        alt = 3,
        _,

        /// The word the game reads and writes the modifier by in `starlancer.ini` and
        /// `default.txt`, and shows on `WaitForKey`'s prompt (`0x004E8550`, `0x004E8548`,
        /// `0x004E8544`); null for none, and for one past them.
        pub fn word(modifier: Modifier) ?[]const u8 {
            return switch (modifier) {
                .none => null,
                .shift => "SHIFT",
                .control => "CONTROL",
                .alt => "ALT",
                _ => null,
            };
        }

        pub fn format(modifier: Modifier, writer: *std.Io.Writer) std.Io.Writer.Error!void {
            return layout.formatTagAs(Modifier, modifier, "modifier", writer);
        }
    };

    comptime {
        assert(@offsetOf(ControlBinding, "name") == 0x4);
        assert(@offsetOf(ControlBinding, "string") == 0x2C);
        assert(@offsetOf(ControlBinding, "key_name") == 0x2E);
        assert(@offsetOf(ControlBinding, "button") == 0x4C);
        assert(@sizeOf(ControlBinding) == 0x4E);
    }
};

/// The language strings the game writes bindings with, on the controls screens and in the prompt
/// `WaitForKey` shows: PRESS, before what to press, and JOY, before a joystick button's number
/// (`ButtonName`).
pub const press_string = 0x5AE;
pub const joy_string = 0x32C;

/// A joystick button as the game writes it: JOY and the button's number, as it holds it (`%s %d`,
/// `0x004E5444`). Print it with `{f}`. Added by OpenReliant: a button of another controller has
/// the controller's name in place of JOY.
pub const ButtonName = struct {
    strings: *const language.Language,
    button: u8,
    controller: ?[]const u8 = null,

    pub fn format(name: ButtonName, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        // A controller's name is written in capitals, as the screens write the keys' names.
        const controller = name.controller orelse return writer.print("{s} {d}", .{ name.strings.string(joy_string) orelse "", name.button });
        for (controller) |character| try writer.writeByte(std.ascii.toUpper(character));
        try writer.print(" {d}", .{name.button});
    }
};

test "Joystick.ButtonsDown" {
    var buffer: [16]u8 = undefined;
    var set: ButtonSet = .empty;
    try std.testing.expectEqualStrings("none", try std.mem.print(&buffer, "{f}", .{Joystick.ButtonsDown{ .set = &set, .count = 12 }}));
    set.set(2);
    set.set(8);
    // A button past the device's count isn't listed.
    set.set(12);
    try std.testing.expectEqualStrings("2, 8", try std.mem.print(&buffer, "{f}", .{Joystick.ButtonsDown{ .set = &set, .count = 12 }}));
}

test "JoystickState.buttonSet" {
    var state = std.mem.zeroes(JoystickState);
    state.buttons[31] = JoystickState.pressed;
    const set = state.buttonSet();
    try std.testing.expect(set.isSet(31) and !set.isSet(0));
}

test ButtonName {
    var buffer: [16]u8 = undefined;
    const strings: language.Language = .{ .strings = &.{} };
    // Without the strings, only the number shows.
    try std.testing.expectEqualStrings(" 3", try std.mem.print(&buffer, "{f}", .{ButtonName{ .strings = &strings, .button = 3 }}));
    // Another controller's button shows the controller's name.
    try std.testing.expectEqualStrings("THROTTLE 5", try std.mem.print(&buffer, "{f}", .{ButtonName{ .strings = &strings, .button = 5, .controller = "THROTTLE" }}));
}

test "every controller's raw axes and roles, handed over to the game frames" {
    var devices: Devices = .{};
    var stick = testStick();
    stick.capabilities.axis_count = 8;
    stick.capabilities.others = &.{.{ .name = "THROTTLE", .buttons = 14, .axes = 5 }};
    stick.capabilities.roles = .init(.{ .x = .{ .axis = 0 }, .y = .{ .axis = 1 }, .throttle = .{ .controller = 1, .axis = 2 }, .twist = null });
    devices.joystick.open(stick.device(), default_dead_zone);
    try std.testing.expectEqual(8, devices.joystick.axisCount(0));
    try std.testing.expectEqual(5, devices.joystick.axisCount(1));
    try std.testing.expectEqual(0, devices.joystick.axisCount(2));
    try std.testing.expectEqual(.throttle, devices.joystick.roleOf(.{ .controller = 1, .axis = 2 }).?);
    try std.testing.expectEqual(null, devices.joystick.roleOf(.{ .axis = 2 }));
    stick.raw[1][2] = -32768;
    devices.joystick.read();
    try std.testing.expectEqual(-32768, devices.joystick.raw[1][2]);
    // The game frames' joystick reads them from what the main thread handed over.
    var reading: Reading = .{};
    devices.handOver(&reading);
    var frames: Devices = .{};
    frames.takeUp(&reading);
    frames.joystick.read();
    try std.testing.expectEqual(-32768, frames.joystick.raw[1][2]);
}

test "the buttons of the stick past 32, and of another controller" {
    var devices: Devices = .{};
    var stick = testStick();
    stick.capabilities.buttons = 68;
    stick.capabilities.others = &.{.{ .name = "THROTTLE", .buttons = 14 }};
    devices.joystick.open(stick.device(), default_dead_zone);
    try std.testing.expectEqual(68, devices.joystick.buttons);
    try std.testing.expectEqualStrings("THROTTLE", devices.joystick.otherName(1).?);
    try std.testing.expectEqual(14, devices.joystick.buttonCount(1));
    try std.testing.expectEqual(null, devices.joystick.otherName(2));
    // The stick's button 40 and the throttle's button 3, each counted once.
    stick.extra[0].set(40);
    stick.extra[1].set(3);
    devices.joystick.read();
    const binding = devices.bindings.getPtr(.countermeasures);
    setButton(binding, .{ .number = 40 });
    try std.testing.expect(devices.active(.countermeasures, true));
    try std.testing.expect(!devices.active(.countermeasures, true));
    setButton(binding, .{ .controller = 1, .number = 3 });
    try std.testing.expect(devices.active(.countermeasures, true));
    try std.testing.expect(!devices.active(.countermeasures, true));
    // Released and pressed again, it counts again.
    stick.extra[1].unset(3);
    devices.joystick.read();
    stick.extra[1].set(3);
    devices.joystick.read();
    try std.testing.expect(devices.active(.countermeasures, true));
    // The stick shows as JOY, or by the name Controllers gives it, which also names it.
    try std.testing.expectEqual(null, devices.shownName(0));
    try std.testing.expectEqualStrings("THROTTLE", devices.shownName(1).?);
    devices.joystick.stick_name = .of("VKB");
    try std.testing.expectEqualStrings("VKB", devices.shownName(0).?);
    try std.testing.expectEqual(0, devices.controllerFor("vkb", true).?);
    try std.testing.expectEqual(0, devices.controllerFor("JOY", false).?);
    try std.testing.expectEqual(null, devices.controllerName(0));
    // A controller that isn't attached has no buttons down.
    setButton(binding, .{ .controller = 5, .number = 3 });
    try std.testing.expect(!devices.active(.countermeasures, false));
    setButton(binding, null);
    try std.testing.expectEqual(null, buttonOf(binding.*));
    try std.testing.expectEqual(0, binding.controller);
}

test "Devices.controllerFor" {
    var devices: Devices = .{};
    var stick = testStick();
    stick.capabilities.others = &.{.{ .name = "PEDALS2", .device = "Saitek Pro Flight Rudder Pedals", .buttons = 4 }};
    devices.joystick.open(stick.device(), default_dead_zone);
    // PEDALS, which Controllers gives to pedals that are unplugged, stays theirs: the Saitek
    // pedals, whose device's name contains it, don't take it.
    try std.testing.expectEqual(2, devices.controllerFor("PEDALS", true).?);
    try std.testing.expectEqualStrings("PEDALS", devices.controllerName(2).?);
    try std.testing.expectEqual(2, devices.controllerFor("pedals", false).?);
    try std.testing.expectEqual(1, devices.controllerFor("pedals2", true).?);
    // A name that Controllers doesn't define finds the stick or an attached controller by part
    // of its device's name.
    try std.testing.expectEqual(0, devices.controllerFor("stick", false).?);
    try std.testing.expectEqual(0, devices.controllerFor("TEST", false).?);
    try std.testing.expectEqual(1, devices.controllerFor("Rudder", false).?);
    try std.testing.expectEqual(3, devices.controllerFor("Rudder", true).?);
    // There is room for a different name in every binding.
    for (0..Devices.max_unattached - devices.unattached_count) |index| {
        var buffer: [16]u8 = undefined;
        const name = try std.mem.print(&buffer, "BOX{d}", .{index});
        try std.testing.expectEqualStrings(name, devices.controllerName(devices.controllerFor(name, false).?).?);
    }
    try std.testing.expectEqual(null, devices.controllerFor("ONE MORE", false));
}

/// A key an action can be bound to, an entry of `key_names` (`0x004E5CD0`): its DirectInput scan
/// code and its name, which `WinMain` renames by the keyboard's own (`key_names_rename`,
/// `0x004BCF70`; `KeyNames`).
pub const KeyName = extern struct {
    code: u32,
    name: [0x20]u8,

    comptime {
        assert(@sizeOf(KeyName) == 0x24);
    }
};

/// The keys' names as the controls screens show them, by scan code: the names the keyboard's
/// layout gives them, which `WinMain` takes from Windows as it starts (`key_names_rename`,
/// `0x004BCF70`) for every binding and every entry of `key_names`, and the loaders again for each
/// binding they read (`0x0042CA26`, `0x0042CCB2`). The platform names them (`set`); until it does,
/// they are the executable's own (`controls.keys`).
pub const KeyNames = struct {
    names: [256]Name = english,

    /// A name in the game's code page, as long as `key_name_get` (`0x004BCFF0`) keeps one.
    pub const Name = struct {
        bytes: [room]u8 = undefined,
        len: u8 = 0,

        /// `text`, already in the game's code page, cut to the room.
        fn of(text: []const u8) Name {
            var name: Name = .{ .len = @intCast(@min(text.len, room)) };
            @memcpy(name.bytes[0..name.len], text[0..name.len]);
            return name;
        }
    };

    /// The most bytes a name keeps: `key_name_get` tells `GetKeyNameTextA` one byte less than the
    /// 0x1D `WinMain` gives each name, and the terminator takes another.
    pub const room = 0x1D - 2;

    /// What a key the layout has no name for is called (`0x0050E1B4`).
    pub const unknown = "Unknown";

    /// The executable's names, and `unknown` for every key it names none.
    const english: [256]Name = names: {
        var table: [256]Name = @splat(.of(unknown));
        for (controls.keys) |key| table[key.code] = .of(key.name);
        break :names table;
    };

    /// The name of the key of scan code `code`; `unknown` past the codes.
    pub fn of(names: *const KeyNames, code: u16) []const u8 {
        if (code >= names.names.len) return unknown;
        const name = &names.names[code];
        return name.bytes[0..name.len];
    }

    /// The name of a binding's key `code` (`of`), and none for a binding without a key, which the
    /// loaders leave without a name (`0x0042CA2B`).
    pub fn ofBound(names: *const KeyNames, code: u16) []const u8 {
        return if (code == 0) "" else names.of(code);
    }

    /// Names the key of scan code `code` `text`, UTF-8 as the platform gives a name, in the game's
    /// code page (`language.encode`) and cut to the room; `unknown` for an empty name, as
    /// `key_name_get` names a key Windows has no name for.
    pub fn set(names: *KeyNames, code: u8, text: []const u8) void {
        var buffer: [room]u8 = undefined;
        const encoded = language.encode(&buffer, text);
        names.names[code] = .of(if (encoded.len == 0) unknown else encoded);
    }
};

/// How `player_controls` steers the player's ship: the `Controller` setting.
pub const ControlMode = enum(u32) {
    /// The joystick's axes, or the keyboard while no joystick is attached (`Devices.controlMode`).
    joystick = 0,
    /// Steering keys held step the inputs.
    keyboard = 1,
    /// The mouse's movement, gathered into a stick position.
    mouse = 2,
    _,

    pub fn format(mode: ControlMode, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        return layout.formatTagAs(ControlMode, mode, "controller", writer);
    }
};

/// A key, by its DirectInput scan code (`DIK_*`): its place on the keyboard, whatever it types.
/// The codes follow the IBM PC's set 1, with the extended keys from `0x80` up. The bindings and
/// `starlancer.ini` hold them, and `Keyboard` is indexed by them.
pub const Key = enum(u8) {
    escape = 0x01,
    one = 0x02,
    two = 0x03,
    three = 0x04,
    four = 0x05,
    five = 0x06,
    six = 0x07,
    seven = 0x08,
    eight = 0x09,
    nine = 0x0A,
    zero = 0x0B,
    minus = 0x0C,
    equals = 0x0D,
    backspace = 0x0E,
    tab = 0x0F,
    q = 0x10,
    w = 0x11,
    e = 0x12,
    r = 0x13,
    t = 0x14,
    y = 0x15,
    u = 0x16,
    i = 0x17,
    o = 0x18,
    p = 0x19,
    left_bracket = 0x1A,
    right_bracket = 0x1B,
    enter = 0x1C,
    left_control = 0x1D,
    a = 0x1E,
    s = 0x1F,
    d = 0x20,
    f = 0x21,
    g = 0x22,
    h = 0x23,
    j = 0x24,
    k = 0x25,
    l = 0x26,
    semicolon = 0x27,
    apostrophe = 0x28,
    grave = 0x29,
    left_shift = 0x2A,
    backslash = 0x2B,
    z = 0x2C,
    x = 0x2D,
    c = 0x2E,
    v = 0x2F,
    b = 0x30,
    n = 0x31,
    m = 0x32,
    comma = 0x33,
    period = 0x34,
    slash = 0x35,
    right_shift = 0x36,
    keypad_multiply = 0x37,
    left_alt = 0x38,
    space = 0x39,
    caps_lock = 0x3A,
    f1 = 0x3B,
    f2 = 0x3C,
    f3 = 0x3D,
    f4 = 0x3E,
    f5 = 0x3F,
    f6 = 0x40,
    f7 = 0x41,
    f8 = 0x42,
    f9 = 0x43,
    f10 = 0x44,
    num_lock = 0x45,
    scroll_lock = 0x46,
    keypad_7 = 0x47,
    keypad_8 = 0x48,
    keypad_9 = 0x49,
    keypad_minus = 0x4A,
    keypad_4 = 0x4B,
    keypad_5 = 0x4C,
    keypad_6 = 0x4D,
    keypad_plus = 0x4E,
    keypad_1 = 0x4F,
    keypad_2 = 0x50,
    keypad_3 = 0x51,
    keypad_0 = 0x52,
    keypad_period = 0x53,
    /// The key between the left Shift and Z on a European keyboard (`DIK_OEM_102`).
    non_us_backslash = 0x56,
    f11 = 0x57,
    f12 = 0x58,
    keypad_enter = 0x9C,
    right_control = 0x9D,
    keypad_divide = 0xB5,
    print_screen = 0xB7,
    right_alt = 0xB8,
    pause = 0xC5,
    home = 0xC7,
    up = 0xC8,
    page_up = 0xC9,
    left = 0xCB,
    right = 0xCD,
    end = 0xCF,
    down = 0xD0,
    page_down = 0xD1,
    insert = 0xD2,
    delete = 0xD3,
    left_windows = 0xDB,
    right_windows = 0xDC,
    menu = 0xDD,
    _,

    pub fn format(key: Key, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        return switch (key) {
            _ => writer.print("key 0x{X:0>2}", .{@backingInt(key)}),
            inline else => |named| writer.writeAll(@tagName(named)),
        };
    }
};

/// The keys the input code names, as indices into `Keyboard`: the modifiers, and the keys
/// `frame_controls` steers the orbiting views with.
pub const scan = struct {
    pub const escape = @backingInt(Key.escape);
    pub const left_control = @backingInt(Key.left_control);
    pub const left_shift = @backingInt(Key.left_shift);
    pub const right_shift = @backingInt(Key.right_shift);
    pub const left_alt = @backingInt(Key.left_alt);
    pub const right_control = @backingInt(Key.right_control);
    pub const right_alt = @backingInt(Key.right_alt);
    pub const up = @backingInt(Key.up);
    pub const left = @backingInt(Key.left);
    pub const right = @backingInt(Key.right);
    pub const down = @backingInt(Key.down);
};

/// The keyboard as the game reads it (`keyboard`, `0x00595C68`): each key down or up, by scan
/// code; and the latches `key_pressed` keeps so that a press counts once (`key_latched`,
/// `0x005D54EC`, and one for each modifier).
pub const Keyboard = struct {
    down: [256]bool = @splat(false),
    latched: [256]bool = @splat(false),
    shift_latched: bool = false,
    control_latched: bool = false,
    alt_latched: bool = false,
    /// Whether the keys 1 to 8 are the radio menu's, so that no action bound to them counts: while
    /// the communications window is open (`hud.State.commsOpen`). OpenReliant sets it before each
    /// tick for the game frames (`main.gameFrames`), and before them for the main thread.
    numbers_taken: bool = false,
    /// OpenReliant's: the presses the other side has taken, which count as taken here too: in the
    /// game frames' keyboard the main thread's, and in the main thread's the game frames', as each
    /// last handed them over (`Devices.takeUp`, `Devices.takePresses`). Like a latch, each is let
    /// go here once its key is up.
    taken: Latches = .{},

    /// A keyboard's latches: the presses it has taken (`latches`).
    pub const Latches = struct {
        keys: [256]bool = @splat(false),
        shift: bool = false,
        control: bool = false,
        alt: bool = false,
    };

    /// What `read_keyboard` (`0x004BD490`) does once it has the keys: frees the latches of the keys
    /// that are up, and of each modifier with both its keys up, its own and those the other side
    /// took (`taken`).
    pub fn read(keyboard: *Keyboard) void {
        for (&keyboard.latched, &keyboard.taken.keys, keyboard.down) |*latched, *taken, down| {
            if (down) continue;
            latched.* = false;
            taken.* = false;
        }
        if (!keyboard.shift()) {
            keyboard.shift_latched = false;
            keyboard.taken.shift = false;
        }
        if (!keyboard.control()) {
            keyboard.control_latched = false;
            keyboard.taken.control = false;
        }
        if (!keyboard.alt()) {
            keyboard.alt_latched = false;
            keyboard.taken.alt = false;
        }
    }

    /// The presses this keyboard has taken itself, which the other side counts as taken (`taken`).
    pub fn latches(keyboard: *const Keyboard) Latches {
        return .{
            .keys = keyboard.latched,
            .shift = keyboard.shift_latched,
            .control = keyboard.control_latched,
            .alt = keyboard.alt_latched,
        };
    }

    /// Whether a modifier is latched, here or by the other side.
    fn modifierLatched(keyboard: Keyboard) bool {
        const own = keyboard.shift_latched or keyboard.control_latched or keyboard.alt_latched;
        const taken = keyboard.taken;
        return own or taken.shift or taken.control or taken.alt;
    }

    fn shift(keyboard: Keyboard) bool {
        return keyboard.down[scan.left_shift] or keyboard.down[scan.right_shift];
    }

    fn control(keyboard: Keyboard) bool {
        return keyboard.down[scan.left_control] or keyboard.down[scan.right_control];
    }

    fn alt(keyboard: Keyboard) bool {
        return keyboard.down[scan.left_alt] or keyboard.down[scan.right_alt];
    }

    /// Whether `key` is down with `modifier` (`key_pressed`, `0x004BD570`). With `once`, only once
    /// for each press, and with no modifier, only while no modifier key is down; it latches the
    /// key and the modifier. Without it, with no modifier, only while no modifier is latched; it
    /// frees the key's latch and the modifier's. What the other side has taken counts as latched
    /// (`taken`).
    pub fn pressed(keyboard: *Keyboard, key: u8, modifier: ControlBinding.Modifier, once: bool) bool {
        if (!keyboard.down[key]) return false;
        if (!once) {
            switch (modifier) {
                .none => if (keyboard.modifierLatched()) return false,
                .shift => if (keyboard.shift()) {
                    keyboard.shift_latched = false;
                } else return false,
                .control => if (keyboard.control()) {
                    keyboard.control_latched = false;
                } else return false,
                .alt => if (keyboard.alt()) {
                    keyboard.alt_latched = false;
                } else return false,
                _ => return false,
            }
            keyboard.latched[key] = false;
            return true;
        }
        if (keyboard.latched[key] or keyboard.taken.keys[key]) return false;
        switch (modifier) {
            .none => if (keyboard.shift() or keyboard.control() or keyboard.alt()) return false,
            .shift => if (keyboard.shift()) {
                keyboard.shift_latched = true;
            } else return false,
            .control => if (keyboard.control()) {
                keyboard.control_latched = true;
            } else return false,
            .alt => if (keyboard.alt()) {
                keyboard.alt_latched = true;
            } else return false,
            _ => return false,
        }
        keyboard.latched[key] = true;
        return true;
    }

    /// Whether `key` is down with `modifier` as `cmd_WaitForKey` (`0x00459AE0`) asks: with either
    /// of the modifier's keys down where it has one, and whatever modifier keys are down where it
    /// has none. Unlike `pressed`, it latches nothing.
    ///
    /// **Fix:** the game never takes a key bound with Alt, so that a script waiting for one waits
    /// for ever unless the action has a joystick button. OpenReliant takes Alt as it takes Shift
    /// and Control.
    pub fn heldWith(keyboard: Keyboard, key: u8, modifier: ControlBinding.Modifier) bool {
        if (!keyboard.down[key]) return false;
        return switch (modifier) {
            .none => true,
            .shift => keyboard.shift(),
            .control => keyboard.control(),
            .alt => keyboard.alt(),
            _ => false,
        };
    }
};

/// The input settings `load_key_config` reads from the `KeyConfig` section of `starlancer.ini`,
/// with the game's defaults.
pub const Settings = struct {
    /// `ForceFeedback` (`0x0051DA4C`): whether the joystick's force feedback plays (`force`).
    force_feedback: bool = true,
    /// `JoystickInvert` (`joystick_invert`, `0x0051D610`): while false, pitch is reversed, from
    /// the stick, the keys and the mouse.
    joystick_invert: bool = true,
    /// `HatEnable` (`hat_enabled`, `0x0052029C`): whether the hat switches to the left, right and
    /// rear views.
    hat_enabled: bool = true,
    /// `TwistEnable` (`twist_enabled`, `0x00595D88`): whether the joystick's twist rolls the ship.
    /// A gamepad's right stick rolls whatever it says (`Devices.twistRolls`).
    twist_enabled: bool = false,
    /// `Controller` (`control_mode`, `0x0057E064`).
    control_mode: ControlMode = .joystick,
    /// Added by OpenReliant: `DeadZone` in the `JoyConfig` section, the joystick's dead zone in
    /// hundredths of a percent.
    dead_zone: u16 = default_dead_zone,
};

/// `control_bindings` (`0x004E2380`): each action's key, modifier and joystick button, starting
/// from the game's defaults, which `load_key_config` changes from `starlancer.ini`.
pub const Bindings = std.EnumArray(controls.Action, controls.Binding);

pub const actions = @import("input/actions.zig");

/// The executable's bindings for a controller of `kind`, which `default.txt` changes
/// (`game.interface.keyConfigDefaults`): the game's own table for a joystick, and for a gamepad
/// (added by OpenReliant) the same keys with `gamepad_buttons` as the buttons.
pub fn defaultBindings(kind: JoystickDevice.Kind) Bindings {
    var bindings: Bindings = undefined;
    for (std.enums.values(controls.Action)) |action| bindings.set(action, controls.binding(action));
    if (kind == .gamepad) {
        for (&bindings.values) |*binding| binding.button = null;
        for (gamepad_buttons) |pair| bindings.getPtr(pair[0]).button = @backingInt(pair[1]);
    }
    return bindings;
}

/// How OpenReliant numbers a gamepad's buttons when it presents the gamepad to the game as a
/// joystick. These are the numbers `JOY BUTTON` uses in `JoyConfig`. Face buttons are named by
/// position, not by label. The triggers and the four directions of the right stick are buttons too.
/// The left stick is the X and Y axes, the right stick's horizontal axis is the twist, and the
/// D-pad is the hat.
pub const GamepadButton = enum(u5) {
    south,
    east,
    west,
    north,
    back,
    guide,
    start,
    left_stick,
    right_stick,
    left_shoulder,
    right_shoulder,
    dpad_up,
    dpad_down,
    dpad_left,
    dpad_right,
    misc1,
    right_paddle1,
    left_paddle1,
    right_paddle2,
    left_paddle2,
    touchpad,
    misc2,
    misc3,
    misc4,
    misc5,
    misc6,
    left_trigger,
    right_trigger,
    right_stick_up,
    right_stick_down,
    right_stick_left,
    right_stick_right,
};

/// The default gamepad bindings, added by OpenReliant. Gamepads have no throttle axis, so the right
/// stick's up and down directions change the throttle, like the throttle keys.
pub const gamepad_buttons = [_]struct { controls.Action, GamepadButton }{
    .{ .fire_lasers, .right_trigger },
    .{ .launch_missile, .left_trigger },
    .{ .afterburners, .south },
    .{ .match_speed, .east },
    .{ .countermeasures, .west },
    .{ .target_nearest_enemy, .north },
    .{ .next_enemy_target, .right_shoulder },
    .{ .previous_enemy_target, .left_shoulder },
    .{ .accelerate, .right_stick_up },
    .{ .decelerate, .right_stick_down },
    .{ .afterburner_toggle, .left_stick },
    .{ .target_under_reticule, .right_stick },
    .{ .radar_ranges, .back },
};

/// A button's press that counts only once the button has come up since what it acts on began, so
/// that a press held over from before, which ended the screen or the movie before, acts on nothing
/// new.
pub const FreshPress = struct {
    /// Whether the button has stayed down since it began.
    held: bool = true,

    /// Whether the button, down where `down` has it, counts as pressed: down, and having come up
    /// since it began.
    pub fn pressed(press: *FreshPress, down: bool) bool {
        if (!down) press.held = false;
        return down and !press.held;
    }
};

test "Mouse.pixelsIn" {
    var mouse: Mouse = .{};
    try std.testing.expectEqual(null, mouse.pixelsIn(.{ 800, 600 }));
    mouse.at = .{ 0.5, 0.25 };
    try std.testing.expectEqual(@Vector(2, f32){ 400, 150 }, mouse.pixelsIn(.{ 800, 600 }).?);
}

test "Mouse.notches" {
    var mouse: Mouse = .{};
    // A trackpad turns the wheel by parts of a notch, which count once they make a whole one.
    mouse.wheel += 0.6;
    try std.testing.expectEqual(0, mouse.notches());
    mouse.wheel += 0.6;
    try std.testing.expectEqual(1, mouse.notches());
    mouse.wheel -= 2.5;
    try std.testing.expectEqual(-2, mouse.notches());
    try std.testing.expectApproxEqAbs(-0.3, mouse.wheel, 1e-5);
}

test FreshPress {
    var press: FreshPress = .{};
    // Held over from before, the press counts only once the button has come up.
    try std.testing.expect(!press.pressed(true));
    try std.testing.expect(!press.pressed(false));
    try std.testing.expect(press.pressed(true));
    try std.testing.expect(press.pressed(true));
}

/// The mouse, in place of DirectInput's: where the pointer is over the window, as fractions of its
/// size, and which buttons are down, as the platform last reported them, which the pause menu reads
/// (`menu_mouse_update`); and what `read_mouse` read at the last simulation step, which steers in
/// the mouse's mode (`player_controls`).
pub const Mouse = struct {
    /// Null until the pointer has been over the window.
    at: ?[2]f32 = null,
    buttons: Buttons = .{},
    /// The movement the platform has reported since the last read, in the mouse's counts.
    motion: [2]f32 = .{ 0, 0 },
    /// `mouse` (`0x00588398`): what the last read found.
    state: State = .{},
    /// Whether the stick has gathered the movement of the last read (`player_controls`).
    gathered: bool = false,
    /// The notches the wheel has turned that no screen has taken (`notches`), positive to scroll
    /// up. Added by OpenReliant, as the game reads no wheel.
    wheel: f32 = 0,

    /// Where the pointer is, in pixels of an area `size` pixels across, such as the window; null
    /// until the pointer has been over the window.
    pub fn pixelsIn(mouse: Mouse, size: [2]u32) ?@Vector(2, f32) {
        const share: @Vector(2, f32) = mouse.at orelse return null;
        return share * @as(@Vector(2, f32), @floatFromInt(@as(@Vector(2, u32), size)));
    }

    /// What `read_mouse` reads, the parts of `MouseState` the game uses: the movement since the
    /// read before, in whole counts, and the buttons down.
    pub const State = struct {
        moved: [2]i32 = .{ 0, 0 },
        buttons: Buttons = .{},
    };

    /// `read_mouse` (`0x004BD3A0`): the movement since the last read, in whole counts, the rest
    /// kept for the next, and the buttons down.
    pub fn read(mouse: *Mouse) void {
        const whole = @trunc(@as(@Vector(2, f32), mouse.motion));
        const moved: @Vector(2, i32) = @intFromFloat(whole);
        mouse.state = .{ .moved = moved, .buttons = mouse.buttons };
        mouse.motion = @as(@Vector(2, f32), mouse.motion) - whole;
        mouse.gathered = false;
    }

    /// The wheel's whole notches turned since they were last taken, positive to scroll up; the part
    /// of a notch left over waits for the next.
    pub fn notches(mouse: *Mouse) i32 {
        const whole = @trunc(mouse.wheel);
        mouse.wheel -= whole;
        return @intFromFloat(whole);
    }

    pub const Buttons = packed struct(u2) {
        left: bool = false,
        right: bool = false,

        pub fn any(buttons: Buttons) bool {
            return buttons.left or buttons.right;
        }
    };
};

/// OpenReliant's: what the main thread has read of the devices for the game frames
/// (`Devices.handOver`), which they take up before each tick (`Devices.takeUp`). The game frames
/// keep devices of their own, so they never read the main thread's.
pub const Reading = struct {
    /// The keys down, and the presses the main thread has taken.
    keyboard: Keyboard = .{},
    /// The joystick without its device: what it can do, the state last polled while it is
    /// attached (`Joystick.handed`), and the presses the main thread has taken.
    joystick: Joystick = .{},
    /// The mouse's movement that the game frames haven't taken up yet, in the mouse's counts.
    motion: [2]f32 = .{ 0, 0 },
    /// The mouse's buttons down.
    buttons: Mouse.Buttons = .{},
    bindings: Bindings = defaultBindings(.joystick),
    settings: Settings = .{},
};

/// The input state the game keeps in globals: the keyboard, joystick and mouse states, the
/// bindings and the input settings. The main thread has one set, which the platform fills; the
/// game frames have their own, which take up what the main thread has read (`Reading`).
pub const Devices = struct {
    keyboard: Keyboard = .{},
    joystick: Joystick = .{},
    mouse: Mouse = .{},
    bindings: Bindings = defaultBindings(.joystick),
    settings: Settings = .{},
    /// `default.txt` from the game folder, or a mod's replacement for it, which the bindings start
    /// from (`game.interface.keyConfigDefaults`); null if the folder doesn't have one, which leaves
    /// the executable's built-in bindings.
    defaults_file: ?profile.Profile = null,
    /// The keys' names as the keyboard's layout gives them, which the controls screens show.
    key_names: KeyNames = .{},
    /// **Improvement:** named mod actions shown in the controls screen (#617).
    mod_actions: ?*actions.Registry = null,
    /// OpenReliant's: the controllers that the bindings name but that aren't attached, numbered in
    /// `Button` after those attached. Their buttons are never down, and their bindings are written
    /// back as they were read.
    unattached: [max_unattached]ControllerName = @splat(.{}),
    unattached_count: u16 = 0,
    /// OpenReliant's: counts the times `game.interface.loadKeyConfig` has numbered the controllers
    /// again, as it does when a controller is plugged in or unplugged. A controller's number in a
    /// binding only holds until the count changes.
    numbering: u32 = 0,

    /// Room for a different controller in every value that names a button: two for each of the
    /// game's actions (`KeyConfig` and `JoyConfig`) and one for each mod action, so that no binding
    /// loses its button for want of room.
    pub const max_unattached = 2 * std.enums.values(controls.Action).len + actions.max_actions;

    /// The name the controls screen shows for controller `controller` (`Button`): the stick's
    /// name in `Controllers`, or null for JOY, or another controller's, attached or not.
    pub fn shownName(devices: *const Devices, controller: u16) ?[]const u8 {
        if (controller == 0) return devices.joystick.shownName(0);
        return devices.controllerName(controller);
    }

    /// The name of controller `controller` (`Button`), attached or not, or null for the stick or a
    /// number past them.
    pub fn controllerName(devices: *const Devices, controller: u16) ?[]const u8 {
        if (devices.joystick.otherName(controller)) |name| return name;
        if (controller <= devices.joystick.other_count) return null;
        const index = controller - devices.joystick.other_count - 1;
        if (index >= devices.unattached_count) return null;
        return devices.unattached[index].slice();
    }

    /// The controller `name` names in a binding, in any case. The order is: the stick for `JOY`,
    /// `STICK` or the name `Controllers` gives it, then an attached controller by the name
    /// `starlancer.ini` gives it, then a controller already kept as not attached. Then, unless
    /// `defined` says that `Controllers` defines the name, the stick or an attached controller
    /// whose device's name contains it. Any other name is kept as a controller that isn't
    /// attached, so a name that `Controllers` gives a controller that is unplugged keeps its
    /// bindings for that controller. Null only when there is no room left, which a load of the
    /// bindings never reaches.
    pub fn controllerFor(devices: *Devices, name: []const u8, defined: bool) ?u16 {
        const joystick = &devices.joystick;
        if (name.len == 0 or std.ascii.eqlIgnoreCase(name, stick_name) or std.ascii.eqlIgnoreCase(name, "STICK")) return 0;
        if (joystick.stick_name.len > 0 and std.ascii.eqlIgnoreCase(name, joystick.stick_name.slice())) return 0;
        const attached = joystick.others[0..joystick.other_count];
        for (attached, 1..) |*other, controller| {
            if (std.ascii.eqlIgnoreCase(other.name.slice(), name)) return @intCast(controller);
        }
        const first_unattached = joystick.other_count + 1;
        for (devices.unattached[0..devices.unattached_count], first_unattached..) |*other, controller| {
            if (std.ascii.eqlIgnoreCase(other.slice(), name)) return @intCast(controller);
        }
        if (!defined) {
            if (std.ascii.findIgnoreCase(joystick.name, name) != null) return 0;
            for (attached, 1..) |*other, controller| {
                if (std.ascii.findIgnoreCase(other.device.slice(), name) != null) return @intCast(controller);
            }
        }
        // `max_unattached` leaves room for every name the bindings can hold.
        if (devices.unattached_count == devices.unattached.len) return null;
        devices.unattached[devices.unattached_count] = .of(name);
        devices.unattached_count += 1;
        return first_unattached + devices.unattached_count - 1;
    }

    /// The name of the stick in a binding, as in `JOY BUTTON`.
    pub const stick_name = "JOY";

    /// What the player steers with: the controller chosen, but the keyboard while the joystick
    /// chosen is not attached, as `load_key_config` has it (`0x0042C8A5`).
    ///
    /// **Fix:** the game steers with the keyboard by changing the setting itself, which its controls
    /// screen then writes to `starlancer.ini`, so that the joystick is lost as the choice for every
    /// game after. OpenReliant keeps the choice, and steers with the joystick as soon as one is
    /// attached.
    pub fn controlMode(devices: Devices) ControlMode {
        if (devices.settings.control_mode == .joystick and !devices.joystick.attached()) return .keyboard;
        return devices.settings.control_mode;
    }

    /// Whether the joystick's twist rolls the ship: a joystick's where `TwistEnable` says so, and a
    /// gamepad's right stick always, as OpenReliant presents it to the game (`GamepadButton`).
    pub fn twistRolls(devices: Devices) bool {
        return devices.settings.twist_enabled or devices.joystick.kind == .gamepad;
    }

    /// Reads the keyboard, the joystick and the mouse, as `simulation_step` does at the start of
    /// each step.
    pub fn read(devices: *Devices) void {
        devices.keyboard.read();
        devices.joystick.read();
        devices.mouse.read();
    }

    /// OpenReliant's: the main thread reads its devices for the game frames, once a pass while the
    /// game plays: it lets go of the latches of the keys and the buttons that are up and polls the
    /// joystick. Then it hands over what the game frames read in `reading`, which they take up
    /// before each tick (`takeUp`). The mouse's movement moves into `reading`, so that it counts
    /// once.
    ///
    /// **Improvement:** the game reads its devices only at each step. The main thread reads them
    /// each pass, so the keys and buttons it reads itself, such as Escape and 0, can count a new
    /// press up to three ticks sooner.
    pub fn handOver(devices: *Devices, reading: *Reading) void {
        devices.keyboard.read();
        devices.joystick.read();
        reading.keyboard = devices.keyboard;
        reading.joystick = devices.joystick;
        reading.joystick.device = null;
        reading.joystick.handed = if (devices.joystick.device != null) .{ .state = devices.joystick.state, .pressed = devices.joystick.pressed, .raw = devices.joystick.raw } else null;
        reading.motion = @as(@Vector(2, f32), reading.motion) + devices.mouse.motion;
        devices.mouse.motion = .{ 0, 0 };
        reading.buttons = devices.mouse.buttons;
        reading.bindings = devices.bindings;
        reading.settings = devices.settings;
    }

    /// OpenReliant's: the game frames' devices take up what the main thread handed over in
    /// `reading` (`handOver`), before each tick: the keys down, the joystick, the mouse's movement
    /// and buttons, the bindings and the settings. The joystick's state waits for the next read,
    /// which takes it in place of a poll, and the mouse's movement moves over, so that it counts
    /// once. The presses the main thread has taken count as taken here too, so that the press that
    /// closed a screen or the pause menu does nothing in the game.
    pub fn takeUp(devices: *Devices, reading: *Reading) void {
        devices.keyboard.down = reading.keyboard.down;
        devices.keyboard.taken = reading.keyboard.latches();
        const own = devices.joystick;
        devices.joystick = reading.joystick;
        devices.joystick.state = own.state;
        devices.joystick.pressed = own.pressed;
        devices.joystick.raw = own.raw;
        devices.joystick.latched = own.latched;
        devices.joystick.taken = reading.joystick.latched;
        devices.mouse.motion = @as(@Vector(2, f32), devices.mouse.motion) + reading.motion;
        reading.motion = .{ 0, 0 };
        devices.mouse.buttons = reading.buttons;
        devices.bindings = reading.bindings;
        devices.settings = reading.settings;
    }

    /// OpenReliant's: the presses the game frames' devices (`other`) have taken count as taken on
    /// the main thread's too, after game frames have run. So a press counts once whichever side
    /// reads it, as it does when both sides read one keyboard.
    pub fn takePresses(devices: *Devices, other: *const Devices) void {
        devices.keyboard.taken = other.keyboard.latches();
        devices.joystick.taken = other.joystick.latched;
    }

    /// `control_active` (`0x00412630`): whether `action` is active because its joystick button is
    /// pressed, or its key is pressed with its modifier (or, without a modifier, with neither Shift
    /// nor Ctrl held). With `once`, each press counts only once: a button counts while it isn't
    /// latched, nor taken by the other side (`Joystick.taken`), and is then latched, and a key is
    /// checked with `key_pressed`. While the keyboard's `numbers_taken` is set, the keys 1 to 8 are
    /// ignored.
    pub fn active(devices: *Devices, action: controls.Action, once: bool) bool {
        return devices.bindingActive(devices.bindings.get(action), once);
    }

    /// Shared activation semantics for original and mod bindings.
    pub fn bindingActive(devices: *Devices, binding: controls.Binding, once: bool) bool {
        const keyboard = &devices.keyboard;
        if (buttonOf(binding)) |button| {
            const joystick = &devices.joystick;
            if (joystick.held(button)) {
                if (!once) return true;
                const latched = &joystick.latched[button.controller];
                if (!latched.isSet(button.number) and !joystick.taken[button.controller].isSet(button.number)) {
                    latched.set(button.number);
                    return true;
                }
            }
        }
        const number = binding.key >= @backingInt(Key.one) and binding.key <= @backingInt(Key.eight);
        if (keyboard.numbers_taken and number) return false;
        const key = std.math.lossyCast(u8, binding.key);
        if (once) return keyboard.pressed(key, binding.modifier, true);
        return switch (binding.modifier) {
            .none => !keyboard.shift() and !keyboard.control() and keyboard.down[key],
            .shift => keyboard.down[key] and keyboard.shift(),
            .control => keyboard.down[key] and keyboard.control(),
            .alt => keyboard.down[key] and keyboard.alt(),
            _ => false,
        };
    }
};

test Keyboard {
    var keyboard: Keyboard = .{};
    keyboard.down[scan.up] = true;
    // Once for each press: the latch holds until the key is up and the keyboard read again.
    try std.testing.expect(keyboard.pressed(scan.up, .none, true));
    try std.testing.expect(!keyboard.pressed(scan.up, .none, true));
    keyboard.read();
    try std.testing.expect(!keyboard.pressed(scan.up, .none, true));
    keyboard.down[scan.up] = false;
    keyboard.read();
    keyboard.down[scan.up] = true;
    try std.testing.expect(keyboard.pressed(scan.up, .none, true));

    // Held, it counts every time; with Shift down it counts only with the modifier.
    try std.testing.expect(keyboard.pressed(scan.up, .none, false));
    keyboard.down[scan.right_shift] = true;
    try std.testing.expect(keyboard.pressed(scan.up, .shift, false));
    try std.testing.expect(!keyboard.pressed(scan.up, .none, true));
}

test "Keyboard.heldWith" {
    var keyboard: Keyboard = .{};
    // A key up isn't held, whatever the modifier.
    try std.testing.expect(!keyboard.heldWith(scan.up, .none));
    keyboard.down[scan.up] = true;
    try std.testing.expect(keyboard.heldWith(scan.up, .none));
    try std.testing.expect(!keyboard.heldWith(scan.up, .control));
    // With no modifier it counts with Shift down too, and with Shift it needs either Shift.
    keyboard.down[scan.left_shift] = true;
    try std.testing.expect(keyboard.heldWith(scan.up, .none));
    try std.testing.expect(keyboard.heldWith(scan.up, .shift));
    // Alt counts as the other two do, and latches nothing.
    try std.testing.expect(!keyboard.heldWith(scan.up, .alt));
    keyboard.down[scan.right_alt] = true;
    try std.testing.expect(keyboard.heldWith(scan.up, .alt));
    try std.testing.expect(!keyboard.latched[scan.up] and !keyboard.alt_latched);
    // A modifier past the named ones never counts.
    try std.testing.expect(!keyboard.heldWith(scan.up, @fromBackingInt(9)));
}

test "Devices.active with the keyboard" {
    var devices: Devices = .{};
    const keyboard = &devices.keyboard;
    keyboard.down[controls.binding(.cockpit_camera).key] = true;
    try std.testing.expect(devices.active(.cockpit_camera, false));
    keyboard.numbers_taken = true;
    try std.testing.expect(!devices.active(.cockpit_camera, false));
    keyboard.numbers_taken = false;
    try std.testing.expect(devices.active(.cockpit_camera, true));
    try std.testing.expect(!devices.active(.cockpit_camera, true));
    // A binding with Ctrl counts only with it held.
    keyboard.down[controls.binding(.smart_target).key] = true;
    try std.testing.expect(!devices.active(.smart_target, false));
    keyboard.down[scan.left_control] = true;
    try std.testing.expect(devices.active(.smart_target, false));
}

test "the keys 1 to 8 while the radio's menu has them" {
    var devices: Devices = .{};
    devices.keyboard.numbers_taken = true;
    // The cockpit camera's 1 and the missile camera's 8 are the menu's; 9, 0 and the rest are not.
    try std.testing.expectEqual(@backingInt(Key.one), controls.binding(.cockpit_camera).key);
    try std.testing.expectEqual(@backingInt(Key.eight), controls.binding(.missile_camera).key);
    devices.keyboard.down[@backingInt(Key.eight)] = true;
    try std.testing.expect(!devices.active(.missile_camera, false));
    devices.bindings.getPtr(.missile_camera).key = @backingInt(Key.nine);
    devices.keyboard.down[@backingInt(Key.nine)] = true;
    try std.testing.expect(devices.active(.missile_camera, false));
}

test "Key.format" {
    var buffer: [16]u8 = undefined;
    try std.testing.expectEqualStrings("f2", try std.mem.print(&buffer, "{f}", .{Key.f2}));
    try std.testing.expectEqualStrings("key 0xFF", try std.mem.print(&buffer, "{f}", .{@as(Key, @fromBackingInt(0xFF))}));
    try std.testing.expectEqual(0xCB, scan.left);
}

test "ControlBinding.Modifier.word" {
    try std.testing.expectEqualStrings("CONTROL", ControlBinding.Modifier.control.word().?);
    try std.testing.expectEqualStrings("ALT", ControlBinding.Modifier.alt.word().?);
    try std.testing.expectEqual(null, ControlBinding.Modifier.none.word());
    try std.testing.expectEqual(null, @as(ControlBinding.Modifier, @fromBackingInt(9)).word());
}

test "ControlBinding.Modifier.format and ControlMode.format" {
    var buffer: [16]u8 = undefined;
    try std.testing.expectEqualStrings("alt", try std.mem.print(&buffer, "{f}", .{ControlBinding.Modifier.alt}));
    try std.testing.expectEqualStrings("modifier 9", try std.mem.print(&buffer, "{f}", .{@as(ControlBinding.Modifier, @fromBackingInt(9))}));
    try std.testing.expectEqualStrings("mouse", try std.mem.print(&buffer, "{f}", .{ControlMode.mouse}));
    try std.testing.expectEqualStrings("controller 7", try std.mem.print(&buffer, "{f}", .{@as(ControlMode, @fromBackingInt(7))}));
}

test "JoystickState.hat" {
    var state = std.mem.zeroes(JoystickState);
    state.pov = @splat(JoystickState.centred);
    state.pov[1] = 9000;
    try std.testing.expectEqual(null, state.hat(0));
    try std.testing.expectEqual(9000, state.hat(1).?);
    state.pov[0] = 0;
    try std.testing.expectEqual(0, state.hat(0).?);
}

/// A joystick device for the tests: it reports `state` and records the settings the game makes.
const TestDevice = struct {
    state: JoystickState = Joystick.idle,
    /// Buttons down past those of `state`: the stick's past 32, and the other controllers'.
    extra: Presses = no_presses,
    raw: RawAxes = no_raw_axes,
    capabilities: JoystickDevice.Capabilities,
    ranges: std.EnumArray(Axis, ?[2]i32) = .initFill(null),
    dead_zone: ?u16 = null,
    unplugged: bool = false,
    motors: ?force.Motors = null,

    pub fn device(test_device: *TestDevice) JoystickDevice {
        return .{ .context = test_device, .vtable = &.{
            .capabilities = capabilities_,
            .setRange = setRange,
            .setDeadZone = setDeadZone,
            .poll = poll,
            .rumble = rumble,
            .rawAxes = rawAxes,
        } };
    }

    fn rawAxes(context: *anyopaque, axes: *RawAxes) void {
        const test_device: *TestDevice = @ptrCast(@alignCast(context));
        axes.* = test_device.raw;
    }

    fn rumble(context: *anyopaque, motors: force.Motors) void {
        const test_device: *TestDevice = @ptrCast(@alignCast(context));
        test_device.motors = motors;
    }

    fn capabilities_(context: *anyopaque) JoystickDevice.Capabilities {
        const test_device: *TestDevice = @ptrCast(@alignCast(context));
        return test_device.capabilities;
    }

    fn setRange(context: *anyopaque, axis: Axis, min: i32, max: i32) void {
        const test_device: *TestDevice = @ptrCast(@alignCast(context));
        test_device.ranges.set(axis, .{ min, max });
    }

    fn setDeadZone(context: *anyopaque, zone: u16) void {
        const test_device: *TestDevice = @ptrCast(@alignCast(context));
        test_device.dead_zone = zone;
    }

    fn poll(context: *anyopaque, state: *JoystickState, presses: *Presses) error{Unplugged}!void {
        const test_device: *TestDevice = @ptrCast(@alignCast(context));
        if (test_device.unplugged) return error.Unplugged;
        state.* = test_device.state;
        presses.* = test_device.extra;
        presses[0].setUnion(state.buttonSet());
    }
};

test "the joystick chosen, and a gamepad's roll" {
    var devices: Devices = .{};
    // The joystick chosen steers once one is attached; until then, the keyboard.
    try std.testing.expectEqual(ControlMode.keyboard, devices.controlMode());
    var stick = testing.stick();
    devices.joystick.open(stick.device(), default_dead_zone);
    try std.testing.expectEqual(ControlMode.joystick, devices.controlMode());
    // Another choice stands whatever is attached.
    devices.settings.control_mode = .mouse;
    try std.testing.expectEqual(ControlMode.mouse, devices.controlMode());
    // A joystick's twist rolls by `TwistEnable`, a gamepad's right stick always.
    try std.testing.expect(!devices.twistRolls());
    devices.joystick.kind = .gamepad;
    try std.testing.expect(devices.twistRolls());
}

/// What the tests elsewhere plug in: `testStick`'s device.
pub const testing = struct {
    pub const Device = TestDevice;
    pub const stick = testStick;
};

/// A four-axis flight stick with twelve buttons and a hat, for the tests.
fn testStick() TestDevice {
    return .{ .capabilities = .{
        .name = "Test Stick",
        .axes = .initMany(&.{ .x, .y, .rz, .slider }),
        .buttons = 12,
        .hats = 1,
    } };
}

test Joystick {
    var stick = testStick();
    var joystick: Joystick = .{};
    joystick.open(stick.device(), default_dead_zone);
    // The axes the game uses get their ranges and are marked; the dead zone is 10%.
    try std.testing.expectEqual([2]i32{ -1000, 1000 }, stick.ranges.get(.x).?);
    try std.testing.expectEqual([2]i32{ 0, 1000 }, stick.ranges.get(.slider).?);
    try std.testing.expectEqual(null, stick.ranges.get(.z));
    try std.testing.expect(joystick.axes.x and joystick.axes.rz and joystick.axes.slider and !joystick.axes.z);
    try std.testing.expectEqual(1000, stick.dead_zone.?);
    try std.testing.expectEqual(12, joystick.buttons);
    try std.testing.expectEqualStrings("Test Stick", joystick.name);

    // Reading copies the device's state and clears the latches of released buttons.
    stick.state.x = 250;
    stick.state.buttons[3] = JoystickState.pressed;
    joystick.latched[0].set(3);
    joystick.latched[0].set(4);
    joystick.read();
    try std.testing.expectEqual(250, joystick.state.x);
    try std.testing.expect(joystick.latched[0].isSet(3) and !joystick.latched[0].isSet(4));
    try std.testing.expect(joystick.down(3) and !joystick.down(4) and !joystick.down(200));

    // A stick that doesn't rumble is left alone; one that does turns its motors.
    joystick.rumble(.{ .low = 1 });
    try std.testing.expectEqual(null, stick.motors);
    stick.capabilities.rumbles = true;
    joystick.open(stick.device(), default_dead_zone);
    joystick.rumble(.{ .low = 1 });
    try std.testing.expectEqual(force.Motors{ .low = 1 }, stick.motors.?);

    // Once disconnected, it reads as idle and is closed.
    stick.unplugged = true;
    joystick.read();
    try std.testing.expectEqual(null, joystick.device);
    try std.testing.expectEqual(0, joystick.state.x);
    joystick.read();
    try std.testing.expectEqual(0, joystick.state.x);
}

test "Devices.active with the joystick's buttons" {
    var stick = testStick();
    var devices: Devices = .{};
    devices.joystick.open(stick.device(), default_dead_zone);
    const fire = controls.binding(.fire_lasers).button.?;

    // A held button counts every time; with `once`, only once per press.
    stick.state.buttons[fire] = JoystickState.pressed;
    devices.read();
    try std.testing.expect(devices.active(.fire_lasers, false));
    try std.testing.expect(devices.active(.fire_lasers, true));
    try std.testing.expect(!devices.active(.fire_lasers, true));
    try std.testing.expect(devices.active(.fire_lasers, false));
    devices.read();
    try std.testing.expect(!devices.active(.fire_lasers, true));
    stick.state.buttons[fire] = 0;
    devices.read();
    stick.state.buttons[fire] = JoystickState.pressed;
    devices.read();
    try std.testing.expect(devices.active(.fire_lasers, true));

    // The key still works too.
    stick.state.buttons[fire] = 0;
    devices.read();
    devices.keyboard.down[controls.binding(.fire_lasers).key] = true;
    try std.testing.expect(devices.active(.fire_lasers, false));
}

test "the game frames' devices" {
    var stick = testStick();
    var devices: Devices = .{};
    var reading: Reading = .{};
    var game: Devices = .{};
    const key: u8 = @intCast(controls.binding(.launch_missile).key);

    // A press the main thread took, such as the one that closed the pause menu, does nothing in
    // the game frames until the key comes up and is pressed again.
    devices.keyboard.down[key] = true;
    try std.testing.expect(devices.keyboard.pressed(key, .none, true));
    devices.handOver(&reading);
    game.takeUp(&reading);
    try std.testing.expect(game.keyboard.down[key]);
    try std.testing.expect(!game.active(.launch_missile, true));
    devices.keyboard.down[key] = false;
    devices.handOver(&reading);
    game.takeUp(&reading);
    game.read();
    devices.keyboard.down[key] = true;
    devices.handOver(&reading);
    game.takeUp(&reading);
    try std.testing.expect(game.active(.launch_missile, true));
    // And the press the game frames took doesn't count again on the main thread.
    devices.takePresses(&game);
    try std.testing.expect(!devices.keyboard.pressed(key, .none, true));

    // A modifier the game frames latched, and then freed with a held key as the orbiting views do,
    // stays free.
    devices.keyboard.down[scan.left_shift] = true;
    devices.keyboard.down[scan.up] = true;
    devices.handOver(&reading);
    game.takeUp(&reading);
    try std.testing.expect(game.keyboard.pressed(scan.up, .shift, true));
    devices.takePresses(&game);
    devices.handOver(&reading);
    game.takeUp(&reading);
    try std.testing.expect(!game.keyboard.pressed(scan.up, .none, false));
    try std.testing.expect(game.keyboard.pressed(scan.up, .shift, false));
    devices.takePresses(&game);
    devices.handOver(&reading);
    game.takeUp(&reading);
    try std.testing.expect(game.keyboard.pressed(scan.up, .none, false));

    // The joystick steers in the game frames while the main thread's is attached; its state
    // reaches them as they read it, as a poll would.
    devices.settings.control_mode = .joystick;
    devices.joystick.open(stick.device(), default_dead_zone);
    stick.state.x = 250;
    devices.handOver(&reading);
    game.takeUp(&reading);
    try std.testing.expectEqual(ControlMode.joystick, game.controlMode());
    try std.testing.expectEqual(null, game.joystick.device);
    try std.testing.expectEqual(0, game.joystick.state.x);
    game.read();
    try std.testing.expectEqual(250, game.joystick.state.x);
    stick.unplugged = true;
    devices.handOver(&reading);
    game.takeUp(&reading);
    game.read();
    try std.testing.expectEqual(ControlMode.keyboard, game.controlMode());
    try std.testing.expectEqual(0, game.joystick.state.x);

    // The mouse's movement counts once, however often it's handed over and taken up.
    devices.mouse.motion = .{ 3, 0 };
    devices.handOver(&reading);
    devices.mouse.motion = .{ 2, 1 };
    devices.handOver(&reading);
    game.takeUp(&reading);
    game.takeUp(&reading);
    game.read();
    try std.testing.expectEqual([2]i32{ 5, 1 }, game.mouse.state.moved);
}

test KeyNames {
    var names: KeyNames = .{};
    // The executable's names until the platform's, and Unknown for a key it names none.
    try std.testing.expectEqualStrings("SPACE", names.of(0x39));
    try std.testing.expectEqualStrings(KeyNames.unknown, names.of(250));
    try std.testing.expectEqualStrings(KeyNames.unknown, names.of(0x139));
    // The layout's, in the game's code page and cut to the room; Unknown for none.
    names.set(0x10, "A");
    try std.testing.expectEqualStrings("A", names.of(0x10));
    names.set(0x1A, "\u{DC}");
    try std.testing.expectEqualStrings("\xDC", names.of(0x1A));
    names.set(0x39, "");
    try std.testing.expectEqualStrings(KeyNames.unknown, names.of(0x39));
    names.set(0x1C, "Keypad Enter, the one on the right");
    try std.testing.expectEqual(KeyNames.room, names.of(0x1C).len);
    // A binding without a key has no name.
    try std.testing.expectEqualStrings("", names.ofBound(0));
    try std.testing.expectEqualStrings("A", names.ofBound(0x10));
}

test defaultBindings {
    const stick = defaultBindings(.joystick);
    try std.testing.expectEqual(0, stick.get(.fire_lasers).button.?);
    try std.testing.expectEqual(null, stick.get(.accelerate).button);
    const pad = defaultBindings(.gamepad);
    try std.testing.expectEqual(@backingInt(GamepadButton.right_trigger), pad.get(.fire_lasers).button.?);
    try std.testing.expectEqual(@backingInt(GamepadButton.right_stick_up), pad.get(.accelerate).button.?);
    // Gamepad bindings drop the joystick buttons but keep every key.
    try std.testing.expectEqual(null, pad.get(.strafe_left).button);
    for (std.enums.values(controls.Action)) |action| {
        try std.testing.expectEqual(stick.get(action).key, pad.get(action).key);
    }
    // No two actions share a gamepad button.
    var used: std.EnumSet(GamepadButton) = .empty;
    for (gamepad_buttons) |pair| {
        try std.testing.expect(!used.contains(pair[1]));
        used.insert(pair[1]);
    }
}

test {
    std.testing.refAllDecls(@This());
}

// --- The player's controls -----------------------------------------------------------------

const gameobj = @import("game/gameobj.zig");
const motion = @import("game/motion.zig");
const players = @import("game/players.zig");
const ship_devices = @import("game/ship_devices.zig");
const create = @import("game/create.zig");
const gameflow = @import("game/gameflow.zig");
const camera = @import("game/camera.zig");
const guns = @import("game/guns.zig");
const hud = @import("game/hud.zig");
const hog_snd = @import("game/hog_snd.zig");
const betty = hog_snd.betty;
const ai = @import("game/ai.zig");
const aigeneric = @import("game/aigeneric.zig");
const radio = @import("game/radio.zig");
const objects = @import("game/objects.zig");
const missiles = @import("game/missiles.zig");
const cloak = @import("game/cloak.zig");
const launch = @import("game/launch.zig");
const events = @import("game/mission/events.zig");
const math = @import("surrender/math.zig");

/// Local input latches, presentation and mission state, held in globals by the original.
/// Simulation-owned flight state is `players.State.controls`; the remaining participant mission
/// state follows in [#1367](https://github.com/OpenReliant/openreliant/issues/1367).
pub const Player = struct {
    /// `mouse_missile_latched` (`0x0051CEFA`): set once the right button has launched a missile in
    /// the mouse's mode, until it is let go.
    mouse_launched: bool = false,
    /// `powerball_held` (`0x0051CEF8`): set while POWERBALL WINDOW is held, and for the frame its
    /// locked form opens the power window. The stick then moves the power instead of steering.
    power_held: bool = false,
    /// `0x0051CEFC`: set while SHIELD BALANCING is held. The stick then shifts the shields fore and
    /// aft instead of steering.
    balancing_shields: bool = false,
    /// How the mission is ending, which the player's ship's end decides.
    ending: @import("game/main.zig").Ending = .playing,
    /// `0x00588338`: how many times the script has ended the mission (`TerminateMission`), which
    /// ends it once the frame is over (`main.missionFrame`); a mission's start clears it.
    terminated: u32 = 0,
    /// What the mission's scene shows (`0x00587CD4`).
    showing: @import("game/main.zig").Showing = .everything,
    /// What the camera views (`camera.Viewing`), which the game keeps whether or not anything is
    /// drawn.
    viewing: camera.Viewing = .{},
    /// `player_carrier` (`0x0057E05C`): the ship the player's ship launched from, which the
    /// launch's cutaway leaves out, and none from the mission's start until a launch names it.
    carrier: ?gameobj.ObjectRef = null,
    /// `0x0052987C`: the timer's tick from which PERMISSION TO LAND is heard again
    /// (`radio.permissionToLand`).
    permission_heard_from: u32 = 0,
    /// Whether the pilot is female (`0x00562F16`), whose own lines the radio then plays in the
    /// female voice (`radio.playerSays`). The pilot roster sets it (`pilot_roster.Pilot`), for
    /// each mission the front end starts.
    female: bool = false,
    /// The cutaway the player's launch from the Reliant shows.
    cutaway: @import("game/launch/reliant.zig").Cutaway = .none,
    /// The Yamato's launch cutaway and six steam emitters (`launches_init`, `0x00418A70`).
    yamato_launch: @import("game/launch/yamato.zig").Effects = .{},
    /// `0x005E82F0`: set while the player's ship jumps in, which cuts the dust's streaks shorter
    /// (`srstars.Field.shortened`); the loading before a mission's start clears it (`jump_init`,
    /// `0x00416490`).
    jumping_in: bool = false,
    /// The flyback markers the mission's script sets, which point the player's ship back to what it
    /// strays from (`nextNavPoint`).
    flyback: Flyback = .{},
    /// `primary_target` (`0x005883DC`): the mission's primary target, which its script names
    /// (`SetPrimaryTarget`) and PRIMARY TARGET makes the player's target; none from the mission's
    /// start (`mission_start`, `0x004935C9`).
    primary_target: ?aigeneric.Aim = null,
    /// The scanner the mission's script sets off (`Scanner`), and its beep; off from a mission's
    /// start.
    scanner: @import("game/main.zig").scanner.Scanner = .{},
    /// What the radio's remarks keep, and what the mission's script has them leave unsaid, which a
    /// mission's start clears.
    remarks: radio.Remarks = .{},
    /// The radio's menu, which the display's window 11 shows.
    menu: radio.menu.Menu = .{},
    /// The mission's odds of how the pilot fares after ejecting.
    rescue_odds: @import("game/aieject.zig").RescueOdds = .{},
    /// The pilot's kills over the whole campaign.
    kills: players.Kills = .{},
    /// `skull_count_kept` (0x00562D24) holds the total from the last completed mission.
    /// Starting a mission restores it, discarding kills from a failed attempt.
    kept_kills: i32 = 0,
    /// `pilot_rank` (`0x00562DEC`): the pilot's rank, from 0, which the end of a mission the pilot
    /// comes through raises by the kills (`gameflow.promote`), and which with the campaign's tier
    /// sets how many ships the loadout offers. A new pilot starts at 0 (`campaign_new`,
    /// `0x004751DE`).
    rank: gameflow.Rank = 0,

    pub fn carrierIn(player: *const Player, all: *const create.Objects) ?u16 {
        return (player.carrier orelse return null).resolve(all);
    }
};

/// The factor from joystick axis units to steering input (`0x004DC418`): -1000 to 1000 becomes -1
/// to 1.
const axis_scale: f32 = 0.001;

/// How far from the centre the mouse's stick reaches, in counts (`mouse_range`, `0x004E2378`), and
/// the share of that about the centre that steers nothing (`mouse_dead_band`, `0x004E237C`).
const mouse_range = flight.mouse_range;
const mouse_dead_band: f32 = 0.3;

/// What the mouse's movement is multiplied by, over `mouse_range`, to move the power or shift the
/// shields (`0x004DC554`).
const mouse_hold_scale = flight.mouse_hold_scale;

/// The steering input from the mouse's stick along one axis (`player_controls`): nothing within the
/// dead band of the centre, and from there out to the full deflection at the edge.
fn mouseAxis(position: i16) f32 {
    const v = @as(f32, @floatFromInt(position)) / @as(f32, @floatFromInt(mouse_range));
    if (v < 0) return if (-mouse_dead_band < v) 0 else (mouse_dead_band + 1) * v + mouse_dead_band;
    return if (v < mouse_dead_band) 0 else (mouse_dead_band + 1) * v - mouse_dead_band;
}

/// `player_throttle_keys` (`0x004132C0`): ACCELERATE and DECELERATE step the throttle setting and
/// the ship's throttle, and ZERO THROTTLE and FULL THROTTLE set both and stop MATCH SPEED. The
/// ship's throttle then follows the setting, unless its afterburner is burning.
pub fn playerThrottleKeys(state: *flight.State, devices: *Devices, object: *gameobj.GameObject) void {
    flight.applyThrottle(state, object, throttleCommand(devices), .frame);
}

fn throttleCommand(devices: *Devices) flight.Throttle {
    const accelerate = devices.active(.accelerate, false);
    const decelerate = !accelerate and devices.active(.decelerate, false);
    const zero = devices.active(.zero_throttle, true);
    const full = devices.active(.full_throttle, true);
    return .{ .keys = .{ .accelerate = accelerate, .decelerate = decelerate, .zero = zero, .full = full } };
}

/// `player_controls` (`0x00413410`): the update of the Player Control order (100), the player's own
/// controls, in three parts: the steering, the throttle and the burns (`playerControls`), the
/// target's speed (`matchSpeed`), and the weapons and the ship's other actions (`playerWeapons`).
/// The game reads MATCH SPEED among the keys after the throttle's and the strafe keys, and the
/// weapons' keys among the rest; OpenReliant runs the parts in turn, since nothing between reads
/// the throttle `matchSpeed` sets or what `playerWeapons` does. Local input reads devices here.
/// **Improvement:** participant commands run without devices, using the same flight rules.
pub fn playerControlOrder(ctx: aigeneric.Context, index: u16) void {
    const world = ctx.world;
    const all = world.objects;
    const slot = &all.slots[index];
    const combat = slot.combat orelse return;
    // A queued participant command takes precedence even for slot zero on a headless host.
    if (all.playerCommand(index)) |pending| {
        const command = pending.*;
        // The command flies once a step, as each client flies its own ship, whatever ticks or
        // frames the host runs: key ramps move per pass. Its presses wait for that pass.
        if (ctx.stepping) pending.consumePresses();
        const state = &all.player_states[index];
        if (world.presentation_only) {
            // A multiplayer client only steers; the host's views bring targets, guns and devices.
            // Match speed steers too: it is part of how the command flies the ship, which the
            // client's own simulation must fly the same way (Rocket League GDC 2018).
            if (!ctx.stepping) return;
            flight.apply(&state.controls, &state.shield_reserves, &slot.object, combat, command.flight, world.clock.frame_duration, .step);
            matchSpeedFor(world, index, command.match_speed, if (index == all.player) world.view() else .cockpit);
            flight.limitArenaThrottle(&slot.object);
            return;
        }
        // A press acts once, in the step's pass, which takes it from the command. An update's
        // pass before the step in the same frame sees it too, and must leave it alone: acted on
        // twice, a key that switches something over switches it straight back.
        const pressed: players.Command = if (ctx.stepping) command else held: {
            var only = command;
            only.consumePresses();
            break :held only;
        };
        switch (pressed.target) {
            .keep => {},
            .clear => {
                if (ai.controlEntry(all, index)) |entry| entry.target = .none;
                state.controls.matching_speed = false;
                if (index == all.player) if (world.display) |display| display.targetChanged(all, false);
            },
            .aim => |aim| if (aim.resolve(all)) |target| {
                _ = aimPlayerFor(world, index, target);
            },
        }
        if (pressed.cockpit.next_guns) guns.nextGroup(&slot.object, slot.groupCount());
        if (pressed.cockpit.sync_guns) slot.object.gun_mode.synchronised = !slot.object.gun_mode.synchronised;
        if (pressed.cockpit.full_guns) _ = guns.fullGuns(&slot.object, slot.guns, slot.gun_groups, slot.groupCount());
        if (pressed.cockpit.power) |preset| power.choose(&slot.object, preset);
        if (ctx.stepping) flight.apply(&state.controls, &state.shield_reserves, &slot.object, combat, command.flight, world.clock.frame_duration, .step);
        const view: camera.View = if (index == all.player) world.view() else .cockpit;
        // The target's speed is matched every pass, as each update runs it; the press
        // toggles once a step, as a key press does at its own cadence (`0x00413410`).
        matchTargetSpeed(&state.controls, all, index, view);
        if (ctx.stepping) toggleMatchSpeed(world, index, &state.controls, command.match_speed, view);
        flight.limitArenaThrottle(&slot.object);
        for ([_]ship_devices.Device{ .ecm, .spectral_shields }) |kind| {
            if (pressed.devices.contains(kind)) ship_devices.toggle(world, index, kind);
        }
        applyWeaponCommand(world, index, pressed.weapons);
        if (pressed.devices.contains(.cloak)) ship_devices.toggle(world, index, .cloak);
        return;
    }
    // Non-player Player Control orders retain their local-input behaviour in single player.
    if (!all.readsLocalPlayerInput() or (index < all.players and index != all.player)) return;
    const devices = ctx.devices orelse return;
    const state = &all.player_states[all.player];
    playerControls(world.player, &state.controls, &state.shield_reserves, devices, &slot.object, combat, slot.orders[0].data.words[0..2], world.view(), world.clock.frame_duration, if (ctx.stepping) .step else .frame);
    matchSpeed(world, devices);
    playerWeapons(world, devices, index);
}

/// One simulation step of a single ship, as `simulationStep` takes it: the step's place
/// committed, the pilot's `command` flown as `playerControlOrder` flies it on a client, and the
/// ship moved. Without a command the ship flies on by the inputs it holds. A client takes the
/// steps again from a state the host sent, to bring its ships to the present by the same code
/// that first flew them.
pub fn stepShip(world: gameobj.World, index: u16, command: ?flight.Command, frame_duration: i32) void {
    const all = world.objects;
    const slot = &all.slots[index];
    slot.object.root.commitNext();
    if (command) |flown| if (slot.combat) |combat| {
        const state = &all.player_states[index];
        flight.apply(&state.controls, &state.shield_reserves, &slot.object, combat, flown, frame_duration, .step);
        flight.limitArenaThrottle(&slot.object);
    };
    motion.moveSlotWith(world, index, false);
}

/// `order_multiplayer_control` (`0x00414F70`): disables a ship once it is sent off.
/// **Improvement:** an active participant can also fly from the host's normalised commands.
pub fn multiplayerControlOrder(ctx: aigeneric.Context, index: u16) void {
    const slot = &ctx.world.objects.slots[index];
    if (slot.object.flags.sent_off) {
        slot.object.flags.disabled = true;
        return;
    }
    if (ctx.world.objects.playerCommand(index) != null) playerControlOrder(ctx, index);
}

/// What `player_controls` (`playerControlOrder`) does with the ship's steering inputs, its
/// throttle and its two burns, from the controls. It runs once a frame with the ship's orders and
/// once again in each simulation step, before the objects move.
///
/// With the joystick (`control_mode` 0), X yaws and Y pitches; the roll keys roll, and holding
/// JOYSTICK ROLL makes X roll instead of yaw. With `TwistEnable` and a twist axis, the twist rolls.
/// The throttle axis (Z, or else the first slider) sets the throttle directly; without one, the
/// throttle keys change it. With the keyboard, the steering keys change the inputs step by step.
/// With the mouse, its movement gathers into `stick`, the order's own data, which yaws and pitches
/// (`mouseAxis`). In every mode, half the yaw is added to the roll so the ship banks into turns,
/// and turning `JoystickInvert` off reverses pitch.
///
/// While POWERBALL WINDOW or SHIELD BALANCING is held, the stick moves the power or shifts the
/// shields instead (`holdStick`), and the throttle is left as it is. The guns and the missiles are
/// `playerWeapons`'.
///
pub fn playerControls(
    player: *const Player,
    state: *flight.State,
    reserves: *gameobj.ShieldReserves,
    devices: *Devices,
    object: *gameobj.GameObject,
    combat: *const create.ShipCombat,
    stick: *[2]i16,
    view: camera.View,
    frame_duration: i32,
    pass: flight.Pass,
) void {
    flight.apply(state, reserves, object, combat, sampleFlight(player, devices, stick, view), frame_duration, pass);
}

/// Resolves local bindings in the order of `player_controls` (`0x00413410`). Only this side
/// reads devices or camera settings; the simulation applies the resulting flight command.
pub fn sampleFlight(player: *const Player, devices: *Devices, stick: *[2]i16, view: camera.View) flight.Command {
    var command: flight.Command = .{};
    if (player.balancing_shields or player.power_held) {
        const held = heldStick(devices);
        command.steering = if (player.balancing_shields) .{ .shields = held[1] } else .{ .power = held };
        command.throttle = .held;
    } else {
        const pitch_sign: f32 = if (devices.settings.joystick_invert) 1 else -1;
        switch (devices.controlMode()) {
            .joystick => {
                const joystick = &devices.joystick;
                const state = joystick.state;
                const x = @as(f32, @floatFromInt(state.x)) * axis_scale;
                const y = @as(f32, @floatFromInt(state.y)) * axis_scale;
                if (devices.twistRolls() and joystick.axes.rz) {
                    command.steering = .{ .axes = .{ x, y * pitch_sign, @as(f32, @floatFromInt(state.rz)) * axis_scale } };
                } else {
                    const roll = devices.active(.joystick_roll, false);
                    command.steering = .{ .axes = .{ if (roll) 0 else x, y * pitch_sign, if (roll) x else rollKeys(devices) } };
                }
                const throttle: ?i32 = if (joystick.axes.z) state.z else if (joystick.axes.slider) state.sliders[0] else null;
                command.throttle = if (throttle) |value| .{ .axis = 1 - @as(f32, @floatFromInt(value)) * axis_scale } else throttleCommand(devices);
            },
            .mouse => {
                // **Fix:** add each read's movement once, even when an order runs again at a
                // physical step. The original adds it again, making steering depend on frame rate.
                const mouse = &devices.mouse;
                if (!mouse.gathered) {
                    for (stick, mouse.state.moved) |*position, moved| {
                        position.* = std.math.clamp(position.* +% @as(i16, @truncate(moved)), -mouse_range, mouse_range);
                    }
                    mouse.gathered = true;
                }
                command.steering = .{ .axes = .{ mouseAxis(stick[0]), -mouseAxis(stick[1]) * pitch_sign, rollKeys(devices) } };
                command.throttle = throttleCommand(devices);
            },
            .keyboard, _ => {
                var yaw: flight.Direction = .neutral;
                var pitch: flight.Direction = .neutral;
                // These views use the arrow keys to orbit the camera rather than steer the ship.
                if (view != .target and view != .external) {
                    if (devices.active(.rotate_clockwise, false)) {
                        yaw = .negative;
                    } else if (devices.active(.rotate_anti_clockwise, false)) yaw = .positive;
                    if (devices.active(.nose_up, false)) {
                        pitch = if (pitch_sign > 0) .positive else .negative;
                    } else if (devices.active(.nose_down, false)) pitch = if (pitch_sign > 0) .negative else .positive;
                }
                command.steering = .{ .keys = .{ .yaw = yaw, .pitch = pitch, .roll = rollKeys(devices) } };
                command.throttle = throttleCommand(devices);
            },
        }
    }
    if (devices.active(.strafe_left, false)) command.strafe = .negative;
    if (devices.active(.strafe_right, false)) command.strafe = .positive;
    command.toggle_afterburner = devices.active(.afterburner_toggle, true);
    command.afterburner = devices.active(.afterburners, false);
    command.reverse = devices.active(.reverse_thrust, false);
    return command;
}

/// The stick passed to `shield_balance` (`0x00412D40`) or `power_move` (`0x00413180`).
fn heldStick(devices: *Devices) [2]f32 {
    switch (devices.controlMode()) {
        .joystick => {
            const state = devices.joystick.state;
            return .{ @as(f32, @floatFromInt(state.x)) * axis_scale, @as(f32, @floatFromInt(state.y)) * axis_scale };
        },
        .mouse => {
            const moved: @Vector(2, f32) = @floatFromInt(@as(@Vector(2, i32), devices.mouse.state.moved));
            return moved * @as(@Vector(2, f32), @splat(mouse_hold_scale / @as(f32, @floatFromInt(mouse_range))));
        },
        .keyboard, _ => {
            var stick: [2]f32 = .{ 0, 0 };
            if (devices.active(.rotate_clockwise, false)) {
                stick[0] = -1;
            } else if (devices.active(.rotate_anti_clockwise, false)) stick[0] = 1;
            if (devices.active(.nose_up, false)) {
                stick[1] = -1;
            } else if (devices.active(.nose_down, false)) stick[1] = 1;
            return stick;
        },
    }
}

/// The roll input from the roll keys: 1 for ROLL SHIP CLOCKWISE, -1 for ROLL SHIP ANTI-CLOCKWISE
/// (clockwise wins if both are held), and 0 for neither.
fn rollKeys(devices: *Devices) f32 {
    if (devices.active(.roll_ship_clockwise, false)) return 1;
    if (devices.active(.roll_ship_anti_clockwise, false)) return -1;
    return 0;
}

// --- The player's devices ------------------------------------------------------------------

const DeviceSubject = struct { all: *const create.Objects, index: u16 };

/// `player_ecm_set` (`0x00415370`): turns the ECM on or off, on a ship that carries one: the
/// object's `ecm` flag and the charge's setting. Not yet ported: what it tells a multiplayer
/// game.
pub fn setEcm(charges: *ship_devices.Charges, object: *gameobj.GameObject, on: bool) void {
    const ecm = charges.getPtr(.ecm);
    if (ecm.setting == .absent) return;
    object.flags.ecm = on;
    ecm.setting = if (on) .on else .off;
}

/// `player_spectral_shields_set` (`0x00415430`): turns the spectral shields of the player's ship,
/// `object`, on or off, where it carries them: the object's `spectral_shields` flag and the
/// charge setting. Turning them on tunes them to the gun most dangerous near the ship among
/// `near`'s objects (`spectralTuning`); turning them off needs none.
///
/// In a network game the original also sends the change to the other machines.
/// OpenReliant's host runs the game for every pilot and sends each one what it sees instead.
pub fn setSpectralShields(charges: *ship_devices.Charges, object: *gameobj.GameObject, on: bool, near: ?DeviceSubject) void {
    const shields = charges.getPtr(.spectral_shields);
    if (shields.setting == .absent) return;
    object.flags.spectral_shields = on;
    shields.setting = if (on) .on else .off;
    if (on) if (near) |subject| {
        object.spectral_gun_type = @backingInt(spectralTuning(subject.all, subject.index));
    };
}

/// The gun the spectral shields are tuned to as they turn on (`player_spectral_shields_set`,
/// `0x00415430`), which the player's object keeps (`spectral_gun_type`): of the guns of every
/// hostile ship within `hud.pick_range` of the player's, as both stand next, but those exploding
/// or disabled, the type whose count times the damage its shot does to a shield is the highest,
/// the first of them where they tie, and the Laser Cannon where there is none. The Huge Guns aren't
/// picked. Nothing in a single-player game reads the tuning: the shots deflect whatever hits, and
/// only a multiplayer game is told it.
///
/// A gun a mod adds counts as the game's gun it is based on.
pub fn spectralTuning(all: *const create.Objects, index: u16) guns.GameGun {
    var weights: std.EnumArray(guns.GameGun, f32) = .initFill(0);
    const from = all.slots[index].object.nextPosition();
    for (all.slots[0..all.count]) |*slot| {
        const object = &slot.object;
        if (object.flags.stand_in or object.flags.exploding or object.flags.disabled) continue;
        if (object.side != .hostile) continue;
        const away = object.nextPosition() - from;
        if (@reduce(.Add, away * away) > hud.pick_range * hud.pick_range) continue;
        for (slot.guns) |*gun| {
            const barrel = gun.barrel() orelse continue;
            weights.getPtr(barrel.type.base()).* += 1;
        }
    }
    var best: guns.GameGun = .laser_cannon;
    for (std.enums.values(guns.GameGun)) |gun| {
        const weight = weights.getPtr(gun);
        weight.* *= guns.GunType.of(gun).stats(&all.gun_stats).damage.shield;
        if (!gun.huge() and weight.* > weights.get(best)) best = gun;
    }
    return best;
}

/// `player_cloak_set` (`0x004153E0`): cloaks the player's ship or uncloaks it, as `on` says, where
/// it carries a cloak (`cloak.set`), which the display's cloak follows. Not yet ported: a
/// multiplayer game, in which it does nothing, and what it tells one.
pub fn setCloak(world: gameobj.World, on: bool) void {
    const all = world.objects;
    if (all.player_states[all.player].charges.get(.cloak).setting == .absent) return;
    cloak.set(world, all.player, on);
}

// --- The player's target --------------------------------------------------------------------

/// `0x00415270`: aims the player's Player Control order at `index` and its `component`, which
/// makes that the player's target, and has the display follow it (`hud.State.targetChanged`).
/// Not yet ported: what it tells a multiplayer game (`0x004BB980`).
pub fn setPlayerTarget(display: *hud.State, all: *create.Objects, index: i16, component: i16, multiplayer: bool) void {
    _ = setPilotTarget(display, all, all.player, index, component, multiplayer);
}

/// Selects the target on the pilot's control order. Only the pilot shown in the cockpit updates its display.
pub fn setPilotTarget(display: ?*hud.State, all: *create.Objects, pilot: u16, index: i16, component: i16, multiplayer: bool) bool {
    const entry = ai.controlEntry(all, pilot) orelse return false;
    entry.target = entry.target.retarget(all, index, component);
    if (pilot == all.player) if (display) |cockpit| cockpit.targetChanged(all, multiplayer);
    return true;
}

/// What `cmd_SetPlayerTarget` (`0x00458C80`) does once it knows its target: if the player can aim
/// at `target` (`ai.targetValid`), it becomes the player's target. The player's Player Control order
/// is aimed at it, the display follows (`hud.State.targetChanged`), and the player stops matching
/// speeds (`flight.State.matching_speed`). Returns whether it worked.
pub fn aimPlayer(world: gameobj.World, target: aigeneric.Target) bool {
    return aimPlayerFor(world, world.objects.player, target);
}

/// Checks the target and component in the simulation before changing this pilot's aim.
pub fn aimPlayerFor(world: gameobj.World, player: u16, target: aigeneric.Target) bool {
    const all = world.objects;
    const state = all.playerState(player) orelse return false;
    if (!ai.targetValid(all, target, .{})) return false;
    if (!setPilotTarget(world.display, all, player, target.index, target.component, false)) return false;
    state.controls.matching_speed = false;
    return true;
}

// --- The flyback markers -----------------------------------------------------------------------

/// The flyback markers a mission's script sets (`SetFlybackMarker`): objects the display points the
/// player's ship back to once it strays farther from one than its reach (`nextNavPoint`). The game
/// keeps them in `nav_points` (`0x0051CF3C`), `nav_point_reaches` (`0x0051CF08`) and
/// `nav_point_count` (`0x0051CF38`), ten at most; the loading before a mission's start drops them
/// (`hud_init`, `0x00483F31`).
pub const Flyback = struct {
    markers: [capacity]Marker = @splat(.{}),
    count: u8 = 0,

    pub const capacity = 10;

    /// An object's slot, none once the object has gone, and how far from it the player's ship may
    /// stray before the display points back to it.
    pub const Marker = struct {
        slot: ?u16 = null,
        reach: f32 = 0,
    };

    /// Marks the object in `slot`, `reach` about it (`cmd_SetFlybackMarker_ship`, `0x00459960`).
    ///
    /// **Fix:** past the tenth the game stops with the assertion "Run out of flyback markers";
    /// OpenReliant marks no more.
    pub fn mark(flyback: *Flyback, slot: u16, reach: f32) void {
        if (flyback.count >= capacity) {
            log.warn("the flyback marker on object {d} is left out: there are {d} already", .{ slot, capacity });
            return;
        }
        flyback.markers[flyback.count] = .{ .slot = slot, .reach = reach };
        flyback.count += 1;
    }
};

/// `nav_point_next` (`0x004152A0`), once a frame before the mission's work (`mission_frame`): the
/// player's ship points to the first flyback marker it stands farther from than the marker's reach
/// (`GameObject.nav_point`), which the display draws its pointer to, or to none. A marker whose
/// object has become a stand-in is dropped for good.
pub fn nextNavPoint(world: gameobj.World) void {
    const all = world.objects;
    const flyback = &world.player.flyback;
    const ship = &all.slots[all.player];
    ship.object.nav_point = for (flyback.markers[0..flyback.count]) |*marker| {
        const index = marker.slot orelse continue;
        const marked = &all.slots[index];
        if (marked.object.type.base() == .stand_in) {
            marker.slot = null;
            continue;
        }
        if (math.distance(marked.drawn.position, ship.drawn.position) > marker.reach) break .of(index);
    } else .none;
}

test "spectral tuning counts nearby hostile weapons" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const all = mission.objects;
    _ = try mission.add(.of(.predator), @splat(0));
    // With no hostile guns near, the Laser Cannon.
    try std.testing.expectEqual(.laser_cannon, spectralTuning(all, all.player));
    // Two Pulse Cannons near, against one Proton Cannon of three times the damage to a shield.
    all.gun_stats.types[guns.GunType.of(.pulse_cannon).number()].damage.shield = 10;
    all.gun_stats.types[guns.GunType.of(.proton_cannon).number()].damage.shield = 30;
    all.gun_stats.types[guns.GunType.of(.coalition_huge_gun).number()].damage.shield = 1000;
    const enemy = try mission.add(.of(.sabre), .{ 0, 0, 1000 });
    const slot = mission.slot(enemy);
    slot.object.side = .hostile;
    const barrel = guns.testing.barrel;
    var fitted = [_]guns.Fitted{ barrel(.of(.pulse_cannon)), barrel(.of(.pulse_cannon)), barrel(.of(.proton_cannon)), barrel(.of(.coalition_huge_gun)) };
    const kept = slot.guns;
    slot.guns = &fitted;
    defer slot.guns = kept;
    try std.testing.expectEqual(.proton_cannon, spectralTuning(all, all.player));
    // Three Pulse Cannons outweigh it; the Huge Gun never counts.
    fitted[2] = barrel(.of(.pulse_cannon));
    try std.testing.expectEqual(.pulse_cannon, spectralTuning(all, all.player));
    // A friendly ship's guns, or a hostile ship's out of range, don't count.
    slot.object.side = .friendly;
    try std.testing.expectEqual(.laser_cannon, spectralTuning(all, all.player));
    slot.object.side = .hostile;
    objects.setPosition(&slot.object, &slot.drawn, .{ 0, 0, 2 * hud.pick_range });
    try std.testing.expectEqual(.laser_cannon, spectralTuning(all, all.player));
}

test nextNavPoint {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const player = try mission.add(.of(.predator), @splat(0));
    const near = try mission.add(.of(.predator), .{ 0, 0, 1000 });
    const far = try mission.add(.of(.predator), .{ 0, 0, 50000 });
    // With no markers, the ship points nowhere.
    nextNavPoint(mission.world());
    try std.testing.expectEqual(.none, mission.slot(player).object.nav_point);
    // Within the first marker's reach, it points to the next it has strayed from.
    mission.player.flyback.mark(near, 5000);
    mission.player.flyback.mark(far, 20000);
    nextNavPoint(mission.world());
    try std.testing.expectEqual(gameobj.Slot.of(far), mission.slot(player).object.nav_point);
    // Once the first is out of reach, it points there first.
    mission.player.flyback.markers[0].reach = 500;
    nextNavPoint(mission.world());
    try std.testing.expectEqual(gameobj.Slot.of(near), mission.slot(player).object.nav_point);
    // A marker whose object has gone is dropped.
    mission.slot(near).object.type = .of(.stand_in);
    nextNavPoint(mission.world());
    try std.testing.expectEqual(null, mission.player.flyback.markers[0].slot);
    try std.testing.expectEqual(gameobj.Slot.of(far), mission.slot(player).object.nav_point);
    // Past the tenth, no more are marked.
    for (0..Flyback.capacity) |_| mission.player.flyback.mark(far, 1);
    try std.testing.expectEqual(Flyback.capacity, mission.player.flyback.count);
}

/// FIRE LASERS, LAUNCH MISSILE, CLOAK SHIP, JUMP DRIVE, EJECT and COUNTERMEASURES, which
/// `player_controls` reads after the steering and the throttle (`0x00413BB5`, `0x00413BE7`,
/// `0x00413CB2`, `0x00413D67`, `0x00413D88`, `0x00413E80`). FIRE LASERS, held, while the ship
/// isn't jumping, opens the gunnery display and holds the guns' trigger for the frame
/// (`guns.fire`), which charges a Phoenix's Nova Cannon. Outside an arena, a cloaked ship
/// uncloaks first. Releasing the trigger fires a charged Nova Cannon if the Phoenix is not
/// jumping (`guns.nova.release`). The others each act once a press: the one
/// launches the armed missile (`launchMissile`); CLOAK SHIP, outside view 13, on a ship that can
/// cloak, uncloaks it where it is cloaked and cloaks it where it isn't, with the display's sound and
/// Betty's word unless the cloak is still coming on or going; JUMP DRIVE, while the mission goes on,
/// takes the jump the mission has ready (`playerJump`); EJECT ejects the pilot (`eject`); the last,
/// outside a mission's ending, drops a countermeasure, Betty warning as they run out: at 6, 4 and 2
/// left, and with none.
/// It runs last in `player_controls` (`playerControlOrder`).
///
/// In the mouse's mode the left button fires as FIRE LASERS does, and the right launches as LAUNCH
/// MISSILE does, once a press (`Player.mouse_launched`).
///
/// Multiplayer chat input is tracked in [#211](https://github.com/OpenReliant/openreliant/issues/211).
pub fn playerWeapons(world: gameobj.World, devices: *Devices, index: u16) void {
    const mouse = if (devices.controlMode() == .mouse) devices.mouse.state.buttons else Mouse.Buttons{};
    fireGuns(world, index, primaryHeld(devices), .local_devices);
    if (devices.active(.launch_missile, true)) launchMissile(world, index);
    if (mouseMissilePressed(world.player, mouse.right)) launchMissile(world, index);
    if (devices.active(.cloak_ship, true) and world.view() != .director) {
        toggleLocalCloak(world, index);
    }
    if (devices.active(.jump_drive, true) and world.player.ending == .playing) playerJump(world);
    if (devices.active(.eject, true)) eject(world, index);
    if (devices.active(.countermeasures, true) and world.player.ending == .playing) {
        spendCountermeasure(world, index, true);
    }
}

/// FIRE LASERS also reads the left button in mouse flight mode.
pub fn primaryHeld(devices: *Devices) bool {
    return devices.active(.fire_lasers, false) or
        (devices.controlMode() == .mouse and devices.mouse.state.buttons.left);
}

fn mouseMissilePressed(player: *Player, right: bool) bool {
    const pressed = right and !player.mouse_launched;
    player.mouse_launched = right;
    return pressed;
}

/// Sample one-time weapon inputs for a pilot whose ship is run by a host.
pub fn sampleOrdnance(player: *Player, devices: *Devices) players.WeaponCommand {
    const bound = devices.active(.launch_missile, true);
    const mouse = mouseMissilePressed(player, devices.controlMode() == .mouse and devices.mouse.state.buttons.right);
    return .{
        .launch_missile = bound or mouse,
        .rotate_missiles = hud.sampleMissileTurn(devices),
        .countermeasures = devices.active(.countermeasures, true),
    };
}

const WeaponSource = enum {
    local_devices,
    submitted,

    fn presents(source: WeaponSource, all: *const create.Objects, index: u16) bool {
        return source == .local_devices or index == all.player;
    }

    fn setCloakFor(source: WeaponSource, world: gameobj.World, index: u16, on: bool) void {
        switch (source) {
            .local_devices => setCloak(world, on),
            .submitted => cloak.set(world, index, on),
        }
    }
};

fn applyWeaponCommand(world: gameobj.World, index: u16, command: players.WeaponCommand) void {
    const all = world.objects;
    const object = &all.slots[index].object;
    if (object.flags.stand_in or object.flags.disabled or object.flags.outOfFrame()) return;
    const weapons = all.commandedWeapons(index) orelse return;
    if (command.rotate_missiles) |way| _ = weapons.ring.turn(way);
    fireGuns(world, index, command.fire_guns, .submitted);
    if (command.launch_missile) launchSelected(world, index, weapons, .submitted);
    if (command.countermeasures) spendCountermeasure(world, index, index == all.player);
}

fn fireGuns(world: gameobj.World, index: u16, held: bool, source: WeaponSource) void {
    const all = world.objects;
    const slot = &all.slots[index];
    const object = &slot.object;
    if (object.flags.jumping) return;
    const presents = source.presents(all, index);
    if (held) {
        if (presents) if (world.display) |display| {
            _ = display.windows.open(.gunnery, false);
        };
        // Arena pilots can fire while the cloak power-up is active (0x00413BBF).
        if (object.flags.cloaked and world.damage_rules != .arena) {
            source.setCloakFor(world, index, false);
        } else {
            var trigger = slot.trigger(world.clock.frame_start);
            if (presents) trigger.shake = world.shake;
            guns.fire(object, trigger, guns.held_ticks);
        }
    } else if (object.nova_charge > 0 and object.type.base().carriesNova()) {
        guns.nova.releaseWithFeedback(world, index, presents);
    }
}

/// The client's held trigger for its own ship, fired through the same gun path single player
/// fires with: the bolt, its flash and its sound leave the muzzle at once, while the host alone
/// decides what the shot does and what firing costs (Overwatch GDC 2017). The cloak rule stays
/// out: that outcome is the host's word. Letting go spends the Nova Cannon's charge, as the host's
/// release does (`guns.nova.release`), so the display's charge arc fills again from nothing. The
/// host's beam shows through its own effect.
pub fn predictOwnGuns(world: gameobj.World, index: u16, held: bool) void {
    const all = world.objects;
    const slot = &all.slots[index];
    const object = &slot.object;
    if (object.flags.stand_in or object.flags.disabled or object.flags.outOfFrame() or object.flags.jumping) return;
    if (!held) {
        object.nova_charge = 0;
        return;
    }
    if (index == all.player) if (world.display) |display| {
        _ = display.windows.open(.gunnery, false);
    };
    var trigger = slot.trigger(world.clock.frame_start);
    if (index == all.player) trigger.shake = world.shake;
    guns.fire(object, trigger, guns.held_ticks);
}

fn toggleLocalCloak(world: gameobj.World, index: u16) void {
    const all = world.objects;
    const slot = &all.slots[index];
    if (!cloak.canCloak(slot)) return;
    const settled = if (slot.cloak) |cloaking| !cloaking.changing else true;
    const on = !slot.object.flags.cloaked;
    setCloak(world, on);
    if (settled) {
        hud.beep(world, if (on) .on else .off);
        betty.sayIn(world, cloak_said.of(on));
    }
}

fn spendCountermeasure(world: gameobj.World, index: u16, presents: bool) void {
    if (presents) switch (world.objects.slots[index].object.countermeasures) {
        0 => betty.sayIn(world, .countermeasures_gone),
        2, 4, 6 => betty.sayIn(world, .countermeasures_low),
        else => {},
    };
    if (world.countermeasures) |dropped| dropped.spend(world, index);
}

/// EJECT (`0x00413D88`), while the mission goes on, or the pilot's ship is breaking up and the
/// pilot can still get out (`main.Ending.ejecting`), on any ship but the Kamov that may eject and
/// whose current order is Player Control or Eject Player: the eject view circles the ship
/// (`camera.switchCutaway`), the ship uncloaks where it is cloaked, and Eject sends the pilot's
/// pod out of it (`aieject.init`).
///
/// The arena flag blocks EJECT (0x00413DB1). In co-op it ejects the pilot and
/// reports the pod to the crew (0x00413E49). The host makes that change once.
pub fn eject(world: gameobj.World, index: u16) void {
    if (world.damage_rules == .arena) return;
    const all = world.objects;
    const slot = &all.slots[index];
    const object = &slot.object;
    const hosted = world.damage_rules == .cooperative;
    if (hosted and all.playerBinding(index) == null) return;
    const ending = if (hosted) all.player_states[index].membership.joined.ending else world.player.ending;
    switch (ending) {
        .playing, .ejecting => {},
        else => return,
    }
    if (object.type.base() == .kamov or object.flags.eject_disabled or object.flags.exploding or object.flags.disabled) return;
    const flying = slot.current() orelse return;
    switch (flying.order) {
        .player_control, .eject_player => {},
        .multiplayer_control => if (!hosted) return,
        else => return,
    }
    object.flags.ejected = false;
    if (!hosted) {
        const seen: camera.Subject = .of(slot);
        _ = camera.switchCutaway(world, .eject, index, seen, seen);
    }
    if (object.flags.cloaked) cloak.uncloak(world, index);
    _ = aigeneric.give(.of(world), index, .eject, .none);
}

/// The display's sound for a launch refused (`bank_stdsmp`).
const refused_sample = 1;

/// How long Betty says no more that the armed missile has run out, as a launch is refused, in
/// ticks.
const gone_pause = 500;

/// `player_launch_missile` (`0x00412820`): the armed missile of the missile display
/// (`hud.missile_display`), from the first of the ship's racks of its type that has any, at the
/// ship's target while the lock holds, else at nothing. Nothing is launched while the ship's
/// missiles are disabled or it jumps; nor, for a type that needs a lock, without one, which the
/// display refuses, Betty saying so too where none is left, but no more than once in 500 ticks.
/// A cloaked ship uncloaks instead (`setCloak`). A launch opens the missile display and holds it
/// open, Betty says so where the armed type has run out, and the display counts one off. The
/// player's Kamov, in mission 25, launches a torpedo from its tubes instead (`launchCarried`).
///
/// In a multiplayer game the original also takes the missile from a power-up, and tells the other
/// machines of a Kamov's launch. OpenReliant's
/// arena gives the power-up's missile (`deathmatch/powerups.zig`), and its host sends each pilot
/// what it sees in place of the message. In a multiplayer mission a cloaked ship launches with
/// its cloak still on: the original makes the cloak's test only outside one (`0x00412A16`).
pub fn launchMissile(world: gameobj.World, index: u16) void {
    const all = world.objects;
    const weapons = &all.player_states[all.player].weapons;
    launchSelected(world, index, weapons, .local_devices);
}

fn launchSelected(world: gameobj.World, index: u16, weapons: *players.Weapons, source: WeaponSource) void {
    const all = world.objects;
    const slot = &all.slots[index];
    const ship = &slot.object;
    if (ship.flags.missiles_disabled or ship.flags.jumping) return;
    if (all.arena_powerups) |*round| {
        if (!round.launch(world, index)) return;
    }
    defer if (all.arena_powerups) |*round| round.release(all, index);
    if (ship.type.base() == .kamov) return launchCarried(world, index, source);
    const display = if (source.presents(all, index)) world.display else null;
    if (source == .local_devices and display == null) return;
    const ring = &weapons.ring;
    const armed = ring.armedEntry();
    const current = slot.current();
    const locked = weapons.lock.locked() and switch (source) {
        .local_devices => true,
        .submitted => if (current) |entry| weapons.lock.holds(world, index, ring, entry.target) != null else false,
    };
    if (armed.type.base().needsLock() and !locked) {
        if (display) |shown| {
            if (world.sounds) |asked| asked.add(.{ .sample = .{ .bank = .stdsmp, .index = refused_sample } });
            if (armed.count == 0 and world.clock.game_ticks > shown.missile_empty_warned_until) {
                betty.sayIn(world, .missiles_gone);
                shown.missile_empty_warned_until = world.clock.game_ticks + gone_pause;
            }
        }
        return;
    }
    if (ship.flags.cloaked and all.arena_powerups == null) return source.setCloakFor(world, index, false);
    if (display) |shown| {
        if (shown.windows.open(.missiles, false)) shown.windows.status.getPtr(.missiles).held = true;
        if (armed.count == 0) betty.sayIn(world, .missiles_gone);
    }
    for (ship.fittedRacks(), 0..) |rack, at| {
        if (rack.type != armed.type or rack.count < 1) continue;
        const target: aigeneric.Target = if (locked) aimed: {
            const entry = current orelse break :aimed .none;
            break :aimed entry.target.resolve(all);
        } else .none;
        missiles.launch(world, index, at, target);
        switch (source) {
            .local_devices => {
                armed.count -= 1;
                ring.left -= 1;
            },
            .submitted => ring.refreshCounts(ship),
        }
        return;
    }
}

/// `player_launch_missile`'s part for the Kamov (`0x00412867` on): the first ship, in slot order,
/// that waits to launch from the ship in slot `index` (`waitingLaunch`) is let go. A cloaked ship
/// uncloaks first (`setCloak`) and goes on. Each part of its root plays `objects.deploy_track` on from
/// where it stands, in the track's own mode, at `deploy_speed`, and the waiting ship's launch
/// starts (`launch.start`). Where none waits, nothing happens.
fn launchCarried(world: gameobj.World, index: u16, source: WeaponSource) void {
    const all = world.objects;
    const waiting = waitingLaunch(all, index) orelse return;
    if (all.slots[index].object.flags.cloaked) source.setCloakFor(world, index, false);
    if (all.slots[index].model) |*model| model.playNamedTree(objects.deploy_track, objects.Model.keep_time, null, deploy_speed);
    launch.start(all, waiting);
}

/// The speed the Kamov's parts play `objects.deploy_track` at as a torpedo leaves (`0x00412917`).
const deploy_speed: f32 = 4;

/// The first ship, in slot order, whose current order is a Launch from the ship in slot `carrier`
/// that hasn't started (`launch.Data.go`), and that isn't a stand-in, exploding or disabled
/// (`0x0041288D`, the mask `0x460`).
fn waitingLaunch(all: *const create.Objects, carrier: u16) ?u16 {
    for (all.slots[0..all.count], 0..) |*slot, at| {
        const flags = slot.object.flags;
        if (flags.stand_in or flags.exploding or flags.disabled) continue;
        const entry = slot.current() orelse continue;
        if (entry.order != .launch or entry.target.resolve(all).index != carrier or entry.data.launch.go) continue;
        return @intCast(at);
    }
    return null;
}

/// `player_jump` (`0x00412B20`): JUMP DRIVE, while the mission goes on, where the mission has a
/// jump or a warp ready (`hud.Readiness`): the script's clock notes when
/// (`vm.Machine.last_jumped`), and each one ready is taken, its PlayerReadyToJump or
/// PlayerReadyToWarp posted on the player's ship (`events.readyToJump`).
///
/// **Unverified:** it first closes the target display's large form, or else its small one, where
/// two words say it is open (`0x0057BEA8`, `0x0057BE44`); nothing writes them, so it never does.
///
pub fn playerJump(world: gameobj.World) void {
    if (world.damage_rules == .cooperative or world.player.ending != .playing) return;
    _ = takeReadyJump(world);
}

/// The first eligible pilot in slot order leads a co-op mission (`mission_frame`, `0x004924E5`).
pub fn missionLead(all: *const create.Objects) ?players.ControlRef {
    for (0..all.playerSlotCount()) |index| {
        const binding = all.playerBinding(@intCast(index)) orelse continue;
        if (!all.slots[index].object.flags.outOfAction()) return binding;
    }
    return null;
}

/// Apply the lead's request to the host's mission script. A request names the current ship and
/// admission so an old pilot cannot act after their slot has been reused.
pub fn crewJump(world: gameobj.World, source: players.ControlRef) bool {
    if (world.damage_rules != .cooperative) return false;
    const lead = missionLead(world.objects) orelse return false;
    if (!std.meta.eql(lead, source)) return false;
    return takeReadyJump(world);
}

fn takeReadyJump(world: gameobj.World) bool {
    const waiting = world.events orelse return false;
    const script = waiting.script;
    if (world.damage_rules == .cooperative and script.variables.mission_over != 0) return false;
    const ready = &script.variables.ready;
    if (ready.jump == .no and ready.warp == .no) return false;
    script.last_jumped = script.clock;
    if (ready.jump != .no) {
        ready.jump = .no;
        events.readyToJump(world, false);
    }
    if (ready.warp != .no) {
        ready.warp = .no;
        events.readyToJump(world, true);
    }
    return true;
}

/// What `player_controls` (`0x00413410`) does about the target's speed, which reads the objects:
/// while `matching_speed` is set, it matches it (`matchTargetSpeed`); then MATCH SPEED, once for
/// each press, flips it, putting back `throttle_before_match` as it turns off and matching at once
/// as it turns on. The display sounds `off` as it turns off, and `on` as it turns on, or `refused`
/// with no target the player can aim at. It runs after `playerControls` (`playerControlOrder`).
pub fn matchSpeed(world: gameobj.World, devices: *Devices) void {
    // Match before testing the press, as in the original. The device-independent path below
    // makes the same first match before applying a command's press.
    const all = world.objects;
    const state = &all.player_states[all.player].controls;
    matchTargetSpeed(state, all, all.player, world.view());
    toggleMatchSpeed(world, all.player, state, devices.active(.match_speed, true), world.view());
}

fn matchSpeedFor(world: gameobj.World, index: u16, pressed: bool, view: camera.View) void {
    const state = &world.objects.player_states[index].controls;
    matchTargetSpeed(state, world.objects, index, view);
    toggleMatchSpeed(world, index, state, pressed, view);
}

fn toggleMatchSpeed(world: gameobj.World, index: u16, state: *flight.State, pressed: bool, view: camera.View) void {
    if (!pressed) return;
    const all = world.objects;
    const sound = switchMatchSpeed(all, index, state, view);
    if (index == all.player) hud.beep(world, sound);
}

/// What a MATCH SPEED press does to the ship, and the beep it asks for. A multiplayer client
/// calls it without the beep as it flies its own steps again over the host's state
/// (`FlightFrame.reconcile`).
pub fn switchMatchSpeed(all: *create.Objects, index: u16, state: *flight.State, view: camera.View) hud.Beep {
    state.matching_speed = !state.matching_speed;
    if (state.matching_speed) {
        const aimed = if (ai.controlEntry(all, index)) |entry| ai.targetValid(all, entry.target.resolve(all), .{}) else false;
        matchTargetSpeed(state, all, index, view);
        return if (aimed) .on else .refused;
    }
    all.slots[index].object.throttle = state.throttle_before_match;
    return .off;
}

/// `match_target_speed` (`0x00412C10`): while `matching_speed` is set, the player's throttle is
/// the target's speed over the ship's cruise speed, to full, while the target is within
/// `hud.pick_range` and not exploding; a cloaked one leaves it as it is. Past that it puts back
/// `throttle_before_match` and stops matching, as it does with no target at all, though then
/// without putting anything back. It keeps the throttle it finds each time, so what it puts back
/// is the throttle of its last match.
pub fn matchTargetSpeed(player: *flight.State, all: *create.Objects, owner: u16, view: camera.View) void {
    if (!player.matching_speed) return;
    const entry = ai.controlEntry(all, owner) orelse return;
    const ship = &all.slots[owner];
    if (entry.target.slotIn(all)) |index| {
        const target = &all.slots[index];
        if (target.object.flags.cloaked) return;
        const within = math.distance(ship.drawn.position, target.drawn.position) <= hud.pick_range;
        if (within and !target.object.flags.exploding) {
            if (ai.slotCruise(ship, view)) |cruise| {
                player.throttle_before_match = ship.object.throttle;
                ship.object.throttle = @min(target.object.speed / cruise, 1);
            }
            return;
        }
        ship.object.throttle = player.throttle_before_match;
    }
    player.matching_speed = false;
}

/// Which way the targeting keys step through the objects or a target's components.
pub const Step = enum {
    next,
    previous,

    /// The index a step from `at` among `count`, going round: from none, -1, the next is the
    /// first and the previous the last.
    pub fn from(step: Step, at: i16, count: i16) i16 {
        return switch (step) {
            .next => if (at + 1 >= count) 0 else at + 1,
            .previous => if (at < 1) count - 1 else at - 1,
        };
    }
};

/// Which objects `seekTarget` stops at: hostile ones or friendly ones within `hud.pick_reach` of
/// the player's ship, as the next and previous target keys ask; hostile Russian torpedoes, Kamovs
/// and Scimitars within it, as TARGET TORPEDO does (`hud.targetKeys`); or any the player can aim
/// at, which no key asks for.
pub const Among = enum { any, hostile, friendly, torpedo };

/// `player_target_cycle` (`0x004150D0`): steps the player's target through the objects to the next
/// one `among` takes (`seekTarget`), losing its component, or leaves the player without a target
/// where none is to be found. The display follows either way, where there is one. Returns whether
/// one was found. Not yet ported: what it tells a multiplayer game.
pub fn cycleTarget(display: ?*hud.State, all: *create.Objects, step: Step, among: Among, multiplayer: bool) bool {
    return cycleTargetFor(display, all, all.player, step, among, multiplayer);
}

/// The same target search for a particular participant, without changing another player's HUD.
pub fn cycleTargetFor(display: ?*hud.State, all: *create.Objects, owner: u16, step: Step, among: Among, multiplayer: bool) bool {
    const entry = ai.controlEntry(all, owner) orelse return true;
    var target = entry.target.resolve(all);
    const found = seekTargetFor(all, owner, &target, step, among);
    if (!found) target.index = -1;
    entry.target = .selected(all, target);
    if (owner == all.player) if (display) |shown| shown.targetChanged(all, multiplayer);
    return found;
}

/// `0x004150D0`'s search, which TARGET TORPEDO repeats: steps `target` an object at a time, round
/// from the last to the first, with no component, until it names one `among` takes that the
/// player can aim at: not the player's own ship, one ejected from included and, for a friendly
/// one, one cloaked. Having tried every object, it stands where it started.
pub fn seekTarget(all: *const create.Objects, target: *aigeneric.Target, step: Step, among: Among) bool {
    return seekTargetFor(all, all.player, target, step, among);
}

/// Searches from this participant's ship and excludes its own slot.
pub fn seekTargetFor(all: *const create.Objects, owner: u16, target: *aigeneric.Target, step: Step, among: Among) bool {
    const count: i16 = @intCast(all.count);
    const from = all.slots[owner].drawn.position;
    for (0..all.count) |_| {
        target.index = step.from(target.index, count);
        target.component = aigeneric.Target.whole;
        const slot = &all.slots[@intCast(target.index)];
        const object = &slot.object;
        if (!ai.targetValid(all, target.*, .{ .ejected = true, .cloaked = object.side == .friendly })) continue;
        if (target.index == owner) continue;
        const within = math.distance(from, slot.drawn.position) <= hud.pick_reach;
        const taken = switch (among) {
            .any => true,
            .hostile => object.side == .hostile and within,
            .friendly => object.side == .friendly and within,
            .torpedo => object.side == .hostile and within and switch (object.type.base()) {
                .russian_torpedo, .kamov, .scimitar => true,
                else => false,
            },
        };
        if (taken) return true;
    }
    return false;
}

/// `player_subtarget_cycle` (`0x00414F90`): steps the player's target's component round its
/// components to the next the player can aim at, targetable and neither hidden nor spent, or to
/// none when it finds none. It first gives both forms of the target display their full time
/// again, where there is a display, and does nothing more for a target that lists no components,
/// or a friendly one; otherwise it opens the target's form of the display, if that is shut. The
/// display follows the new component on its next frame. Not yet ported: what it tells a
/// multiplayer game.
pub fn cycleSubtarget(display: ?*hud.State, all: *create.Objects, step: Step, multiplayer: bool) void {
    cycleSubtargetFor(display, all, all.player, step, multiplayer);
}

/// Steps one participant's subtarget, with display effects only for the local participant.
pub fn cycleSubtargetFor(display: ?*hud.State, all: *create.Objects, owner: u16, step: Step, multiplayer: bool) void {
    const local_display = if (owner == all.player) display else null;
    const entry = ai.controlEntry(all, owner) orelse return;
    if (local_display) |shown| for ([_]hud.windows.Window{ .big_target, .target }) |window| shown.windows.renew(window);
    const slot = &all.slots[entry.target.slotIn(all) orelse return];
    if (!slot.object.flags.components or slot.object.side == .friendly) return;
    const window = hud.targetWindow(slot);
    if (local_display) |shown| if (shown.windows.status.get(window).phase == .shut) {
        _ = shown.windows.open(window, multiplayer);
    };

    const count = slot.object.component_count;
    if (count <= 0) return;
    var target = entry.target.resolve(all);
    defer entry.target = entry.target.retarget(all, target.index, target.component);
    const component = &target.component;
    for (0..@intCast(count)) |_| {
        component.* = step.from(component.*, count);
        const part = slot.components[@intCast(component.*)] orelse continue;
        if (part.targetable and part.standing()) return;
    }
    component.* = -1;
}

test aimPlayer {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const player = try mission.add(.of(.predator), @splat(0));
    try std.testing.expect(try aigeneric.push(mission.orders(), player, .player_control, .none));
    const sabre = try mission.add(.of(.sabre), .{ 0, 0, 5000 });
    const world = mission.world();
    const target = &mission.slot(player).orders[0].target;
    // A ship that can't be targeted isn't taken.
    mission.slot(sabre).object.flags.targetable = false;
    try std.testing.expect(!aimPlayer(world, .at(sabre, null)));
    try std.testing.expectEqual(null, target.slotIn(mission.objects));
    // One that can is, and the player stops matching speeds.
    mission.slot(sabre).object.flags.targetable = true;
    mission.objects.player_states[mission.objects.player].controls.matching_speed = true;
    try std.testing.expect(aimPlayer(world, .at(sabre, null)));
    try std.testing.expectEqual(sabre, target.slotIn(mission.objects).?);
    try std.testing.expect(!mission.objects.player_states[mission.objects.player].controls.matching_speed);
    // A component the ship doesn't have isn't taken either.
    try std.testing.expect(!aimPlayer(world, .at(sabre, 2)));
}

test matchSpeed {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const all = mission.objects;
    const player = try mission.add(.of(.predator), @splat(0));
    try std.testing.expect(try aigeneric.push(mission.orders(), player, .player_control, .none));
    const ship = mission.slot(player);
    const sabre = try mission.add(.of(.sabre), .{ 0, 0, 5000 });
    mission.slot(sabre).object.flags.targetable = true;
    const cruise = ai.cruiseSpeed(&ship.object, ship.flight.?, .cockpit);
    mission.slot(sabre).object.speed = cruise / 4;
    var devices: Devices = .{};
    var display: hud.State = .{};
    const key = controls.binding(.match_speed).key;
    ship.object.throttle = 0.9;

    // With no target, matching stops as soon as the key starts it, and the throttle stands.
    devices.keyboard.down[key] = true;
    matchSpeed(mission.world(), &devices);
    try std.testing.expect(!mission.objects.player_states[mission.objects.player].controls.matching_speed);
    try std.testing.expectEqual(0.9, ship.object.throttle);
    devices.keyboard.down[key] = false;
    devices.keyboard.read();

    // With one, the throttle follows its speed at once.
    setPlayerTarget(&display, all, @intCast(sabre), -1, false);
    devices.keyboard.down[key] = true;
    matchSpeed(mission.world(), &devices);
    try std.testing.expect(mission.objects.player_states[mission.objects.player].controls.matching_speed);
    try std.testing.expectApproxEqAbs(0.25, ship.object.throttle, 1e-6);
    devices.keyboard.down[key] = false;
    devices.keyboard.read();
    // Each run keeps the throttle it finds, by now the matched one.
    matchSpeed(mission.world(), &devices);
    try std.testing.expectApproxEqAbs(0.25, mission.objects.player_states[mission.objects.player].controls.throttle_before_match, 1e-6);

    // Out of range, it puts that back and stops.
    ship.object.throttle = 0.6;
    objects.setPosition(&mission.slot(sabre).object, &mission.slot(sabre).drawn, .{ 0, 0, 400000 });
    matchSpeed(mission.world(), &devices);
    try std.testing.expect(!mission.objects.player_states[mission.objects.player].controls.matching_speed);
    try std.testing.expectApproxEqAbs(0.25, ship.object.throttle, 1e-6);
}

test cycleTarget {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const all = mission.objects;
    const player = try mission.add(.of(.predator), @splat(0));
    var display: hud.State = .{};
    // Without Player Control, there is no target to step.
    try std.testing.expect(cycleTarget(&display, all, .next, .hostile, false));
    try std.testing.expect(try aigeneric.push(mission.orders(), player, .player_control, .none));
    const friend = try mission.add(.of(.predator), .{ 0, 0, 1000 });
    const enemy = try mission.add(.of(.sabre), .{ 0, 0, 2000 });
    const cloaked = try mission.add(.of(.sabre), .{ 0, 0, 3000 });
    for ([_]u16{ friend, enemy, cloaked }) |index| mission.slot(index).object.flags.targetable = true;
    mission.slot(cloaked).object.flags.cloaked = true;
    const target = &mission.slot(player).orders[0].target;

    // Hostile, the cloaked one passed over, round and round.
    try std.testing.expect(cycleTarget(&display, all, .next, .hostile, false));
    try std.testing.expectEqual(@as(i32, enemy), target.resolve(all).index);
    try std.testing.expect(cycleTarget(&display, all, .previous, .hostile, false));
    try std.testing.expectEqual(@as(i32, enemy), target.resolve(all).index);
    try std.testing.expectEqual(enemy, display.target.?.slot);
    // A friend is taken cloaked too; never the player's own ship.
    mission.slot(friend).object.flags.cloaked = true;
    try std.testing.expect(cycleTarget(&display, all, .next, .friendly, false));
    try std.testing.expectEqual(@as(i32, friend), target.resolve(all).index);
    var probe = target.resolve(all);
    try std.testing.expect(!seekTarget(all, &probe, .next, .torpedo));
    try std.testing.expectEqual(@as(i32, friend), probe.index);
    // None to be found leaves no target.
    mission.slot(enemy).object.flags.exploding = true;
    try std.testing.expect(!cycleTarget(&display, all, .next, .hostile, false));
    try std.testing.expectEqual(-1, target.resolve(all).index);
    try std.testing.expectEqual(null, display.target);
}

test cycleSubtarget {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const all = mission.objects;
    const player = try mission.add(.of(.predator), @splat(0));
    try std.testing.expect(try aigeneric.push(mission.orders(), player, .player_control, .none));
    const reliant = try mission.add(.of(.reliant), .{ 0, 0, 5000 });
    const slot = mission.slot(reliant);
    // Three components, the middle one not targetable; a hostile ship lists them.
    var parts: [3]objects.Model.Part = undefined;
    for (&parts, 0..) |*part, n| {
        part.* = .{ .hidden = false, .parent = null, .origin = @splat(0), .object = .{ .flags = .{}, .position = @splat(0), .radius = 0, .levels = &.{} } };
        part.targetable = n != 1;
        slot.components[n] = part;
    }
    slot.object.component_count = parts.len;
    slot.object.flags.components = true;
    slot.object.side = .hostile;
    var display: hud.State = .{};
    setPlayerTarget(&display, all, @intCast(reliant), -1, false);
    const target = &mission.slot(player).orders[0].target;

    // From none, the first; then past the one not targetable, and round.
    display.windows = .{};
    cycleSubtarget(&display, all, .next, false);
    try std.testing.expectEqual(0, target.resolve(all).component);
    try std.testing.expectEqual(.opening, display.windows.status.get(.big_target).phase);
    cycleSubtarget(&display, all, .next, false);
    try std.testing.expectEqual(2, target.resolve(all).component);
    cycleSubtarget(&display, all, .next, false);
    try std.testing.expectEqual(0, target.resolve(all).component);
    cycleSubtarget(&display, all, .previous, false);
    try std.testing.expectEqual(2, target.resolve(all).component);
    // A friendly target's are not stepped through.
    slot.object.side = .friendly;
    cycleSubtarget(&display, all, .next, false);
    try std.testing.expectEqual(2, target.resolve(all).component);
}

/// The power keys and the preset each puts the power at, in the order `frame_controls` reads them.
const power_keys = [_]struct { action: controls.Action, preset: power.Preset }{
    .{ .action = .full_power_to_gunnery, .preset = .guns },
    .{ .action = .full_power_to_engines, .preset = .engines },
    .{ .action = .full_power_to_shields, .preset = .shields },
    .{ .action = .equalize_power, .preset = .equal },
};

/// What `frameKeys` reads the keys for, and heard where.
pub const FrameKeys = struct {
    display: *hud.State,
    charges: *ship_devices.Charges,
    player: *Player,
    devices: *Devices,
    /// The player's ship.
    slot: *create.Slot,
    /// The camera's view, and the timer's ticks.
    view: camera.View,
    game_ticks: u32,
    multiplayer: bool,
    cooperative: bool = false,
    /// A network flight sends ship changes to the host. COMMS uses the chat controls.
    submitted: ?*players.CockpitCommand = null,
    /// A network flight asks the host to switch the ship's devices over, and gathers what the
    /// pilot asked here.
    asked: ?*ship_devices.Requests = null,
    /// The world the keys' sounds are heard in; null where nothing is heard.
    world: ?gameobj.World = null,
    /// The objects, among which PRIMARY TARGET aims the player; null where there are none, as in
    /// a test.
    all: ?*create.Objects = null,
};

/// Betty's word as a device turns on and as it turns off.
const Said = struct {
    on: betty.Line,
    off: betty.Line,

    fn of(said: Said, on: bool) betty.Line {
        return if (on) said.on else said.off;
    }
};
const blind_fire_said: Said = .{ .on = .blind_fire_on, .off = .blind_fire_off };

/// The wingmen's keys, and the command each gives (`frame_controls`, `0x0041453E`).
const wingmen_keys = [_]struct { action: controls.Action, command: radio.wingmen.Command }{
    .{ .action = .attack_my_target, .command = .attack_my_target },
    .{ .action = .back_off, .command = .back_off },
    .{ .action = .help_me, .command = .help_me },
};
const spectral_shields_said: Said = .{ .on = .spectral_shields_on, .off = .spectral_shields_off };
const cloak_said: Said = .{ .on = .cloak_on, .off = .cloak_off };

/// The keys `frame_controls` reads after the targeting's, in its order, each with the display's
/// sound (`hud.Beep`): most with `done`, a device turning on or off with `on` or `off`.
///
/// - ATTACK MY TARGET, BACK OFF and HELP ME, outside a multiplayer game and the simulator
///   (`create.Simulator.simulated`), while the player's target is a hostile ship that can be aimed
///   at (`radio.wingmen.hostileTarget`), give their command to a wingman the game picks
///   (`radio.wingmen.give`), with no sound of the display's.
/// - PERMISSION TO LAND, outside a multiplayer mission, asks the carrier to clear the player's
///   ship to land (`radio.permissionToLand`), with no sound of the display's.
/// - TOGGLE BLINDFIRE flips blind fire on a ship that carries it, and Betty says which, with no
///   sound of the display's.
/// - COMMS WINDOW opens the radio's menu, window 11, held, and starts the menu from its top
///   (`radio.menu.Menu.start`), and closes it once it is open.
/// - WING STATUS WINDOW closes the objectives, then opens the wing status window or, up already,
///   closes it; its locked form holds the window open as it opens it, without a sound of its own.
/// - GUNNERY WINDOW opens the gunnery window and turns to the ship's next group of guns, or out of
///   firing them all (`guns.nextGroup`), and its locked form opens it held or closes it once it is
///   open; SYNCHRONISE GUNS opens it too and flips whether the guns fire together.
/// - ECM turns the ECM the other way from the object's flag.
/// - DAMAGE WINDOW and its locked form open and close the damage window as the wing status keys
///   do theirs.
/// - FULL GUNS, on a ship of more than one group of guns, flips firing them all (`guns.fullGuns`)
///   and opens the gunnery window, held while SHIFT is down, which a joystick button bound to it
///   can be pressed with; its key, which takes no modifier, is read only while SHIFT is up.
/// - OBJECTIVES WINDOW closes the wing status window and opens the objectives; open already, they
///   stay their full time again, and page to the next objective (`hud.Objectives.page`).
/// - PRIMARY TARGET makes the mission's primary target the player's (`primaryTarget`).
/// - SHIELD BALANCING held lets the stick shift the shields fore and aft, sounding as it is first
///   held.
/// - RADAR RANGES moves the radar to its next range, in the view ahead with its rings still.
/// - While the radio's menu is shut, each of the power keys held puts the power at its preset
///   and opens the power window. POWERBALL WINDOW held keeps it open and lets the stick move the
///   power, sounding as it is first held, and its locked form holds it open that way or closes
///   it, without a sound of its own.
/// - SPECTRAL SHIELDS, outside a multiplayer game, turns the spectral shields the other way, and
///   Betty says which.
///
/// A device's key is read whether or not the ship carries the device. COMMS WINDOW is read only
/// while the player's order is Player Control, as it always is in the sandbox.
///
/// **Fix:** the game sounds a power key every frame it is held, a new sound each frame, which
/// OpenReliant's frame rates make a din; OpenReliant sounds it as it is pressed.
pub fn frameKeys(keys: FrameKeys) void {
    const display = keys.display;
    const charges = keys.charges;
    const player = keys.player;
    const devices = keys.devices;
    const slot = keys.slot;
    const multiplayer = keys.multiplayer;
    const object = &slot.object;
    const windows = &display.windows;
    const groups = slot.groupCount();
    const simulated = if (keys.all) |all| all.simulator.simulated() else false;
    for (wingmen_keys) |key| {
        if (!devices.active(key.action, true) or multiplayer or simulated) continue;
        const world = keys.world orelse continue;
        if (radio.wingmen.hostileTarget(world.objects) == null) continue;
        radio.wingmen.give(world, key.command, .picked);
    }
    if (devices.active(.permission_to_land, true) and !multiplayer) {
        if (keys.world) |world| radio.permissionToLand(world, keys.game_ticks);
    }
    if (devices.active(.toggle_blindfire, true) and display.blind_fire_fitted) {
        display.blind_fire = !display.blind_fire;
        betty.sayIn(keys.world, blind_fire_said.of(display.blind_fire));
    }
    if (keys.submitted == null and devices.active(.comms_window, true)) {
        hud.beep(keys.world, .done);
        const comms = windows.status.getPtr(.comms);
        switch (comms.phase) {
            .shut => {
                if (windows.open(.comms, multiplayer)) comms.held = true;
                if (keys.world) |world| player.menu.start(.{ .world = world, .devices = devices });
            },
            .open => {
                comms.held = false;
                windows.close(.comms);
            },
            .opening, .closing => {},
        }
    }
    for ([_]controls.Action{ .wing_status_window, .wing_status_window_locked }) |action| {
        if (!devices.active(action, true)) continue;
        if (action == .wing_status_window) hud.beep(keys.world, .done);
        if (windows.up(.objectives)) windows.close(.objectives);
        if (windows.up(.wing_status)) {
            windows.close(.wing_status);
        } else if (windows.open(.wing_status, multiplayer) and action == .wing_status_window_locked) {
            windows.status.getPtr(.wing_status).held = true;
        }
    }
    if (devices.active(.gunnery_window, true)) {
        hud.beep(keys.world, .done);
        _ = windows.open(.gunnery, multiplayer);
        if (keys.submitted) |pending| pending.next_guns = true else guns.nextGroup(object, groups);
    }
    if (devices.active(.gunnery_window_locked, true)) {
        if (windows.status.get(.gunnery).phase == .open) {
            windows.close(.gunnery);
        } else if (windows.open(.gunnery, multiplayer)) {
            windows.status.getPtr(.gunnery).held = true;
        }
    }
    if (devices.active(.synchronise_guns, true)) {
        _ = windows.open(.gunnery, multiplayer);
        if (keys.submitted) |pending| {
            pending.sync_guns = true;
            hud.beep(keys.world, if (object.gun_mode.synchronised) .off else .on);
        } else {
            object.gun_mode.synchronised = !object.gun_mode.synchronised;
            hud.beep(keys.world, if (object.gun_mode.synchronised) .on else .off);
        }
    }
    // ECM works in every game: the original's key has no test for a network game or an arena
    // (`0x004148F9`, `player_ecm_set`).
    if (devices.active(.ecm, true) and charges.get(.ecm).setting != .absent) {
        const on = !object.flags.ecm;
        hud.beep(keys.world, if (on) .on else .off);
        if (keys.asked) |asked| asked.insert(.ecm) else if (keys.submitted == null) setEcm(charges, object, on);
    }
    for ([_]controls.Action{ .damage_window, .damage_window_locked }) |action| {
        if (!devices.active(action, true)) continue;
        if (action == .damage_window) hud.beep(keys.world, .done);
        if (windows.up(.damage)) {
            windows.close(.damage);
        } else if (windows.open(.damage, multiplayer) and action == .damage_window_locked) {
            windows.status.getPtr(.damage).held = true;
        }
    }
    if (devices.active(.full_guns, true)) {
        const changed = if (keys.submitted) |pending| changed: {
            pending.full_guns = groups > 1;
            break :changed pending.full_guns;
        } else guns.fullGuns(object, slot.guns, slot.gun_groups, groups);
        if (changed) {
            hud.beep(keys.world, .done);
            if (windows.open(.gunnery, multiplayer) and devices.keyboard.shift()) windows.status.getPtr(.gunnery).held = true;
        }
    }
    if (devices.active(.objectives_window, true)) {
        hud.beep(keys.world, .done);
        if (windows.up(.wing_status)) windows.close(.wing_status);
        if (windows.status.get(.objectives).phase == .open) {
            windows.renew(.objectives);
            display.objectives.page();
        } else {
            _ = windows.open(.objectives, multiplayer and !keys.cooperative);
        }
    }
    if (devices.active(.primary_target, true)) primaryTarget(keys);
    const balancing = devices.active(.shield_balancing, false);
    if (balancing and !player.balancing_shields) hud.beep(keys.world, .done);
    player.balancing_shields = balancing;
    if (devices.active(.radar_ranges, true) and hud.nextRadarRange(display, keys.view, keys.game_ticks)) hud.beep(keys.world, .done);
    if (windows.status.get(.comms).phase == .shut) {
        for (power_keys) |key| {
            if (!devices.active(key.action, false)) continue;
            if (devices.active(key.action, true)) hud.beep(keys.world, .done);
            if (keys.submitted) |pending| {
                if (!std.meta.eql(power.point(object), power.presets.get(key.preset))) pending.power = key.preset;
            } else power.choose(object, key.preset);
            _ = windows.open(.power, multiplayer);
        }
    }
    const power_held = devices.active(.powerball_window, false);
    if (power_held) {
        _ = windows.open(.power, multiplayer);
        if (!player.power_held) hud.beep(keys.world, .done);
    }
    player.power_held = power_held;
    if (devices.active(.powerball_window_locked, true)) {
        if (windows.status.get(.power).phase == .open) {
            windows.close(.power);
        } else if (windows.open(.power, multiplayer)) {
            windows.status.getPtr(.power).held = true;
            player.power_held = true;
        }
    }
    // SPECTRAL SHIELDS is passed over in a multiplayer mission, an arena (`0x00414E92`), and
    // works in a co-op network game, where the host switches them.
    if ((!multiplayer or keys.cooperative) and devices.active(.spectral_shields, true) and
        charges.get(.spectral_shields).setting != .absent)
    {
        const on = !object.flags.spectral_shields;
        hud.beep(keys.world, if (on) .on else .off);
        betty.sayIn(keys.world, spectral_shields_said.of(on));
        if (keys.asked) |asked| {
            asked.insert(.spectral_shields);
        } else if (!multiplayer) {
            setSpectralShields(charges, object, on, if (keys.all) |all| .{ .all = all, .index = all.player } else null);
        }
    }
}

/// PRIMARY TARGET (`frame_controls`, `0x00414E04`): the mission's primary target, where its script
/// has named one (`Player.primary_target`), becomes the player's target (`setPlayerTarget`), with
/// the display's `done`, and the objectives window opens, not held, on the current objective
/// (`hud.Objectives.current`); with none, the display sounds `refused`.
fn primaryTarget(keys: FrameKeys) void {
    const primary = keys.player.primary_target orelse return hud.beep(keys.world, .refused);
    if (keys.all) |all| if (primary.slotIn(all) == null) return hud.beep(keys.world, .refused);
    hud.beep(keys.world, .done);
    const display = keys.display;
    if (keys.all) |all| {
        const target = primary.resolve(all);
        setPlayerTarget(display, all, target.index, target.component, keys.multiplayer);
    }
    if (display.objectives.current()) |current| display.objectives.shown = current;
    const windows = &display.windows;
    if (windows.open(.objectives, keys.multiplayer and !keys.cooperative)) windows.status.getPtr(.objectives).held = false;
}

test primaryTarget {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const player = try mission.add(.of(.predator), @splat(0));
    const target = try mission.add(.of(.predator), .{ 0, 0, 5000 });
    _ = try aigeneric.push(mission.orders(), player, .player_control, .none);
    var devices: Devices = .{};
    var display: hud.State = .{};
    display.objectives.reset(1, false, null);
    _ = display.objectives.set(0, .listed);
    _ = display.objectives.set(2, .current);
    display.objectives.shown = 0;
    const keys: FrameKeys = .{ .display = &display, .charges = &mission.objects.player_states[player].charges, .player = &mission.player, .devices = &devices, .slot = mission.slot(player), .view = .cockpit, .game_ticks = 0, .multiplayer = false, .all = mission.objects };
    // With no primary target, nothing changes.
    primaryTarget(keys);
    try std.testing.expectEqual(null, ai.playerControlEntry(mission.objects).?.target.slotIn(mission.objects));
    // With one, it becomes the player's target, and the objectives open on the current one.
    mission.player.primary_target = .at(mission.objects, target, null);
    primaryTarget(keys);
    try std.testing.expectEqual(target, ai.playerControlEntry(mission.objects).?.target.slotIn(mission.objects));
    try std.testing.expectEqual(2, display.objectives.shown);
    try std.testing.expect(display.windows.status.get(.objectives).phase != .shut);
    // A later ship in the same slot is not the mission's primary target.
    create.resetSlot(mission.orders(), target);
    _ = try create.createObject(mission.objects, &mission.tables, create.testing.no_models, target, .of(.sabre), 0, @splat(0), &mission.random);
    primaryTarget(keys);
    try std.testing.expectEqual(null, ai.playerControlEntry(mission.objects).?.target.slotIn(mission.objects));
}

test frameKeys {
    var slot: create.Slot = .{ .object = std.mem.zeroes(gameobj.GameObject) };
    const object = &slot.object;
    var devices: Devices = .{};
    const keyboard = &devices.keyboard;
    var display: hud.State = .{};
    var player: Player = .{};
    var charges = ship_devices.full;

    // ECM turns the ECM on, and again off.
    const ecm = controls.binding(.ecm).key;
    keyboard.down[ecm] = true;
    frameKeys(.{ .display = &display, .charges = &charges, .player = &player, .devices = &devices, .slot = &slot, .view = .cockpit, .game_ticks = 0, .multiplayer = false });
    try std.testing.expect(object.flags.ecm);
    try std.testing.expectEqual(.on, charges.get(.ecm).setting);
    keyboard.read();
    frameKeys(.{ .display = &display, .charges = &charges, .player = &player, .devices = &devices, .slot = &slot, .view = .cockpit, .game_ticks = 0, .multiplayer = false });
    try std.testing.expect(object.flags.ecm);
    keyboard.down[ecm] = false;
    keyboard.read();
    keyboard.down[ecm] = true;
    frameKeys(.{ .display = &display, .charges = &charges, .player = &player, .devices = &devices, .slot = &slot, .view = .cockpit, .game_ticks = 0, .multiplayer = false });
    try std.testing.expect(!object.flags.ecm);
    keyboard.down[ecm] = false;

    // A ship without spectral shields ignores the key, and a multiplayer game ignores it anyway.
    const shields = controls.binding(.spectral_shields).key;
    charges.getPtr(.spectral_shields).setting = .absent;
    keyboard.down[shields] = true;
    frameKeys(.{ .display = &display, .charges = &charges, .player = &player, .devices = &devices, .slot = &slot, .view = .cockpit, .game_ticks = 0, .multiplayer = false });
    try std.testing.expect(!object.flags.spectral_shields);
    keyboard.down[shields] = false;
    keyboard.read();
    charges.getPtr(.spectral_shields).setting = .off;
    keyboard.down[shields] = true;
    frameKeys(.{ .display = &display, .charges = &charges, .player = &player, .devices = &devices, .slot = &slot, .view = .cockpit, .game_ticks = 0, .multiplayer = true });
    try std.testing.expect(!object.flags.spectral_shields);
    keyboard.down[shields] = false;
    keyboard.read();
    keyboard.down[shields] = true;
    frameKeys(.{ .display = &display, .charges = &charges, .player = &player, .devices = &devices, .slot = &slot, .view = .cockpit, .game_ticks = 0, .multiplayer = false });
    try std.testing.expect(object.flags.spectral_shields);
    try std.testing.expectEqual(.on, charges.get(.spectral_shields).setting);
}

test "the wingmen's keys go unheard in the simulator" {
    var heard: radio.testing.Heard = undefined;
    const world = try heard.initWing();
    defer heard.deinit();
    const all = heard.mission.objects;
    const wingman = &all.slots[heard.wingman];
    var devices: Devices = .{};
    var display: hud.State = .{};
    const key = controls.binding(.attack_my_target).key;
    const keys: FrameKeys = .{ .display = &display, .charges = &all.player_states[all.player].charges, .player = world.player, .devices = &devices, .slot = &all.slots[all.player], .view = .cockpit, .game_ticks = 0, .multiplayer = false, .world = world, .all = all };
    const orders = wingman.object.order_count;
    all.simulator = .{ .mode = .instant_action, .instant_action = true };
    devices.keyboard.down[key] = true;
    frameKeys(keys);
    try std.testing.expectEqual(orders, wingman.object.order_count);
    // Out of it, ATTACK MY TARGET, pressed again, has the wingman fight the player's target.
    all.simulator = .{};
    devices.keyboard.down[key] = false;
    devices.read();
    devices.keyboard.down[key] = true;
    frameKeys(keys);
    try std.testing.expectEqual(.fight, wingman.current().?.order);
}

test "the window keys" {
    var slot: create.Slot = .{ .object = std.mem.zeroes(gameobj.GameObject) };
    const object = &slot.object;
    object.power_setting = .{ .x = 1, .y = 1, .z = 1 };
    var devices: Devices = .{};
    var display: hud.State = .{};
    var player: Player = .{};
    var charges = ship_devices.full;
    const Press = struct {
        devices: *Devices,
        display: *hud.State,
        charges: *ship_devices.Charges,
        player: *Player,
        slot: *create.Slot,

        /// A press of `action`'s key, with its modifier, for one frame, and its release.
        fn once(press: @This(), action: controls.Action) void {
            const binding = controls.binding(action);
            const key = std.math.lossyCast(u8, binding.key);
            const modifier: ?u8 = switch (binding.modifier) {
                .shift => scan.left_shift,
                .control => scan.left_control,
                else => null,
            };
            press.devices.keyboard.down[key] = true;
            if (modifier) |held| press.devices.keyboard.down[held] = true;
            frameKeys(.{ .display = press.display, .charges = press.charges, .player = press.player, .devices = press.devices, .slot = press.slot, .view = .cockpit, .game_ticks = 0, .multiplayer = false });
            press.devices.keyboard.down[key] = false;
            if (modifier) |held| press.devices.keyboard.down[held] = false;
            press.devices.read();
        }
    };
    const press: Press = .{ .devices = &devices, .display = &display, .charges = &charges, .player = &player, .slot = &slot };
    const windows = &display.windows;

    // DAMAGE WINDOW opens the damage window, and pressed while it is up closes it.
    press.once(.damage_window);
    try std.testing.expectEqual(.opening, windows.status.get(.damage).phase);
    try std.testing.expect(!windows.status.get(.damage).held);
    press.once(.damage_window);
    try std.testing.expectEqual(.closing, windows.status.get(.damage).phase);

    // The locked form of GUNNERY WINDOW holds its window, and once it is open closes it.
    press.once(.gunnery_window_locked);
    try std.testing.expect(windows.status.get(.gunnery).held);
    windows.step(.gunnery, hud.windows.opening_ticks);
    press.once(.gunnery_window_locked);
    try std.testing.expectEqual(.closing, windows.status.get(.gunnery).phase);

    // WING STATUS WINDOW takes the objectives down, and OBJECTIVES WINDOW the wing status.
    press.once(.objectives_window);
    press.once(.wing_status_window);
    try std.testing.expectEqual(.closing, windows.status.get(.objectives).phase);
    try std.testing.expectEqual(.opening, windows.status.get(.wing_status).phase);
    press.once(.objectives_window);
    try std.testing.expectEqual(.closing, windows.status.get(.wing_status).phase);
    // Pressed on the open objectives, it pages to the next objective shown, and they stay their
    // full time again.
    display.objectives.reset(1, false, null);
    windows.step(.objectives, hud.windows.opening_ticks);
    _ = windows.open(.objectives, false);
    windows.step(.objectives, hud.windows.opening_ticks);
    try std.testing.expectEqual(.open, windows.status.get(.objectives).phase);
    windows.status.getPtr(.objectives).left = 10;
    press.once(.objectives_window);
    try std.testing.expectEqual(1, display.objectives.shown);
    try std.testing.expectEqual(hud.windows.layouts.get(.objectives).stay, windows.status.get(.objectives).left);

    // SYNCHRONISE GUNS opens the gunnery window too, and flips the guns' firing together.
    press.once(.synchronise_guns);
    try std.testing.expect(object.gun_mode.synchronised);

    // GUNNERY WINDOW opens it too, and turns to the next of the ship's groups, round.
    const combat = std.mem.zeroInit(create.ShipCombat, .{ .gun_groups = 2 });
    slot.combat = &combat;
    windows.close(.gunnery);
    windows.step(.gunnery, hud.windows.opening_ticks);
    press.once(.gunnery_window);
    try std.testing.expectEqual(.opening, windows.status.get(.gunnery).phase);
    try std.testing.expectEqual(1, object.gun_mode.group);
    press.once(.gunnery_window);
    try std.testing.expectEqual(0, object.gun_mode.group);

    // FULL GUNS flips firing them all, opening the gunnery window.
    windows.close(.gunnery);
    windows.step(.gunnery, hud.windows.opening_ticks);
    press.once(.full_guns);
    try std.testing.expect(object.gun_mode.all);
    try std.testing.expectEqual(.opening, windows.status.get(.gunnery).phase);
    press.once(.full_guns);
    try std.testing.expect(!object.gun_mode.all);
    slot.combat = null;

    // COMMS WINDOW opens the radio's menu held; while it is up the power keys do nothing.
    press.once(.comms_window);
    try std.testing.expect(windows.status.get(.comms).held);
    press.once(.full_power_to_shields);
    try std.testing.expectEqual(.shut, windows.status.get(.power).phase);
    try std.testing.expectEqual(1, object.power_setting.x);

    // Once it is shut again, a power key puts the power at its preset and opens the power window.
    windows.step(.comms, hud.windows.opening_ticks);
    press.once(.comms_window);
    windows.step(.comms, hud.windows.opening_ticks);
    press.once(.full_power_to_engines);
    try std.testing.expectEqual(power.presets.get(.engines)[0], object.power_setting.x);
    try std.testing.expect(object.speed_factor > 1.45);
    try std.testing.expectEqual(.opening, windows.status.get(.power).phase);
    windows.close(.power);
    windows.step(.power, hud.windows.opening_ticks);

    // SHIELD BALANCING lets the stick shift the shields for as long as it is held.
    press.once(.shield_balancing);
    try std.testing.expect(player.balancing_shields);
    frameKeys(.{ .display = &display, .charges = &charges, .player = &player, .devices = &devices, .slot = &slot, .view = .cockpit, .game_ticks = 0, .multiplayer = false });
    try std.testing.expect(!player.balancing_shields);

    // RADAR RANGES moves the radar round to its closest range, and its rings start moving.
    press.once(.radar_ranges);
    try std.testing.expectEqual(0, display.radar_range);
    try std.testing.expect(display.radar_zoom != null);

    // POWERBALL WINDOW held keeps the power window up and says so for the frame.
    press.once(.powerball_window);
    try std.testing.expectEqual(.opening, windows.status.get(.power).phase);
    try std.testing.expect(player.power_held);
    press.once(.damage_window);
    try std.testing.expect(!player.power_held);
}

/// A fighter's combat stats, for the tests below.
const testing_combat = std.mem.zeroInit(create.ShipCombat, .{ .shield_power = 8, .shield_recharge = 10 });

test "held, the stick moves the power or shifts the shields" {
    var stick: [2]i16 = .{ 0, 0 };
    var object: gameobj.GameObject = std.mem.zeroes(gameobj.GameObject);
    object.power_setting = .{ .x = 1, .y = 1, .z = 1 };
    object.throttle = 0.5;
    object.yaw_input = 0.3;
    object.shields = .{ .left = 47, .right = 47, .fore = 47, .aft = 47 };
    var devices: Devices = .{ .settings = .{ .control_mode = .keyboard } };
    const keyboard = &devices.keyboard;
    var reserves: gameobj.ShieldReserves = .{};
    var state: flight.State = .{ .throttle = 0.5 };
    var player: Player = .{ .power_held = true };
    keyboard.down[controls.binding(.rotate_clockwise).key] = true;
    keyboard.down[controls.binding(.accelerate).key] = true;
    devices.read();
    // With POWERBALL WINDOW held, the yaw keys move the power a whole deflection, by the frame's
    // ticks, instead of steering, and the throttle keys do nothing.
    playerControls(&player, &state, &reserves, &devices, &object, &testing_combat, &stick, .cockpit, 16, .frame);
    try std.testing.expectEqual(17, object.power_setting.x);
    try std.testing.expectEqual(0, object.yaw_input);
    try std.testing.expectEqual(0.5, object.throttle);
    // With SHIELD BALANCING held too, the pitch keys shift the shields instead.
    player.balancing_shields = true;
    keyboard.down[controls.binding(.nose_down).key] = true;
    devices.read();
    playerControls(&player, &state, &reserves, &devices, &object, &testing_combat, &stick, .cockpit, 16, .frame);
    try std.testing.expectEqual(17, object.power_setting.x);
    try std.testing.expectEqual(45, object.shields.fore);
    try std.testing.expectEqual(40, object.shields.aft);
}

test playerControls {
    var stick: [2]i16 = .{ 0, 0 };
    const gameobj_test = gameobj;
    var object: gameobj_test.GameObject = std.mem.zeroes(gameobj_test.GameObject);
    var devices: Devices = .{ .settings = .{ .control_mode = .keyboard } };
    const keyboard = &devices.keyboard;
    var reserves: gameobj.ShieldReserves = .{};
    var state: flight.State = .{};
    var player: Player = .{};
    const nose_up = controls.binding(.nose_up).key;
    const accelerate = controls.binding(.accelerate).key;

    // A held key steps its input, and the fourth run has it past full deflection.
    keyboard.down[nose_up] = true;
    for (0..4) |_| playerControls(&player, &state, &reserves, &devices, &object, &testing_combat, &stick, .cockpit, 16, .frame);
    try std.testing.expectApproxEqAbs(1.2, object.pitch_input, 1e-6);
    // Released, the input falls back to nothing on the next run.
    keyboard.down[nose_up] = false;
    playerControls(&player, &state, &reserves, &devices, &object, &testing_combat, &stick, .cockpit, 16, .frame);
    try std.testing.expectEqual(0, object.pitch_input);

    // The orbiting views take the arrow keys for themselves.
    keyboard.down[nose_up] = true;
    playerControls(&player, &state, &reserves, &devices, &object, &testing_combat, &stick, .external, 16, .frame);
    try std.testing.expectEqual(0, object.pitch_input);
    keyboard.down[nose_up] = false;

    // Half the yaw banks the ship into its turn.
    keyboard.down[controls.binding(.rotate_anti_clockwise).key] = true;
    playerControls(&player, &state, &reserves, &devices, &object, &testing_combat, &stick, .cockpit, 16, .frame);
    try std.testing.expectApproxEqAbs(0.3, object.yaw_input, 1e-6);
    try std.testing.expectApproxEqAbs(0.15, object.roll_input, 1e-6);
    keyboard.down[controls.binding(.rotate_anti_clockwise).key] = false;

    // ACCELERATE steps the throttle, fifty runs from none to full.
    keyboard.down[accelerate] = true;
    for (0..50) |_| playerControls(&player, &state, &reserves, &devices, &object, &testing_combat, &stick, .cockpit, 16, .frame);
    try std.testing.expectApproxEqAbs(1, object.throttle, 1e-5);
    keyboard.down[accelerate] = false;
    // FULL THROTTLE and ZERO THROTTLE set it outright, once for each press.
    keyboard.down[controls.binding(.zero_throttle).key] = true;
    playerControls(&player, &state, &reserves, &devices, &object, &testing_combat, &stick, .cockpit, 16, .frame);
    try std.testing.expectEqual(0, object.throttle);
    keyboard.down[controls.binding(.zero_throttle).key] = false;

    // With JoystickInvert off, the nose keys pitch the other way.
    devices.settings.joystick_invert = false;
    keyboard.down[nose_up] = true;
    playerControls(&player, &state, &reserves, &devices, &object, &testing_combat, &stick, .cockpit, 16, .frame);
    try std.testing.expectApproxEqAbs(-0.3, object.pitch_input, 1e-6);
    keyboard.down[nose_up] = false;

    // Both strafe keys held, STRAFE RIGHT wins.
    keyboard.down[controls.binding(.strafe_left).key] = true;
    keyboard.down[controls.binding(.strafe_right).key] = true;
    playerControls(&player, &state, &reserves, &devices, &object, &testing_combat, &stick, .cockpit, 16, .frame);
    try std.testing.expectEqual(1, object.lateral_input);
}

test "steering with the joystick" {
    var mouse_stick: [2]i16 = .{ 0, 0 };
    var object: gameobj.GameObject = std.mem.zeroes(gameobj.GameObject);
    var stick = testStick();
    var devices: Devices = .{};
    devices.joystick.open(stick.device(), default_dead_zone);
    var reserves: gameobj.ShieldReserves = .{};
    var state: flight.State = .{};
    var player: Player = .{};

    // X yaws (and banks the ship by half as much), Y pitches, and the slider sets the throttle
    // directly: 1000 is none and 0 is full.
    stick.state = .{ .x = 500, .y = -250, .z = 0, .rx = 0, .ry = 0, .rz = 800, .sliders = .{ 250, 0 }, .pov = @splat(JoystickState.centred), .buttons = @splat(0) };
    devices.read();
    playerControls(&player, &state, &reserves, &devices, &object, &testing_combat, &mouse_stick, .cockpit, 16, .frame);
    try std.testing.expectApproxEqAbs(0.5, object.yaw_input, 1e-6);
    try std.testing.expectApproxEqAbs(-0.25, object.pitch_input, 1e-6);
    try std.testing.expectApproxEqAbs(0.25, object.roll_input, 1e-6);
    try std.testing.expectApproxEqAbs(0.75, object.throttle, 1e-6);

    // Holding JOYSTICK ROLL makes X roll instead.
    devices.keyboard.down[controls.binding(.joystick_roll).key] = true;
    playerControls(&player, &state, &reserves, &devices, &object, &testing_combat, &mouse_stick, .cockpit, 16, .frame);
    try std.testing.expectEqual(0, object.yaw_input);
    try std.testing.expectApproxEqAbs(0.5, object.roll_input, 1e-6);
    devices.keyboard.down[controls.binding(.joystick_roll).key] = false;

    // With TwistEnable, the twist rolls, and X still yaws and banks.
    devices.settings.twist_enabled = true;
    playerControls(&player, &state, &reserves, &devices, &object, &testing_combat, &mouse_stick, .cockpit, 16, .frame);
    try std.testing.expectApproxEqAbs(0.5, object.yaw_input, 1e-6);
    try std.testing.expectApproxEqAbs(0.8 + 0.25, object.roll_input, 1e-6);
    devices.settings.twist_enabled = false;

    // Turning JoystickInvert off reverses pitch; in the orbiting views the stick still steers.
    devices.settings.joystick_invert = false;
    playerControls(&player, &state, &reserves, &devices, &object, &testing_combat, &mouse_stick, .external, 16, .frame);
    try std.testing.expectApproxEqAbs(0.25, object.pitch_input, 1e-6);
    try std.testing.expectApproxEqAbs(0.5, object.yaw_input, 1e-6);
}

test "steering with the mouse" {
    var stick: [2]i16 = .{ 0, 0 };
    var object: gameobj.GameObject = std.mem.zeroes(gameobj.GameObject);
    var devices: Devices = .{ .settings = .{ .control_mode = .mouse } };
    var reserves: gameobj.ShieldReserves = .{};
    var state: flight.State = .{};
    var player: Player = .{};

    // Half the range to the right yaws at 0.35, and three quarters of it up pitches at 0.675.
    devices.mouse.motion = .{ 400, -600 };
    devices.read();
    playerControls(&player, &state, &reserves, &devices, &object, &testing_combat, &stick, .cockpit, 16, .frame);
    try std.testing.expectEqual([2]i16{ 400, -600 }, stick);
    try std.testing.expectApproxEqAbs(0.35, object.yaw_input, 1e-6);
    try std.testing.expectApproxEqAbs(0.675, object.pitch_input, 1e-6);
    try std.testing.expectApproxEqAbs(0.175, object.roll_input, 1e-6);
    // Run again before the next read, the stick stays where it is.
    playerControls(&player, &state, &reserves, &devices, &object, &testing_combat, &stick, .cockpit, 16, .frame);
    try std.testing.expectEqual([2]i16{ 400, -600 }, stick);

    // Held at the edge of the range, the deflection is whole.
    devices.mouse.motion = .{ 1000, 0 };
    devices.read();
    playerControls(&player, &state, &reserves, &devices, &object, &testing_combat, &stick, .cockpit, 16, .frame);
    try std.testing.expectEqual(mouse_range, stick[0]);
    try std.testing.expectApproxEqAbs(1, object.yaw_input, 1e-6);

    // Back within the dead band, it steers nothing.
    devices.mouse.motion = .{ -700, 400 };
    devices.read();
    playerControls(&player, &state, &reserves, &devices, &object, &testing_combat, &stick, .cockpit, 16, .frame);
    try std.testing.expectEqual([2]i16{ 100, -200 }, stick);
    try std.testing.expectEqual(0, object.yaw_input);
    try std.testing.expectEqual(0, object.pitch_input);

    // What is less than a count waits for the next read.
    devices.mouse.motion = .{ 0.6, 0 };
    devices.read();
    try std.testing.expectEqual([2]i32{ 0, 0 }, devices.mouse.state.moved);
    devices.mouse.motion[0] += 0.6;
    devices.read();
    try std.testing.expectEqual([2]i32{ 1, 0 }, devices.mouse.state.moved);
}

test "the mouse's right button launches once a press, in its mode" {
    var armed: missiles.testing.Armed = undefined;
    try armed.init(std.testing.allocator);
    defer armed.deinit();
    const index = try armed.add(.friendly, @splat(0));
    const enemy = try armed.add(.hostile, .{ 0, 0, 20000 });
    _ = try aigeneric.push(armed.mission.orders(), index, .player_control, .at(enemy, null));
    var display: hud.State = .{};
    const weapons = &armed.mission.objects.player_states[index].weapons;
    weapons.ring.build(&armed.mission.slot(index).object);
    weapons.lock.phase = .locked;
    var world = armed.mission.world();
    world.display = &display;
    var devices: Devices = .{ .settings = .{ .control_mode = .keyboard } };
    devices.mouse.buttons.right = true;
    devices.read();

    // With the keyboard steering, the button does nothing.
    playerWeapons(world, &devices, index);
    try std.testing.expectEqual(0, armed.live());
    try std.testing.expect(!world.player.mouse_launched);
    // With the mouse, it launches, and again only once it has been let go.
    devices.settings.control_mode = .mouse;
    playerWeapons(world, &devices, index);
    try std.testing.expectEqual(1, armed.live());
    try std.testing.expect(world.player.mouse_launched);
    devices.mouse.buttons.right = false;
    devices.read();
    playerWeapons(world, &devices, index);
    try std.testing.expect(!world.player.mouse_launched);
}

test "a joystick without a throttle leaves the throttle to the keys" {
    var mouse_stick: [2]i16 = .{ 0, 0 };
    var object: gameobj.GameObject = std.mem.zeroes(gameobj.GameObject);
    var stick: TestDevice = .{ .capabilities = .{ .name = "Two Axes", .axes = .initMany(&.{ .x, .y }), .buttons = 2, .hats = 0 } };
    var devices: Devices = .{};
    devices.joystick.open(stick.device(), default_dead_zone);
    var reserves: gameobj.ShieldReserves = .{};
    var state: flight.State = .{};
    var player: Player = .{};
    devices.read();
    devices.keyboard.down[controls.binding(.accelerate).key] = true;
    for (0..5) |_| playerControls(&player, &state, &reserves, &devices, &object, &testing_combat, &mouse_stick, .cockpit, 16, .frame);
    try std.testing.expectApproxEqAbs(0.1, object.throttle, 1e-6);
}

test "the burns last while their keys are held, and stop without fuel" {
    var stick: [2]i16 = .{ 0, 0 };
    var object: gameobj.GameObject = std.mem.zeroes(gameobj.GameObject);
    var devices: Devices = .{ .settings = .{ .control_mode = .keyboard } };
    const keyboard = &devices.keyboard;
    var reserves: gameobj.ShieldReserves = .{};
    var state: flight.State = .{};
    var player: Player = .{};
    object.afterburner_fuel = 100;

    keyboard.down[controls.binding(.afterburners).key] = true;
    playerControls(&player, &state, &reserves, &devices, &object, &testing_combat, &stick, .cockpit, 16, .frame);
    try std.testing.expect(object.afterburner);
    keyboard.down[controls.binding(.afterburners).key] = false;
    playerControls(&player, &state, &reserves, &devices, &object, &testing_combat, &stick, .cockpit, 16, .frame);
    try std.testing.expect(!object.afterburner);

    // The toggle holds it on until it is pressed again.
    keyboard.down[controls.binding(.afterburner_toggle).key] = true;
    playerControls(&player, &state, &reserves, &devices, &object, &testing_combat, &stick, .cockpit, 16, .frame);
    try std.testing.expect(object.afterburner);
    keyboard.read();
    playerControls(&player, &state, &reserves, &devices, &object, &testing_combat, &stick, .cockpit, 16, .frame);
    try std.testing.expect(object.afterburner);

    // Out of fuel, neither burn runs.
    object.afterburner_fuel = 0;
    playerControls(&player, &state, &reserves, &devices, &object, &testing_combat, &stick, .cockpit, 16, .frame);
    try std.testing.expect(!object.afterburner);
    try std.testing.expect(!object.reverse_thrust);
}

test "letting go of the trigger spends the client's Nova Cannon charge" {
    const gpa = std.testing.allocator;
    var stage: cloak.testing.Cloaked = undefined;
    try stage.init(gpa);
    defer stage.deinit(gpa);
    const object = &stage.slot().object;
    object.nova_charge = 1;
    predictOwnGuns(stage.mission.world(), stage.index, false);
    try std.testing.expectEqual(0, object.nova_charge);
}

test "the player's cloak" {
    const gpa = std.testing.allocator;
    var stage: cloak.testing.Cloaked = undefined;
    try stage.init(gpa);
    defer stage.deinit(gpa);
    const slot = stage.slot();
    var display: hud.State = .{};
    const charges = &stage.mission.objects.player_states[stage.index].charges;
    charges.getPtr(.cloak).setting = .off;
    var world = stage.mission.world();
    world.display = &display;
    var devices: Devices = .{};
    const keyboard = &devices.keyboard;
    const cloak_key = controls.binding(.cloak_ship).key;

    // CLOAK SHIP cloaks a ship that carries a cloak, and the display's cloak comes on.
    keyboard.down[cloak_key] = true;
    playerWeapons(world, &devices, stage.index);
    try std.testing.expect(slot.object.flags.cloaked);
    try std.testing.expectEqual(.on, charges.get(.cloak).setting);
    keyboard.down[cloak_key] = false;
    keyboard.read();
    // Once it has come on, FIRE LASERS uncloaks the ship rather than firing.
    cloak.frame(slot, cloak.change_ticks);
    const fire_key = controls.binding(.fire_lasers).key;
    keyboard.down[fire_key] = true;
    playerWeapons(world, &devices, stage.index);
    try std.testing.expect(slot.cloak.?.going);
    try std.testing.expectEqual(.off, charges.get(.cloak).setting);
    keyboard.down[fire_key] = false;
    keyboard.read();

    // Cloaked again, a launch uncloaks it instead.
    cloak.frame(slot, 2 * cloak.change_ticks);
    stage.mission.clock.frame_start = 1000;
    setCloak(world, true);
    cloak.frame(slot, 1000 + cloak.change_ticks);
    launchMissile(world, stage.index);
    try std.testing.expect(slot.cloak.?.going);

    // Cloaked again, the display's cloak running dry uncloaks it.
    cloak.frame(slot, 1000 + 2 * cloak.change_ticks);
    stage.mission.clock.frame_start = 2000;
    setCloak(world, true);
    cloak.frame(slot, 2000 + cloak.change_ticks);
    charges.getPtr(.cloak).ticks = 1;
    ship_devices.advance(world, stage.index, 10, .local);
    try std.testing.expect(slot.cloak.?.going);

    // A ship that carries no cloak can't.
    cloak.frame(slot, 2000 + 2 * cloak.change_ticks);
    charges.getPtr(.cloak).setting = .absent;
    setCloak(world, true);
    try std.testing.expect(!slot.object.flags.cloaked);
}

test eject {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const index = try mission.add(.of(.predator), @splat(0));
    const slot = mission.slot(index);
    const world = mission.world();

    // Only a ship under the player's controls, or waiting to blow up, ejects.
    eject(world, index);
    try std.testing.expectEqual(0, slot.object.order_count);
    try std.testing.expect(try aigeneric.push(mission.orders(), index, .player_control, .none));
    // Nor one whose ejection the mission has stopped.
    slot.object.flags.eject_disabled = true;
    eject(world, index);
    try std.testing.expectEqual(.player_control, slot.orders[0].order);
    // Otherwise the pilot ejects, and the camera circles the pod, locked on it.
    slot.object.flags.eject_disabled = false;
    slot.object.flags.ejected = true;
    eject(world, index);
    try std.testing.expectEqual(.eject, slot.orders[0].order);
    try std.testing.expectEqual(.eject, mission.player.viewing.view);
    try std.testing.expect(mission.player.viewing.locked);
    try std.testing.expectEqual(index, mission.player.viewing.objectIn(mission.objects).?);
    // Once the mission is over, it can't.
    mission.player.ending = .destroyed;
    _ = aigeneric.pop(mission.orders(), index);
    const before = slot.object.order_count;
    eject(world, index);
    try std.testing.expectEqual(before, slot.object.order_count);
}

test "the Kamov's LAUNCH MISSILE lets its torpedoes go, one at a time" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const kamov = try mission.add(.of(.kamov), @splat(0));
    const first = try mission.add(.of(.torpedo), @splat(0));
    const second = try mission.add(.of(.torpedo), @splat(0));
    const ctx = mission.orders();
    for ([_]u16{ first, second }) |torpedo| _ = try aigeneric.pushShip(ctx, torpedo, .launch, kamov, 0);
    const world = mission.world();

    // Each press starts the launch of the first torpedo still waiting, in slot order.
    launchMissile(world, kamov);
    try std.testing.expect(mission.slot(first).orders[0].data.launch.go);
    try std.testing.expect(!mission.slot(second).orders[0].data.launch.go);
    launchMissile(world, kamov);
    try std.testing.expect(mission.slot(second).orders[0].data.launch.go);
    try std.testing.expectEqual(null, waitingLaunch(mission.objects, kamov));
    // With none waiting, nothing happens, and no missile flies.
    launchMissile(world, kamov);
    // An exploding torpedo isn't let go, and a Kamov whose missiles are disabled lets none go.
    const third = try mission.add(.of(.torpedo), @splat(0));
    _ = try aigeneric.pushShip(ctx, third, .launch, kamov, 0);
    mission.slot(third).object.flags.exploding = true;
    try std.testing.expectEqual(null, waitingLaunch(mission.objects, kamov));
    mission.slot(third).object.flags.exploding = false;
    mission.slot(kamov).object.flags.missiles_disabled = true;
    launchMissile(world, kamov);
    try std.testing.expect(!mission.slot(third).orders[0].data.launch.go);
    // A launch aimed at another carrier isn't the Kamov's.
    mission.slot(kamov).object.flags.missiles_disabled = false;
    mission.slot(third).orders[0].target = .at(mission.objects, first, null);
    try std.testing.expectEqual(null, waitingLaunch(mission.objects, kamov));
}

test launchMissile {
    var armed: missiles.testing.Armed = undefined;
    try armed.init(std.testing.allocator);
    defer armed.deinit();
    const player = try armed.add(.friendly, @splat(0));
    const enemy = try armed.add(.hostile, .{ 0, 0, 20000 });
    const target: aigeneric.Target = .at(enemy, null);
    _ = try aigeneric.push(armed.mission.orders(), player, .player_control, target);
    var display: hud.State = .{};
    const weapons = &armed.mission.objects.player_states[player].weapons;
    weapons.ring.build(&armed.mission.slot(player).object);
    var world = armed.mission.world();
    world.display = &display;

    // The Havoc armed needs a lock: without one, nothing flies.
    launchMissile(world, player);
    try std.testing.expectEqual(0, armed.live());
    // Locked, it flies at the target, the display holds its window open, and counts one off.
    weapons.lock.phase = .locked;
    launchMissile(world, player);
    try std.testing.expectEqual(target, armed.missile(0).target.resolve(armed.mission.objects));
    try std.testing.expectEqual(0, weapons.ring.armedEntry().count);
    try std.testing.expect(display.windows.status.get(.missiles).held);
    // None left on its rack, the next launches nothing.
    launchMissile(world, player);
    try std.testing.expectEqual(1, armed.live());
}

test "a pilot's FULL GUNS flips once a step, however many passes it runs" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const all = mission.objects;
    _ = try mission.add(.of(.predator), @splat(0));
    const remote = try mission.add(.of(.predator), .{ 0, 0, 1000 });
    all.players = 2;
    mission.tables.combat[gameobj.GameType.predator.number()].gun_groups = 2;
    try std.testing.expect(try aigeneric.push(mission.orders(), remote, .multiplayer_control, .none));
    const source = all.bindParticipant(all.joinParticipant(remote).?, .of(all, remote)).?;
    try std.testing.expect(all.submitPlayerCommand(source, .{ .cockpit = .{ .full_guns = true } }));
    const ctx: aigeneric.Context = .of(mission.world());
    const before = mission.slot(remote).object.gun_mode.all;
    // The frame's pass, then the step's.
    multiplayerControlOrder(ctx, remote);
    multiplayerControlOrder(ctx.inStep(), remote);
    try std.testing.expectEqual(!before, mission.slot(remote).object.gun_mode.all);
    // The press is used up.
    multiplayerControlOrder(ctx, remote);
    multiplayerControlOrder(ctx.inStep(), remote);
    try std.testing.expectEqual(!before, mission.slot(remote).object.gun_mode.all);
}

test "participant commands steer either slot without reading local devices" {
    for ([_]u16{ 0, 1 }) |local| {
        var mission: gameobj.testing.Mission = undefined;
        try mission.init(std.testing.allocator);
        defer mission.deinit();
        const all = mission.objects;
        _ = try mission.add(.of(.predator), @splat(0));
        _ = try mission.add(.of(.predator), .{ 0, 0, 1000 });
        const target = try mission.add(.of(.sabre), .{ 0, 0, 5000 });
        all.slots[target].object.flags.targetable = true;
        all.players = 2;
        all.player = local;
        const remote = 1 - local;
        try std.testing.expect(try aigeneric.push(mission.orders(), local, .player_control, .none));
        try std.testing.expect(try aigeneric.push(mission.orders(), remote, .multiplayer_control, .none));
        const participant = all.joinParticipant(remote).?;
        const source = all.bindParticipant(participant, .of(all, remote)).?;
        const state = all.playerState(remote).?;
        state.controls.throttle = 0.25;
        all.playerState(local).?.controls.matching_speed = true;
        const object = &all.slots[remote].object;
        object.afterburner_fuel = 100;
        var devices: Devices = .{};
        devices.keyboard.down[controls.binding(.afterburner_toggle).key] = true;
        var display: hud.State = .{};
        var world = mission.world();
        world.display = &display;
        const ctx: aigeneric.Context = .{ .world = world, .devices = &devices };
        try std.testing.expect(all.submitPlayerCommand(source, .{
            .flight = .{ .steering = .{ .keys = .{ .yaw = .positive } }, .throttle = .{ .keys = .{ .accelerate = true } }, .toggle_afterburner = true },
            .target = .{ .aim = .{ .object = .of(all, target) } },
        }));
        multiplayerControlOrder(ctx.inStep(), remote);
        // The keys' ramps of 0.3 and 0.02 an original step, of which this step is a share.
        try std.testing.expectApproxEqAbs(0.3 * gameobj.step_share, object.yaw_input, 1e-6);
        try std.testing.expectApproxEqAbs(0.25 + 0.02 * gameobj.step_share, object.throttle, 1e-6);
        try std.testing.expect(object.afterburner);
        try std.testing.expectEqual(target, ai.controlEntry(all, remote).?.target.slotIn(all));
        try std.testing.expectEqual(null, ai.controlEntry(all, local).?.target.slotIn(all));
        try std.testing.expect(all.playerState(local).?.controls.matching_speed);
        try std.testing.expectEqual(null, display.target);
        // Continuous inputs repeat; the toggle and target selection have been consumed.
        multiplayerControlOrder(ctx.inStep(), remote);
        try std.testing.expectApproxEqAbs(2 * 0.3 * gameobj.step_share, object.yaw_input, 1e-6);
        try std.testing.expectApproxEqAbs(0.25 + 2 * 0.02 * gameobj.step_share, object.throttle, 1e-6);
        try std.testing.expect(object.afterburner);
        try std.testing.expect(devices.active(.afterburner_toggle, true));
        try std.testing.expectEqual(0, all.slots[local].object.yaw_input);
        // No command means the remote ship still does not take local input.
        state.command = null;
        multiplayerControlOrder(ctx.inStep(), remote);
        playerControlOrder(ctx.inStep(), remote);
        try std.testing.expectApproxEqAbs(2 * 0.3 * gameobj.step_share, object.yaw_input, 1e-6);
        // The original remote order disables a ship once it has been sent off.
        object.flags.sent_off = true;
        multiplayerControlOrder(ctx.inStep(), remote);
        try std.testing.expect(object.flags.disabled);
    }
}

test "queued targets reject a reused slot and invalid commands leave input intact" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const all = mission.objects;
    const first = try mission.add(.of(.predator), @splat(0));
    const second = try mission.add(.of(.predator), .{ 0, 0, 1000 });
    const target = try mission.add(.of(.sabre), .{ 0, 0, 5000 });
    all.players = 2;
    all.slots[first].object.flags.targetable = true;
    all.slots[target].object.flags.targetable = true;
    try std.testing.expect(try aigeneric.push(mission.orders(), second, .multiplayer_control, .at(first, null)));
    const selected: players.Target = .{ .object = .of(all, target) };
    const participant = all.joinParticipant(second).?;
    const source = all.bindParticipant(participant, .of(all, second)).?;
    var future = selected.object;
    future.reuse +%= 1;
    try std.testing.expect(all.submitPlayerCommand(source, .{ .target = .{ .aim = .{ .object = future } } }));
    try std.testing.expect(all.playerCommand(second).?.target == .keep);

    try std.testing.expect(all.submitPlayerCommand(source, .{ .target = .{ .aim = selected }, .flight = .{ .throttle = .{ .axis = 0.5 } } }));
    try std.testing.expect(all.playerCommand(second).?.target == .aim);
    try std.testing.expect(!all.submitPlayerCommand(source, .{ .flight = .{ .throttle = .{ .axis = std.math.nan(f32) } } }));
    create.resetSlot(mission.orders(), target);
    _ = try create.createObject(all, &mission.tables, create.testing.no_models, target, .of(.sabre), 0, .{ 0, 0, 5000 }, &mission.random);
    all.slots[target].object.flags.targetable = true;
    multiplayerControlOrder(mission.orders().inStep(), second);
    try std.testing.expectEqual(first, ai.controlEntry(all, second).?.target.slotIn(all));
    try std.testing.expectEqual(0.5, all.slots[second].object.throttle);
    try std.testing.expect(all.submitPlayerCommand(source, .{ .target = .clear }));
    multiplayerControlOrder(mission.orders().inStep(), second);
    try std.testing.expectEqual(null, ai.controlEntry(all, second).?.target.slotIn(all));
}
