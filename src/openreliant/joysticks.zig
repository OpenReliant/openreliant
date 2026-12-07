//! `openreliant joysticks`: lists the connected joysticks and gamepads, shows which ones the game
//! will use (the stick, and a separate throttle and pedals) and, for joysticks, which axis is used
//! for what, and whether `starlancer.ini` chose it. With `--watch` it shows live input from the
//! selected controllers as the game sees it: the buttons
//! held by the numbers `JOY BUTTON` takes and, for a joystick, every axis by the number
//! `ThrottleAxis` and `TwistAxis` take, to help find them for `starlancer.ini`. On a terminal the
//! view is redrawn in place.

const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;

const openreliant = @import("openreliant");
const platform = @import("platform");
const help = @import("help.zig");
const install = @import("install.zig");
const joystick = platform.joystick;
const input = openreliant.engine.input;
const interface = openreliant.engine.game.interface;
const Profile = openreliant.engine.profile.Profile;
const settings_name = openreliant.engine.profile.settings_name;

pub const usage =
    \\usage: openreliant joysticks [<game-directory>] [--watch]
    \\  <game-directory>  the folder StarLancer is installed in, for the settings in its
    \\                    starlancer.ini; found as openreliant finds it by default
    \\  --watch           show live input from the controller the game uses, until Ctrl+C
    \\  -h, --help        show this page
    \\
;

pub const Options = struct {
    /// The game's folder as given; null to look for it (`install.findGame`).
    directory: ?[]const u8 = null,
    watch: bool = false,

    pub fn parse(args: []const [:0]const u8) error{Usage}!Options {
        var options: Options = .{};
        var directory: ?[]const u8 = null;
        for (args) |arg| {
            if (std.mem.eql(u8, arg, "--watch")) {
                options.watch = true;
            } else if (std.mem.startsWith(u8, arg, "-") or directory != null) {
                return error.Usage;
            } else {
                directory = arg;
            }
        }
        options.directory = directory;
        return options;
    }
};

