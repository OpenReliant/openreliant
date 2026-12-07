//! Joysticks and gamepads with SDL3, replacing DirectInput's joystick support. Each controller SDL
//! detects is presented to the game as a DirectInput-style joystick device
//! (`engine.input.JoystickDevice`), with axes scaled to the ranges the game sets, its dead zone
//! applied, 32 buttons and up to four hats. SDL supports a wide range of controllers on every
//! system: flight sticks, throttles, wheels and old gameport sticks on USB adapters as plain
//! joysticks, and the gamepads in its mapping database (Xbox, PlayStation, Nintendo and many
//! others) with a standard layout.
//!
//! **Improvement:** the game can read other controllers together with the stick, such as a
//! throttle and rudder pedals on their own cables (`Rig`). The player names them in the
//! `Controllers` section of `starlancer.ini` (`Named`). The game still reads one `DIJOYSTATE`: a
//! throttle can fill its Z axis, and pedals its twist.

const std = @import("std");
const c = @import("sdl");
const openreliant = @import("openreliant");
const input = openreliant.engine.input;
const interface = openreliant.engine.game.interface;
const Profile = openreliant.engine.profile.Profile;
const Axis = input.Axis;
const JoystickState = input.JoystickState;
const GamepadButton = input.GamepadButton;
const sdl = @import("sdl.zig");

pub const Error = sdl.Error;
const fail = sdl.fail;
const log = std.log.scoped(.joystick);
const settings_name = openreliant.engine.profile.settings_name;

/// How the program uses SDL's joystick support.
pub const Mode = enum {
    /// The game: it handles SDL's events, including the quit event SDL sends for Ctrl+C, and reads
    /// controllers while its window has focus.
    game,
    /// A tool without a window that handles no events: controllers are read even without focus,
    /// and Ctrl+C ends the program normally instead of being turned into an SDL event.
    tool,
};

/// Initializes SDL's joystick and gamepad support. SDL then sends a connection event for each
/// controller that is already connected.
pub fn init(mode: Mode) Error!void {
    if (mode == .tool) {
        _ = c.SDL_SetHint(c.SDL_HINT_JOYSTICK_ALLOW_BACKGROUND_EVENTS, "1");
        _ = c.SDL_SetHint(c.SDL_HINT_NO_SIGNAL_HANDLERS, "1");
    }
    if (!c.SDL_InitSubSystem(c.SDL_INIT_GAMEPAD)) return fail("SDL_InitSubSystem");
}

pub fn deinit() void {
    c.SDL_QuitSubSystem(c.SDL_INIT_GAMEPAD);
}

/// Adds the gamepad mappings in the file at `path`, in SDL's format, so that gamepads missing from
/// SDL's database are recognized. Returns the number of mappings added; 0 if the file is missing.
pub fn addMappings(path: [:0]const u8) u32 {
    return @intCast(@max(c.SDL_AddGamepadMappingsFromFile(path), 0));
}

/// Updates the controllers' state now, instead of on the next event poll.
pub fn update() void {
    c.SDL_UpdateJoysticks();
}

/// The number of axes, buttons and hats SDL reports for a joystick.
pub fn axisCount(plain: *c.SDL_Joystick) u32 {
    return @intCast(@max(c.SDL_GetNumJoystickAxes(plain), 0));
}

pub fn buttonCount(plain: *c.SDL_Joystick) u32 {
    return @intCast(@max(c.SDL_GetNumJoystickButtons(plain), 0));
}

/// The reading of a joystick's axis `index`, from -32768 to 32767, as SDL gives it.
pub fn axisValue(plain: *c.SDL_Joystick, index: u32) i16 {
    return c.SDL_GetJoystickAxis(plain, @intCast(index));
}

pub fn hatCount(plain: *c.SDL_Joystick) u32 {
    return @intCast(@max(c.SDL_GetNumJoystickHats(plain), 0));
}

/// A motor's speed as SDL takes it, from a share of full speed.
fn motorSpeed(share: f32) u16 {
    return std.math.lossyCast(u16, @round(std.math.clamp(share, 0, 1) * std.math.maxInt(u16)));
}

test motorSpeed {
    try std.testing.expectEqual(0, motorSpeed(0));
    try std.testing.expectEqual(std.math.maxInt(u16), motorSpeed(1));
    try std.testing.expectEqual(32768, motorSpeed(0.5));
    try std.testing.expectEqual(0, motorSpeed(-1));
}

/// A controller SDL has detected, before it is opened.
pub const Found = struct {
    id: c.SDL_JoystickID,
    name: []const u8,
    kind: input.JoystickDevice.Kind,
    /// The type SDL reports, from the device's description or SDL's list of known devices.
    sdl_type: c.SDL_JoystickType,
    vendor: u16,
    product: u16,
    /// Added by OpenReliant: the serial number a joystick reports, which tells identical
    /// controllers apart in `Controllers` (`Named`). Null when it has none, and for gamepads.
    serial: ?[]const u8 = null,
};

/// The connected controllers, in the order SDL lists them. SDL gives a joystick's serial number
/// only while it is open, so each joystick is opened for a moment to read it. This open and close
/// of every joystick happens each time a controller is connected or disconnected. SDL3 has no call
/// that gives the serial number from the ID alone, and opening a joystick that the game already
/// has open only counts one more user.
pub fn attached(arena: std.mem.Allocator) ![]Found {
    var count: c_int = 0;
    const ids = c.SDL_GetJoysticks(&count) orelse return fail("SDL_GetJoysticks");
    defer c.SDL_free(ids);
    const found = try arena.alloc(Found, @intCast(count));
    for (found, ids[0..found.len]) |*each, id| {
        const name = c.SDL_GetJoystickNameForID(id);
        const kind: input.JoystickDevice.Kind = if (c.SDL_IsGamepad(id)) .gamepad else .joystick;
        each.* = .{
            .id = id,
            .name = try arena.dupe(u8, if (name != null) std.mem.span(name) else "Unnamed controller"),
            .kind = kind,
            .sdl_type = c.SDL_GetJoystickTypeForID(id),
            .vendor = c.SDL_GetJoystickVendorForID(id),
            .product = c.SDL_GetJoystickProductForID(id),
            .serial = if (kind == .joystick) try serialOf(arena, id) else null,
        };
    }
    return found;
}

/// The serial number of joystick `id`, or null when it reports none.
fn serialOf(arena: std.mem.Allocator, id: c.SDL_JoystickID) !?[]const u8 {
    const plain = c.SDL_OpenJoystick(id) orelse return null;
    defer c.SDL_CloseJoystick(plain);
    const serial = c.SDL_GetJoystickSerial(plain);
    if (serial == null) return null;
    const text = std.mem.trim(u8, std.mem.span(serial), " \t");
    return if (text.len == 0) null else try arena.dupe(u8, text);
}

/// Whether `found` is a standalone throttle: SDL reports it as one, or its name says so, as for
/// throttles SDL doesn't know, such as the TWCS Throttle on some systems.
pub fn isThrottle(found: Found) bool {
    return found.sdl_type == c.SDL_JOYSTICK_TYPE_THROTTLE or std.ascii.findIgnoreCase(found.name, "throttle") != null;
}

/// Whether `found`'s name says it is rudder pedals, such as the T-Rudder or the Saitek Pro Flight
/// Rudder Pedals. SDL has no type for pedals.
pub fn isPedals(found: Found) bool {
    return std.ascii.findIgnoreCase(found.name, "rudder") != null or std.ascii.findIgnoreCase(found.name, "pedal") != null;
}

/// Selects the controller the game uses. If `preference` (`Joystick` in `JoyConfig`) is set, the
/// first controller whose name contains it. Otherwise the first joystick that isn't a gamepad or a
/// standalone throttle, since a player who connects a flight stick wants to fly with it; then the
/// first gamepad; then any controller. The original game picks the first joystick with force
/// feedback, then the first of any kind.
pub fn choose(found: []const Found, preference: ?[]const u8) ?Found {
    return chooseAside(found, preference, &.{}, &.{});
}

/// `choose`, where the automatic choice prefers the controllers that aren't in `aside`, the ones
/// that `Controllers` names (`Lineup`). When every joystick that could be the stick is named, a
/// named one stays the stick if it is a plain joystick: not a throttle, not pedals (`isPedals`),
/// and not in `gives_axis`, the ones that `XAxis`, `YAxis`, `ThrottleAxis` and `TwistAxis` take an
/// axis from. This way, naming the stick in `Controllers` to give its buttons a name keeps it the
/// stick, while pedals read as a stick would pitch and turn the ship with their toe brakes. After
/// that comes any controller that isn't named, such as a throttle alone. When every controller is
/// named and none fits, there is no stick, unless `preference` selects one.
fn chooseAside(found: []const Found, preference: ?[]const u8, aside: []const c.SDL_JoystickID, gives_axis: []const c.SDL_JoystickID) ?Found {
    if (preferred(found, preference)) |each| return each;
    for (found) |each| {
        if (std.mem.findScalar(c.SDL_JoystickID, aside, each.id) != null) continue;
        if (each.kind == .joystick and !isThrottle(each)) return each;
    }
    for (found) |each| {
        if (std.mem.findScalar(c.SDL_JoystickID, aside, each.id) != null) continue;
        if (each.kind == .gamepad) return each;
    }
    for (found) |each| {
        if (std.mem.findScalar(c.SDL_JoystickID, gives_axis, each.id) != null) continue;
        if (each.kind == .joystick and !isThrottle(each) and !isPedals(each)) return each;
    }
    for (found) |each| {
        if (std.mem.findScalar(c.SDL_JoystickID, aside, each.id) == null) return each;
    }
    return null;
}

/// The first controller whose name contains `preference` (`Joystick` in `JoyConfig`), in any case;
/// null when no preference is set or no controller matches it. Like a line of `Controllers`
/// (`Named`), the preference can end in `, serial` and a serial number, or `#n`, to choose one of
/// identical controllers.
pub fn preferred(found: []const Found, preference: ?[]const u8) ?Found {
    const text = preference orelse return null;
    if (text.len == 0) return null;
    return Named.parse("", text).nthFit(found, true);
}

test preferred {
    const left: Found = .{ .id = 1, .name = "Thrustmaster T.16000M", .kind = .joystick, .sdl_type = c.SDL_JOYSTICK_TYPE_UNKNOWN, .vendor = 0x044F, .product = 0xB10A, .serial = "A1" };
    const right: Found = .{ .id = 2, .name = "Thrustmaster T.16000M", .kind = .joystick, .sdl_type = c.SDL_JOYSTICK_TYPE_UNKNOWN, .vendor = 0x044F, .product = 0xB10A };
    try std.testing.expectEqual(1, preferred(&.{ left, right }, "t.16000").?.id);
    try std.testing.expectEqual(2, preferred(&.{ left, right }, "T.16000M #2").?.id);
    try std.testing.expectEqual(1, preferred(&.{ right, left }, "T.16000M, serial A1").?.id);
    try std.testing.expectEqual(null, preferred(&.{ left, right }, "Gladiator"));
    try std.testing.expectEqual(null, preferred(&.{ left, right }, ""));
    // Unlike a line of `Controllers`, it can choose a gamepad.
    const pad: Found = .{ .id = 3, .name = "Xbox Wireless Controller", .kind = .gamepad, .sdl_type = c.SDL_JOYSTICK_TYPE_GAMEPAD, .vendor = 0x045E, .product = 0x0B13 };
    try std.testing.expectEqual(3, preferred(&.{ left, pad }, "xbox").?.id);
}

/// Whether `preference` is set but matches none of the controllers in `found`, so that `choose`
/// falls back to its automatic choice.
pub fn unmatched(found: []const Found, preference: ?[]const u8) bool {
    const text = preference orelse return false;
    return text.len > 0 and preferred(found, text) == null;
}

/// Added by OpenReliant: an optional file in the game folder with extra gamepad mappings in SDL's
/// format, for gamepads missing from SDL's database (`addMappings`).
pub const mappings_name = "gamecontrollerdb.txt";

/// The section of `starlancer.ini` where the player names the controllers that the game reads
/// together with the stick, added by OpenReliant (`Named`).
pub const controllers_section = interface.controllers_section;

/// The most controllers `Controllers` names, and the most the game reads together with the stick.
pub const max_named = 16;

/// The name of the stick, as in `JOY BUTTON`. `Controllers` can't give it to another controller,
/// and `ThrottleAxis=JOY 3` is the same as `ThrottleAxis=3`.
pub const stick_alias = "JOY";

/// The name `Lineup` gives a throttle that SDL knows as one when `Controllers` doesn't name it.
pub const throttle_alias = "THROTTLE";

/// What `starlancer.ini` says about the controllers the game uses. These settings are added by
/// OpenReliant:
///
/// - `Joystick` in `JoyConfig`: part of the name of the controller to choose (`choose`).
/// - The `Controllers` section: the other controllers the game reads, each under a name that the
///   player chooses (`Named`).
/// - `XAxis`, `YAxis`, `ThrottleAxis` and `TwistAxis` in `JoyConfig`: the axes of X, Y, the
///   throttle and the twist, on the stick or on a named controller (`Choice`).
/// - `XInvert`, `YInvert`, `ThrottleInvert` and `TwistInvert` in `JoyConfig`: reverse an axis.
/// - `XDeadZone`, `YDeadZone`, `ThrottleDeadZone` and `TwistDeadZone` in `JoyConfig`: the dead
///   zone of one axis, in percent, in place of `DeadZone`, which the game sets for every axis.
pub const Setup = struct {
    preference: ?[]const u8 = null,
    named: [max_named]Named = undefined,
    named_count: u8 = 0,
    /// The axis of each role, named as `Layout.Role` names it.
    x: Choice = .guess,
    y: Choice = .guess,
    throttle: Choice = .guess,
    twist: Choice = .guess,
    /// The roles whose axis is reversed.
    inverted: std.EnumSet(Layout.Role) = .empty,
    /// The dead zone of each role's axis, in hundredths of a percent of its travel from the
    /// center; null for the one the game sets (`DeadZone`).
    dead_zones: Layout.DeadZones = .initFill(null),

    /// The setup `settings_file` gives, each setting it lacks left to the automatic choice. These
    /// entries of `Controllers` are left out, each with a warning in the log: the names after the
    /// first `max_named`, a second entry with the same name, `JOY`, and an entry without a value.
    /// A `ThrottleAxis` or `TwistAxis` that gives a name that `Controllers` doesn't have (other
    /// than `THROTTLE` for the throttle) is also logged, and left to the automatic choice, as
    /// OpenReliant read any text that isn't a number before names were added.
    pub fn read(settings_file: Profile) Setup {
        const section = interface.joy_section;
        var setup: Setup = .{
            .preference = settings_file.value(section, "Joystick"),
            .x = .parse(settings_file.value(section, settingOf(.x))),
            .y = .parse(settings_file.value(section, settingOf(.y))),
            .throttle = .parse(settings_file.value(section, settingOf(.throttle))),
            .twist = .parse(settings_file.value(section, settingOf(.twist))),
        };
        for (std.enums.values(Layout.Role)) |role| {
            setup.inverted.setPresent(role, settings_file.int(section, invertSettingOf(role), 0) != 0);
            setup.dead_zones.set(role, interface.axisDeadZone(settings_file, roleOf(role)));
        }
        var keys = settings_file.keys(controllers_section);
        while (keys.next()) |alias| {
            if (alias.len == 0) continue;
            if (std.ascii.eqlIgnoreCase(alias, stick_alias)) {
                log.warn("{s} in [{s}] of {s} is left out: {s} is the name of the stick", .{ alias, controllers_section, settings_name, stick_alias });
                continue;
            }
            if (setup.find(alias) != null) {
                log.warn("the second {s} in [{s}] of {s} is left out: the first one is used", .{ alias, controllers_section, settings_name });
                continue;
            }
            const value = settings_file.value(controllers_section, alias) orelse continue;
            if (value.len == 0) {
                log.warn("{s} in [{s}] of {s} is left out: it gives no controller", .{ alias, controllers_section, settings_name });
                continue;
            }
            if (setup.named_count == max_named) {
                log.warn("{s} in [{s}] of {s} is left out: the game reads up to {d} named controllers", .{ alias, controllers_section, settings_name, max_named });
                continue;
            }
            setup.named[setup.named_count] = .parse(alias, value);
            setup.named_count += 1;
        }
        setup.throttle = setup.known(setup.throttle, "ThrottleAxis", throttle_alias);
        setup.twist = setup.known(setup.twist, "TwistAxis", null);
        return setup;
    }

    /// `choice`, or the automatic choice when it names a controller that `Controllers` doesn't
    /// have and that isn't `automatic`, the name that `Lineup` gives on its own.
    fn known(setup: *const Setup, choice: Choice, setting: []const u8, automatic: ?[]const u8) Choice {
        const named = switch (choice) {
            .named => |named| named,
            else => return choice,
        };
        if (setup.find(named.alias) != null) return choice;
        if (automatic) |alias| if (std.ascii.eqlIgnoreCase(named.alias, alias)) return choice;
        log.warn("{s}={s} in {s}: no controller has this name in [{s}], so the game chooses the axis itself", .{ setting, named.alias, settings_name, controllers_section });
        return .guess;
    }

    /// The controllers `Controllers` names, in the order of the file.
    pub fn names(setup: *const Setup) []const Named {
        return setup.named[0..setup.named_count];
    }

    /// The place in `names` of the controller named `alias`, in any case.
    pub fn find(setup: *const Setup, alias: []const u8) ?usize {
        for (setup.names(), 0..) |named, index| {
            if (std.ascii.eqlIgnoreCase(named.alias, alias)) return index;
        }
        return null;
    }
};

