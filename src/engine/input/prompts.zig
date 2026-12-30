//! Menu legends expose physical button positions so a mod can supply its own glyphs.
const std = @import("std");
const input = @import("../input.zig");
const nav = @import("navigation.zig");
const language = @import("../game/language.zig");

const Kind = enum {
    key,
    chord,
    mouse,
    button,
    axis,
    unbound,
    pub const script_name = "PromptKind";
};
pub const Prompt = struct {
    pub const script_name = "InputPrompt";

    family: nav.Family,
    kind: Kind,
    position: ?input.GamepadButton = null,
    label: [input.KeyNames.room * language.max_utf8_bytes + 16]u8 = @splat(0),

    pub fn text(prompt: *const Prompt) []const u8 {
        return std.mem.sliceTo(&prompt.label, 0);
    }

    fn of(family: nav.Family, kind: Kind, words: []const u8) Prompt {
        var result: Prompt = .{ .family = family, .kind = kind };
        @memcpy(result.label[0..words.len], words);
        return result;
    }
};

pub fn menu(devices: *const input.Devices, action: nav.Action) Prompt {
    const family = devices.navigation.family();
    if (family != .keyboard and family != .mouse) return controller(family, nav.position(devices.navigation.config, action));
    if (family == .mouse and action == .accept) return .of(.mouse, .mouse, "Click");
    return keyboard(devices, @backingInt(nav.keyOf(action)), .none);
}

fn gamepad(devices: *const input.Devices, binding: input.controls.Binding, family: nav.Family) Prompt {
    const button = binding.button orelse return .of(family, .unbound, "Unbound");
    if (button >= input.JoystickState.max_buttons or devices.joystick.kind != .gamepad) return .of(family, .unbound, "Unbound");
    return controller(family, @fromBackingInt(@intCast(button)));
}

/// The mapping screen shows both assignments even when the mouse or
/// keyboard has focus. A raw joystick button has no SDL gamepad position.
pub const BindingPrompts = struct {
    pub const script_name = "BindingPrompts";
    key: Prompt,
    pad: ?Prompt,
};

pub fn mapping(devices: *const input.Devices, binding: input.controls.Binding) BindingPrompts {
    const nav_state = &devices.navigation;
    const family = nav_state.config.family orelse if (nav_state.pad) |pad| pad.family else .generic;
    return .{
        .key = keyboard(devices, binding.key, binding.modifier),
        .pad = if (devices.joystick.kind == .gamepad) gamepad(devices, binding, family) else null,
    };
}

fn keyboard(devices: *const input.Devices, key: u16, modifier: input.ControlBinding.Modifier) Prompt {
    const none: Prompt = .of(.keyboard, .unbound, "Unbound");
    if (key == 0 or key > std.math.maxInt(u8)) return none;
    var buffer: [input.KeyNames.room * language.max_utf8_bytes]u8 = undefined;
    const label = language.decode(&buffer, devices.key_names.ofBound(key));
    if (modifier == .none) return .of(.keyboard, .key, label);
    const prefix = modifier.word() orelse return none;
    var result: Prompt = .{ .family = .keyboard, .kind = .chord };
    _ = std.mem.print(&result.label, "{s}+{s}", .{ prefix, label }) catch return none;
    return result;
}

pub fn buttonLabel(family: nav.Family, button: input.GamepadButton) []const u8 {
    const names: [4][]const u8 = switch (button) {
        // Position, Xbox, PlayStation, Nintendo Switch.
        .south => .{ "South", "A", "Cross", "B" },
        .east => .{ "East", "B", "Circle", "A" },
        .west => .{ "West", "X", "Square", "Y" },
        .north => .{ "North", "Y", "Triangle", "X" },
        .start => .{ "Start", "Menu", "Options", "+" },
        .back => .{ "Back", "View", "Share", "-" },
        .left_shoulder => .{ "L shoulder", "LB", "L1", "L" },
        .right_shoulder => .{ "R shoulder", "RB", "R1", "R" },
        .left_trigger => .{ "L trigger", "LT", "L2", "ZL" },
        .right_trigger => .{ "R trigger", "RT", "R2", "ZR" },
        .left_stick => .{ "LS press", "LS", "L3", "LS" },
        .right_stick => .{ "RS press", "RS", "R3", "RS" },
        .right_stick_up => @splat("RS up"),
        .right_stick_down => @splat("RS down"),
        .right_stick_left => @splat("RS left"),
        .right_stick_right => @splat("RS right"),
        .dpad_up => @splat("D-pad up"),
        .dpad_down => @splat("D-pad down"),
        .dpad_left => @splat("D-pad left"),
        .dpad_right => @splat("D-pad right"),
        else => @splat(@tagName(button)),
    };
    const index: usize = switch (family) {
        .xbox => 1,
        .playstation => 2,
        .nintendo => 3,
        else => 0,
    };
    return names[index];
}

fn controller(family: nav.Family, button: input.GamepadButton) Prompt {
    const kind: Kind = switch (button) {
        .left_trigger, .right_trigger, .right_stick_up, .right_stick_down, .right_stick_left, .right_stick_right => .axis,
        else => .button,
    };
    var prompt: Prompt = .of(family, kind, buttonLabel(family, button));
    prompt.position = button;
    return prompt;
}

test "menu labels follow controller family and confirm position" {
    var devices: input.Devices = .{ .bindings = input.defaultBindings(.gamepad) };
    devices.joystick.kind = .gamepad;
    devices.navigation.owner = .pad;
    for ([_]nav.Family{ .xbox, .playstation, .nintendo, .generic }, [_][]const u8{ "A", "Cross", "B", "South" }) |family, label| {
        devices.navigation.config.family = family;
        try std.testing.expectEqualStrings(label, menu(&devices, .accept).text());
    }
    devices.navigation.config.confirm = .east;
    devices.navigation.config.family = .nintendo;
    try std.testing.expectEqualStrings("A", menu(&devices, .accept).text());
    try std.testing.expectEqualStrings("B", menu(&devices, .back).text());
}

test "mapping shows both assignments independently of the active prompt" {
    var devices: input.Devices = .{ .bindings = input.defaultBindings(.gamepad) };
    devices.joystick.kind = .gamepad;
    devices.navigation.pad = .{ .id = 1, .family = .xbox };
    const action = devices.bindings.getPtr(.fire_lasers);
    action.key = @backingInt(input.Key.a);
    devices.key_names.set(@intCast(action.key), "A");
    action.modifier = .shift;
    for ([_]@TypeOf(devices.navigation.owner){ .pad, .keyboard, .mouse }) |owner| {
        devices.navigation.owner = owner;
        const both = mapping(&devices, action.*);
        try std.testing.expectEqualStrings("SHIFT+A", both.key.text());
        try std.testing.expectEqualStrings("RT", both.pad.?.text());
    }
    devices.navigation.config.family = .playstation;
    action.button = @backingInt(input.GamepadButton.east);
    try std.testing.expectEqualStrings("Circle", mapping(&devices, action.*).pad.?.text());
    action.button = null;
    const keys = mapping(&devices, action.*);
    try std.testing.expectEqual(Kind.unbound, keys.pad.?.kind);
    try std.testing.expectEqualStrings("SHIFT+A", keys.key.text());
    devices.joystick.kind = .joystick;
    try std.testing.expect(mapping(&devices, action.*).pad == null);
}