/// Runs `openreliant joysticks` with the given arguments. Returns the exit code.
pub fn main(io: Io, arena: Allocator, args: []const [:0]const u8) !u8 {
    var out_buffer: [4096]u8 = undefined;
    var stdout: Io.File.Writer = .initStreaming(.stdout(), io, &out_buffer);
    const out = &stdout.interface;
    defer out.flush() catch {};
    if (help.asked(args)) {
        try out.writeAll(usage);
        return 0;
    }
    const options = Options.parse(args) catch {
        std.debug.print("{s}", .{usage});
        return 2;
    };
    const game_path = try install.gameFolder(io, arena, options.directory);
    const settings_file: Profile = settings: {
        var directory = Io.Dir.cwd().openDir(io, game_path, .{}) catch break :settings .empty;
        defer directory.close(io);
        break :settings .read(io, arena, directory);
    };
    const setup: joystick.Setup = .read(settings_file);
    try writeSettingsSource(out, game_path, settings_file);

    try joystick.init(.tool);
    defer joystick.deinit();
    const mappings = joystick.addMappings(try std.Io.Dir.path.joinZ(arena, &.{ game_path, joystick.mappings_name }));
    if (mappings > 0) try out.print("Read {d} gamepad {s} from {s}.\n", .{ mappings, if (mappings == 1) "mapping" else "mappings", joystick.mappings_name });
    joystick.update();
    const found = try joystick.attached(arena);
    if (found.len == 0) {
        try out.writeAll("No joystick or gamepad is attached.\n");
        return 1;
    }
    const asked = joystick.Lineup.choose(found, &setup) orelse {
        try out.print("Every attached controller is named in [{s}], and each is a throttle, pedals, or gives an axis to XAxis, YAxis, ThrottleAxis or TwistAxis, so none is used as the stick.\n", .{joystick.controllers_section});
        for (found, 1..) |each, number| {
            var controller = joystick.Controller.open(each, setup) catch {
                try out.print("{d}. {s}: can't be opened.\n", .{ number, each.name });
                continue;
            };
            defer controller.close();
            try describe(out, number, found, each, &controller, setup, null);
        }
        return 1;
    };
    const chosen = asked.stick;
    // The rig shows what the game reads: a controller that can't be opened is left out of it.
    var opened: ?joystick.Rig = joystick.Rig.open(asked, setup) catch null;
    defer if (opened) |*open| open.close();
    const lineup: *const joystick.Lineup = if (opened) |*open| &open.lineup else &asked;
    if (joystick.unmatched(found, setup.preference)) {
        try out.print("No controller's name contains \"{s}\" (Joystick in {s}), so the game uses {s}.\n", .{ setup.preference.?, settings_name, chosen.name });
    }
    for (setup.names(), 0..) |named, index| {
        if (lineup.unmatched.isSet(index)) try out.print("No attached controller matches {s} in [{s}].\n", .{ named.alias, joystick.controllers_section });
    }
    inline for (comptime std.enums.values(joystick.Layout.Role)) |role| {
        if (@field(lineup, @tagName(role) ++ "_missing")) try out.print("{s} takes its axis from {s}, which isn't attached or named in [{s}].\n", .{ joystick.settingOf(role), @field(setup, @tagName(role)).named.alias, joystick.controllers_section });
    }
    for (found, 1..) |each, number| {
        const part = lineup.partOf(each.id);
        var controller = joystick.Controller.openAs(each, setup, part orelse .{ .stick = .{} }) catch {
            try out.print("{d}. {s}: can't be opened.\n", .{ number, each.name });
            continue;
        };
        defer controller.close();
        try describe(out, number, found, each, &controller, setup, lineup);
    }
    try out.flush();
    if (!options.watch) return 0;

    const rig = if (opened) |*open| open else {
        try out.print("{s} can't be opened.\n", .{chosen.name});
        return 1;
    };
    var devices: input.Devices = .{};
    devices.joystick.open(rig.device(), interface.deadZone(settings_file));
    // On a terminal each view is drawn over the last; otherwise, as into a file, it follows it.
    const in_place = if (Io.File.stdout().enableAnsiEscapeCodes(io)) |_| true else |err| switch (err) {
        error.Canceled => return error.Canceled,
        error.NotTerminalDevice, error.Unexpected => false,
    };
    try out.print("\nShowing input from {s} as the game sees it. Press Ctrl+C to stop.\n\n", .{chosen.name});
    try out.flush();
    var last: [watch_size]u8 = undefined;
    var last_len: usize = 0;
    while (true) {
        joystick.update();
        devices.joystick.read();
        if (devices.joystick.device == null) {
            try out.writeAll("The controller was disconnected.\n");
            return 1;
        }
        // The axes of the stick and of each controller that gives an axis, under its name when
        // there is more than one.
        var readings: [1 + joystick.max_named][max_axes]i16 = undefined;
        var sections: [1 + joystick.max_named]Section = undefined;
        var shown: usize = 0;
        var parts: [1 + joystick.max_named]struct { *joystick.Controller, []const u8 } = undefined;
        parts[0] = .{ &rig.stick, chosen.name };
        var part_count: usize = 1;
        for (rig.list()) |*other| {
            if (other.layout.x == null and other.layout.y == null and other.layout.throttle == null and other.layout.twist == null) continue;
            const index = lineup.indexOf(other.id()) orelse continue;
            parts[part_count] = .{ other, lineup.list()[index].alias() };
            part_count += 1;
        }
        for (parts[0..part_count]) |part| {
            const controller = part[0];
            if (controller.handle != .joystick) continue;
            const plain = controller.sdlJoystick();
            const axes = @min(joystick.axisCount(plain), max_axes);
            for (readings[shown][0..axes], 0..) |*reading, index| reading.* = joystick.axisValue(plain, @intCast(index));
            sections[shown] = .{ .name = if (part_count > 1) part[1] else null, .readings = readings[shown][0..axes], .layout = controller.layout };
            shown += 1;
        }
        var view_buffer: [watch_size]u8 = undefined;
        var view: Io.Writer = .fixed(&view_buffer);
        // A view too long for the buffer is cut short.
        writeView(&view, devices.joystick, sections[0..shown]) catch {};
        const text = view.buffered();
        if (!std.mem.eql(u8, text, last[0..last_len])) {
            if (in_place) {
                try redraw(out, text, std.mem.count(u8, last[0..last_len], "\n"));
            } else {
                try out.print("{s}\n", .{text});
            }
            try out.flush();
            @memcpy(last[0..text.len], text);
            last_len = text.len;
        }
        try io.sleep(.fromMilliseconds(100), .awake);
    }
}