test Setup {
    const empty: Setup = .read(.empty);
    try std.testing.expectEqual(0, empty.names().len);
    try std.testing.expectEqual(Choice.guess, empty.throttle);
    const given = Setup.read(.{ .text =
        \\[JoyConfig]
        \\Joystick=T.16000M
        \\ThrottleAxis=THROTTLE 2
        \\TwistAxis=-1
        \\ThrottleInvert=1
        \\YAxis=STICK2 1
        \\ThrottleDeadZone=0
        \\XDeadZone=lots
        \\YDeadZone=5
        \\TwistDeadZone=250
        \\[Controllers]
        \\THROTTLE=TWCS
        \\MFD1=Cougar MFD, serial 0001A
        \\JOY=Something
        \\mfd1=Twice
        \\EMPTY=
        \\
    });
    try std.testing.expectEqualStrings("T.16000M", given.preference.?);
    try std.testing.expectEqualStrings("THROTTLE", given.throttle.named.alias);
    try std.testing.expectEqual(2, given.throttle.named.axis.?);
    try std.testing.expectEqual(Choice.none, given.twist);
    try std.testing.expect(given.inverted.eql(.initOne(.throttle)));
    try std.testing.expectEqual(0, given.dead_zones.get(.throttle).?);
    try std.testing.expectEqual(null, given.dead_zones.get(.x));
    try std.testing.expectEqual(500, given.dead_zones.get(.y).?);
    // Past 100%, 100%.
    try std.testing.expectEqual(10000, given.dead_zones.get(.twist).?);
    try std.testing.expectEqualStrings("STICK2", given.y.named.alias);
    try std.testing.expectEqual(Choice.guess, given.x);
    // JOY, a second MFD1 and an empty value are left out.
    try std.testing.expectEqual(2, given.names().len);
    try std.testing.expectEqualStrings("TWCS", given.names()[0].name);
    try std.testing.expectEqualStrings("0001A", given.names()[1].serial.?);
    try std.testing.expectEqual(1, given.find("Mfd1").?);

    // A name that `Controllers` doesn't have, such as the text that OpenReliant read as the
    // automatic choice before names were added, keeps the automatic choice; THROTTLE is the
    // name of a throttle that SDL knows.
    const old: Setup = .read(.{ .text = "[JoyConfig]\nThrottleAxis=slider\nTwistAxis=PEDALS 2\n" });
    try std.testing.expectEqual(Choice.guess, old.throttle);
    try std.testing.expectEqual(Choice.guess, old.twist);
    const automatic: Setup = .read(.{ .text = "[JoyConfig]\nThrottleAxis=THROTTLE 1\nTwistAxis=THROTTLE 1\n" });
    try std.testing.expectEqual(1, automatic.throttle.named.axis.?);
    try std.testing.expectEqual(Choice.guess, automatic.twist);

    // The names after the first 16 are left out.
    var many: [17 * 8]u8 = undefined;
    var text: std.Io.Writer = .fixed(&many);
    try text.writeAll("[Controllers]\n");
    for (0..17) |index| try text.print("N{d}=x\n", .{index});
    const full: Setup = .read(.{ .text = text.buffered() });
    try std.testing.expectEqual(max_named, full.names().len);
    try std.testing.expectEqualStrings("N15", full.names()[15].alias);
}

/// A controller that `Controllers` names, such as `MFD1=Cougar MFD, serial 0001A`. The value is
/// part of the controller's name, in any case, then its serial number after `, serial `, which
/// tells identical controllers apart. A controller without a serial number can be given as
/// `Cougar MFD #2`: the second controller with that name, in the order SDL lists them, which can
/// change when the controllers are connected to other ports.
pub const Named = struct {
    alias: []const u8,
    name: []const u8,
    serial: ?[]const u8 = null,
    nth: u8 = 1,

    const serial_word = ", serial ";

    pub fn parse(alias: []const u8, value: []const u8) Named {
        var named: Named = .{ .alias = alias, .name = std.mem.trim(u8, value, " \t") };
        if (std.ascii.findIgnoreCase(named.name, serial_word)) |at| {
            const serial = std.mem.trim(u8, named.name[at + serial_word.len ..], " \t");
            if (serial.len > 0) named.serial = serial;
            named.name = std.mem.trimEnd(u8, named.name[0..at], " \t");
        } else if (std.mem.findScalarLast(u8, named.name, '#')) |at| {
            if (std.fmt.parseInt(u8, named.name[at + 1 ..], 10)) |nth| {
                if (nth > 0) {
                    named.nth = nth;
                    named.name = std.mem.trimEnd(u8, named.name[0..at], " \t");
                }
            } else |_| {}
        }
        return named;
    }

    /// Whether `found` has the name, and the serial number when one is given.
    fn fits(named: Named, found: Found) bool {
        if (std.ascii.findIgnoreCase(found.name, named.name) == null) return false;
        const serial = named.serial orelse return true;
        return found.serial != null and std.ascii.eqlIgnoreCase(found.serial.?, serial);
    }

    /// The joystick in `found` that it names: the nth that fits. Gamepads are skipped, since the
    /// game reads a gamepad only alone (`gamepad`).
    pub fn find(named: Named, found: []const Found) ?Found {
        return named.nthFit(found, false);
    }

    /// The nth controller in `found` that fits, among the joysticks, and the gamepads too with
    /// `with_gamepads`.
    fn nthFit(named: Named, found: []const Found, with_gamepads: bool) ?Found {
        var seen: u8 = 0;
        for (found) |each| {
            if ((each.kind != .joystick and !with_gamepads) or !named.fits(each)) continue;
            seen += 1;
            if (seen == named.nth) return each;
        }
        return null;
    }

    /// The first gamepad in `found` that fits, to tell the player why `find` skips it.
    pub fn gamepad(named: Named, found: []const Found) ?Found {
        for (found) |each| {
            if (each.kind == .gamepad and named.fits(each)) return each;
        }
        return null;
    }

    /// The entry that names joystick `found` among the controllers in `all`, without its alias:
    /// its name and its serial number, or else its place among the joysticks whose names contain
    /// its name, when it isn't the first. `openreliant joysticks` suggests it.
    pub fn of(found: Found, all: []const Found) Named {
        var named: Named = .{ .alias = "", .name = found.name, .serial = found.serial };
        if (found.serial != null) return named;
        var seen: u8 = 0;
        for (all) |each| {
            if (each.kind != .joystick or !named.fits(each)) continue;
            seen +|= 1;
            if (each.id == found.id) break;
        }
        named.nth = @max(seen, 1);
        return named;
    }

    /// The value of its entry in `Controllers`, as `parse` reads it.
    pub fn format(named: Named, out: *std.Io.Writer) std.Io.Writer.Error!void {
        try out.writeAll(named.name);
        if (named.serial) |serial| return out.print("{s}{s}", .{ serial_word, serial });
        if (named.nth > 1) try out.print(" #{d}", .{named.nth});
    }
};

test Named {
    const mfd: Named = .parse("MFD1", " Cougar MFD, Serial 0001A ");
    try std.testing.expectEqualStrings("Cougar MFD", mfd.name);
    try std.testing.expectEqualStrings("0001A", mfd.serial.?);
    const second: Named = .parse("MFD2", "Cougar MFD #2");
    try std.testing.expectEqualStrings("Cougar MFD", second.name);
    try std.testing.expectEqual(2, second.nth);
    // A # that isn't followed by a number is part of the name.
    try std.testing.expectEqualStrings("Box #A", Named.parse("BOX", "Box #A").name);

    const left: Found = .{ .id = 1, .name = "Thrustmaster Cougar MFD", .kind = .joystick, .sdl_type = c.SDL_JOYSTICK_TYPE_UNKNOWN, .vendor = 0x044F, .product = 0xB351, .serial = "0001B" };
    const right: Found = .{ .id = 2, .name = "Thrustmaster Cougar MFD", .kind = .joystick, .sdl_type = c.SDL_JOYSTICK_TYPE_UNKNOWN, .vendor = 0x044F, .product = 0xB351, .serial = "0001A" };
    try std.testing.expectEqual(2, mfd.find(&.{ left, right }).?.id);
    try std.testing.expectEqual(2, second.find(&.{ left, right }).?.id);
    try std.testing.expectEqual(1, Named.parse("MFD", "cougar").find(&.{ left, right }).?.id);
    try std.testing.expectEqual(null, Named.parse("MFD", "Cougar MFD, serial 9999").find(&.{ left, right }));
    try std.testing.expectEqual(null, Named.parse("MFD", "Cougar MFD #3").find(&.{ left, right }));

    // A gamepad is never found, but the player is told about it.
    const pad: Found = .{ .id = 3, .name = "Xbox Wireless Controller", .kind = .gamepad, .sdl_type = c.SDL_JOYSTICK_TYPE_GAMEPAD, .vendor = 0x045E, .product = 0x0B13 };
    const xbox: Named = .parse("PAD", "Xbox");
    try std.testing.expectEqual(null, xbox.find(&.{pad}));
    try std.testing.expectEqual(3, xbox.gamepad(&.{pad}).?.id);

    // The entry that names a controller finds it again: its serial number, or its place among
    // the joysticks whose names contain its name.
    const plain: Found = .{ .id = 4, .name = "Cougar MFD", .kind = .joystick, .sdl_type = c.SDL_JOYSTICK_TYPE_UNKNOWN, .vendor = 0x044F, .product = 0xB351 };
    const longer: Found = .{ .id = 5, .name = "Cougar MFD Pro", .kind = .joystick, .sdl_type = c.SDL_JOYSTICK_TYPE_UNKNOWN, .vendor = 0x044F, .product = 0xB352 };
    var buffer: [64]u8 = undefined;
    try std.testing.expectEqualStrings("Thrustmaster Cougar MFD, serial 0001A", try std.fmt.bufPrint(&buffer, "{f}", .{Named.of(right, &.{ left, right })}));
    const behind = Named.of(plain, &.{ longer, plain });
    try std.testing.expectEqualStrings("Cougar MFD #2", try std.fmt.bufPrint(&buffer, "{f}", .{behind}));
    try std.testing.expectEqual(4, behind.find(&.{ longer, plain }).?.id);
    try std.testing.expectEqualStrings("Cougar MFD", try std.fmt.bufPrint(&buffer, "{f}", .{Named.of(plain, &.{ plain, longer })}));
}

/// The game's axes that a controller other than the stick gives (added by OpenReliant).
pub const Gives = struct {
    x: bool = false,
    y: bool = false,
    throttle: bool = false,
    twist: bool = false,
};

/// What a controller does in a lineup (added by OpenReliant): it is the stick, which gives every
/// axis that no other controller `gives`, or another controller, which gives only the axes it is
/// chosen for.
pub const Part = union(enum) {
    stick: Gives,
    other: Gives,
};

/// The controllers the game reads together (added by OpenReliant). The stick is the controller
/// `choose` selects; its automatic choice prefers the controllers `Controllers` doesn't name
/// (`chooseAside`). When the stick is a plain joystick, every controller `Controllers` names joins
/// it, in the order of the section. `ThrottleAxis` and `TwistAxis` can take their axis from one of
/// them. While `ThrottleAxis` is not set, or gives `THROTTLE` and `Controllers` doesn't name it,
/// the first throttle (`isThrottle`) gives the throttle, and joins as `THROTTLE` if `Controllers`
/// doesn't name it. Then every other joystick joins for its buttons, by a name of its own
/// (`unnamedAlias`), up to `max_named` in all. A gamepad is always read alone. What the lineup
/// leaves out is logged.
pub const Lineup = struct {
    stick: Found,
    /// The name `Controllers` gives the stick, if it names it, which the controls screen shows in
    /// place of JOY.
    stick_alias: ?[]const u8 = null,
    others: [max_named]Other = undefined,
    count: u8 = 0,
    /// Which of the others give X, Y, the throttle and the twist, named as `Layout.Role` names
    /// them.
    x: ?u8 = null,
    y: ?u8 = null,
    throttle: ?u8 = null,
    twist: ?u8 = null,
    /// The entries of `Controllers` that name no connected controller, by their place in
    /// `Setup.names`.
    unmatched: std.bit_set.Static(max_named) = .empty,
    /// Whether `XAxis`, `YAxis`, `ThrottleAxis` or `TwistAxis` takes its axis from a name that
    /// isn't in the lineup.
    x_missing: bool = false,
    y_missing: bool = false,
    throttle_missing: bool = false,
    twist_missing: bool = false,
    /// Another controller gave the throttle, and it is gone (`keepKeys`). The stick's own throttle
    /// axis stays unread, so that the speed doesn't jump to where that axis is, and the throttle
    /// keys set the speed.
    throttle_gone: bool = false,

    pub const Other = struct {
        found: Found,
        name: input.ControllerName,
        /// For a controller that `Controllers` doesn't name, what it should hold to name it
        /// (`unnamedSpec`), which the game writes there once a binding uses one of its buttons;
        /// empty for one it names.
        spec: input.ControllerName = .{},

        /// The name its buttons go by in the bindings.
        pub fn alias(other: *const Other) []const u8 {
            return other.name.slice();
        }
    };

    /// The lineup for the controllers in `found`; null when there is no stick.
    pub fn choose(found: []const Found, setup: *const Setup) ?Lineup {
        var aside: [max_named]c.SDL_JoystickID = undefined;
        var aside_count: usize = 0;
        for (setup.names()) |named| {
            const each = named.find(found) orelse continue;
            aside[aside_count] = each.id;
            aside_count += 1;
        }
        var gives_axis: [4]c.SDL_JoystickID = undefined;
        var gives_count: usize = 0;
        for ([_]Choice{ setup.x, setup.y, setup.throttle, setup.twist }) |choice| {
            const alias = switch (choice) {
                .named => |named| named.alias,
                else => continue,
            };
            const place = setup.find(alias) orelse continue;
            const each = setup.names()[place].find(found) orelse continue;
            gives_axis[gives_count] = each.id;
            gives_count += 1;
        }
        var lineup: Lineup = .{ .stick = chooseAside(found, setup.preference, aside[0..aside_count], gives_axis[0..gives_count]) orelse return null };
        for (setup.names()) |named| {
            const each = named.find(found) orelse continue;
            if (each.id != lineup.stick.id) continue;
            lineup.stick_alias = named.alias;
            break;
        }
        if (lineup.stick.kind == .gamepad or isThrottle(lineup.stick)) return lineup;
        for (setup.names(), 0..) |named, index| {
            const each = named.find(found) orelse {
                lineup.unmatched.set(index);
                if (named.gamepad(found)) |pad| log.warn("{s} in [{s}] matches {s}, a gamepad, which the game reads only alone", .{ named.alias, controllers_section, pad.name });
                continue;
            };
            if (each.id == lineup.stick.id) {
                if (!std.ascii.eqlIgnoreCase(named.alias, lineup.stick_alias.?)) log.warn("{s} in [{s}] matches {s}, the stick, which is already named {s}", .{ named.alias, controllers_section, each.name, lineup.stick_alias.? });
            } else if (lineup.indexOf(each.id)) |taken| {
                log.warn("{s} in [{s}] matches {s}, which is already read as {s}", .{ named.alias, controllers_section, each.name, lineup.others[taken].alias() });
            } else _ = lineup.add(each, named.alias);
        }
        lineup.x = lineup.source(setup.x, &lineup.x_missing);
        lineup.y = lineup.source(setup.y, &lineup.y_missing);
        // While ThrottleAxis is not set, or gives THROTTLE that Controllers doesn't have, the first
        // throttle joins as THROTTLE.
        const automatic = switch (setup.throttle) {
            .guess => true,
            .named => |named| std.ascii.eqlIgnoreCase(named.alias, throttle_alias) and setup.find(throttle_alias) == null,
            else => false,
        };
        var guessed: ?u8 = null;
        if (automatic) for (found) |each| {
            if (each.id == lineup.stick.id or each.kind != .joystick or !isThrottle(each)) continue;
            if (lineup.indexOf(each.id)) |index| {
                guessed = @intCast(index);
            } else if (lineup.aliasIndex(throttle_alias)) |taken| {
                log.warn("{s} doesn't give the throttle: {s} in [{s}] names {s}", .{ each.name, throttle_alias, controllers_section, lineup.others[taken].found.name });
            } else if (lineup.add(each, throttle_alias)) {
                guessed = lineup.count - 1;
                lineup.others[lineup.count - 1].spec = unnamedSpec(each, found);
            } else {
                log.warn("{s} isn't read: the game reads up to {d} controllers with the stick", .{ each.name, max_named });
            }
            break;
        };
        lineup.throttle = if (setup.throttle == .guess) guessed else lineup.source(setup.throttle, &lineup.throttle_missing);
        lineup.twist = lineup.source(setup.twist, &lineup.twist_missing);
        // Every other joystick joins for its buttons, by a name of its own.
        for (found) |each| {
            if (each.id == lineup.stick.id or each.kind != .joystick or lineup.indexOf(each.id) != null) continue;
            if (lineup.count == max_named) {
                log.warn("{s} isn't read: the game reads up to {d} controllers with the stick", .{ each.name, max_named });
                continue;
            }
            lineup.others[lineup.count] = .{ .found = each, .name = lineup.unnamedAlias(each, setup), .spec = unnamedSpec(each, found) };
            lineup.count += 1;
        }
        // An axis can also come from a controller that Controllers doesn't name, by the name its
        // buttons go by, such as BOX for a Button Box with `XAxis=BOX`.
        inline for (comptime std.enums.values(Layout.Role)) |role| {
            const name = @tagName(role);
            const missing = &@field(lineup, name ++ "_missing");
            if (missing.*) {
                missing.* = false;
                @field(lineup, name) = lineup.source(@field(setup, name), missing);
            }
        }
        return lineup;
    }

    /// The name the buttons of a joystick that `Controllers` doesn't name go by: the last word of
    /// its device's name with four letters or more, or else three, such as GLADIATOR or BOX, in
    /// capitals, with a number after it where another controller already goes by it.
    fn unnamedAlias(lineup: *const Lineup, found: Found, setup: *const Setup) input.ControllerName {
        var chosen: []const u8 = "CONTROLLER";
        for ([_]usize{ 4, 3 }) |least| {
            var words = std.mem.tokenizeAny(u8, found.name, " \t");
            var last: ?[]const u8 = null;
            while (words.next()) |word| {
                var letters: usize = 0;
                const plain = for (word) |character| {
                    if (std.ascii.isAlphabetic(character)) {
                        letters += 1;
                    } else if (character != '-') break false;
                } else true;
                if (plain and letters >= least and !reservedWord(word)) last = word;
            }
            if (last) |word| {
                chosen = word;
                break;
            }
        }
        var name: input.ControllerName = .of(chosen);
        for (name.bytes[0..name.len]) |*character| character.* = std.ascii.toUpper(character.*);
        const base = name;
        var number: u8 = 2;
        while (lineup.aliasTaken(name.slice(), setup)) : (number += 1) {
            var writer: std.Io.Writer = .fixed(&name.bytes);
            writer.print("{s}{d}", .{ base.bytes[0..@min(base.len, input.ControllerName.max_len - 3)], number }) catch {};
            name.len = @intCast(writer.end);
        }
        return name;
    }

    /// Whether `word` reads as part of a binding rather than as a name, as in BUTTON BUTTON 3, or
    /// as a key's modifier, as in SHIFT 3, which `JoyConfig` reads as a key rather than a button.
    fn reservedWord(word: []const u8) bool {
        for ([_][]const u8{ "BUTTON", "BUTTONS", "BTN", stick_alias, "STICK" }) |reserved| {
            if (std.ascii.eqlIgnoreCase(word, reserved)) return true;
        }
        for (std.enums.values(input.ControlBinding.Modifier)) |modifier| {
            if (std.ascii.eqlIgnoreCase(word, modifier.word() orelse continue)) return true;
        }
        return false;
    }

    /// Whether a controller already goes by `alias`: JOY, a name in `Controllers`, the stick's or
    /// another in the lineup.
    fn aliasTaken(lineup: *const Lineup, alias: []const u8, setup: *const Setup) bool {
        if (std.ascii.eqlIgnoreCase(alias, stick_alias) or setup.find(alias) != null) return true;
        if (lineup.stick_alias) |name| if (std.ascii.eqlIgnoreCase(alias, name)) return true;
        for (lineup.list()) |*other| {
            if (std.ascii.eqlIgnoreCase(alias, other.alias())) return true;
        }
        return false;
    }

    /// What `Controllers` should hold to name `found` (`Named.of`): its device's name, then its
    /// serial number where it has one, or else `#n` when it isn't the first attached joystick
    /// with that name.
    fn unnamedSpec(found: Found, all: []const Found) input.ControllerName {
        var buffer: [input.ControllerName.max_len]u8 = undefined;
        var writer: std.Io.Writer = .fixed(&buffer);
        writer.print("{f}", .{Named.of(found, all)}) catch {};
        return .of(writer.buffered());
    }

    /// Adds `found` to the others as `alias`; false when there is no room left.
    fn add(lineup: *Lineup, found: Found, alias: []const u8) bool {
        if (lineup.count == max_named) return false;
        lineup.others[lineup.count] = .{ .found = found, .name = .of(alias) };
        lineup.count += 1;
        return true;
    }

    /// The place among the others of the one read as `alias`, in any case.
    fn aliasIndex(lineup: *const Lineup, alias: []const u8) ?u8 {
        for (lineup.list(), 0..) |*other, index| {
            if (std.ascii.eqlIgnoreCase(other.alias(), alias)) return @intCast(index);
        }
        return null;
    }

    /// The other controller an axis comes from: the one `choice` names, if it names one. When it
    /// names a controller that isn't in the lineup, `missing` is set.
    fn source(lineup: *const Lineup, choice: Choice, missing: *bool) ?u8 {
        const wanted = switch (choice) {
            .named => |wanted| wanted,
            else => return null,
        };
        return lineup.aliasIndex(wanted.alias) orelse {
            missing.* = true;
            return null;
        };
    }

    /// Keeps the speed on the throttle keys when the rig before this lineup had another controller
    /// that gave the throttle (`had_throttle`, `Rig.gives`) and this lineup has none: the throttle
    /// was disconnected (`throttle_gone`). A throttle used as the stick still reads its own.
    pub fn keepKeys(lineup: *Lineup, had_throttle: bool) void {
        lineup.throttle_gone = had_throttle and lineup.throttle == null and lineup.stick.kind == .joystick and !isThrottle(lineup.stick);
    }

    /// The controllers read together with the stick.
    pub fn list(lineup: *const Lineup) []const Other {
        return lineup.others[0..lineup.count];
    }

    /// The place of controller `id` among the others, or null when it isn't one of them.
    pub fn indexOf(lineup: *const Lineup, id: c.SDL_JoystickID) ?usize {
        for (lineup.list(), 0..) |other, index| {
            if (other.found.id == id) return index;
        }
        return null;
    }

    /// The part controller `id` plays, or null when it isn't in the lineup.
    pub fn partOf(lineup: *const Lineup, id: c.SDL_JoystickID) ?Part {
        if (id == lineup.stick.id) return .{ .stick = lineup.othersGive() };
        const index = lineup.indexOf(id) orelse return null;
        var gives: Gives = .{};
        inline for (comptime std.enums.values(Layout.Role)) |role| {
            const name = @tagName(role);
            @field(gives, name) = @field(lineup, name) != null and @field(lineup, name).? == index;
        }
        return .{ .other = gives };
    }

    /// The axes that the other controllers give in place of the stick, with the throttle that a
    /// controller now gone gave (`throttle_gone`).
    pub fn othersGive(lineup: *const Lineup) Gives {
        var gives: Gives = .{};
        inline for (comptime std.enums.values(Layout.Role)) |role| @field(gives, @tagName(role)) = @field(lineup, @tagName(role)) != null;
        gives.throttle = gives.throttle or lineup.throttle_gone;
        return gives;
    }
};

/// The setting in `JoyConfig` that gives the axis of `role` (`interface.axisSetting`).
pub fn settingOf(role: Layout.Role) []const u8 {
    return interface.axisSetting(roleOf(role));
}

/// The setting in `JoyConfig` that reverses the axis of `role` (`interface.invertSetting`).
pub fn invertSettingOf(role: Layout.Role) []const u8 {
    return interface.invertSetting(roleOf(role));
}

/// The value of `XAxis`, `YAxis`, `ThrottleAxis` or `TwistAxis` in `JoyConfig` (settings added by
/// OpenReliant):
///
/// - an axis of the stick, by SDL's number starting at 0, as `openreliant joysticks` shows it;
/// - a controller that `Controllers` names, and its axis: `THROTTLE 2`; or the name alone for its
///   usual axis (`Layout.arrange`);
/// - -1 for none;
/// - no entry, which keeps the automatic choice.
///
/// The name and the number can be separated by spaces or tabs. A number above the highest axis
/// SDL can number (255) is logged and read as none, as is a negative number after a name.
pub const Choice = union(enum) {
    guess,
    none,
    axis: u8,
    named: struct { alias: []const u8, axis: ?u8 = null },

    const blanks = " \t";

    pub fn parse(value: ?[]const u8) Choice {
        const text = std.mem.trim(u8, value orelse return .guess, blanks);
        if (text.len == 0) return .guess;
        if (std.fmt.parseInt(i32, text, 10)) |number| {
            if (number < 0) return .none;
            return .{ .axis = axisNumber(number, text) orelse return .none };
        } else |_| {}
        var alias = text;
        var axis: ?u8 = null;
        if (std.mem.findLastAny(u8, text, blanks)) |space| {
            if (std.fmt.parseInt(i32, text[space + 1 ..], 10)) |number| {
                alias = std.mem.trimEnd(u8, text[0..space], blanks);
                axis = axisNumber(number, text) orelse return .none;
            } else |_| {}
        }
        if (std.ascii.eqlIgnoreCase(alias, stick_alias)) return if (axis) |number| .{ .axis = number } else .guess;
        return .{ .named = .{ .alias = alias, .axis = axis } };
    }

    /// `number` as an axis number; null, with a warning in the log, when no axis has it.
    fn axisNumber(number: i32, text: []const u8) ?u8 {
        return std.math.cast(u8, number) orelse {
            log.warn("'{s}' in {s} gives axis {d}, which no controller has, so the game reads no axis for it", .{ text, settings_name, number });
            return null;
        };
    }
};