/// Room for what `--watch` shows at a time, and the axes it shows at most.
const watch_size = 2048;
const max_axes = 32;

/// The ANSI escape codes `redraw` uses: the cursor up a number of lines, and erasing the rest of
/// the line and the rest of the screen.
const cursor_up = "\x1b[{d}A";
const erase_line = "\x1b[K";
const erase_below = "\x1b[J";

/// The widest a line drawn in place gets, which a terminal of 80 columns holds: a line that wraps
/// would start each redraw a row lower.
const line_width = 79;

/// Draws `view` over the `drawn` lines above the cursor, which it leaves at the start of the line
/// after the view: each line cut to `line_width`, and what the last view leaves beyond a line, or
/// below the new one, erased.
fn redraw(out: *Io.Writer, view: []const u8, drawn: usize) Io.Writer.Error!void {
    if (drawn > 0) try out.print(cursor_up, .{drawn});
    var rest = view;
    while (std.mem.findScalar(u8, rest, '\n')) |end| {
        try out.print("{s}" ++ erase_line ++ "\n", .{rest[0..@min(end, line_width)]});
        rest = rest[end + 1 ..];
    }
    try out.writeAll(erase_below);
}

/// The axes of one joystick of the rig for `--watch`: their readings, and what the game uses them
/// for. `name` heads them when the game reads more than one controller.
const Section = struct {
    name: ?[]const u8 = null,
    readings: []const i16,
    layout: joystick.Layout,
};

/// What `--watch` shows at a time, a line each: the state as the game reads it, the buttons held,
/// and each axis of the rig's joysticks (none for a gamepad).
fn writeView(out: *Io.Writer, read: input.Joystick, sections: []const Section) Io.Writer.Error!void {
    try writeState(out, read);
    try out.writeByte('\n');
    try writeButtons(out, &read);
    try out.writeByte('\n');
    for (sections) |section| {
        if (section.name) |name| try out.print("{s}:\n", .{name});
        for (section.readings, 0..) |reading, index| {
            try writeAxis(out, @intCast(index), reading, section.layout);
            try out.writeByte('\n');
        }
    }
}

/// Says which `starlancer.ini` the settings come from, or that `directory` has none, in which case
/// every controller setting is left to the automatic choice.
fn writeSettingsSource(out: *Io.Writer, directory: []const u8, settings_file: Profile) !void {
    if (settings_file.text.len > 0) {
        try out.print("Settings from {s}{c}{s}.\n", .{ directory, std.Io.Dir.path.sep, settings_name });
        return;
    }
    if (std.mem.eql(u8, directory, ".")) {
        try out.print("No {s} in the current folder, so its settings aren't used.\n", .{settings_name});
    } else {
        try out.print("No {s} in {s}, so its settings aren't used.\n", .{ settings_name, directory });
    }
    try out.writeAll("Name the folder the game is installed in: openreliant joysticks <game folder> [--watch]\n\n");
}

/// Prints a controller's entry in the list: its name and the part it plays for the game, its type
/// and serial number, its axis layout, and the settings that choose it and name it.
fn describe(out: *Io.Writer, number: usize, all: []const joystick.Found, found: joystick.Found, controller: *joystick.Controller, setup: joystick.Setup, lineup: ?*const joystick.Lineup) !void {
    const plain = controller.sdlJoystick();
    const part = if (lineup) |chosen| chosen.partOf(found.id) else null;
    const alias: ?[]const u8 = if (lineup) |chosen| alias: {
        if (chosen.indexOf(found.id)) |index| break :alias chosen.list()[index].alias();
        break :alias if (found.id == chosen.stick.id) chosen.stick_alias else null;
    } else null;
    try out.print("{d}. {s}", .{ number, found.name });
    if (part) |which| switch (which) {
        .stick => if (alias) |name| try out.print(" (used by the game, named {s})", .{name}) else try out.writeAll(" (used by the game)"),
        .other => try out.print(" (read as {s})", .{alias.?}),
    };
    try out.print("\n   {s}, USB ID {x:0>4}:{x:0>4}", .{ @tagName(found.kind), found.vendor, found.product });
    if (found.serial) |serial| try out.print(", serial {s}", .{serial});
    switch (controller.handle) {
        .gamepad => try out.writeAll(
            \\
            \\   Left stick: pitch and turn. Right stick: roll and speed. D-pad: look around.
            \\
        ),
        .joystick => {
            try count(out, joystick.axisCount(plain), "axis", "axes");
            try count(out, joystick.buttonCount(plain), "button", "buttons");
            try count(out, joystick.hatCount(plain), "hat", "hats");
            try out.writeAll("\n   ");
            try writeLayout(out, controller.layout, setup, part orelse .{ .stick = .{} }, if (lineup) |chosen| sourceNames(chosen) else .{});
            try out.writeAll("\n");
        },
    }
    // `Joystick=` picks the first controller whose name contains what it gives.
    try out.print("   To choose it: Joystick={s}\n", .{found.name});
    if (found.kind == .joystick) {
        try out.print("   To name it in [{s}]: {s}=", .{ joystick.controllers_section, alias orelse suggestedName(found) });
        try writeNamed(out, all, found);
        try out.writeAll("\n");
    }
}

/// The name that the list suggests for a controller that `Controllers` doesn't name.
fn suggestedName(found: joystick.Found) []const u8 {
    return if (joystick.isThrottle(found)) joystick.throttle_alias else "NAME";
}

/// How `Controllers` gives `found`, so that it finds it among the controllers in `all`
/// (`joystick.Named.of`).
fn writeNamed(out: *Io.Writer, all: []const joystick.Found, found: joystick.Found) !void {
    try out.print("{f}", .{joystick.Named.of(found, all)});
}

/// The names of the controllers that give an axis in place of the stick, named as
/// `joystick.Layout.Role` names it.
const SourceNames = struct {
    x: ?[]const u8 = null,
    y: ?[]const u8 = null,
    throttle: ?[]const u8 = null,
    twist: ?[]const u8 = null,
};

fn sourceNames(lineup: *const joystick.Lineup) SourceNames {
    var names: SourceNames = .{};
    inline for (comptime std.enums.values(joystick.Layout.Role)) |role| {
        if (@field(lineup, @tagName(role))) |index| @field(names, @tagName(role)) = lineup.list()[index].alias();
    }
    return names;
}

/// A joystick's axis for each of its uses, and for the throttle and the twist, whether it is the
/// automatic choice or the one `starlancer.ini` gives. Another controller shows only the axes it
/// gives, and the stick names the controllers that give its throttle and twist (`from`).
fn writeLayout(out: *Io.Writer, layout: joystick.Layout, setup: joystick.Setup, part: joystick.Part, from: SourceNames) !void {
    var written: usize = 0;
    for (std.enums.values(joystick.Layout.Role)) |which| {
        switch (part) {
            .stick => {},
            .other => |gives| switch (which) {
                inline else => |role| if (!@field(gives, @tagName(role))) continue,
            },
        }
        if (written > 0) try out.writeAll(", ");
        written += 1;
        try out.print("{s}: ", .{label(which)});
        if (part == .stick) {
            const source = switch (which) {
                inline else => |role| @field(from, @tagName(role)),
            };
            if (source) |name| {
                try out.print("from {s}", .{name});
                continue;
            }
        }
        if (layout.axisFor(which)) |axis| try out.print("axis {d}", .{axis}) else try out.writeAll("none");
        const choice = switch (which) {
            inline else => |role| @field(setup, @tagName(role)),
        };
        // X and Y are the first two axes unless a setting says otherwise, which needs no word.
        if ((which == .x or which == .y) and choice == .guess) continue;
        const automatic = switch (choice) {
            .guess => true,
            .named => |named| named.axis == null,
            else => false,
        };
        if (automatic) try out.writeAll(" (automatic)") else try out.print(" ({s})", .{joystick.settingOf(which)});
    }
    if (written == 0) try out.writeAll("no axis read");
}