/// Which of a joystick's axes, by SDL's numbering, are used for X, Y, the throttle (the game's Z
/// axis) and the twist (the game's Rz axis).
pub const Layout = struct {
    x: ?u8 = null,
    y: ?u8 = null,
    throttle: ?u8 = null,
    twist: ?u8 = null,
    /// The roles whose axis is reversed (`XInvert`, `YInvert`, `ThrottleInvert` and `TwistInvert`
    /// in `JoyConfig`, added by OpenReliant). The game expects a throttle's lowest value to mean
    /// full throttle, which is what most levers report when pushed forward.
    inverted: std.EnumSet(Role) = .empty,
    /// The dead zone of each role's axis where `starlancer.ini` gives one (`Setup.dead_zones`), in
    /// place of the one the game sets for the whole device.
    dead_zones: DeadZones = .initFill(null),

    pub const DeadZones = std.EnumArray(Role, ?u16);

    /// Guesses the layout of a joystick with `axes` axes from common devices. SDL orders a
    /// joystick's axes the same way on every system (X, Y, Z, Rx, Ry, Rz, then sliders), but
    /// doesn't say which of these a joystick has. X and Y are always the first two. With three
    /// axes, the third is the throttle. With four, the third is the twist and the fourth the
    /// throttle, as on most flight sticks. With more, the third is the throttle and the twist is
    /// the fourth (five axes) or the sixth (six or more), as on HOTAS sets. A standalone throttle
    /// uses its first axis as the throttle. A gamepad SDL has no mapping for uses its third axis as
    /// the twist and has no throttle.
    pub fn guess(axes: u8, sdl_type: c.SDL_JoystickType) Layout {
        if (sdl_type == c.SDL_JOYSTICK_TYPE_THROTTLE) return .{ .throttle = if (axes > 0) 0 else null };
        // A gamepad without an SDL mapping: the left stick steers, the right stick's horizontal
        // axis is the twist, and without a throttle axis the throttle keys and buttons are used.
        if (sdl_type == c.SDL_JOYSTICK_TYPE_GAMEPAD) {
            return .{ .x = if (axes > 0) 0 else null, .y = if (axes > 1) 1 else null, .twist = if (axes > 2) 2 else null };
        }
        var layout: Layout = .{};
        if (axes > 0) layout.x = 0;
        if (axes > 1) layout.y = 1;
        switch (axes) {
            0, 1, 2 => {},
            3 => layout.throttle = 2,
            4 => layout = .{ .x = 0, .y = 1, .twist = 2, .throttle = 3 },
            5 => layout = .{ .x = 0, .y = 1, .throttle = 2, .twist = 3 },
            else => layout = .{ .x = 0, .y = 1, .throttle = 2, .twist = 5 },
        }
        return layout;
    }

    /// The layout with the throttle and twist overridden from `starlancer.ini`, for a joystick with
    /// `axes` axes. An axis that `starlancer.ini` takes from another controller isn't read here.
    pub fn with(layout: Layout, axes: u8, throttle: Choice, twist: Choice) Layout {
        var chosen = layout;
        chosen.throttle = pick(layout.throttle, axes, throttle, .stick);
        chosen.twist = pick(layout.twist, axes, twist, .stick);
        return chosen;
    }

    /// The layout of a joystick with `axes` axes that plays `part` in a lineup, with the settings
    /// of `setup`. A stick doesn't use its own axis for a role that another controller gives.
    /// Another controller reads only the axes it gives: the axis that the setting gives with its
    /// name, or else its first axis for X and the throttle, its second for Y, and its third for
    /// the twist, the rudder on common pedals (after the two toe brakes), or its first axis when
    /// it has fewer than three. Each axis is reversed by its setting, such as `ThrottleInvert`.
    pub fn arrange(part: Part, axes: u8, sdl_type: c.SDL_JoystickType, setup: Setup) Layout {
        return switch (part) {
            .stick => |others| stick: {
                var layout = guess(axes, sdl_type).with(axes, setup.throttle, setup.twist);
                // X or Y named on a controller that isn't in the lineup keeps the stick's own
                // axis, so that the ship can still steer; when it is in the lineup, `others`
                // clears it below.
                layout.x = pick(layout.x, axes, steering(setup.x), .stick);
                layout.y = pick(layout.y, axes, steering(setup.y), .stick);
                // An axis that a setting chooses on the stick isn't also used by a role left to
                // the automatic choice, as with `XAxis=2` on a HOTAS whose guessed throttle is 2.
                inline for (comptime std.enums.values(Role)) |chosen| {
                    if (@field(setup, @tagName(chosen)) == .axis) if (@field(layout, @tagName(chosen))) |axis| {
                        inline for (comptime std.enums.values(Role)) |each| {
                            if (each != chosen and @field(setup, @tagName(each)) != .axis and @field(layout, @tagName(each)) == axis) @field(layout, @tagName(each)) = null;
                        }
                    };
                }
                layout.inverted = setup.inverted;
                layout.dead_zones = setup.dead_zones;
                inline for (comptime std.enums.values(Role)) |each| {
                    if (@field(others, @tagName(each))) @field(layout, @tagName(each)) = null;
                }
                break :stick layout;
            },
            .other => |gives| other: {
                var giving: std.EnumSet(Role) = .empty;
                inline for (comptime std.enums.values(Role)) |each| giving.setPresent(each, @field(gives, @tagName(each)));
                var zones: DeadZones = .initFill(null);
                var given = giving.iterator();
                while (given.next()) |each| zones.set(each, setup.dead_zones.get(each));
                break :other .{
                    .inverted = setup.inverted.intersectWith(giving),
                    .dead_zones = zones,
                    .x = if (gives.x) pick(if (axes > 0) 0 else null, axes, setup.x, .other) else null,
                    .y = if (gives.y) pick(if (axes > 1) 1 else if (axes > 0) 0 else null, axes, setup.y, .other) else null,
                    .throttle = if (gives.throttle) pick(if (axes > 0) 0 else null, axes, setup.throttle, .other) else null,
                    .twist = if (gives.twist) pick(if (axes > 2) 2 else if (axes > 0) 0 else null, axes, setup.twist, .other) else null,
                };
            },
        };
    }

    /// `choice` for X or Y on the stick: an axis named on another controller counts as the
    /// automatic choice there.
    fn steering(choice: Choice) Choice {
        return if (choice == .named) .guess else choice;
    }

    /// The axis `choice` gives on a stick or on another controller, of its `axes`: `guessed` for
    /// the automatic choice, and null for an axis that isn't read there.
    fn pick(guessed: ?u8, axes: u8, choice: Choice, on: enum { stick, other }) ?u8 {
        const wanted: ?u8 = switch (choice) {
            .guess => return guessed,
            .none => return null,
            .axis => |axis| if (on == .stick) axis else return null,
            .named => |named| if (on == .stick) return null else named.axis orelse return guessed,
        };
        return if (wanted.? < axes) wanted else null;
    }

    /// Each of the game's axes and the joystick axis it is read from, in the order of `Role`.
    fn sources(layout: Layout) [4]struct { Axis, ?u8 } {
        return .{ .{ .x, layout.x }, .{ .y, layout.y }, .{ .z, layout.throttle }, .{ .rz, layout.twist } };
    }

    /// What a joystick's axes are used for.
    pub const Role = enum { x, y, throttle, twist };

    comptime {
        for (std.enums.values(Role)) |each| std.debug.assert(std.mem.eql(u8, @tagName(each), @tagName(roleOf(each))));
    }

    /// What the game reads axis `index` as, or null for an axis it doesn't read.
    pub fn role(layout: Layout, index: u8) ?Role {
        if (layout.x == index) return .x;
        if (layout.y == index) return .y;
        if (layout.throttle == index) return .throttle;
        if (layout.twist == index) return .twist;
        return null;
    }

    /// The axis used for `which`, or null for none.
    pub fn axisFor(layout: Layout, which: Role) ?u8 {
        return switch (which) {
            .x => layout.x,
            .y => layout.y,
            .throttle => layout.throttle,
            .twist => layout.twist,
        };
    }
};

test "Layout.role" {
    const layout: Layout = .{ .x = 0, .y = 1, .throttle = 2, .twist = 4 };
    try std.testing.expectEqual(.throttle, layout.role(2));
    try std.testing.expectEqual(.twist, layout.role(4));
    try std.testing.expectEqual(null, layout.role(3));
    try std.testing.expectEqual(4, layout.axisFor(.twist));
}

/// A hat's position as SDL reports it: one bit per direction.
const Hat = packed struct(u8) {
    up: bool = false,
    right: bool = false,
    down: bool = false,
    left: bool = false,
    _unused: u4 = 0,
};

/// The DirectInput point-of-view value for each hat position: hundredths of a degree clockwise
/// from forward, or centered. Opposite directions cancel out.
const hat_angles: [16]u32 = angles: {
    var angles: [16]u32 = undefined;
    for (&angles, 0..) |*angle, bits| {
        const hat: Hat = @bitCast(@as(u8, bits));
        const across = @as(i8, @intFromBool(hat.right)) - @intFromBool(hat.left);
        const along = @as(i8, @intFromBool(hat.down)) - @intFromBool(hat.up);
        angle.* = switch (along) {
            -1 => switch (across) {
                -1 => 31500,
                0 => 0,
                else => 4500,
            },
            0 => switch (across) {
                -1 => 27000,
                0 => JoystickState.centred,
                else => 9000,
            },
            else => switch (across) {
                -1 => 22500,
                0 => 18000,
                else => 13500,
            },
        };
    }
    break :angles angles;
};

fn pov(hat: Hat) u32 {
    return hat_angles[@as(u4, @truncate(@as(u8, @bitCast(hat))))];
}

/// Scales a raw axis value (-32768 to 32767) the way DirectInput does for the given `range` and
/// `dead_zone` (in hundredths of a percent of the travel from the center): inside the dead zone
/// the result is the center of the range, and outside it the remaining travel is scaled to cover
/// the full range.
pub fn scale(raw: i16, range: [2]i32, dead_zone: u16) i32 {
    const position = @max(@as(f32, @floatFromInt(raw)) / 32767, -1);
    const zone = @as(f32, @floatFromInt(@min(dead_zone, 10000))) / 10000;
    const beyond = @abs(position) - zone;
    const live: f32 = if (beyond <= 0) 0 else std.math.copysign(beyond / (1 - zone), position);
    const low: f32 = @floatFromInt(range[0]);
    const high: f32 = @floatFromInt(range[1]);
    return @intFromFloat(@round((low + high) / 2 + live * (high - low) / 2));
}

/// How far a trigger must be pulled, or the right stick pushed, to count as a button press.
const trigger_press: i16 = 8192;
const stick_press: i16 = 16384;

/// Where each gamepad button is read from: an SDL button, a trigger, or a direction of the right
/// stick.
const Source = union(enum) {
    button: c.SDL_GamepadButton,
    trigger: c.SDL_GamepadAxis,
    stick: struct { axis: c.SDL_GamepadAxis, positive: bool },
};

const sources = std.EnumArray(GamepadButton, Source).init(.{
    .south = .{ .button = c.SDL_GAMEPAD_BUTTON_SOUTH },
    .east = .{ .button = c.SDL_GAMEPAD_BUTTON_EAST },
    .west = .{ .button = c.SDL_GAMEPAD_BUTTON_WEST },
    .north = .{ .button = c.SDL_GAMEPAD_BUTTON_NORTH },
    .back = .{ .button = c.SDL_GAMEPAD_BUTTON_BACK },
    .guide = .{ .button = c.SDL_GAMEPAD_BUTTON_GUIDE },
    .start = .{ .button = c.SDL_GAMEPAD_BUTTON_START },
    .left_stick = .{ .button = c.SDL_GAMEPAD_BUTTON_LEFT_STICK },
    .right_stick = .{ .button = c.SDL_GAMEPAD_BUTTON_RIGHT_STICK },
    .left_shoulder = .{ .button = c.SDL_GAMEPAD_BUTTON_LEFT_SHOULDER },
    .right_shoulder = .{ .button = c.SDL_GAMEPAD_BUTTON_RIGHT_SHOULDER },
    .dpad_up = .{ .button = c.SDL_GAMEPAD_BUTTON_DPAD_UP },
    .dpad_down = .{ .button = c.SDL_GAMEPAD_BUTTON_DPAD_DOWN },
    .dpad_left = .{ .button = c.SDL_GAMEPAD_BUTTON_DPAD_LEFT },
    .dpad_right = .{ .button = c.SDL_GAMEPAD_BUTTON_DPAD_RIGHT },
    .misc1 = .{ .button = c.SDL_GAMEPAD_BUTTON_MISC1 },
    .right_paddle1 = .{ .button = c.SDL_GAMEPAD_BUTTON_RIGHT_PADDLE1 },
    .left_paddle1 = .{ .button = c.SDL_GAMEPAD_BUTTON_LEFT_PADDLE1 },
    .right_paddle2 = .{ .button = c.SDL_GAMEPAD_BUTTON_RIGHT_PADDLE2 },
    .left_paddle2 = .{ .button = c.SDL_GAMEPAD_BUTTON_LEFT_PADDLE2 },
    .touchpad = .{ .button = c.SDL_GAMEPAD_BUTTON_TOUCHPAD },
    .misc2 = .{ .button = c.SDL_GAMEPAD_BUTTON_MISC2 },
    .misc3 = .{ .button = c.SDL_GAMEPAD_BUTTON_MISC3 },
    .misc4 = .{ .button = c.SDL_GAMEPAD_BUTTON_MISC4 },
    .misc5 = .{ .button = c.SDL_GAMEPAD_BUTTON_MISC5 },
    .misc6 = .{ .button = c.SDL_GAMEPAD_BUTTON_MISC6 },
    .left_trigger = .{ .trigger = c.SDL_GAMEPAD_AXIS_LEFT_TRIGGER },
    .right_trigger = .{ .trigger = c.SDL_GAMEPAD_AXIS_RIGHT_TRIGGER },
    .right_stick_up = .{ .stick = .{ .axis = c.SDL_GAMEPAD_AXIS_RIGHTY, .positive = false } },
    .right_stick_down = .{ .stick = .{ .axis = c.SDL_GAMEPAD_AXIS_RIGHTY, .positive = true } },
    .right_stick_left = .{ .stick = .{ .axis = c.SDL_GAMEPAD_AXIS_RIGHTX, .positive = false } },
    .right_stick_right = .{ .stick = .{ .axis = c.SDL_GAMEPAD_AXIS_RIGHTX, .positive = true } },
});

comptime {
    // A gamepad's buttons fill the joystick's, one for one.
    std.debug.assert(std.enums.values(GamepadButton).len == JoystickState.max_buttons);
}

/// The gamepad axes the game reads: the left stick as X and Y, and the right stick's horizontal
/// axis as the twist, each with its role, whose settings reverse it and set its dead zone.
const gamepad_axes = [_]struct { Axis, c.SDL_GamepadAxis, Layout.Role }{
    .{ .x, c.SDL_GAMEPAD_AXIS_LEFTX, .x },
    .{ .y, c.SDL_GAMEPAD_AXIS_LEFTY, .y },
    .{ .rz, c.SDL_GAMEPAD_AXIS_RIGHTX, .twist },
};

/// The engine's name for `role`.
fn roleOf(role: Layout.Role) input.AxisRole {
    return @fromBackingInt(@intCast(@backingInt(role)));
}