/// What the list calls each use of an axis.
fn label(which: joystick.Layout.Role) []const u8 {
    return switch (which) {
        .x => "X",
        .y => "Y",
        .throttle => "throttle",
        .twist => "twist",
    };
}

/// A joystick's axis by its number, as `ThrottleAxis` and `TwistAxis` take it: its reading as a
/// whole percentage of its travel either way, which the axis's noise rarely moves, and what the
/// game reads it as.
fn writeAxis(out: *Io.Writer, index: u8, reading: i16, layout: joystick.Layout) Io.Writer.Error!void {
    const share = @divTrunc(@as(i32, reading) * 100, std.math.maxInt(i16));
    try out.print("Axis {d:>2}: {f}%", .{ index, padded(share, share_width) });
    if (layout.role(index)) |which| try out.print(" ({s})", .{label(which)});
}

fn count(out: *Io.Writer, how_many: u32, one: []const u8, many: []const u8) !void {
    try out.print(", {d} {s}", .{ how_many, if (how_many == 1) one else many });
}

/// The joystick's state as the game reads it, each value in a field as wide as its range, so that
/// the line keeps its shape as the values change.
fn writeState(out: *Io.Writer, read: input.Joystick) Io.Writer.Error!void {
    const values = read.state;
    try out.print("X {f}  Y {f}", .{ padded(values.x, value_width), padded(values.y, value_width) });
    if (read.axes.z) try out.print("  throttle {f}", .{padded(values.z, value_width)});
    if (read.axes.slider) try out.print("  slider {f}", .{padded(values.sliders[0], value_width)});
    if (read.axes.rz) try out.print("  twist {f}", .{padded(values.rz, value_width)});
    if (read.hats > 0) {
        if (values.hat(0)) |angle| {
            try out.print("  hat {d:>3}", .{angle / 100});
        } else {
            try out.writeAll("  hat   -");
        }
    }
}

/// The columns a value the game reads takes at most, from -1000 to 1000 (`input.Axis.range`), and
/// an axis's share of its travel, from -100 to 100.
const value_width = 5;
const share_width = 4;

/// A number right-aligned in `width` columns, for `{f}`: `{d:>5}` gives a signed number of zero or
/// more a plus sign.
const Padded = struct {
    value: i32,
    width: u8,

    pub fn format(number: Padded, out: *Io.Writer) Io.Writer.Error!void {
        var buffer: [11]u8 = undefined;
        const digits = buffer[0..std.fmt.printInt(&buffer, number.value, 10, .lower, .{})];
        try out.alignBuffer(digits, number.width, .right, ' ');
    }
};

fn padded(value: i32, width: u8) Padded {
    return .{ .value = value, .width = width };
}

/// The buttons held, by the numbers `JOY BUTTON` takes, with what each is on a gamepad, then those
/// of the other controllers, by the name their bindings take, as in `THROTTLE 5`.
fn writeButtons(out: *Io.Writer, read: *const input.Joystick) Io.Writer.Error!void {
    try out.writeAll("Buttons down:");
    var held: usize = 0;
    for (0..read.controllerCount()) |at| {
        const controller: u8 = @intCast(at);
        for (0..read.buttonCount(controller)) |index| {
            if (!read.held(.{ .controller = controller, .number = @intCast(index) })) continue;
            try out.writeAll(if (held > 0) ", " else " ");
            if (read.shownName(controller)) |name| try out.print("{s} ", .{name});
            try out.print("{d}", .{index});
            if (read.kind == .gamepad and index < input.JoystickState.max_buttons) {
                try out.print(" ({s})", .{buttonName(@fromBackingInt(@as(u5, @intCast(index))))});
            }
            held += 1;
        }
    }
    if (held == 0) try out.writeAll(" none");
}

/// What a gamepad's button is, by where it sits, as the controllers guide lists them.
fn buttonName(button: input.GamepadButton) []const u8 {
    return switch (button) {
        .south => "bottom face button",
        .east => "right face button",
        .west => "left face button",
        .north => "top face button",
        .back => "back",
        .guide => "guide",
        .start => "start",
        .left_stick => "left stick click",
        .right_stick => "right stick click",
        .left_shoulder => "left bumper",
        .right_shoulder => "right bumper",
        .dpad_up => "D-pad up",
        .dpad_down => "D-pad down",
        .dpad_left => "D-pad left",
        .dpad_right => "D-pad right",
        .misc1 => "capture or mute",
        .right_paddle1 => "right paddle 1",
        .left_paddle1 => "left paddle 1",
        .right_paddle2 => "right paddle 2",
        .left_paddle2 => "left paddle 2",
        .touchpad => "touchpad click",
        .misc2, .misc3, .misc4, .misc5, .misc6 => "extra button",
        .left_trigger => "left trigger",
        .right_trigger => "right trigger",
        .right_stick_up => "right stick up",
        .right_stick_down => "right stick down",
        .right_stick_left => "right stick left",
        .right_stick_right => "right stick right",
    };
}

test writeSettingsSource {
    var buffer: [512]u8 = undefined;
    var out: Io.Writer = .fixed(&buffer);
    try writeSettingsSource(&out, "StarLancer", .{ .text = "[JoyConfig]\r\nJoystick=SideWinder\r\n" });
    try std.testing.expectEqualStrings("Settings from StarLancer" ++ [1]u8{std.Io.Dir.path.sep} ++ "starlancer.ini.\n", out.buffered());
    // Without the file, it says how to name the game's folder.
    out = .fixed(&buffer);
    try writeSettingsSource(&out, ".", .empty);
    try std.testing.expect(std.mem.startsWith(u8, out.buffered(), "No starlancer.ini in the current folder"));
    try std.testing.expect(std.mem.find(u8, out.buffered(), "openreliant joysticks <game folder>") != null);
}

test Options {
    try std.testing.expectEqual(null, (try Options.parse(&.{})).directory);
    const given = try Options.parse(&.{ "game", "--watch" });
    try std.testing.expectEqualStrings("game", given.directory.?);
    try std.testing.expect(given.watch);
    try std.testing.expectError(error.Usage, Options.parse(&.{"--bogus"}));
    try std.testing.expectError(error.Usage, Options.parse(&.{ "a", "b" }));
}

test writeState {
    var read: input.Joystick = .{ .buttons = 12, .hats = 1 };
    read.axes.z = true;
    read.state.x = -1000;
    read.state.z = 250;
    read.state.pov = @splat(input.JoystickState.centred);
    read.state.pov[0] = 9000;
    var buffer: [256]u8 = undefined;
    var out: Io.Writer = .fixed(&buffer);
    try writeState(&out, read);
    try std.testing.expectEqualStrings("X -1000  Y     0  throttle   250  hat  90", out.buffered());
    // The line keeps its shape as the values change.
    read.state.x = 5;
    read.state.pov[0] = input.JoystickState.centred;
    out = .fixed(&buffer);
    try writeState(&out, read);
    try std.testing.expectEqualStrings("X     5  Y     0  throttle   250  hat   -", out.buffered());
}