/// An open controller, used by the game as its joystick.
pub const Controller = struct {
    handle: Handle,
    /// The axis layout of a plain joystick. A gamepad reads `gamepad_axes`, and its layout gives
    /// only the reversed axes and the dead zones.
    layout: Layout,
    /// The axis ranges and dead zone the game set.
    ranges: std.EnumArray(Axis, ?[2]i32) = .initFill(null),
    dead_zone: u16 = input.default_dead_zone,
    /// The motors' speeds last sent, low then high, and when (`SDL_GetTicks`).
    rumbled: [2]u16 = .{ 0, 0 },
    rumbled_at: u64 = 0,

    /// How long a rumble runs unless another follows, so that the motors stop soon after the game
    /// stops turning them, as when it pauses.
    const rumble_ms = 100;
    /// How often the motors' speeds are sent at most, while they turn, which spares a wireless
    /// controller a report every frame.
    const rumble_every_ms = 40;

    pub const Handle = union(enum) {
        joystick: *c.SDL_Joystick,
        gamepad: Gamepad,
    };

    /// A gamepad, and the joystick SDL reads it through, taken once as it opens.
    pub const Gamepad = struct {
        pad: *c.SDL_Gamepad,
        joystick: *c.SDL_Joystick,
    };

    /// Opens `found` as the stick, alone, applying `setup`'s throttle and twist, and its reversed
    /// throttle, to a plain joystick.
    pub fn open(found: Found, setup: Setup) Error!Controller {
        return openAs(found, setup, .{ .stick = .{} });
    }

    /// Opens `found` to play `part` in a lineup (`Layout.arrange`). A gamepad is always opened as a
    /// gamepad.
    pub fn openAs(found: Found, setup: Setup, part: Part) Error!Controller {
        switch (found.kind) {
            .gamepad => {
                const gamepad = c.SDL_OpenGamepad(found.id) orelse return fail("SDL_OpenGamepad");
                const plain = c.SDL_GetGamepadJoystick(gamepad) orelse {
                    c.SDL_CloseGamepad(gamepad);
                    return fail("SDL_GetGamepadJoystick");
                };
                return .{ .handle = .{ .gamepad = .{ .pad = gamepad, .joystick = plain } }, .layout = .{ .inverted = setup.inverted, .dead_zones = setup.dead_zones } };
            },
            .joystick => {
                const plain = c.SDL_OpenJoystick(found.id) orelse return fail("SDL_OpenJoystick");
                const axes: u8 = @intCast(@min(axisCount(plain), std.math.maxInt(u8)));
                return .{ .handle = .{ .joystick = plain }, .layout = .arrange(part, axes, found.sdl_type, setup) };
            },
        }
    }

    pub fn close(controller: *Controller) void {
        switch (controller.handle) {
            .joystick => |plain| c.SDL_CloseJoystick(plain),
            .gamepad => |gamepad| c.SDL_CloseGamepad(gamepad.pad),
        }
    }

    /// The underlying SDL joystick (gamepads have one too).
    pub fn sdlJoystick(controller: Controller) *c.SDL_Joystick {
        return switch (controller.handle) {
            .joystick => |plain| plain,
            .gamepad => |gamepad| gamepad.joystick,
        };
    }

    pub fn id(controller: Controller) c.SDL_JoystickID {
        return c.SDL_GetJoystickID(controller.sdlJoystick());
    }

    /// The controller as a joystick device for the game.
    pub fn device(controller: *Controller) input.JoystickDevice {
        return .{ .context = controller, .vtable = &.{
            .capabilities = capabilities,
            .setRange = setRange,
            .setDeadZone = setDeadZone,
            .poll = poll,
            .rumble = rumble,
            .rawAxes = rawAxes,
        } };
    }

    fn capabilities(context: *anyopaque) input.JoystickDevice.Capabilities {
        const controller: *Controller = @ptrCast(@alignCast(context));
        const plain = controller.sdlJoystick();
        const name = c.SDL_GetJoystickName(plain);
        var found: input.JoystickDevice.Capabilities = .{
            .name = if (name != null) std.mem.span(name) else "",
            .axes = .empty,
            .buttons = JoystickState.max_buttons,
            .hats = 1,
            .kind = .gamepad,
            .rumbles = c.SDL_GetBooleanProperty(c.SDL_GetJoystickProperties(plain), c.SDL_PROP_JOYSTICK_CAP_RUMBLE_BOOLEAN, false),
        };
        switch (controller.handle) {
            .gamepad => for (gamepad_axes) |pair| found.axes.insert(pair[0]),
            .joystick => {
                for (controller.layout.sources()) |source| {
                    if (source[1] != null) found.axes.insert(source[0]);
                }
                found.buttons = @intCast(@min(buttonCount(plain), input.max_controller_buttons));
                found.hats = @intCast(@min(hatCount(plain), JoystickState.max_hats));
                found.kind = .joystick;
                for (std.enums.values(Layout.Role)) |role| {
                    if (controller.layout.axisFor(role)) |axis| found.roles.set(roleOf(role), .{ .axis = axis });
                }
            },
        }
        found.axis_count = controller.rawAxisCount();
        return found;
    }

    /// How many of its axes the CONTROLLER tab shows.
    fn rawAxisCount(controller: Controller) u8 {
        return @intCast(@min(axisCount(controller.sdlJoystick()), input.max_raw_axes));
    }

    /// Reads its axes as SDL reports them into the stick's place in `axes`.
    fn rawAxes(context: *anyopaque, axes: *input.RawAxes) void {
        const controller: *Controller = @ptrCast(@alignCast(context));
        controller.readRaw(&axes[0]);
    }

    fn readRaw(controller: Controller, into: *[input.max_raw_axes]i16) void {
        into.* = @splat(0);
        const plain = controller.sdlJoystick();
        for (into[0..controller.rawAxisCount()], 0..) |*value, index| value.* = c.SDL_GetJoystickAxis(plain, @intCast(index));
    }

    /// Turns the motors (`SDL_RumbleJoystick`): their speeds every `rumble_every_ms` at most while
    /// they turn, and a stop as soon as they are to stop.
    fn rumble(context: *anyopaque, motors: input.force.Motors) void {
        const controller: *Controller = @ptrCast(@alignCast(context));
        const speeds: [2]u16 = .{ motorSpeed(motors.low), motorSpeed(motors.high) };
        const now = c.SDL_GetTicks();
        const stopped = std.mem.allEqual(u16, &controller.rumbled, 0);
        if (std.mem.allEqual(u16, &speeds, 0)) {
            if (stopped) return;
        } else if (!stopped and now -% controller.rumbled_at < rumble_every_ms) return;
        controller.rumbled = speeds;
        controller.rumbled_at = now;
        _ = c.SDL_RumbleJoystick(controller.sdlJoystick(), speeds[0], speeds[1], rumble_ms);
    }

    fn setRange(context: *anyopaque, axis: Axis, min: i32, max: i32) void {
        const controller: *Controller = @ptrCast(@alignCast(context));
        controller.ranges.set(axis, .{ min, max });
    }

    fn setDeadZone(context: *anyopaque, zone: u16) void {
        const controller: *Controller = @ptrCast(@alignCast(context));
        controller.dead_zone = zone;
    }

    /// Reads the controller into `state`, and all its buttons into the stick's place in `presses`,
    /// up to `input.max_controller_buttons` where `state` holds 32.
    fn poll(context: *anyopaque, state: *JoystickState, presses: *input.Presses) error{Unplugged}!void {
        const controller: *Controller = @ptrCast(@alignCast(context));
        state.* = std.mem.zeroes(JoystickState);
        state.pov = @splat(JoystickState.centred);
        presses[0] = .empty;
        defer if (controller.handle == .gamepad) {
            presses[0] = state.buttonSet();
        };
        switch (controller.handle) {
            .joystick => |plain| {
                if (!c.SDL_JoystickConnected(plain)) return error.Unplugged;
                for (controller.layout.sources(), std.enums.values(Layout.Role)) |source, role| {
                    const index = source[1] orelse continue;
                    var raw = c.SDL_GetJoystickAxis(plain, index);
                    if (controller.layout.inverted.contains(role)) raw = ~raw;
                    controller.setAxis(state, source[0], raw, controller.layout.dead_zones.get(role) orelse controller.dead_zone);
                }
                const buttons = @min(buttonCount(plain), input.max_controller_buttons);
                for (0..buttons) |index| {
                    const down = c.SDL_GetJoystickButton(plain, @intCast(index));
                    presses[0].setValue(index, down);
                    if (index < state.buttons.len) state.buttons[index] = if (down) JoystickState.pressed else 0;
                }
                const hats = @min(hatCount(plain), JoystickState.max_hats);
                for (state.pov[0..hats], 0..) |*angle, index| {
                    angle.* = pov(@bitCast(c.SDL_GetJoystickHat(plain, @intCast(index))));
                }
            },
            .gamepad => |held| {
                const gamepad = held.pad;
                if (!c.SDL_GamepadConnected(gamepad)) return error.Unplugged;
                for (gamepad_axes) |each| {
                    var raw = c.SDL_GetGamepadAxis(gamepad, each[1]);
                    if (controller.layout.inverted.contains(each[2])) raw = ~raw;
                    controller.setAxis(state, each[0], raw, controller.layout.dead_zones.get(each[2]) orelse controller.dead_zone);
                }
                for (&state.buttons, 0..) |*button, index| {
                    const down = switch (sources.get(@fromBackingInt(@intCast(index)))) {
                        .button => |which| c.SDL_GetGamepadButton(gamepad, which),
                        .trigger => |which| c.SDL_GetGamepadAxis(gamepad, which) >= trigger_press,
                        .stick => |stick| pushed: {
                            const value = c.SDL_GetGamepadAxis(gamepad, stick.axis);
                            break :pushed if (stick.positive) value >= stick_press else value <= -stick_press;
                        },
                    };
                    button.* = if (down) JoystickState.pressed else 0;
                }
                state.pov[0] = pov(.{
                    .up = c.SDL_GetGamepadButton(gamepad, c.SDL_GAMEPAD_BUTTON_DPAD_UP),
                    .right = c.SDL_GetGamepadButton(gamepad, c.SDL_GAMEPAD_BUTTON_DPAD_RIGHT),
                    .down = c.SDL_GetGamepadButton(gamepad, c.SDL_GAMEPAD_BUTTON_DPAD_DOWN),
                    .left = c.SDL_GetGamepadButton(gamepad, c.SDL_GAMEPAD_BUTTON_DPAD_LEFT),
                });
            },
        }
    }

    /// Stores an axis's raw value in the state, scaled to the range the game set. Axes without a
    /// range stay at zero; the game doesn't read them.
    fn setAxis(controller: *Controller, state: *JoystickState, which: Axis, raw: i16, zone: u16) void {
        const range = controller.ranges.get(which) orelse return;
        state.axis(which).* = scale(raw, range, zone);
    }
};

/// **Improvement:** the controllers of a lineup (`Lineup`), open and read by the game as one
/// joystick. The stick gives everything as it does alone: its buttons and hats, the rumble, and
/// X, Y, the throttle and the twist, each unless another controller gives it. The game sets the
/// ranges and the dead zone on every controller of the rig. The rig also reads the buttons of each
/// other controller. When the stick, or a controller that gives an axis, is disconnected, the rig
/// reads as unplugged, and the driver builds a new one from the controllers left. Without this, a
/// throttle's axis would read 0 until then, which the game takes as full throttle. Another
/// controller that is disconnected only reads as no buttons down until then.
pub const Rig = struct {
    stick: Controller,
    others: [max_named]Controller = undefined,
    count: u8 = 0,
    /// The lineup the rig was opened from (`holds`).
    asked: Lineup,
    /// The lineup as it opened: the others that opened, in the same places as in `others`, with
    /// the names their buttons go by and their entries for `Controllers`.
    lineup: Lineup,
    /// The axes that other controllers give in place of the stick, or that the stick leaves to
    /// the keys (`Lineup.throttle_gone`, `Lineup.keepKeys`).
    gives: Gives = .{},
    /// Each other controller's device name, and what `capabilities` reports of it.
    devices: [max_named]input.ControllerName = undefined,
    reported: [max_named]input.JoystickDevice.Capabilities.Other = undefined,
    /// The name `Controllers` gives the stick, or empty for JOY.
    stick_name: input.ControllerName = .{},

    /// Opens the controllers of `lineup`. Another controller that fails to open is left out, with
    /// a warning in the log, and the stick gives its axes if it has them.
    pub fn open(lineup: Lineup, setup: Setup) Error!Rig {
        return openWith(lineup, setup, Controller.openAs);
    }

    /// `open`, opening each controller with `openAs`, which the tests replace.
    fn openWith(lineup: Lineup, setup: Setup, comptime openAs: fn (Found, Setup, Part) Error!Controller) Error!Rig {
        var rig: Rig = .{ .stick = undefined, .asked = lineup, .lineup = lineup, .stick_name = .of(lineup.stick_alias orelse "") };
        rig.lineup.count = 0;
        inline for (comptime std.enums.values(Layout.Role)) |role| @field(rig.lineup, @tagName(role)) = null;
        errdefer for (rig.list()) |*other| other.close();
        for (lineup.list()) |*other| {
            const part = lineup.partOf(other.found.id).?;
            rig.others[rig.count] = openAs(other.found, setup, part) catch |err| {
                log.warn("{s}, read as {s}, can't be opened: {s}", .{ other.found.name, other.alias(), @errorName(err) });
                continue;
            };
            inline for (comptime std.enums.values(Layout.Role)) |role| {
                if (@field(part.other, @tagName(role))) @field(rig.lineup, @tagName(role)) = rig.count;
            }
            rig.lineup.others[rig.count] = other.*;
            rig.lineup.count += 1;
            rig.devices[rig.count] = .of(other.found.name);
            rig.count += 1;
        }
        rig.gives = rig.lineup.othersGive();
        rig.stick = try openAs(lineup.stick, setup, .{ .stick = rig.gives });
        return rig;
    }

    pub fn close(rig: *Rig) void {
        rig.stick.close();
        for (rig.list()) |*other| other.close();
    }

    /// The controllers read together with the stick.
    pub fn list(rig: *Rig) []Controller {
        return rig.others[0..rig.count];
    }

    /// Whether the rig was opened from the controllers of `lineup`, in its order. A controller
    /// that failed to open counts, so that the rig isn't opened again at each connection.
    pub fn holds(rig: *const Rig, lineup: Lineup) bool {
        if (rig.asked.stick.id != lineup.stick.id or rig.asked.count != lineup.count) return false;
        for (rig.asked.list(), lineup.list()) |asked, other| {
            if (asked.found.id != other.found.id) return false;
        }
        return true;
    }

    /// The rig as a joystick device for the game.
    pub fn device(rig: *Rig) input.JoystickDevice {
        return .{ .context = rig, .vtable = &.{
            .capabilities = capabilities,
            .setRange = setRange,
            .setDeadZone = setDeadZone,
            .poll = poll,
            .rumble = rumble,
            .rawAxes = rawAxes,
        } };
    }

    /// The stick's capabilities, with the Z axis and the twist that other controllers give, and
    /// the other controllers, whose buttons the bindings can name.
    fn capabilities(context: *anyopaque) input.JoystickDevice.Capabilities {
        const rig: *Rig = @ptrCast(@alignCast(context));
        var found = rig.stick.device().capabilities();
        for (rig.list(), 0..) |*other, index| {
            for (other.layout.sources()) |source| {
                if (source[1] != null) found.axes.insert(source[0]);
            }
            const named = &rig.lineup.others[index];
            rig.reported[index] = .{
                .name = named.alias(),
                .device = rig.devices[index].slice(),
                .spec = named.spec.slice(),
                .buttons = other.device().capabilities().buttons,
            };
        }
        found.others = rig.reported[0..rig.count];
        found.stick_name = rig.stick_name.slice();
        for (rig.list(), 0..) |*other, index| {
            rig.reported[index].axes = other.rawAxisCount();
            const controller: u8 = @intCast(index + 1);
            for (std.enums.values(Layout.Role)) |role| {
                if (other.layout.axisFor(role)) |axis| found.roles.set(roleOf(role), .{ .controller = controller, .axis = axis });
            }
        }
        return found;
    }

    /// Reads every controller's axes as SDL reports them, the stick's first.
    fn rawAxes(context: *anyopaque, axes: *input.RawAxes) void {
        const rig: *Rig = @ptrCast(@alignCast(context));
        axes.* = input.no_raw_axes;
        rig.stick.readRaw(&axes[0]);
        for (rig.list(), axes[1..][0..rig.count]) |*other, *into| other.readRaw(into);
    }

    fn setRange(context: *anyopaque, axis: Axis, min: i32, max: i32) void {
        const rig: *Rig = @ptrCast(@alignCast(context));
        rig.stick.device().setRange(axis, min, max);
        for (rig.list()) |*other| other.device().setRange(axis, min, max);
    }

    fn setDeadZone(context: *anyopaque, zone: u16) void {
        const rig: *Rig = @ptrCast(@alignCast(context));
        rig.stick.device().setDeadZone(zone);
        for (rig.list()) |*other| other.device().setDeadZone(zone);
    }

    /// Reads the stick, then each other controller: its buttons into its place in `presses`, and
    /// the axes it gives. It fails once the stick, or a controller that gives an axis, is
    /// unplugged, so that a lost throttle never stays at full throttle. Another controller that is
    /// unplugged reads as nothing pressed, and the stick keeps working until the controllers are
    /// opened again.
    fn poll(context: *anyopaque, state: *JoystickState, presses: *input.Presses) error{Unplugged}!void {
        const rig: *Rig = @ptrCast(@alignCast(context));
        presses.* = input.no_presses;
        try rig.stick.device().poll(state, presses);
        for (rig.list(), presses[1..][0..rig.count]) |*other, *buttons| {
            var read: JoystickState = undefined;
            var own = input.no_presses;
            other.device().poll(&read, &own) catch |err| {
                for (other.layout.sources()) |source| {
                    if (source[1] != null) return err;
                }
                continue;
            };
            buttons.* = own[0];
            for (other.layout.sources()) |source| {
                if (source[1] != null) state.axis(source[0]).* = read.axis(source[0]).*;
            }
        }
    }

    fn rumble(context: *anyopaque, motors: input.force.Motors) void {
        const rig: *Rig = @ptrCast(@alignCast(context));
        rig.stick.device().rumble(motors);
    }
};

test scale {
    // The center, the dead zone and both ends, for a stick's range and a throttle's.
    try std.testing.expectEqual(0, scale(0, .{ -1000, 1000 }, 1000));
    try std.testing.expectEqual(0, scale(3000, .{ -1000, 1000 }, 1000));
    try std.testing.expectEqual(1000, scale(32767, .{ -1000, 1000 }, 1000));
    try std.testing.expectEqual(-1000, scale(-32768, .{ -1000, 1000 }, 1000));
    try std.testing.expectEqual(500, scale(0, .{ 0, 1000 }, 1000));
    try std.testing.expectEqual(1000, scale(32767, .{ 0, 1000 }, 1000));
    try std.testing.expectEqual(0, scale(-32768, .{ 0, 1000 }, 1000));
    // Outside the dead zone the remaining travel covers the range: halfway there reads as half.
    try std.testing.expectEqual(500, scale(18022, .{ -1000, 1000 }, 1000));
    // Without a dead zone the mapping is linear; with a 100% dead zone the axis never moves.
    try std.testing.expectEqual(100, scale(3277, .{ -1000, 1000 }, 0));
    try std.testing.expectEqual(0, scale(32767, .{ -1000, 1000 }, 10000));
}