test writeButtons {
    var buffer: [256]u8 = undefined;
    var out: Io.Writer = .fixed(&buffer);
    var read: input.Joystick = .{ .buttons = 68 };
    try writeButtons(&out, &read);
    try std.testing.expectEqualStrings("Buttons down: none", out.buffered());
    read.pressed[0].set(0);
    read.pressed[0].set(11);
    read.pressed[0].set(40);
    out = .fixed(&buffer);
    try writeButtons(&out, &read);
    try std.testing.expectEqualStrings("Buttons down: 0, 11, 40", out.buffered());
    // Another controller's buttons follow, by the name their bindings take.
    read.others[0] = .{ .name = .of("THROTTLE"), .buttons = 14 };
    read.other_count = 1;
    read.pressed[1].set(5);
    out = .fixed(&buffer);
    try writeButtons(&out, &read);
    try std.testing.expectEqualStrings("Buttons down: 0, 11, 40, THROTTLE 5", out.buffered());
    // A gamepad's buttons are named, the right stick's directions among them.
    read = .{ .buttons = input.JoystickState.max_buttons, .kind = .gamepad };
    read.pressed[0].set(@backingInt(input.GamepadButton.south));
    read.pressed[0].set(@backingInt(input.GamepadButton.right_stick_right));
    out = .fixed(&buffer);
    try writeButtons(&out, &read);
    try std.testing.expectEqualStrings("Buttons down: 0 (bottom face button), 31 (right stick right)", out.buffered());
}

test writeView {
    var buffer: [512]u8 = undefined;
    var out: Io.Writer = .fixed(&buffer);
    var read: input.Joystick = .{ .buttons = 12 };
    read.axes.z = true;
    read.axes.rz = true;
    read.state.x = 1000;
    read.state.rz = 1000;
    read.pressed[0].set(3);
    const layout: joystick.Layout = .{ .x = 0, .y = 1, .twist = 2, .throttle = 3 };
    try writeView(&out, read, &.{.{ .readings = &.{ 32767, 0, 32767, -32768, 5000 }, .layout = layout }});
    try std.testing.expectEqualStrings(
        \\X  1000  Y     0  throttle     0  twist  1000
        \\Buttons down: 3
        \\Axis  0:  100% (X)
        \\Axis  1:    0% (Y)
        \\Axis  2:  100% (twist)
        \\Axis  3: -100% (throttle)
        \\Axis  4:   15%
        \\
    , out.buffered());
    // With a separate throttle, each controller's axes come under its name.
    out = .fixed(&buffer);
    try writeView(&out, read, &.{
        .{ .name = "T.16000M", .readings = &.{ 32767, 0 }, .layout = .{ .x = 0, .y = 1 } },
        .{ .name = "TWCS Throttle", .readings = &.{-32768}, .layout = .{ .throttle = 0 } },
    });
    try std.testing.expectEqualStrings(
        \\X  1000  Y     0  throttle     0  twist  1000
        \\Buttons down: 3
        \\T.16000M:
        \\Axis  0:  100% (X)
        \\Axis  1:    0% (Y)
        \\TWCS Throttle:
        \\Axis  0: -100% (throttle)
        \\
    , out.buffered());
}

test redraw {
    var buffer: [256]u8 = undefined;
    var out: Io.Writer = .fixed(&buffer);
    // The first view is drawn where the cursor is.
    try redraw(&out, "X 0\nButtons down: none\n", 0);
    try std.testing.expectEqualStrings("X 0" ++ erase_line ++ "\nButtons down: none" ++ erase_line ++ "\n" ++ erase_below, out.buffered());
    // A later one goes back over the lines of the last, and a long line is cut.
    out = .fixed(&buffer);
    try redraw(&out, @as([100]u8, @splat('A')) ++ "\n", 2);
    try std.testing.expectEqualStrings("\x1b[2A" ++ @as([line_width]u8, @splat('A')) ++ erase_line ++ "\n" ++ erase_below, out.buffered());
}