test pov {
    try std.testing.expectEqual(JoystickState.centred, pov(.{}));
    try std.testing.expectEqual(0, pov(.{ .up = true }));
    try std.testing.expectEqual(4500, pov(.{ .up = true, .right = true }));
    try std.testing.expectEqual(9000, pov(.{ .right = true }));
    try std.testing.expectEqual(18000, pov(.{ .down = true }));
    try std.testing.expectEqual(22500, pov(.{ .down = true, .left = true }));
    try std.testing.expectEqual(27000, pov(.{ .left = true }));
    try std.testing.expectEqual(31500, pov(.{ .left = true, .up = true }));
    // Opposite directions cancel out.
    try std.testing.expectEqual(JoystickState.centred, pov(.{ .up = true, .down = true }));
    try std.testing.expectEqual(9000, pov(.{ .up = true, .down = true, .right = true }));
    // SDL's hat constants use the same bits.
    try std.testing.expectEqual(27000, pov(@bitCast(@as(u8, c.SDL_HAT_LEFT))));
    try std.testing.expectEqual(4500, pov(@bitCast(@as(u8, c.SDL_HAT_RIGHTUP))));
}

test Layout {
    const unknown = c.SDL_JOYSTICK_TYPE_UNKNOWN;
    try std.testing.expectEqual(Layout{ .x = 0, .y = 1 }, Layout.guess(2, unknown));
    try std.testing.expectEqual(Layout{ .x = 0, .y = 1, .throttle = 2 }, Layout.guess(3, unknown));
    try std.testing.expectEqual(Layout{ .x = 0, .y = 1, .twist = 2, .throttle = 3 }, Layout.guess(4, unknown));
    try std.testing.expectEqual(Layout{ .x = 0, .y = 1, .throttle = 2, .twist = 3 }, Layout.guess(5, unknown));
    try std.testing.expectEqual(Layout{ .x = 0, .y = 1, .throttle = 2, .twist = 5 }, Layout.guess(7, unknown));
    try std.testing.expectEqual(Layout{ .throttle = 0 }, Layout.guess(3, c.SDL_JOYSTICK_TYPE_THROTTLE));
    // `starlancer.ini` can move or remove the throttle and twist, within the joystick's axes.
    const stick = Layout.guess(4, unknown);
    try std.testing.expectEqual(Layout{ .x = 0, .y = 1, .twist = 3, .throttle = 2 }, stick.with(4, .{ .axis = 2 }, .{ .axis = 3 }));
    try std.testing.expectEqual(Layout{ .x = 0, .y = 1, .twist = 2 }, stick.with(4, .none, .guess));
    try std.testing.expectEqual(Layout{ .x = 0, .y = 1, .twist = 2 }, stick.with(4, .{ .axis = 9 }, .guess));
}

test "an inverted throttle" {
    // `~` reverses the raw value: -32768 and 32767 swap, and the center stays the same.
    try std.testing.expectEqual(1000, scale(~@as(i16, -32768), .{ 0, 1000 }, 1000));
    try std.testing.expectEqual(0, scale(~@as(i16, 32767), .{ 0, 1000 }, 1000));
    try std.testing.expectEqual(500, scale(~@as(i16, 0), .{ 0, 1000 }, 1000));
}

test Choice {
    try std.testing.expectEqual(Choice.guess, Choice.parse(null));
    try std.testing.expectEqual(Choice.guess, Choice.parse(""));
    try std.testing.expectEqual(Choice.none, Choice.parse("-1"));
    try std.testing.expectEqual(Choice{ .axis = 3 }, Choice.parse(" 3 "));
    // A named controller, with an axis or without, and JOY for the stick.
    const pedals = Choice.parse("PEDALS 2");
    try std.testing.expectEqualStrings("PEDALS", pedals.named.alias);
    try std.testing.expectEqual(2, pedals.named.axis.?);
    const box = Choice.parse("Left Box");
    try std.testing.expectEqualStrings("Left Box", box.named.alias);
    try std.testing.expectEqual(null, box.named.axis);
    try std.testing.expectEqual(Choice{ .axis = 4 }, Choice.parse("joy 4"));
    try std.testing.expectEqual(Choice.guess, Choice.parse("JOY"));
    // A tab separates the name and the number too.
    const tabbed = Choice.parse("THROTTLE\t1");
    try std.testing.expectEqualStrings("THROTTLE", tabbed.named.alias);
    try std.testing.expectEqual(1, tabbed.named.axis.?);
    // An axis that no controller has reads as none, after a name or alone.
    try std.testing.expectEqual(Choice.none, Choice.parse("THROTTLE 300"));
    try std.testing.expectEqual(Choice.none, Choice.parse("PEDALS -2"));
    try std.testing.expectEqual(Choice.none, Choice.parse("300"));
}

test choose {
    const pad: Found = .{ .id = 1, .name = "Xbox Wireless Controller", .kind = .gamepad, .sdl_type = c.SDL_JOYSTICK_TYPE_GAMEPAD, .vendor = 0x045E, .product = 0x0B13 };
    const throttle: Found = .{ .id = 2, .name = "TWCS Throttle", .kind = .joystick, .sdl_type = c.SDL_JOYSTICK_TYPE_THROTTLE, .vendor = 0x044F, .product = 0xB687 };
    const stick: Found = .{ .id = 3, .name = "T.16000M", .kind = .joystick, .sdl_type = c.SDL_JOYSTICK_TYPE_FLIGHT_STICK, .vendor = 0x044F, .product = 0xB10A };
    // A stick is preferred over a gamepad, and a standalone throttle is only used on its own.
    try std.testing.expectEqual(3, choose(&.{ pad, throttle, stick }, null).?.id);
    try std.testing.expectEqual(1, choose(&.{ throttle, pad }, null).?.id);
    try std.testing.expectEqual(2, choose(&.{throttle}, null).?.id);
    try std.testing.expectEqual(null, choose(&.{}, null));
    // `Joystick` in `starlancer.ini` selects by name.
    try std.testing.expectEqual(1, choose(&.{ pad, stick }, "xbox").?.id);
    try std.testing.expectEqual(3, choose(&.{ pad, stick }, "nothing like it").?.id);
    // A preference that matches nothing is reported, and an empty one counts as none.
    try std.testing.expect(unmatched(&.{ pad, stick }, "nothing like it"));
    try std.testing.expect(!unmatched(&.{ pad, stick }, "XBOX"));
    try std.testing.expect(!unmatched(&.{ pad, stick }, ""));
    try std.testing.expect(!unmatched(&.{ pad, stick }, null));
}

test Lineup {
    const pad: Found = .{ .id = 1, .name = "Xbox Wireless Controller", .kind = .gamepad, .sdl_type = c.SDL_JOYSTICK_TYPE_GAMEPAD, .vendor = 0x045E, .product = 0x0B13 };
    const throttle: Found = .{ .id = 2, .name = "TWCS Throttle", .kind = .joystick, .sdl_type = c.SDL_JOYSTICK_TYPE_THROTTLE, .vendor = 0x044F, .product = 0xB687 };
    const stick: Found = .{ .id = 3, .name = "T.16000M", .kind = .joystick, .sdl_type = c.SDL_JOYSTICK_TYPE_FLIGHT_STICK, .vendor = 0x044F, .product = 0xB10A };
    const pedals: Found = .{ .id = 4, .name = "T-Rudder", .kind = .joystick, .sdl_type = c.SDL_JOYSTICK_TYPE_UNKNOWN, .vendor = 0x044F, .product = 0xB679 };
    const box: Found = .{ .id = 5, .name = "Button Box", .kind = .joystick, .sdl_type = c.SDL_JOYSTICK_TYPE_UNKNOWN, .vendor = 0x1209, .product = 0x0002, .serial = "B1" };
    const all = [_]Found{ pad, throttle, stick, pedals, box };

    // A throttle SDL knows joins the stick on its own, as THROTTLE, and gives the throttle.
    var setup: Setup = .{};
    var lineup = Lineup.choose(&all, &setup).?;
    try std.testing.expectEqual(3, lineup.stick.id);
    try std.testing.expectEqual(3, lineup.list().len);
    try std.testing.expectEqualStrings("THROTTLE", lineup.list()[0].alias());
    try std.testing.expectEqual(0, lineup.throttle.?);
    try std.testing.expectEqual(Gives{ .throttle = true }, lineup.othersGive());
    // The other joysticks join for their buttons alone, by a word of their names, with what
    // Controllers should hold to name them.
    try std.testing.expectEqualStrings("T-RUDDER", lineup.list()[1].alias());
    try std.testing.expectEqualStrings("T-Rudder", lineup.list()[1].spec.slice());
    try std.testing.expectEqualStrings("BOX", lineup.list()[2].alias());
    try std.testing.expectEqualStrings("Button Box, serial B1", lineup.list()[2].spec.slice());
    try std.testing.expectEqual(Part{ .other = .{} }, lineup.partOf(5).?);
    try std.testing.expectEqualStrings("TWCS Throttle", lineup.list()[0].spec.slice());
    // A throttle axis set on the stick keeps it there.
    setup.throttle = .{ .axis = 3 };
    lineup = Lineup.choose(&all, &setup).?;
    try std.testing.expectEqual(3, lineup.list().len);
    try std.testing.expectEqual(null, lineup.throttle);
    try std.testing.expectEqualStrings("TWCS Throttle", lineup.list()[0].spec.slice());

    // Identical controllers without serial numbers are told apart by #n, and their names by a
    // number.
    const left: Found = .{ .id = 7, .name = "Cougar MFD", .kind = .joystick, .sdl_type = c.SDL_JOYSTICK_TYPE_UNKNOWN, .vendor = 0x044F, .product = 0xB351 };
    const right: Found = .{ .id = 8, .name = "Cougar MFD", .kind = .joystick, .sdl_type = c.SDL_JOYSTICK_TYPE_UNKNOWN, .vendor = 0x044F, .product = 0xB351 };
    lineup = Lineup.choose(&.{ stick, left, right }, &Setup{}).?;
    try std.testing.expectEqualStrings("COUGAR", lineup.list()[0].alias());
    try std.testing.expectEqualStrings("Cougar MFD", lineup.list()[0].spec.slice());
    try std.testing.expectEqualStrings("COUGAR2", lineup.list()[1].alias());
    try std.testing.expectEqualStrings("Cougar MFD #2", lineup.list()[1].spec.slice());
    // The spec names the same controller again.
    try std.testing.expectEqual(8, Named.parse("COUGAR2", lineup.list()[1].spec.slice()).find(&.{ stick, left, right }).?.id);
    // A modifier's name isn't one, as SHIFT 3 reads as a key.
    const shifter: Found = .{ .id = 10, .name = "Gear Shift", .kind = .joystick, .sdl_type = c.SDL_JOYSTICK_TYPE_UNKNOWN, .vendor = 0x1209, .product = 0x0002 };
    lineup = Lineup.choose(&.{ stick, shifter }, &Setup{}).?;
    try std.testing.expectEqualStrings("GEAR", lineup.list()[0].alias());

    // Every named controller joins, in the order of `Controllers`; the axes come from their names.
    setup = .read(.{ .text =
        \\[JoyConfig]
        \\TwistAxis=PEDALS
        \\[Controllers]
        \\BOX=box, serial b1
        \\PEDALS=Rudder
        \\GONE=Nothing like it
        \\
    });
    lineup = Lineup.choose(&all, &setup).?;
    try std.testing.expectEqual(3, lineup.stick.id);
    try std.testing.expectEqual(3, lineup.list().len);
    try std.testing.expectEqualStrings("BOX", lineup.list()[0].alias());
    try std.testing.expectEqualStrings("PEDALS", lineup.list()[1].alias());
    try std.testing.expectEqualStrings("THROTTLE", lineup.list()[2].alias());
    try std.testing.expectEqual(1, lineup.twist.?);
    try std.testing.expectEqual(2, lineup.throttle.?);
    try std.testing.expect(lineup.unmatched.isSet(2) and !lineup.unmatched.isSet(0));
    try std.testing.expectEqual(Part{ .other = .{ .twist = true } }, lineup.partOf(4).?);
    try std.testing.expectEqual(Part{ .other = .{} }, lineup.partOf(5).?);
    try std.testing.expectEqual(Part{ .stick = .{ .throttle = true, .twist = true } }, lineup.partOf(3).?);
    try std.testing.expectEqual(null, lineup.partOf(1));

    // X and Y can come from another controller too, which then gives only them; the stick keeps
    // the rest.
    setup = .read(.{ .text = "[JoyConfig]\nXAxis=BOX 1\nYAxis=4\n[Controllers]\nBOX=Button Box\n" });
    lineup = Lineup.choose(&all, &setup).?;
    try std.testing.expectEqual(3, lineup.stick.id);
    const box_place = lineup.indexOf(5).?;
    try std.testing.expectEqual(box_place, lineup.x.?);
    try std.testing.expectEqual(null, lineup.y);
    try std.testing.expectEqual(Part{ .other = .{ .x = true } }, lineup.partOf(5).?);
    try std.testing.expectEqual(Layout{ .x = 1 }, Layout.arrange(lineup.partOf(5).?, 3, c.SDL_JOYSTICK_TYPE_UNKNOWN, setup));
    try std.testing.expectEqual(Layout{ .y = 4, .twist = 3 }, Layout.arrange(lineup.partOf(3).?, 5, c.SDL_JOYSTICK_TYPE_UNKNOWN, setup));

    // An axis taken from a name that isn't connected is reported.
    setup = .read(.{ .text = "[JoyConfig]\nThrottleAxis=TQ 1\n[Controllers]\nTQ=Nothing like it\n" });
    lineup = Lineup.choose(&all, &setup).?;
    try std.testing.expect(lineup.throttle_missing);
    try std.testing.expectEqual(null, lineup.throttle);

    // `ThrottleAxis=THROTTLE 1` takes another axis of a throttle that SDL knows.
    setup = .read(.{ .text = "[JoyConfig]\nThrottleAxis=THROTTLE 1\n" });
    lineup = Lineup.choose(&all, &setup).?;
    try std.testing.expectEqualStrings("THROTTLE", lineup.list()[lineup.throttle.?].alias());
    try std.testing.expect(!lineup.throttle_missing);

    // Named pedals never become the stick, unless `Joystick` names them: with nothing else that
    // isn't named, there is no stick.
    setup = .read(.{ .text = "[Controllers]\nPEDALS=Rudder\n" });
    try std.testing.expectEqual(4, Lineup.choose(&.{ pedals, pad }, &Setup{}).?.stick.id);
    try std.testing.expectEqual(1, Lineup.choose(&.{ pedals, pad }, &setup).?.stick.id);
    try std.testing.expectEqual(null, Lineup.choose(&.{pedals}, &setup));
    try std.testing.expectEqual(2, Lineup.choose(&.{ pedals, throttle }, &setup).?.stick.id);
    try std.testing.expectEqual(3, Lineup.choose(&.{ pedals, stick }, &setup).?.stick.id);
    setup.preference = "rudder";
    try std.testing.expectEqual(4, Lineup.choose(&.{ pedals, stick }, &setup).?.stick.id);

    // Nor does a named controller that TwistAxis takes its axis from, whatever its name.
    const crosswind: Found = .{ .id = 11, .name = "MFG Crosswind V2", .kind = .joystick, .sdl_type = c.SDL_JOYSTICK_TYPE_UNKNOWN, .vendor = 0x16D0, .product = 0x0A38 };
    const twisting = Setup.read(.{ .text = "[JoyConfig]\nTwistAxis=PEDALS\n[Controllers]\nPEDALS=Crosswind\n" });
    try std.testing.expectEqual(null, Lineup.choose(&.{crosswind}, &twisting));
    try std.testing.expectEqual(3, Lineup.choose(&.{ crosswind, stick }, &twisting).?.stick.id);

    // A controller with two names is read under the first; a throttle that SDL knows doesn't
    // take the name THROTTLE from the controller that `Controllers` gives it, and joins for its
    // buttons alone, under another name.
    setup = .read(.{ .text = "[Controllers]\nTHROTTLE=Button Box\nMFD1=Rudder\nMFD2=Rudder\n" });
    lineup = Lineup.choose(&all, &setup).?;
    try std.testing.expectEqual(3, lineup.list().len);
    try std.testing.expectEqualStrings("THROTTLE", lineup.list()[0].alias());
    try std.testing.expectEqualStrings("MFD1", lineup.list()[1].alias());
    try std.testing.expectEqualStrings("THROTTLE2", lineup.list()[2].alias());
    try std.testing.expectEqual(2, lineup.indexOf(throttle.id));
    try std.testing.expectEqual(null, lineup.throttle);

    // A gamepad that `Controllers` names isn't read with the stick.
    setup = .read(.{ .text = "[JoyConfig]\nThrottleAxis=PAD 2\n[Controllers]\nPAD=Xbox\n" });
    lineup = Lineup.choose(&all, &setup).?;
    try std.testing.expectEqual(3, lineup.stick.id);
    try std.testing.expect(lineup.unmatched.isSet(0) and lineup.throttle_missing);

    // Once a throttle that gave the speed is gone, the stick's own throttle stays unread.
    lineup = Lineup.choose(&.{ stick, pedals }, &Setup{}).?;
    lineup.keepKeys(true);
    try std.testing.expect(lineup.throttle_gone);
    try std.testing.expectEqual(Part{ .stick = .{ .throttle = true } }, lineup.partOf(3).?);
    try std.testing.expectEqual(null, Layout.arrange(lineup.partOf(3).?, 4, c.SDL_JOYSTICK_TYPE_FLIGHT_STICK, .{}).throttle);
    lineup.keepKeys(false);
    try std.testing.expectEqual(3, Layout.arrange(lineup.partOf(3).?, 4, c.SDL_JOYSTICK_TYPE_FLIGHT_STICK, .{}).throttle.?);
    // It isn't kept once a throttle is back, or for a throttle used as the stick.
    lineup = Lineup.choose(&all, &Setup{}).?;
    lineup.keepKeys(true);
    try std.testing.expect(!lineup.throttle_gone);
    lineup = Lineup.choose(&.{throttle}, &Setup{}).?;
    lineup.keepKeys(true);
    try std.testing.expect(!lineup.throttle_gone);

    // A gamepad, and a throttle alone, are read alone.
    setup = .read(.{ .text = "[Controllers]\nPEDALS=Rudder\n" });
    lineup = Lineup.choose(&.{ pad, throttle, pedals }, &setup).?;
    try std.testing.expectEqual(1, lineup.stick.id);
    try std.testing.expectEqual(0, lineup.list().len);
    lineup = Lineup.choose(&.{throttle}, &Setup{}).?;
    try std.testing.expectEqual(2, lineup.stick.id);
    try std.testing.expectEqual(0, lineup.list().len);
    try std.testing.expectEqual(null, Lineup.choose(&.{}, &Setup{}));

    // Naming the stick in Controllers gives its buttons a name, and keeps it the stick, before a
    // throttle; the stick isn't one of the others.
    const named = Setup.read(.{ .text =
        \\[Controllers]
        \\VKB=T.16000
        \\THROTTLE=TWCS
    });
    lineup = Lineup.choose(&.{ throttle, stick }, &named).?;
    try std.testing.expectEqual(3, lineup.stick.id);
    // So it does next to named pedals.
    const with_pedals = Setup.read(.{ .text = "[Controllers]\nPEDALS=Rudder\nVKB=T.16000\n" });
    try std.testing.expectEqual(3, Lineup.choose(&.{ pedals, stick }, &with_pedals).?.stick.id);
    // Some throttles aren't known to SDL as throttles: the one ThrottleAxis takes an axis from
    // isn't the stick either.
    const plain_throttle: Found = .{ .id = 6, .name = "TWCS Throttle", .kind = .joystick, .sdl_type = c.SDL_JOYSTICK_TYPE_UNKNOWN, .vendor = 0x044F, .product = 0xB687 };
    var with_axis = named;
    with_axis.throttle = .parse("THROTTLE 2");
    try std.testing.expectEqual(3, Lineup.choose(&.{ plain_throttle, stick }, &with_axis).?.stick.id);

    // With nothing named, a throttle that only its name tells apart isn't the stick, and
    // ThrottleAxis finds it by the name its buttons go by.
    const vkb: Found = .{ .id = 9, .name = "VKB-Sim Gladiator NXT R", .kind = .joystick, .sdl_type = c.SDL_JOYSTICK_TYPE_UNKNOWN, .vendor = 0x231D, .product = 0x0200 };
    const axis_only = Setup.read(.{ .text = "[JoyConfig]\nThrottleAxis=THROTTLE 2\n" });
    lineup = Lineup.choose(&.{ plain_throttle, vkb }, &axis_only).?;
    try std.testing.expectEqual(9, lineup.stick.id);
    try std.testing.expectEqualStrings("THROTTLE", lineup.list()[0].alias());
    try std.testing.expectEqual(0, lineup.throttle.?);
    try std.testing.expect(!lineup.throttle_missing);
    // Without ThrottleAxis, it gives the throttle as a throttle SDL knows does.
    lineup = Lineup.choose(&.{ plain_throttle, vkb }, &Setup{}).?;
    try std.testing.expectEqual(9, lineup.stick.id);
    try std.testing.expectEqual(0, lineup.throttle.?);
    lineup = Lineup.choose(&.{ throttle, stick }, &named).?;
    try std.testing.expectEqualStrings("VKB", lineup.stick_alias.?);
    try std.testing.expectEqual(1, lineup.list().len);
    try std.testing.expectEqualStrings("THROTTLE", lineup.list()[0].alias());
    try std.testing.expectEqual(null, Lineup.choose(&.{ throttle, stick }, &setup).?.stick_alias);
}

test "Layout.arrange" {
    const flight_stick = c.SDL_JOYSTICK_TYPE_FLIGHT_STICK;
    const unknown = c.SDL_JOYSTICK_TYPE_UNKNOWN;
    // Alone, a stick with four axes keeps its own throttle and twist.
    try std.testing.expectEqual(Layout{ .x = 0, .y = 1, .twist = 2, .throttle = 3 }, Layout.arrange(.{ .stick = .{} }, 4, flight_stick, .{}));
    // With a throttle and pedals, it gives only X and Y; so it does when the settings name them.
    try std.testing.expectEqual(Layout{ .x = 0, .y = 1 }, Layout.arrange(.{ .stick = .{ .throttle = true, .twist = true } }, 4, flight_stick, .{}));
    const named: Setup = .{ .throttle = .{ .named = .{ .alias = "THROTTLE" } }, .twist = .{ .named = .{ .alias = "PEDALS", .axis = 1 } } };
    try std.testing.expectEqual(Layout{ .x = 0, .y = 1 }, Layout.arrange(.{ .stick = .{} }, 4, flight_stick, named));
    // A throttle's first axis, reversed by `ThrottleInvert`, or the one its name gives.
    try std.testing.expectEqual(Layout{ .throttle = 0, .inverted = .initOne(.throttle) }, Layout.arrange(.{ .other = .{ .throttle = true } }, 5, c.SDL_JOYSTICK_TYPE_THROTTLE, .{ .inverted = .initMany(&.{ .throttle, .x }) }));
    try std.testing.expectEqual(Layout{ .throttle = 2 }, Layout.arrange(.{ .other = .{ .throttle = true } }, 5, unknown, .{ .throttle = .{ .named = .{ .alias = "T", .axis = 2 } } }));
    try std.testing.expectEqual(Layout{}, Layout.arrange(.{ .other = .{ .throttle = true } }, 2, unknown, .{ .throttle = .{ .named = .{ .alias = "T", .axis = 2 } } }));
    // Pedals with toe brakes give the third axis, pedals with fewer axes the first.
    try std.testing.expectEqual(Layout{ .twist = 2 }, Layout.arrange(.{ .other = .{ .twist = true } }, 3, unknown, .{}));
    try std.testing.expectEqual(Layout{ .twist = 0 }, Layout.arrange(.{ .other = .{ .twist = true } }, 2, unknown, .{}));
    try std.testing.expectEqual(Layout{ .twist = 0 }, Layout.arrange(.{ .other = .{ .twist = true } }, 1, unknown, .{}));
    try std.testing.expectEqual(Layout{ .twist = 1 }, Layout.arrange(.{ .other = .{ .twist = true } }, 3, unknown, named));
    // A controller that gives no axis reads none.
    try std.testing.expectEqual(Layout{}, Layout.arrange(.{ .other = .{} }, 6, unknown, named));
    // X named on a controller that isn't in the lineup keeps the stick's X; one that is in the
    // lineup takes it.
    const x_elsewhere: Setup = .{ .x = .{ .named = .{ .alias = "THROTTLE", .axis = 7 } } };
    try std.testing.expectEqual(Layout{ .x = 0, .y = 1, .twist = 2, .throttle = 3 }, Layout.arrange(.{ .stick = .{} }, 4, flight_stick, x_elsewhere));
    try std.testing.expectEqual(Layout{ .y = 1, .twist = 2, .throttle = 3 }, Layout.arrange(.{ .stick = .{ .x = true } }, 4, flight_stick, x_elsewhere));
    // X chosen on the HOTAS's guessed throttle takes it from the automatic throttle; a throttle
    // chosen there too keeps it.
    try std.testing.expectEqual(Layout{ .x = 2, .y = 1, .twist = 5 }, Layout.arrange(.{ .stick = .{} }, 6, unknown, .{ .x = .{ .axis = 2 } }));
    try std.testing.expectEqual(Layout{ .x = 2, .y = 1, .throttle = 2, .twist = 5 }, Layout.arrange(.{ .stick = .{} }, 6, unknown, .{ .x = .{ .axis = 2 }, .throttle = .{ .axis = 2 } }));
    // A throttle chosen on axis 0 takes it from the automatic X.
    try std.testing.expectEqual(Layout{ .y = 1, .throttle = 0, .twist = 5 }, Layout.arrange(.{ .stick = .{} }, 6, unknown, .{ .throttle = .{ .axis = 0 } }));
}

/// Initializes SDL's joystick support for the tests; null if the system doesn't support it.
fn testInit() ?void {
    init(.tool) catch return null;
}

/// Creates a virtual SDL controller for the tests: a joystick of `sdl_type` with the given numbers
/// of axes, buttons and hats, or, with the masks, a gamepad with those controls.
fn attachVirtual(sdl_type: c.SDL_JoystickType, axes: u16, buttons: u16, hats: u16, masks: ?[2]u32) !c.SDL_JoystickID {
    var desc = std.mem.zeroes(c.SDL_VirtualJoystickDesc);
    desc.version = @sizeOf(c.SDL_VirtualJoystickDesc);
    desc.type = @intCast(sdl_type);
    desc.naxes = axes;
    desc.nbuttons = buttons;
    desc.nhats = hats;
    desc.name = "OpenReliant Test Controller";
    if (masks) |both| {
        desc.button_mask = both[0];
        desc.axis_mask = both[1];
    }
    const id = c.SDL_AttachVirtualJoystick(&desc);
    if (id == 0) return fail("SDL_AttachVirtualJoystick");
    return id;
}

test "reading a flight stick" {
    testInit() orelse return error.SkipZigTest;
    defer deinit();
    const id = try attachVirtual(c.SDL_JOYSTICK_TYPE_FLIGHT_STICK, 4, 12, 1, null);
    defer _ = c.SDL_DetachVirtualJoystick(id);

    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const found = choose(try attached(arena_state.allocator()), "OpenReliant Test").?;
    try std.testing.expectEqual(input.JoystickDevice.Kind.joystick, found.kind);
    var controller: Controller = try .open(found, .{});
    defer controller.close();
    var joystick: input.Joystick = .{};
    joystick.open(controller.device(), input.default_dead_zone);
    // Four axes: X, Y, the twist, and the throttle last.
    try std.testing.expect(joystick.axes.x and joystick.axes.y and joystick.axes.z and joystick.axes.rz);
    try std.testing.expectEqual(12, joystick.buttons);
    try std.testing.expectEqual(1, joystick.hats);

    const virtual = controller.sdlJoystick();
    _ = c.SDL_SetJoystickVirtualAxis(virtual, 0, 32767);
    _ = c.SDL_SetJoystickVirtualAxis(virtual, 1, -32768);
    _ = c.SDL_SetJoystickVirtualAxis(virtual, 2, 1000);
    _ = c.SDL_SetJoystickVirtualAxis(virtual, 3, -32768);
    _ = c.SDL_SetJoystickVirtualButton(virtual, 0, true);
    _ = c.SDL_SetJoystickVirtualButton(virtual, 11, true);
    _ = c.SDL_SetJoystickVirtualHat(virtual, 0, c.SDL_HAT_LEFT);
    update();
    joystick.read();
    const state = joystick.state;
    try std.testing.expectEqual(1000, state.x);
    try std.testing.expectEqual(-1000, state.y);
    // The twist is inside the dead zone; the throttle is pulled all the way back.
    try std.testing.expectEqual(0, state.rz);
    try std.testing.expectEqual(0, state.z);
    try std.testing.expectEqual(JoystickState.pressed, state.buttons[0]);
    try std.testing.expectEqual(JoystickState.pressed, state.buttons[11]);
    try std.testing.expectEqual(0, state.buttons[1]);
    try std.testing.expectEqual(27000, state.pov[0]);
    try std.testing.expectEqual(JoystickState.centred, state.pov[1]);

    // Once disconnected, it reads as idle.
    _ = c.SDL_DetachVirtualJoystick(id);
    update();
    joystick.read();
    try std.testing.expectEqual(null, joystick.device);
}