test writeLayout {
    var buffer: [256]u8 = undefined;
    var out: Io.Writer = .fixed(&buffer);
    const layout: joystick.Layout = .{ .x = 0, .y = 1, .throttle = 2, .twist = 4 };
    try writeLayout(&out, layout, .{ .twist = .{ .axis = 4 } }, .{ .stick = .{} }, .{});
    try std.testing.expectEqualStrings("X: axis 0, Y: axis 1, throttle: axis 2 (automatic), twist: axis 4 (TwistAxis)", out.buffered());
    out = .fixed(&buffer);
    try writeLayout(&out, .{ .x = 0, .y = 1 }, .{ .throttle = .none }, .{ .stick = .{} }, .{});
    try std.testing.expectEqualStrings("X: axis 0, Y: axis 1, throttle: none (ThrottleAxis), twist: none (automatic)", out.buffered());
    // A separate throttle and pedals show only their axis.
    out = .fixed(&buffer);
    try writeLayout(&out, .{ .throttle = 0 }, .{}, .{ .other = .{ .throttle = true } }, .{});
    try std.testing.expectEqualStrings("throttle: axis 0 (automatic)", out.buffered());
    out = .fixed(&buffer);
    try writeLayout(&out, .{ .twist = 1 }, .{ .twist = .{ .named = .{ .alias = "PEDALS", .axis = 1 } } }, .{ .other = .{ .twist = true } }, .{});
    try std.testing.expectEqualStrings("twist: axis 1 (TwistAxis)", out.buffered());
    // A stick says which axes it leaves to them.
    out = .fixed(&buffer);
    try writeLayout(&out, .{ .x = 0, .y = 1 }, .{}, .{ .stick = .{ .throttle = true, .twist = true } }, .{ .throttle = "THROTTLE", .twist = "PEDALS" });
    try std.testing.expectEqualStrings("X: axis 0, Y: axis 1, throttle: from THROTTLE, twist: from PEDALS", out.buffered());
    // A controller that gives no axis says so.
    out = .fixed(&buffer);
    try writeLayout(&out, .{}, .{}, .{ .other = .{} }, .{});
    try std.testing.expectEqualStrings("no axis read", out.buffered());
}

test writeNamed {
    var buffer: [128]u8 = undefined;
    var out: Io.Writer = .fixed(&buffer);
    const left: joystick.Found = .{ .id = 1, .name = "Cougar MFD", .kind = .joystick, .sdl_type = 0, .vendor = 0x044F, .product = 0xB351 };
    const right: joystick.Found = .{ .id = 2, .name = "Cougar MFD", .kind = .joystick, .sdl_type = 0, .vendor = 0x044F, .product = 0xB351 };
    const box: joystick.Found = .{ .id = 3, .name = "Button Box", .kind = .joystick, .sdl_type = 0, .vendor = 0x1209, .product = 0x0002, .serial = "B1" };
    // The serial number when there is one, `#n` between identical controllers without one.
    try writeNamed(&out, &.{ left, right, box }, box);
    try std.testing.expectEqualStrings("Button Box, serial B1", out.buffered());
    out = .fixed(&buffer);
    try writeNamed(&out, &.{ left, right, box }, right);
    try std.testing.expectEqualStrings("Cougar MFD #2", out.buffered());
    out = .fixed(&buffer);
    try writeNamed(&out, &.{left}, left);
    try std.testing.expectEqualStrings("Cougar MFD", out.buffered());
    // The first one needs no number, and a longer name that contains this one counts, as the
    // game finds the controller by part of its name.
    out = .fixed(&buffer);
    try writeNamed(&out, &.{ left, right }, left);
    try std.testing.expectEqualStrings("Cougar MFD", out.buffered());
    const pro: joystick.Found = .{ .id = 4, .name = "Cougar MFD Pro", .kind = .joystick, .sdl_type = 0, .vendor = 0x044F, .product = 0xB352 };
    out = .fixed(&buffer);
    try writeNamed(&out, &.{ pro, left }, left);
    try std.testing.expectEqualStrings("Cougar MFD #2", out.buffered());
}

test writeAxis {
    var buffer: [256]u8 = undefined;
    var out: Io.Writer = .fixed(&buffer);
    const layout: joystick.Layout = .{ .x = 0, .y = 1, .throttle = 2, .twist = 12 };
    try writeAxis(&out, 2, 16384, layout);
    try std.testing.expectEqualStrings("Axis  2:   50% (throttle)", out.buffered());
    out = .fixed(&buffer);
    try writeAxis(&out, 12, -32768, layout);
    try std.testing.expectEqualStrings("Axis 12: -100% (twist)", out.buffered());
}