test "reading a stick, a throttle and pedals together" {
    testInit() orelse return error.SkipZigTest;
    defer deinit();
    const Model = struct { name: [:0]const u8, sdl_type: c.SDL_JoystickType, axes: u16, buttons: u16 };
    const models = [_]Model{
        .{ .name = "OpenReliant Test Stick", .sdl_type = c.SDL_JOYSTICK_TYPE_FLIGHT_STICK, .axes = 4, .buttons = 16 },
        .{ .name = "OpenReliant Test Throttle", .sdl_type = c.SDL_JOYSTICK_TYPE_THROTTLE, .axes = 5, .buttons = 14 },
        .{ .name = "OpenReliant Test Pedals", .sdl_type = c.SDL_JOYSTICK_TYPE_UNKNOWN, .axes = 3, .buttons = 0 },
        .{ .name = "OpenReliant Test Box", .sdl_type = c.SDL_JOYSTICK_TYPE_UNKNOWN, .axes = 0, .buttons = 8 },
    };
    var ids: [models.len]c.SDL_JoystickID = undefined;
    for (models, &ids) |model, *id| {
        var desc = std.mem.zeroes(c.SDL_VirtualJoystickDesc);
        desc.version = @sizeOf(c.SDL_VirtualJoystickDesc);
        desc.type = @intCast(model.sdl_type);
        desc.naxes = model.axes;
        desc.nbuttons = model.buttons;
        desc.name = model.name;
        id.* = c.SDL_AttachVirtualJoystick(&desc);
        try std.testing.expect(id.* != 0);
    }
    defer for (ids) |id| {
        _ = c.SDL_DetachVirtualJoystick(id);
    };

    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const setup: Setup = .read(.{ .text =
        \\[JoyConfig]
        \\Joystick=OpenReliant Test Stick
        \\TwistAxis=PEDALS
        \\ThrottleAxis=THROTTLE
        \\[Controllers]
        \\PEDALS=OpenReliant Test Pedals
        \\THROTTLE=OpenReliant Test Throttle
        \\
    });
    const lineup = Lineup.choose(try attached(arena_state.allocator()), &setup).?;
    try std.testing.expectEqual(ids[0], lineup.stick.id);
    try std.testing.expectEqual(ids[2], lineup.list()[0].found.id);
    try std.testing.expectEqual(ids[1], lineup.list()[1].found.id);
    try std.testing.expectEqual(1, lineup.throttle.?);
    try std.testing.expectEqual(0, lineup.twist.?);
    var rig: Rig = try .open(lineup, setup);
    defer rig.close();
    try std.testing.expect(rig.holds(lineup));
    try std.testing.expect(!rig.holds(.{ .stick = lineup.stick }));

    var joystick: input.Joystick = .{};
    joystick.open(rig.device(), input.default_dead_zone);
    // The game sees one joystick: the stick's buttons, with the throttle and the twist.
    try std.testing.expect(joystick.axes.x and joystick.axes.y and joystick.axes.z and joystick.axes.rz);
    try std.testing.expectEqual(16, joystick.buttons);
    try std.testing.expectEqualStrings("OpenReliant Test Stick", joystick.name);

    const stick = rig.stick.sdlJoystick();
    const pedals = rig.list()[0].sdlJoystick();
    const throttle = rig.list()[1].sdlJoystick();
    _ = c.SDL_SetJoystickVirtualAxis(stick, 0, 32767);
    // The stick's own twist and throttle are left alone.
    _ = c.SDL_SetJoystickVirtualAxis(stick, 2, -32768);
    _ = c.SDL_SetJoystickVirtualAxis(stick, 3, 32767);
    _ = c.SDL_SetJoystickVirtualAxis(throttle, 0, -32768);
    _ = c.SDL_SetJoystickVirtualAxis(pedals, 2, 32767);
    _ = c.SDL_SetJoystickVirtualButton(stick, 3, true);
    update();
    joystick.read();
    try std.testing.expectEqual(1000, joystick.state.x);
    // The throttle pushed forward: full throttle, and the rudder pushed right.
    try std.testing.expectEqual(0, joystick.state.z);
    try std.testing.expectEqual(1000, joystick.state.rz);
    try std.testing.expect(joystick.down(3));
    // The throttle's buttons are read too, by its name, as controller 2.
    try std.testing.expectEqualStrings("THROTTLE", joystick.otherName(2).?);
    try std.testing.expectEqual(14, joystick.buttonCount(2));
    _ = c.SDL_SetJoystickVirtualButton(throttle, 4, true);
    update();
    joystick.read();
    try std.testing.expect(joystick.held(.{ .controller = 2, .number = 4 }));
    try std.testing.expect(!joystick.held(.{ .number = 4 }));

    _ = c.SDL_SetJoystickVirtualAxis(throttle, 0, 32767);
    update();
    joystick.read();
    try std.testing.expectEqual(1000, joystick.state.z);

    // A controller that only gives buttons, once disconnected, has none down, and the stick goes
    // on working.
    const box: u16 = for (rig.list(), 1..) |*other, controller| {
        if (other.id() == ids[3]) break @intCast(controller);
    } else return error.TestUnexpectedResult;
    _ = c.SDL_SetJoystickVirtualButton(rig.list()[box - 1].sdlJoystick(), 2, true);
    update();
    joystick.read();
    try std.testing.expect(joystick.held(.{ .controller = box, .number = 2 }));
    _ = c.SDL_DetachVirtualJoystick(ids[3]);
    update();
    joystick.read();
    try std.testing.expect(joystick.device != null);
    try std.testing.expectEqual(1000, joystick.state.x);
    try std.testing.expect(!joystick.held(.{ .controller = box, .number = 2 }));

    // Once the throttle is disconnected, the joystick reads as unplugged, so that the driver can
    // build a rig without it: its axis never reads as full throttle.
    _ = c.SDL_DetachVirtualJoystick(ids[1]);
    update();
    joystick.read();
    try std.testing.expectEqual(null, joystick.device);
    try std.testing.expectEqual(0, joystick.state.x);
}

test "a throttle that the stick can do without" {
    testInit() orelse return error.SkipZigTest;
    defer deinit();
    const stick_id = try attachVirtual(c.SDL_JOYSTICK_TYPE_FLIGHT_STICK, 4, 12, 1, null);
    defer _ = c.SDL_DetachVirtualJoystick(stick_id);
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const found = try attached(arena_state.allocator());
    const stick = for (found) |each| {
        if (each.id == stick_id) break each;
    } else return error.TestUnexpectedResult;
    // A rig of the stick alone reads as the stick alone did.
    var rig: Rig = try .open(.{ .stick = stick }, .{});
    defer rig.close();
    var joystick: input.Joystick = .{};
    joystick.open(rig.device(), input.default_dead_zone);
    try std.testing.expect(joystick.axes.z and joystick.axes.rz);
    _ = c.SDL_SetJoystickVirtualAxis(rig.stick.sdlJoystick(), 3, 32767);
    update();
    joystick.read();
    try std.testing.expectEqual(1000, joystick.state.z);
}

test "a named throttle that can't be opened" {
    testInit() orelse return error.SkipZigTest;
    defer deinit();
    const stick_id = try attachVirtual(c.SDL_JOYSTICK_TYPE_FLIGHT_STICK, 4, 12, 1, null);
    defer _ = c.SDL_DetachVirtualJoystick(stick_id);
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const found = try attached(arena_state.allocator());
    const stick = for (found) |each| {
        if (each.id == stick_id) break each;
    } else return error.TestUnexpectedResult;
    // A throttle that fails to open.
    const gone: Found = .{ .id = stick_id +% 1000, .name = "TWCS Throttle", .kind = .joystick, .sdl_type = c.SDL_JOYSTICK_TYPE_THROTTLE, .vendor = 0x044F, .product = 0xB687 };
    const setup: Setup = .{};
    const lineup = Lineup.choose(&.{ stick, gone }, &setup).?;
    try std.testing.expectEqual(0, lineup.throttle.?);
    const opener = struct {
        fn openAs(found_one: Found, with: Setup, part: Part) Error!Controller {
            if (found_one.sdl_type == c.SDL_JOYSTICK_TYPE_THROTTLE) return error.Sdl;
            return Controller.openAs(found_one, with, part);
        }
    };
    var rig: Rig = try .openWith(lineup, setup, opener.openAs);
    defer rig.close();
    // The rig still holds the lineup it was opened from, so that it isn't opened again at each
    // connection; the throttle is left out of what it reads, and the stick gives its own.
    try std.testing.expect(rig.holds(lineup));
    try std.testing.expectEqual(0, rig.count);
    try std.testing.expectEqual(0, rig.lineup.list().len);
    try std.testing.expectEqual(null, rig.lineup.throttle);
    try std.testing.expectEqual(Gives{}, rig.gives);
    try std.testing.expectEqual(3, rig.stick.layout.throttle.?);
}

test "reading a gamepad" {
    testInit() orelse return error.SkipZigTest;
    defer deinit();
    const all_buttons: u32 = (1 << c.SDL_GAMEPAD_BUTTON_COUNT) - 1;
    const all_axes: u32 = (1 << c.SDL_GAMEPAD_AXIS_COUNT) - 1;
    const id = try attachVirtual(c.SDL_JOYSTICK_TYPE_GAMEPAD, c.SDL_GAMEPAD_AXIS_COUNT, c.SDL_GAMEPAD_BUTTON_COUNT, 0, .{ all_buttons, all_axes });
    defer _ = c.SDL_DetachVirtualJoystick(id);

    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const found = choose(try attached(arena_state.allocator()), "OpenReliant Test").?;
    try std.testing.expectEqual(input.JoystickDevice.Kind.gamepad, found.kind);
    var controller: Controller = try .open(found, .{});
    defer controller.close();
    var joystick: input.Joystick = .{};
    joystick.open(controller.device(), input.default_dead_zone);
    try std.testing.expectEqual(input.JoystickDevice.Kind.gamepad, joystick.kind);
    try std.testing.expect(joystick.axes.x and joystick.axes.y and joystick.axes.rz and !joystick.axes.z);

    const virtual = controller.sdlJoystick();
    try std.testing.expectEqual(c.SDL_GetGamepadJoystick(controller.handle.gamepad.pad), virtual);
    try std.testing.expectEqual(found.id, controller.id());
    _ = c.SDL_SetJoystickVirtualAxis(virtual, c.SDL_GAMEPAD_AXIS_LEFTX, -32768);
    _ = c.SDL_SetJoystickVirtualAxis(virtual, c.SDL_GAMEPAD_AXIS_RIGHTX, 32767);
    _ = c.SDL_SetJoystickVirtualAxis(virtual, c.SDL_GAMEPAD_AXIS_RIGHTY, -32768);
    _ = c.SDL_SetJoystickVirtualAxis(virtual, c.SDL_GAMEPAD_AXIS_RIGHT_TRIGGER, 32767);
    _ = c.SDL_SetJoystickVirtualAxis(virtual, c.SDL_GAMEPAD_AXIS_LEFT_TRIGGER, -32768);
    _ = c.SDL_SetJoystickVirtualButton(virtual, c.SDL_GAMEPAD_BUTTON_SOUTH, true);
    _ = c.SDL_SetJoystickVirtualButton(virtual, c.SDL_GAMEPAD_BUTTON_DPAD_DOWN, true);
    update();
    joystick.read();
    const state = joystick.state;
    try std.testing.expectEqual(-1000, state.x);
    try std.testing.expectEqual(1000, state.rz);
    const button = struct {
        fn down(read: JoystickState, which: GamepadButton) bool {
            return read.buttons[@backingInt(which)] != 0;
        }
    }.down;
    try std.testing.expect(button(state, .south));
    try std.testing.expect(button(state, .right_trigger) and !button(state, .left_trigger));
    try std.testing.expect(button(state, .right_stick_up) and !button(state, .right_stick_down));
    try std.testing.expect(button(state, .right_stick_right));
    try std.testing.expectEqual(18000, state.pov[0]);

    // The settings of each axis apply as on a joystick: X reversed, and the twist inside a full
    // dead zone.
    var set_up: Controller = try .open(found, .{ .inverted = .initOne(.x), .dead_zones = .init(.{ .x = null, .y = null, .throttle = null, .twist = 10000 }) });
    defer set_up.close();
    var reversed: input.Joystick = .{};
    reversed.open(set_up.device(), input.default_dead_zone);
    reversed.read();
    try std.testing.expectEqual(1000, reversed.state.x);
    try std.testing.expectEqual(0, reversed.state.rz);
}

test "controllers of many kinds" {
    testInit() orelse return error.SkipZigTest;
    defer deinit();
    const all_buttons: u32 = (1 << c.SDL_GAMEPAD_BUTTON_COUNT) - 1;
    const all_axes: u32 = (1 << c.SDL_GAMEPAD_AXIS_COUNT) - 1;
    const Model = struct {
        name: [:0]const u8,
        sdl_type: c.SDL_JoystickType,
        vendor: u16,
        product: u16,
        axes: u16,
        buttons: u16,
        hats: u16,
        gamepad: bool = false,
        /// What the game should see: the kind of device, its axes, and its buttons and hats.
        kind: input.JoystickDevice.Kind,
        game_axes: []const Axis,
        game_buttons: u8,
        game_hats: u8,
    };
    const models = [_]Model{
        .{ .name = "Xbox 360 Controller", .sdl_type = c.SDL_JOYSTICK_TYPE_GAMEPAD, .vendor = 0x045E, .product = 0x028E, .axes = c.SDL_GAMEPAD_AXIS_COUNT, .buttons = c.SDL_GAMEPAD_BUTTON_COUNT, .hats = 0, .gamepad = true, .kind = .gamepad, .game_axes = &.{ .x, .y, .rz }, .game_buttons = 32, .game_hats = 1 },
        .{ .name = "DualSense Wireless Controller", .sdl_type = c.SDL_JOYSTICK_TYPE_GAMEPAD, .vendor = 0x054C, .product = 0x0CE6, .axes = c.SDL_GAMEPAD_AXIS_COUNT, .buttons = c.SDL_GAMEPAD_BUTTON_COUNT, .hats = 0, .gamepad = true, .kind = .gamepad, .game_axes = &.{ .x, .y, .rz }, .game_buttons = 32, .game_hats = 1 },
        .{ .name = "Logitech Extreme 3D Pro", .sdl_type = c.SDL_JOYSTICK_TYPE_FLIGHT_STICK, .vendor = 0x046D, .product = 0xC215, .axes = 4, .buttons = 12, .hats = 1, .kind = .joystick, .game_axes = &.{ .x, .y, .z, .rz }, .game_buttons = 12, .game_hats = 1 },
        .{ .name = "Saitek X52 Flight Control System", .sdl_type = c.SDL_JOYSTICK_TYPE_FLIGHT_STICK, .vendor = 0x06A3, .product = 0x0255, .axes = 7, .buttons = 39, .hats = 3, .kind = .joystick, .game_axes = &.{ .x, .y, .z, .rz }, .game_buttons = 39, .game_hats = 3 },
        .{ .name = "CH Products Fighterstick", .sdl_type = c.SDL_JOYSTICK_TYPE_UNKNOWN, .vendor = 0x068E, .product = 0x00F3, .axes = 3, .buttons = 8, .hats = 4, .kind = .joystick, .game_axes = &.{ .x, .y, .z }, .game_buttons = 8, .game_hats = 4 },
        .{ .name = "Gameport Adapter Stick", .sdl_type = c.SDL_JOYSTICK_TYPE_UNKNOWN, .vendor = 0x1209, .product = 0x0001, .axes = 2, .buttons = 4, .hats = 0, .kind = .joystick, .game_axes = &.{ .x, .y }, .game_buttons = 4, .game_hats = 0 },
        .{ .name = "TWCS Throttle", .sdl_type = c.SDL_JOYSTICK_TYPE_THROTTLE, .vendor = 0x044F, .product = 0xB687, .axes = 5, .buttons = 14, .hats = 1, .kind = .joystick, .game_axes = &.{.z}, .game_buttons = 14, .game_hats = 1 },
    };
    var ids: [models.len]c.SDL_JoystickID = undefined;
    for (models, &ids) |model, *id| {
        var desc = std.mem.zeroes(c.SDL_VirtualJoystickDesc);
        desc.version = @sizeOf(c.SDL_VirtualJoystickDesc);
        desc.type = @intCast(model.sdl_type);
        desc.vendor_id = model.vendor;
        desc.product_id = model.product;
        desc.naxes = model.axes;
        desc.nbuttons = model.buttons;
        desc.nhats = model.hats;
        desc.name = model.name;
        if (model.gamepad) {
            desc.button_mask = all_buttons;
            desc.axis_mask = all_axes;
        }
        id.* = c.SDL_AttachVirtualJoystick(&desc);
        try std.testing.expect(id.* != 0);
    }
    defer for (ids) |id| {
        _ = c.SDL_DetachVirtualJoystick(id);
    };

    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const found = try attached(arena_state.allocator());
    for (models, ids) |model, id| {
        const each = for (found) |candidate| {
            if (candidate.id == id) break candidate;
        } else return error.TestUnexpectedResult;
        try std.testing.expectEqual(model.kind, each.kind);
        var controller: Controller = try .open(each, .{});
        defer controller.close();
        var joystick: input.Joystick = .{};
        joystick.open(controller.device(), input.default_dead_zone);
        var axes: std.EnumSet(Axis) = .empty;
        inline for (@typeInfo(input.JoystickAxes).@"struct".field_names) |name| {
            if (@field(joystick.axes, name)) axes.insert(@field(Axis, name));
        }
        const expected: std.EnumSet(Axis) = .initMany(model.game_axes);
        if (!axes.eql(expected)) {
            std.debug.print("{s}: the game reads the wrong axes\n", .{model.name});
            return error.TestUnexpectedResult;
        }
        try std.testing.expectEqual(model.game_buttons, joystick.buttons);
        try std.testing.expectEqual(model.game_hats, joystick.hats);
    }
    // With all of them connected, the game uses the flight stick.
    var ours: std.ArrayList(Found) = .empty;
    for (found) |each| {
        for (ids) |id| {
            if (each.id == id) try ours.append(arena_state.allocator(), each);
        }
    }
    try std.testing.expectEqualStrings("Logitech Extreme 3D Pro", choose(ours.items, null).?.name);
}
